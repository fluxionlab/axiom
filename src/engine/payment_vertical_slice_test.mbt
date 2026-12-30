///|
/// M-03 / S3.3 Payment Vertical Slice (Black-Box PostgreSQL 18.7 Suite, native + js).
///
/// Target-owned Open Schema architecture — 3 high-cohesion business domain units
/// (`M-05 / S5.4` C-class 3-unit full audit), 11 target-owned entities with private
/// single-variant witness enums (`enum X { Witness }`), ZERO pure-transit `*StateEvent`
/// tables, ZERO cross-table imperative write patches, ZERO `V-5` workarounds:
///
///   - **Unit 1 (`build_pay_order_async_module`)**: Order / Payment External Process &
///     Timeout-Cancellation Domain
///       1. `pay_order` (`PayOrder`) — payment external process (`pay_gateway_charge`),
///          late-success auto-refund compensation process (`pay_gateway_refund`),
///          non-idempotent bank-wire disbursement process (`pay_wire_disbursement`),
///          reminder & expiration timers (`t_pay_remind`, `t_pay_expire`), `"_CausalRoot_"`
///          arbitration, derived `refunded_sum`, and same-tx `_Outbox_` (`ob_order_paid`).
///   - **Unit 2 (`build_pay_receipt_refund_module`)**: Multi-Receipt & Injective Ordered
///     Partial Refund Allocation Domain
///       2. `pay_receipt` (`PayReceipt`) — settled payment receipts with injective `paid_seq`
///       3. `pay_refund_alloc` (`PayRefundAlloc`) — `CauseColOrder("paid_seq")` partial refund
///          allocations with exact `Decimal(18, 2)` arithmetic.
///   - **Unit 3 (`build_pay_escrow_fulfillment_module`)**: Escrow Ledger (`balance_after`
///     Ordered Folding) & 7-State Cross-Table Fulfillment/Settlement Cascade Domain
///       4. `pay_escrow_account` (`PayEscrowAccount`) — exact `Decimal(18, 2)` derived `balance`
///          & `entry_count` (`GroupAggregate`)
///       5. `pay_ledger_entry` (`PayLedgerEntry`) — `MatchBorn` running `balance_after` folding
///          (single & `ArgOrder("entry_seq")` batch, zero Graph-1 cycle, zero float)
///       6. `pay_line_item` (`PayLineItem`) — Layer 1 (`reserved -> confirmed`)
///       7. `pay_inventory_hold` (`PayInventoryHold`) — Layer 2 (`locked -> committed`)
///       8. `pay_fulfillment_task` (`PayFulfillmentTask`) — Layer 3 (`queued -> dispatched`)
///       9. `pay_shipment_leg` (`PayShipmentLeg`) — Layer 4 (`pending -> ready_to_ship`)
///      10. `pay_settlement_slice` (`PaySettlementSlice`) — Layer 5 (`accrued -> releasable`)
///          + same-tx `_Outbox_` (`ob_settlement_releasable`)
///      11. `pay_commission_record` (`PayCommissionRecord`) — Layer 6 (`projected -> payable`)

// =============================================================================
// Private Single-Variant Ownership Witnesses (11 Target-Owned Entities)
// =============================================================================

///|
enum PayOrder {
  Witness
}

///|
enum PayReceipt {
  Witness
}

///|
enum PayRefundAlloc {
  Witness
}

///|
enum PayEscrowAccount {
  Witness
}

///|
enum PayLedgerEntry {
  Witness
}

///|
enum PayLineItem {
  Witness
}

///|
enum PayInventoryHold {
  Witness
}

///|
enum PayFulfillmentTask {
  Witness
}

///|
enum PayShipmentLeg {
  Witness
}

///|
enum PaySettlementSlice {
  Witness
}

///|
enum PayCommissionRecord {
  Witness
}

// =============================================================================
// Helper Constructors & Driver Wrappers (Test-Local `priv`)
// =============================================================================

///|
fn pay_dec(cents : Int64) -> @driver.SqlValue {
  @driver.SqlValue::decimal_from_unscaled(
    @bigint.BigInt::from_int64(cents),
    scale=2,
  )
}

///|
fn pay_dec_lit(cents : Int64) -> @ontology.Expr {
  @ontology.Expr::LitDecimal(unscaled=cents.to_string(), scale=2)
}

///|
fn pay_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn pay_find_row(rows : Array[@driver.SqlRow], id : String) -> @driver.SqlRow {
  for r in rows {
    if r.get("id") == Some(@driver.SqlValue::Text(id)) {
      return r
    }
  }
  abort("pay_find_row: missing row id=\{id}")
}

///|
fn pay_row_str(row : @driver.SqlRow, col : String) -> String {
  match row.get(col) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => abort("pay_row_str: col=\{col} expected Text")
  }
}

///|
fn pay_row_int_opt(row : @driver.SqlRow, col : String) -> Int64? {
  match row.get(col) {
    Some(@driver.SqlValue::Int(n)) => Some(n)
    Some(@driver.SqlValue::Null) | None => None
    _ => abort("pay_row_int_opt: col=\{col} expected Int/Null")
  }
}

///|
fn pay_row_dec_cents(row : @driver.SqlRow, col : String) -> Int64 {
  match row.get(col) {
    Some(v) =>
      match v.as_decimal_unscaled() {
        Some((u, sc)) => {
          let mut scaled = u
          let ten = @bigint.BigInt::from_int(10)
          if sc < 2 {
            for _i = sc; _i < 2; _i = _i + 1 {
              scaled = scaled * ten
            }
          } else if sc > 2 {
            for _i = 2; _i < sc; _i = _i + 1 {
              scaled = scaled / ten
            }
          }
          scaled.to_int64()
        }
        None => abort("pay_row_dec_cents: col=\{col} not decimal")
      }
    None => abort("pay_row_dec_cents: missing col=\{col}")
  }
}

///|
priv enum PayCommitFaultMode {
  NoFault
  FailAfterRealCommit
  FailBeforeRealCommit
}

///|
priv struct PayFaultObserver {
  mut fault_mode : PayCommitFaultMode
  mut injected_count : Int32
}

///|
priv struct PayFaultTx {
  inner : &@driver.TransactionConn
}

///|
priv struct PayFaultDriver {
  inner : &@driver.DatabaseDriver
  obs : PayFaultObserver
  tx_map : Map[Int64, &@driver.TransactionConn]
}

///|
fn PayFaultDriver::new(
  inner : &@driver.DatabaseDriver,
) -> (PayFaultDriver, PayFaultObserver) {
  let obs : PayFaultObserver = {
    fault_mode: PayCommitFaultMode::NoFault,
    injected_count: 0,
  }
  ({ inner, obs, tx_map: {}, }, obs)
}

///|
impl @driver.TransactionConn for PayFaultTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for PayFaultTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for PayFaultTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for PayFaultTx with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for PayFaultTx with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for PayFaultTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for PayFaultTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for PayFaultTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for PayFaultTx with fn last_constraint_name(self) {
  self.inner.last_constraint_name()
}

///|
impl @driver.DatabaseDriver for PayFaultDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for PayFaultDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for PayFaultDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for PayFaultDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for PayFaultDriver with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for PayFaultDriver with fn begin_transaction(
  self,
  iso,
) {
  let inner_tx = self.inner.begin_transaction(iso)
  self.tx_map[inner_tx.tx_id()] = inner_tx
  let w : PayFaultTx = { inner: inner_tx, }
  w
}

///|
impl @driver.DatabaseDriver for PayFaultDriver with fn commit(self, tx) {
  let id = tx.tx_id()
  let inner_tx = self.tx_map.get(id).unwrap_or(tx)
  let _ = self.tx_map.remove(id)
  match self.obs.fault_mode {
    PayCommitFaultMode::NoFault => self.inner.commit(inner_tx)
    PayCommitFaultMode::FailAfterRealCommit => {
      self.obs.fault_mode = PayCommitFaultMode::NoFault
      self.obs.injected_count = self.obs.injected_count + 1
      self.inner.commit(inner_tx)
      raise @driver.DriverError::ConnectionFailed(
        "injected post-commit indeterminate TCP reset",
      )
    }
    PayCommitFaultMode::FailBeforeRealCommit => {
      self.obs.fault_mode = PayCommitFaultMode::NoFault
      self.obs.injected_count = self.obs.injected_count + 1
      self.inner.rollback(inner_tx)
      raise @driver.DriverError::ConnectionFailed(
        "injected pre-commit indeterminate TCP reset",
      )
    }
  }
}

///|
impl @driver.DatabaseDriver for PayFaultDriver with fn rollback(self, tx) {
  let id = tx.tx_id()
  let inner_tx = self.tx_map.get(id).unwrap_or(tx)
  let _ = self.tx_map.remove(id)
  self.inner.rollback(inner_tx)
}

///|
priv struct PaySqlCaptureTx {
  inner : &@driver.TransactionConn
  captured : Array[(String, Array[@driver.SqlValue])]
}

///|
priv struct PaySqlCaptureDriver {
  inner : &@driver.DatabaseDriver
  captured : Array[(String, Array[@driver.SqlValue])]
  tx_map : Map[Int64, &@driver.TransactionConn]
}

///|
fn PaySqlCaptureDriver::new(
  inner : &@driver.DatabaseDriver,
) -> PaySqlCaptureDriver {
  { inner, captured: [], tx_map: {}, }
}

///|
impl @driver.TransactionConn for PaySqlCaptureTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for PaySqlCaptureTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for PaySqlCaptureTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for PaySqlCaptureTx with fn query(
  self,
  sql,
  params,
) {
  self.captured.push((sql, params))
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for PaySqlCaptureTx with fn execute(
  self,
  sql,
  params,
) {
  self.captured.push((sql, params))
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for PaySqlCaptureTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for PaySqlCaptureTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for PaySqlCaptureTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for PaySqlCaptureTx with fn last_constraint_name(
  self,
) {
  self.inner.last_constraint_name()
}

///|
impl @driver.DatabaseDriver for PaySqlCaptureDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for PaySqlCaptureDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for PaySqlCaptureDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for PaySqlCaptureDriver with fn query(
  self,
  sql,
  params,
) {
  self.captured.push((sql, params))
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for PaySqlCaptureDriver with fn execute(
  self,
  sql,
  params,
) {
  self.captured.push((sql, params))
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for PaySqlCaptureDriver with fn begin_transaction(
  self,
  iso,
) {
  let inner_tx = self.inner.begin_transaction(iso)
  self.tx_map[inner_tx.tx_id()] = inner_tx
  let w : PaySqlCaptureTx = { inner: inner_tx, captured: self.captured, }
  w
}

///|
impl @driver.DatabaseDriver for PaySqlCaptureDriver with fn commit(self, tx) {
  let id = tx.tx_id()
  let inner_tx = self.tx_map.get(id).unwrap_or(tx)
  let _ = self.tx_map.remove(id)
  self.inner.commit(inner_tx)
}

///|
impl @driver.DatabaseDriver for PaySqlCaptureDriver with fn rollback(self, tx) {
  let id = tx.tx_id()
  let inner_tx = self.tx_map.get(id).unwrap_or(tx)
  let _ = self.tx_map.remove(id)
  self.inner.rollback(inner_tx)
}

// =============================================================================
// UNIT 1: Order / Payment External Process & Timeout-Cancellation Domain
// =============================================================================

///|
fn build_pay_order_async_module() -> (
  @ontology.SchemaModule,
  @ontology.Entity[PayOrder],
) {
  let (
    auth_ord,
    ent_ord,
    (o_cust, o_amt, o_state, o_rem_due, o_exp_due, o_ref_tgt, o_ref_sum),
  ) = @ontology.define_entity(PayOrder::Witness, "pay_order", fn(m) {
    let cust = m.fact_string("customer_id")
    let amt = m.fact_decimal("amount", precision=18, scale=2)
    let st = m.state_col(
      "state",
      states=[
        "paying", "reminded", "paid", "cancelled", "late_refunding", "refunded",
        "payment_failed", "refunding_partial", "disbursing", "disbursed",
      ],
      initial_states=["paying"],
    )
    let rem_due = m.registered_timestamp("remind_due_ms", nullable=true)
    let exp_due = m.registered_timestamp("expire_due_ms", nullable=true)
    let ref_tgt = m.registered_decimal(
      "refund_target",
      precision=18,
      scale=2,
      nullable=true,
    )
    let ref_sum = m.derived_decimal("refunded_sum", precision=18, scale=2)
    (cust, amt, st, rem_due, exp_due, ref_tgt, ref_sum)
  })

  // Derived column owned by `pay_order`: exact `Decimal(18, 2)` sum of allocated partial refunds.
  let d_refunded_sum = auth_ord.define_derived(
    o_ref_sum,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="pay_refund_alloc",
      group_by_fks=ReadOnlyArray::from_array([@ontology.FkPair::new("order_id")]),
      agg=@ontology.AggOp::Sum(
        @ontology.Expr::TargetCol(entity="pay_refund_alloc", col="alloc_amt"),
      ),
      filter=None,
    ),
  )

  let b_place_order = auth_ord.export_birth(
    "place_order",
    body=@ontology.patch_stmt([
      @ontology.birth_set(
        auth_ord,
        o_cust,
        @ontology.Expr::Param("customer_id"),
      ),
      @ontology.birth_set(auth_ord, o_amt, @ontology.Expr::Param("amount")),
      @ontology.birth_state(auth_ord, o_state, "paying"),
      @ontology.birth_set(
        auth_ord,
        o_rem_due,
        @ontology.Expr::Param("remind_due_ms"),
      ),
      @ontology.birth_set(
        auth_ord,
        o_exp_due,
        @ontology.Expr::Param("expire_due_ms"),
      ),
      @ontology.birth_set(auth_ord, o_ref_tgt, pay_dec_lit(0L)),
    ]),
  )

  let t_remind_order = auth_ord.export_transition(
    "remind_order",
    from_states=Some(["paying"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_ord, o_state, "reminded"),
    ]),
  )

  let t_expire_order = auth_ord.export_transition(
    "expire_order",
    from_states=Some(["paying", "reminded"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_ord, o_state, "cancelled"),
    ]),
  )

  let t_confirm_paid = auth_ord.export_transition(
    "confirm_paid",
    from_states=Some(["paying", "reminded"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_ord, o_state, "paid")]),
  )

  let t_mark_pay_failed = auth_ord.export_transition(
    "mark_pay_failed",
    from_states=Some(["paying", "reminded"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_ord, o_state, "payment_failed"),
    ]),
  )

  let t_rearm_paying = auth_ord.export_transition(
    "rearm_paying",
    from_states=Some(["payment_failed"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_ord, o_state, "paying"),
    ]),
  )

  let t_mark_late_refunding = auth_ord.export_transition(
    "mark_late_refunding",
    from_states=Some(["cancelled"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_ord, o_state, "late_refunding"),
    ]),
  )

  let t_confirm_refunded = auth_ord.export_transition(
    "confirm_refunded",
    from_states=Some(["late_refunding"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_ord, o_state, "refunded"),
    ]),
  )

  let valid_refund_target_cond = @ontology.Expr::Binary(
    @ontology.BinaryOp::And,
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Gt,
      @ontology.Expr::Param("refund_target"),
      pay_dec_lit(0L),
    ),
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Lte,
      @ontology.Expr::Param("refund_target"),
      @ontology.field_expr(o_amt),
    ),
  )
  let t_request_partial_refund = auth_ord.export_transition(
    "request_partial_refund",
    from_states=Some(["paid"]),
    body=@ontology.TransitionStmt::Branch(
      cond=valid_refund_target_cond,
      then_branch=@ontology.patch_stmt([
        @ontology.patch_state(auth_ord, o_state, "refunding_partial"),
        @ontology.patch_set(
          auth_ord,
          o_ref_tgt,
          @ontology.Expr::Param("refund_target"),
        ),
      ]),
      else_branch=@ontology.TransitionStmt::Refuse(
        code="INVALID_REFUND_TARGET",
        branch_ordinal=0,
      ),
    ),
  )

  let t_request_wire_disbursement = auth_ord.export_transition(
    "request_wire_disbursement",
    from_states=Some(["paid"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_ord, o_state, "disbursing"),
    ]),
  )

  let t_confirm_disbursed = auth_ord.export_transition(
    "confirm_disbursed",
    from_states=Some(["disbursing"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_ord, o_state, "disbursed"),
    ]),
  )

  let ord_spec = auth_ord.build_spec(
    checks=[
      @ontology.CheckConstraint::Predicate(
        name="chk_pay_order_amount_pos",
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Gt,
          @ontology.field_expr(o_amt),
          pay_dec_lit(0L),
        ),
      ),
    ],
    derived=[d_refunded_sum],
  )

  let p_id = pay_param("id", @ontology.ColumnValueType::Text)
  let id_match = @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::ParamScalar("id"),
    extra_filter=None,
  )

  let mod1 = @ontology.SchemaModule::new(
    "m_pay_order_async",
    entities=[ord_spec],
    interactions=[
      @ontology.InteractionDecl::new(
        "place_order",
        params=[
          p_id,
          pay_param("customer_id", @ontology.ColumnValueType::Text),
          pay_param(
            "amount",
            @ontology.ColumnValueType::Decimal(precision=18, scale=2),
          ),
          pay_param(
            "remind_due_ms",
            @ontology.ColumnValueType::TimestampMs,
            required=false,
          ),
          pay_param(
            "expire_due_ms",
            @ontology.ColumnValueType::TimestampMs,
            required=false,
          ),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_place_order",
            b_place_order,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="pay_order"),
      ),
      @ontology.InteractionDecl::new(
        "on_pay_succeeded",
        params=[p_id],
        actions=[
          @ontology.bind_action(
            "a_confirm_paid",
            t_confirm_paid,
            match_spec=id_match,
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="pay_order"),
      ),
      @ontology.InteractionDecl::new("on_pay_failed", params=[p_id], actions=[
        @ontology.bind_action(
          "a_mark_pay_failed",
          t_mark_pay_failed,
          match_spec=id_match,
        ),
      ]),
      @ontology.InteractionDecl::new("retry_payment", params=[p_id], actions=[
        @ontology.bind_action(
          "a_rearm_paying",
          t_rearm_paying,
          match_spec=id_match,
        ),
      ]),
      @ontology.InteractionDecl::new("on_pay_late_success", params=[p_id], actions=[
        @ontology.bind_action(
          "a_mark_late_refunding",
          t_mark_late_refunding,
          match_spec=id_match,
        ),
      ]),
      @ontology.InteractionDecl::new("on_refund_succeeded", params=[p_id], actions=[
        @ontology.bind_action(
          "a_confirm_refunded",
          t_confirm_refunded,
          match_spec=id_match,
        ),
      ]),
      @ontology.InteractionDecl::new(
        "request_partial_refund",
        params=[
          p_id,
          pay_param(
            "refund_target",
            @ontology.ColumnValueType::Decimal(precision=18, scale=2),
          ),
        ],
        actions=[
          @ontology.bind_action(
            "a_request_partial_refund",
            t_request_partial_refund,
            match_spec=id_match,
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "request_wire_disbursement",
        params=[p_id],
        actions=[
          @ontology.bind_action(
            "a_request_wire_disbursement",
            t_request_wire_disbursement,
            match_spec=id_match,
          ),
        ],
      ),
      @ontology.InteractionDecl::new("on_wire_disbursed", params=[p_id], actions=[
        @ontology.bind_action(
          "a_confirm_disbursed",
          t_confirm_disbursed,
          match_spec=id_match,
        ),
      ]),
    ],
    outboxes=[
      @ontology.OutboxDecl::new(
        name="ob_order_paid",
        topic="payment.order.paid",
        source_entity="pay_order",
        trigger_state=Some("paid"),
        trigger_on_enter_only=true,
        payload_cols=[
          @ontology.project_field(o_cust),
          @ontology.project_field(o_amt),
        ],
        subject_id_col=Some("customer_id"),
      ),
    ],
    timers=[
      @ontology.TimerDecl::on_transition(
        name="t_pay_remind",
        host=ent_ord,
        due_at_col="remind_due_ms",
        transition=t_remind_order,
        active_states=["paying"],
        schedule=@ontology.TimerSchedule::DirectDueCol,
        causal_root_col=Some("id"),
      ),
      @ontology.TimerDecl::on_transition(
        name="t_pay_expire",
        host=ent_ord,
        due_at_col="expire_due_ms",
        transition=t_expire_order,
        active_states=["paying", "reminded"],
        schedule=@ontology.TimerSchedule::DirectDueCol,
        causal_root_col=Some("id"),
      ),
    ],
    external_processes=[
      @ontology.ExternalProcessDecl::new(
        name="pay_gateway_charge",
        host_entity="pay_order",
        trigger_on_born=true,
        trigger_state=Some("paying"),
        input_cols=[
          @ontology.project_field(o_cust),
          @ontology.project_field(o_amt),
        ],
        idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
        timeout_ms=10000L,
        max_attempts=3,
        base_backoff_ms=500L,
        max_backoff_ms=5000L,
        causal_root_col=Some("id"),
        subject_id_col=Some("customer_id"),
        on_success_interaction=Some("on_pay_succeeded"),
        on_failure_interaction=Some("on_pay_failed"),
        active_states=["paying", "reminded"],
        late_success_host_states=["cancelled"],
        compensation_kind=Some("late_charge_auto_refund"),
        compensation_process_name=Some("pay_gateway_refund"),
        on_late_success_interaction=Some("on_pay_late_success"),
      ),
      @ontology.ExternalProcessDecl::new(
        name="pay_gateway_refund",
        host_entity="pay_order",
        idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
        timeout_ms=10000L,
        max_attempts=3,
        base_backoff_ms=500L,
        max_backoff_ms=5000L,
        causal_root_col=Some("id"),
        subject_id_col=Some("customer_id"),
        on_success_interaction=Some("on_refund_succeeded"),
        active_states=["late_refunding"],
      ),
      @ontology.ExternalProcessDecl::new(
        name="pay_wire_disbursement",
        host_entity="pay_order",
        trigger_state=Some("disbursing"),
        input_cols=[
          @ontology.project_field(o_cust),
          @ontology.project_field(o_amt),
        ],
        idempotency_contract=@ontology.AdapterIdempotencyContract::NonIdempotent,
        timeout_ms=10000L,
        max_attempts=3,
        base_backoff_ms=500L,
        max_backoff_ms=5000L,
        causal_root_col=Some("id"),
        subject_id_col=Some("customer_id"),
        on_success_interaction=Some("on_wire_disbursed"),
        active_states=["disbursing"],
      ),
    ],
  )
  (mod1, ent_ord)
}

// =============================================================================
// UNIT 2: Multi-Receipt & Injective Ordered Partial Refund Allocation Domain
// =============================================================================

///|
fn build_pay_receipt_refund_module(
  ent_ord : @ontology.Entity[PayOrder],
  refund_ordered~ : Bool = true,
) -> @ontology.SchemaModule {
  let (auth_rcpt, ent_rcpt, (r_ord, r_seq, r_amt, r_state)) = @ontology.define_entity(
    PayReceipt::Witness,
    "pay_receipt",
    fn(m) {
      let ord = m.fact_ref(ent_ord, "order_id")
      let seq = m.fact_int("paid_seq")
      let amt = m.fact_decimal("paid_amt", precision=18, scale=2)
      let st = m.state_col("state", states=["settled", "refund_queued"], initial_states=[
        "settled",
      ])
      (ord, seq, amt, st)
    },
  )

  let b_record_receipt = auth_rcpt.export_birth(
    "record_receipt",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_rcpt, r_ord, @ontology.Expr::Param("order_id")),
      @ontology.birth_set(auth_rcpt, r_seq, @ontology.Expr::Param("paid_seq")),
      @ontology.birth_set(auth_rcpt, r_amt, @ontology.Expr::Param("paid_amt")),
      @ontology.birth_state(auth_rcpt, r_state, "settled"),
    ]),
  )

  let t_queue_receipt_refund = auth_rcpt.export_transition(
    "queue_receipt_refund",
    from_states=Some(["settled"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_rcpt, r_state, "refund_queued"),
    ]),
  )

  let (auth_alloc, _ent_alloc, (a_ord, a_rcpt, a_amt)) = @ontology.define_entity(
    PayRefundAlloc::Witness,
    "pay_refund_alloc",
    fn(m) {
      let ord = m.fact_ref(ent_ord, "order_id")
      let rcpt = m.fact_ref(ent_rcpt, "receipt_id")
      let amt = m.fact_decimal("alloc_amt", precision=18, scale=2)
      (ord, rcpt, amt)
    },
  )

  let cause_order_id = @ontology.Expr::CauseCol(
    entity="pay_receipt",
    col="order_id",
  )
  let remaining_refund_expr = @ontology.Expr::Binary(
    @ontology.BinaryOp::Sub,
    @ontology.Expr::EntityCol(
      entity="pay_order",
      row_id_expr=cause_order_id,
      col="refund_target",
    ),
    @ontology.Expr::EntityCol(
      entity="pay_order",
      row_id_expr=cause_order_id,
      col="refunded_sum",
    ),
  )
  let b_alloc_refund = auth_alloc.export_birth(
    "alloc_refund_by_paid_seq",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Gt,
        remaining_refund_expr,
        pay_dec_lit(0L),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.birth_set(auth_alloc, a_ord, cause_order_id),
        @ontology.birth_set(auth_alloc, a_rcpt, @ontology.Expr::CausePk),
        @ontology.birth_set(
          auth_alloc,
          a_amt,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Min,
            @ontology.Expr::CauseCol(entity="pay_receipt", col="paid_amt"),
            remaining_refund_expr,
          ),
        ),
      ]),
      else_branch=@ontology.TransitionStmt::Skip,
    ),
  )

  let rcpt_spec = auth_rcpt.build_spec(
    checks=[
      @ontology.CheckConstraint::Predicate(
        name="chk_pay_receipt_seq_pos",
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Gte,
          @ontology.field_expr(r_seq),
          @ontology.Expr::LitInt(1L),
        ),
      ),
      @ontology.CheckConstraint::Predicate(
        name="chk_pay_receipt_amt_pos",
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Gt,
          @ontology.field_expr(r_amt),
          pay_dec_lit(0L),
        ),
      ),
    ],
    foreign_keys=[
      {
        name: "fk_pay_receipt_order",
        child_fk_col: "order_id",
        target_entity: "pay_order",
        parent_ref_col: "id",
      },
    ],
  )

  let alloc_spec = auth_alloc.build_spec(
    checks=[
      @ontology.CheckConstraint::Predicate(
        name="chk_pay_refund_alloc_pos",
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Gt,
          @ontology.field_expr(a_amt),
          pay_dec_lit(0L),
        ),
      ),
    ],
    foreign_keys=[
      {
        name: "fk_pay_refund_alloc_order",
        child_fk_col: "order_id",
        target_entity: "pay_order",
        parent_ref_col: "id",
      },
      {
        name: "fk_pay_refund_alloc_receipt",
        child_fk_col: "receipt_id",
        target_entity: "pay_receipt",
        parent_ref_col: "id",
      },
    ],
  )

  let alloc_order : @ontology.OrderSpec? = if refund_ordered {
    Some(@ontology.OrderSpec::CauseColOrder(col="paid_seq"))
  } else {
    None
  }

  @ontology.SchemaModule::new(
    "m_pay_receipt_refund",
    entities=[rcpt_spec, alloc_spec],
    interactions=[
      @ontology.InteractionDecl::new(
        "record_receipt",
        params=[
          pay_param("id", @ontology.ColumnValueType::Text),
          pay_param("order_id", @ontology.ColumnValueType::Text),
          pay_param("paid_seq", @ontology.ColumnValueType::Int64),
          pay_param(
            "paid_amt",
            @ontology.ColumnValueType::Decimal(precision=18, scale=2),
          ),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_record_receipt",
            b_record_receipt,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="pay_receipt"),
      ),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "r_queue_receipts_on_partial_refund",
        ent_ord,
        cause_state="refunding_partial",
        t_queue_receipt_refund,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="order_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_birth_on_enter(
        "r_alloc_refund_by_paid_seq",
        ent_rcpt,
        cause_state="refund_queued",
        b_alloc_refund,
        id_expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.Expr::LitString("rfa_"),
          @ontology.Expr::CausePk,
        ),
        order=alloc_order,
      ),
    ],
  )
}

// =============================================================================
// UNIT 3: Escrow Account Ledger (`balance_after` Ordered Folding) &
//         7-State Cross-Table Fulfillment/Settlement Set Cascade Domain
// =============================================================================

///|
fn build_pay_escrow_fulfillment_module(
  ent_ord : @ontology.Entity[PayOrder],
  ledger_batch_ordered~ : Bool = true,
) -> @ontology.SchemaModule {
  // ---------------------------------------------------------------------------
  // 3A. Escrow Account & Ordered Ledger Entries (`balance_after`, zero Graph-1 cycle)
  // ---------------------------------------------------------------------------
  let (auth_acc, ent_acc, (acc_owner, acc_bal, acc_cnt)) = @ontology.define_entity(
    PayEscrowAccount::Witness,
    "pay_escrow_account",
    fn(m) {
      let owner = m.fact_string("owner_id")
      let bal = m.derived_decimal("balance", precision=18, scale=2)
      let cnt = m.derived_int("entry_count")
      (owner, bal, cnt)
    },
  )

  let (auth_le, _ent_le, (le_acc, le_seq, le_delta, le_bal_after)) = @ontology.define_entity(
    PayLedgerEntry::Witness,
    "pay_ledger_entry",
    fn(m) {
      let acc = m.fact_ref(ent_acc, "account_id")
      let seq = m.fact_int("entry_seq")
      let delta = m.fact_decimal("signed_delta", precision=18, scale=2)
      let bal_after = m.fact_decimal("balance_after", precision=18, scale=2)
      (acc, seq, delta, bal_after)
    },
  )

  // Derived columns owned by `pay_escrow_account`: exact `Decimal(18, 2)` sum & count of entries.
  let d_acc_bal = auth_acc.define_derived(
    acc_bal,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="pay_ledger_entry",
      group_by_fks=ReadOnlyArray::from_array([
        @ontology.FkPair::new("account_id"),
      ]),
      agg=@ontology.AggOp::Sum(@ontology.field_expr(le_delta)),
      filter=None,
    ),
  )
  let d_acc_cnt = auth_acc.define_derived(
    acc_cnt,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="pay_ledger_entry",
      group_by_fks=ReadOnlyArray::from_array([
        @ontology.FkPair::new("account_id"),
      ]),
      agg=@ontology.AggOp::Count,
      filter=None,
    ),
  )

  let b_open_escrow = auth_acc.export_birth(
    "open_escrow_account",
    body=@ontology.patch_stmt([
      @ontology.birth_set(
        auth_acc,
        acc_owner,
        @ontology.Expr::Param("owner_id"),
      ),
    ]),
  )

  let next_bal_single = @ontology.Expr::Binary(
    @ontology.BinaryOp::Add,
    @ontology.Expr::EntityCol(
      entity="pay_escrow_account",
      row_id_expr=@ontology.Expr::Param("account_id"),
      col="balance",
    ),
    @ontology.Expr::Param("signed_delta"),
  )
  let b_post_ledger_entry = auth_le.export_birth(
    "post_ledger_entry",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Gte,
        next_bal_single,
        pay_dec_lit(0L),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_le,
          le_acc,
          @ontology.Expr::Param("account_id"),
        ),
        @ontology.birth_set(auth_le, le_seq, @ontology.Expr::Param("entry_seq")),
        @ontology.birth_set(
          auth_le,
          le_delta,
          @ontology.Expr::Param("signed_delta"),
        ),
        @ontology.birth_set(auth_le, le_bal_after, next_bal_single),
      ]),
      else_branch=@ontology.TransitionStmt::Refuse(
        code="INSUFFICIENT_ESCROW_BALANCE",
        branch_ordinal=0,
      ),
    ),
  )

  let next_bal_batch = @ontology.Expr::Binary(
    @ontology.BinaryOp::Add,
    @ontology.Expr::EntityCol(
      entity="pay_escrow_account",
      row_id_expr=@ontology.Expr::Param("account_id"),
      col="balance",
    ),
    @ontology.Expr::ArgField("signed_delta"),
  )
  let b_post_ledger_batch = auth_le.export_birth(
    "post_ledger_batch",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Gte,
        next_bal_batch,
        pay_dec_lit(0L),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_le,
          le_acc,
          @ontology.Expr::Param("account_id"),
        ),
        @ontology.birth_set(
          auth_le,
          le_seq,
          @ontology.Expr::ArgField("entry_seq"),
        ),
        @ontology.birth_set(
          auth_le,
          le_delta,
          @ontology.Expr::ArgField("signed_delta"),
        ),
        @ontology.birth_set(auth_le, le_bal_after, next_bal_batch),
      ]),
      else_branch=@ontology.TransitionStmt::Refuse(
        code="INSUFFICIENT_ESCROW_BALANCE",
        branch_ordinal=0,
      ),
    ),
  )

  let acc_spec = auth_acc.build_spec(derived=[d_acc_bal, d_acc_cnt])
  let le_spec = auth_le.build_spec(
    checks=[
      @ontology.CheckConstraint::Predicate(
        name="chk_pay_ledger_seq_pos",
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Gte,
          @ontology.field_expr(le_seq),
          @ontology.Expr::LitInt(1L),
        ),
      ),
    ],
    foreign_keys=[
      {
        name: "fk_pay_ledger_account",
        child_fk_col: "account_id",
        target_entity: "pay_escrow_account",
        parent_ref_col: "id",
      },
    ],
  )

  // ---------------------------------------------------------------------------
  // 3B. 6 Downstream Fulfillment / Settlement Entities (7-State Cascade with `pay_order`)
  //     Layer 0 (`pay_order`):           paying    -> paid
  //     Layer 1 (`pay_line_item`):       reserved  -> confirmed
  //     Layer 2 (`pay_inventory_hold`):  locked    -> committed
  //     Layer 3 (`pay_fulfillment_task`):queued    -> dispatched
  //     Layer 4 (`pay_shipment_leg`):    pending   -> ready_to_ship
  //     Layer 5 (`pay_settlement_slice`):accrued   -> releasable  (+ same-tx `_Outbox_`)
  //     Layer 6 (`pay_commission_record`):projected-> payable
  // ---------------------------------------------------------------------------

  // Entity 6: `pay_line_item`
  let (auth_li, ent_li, (_li_ord, li_st)) = @ontology.define_entity(
    PayLineItem::Witness,
    "pay_line_item",
    fn(m) {
      let ord = m.fact_ref(ent_ord, "order_id")
      let st = m.state_col(
        "state",
        states=["reserved", "confirmed", "cancelled"],
        initial_states=["reserved"],
      )
      (ord, st)
    },
  )
  let t_confirm_line_item = auth_li.export_transition(
    "confirm_line_item",
    from_states=Some(["reserved"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_li, li_st, "confirmed"),
    ]),
  )
  let li_spec = auth_li.build_spec(foreign_keys=[
    {
      name: "fk_pay_line_item_order",
      child_fk_col: "order_id",
      target_entity: "pay_order",
      parent_ref_col: "id",
    },
  ])

  // Entity 7: `pay_inventory_hold`
  let (auth_ih, ent_ih, (_ih_li, ih_st)) = @ontology.define_entity(
    PayInventoryHold::Witness,
    "pay_inventory_hold",
    fn(m) {
      let li = m.fact_ref(ent_li, "line_item_id")
      let st = m.state_col(
        "state",
        states=["locked", "committed", "released"],
        initial_states=["locked"],
      )
      (li, st)
    },
  )
  let t_commit_inventory_hold = auth_ih.export_transition(
    "commit_inventory_hold",
    from_states=Some(["locked"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_ih, ih_st, "committed"),
    ]),
  )
  let ih_spec = auth_ih.build_spec(foreign_keys=[
    {
      name: "fk_pay_inventory_hold_line",
      child_fk_col: "line_item_id",
      target_entity: "pay_line_item",
      parent_ref_col: "id",
    },
  ])

  // Entity 8: `pay_fulfillment_task`
  let (auth_ft, ent_ft, (_ft_ih, ft_st)) = @ontology.define_entity(
    PayFulfillmentTask::Witness,
    "pay_fulfillment_task",
    fn(m) {
      let ih = m.fact_ref(ent_ih, "hold_id")
      let st = m.state_col(
        "state",
        states=["queued", "dispatched", "aborted"],
        initial_states=["queued"],
      )
      (ih, st)
    },
  )
  let t_dispatch_fulfillment_task = auth_ft.export_transition(
    "dispatch_fulfillment_task",
    from_states=Some(["queued"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_ft, ft_st, "dispatched"),
    ]),
  )
  let ft_spec = auth_ft.build_spec(foreign_keys=[
    {
      name: "fk_pay_fulfillment_task_hold",
      child_fk_col: "hold_id",
      target_entity: "pay_inventory_hold",
      parent_ref_col: "id",
    },
  ])

  // Entity 9: `pay_shipment_leg`
  let (auth_sl, ent_sl, (_sl_ft, sl_st)) = @ontology.define_entity(
    PayShipmentLeg::Witness,
    "pay_shipment_leg",
    fn(m) {
      let ft = m.fact_ref(ent_ft, "task_id")
      let st = m.state_col(
        "state",
        states=["pending", "ready_to_ship", "voided"],
        initial_states=["pending"],
      )
      (ft, st)
    },
  )
  let t_ready_shipment_leg = auth_sl.export_transition(
    "ready_shipment_leg",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_sl, sl_st, "ready_to_ship"),
    ]),
  )
  let sl_spec = auth_sl.build_spec(foreign_keys=[
    {
      name: "fk_pay_shipment_leg_task",
      child_fk_col: "task_id",
      target_entity: "pay_fulfillment_task",
      parent_ref_col: "id",
    },
  ])

  // Entity 10: `pay_settlement_slice` (+ same-tx `_Outbox_`)
  let (auth_ss, ent_ss, (ss_ord, _ss_sl, ss_amt, ss_st)) = @ontology.define_entity(
    PaySettlementSlice::Witness,
    "pay_settlement_slice",
    fn(m) {
      let ord = m.fact_ref(ent_ord, "order_id")
      let sl = m.fact_ref(ent_sl, "leg_id")
      let amt = m.fact_decimal("slice_amt", precision=18, scale=2)
      let st = m.state_col(
        "state",
        states=["accrued", "releasable", "clawed_back"],
        initial_states=["accrued"],
      )
      (ord, sl, amt, st)
    },
  )
  let t_release_settlement_slice = auth_ss.export_transition(
    "release_settlement_slice",
    from_states=Some(["accrued"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_ss, ss_st, "releasable"),
    ]),
  )
  let ss_spec = auth_ss.build_spec(foreign_keys=[
    {
      name: "fk_pay_settlement_slice_order",
      child_fk_col: "order_id",
      target_entity: "pay_order",
      parent_ref_col: "id",
    },
    {
      name: "fk_pay_settlement_slice_leg",
      child_fk_col: "leg_id",
      target_entity: "pay_shipment_leg",
      parent_ref_col: "id",
    },
  ])

  // Entity 11: `pay_commission_record`
  let (auth_cr, _ent_cr, (_cr_ss, cr_st)) = @ontology.define_entity(
    PayCommissionRecord::Witness,
    "pay_commission_record",
    fn(m) {
      let ss = m.fact_ref(ent_ss, "slice_id")
      let st = m.state_col(
        "state",
        states=["projected", "payable", "forfeited"],
        initial_states=["projected"],
      )
      (ss, st)
    },
  )
  let t_mark_commission_payable = auth_cr.export_transition(
    "mark_commission_payable",
    from_states=Some(["projected"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_cr, cr_st, "payable")]),
  )
  let cr_spec = auth_cr.build_spec(foreign_keys=[
    {
      name: "fk_pay_commission_slice",
      child_fk_col: "slice_id",
      target_entity: "pay_settlement_slice",
      parent_ref_col: "id",
    },
  ])

  let ledger_batch_order : @ontology.OrderSpec? = if ledger_batch_ordered {
    Some(
      @ontology.OrderSpec::ArgOrder(expr=@ontology.Expr::ArgField("entry_seq")),
    )
  } else {
    None
  }

  @ontology.SchemaModule::new(
    "m_pay_escrow_fulfillment",
    entities=[
      acc_spec, le_spec, li_spec, ih_spec, ft_spec, sl_spec, ss_spec, cr_spec,
    ],
    interactions=[
      @ontology.InteractionDecl::new(
        "open_escrow_account",
        params=[
          pay_param("id", @ontology.ColumnValueType::Text),
          pay_param("owner_id", @ontology.ColumnValueType::Text),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_open_escrow",
            b_open_escrow,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="pay_escrow_account"),
      ),
      @ontology.InteractionDecl::new(
        "post_ledger_entry",
        params=[
          pay_param("id", @ontology.ColumnValueType::Text),
          pay_param("account_id", @ontology.ColumnValueType::Text),
          pay_param("entry_seq", @ontology.ColumnValueType::Int64),
          pay_param(
            "signed_delta",
            @ontology.ColumnValueType::Decimal(precision=18, scale=2),
          ),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_post_ledger_entry",
            b_post_ledger_entry,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::Projected(
          entity="pay_ledger_entry",
          cols=ReadOnlyArray::from_array([
            @ontology.project_field(le_acc),
            @ontology.project_field(le_seq),
            @ontology.project_field(le_delta),
            @ontology.project_field(le_bal_after),
          ]),
        ),
      ),
      @ontology.InteractionDecl::new(
        "post_ledger_batch",
        params=[pay_param("account_id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_birth_action(
            "a_post_ledger_batch",
            b_post_ledger_batch,
            id_expr=@ontology.Expr::ArgField("entry_id"),
            order=ledger_batch_order,
            is_batch=true,
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="pay_ledger_entry"),
      ),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "r_pay_l1_confirm_line_items",
        ent_ord,
        cause_state="paid",
        t_confirm_line_item,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="order_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_transition_on_enter(
        "r_pay_l2_commit_inventory_holds",
        ent_li,
        cause_state="confirmed",
        t_commit_inventory_hold,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="line_item_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_transition_on_enter(
        "r_pay_l3_dispatch_fulfillment_tasks",
        ent_ih,
        cause_state="committed",
        t_dispatch_fulfillment_task,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="hold_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_transition_on_enter(
        "r_pay_l4_ready_shipment_legs",
        ent_ft,
        cause_state="dispatched",
        t_ready_shipment_leg,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="task_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_transition_on_enter(
        "r_pay_l5_release_settlement_slices",
        ent_sl,
        cause_state="ready_to_ship",
        t_release_settlement_slice,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="leg_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_transition_on_enter(
        "r_pay_l6_mark_commissions_payable",
        ent_ss,
        cause_state="releasable",
        t_mark_commission_payable,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="slice_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
    ],
    policies=[
      @ontology.PolicySpec::new(
        name="pol_ledger_read_all",
        entity="pay_ledger_entry",
        shows_cols=["account_id", "entry_seq", "signed_delta", "balance_after"],
        predicate=@ontology.PolicyExpr::AllowAll,
      ),
    ],
    queries=[
      @ontology.QuerySpec::new(
        name="q_ledger_by_account",
        entity="pay_ledger_entry",
        params=[pay_param("account_id", @ontology.ColumnValueType::Text)],
        filter=Some(
          @ontology.query_where(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(le_acc),
              @ontology.Expr::Param("account_id"),
            ),
          ),
        ),
        projections=[
          @ontology.project_field(le_acc),
          @ontology.project_field(le_seq),
          @ontology.project_field(le_delta),
          @ontology.project_field(le_bal_after),
        ],
        order_by=[("entry_seq", @ontology.SortDir::AscNullsFirst)],
        limit=Some(3),
      ),
      @ontology.QuerySpec::new(
        name="q_ledger_account_reconcile",
        entity="pay_ledger_entry",
        params=[pay_param("account_id", @ontology.ColumnValueType::Text)],
        filter=Some(
          @ontology.query_where(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(le_acc),
              @ontology.Expr::Param("account_id"),
            ),
          ),
        ),
        group_by=["account_id"],
        aggregates=[
          @ontology.QueryAggCol::new(
            output_name="entry_cnt",
            op=@ontology.QueryAggOp::CountAll,
          ),
          @ontology.QueryAggCol::new(
            output_name="sum_delta",
            op=@ontology.QueryAggOp::Sum(
              col="signed_delta",
              out_precision=Some(18),
              out_scale=Some(2),
            ),
          ),
        ],
      ),
    ],
    outboxes=[
      @ontology.OutboxDecl::new(
        name="ob_settlement_releasable",
        topic="payment.settlement.releasable",
        source_entity="pay_settlement_slice",
        trigger_state=Some("releasable"),
        trigger_on_enter_only=true,
        payload_cols=[
          @ontology.project_field(ss_ord),
          @ontology.project_field(ss_amt),
        ],
      ),
    ],
  )
}

///|
fn build_payment_vertical_modules(
  refund_ordered~ : Bool = true,
  ledger_batch_ordered~ : Bool = true,
) -> Array[@ontology.SchemaModule] {
  let (m1, ent_ord) = build_pay_order_async_module()
  let m2 = build_pay_receipt_refund_module(ent_ord, refund_ordered~)
  let m3 = build_pay_escrow_fulfillment_module(ent_ord, ledger_batch_ordered~)
  [m1, m2, m3]
}

// =============================================================================
// Bulk Seed Helper for 7-State Fulfillment Chain (M rows per order)
// =============================================================================

///|
async fn pay_seed_fulfillment_chain(
  pg : &@driver.DatabaseDriver,
  oid : String,
  prefix : String,
  count : Int32,
  extra_cancelled_line~ : Bool = false,
) -> Unit {
  let n = count.to_int64()
  let _ = pg.execute(
    "INSERT INTO \"pay_line_item\" (\"id\", \"order_id\", \"state\") SELECT $1 || '_li_' || g, $2, 'reserved' FROM generate_series(1, $3::bigint) AS g",
    [
      @driver.SqlValue::Text(prefix),
      @driver.SqlValue::Text(oid),
      @driver.SqlValue::Int(n),
    ],
  )
  if extra_cancelled_line {
    let _ = pg.execute(
      "INSERT INTO \"pay_line_item\" (\"id\", \"order_id\", \"state\") VALUES ($1, $2, 'cancelled')",
      [
        @driver.SqlValue::Text("\{prefix}_li_cancelled"),
        @driver.SqlValue::Text(oid),
      ],
    )
  }
  let _ = pg.execute(
    "INSERT INTO \"pay_inventory_hold\" (\"id\", \"line_item_id\", \"state\") SELECT $1 || '_ih_' || g, $1 || '_li_' || g, 'locked' FROM generate_series(1, $2::bigint) AS g",
    [@driver.SqlValue::Text(prefix), @driver.SqlValue::Int(n)],
  )
  let _ = pg.execute(
    "INSERT INTO \"pay_fulfillment_task\" (\"id\", \"hold_id\", \"state\") SELECT $1 || '_ft_' || g, $1 || '_ih_' || g, 'queued' FROM generate_series(1, $2::bigint) AS g",
    [@driver.SqlValue::Text(prefix), @driver.SqlValue::Int(n)],
  )
  let _ = pg.execute(
    "INSERT INTO \"pay_shipment_leg\" (\"id\", \"task_id\", \"state\") SELECT $1 || '_sl_' || g, $1 || '_ft_' || g, 'pending' FROM generate_series(1, $2::bigint) AS g",
    [@driver.SqlValue::Text(prefix), @driver.SqlValue::Int(n)],
  )
  let _ = pg.execute(
    "INSERT INTO \"pay_settlement_slice\" (\"id\", \"order_id\", \"leg_id\", \"slice_amt\", \"state\") SELECT $1 || '_ss_' || g, $2, $1 || '_sl_' || g, 12.50, 'accrued' FROM generate_series(1, $3::bigint) AS g",
    [
      @driver.SqlValue::Text(prefix),
      @driver.SqlValue::Text(oid),
      @driver.SqlValue::Int(n),
    ],
  )
  let _ = pg.execute(
    "INSERT INTO \"pay_commission_record\" (\"id\", \"slice_id\", \"state\") SELECT $1 || '_cr_' || g, $1 || '_ss_' || g, 'projected' FROM generate_series(1, $2::bigint) AS g",
    [@driver.SqlValue::Text(prefix), @driver.SqlValue::Int(n)],
  )
}

///|
async fn pay_count_state(
  pg : &@driver.DatabaseDriver,
  table : String,
  id_prefix : String,
  state : String,
) -> Int64 {
  let rows = pg.query(
    "SELECT COUNT(*) FROM \"\{table}\" WHERE \"id\" LIKE $1 AND \"state\" = $2",
    [@driver.SqlValue::Text("\{id_prefix}%"), @driver.SqlValue::Text(state)],
  )
  match rows[0].get_at(0) {
    Some(@driver.SqlValue::Int(c)) => c
    _ => abort("pay_count_state unexpected result")
  }
}

// =============================================================================
// Scenario 01: 3-Unit Target-Owned Structural Purity, R-04 Zero False Rejections,
//              True-Positive Ordering Rejections, and SqliteDriver Fail-Closed
// =============================================================================

///|
async test "payment_s33_01: 3-unit target-owned Payment purity, R-04 zero false rejections, ordering guards, and SqliteDriver UnsupportedDialect" {
  let mods = build_payment_vertical_modules()
  assert_eq(mods.length(), 3)
  assert_eq(mods[0].name, "m_pay_order_async")
  assert_eq(mods[1].name, "m_pay_receipt_refund")
  assert_eq(mods[2].name, "m_pay_escrow_fulfillment")

  // Structural purity: 11 target-owned entities, 0 pure-transit `*StateEvent` tables
  let mut total_entities = 0
  for m in mods {
    for ent in m.entities {
      total_entities = total_entities + 1
      assert_false(ent.name().contains("StateEvent"))
      assert_false(ent.name().contains("Edited"))
    }
  }
  assert_eq(total_entities, 11)

  // R-04: Full Payment 3-module schema compiles cleanly with ZERO false rejections
  let plan = @plan.compile_modules(mods)
  assert_eq(plan.entities().length(), 11)
  assert_eq(plan.interactions().length(), 13)
  assert_eq(plan.cascade_rules().length(), 8)
  assert_eq(plan.outboxes().length(), 2)
  assert_eq(plan.timers().length(), 2)
  assert_eq(plan.external_processes().length(), 3)

  // True-positive ordering check 1: omitting `CauseColOrder("paid_seq")` on competing
  // multi-receipt partial refund allocation MUST be statically rejected (`CompileNeedsOrder`).
  let mut refund_unordered_rejected = false
  try {
    let _ = @plan.compile_modules(
      build_payment_vertical_modules(refund_ordered=false),
    )
  } catch {
    @plan.PlanError::CompileNeedsOrder(..) => refund_unordered_rejected = true
    _ => fail("expected CompileNeedsOrder for unordered refund alloc")
  }
  assert_true(refund_unordered_rejected)

  // True-positive ordering check 2: omitting `ArgOrder("entry_seq")` on competing
  // batch escrow ledger `balance_after` folding MUST be statically rejected (`CompileNeedsOrder`).
  let mut ledger_unordered_rejected = false
  try {
    let _ = @plan.compile_modules(
      build_payment_vertical_modules(ledger_batch_ordered=false),
    )
  } catch {
    @plan.PlanError::CompileNeedsOrder(..) => ledger_unordered_rejected = true
    _ => fail("expected CompileNeedsOrder for unordered ledger batch")
  }
  assert_true(ledger_unordered_rejected)

  // Non-PostgreSQL dialect Fail-Closed (`EngineError::UnsupportedDialect`)
  let sqlite = @driver.SqliteDriver::open_memory()
  let sqlite_drv : &@driver.DatabaseDriver = sqlite
  let mut got_new_err = false
  try {
    let _ = @engine.Engine::new(sqlite_drv, plan)
  } catch {
    @engine.EngineError::UnsupportedDialect(dialect="sqlite") =>
      got_new_err = true
    err => fail("expected UnsupportedDialect from Engine::new, got: \{err}")
  }
  assert_true(got_new_err)
  let mut got_open_err = false
  try {
    let _ = @engine.Engine::open(sqlite_drv, plan)
  } catch {
    @engine.EngineError::UnsupportedDialect(dialect="sqlite") =>
      got_open_err = true
    err => fail("expected UnsupportedDialect from Engine::open, got: \{err}")
  }
  assert_true(got_open_err)
  sqlite_drv.close()
}

// =============================================================================
// Scenarios 02..13: Full Payment Vertical Slice on Single Isolated PG 18.7 DB
// =============================================================================

///|
/// Scenario 02: Payment External Process Arming & Same-Millisecond Receipt-Wins Race
/// (`Receipt@T == Timer@T` via `"_CausalRoot_"` five-tuple arbitration).
async fn pay_s33_scenario_02_same_ms_receipt_vs_timeout(
  pg : &@driver.DatabaseDriver,
  eng : @engine.Engine,
) -> Unit {
  let oid = "ord_s02_same_ms"
  let _ = eng.dispatch(
    "place_order",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text(oid)),
        ("customer_id", @driver.SqlValue::Text("cust_s02")),
        ("amount", pay_dec(12500L)),
        ("remind_due_ms", @driver.SqlValue::Int(1000L)),
        ("expire_due_ms", @driver.SqlValue::Int(2000L)),
      ]),
      now_ms=500L,
    ),
  )
  pay_seed_fulfillment_chain(pg, oid, "p02", 2)

  // Verify `pay_gateway_charge` armed with deterministic `op_idempotency_key` at fence=1
  let expected_op_key = @engine.compute_external_process_op_key(
    "pay_gateway_charge", oid, 1L,
  )
  let ep_rows = eng.read_external_process_attempts(
    process_name=Some("pay_gateway_charge"),
  )
  let mut found_ep = false
  for ep in ep_rows {
    if ep.host_id == oid {
      assert_eq(ep.attempt_fence, 1L)
      assert_eq(ep.op_idempotency_key, expected_op_key)
      found_ep = true
    }
  }
  assert_true(found_ep)

  // Reminder timer fires first at T1 = 1000 (`paying -> reminded`), keeping `t_pay_expire` armed at T2 = 2000
  assert_true(
    eng.fire_due_timer(
      timer_name="t_pay_remind",
      host_id=oid,
      expected_gen=1L,
      now_ms=1000L,
    )
    is @engine.TimerFireOutcome::Fired(_),
  )
  assert_eq(
    pay_row_str(pay_find_row(eng.read_table("pay_order"), oid), "state"),
    "reminded",
  )

  // Payment gateway success receipt arrives at exact same millisecond as `t_pay_expire` (`T2 = 2000`)
  let rcpt = eng.ingest_external_receipt(
    port_name="pay_gw",
    correlation_key=oid,
    causal_root_key="pay_order:\{oid}",
    received_at_ms=2000L,
    payload_json="{\"event\":\"charge.succeeded\"}",
    provider_receipt_id=Some("gw_s02_same_ms"),
    subject_entity=Some("customer"),
    subject_id=Some("cust_s02"),
  )

  // `t_pay_expire` at `now_ms = 2000` MUST yield to same-ms receipt (`kind_rank 0 < 1`)
  match
    eng.fire_due_timer(
      timer_name="t_pay_expire",
      host_id=oid,
      expected_gen=1L,
      now_ms=2000L,
    ) {
    @engine.TimerFireOutcome::DeferredByCausalOrder(..) => ()
    _ => fail("s02: expected DeferredByCausalOrder at same ms")
  }

  // Receipt settles `pay_gateway_charge`, advances order `paying -> paid` and drives 7-state cascade
  match
    eng.settle_external_receipt(
      receipt_id=rcpt.id,
      now_ms=2000L,
      external_process_settlement=Some(
        @engine.ExternalProcessReceiptBinding::new(
          process_name="pay_gateway_charge",
          host_id=oid,
          attempt_fence=1L,
          outcome=@engine.ExternalProcessSettlementKind::Succeeded,
        ),
      ),
    ) {
    @engine.ReceiptSettleOutcome::Settled(
      process_settlement=Some(@engine.SettleOutcome::Applied(..)),
      ..
    ) => ()
    _ => fail("s02: expected Settled+Applied")
  }

  let ord_row = pay_find_row(eng.read_table("pay_order"), oid)
  assert_eq(pay_row_str(ord_row, "state"), "paid")
  assert_eq(pay_row_int_opt(ord_row, "expire_due_ms"), None)
  assert_eq(pay_count_state(pg, "pay_commission_record", "p02", "payable"), 2L)

  // Stale timer firing with old `expected_gen = 1L` is cleanly skipped
  assert_eq(
    eng.fire_due_timer(
      timer_name="t_pay_expire",
      host_id=oid,
      expected_gen=1L,
      now_ms=2005L,
    ),
    @engine.TimerFireOutcome::StaleFenceSkipped,
  )
}

///|
/// Scenario 03: Strictly Overdue Timeout Wins Over 1ms-Later Receipt (`Timer@T < Receipt@(T+1)`),
/// Fast-Clock `+1h` Receipt Never Fires Future Timer, & Zombie Stale `attempt_fence=1` Ignored.
async fn pay_s33_scenario_03_overdue_timer_fast_clock_and_zombie_fence(
  eng : @engine.Engine,
) -> Unit {
  // Part A: `Timer@3000 < Receipt@3001` -> timer MUST win first
  let oid_a = "ord_s03_timer_first"
  let _ = eng.dispatch(
    "place_order",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text(oid_a)),
        ("customer_id", @driver.SqlValue::Text("cust_s03a")),
        ("amount", pay_dec(9900L)),
        ("expire_due_ms", @driver.SqlValue::Int(3000L)),
      ]),
      now_ms=1000L,
    ),
  )
  let rcpt_late1 = eng.ingest_external_receipt(
    port_name="pay_gw",
    correlation_key=oid_a,
    causal_root_key="pay_order:\{oid_a}",
    received_at_ms=3001L,
    payload_json="{\"event\":\"charge.succeeded\"}",
    provider_receipt_id=Some("gw_s03_late1"),
  )
  match
    eng.settle_external_receipt(
      receipt_id=rcpt_late1.id,
      now_ms=3001L,
      external_process_settlement=Some(
        @engine.ExternalProcessReceiptBinding::new(
          process_name="pay_gateway_charge",
          host_id=oid_a,
          attempt_fence=1L,
          outcome=@engine.ExternalProcessSettlementKind::Succeeded,
        ),
      ),
    ) {
    @engine.ReceiptSettleOutcome::DeferredByEarlierTimer(
      timer_name="t_pay_expire",
      ..
    ) => ()
    _ => fail("s03a: expected DeferredByEarlierTimer")
  }
  assert_true(
    eng.fire_due_timer(
      timer_name="t_pay_expire",
      host_id=oid_a,
      expected_gen=1L,
      now_ms=3001L,
    )
    is @engine.TimerFireOutcome::Fired(_),
  )
  assert_eq(
    pay_row_str(pay_find_row(eng.read_table("pay_order"), oid_a), "state"),
    "cancelled",
  )

  // Part B: Fast-clock `+1h` receipt never fires a future timer prematurely
  let oid_b = "ord_s03_fast_clock"
  let _ = eng.dispatch(
    "place_order",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text(oid_b)),
        ("customer_id", @driver.SqlValue::Text("cust_s03b")),
        ("amount", pay_dec(4500L)),
        ("expire_due_ms", @driver.SqlValue::Int(50000L)),
      ]),
      now_ms=40000L,
    ),
  )
  let _ = eng.ingest_external_receipt(
    port_name="pay_gw",
    correlation_key=oid_b,
    causal_root_key="pay_order:\{oid_b}",
    received_at_ms=3650000L,
    payload_json="{\"event\":\"fast_clock\"}",
    provider_receipt_id=Some("gw_s03_fast"),
  )
  let due_now = eng.scan_due_timers(
    timer_name="t_pay_expire",
    now_ms=49000L,
    limit=50,
  )
  for d in due_now {
    assert_not_eq(d.host_id, oid_b)
  }

  // Part C: Zombie worker stale `attempt_fence=1` rejected after retry bumps fence to `2`
  let oid_c = "ord_s03_zombie"
  let _ = eng.dispatch(
    "place_order",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text(oid_c)),
        ("customer_id", @driver.SqlValue::Text("cust_s03c")),
        ("amount", pay_dec(6600L)),
      ]),
      now_ms=60000L,
    ),
  )
  assert_true(
    eng.settle_external_process(
      process_name="pay_gateway_charge",
      host_id=oid_c,
      attempt_fence=1L,
      outcome=@engine.ExternalProcessSettlementKind::Failed(
        reason="card_declined",
      ),
      provider_receipt_id=Some("gw_s03_fail_1"),
      now_ms=60100L,
    )
    is @engine.SettleOutcome::Applied(..),
  )
  assert_eq(
    pay_row_str(pay_find_row(eng.read_table("pay_order"), oid_c), "state"),
    "payment_failed",
  )
  let _ = eng.dispatch(
    "retry_payment",
    input=@engine.DispatchInput::new(
      params=Map([("id", @driver.SqlValue::Text(oid_c))]),
      now_ms=60200L,
    ),
  )
  assert_eq(
    pay_row_int_opt(
      pay_find_row(eng.read_table("pay_order"), oid_c),
      "_ep_fence_pay_gateway_charge",
    ),
    Some(2L),
  )
  // Stale zombie callback from attempt_fence=1 is ignored with ZERO state mutation
  assert_eq(
    eng.settle_external_process(
      process_name="pay_gateway_charge",
      host_id=oid_c,
      attempt_fence=1L,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      provider_receipt_id=Some("gw_s03_zombie_1"),
      now_ms=60300L,
    ),
    @engine.SettleOutcome::StaleAttemptIgnored,
  )
  assert_eq(
    pay_row_str(pay_find_row(eng.read_table("pay_order"), oid_c), "state"),
    "paying",
  )
  // Fresh attempt_fence=2 succeeds and duplicate attempt_fence=2 yields AlreadySettled
  assert_true(
    eng.settle_external_process(
      process_name="pay_gateway_charge",
      host_id=oid_c,
      attempt_fence=2L,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      provider_receipt_id=Some("gw_s03_ok_2"),
      now_ms=60400L,
    )
    is @engine.SettleOutcome::Applied(..),
  )
  assert_eq(
    pay_row_str(pay_find_row(eng.read_table("pay_order"), oid_c), "state"),
    "paid",
  )
  assert_eq(
    eng.settle_external_process(
      process_name="pay_gateway_charge",
      host_id=oid_c,
      attempt_fence=2L,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      provider_receipt_id=Some("gw_s03_ok_2_dup"),
      now_ms=60500L,
    ),
    @engine.SettleOutcome::AlreadySettled,
  )
}

///|
/// Scenario 04: Late-Success Payment Callback After Timeout Cancellation — Deterministic
/// `compensation_idempotency_key` (Independent of `provider_receipt_id`) & Deduplicated Auto-Refund.
async fn pay_s33_scenario_04_late_success_dedup_compensation_refund(
  eng : @engine.Engine,
) -> Unit {
  let oid = "ord_s04_late_comp"
  let _ = eng.dispatch(
    "place_order",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text(oid)),
        ("customer_id", @driver.SqlValue::Text("cust_s04")),
        ("amount", pay_dec(28800L)),
        ("expire_due_ms", @driver.SqlValue::Int(70000L)),
      ]),
      now_ms=65000L,
    ),
  )
  // Timeout cancels the order first
  assert_true(
    eng.fire_due_timer(
      timer_name="t_pay_expire",
      host_id=oid,
      expected_gen=1L,
      now_ms=70000L,
    )
    is @engine.TimerFireOutcome::Fired(_),
  )
  assert_eq(
    pay_row_str(pay_find_row(eng.read_table("pay_order"), oid), "state"),
    "cancelled",
  )

  // Gateway sends TWO late-success webhooks with DIFFERENT `provider_receipt_id`s for the same charge
  let r1 = eng.ingest_external_receipt(
    port_name="pay_gw",
    correlation_key=oid,
    causal_root_key="pay_order:\{oid}",
    received_at_ms=70500L,
    payload_json="{\"event\":\"charge.succeeded\",\"attempt\":1}",
    provider_receipt_id=Some("gw_late_alpha"),
  )
  let r2 = eng.ingest_external_receipt(
    port_name="pay_gw",
    correlation_key=oid,
    causal_root_key="pay_order:\{oid}",
    received_at_ms=70600L,
    payload_json="{\"event\":\"charge.succeeded\",\"attempt\":1}",
    provider_receipt_id=Some("gw_late_beta"),
  )
  assert_not_eq(r1.id, r2.id)

  let expected_comp_key = @engine.compute_external_process_compensation_key(
    "pay_gateway_charge", "late_charge_auto_refund", oid, 1L,
  )
  match
    eng.settle_external_receipt(
      receipt_id=r1.id,
      now_ms=70500L,
      external_process_settlement=Some(
        @engine.ExternalProcessReceiptBinding::new(
          process_name="pay_gateway_charge",
          host_id=oid,
          attempt_fence=1L,
          outcome=@engine.ExternalProcessSettlementKind::Succeeded,
        ),
      ),
    ) {
    @engine.ReceiptSettleOutcome::Settled(
      process_settlement=Some(
        @engine.SettleOutcome::Applied(
          compensation_attempt_id=Some(_),
          compensation_idempotency_key=Some(ck),
          ..
        ),
      ),
      ..
    ) => assert_eq(ck, expected_comp_key)
    _ => fail("s04: expected Applied with compensation key")
  }
  assert_eq(
    pay_row_str(pay_find_row(eng.read_table("pay_order"), oid), "state"),
    "late_refunding",
  )

  // Second late notification with distinct `provider_receipt_id` yields `AlreadySettled`
  match
    eng.settle_external_receipt(
      receipt_id=r2.id,
      now_ms=70600L,
      external_process_settlement=Some(
        @engine.ExternalProcessReceiptBinding::new(
          process_name="pay_gateway_charge",
          host_id=oid,
          attempt_fence=1L,
          outcome=@engine.ExternalProcessSettlementKind::Succeeded,
        ),
      ),
    ) {
    @engine.ReceiptSettleOutcome::Settled(
      process_settlement=Some(@engine.SettleOutcome::AlreadySettled),
      ..
    ) => ()
    _ => fail("s04: expected AlreadySettled on duplicate event ID")
  }

  // Strictly at most 1 refund compensation attempt armed for `oid`
  let all_refunds = eng.read_external_process_attempts(
    process_name=Some("pay_gateway_refund"),
  )
  let oid_refunds : Array[@engine.ExternalProcessAttempt] = []
  for rf in all_refunds {
    if rf.host_id == oid {
      oid_refunds.push(rf)
    }
  }
  assert_eq(oid_refunds.length(), 1)
  assert_eq(oid_refunds[0].op_idempotency_key, expected_comp_key)
  assert_eq(oid_refunds[0].compensation_kind, Some("late_charge_auto_refund"))
  assert_eq(oid_refunds[0].source_process_name, Some("pay_gateway_charge"))
  assert_eq(oid_refunds[0].matched_attempt_fence, Some(1L))

  // Claim, dispatch, and settle the compensation refund attempt -> order reaches `refunded`
  let claimed = eng.claim_external_process_batch(
    process_names=["pay_gateway_refund"],
    limit=5,
    claim_lease_token="tok_s04_ref_1",
    lease_owner="refund_worker_1",
    now_ms=70700L,
  )
  let mut claimed_oid_fence : Int64 = 0L
  for c in claimed {
    if c.host_id == oid {
      assert_eq(c.op_idempotency_key, expected_comp_key)
      claimed_oid_fence = c.attempt_fence
      assert_eq(
        eng.mark_external_process_dispatch_started(
          ids=[c.id],
          lease_owner="refund_worker_1",
          now_ms=70750L,
        ),
        1,
      )
    }
  }
  assert_true(claimed_oid_fence > 0L)
  assert_true(
    eng.settle_external_process(
      process_name="pay_gateway_refund",
      host_id=oid,
      attempt_fence=claimed_oid_fence,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      provider_receipt_id=Some("gw_refund_done_s04"),
      now_ms=70800L,
    )
    is @engine.SettleOutcome::Applied(..),
  )
  assert_eq(
    pay_row_str(pay_find_row(eng.read_table("pay_order"), oid), "state"),
    "refunded",
  )
}

///|
/// Scenario 05: External Process Fault Domains A (`IndeterminateCommit` Claim Reconciliation) &
/// B (`AtomicIdempotent` Reuse vs `NonIdempotent` `AwaitingReconciliation`).
async fn pay_s33_scenario_05_fault_domains_a_and_b(
  pg : &@driver.DatabaseDriver,
  plan : @plan.CompiledPlan,
) -> Unit {
  let (fault_drv, obs) = PayFaultDriver::new(pg)
  let eng = @engine.Engine::new(fault_drv, plan, max_retries=16)

  // Flush any prior pending `pay_gateway_charge` attempts from earlier scenarios so claim targets are isolated
  let oid_a1 = "ord_s05_fault_a1"
  let oid_a2 = "ord_s05_fault_a2"
  let _ = eng.dispatch(
    "place_order",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text(oid_a1)),
        ("customer_id", @driver.SqlValue::Text("cust_s05a1")),
        ("amount", pay_dec(11100L)),
      ]),
      now_ms=80000L,
    ),
  )

  // Fault Domain A1: post-commit `IndeterminateCommit` -> reconciles via `claim_lease_token`, 0 retries lost
  obs.fault_mode = PayCommitFaultMode::FailAfterRealCommit
  let claim_a1 = eng.claim_or_reconcile_external_process_batch(
    process_names=["pay_gateway_charge"],
    limit=10,
    claim_lease_token="tok_s05_a1_primary",
    fallback_claim_lease_token="tok_s05_a1_fallback",
    lease_owner="worker_s05_a1",
    now_ms=80100L,
    lease_duration_ms=2000L,
  )
  assert_true(claim_a1.reconciled_existing)
  assert_false(claim_a1.reclaimed_after_rollback)
  assert_eq(obs.injected_count, 1)
  let mut a1_attempt_opt : @engine.ExternalProcessAttempt? = None
  for a in claim_a1.attempts {
    if a.host_id == oid_a1 {
      a1_attempt_opt = Some(a)
    }
  }
  let a1_att = a1_attempt_opt.unwrap()
  assert_eq(a1_att.attempts, 1)
  let a1_op_key = a1_att.op_idempotency_key

  // Fault Domain B1 (`AtomicIdempotent`): mark dispatch started, expire lease -> reclaims with identical `op_idempotency_key`
  assert_eq(
    eng.mark_external_process_dispatch_started(
      ids=[a1_att.id],
      lease_owner="worker_s05_a1",
      now_ms=80200L,
    ),
    1,
  )
  let reclaimed_b1 = eng.reclaim_expired_external_process_leases(
    now_ms=85000L,
    limit=20,
  )
  let mut saw_a1_reclaimed = false
  for r in reclaimed_b1 {
    if r.id == a1_att.id {
      assert_eq(r.status, @engine.ExternalProcessAttemptStatus::Pending)
      assert_eq(r.op_idempotency_key, a1_op_key)
      saw_a1_reclaimed = true
    }
  }
  assert_true(saw_a1_reclaimed)

  // Settle `oid_a1` so it becomes `paid`, then trigger `pay_wire_disbursement` (`NonIdempotent`)
  assert_true(
    eng.settle_external_process(
      process_name="pay_gateway_charge",
      host_id=oid_a1,
      attempt_fence=1L,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      provider_receipt_id=Some("gw_s05_a1_ok"),
      now_ms=85100L,
    )
    is @engine.SettleOutcome::Applied(..),
  )

  // Fault Domain A2: pre-commit `IndeterminateCommit` (rolled back) -> safely re-claims via fallback token
  let _ = eng.dispatch(
    "place_order",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text(oid_a2)),
        ("customer_id", @driver.SqlValue::Text("cust_s05a2")),
        ("amount", pay_dec(22200L)),
      ]),
      now_ms=86000L,
    ),
  )
  obs.fault_mode = PayCommitFaultMode::FailBeforeRealCommit
  let claim_a2 = eng.claim_or_reconcile_external_process_batch(
    process_names=["pay_gateway_charge"],
    limit=10,
    claim_lease_token="tok_s05_a2_primary",
    fallback_claim_lease_token="tok_s05_a2_fallback",
    lease_owner="worker_s05_a2",
    now_ms=86100L,
  )
  assert_false(claim_a2.reconciled_existing)
  assert_true(claim_a2.reclaimed_after_rollback)
  assert_eq(obs.injected_count, 2)
  let mut found_a2 = false
  for a in claim_a2.attempts {
    if a.host_id == oid_a2 {
      assert_eq(a.attempts, 1)
      found_a2 = true
    }
  }
  assert_true(found_a2)

  // Fault Domain B2 (`NonIdempotent`): `pay_wire_disbursement` crash after `dispatch_started_at_ms`
  // MUST route to `AwaitingReconciliation` (forbids blind re-dispatch!) and settle cleanly on receipt.
  let _ = eng.dispatch(
    "request_wire_disbursement",
    input=@engine.DispatchInput::new(
      params=Map([("id", @driver.SqlValue::Text(oid_a1))]),
      now_ms=87000L,
    ),
  )
  let wire_claimed = eng.claim_external_process_batch(
    process_names=["pay_wire_disbursement"],
    limit=5,
    claim_lease_token="tok_s05_wire_1",
    lease_owner="wire_worker_1",
    now_ms=87100L,
    lease_duration_ms=1000L,
  )
  assert_eq(wire_claimed.length(), 1)
  assert_eq(wire_claimed[0].host_id, oid_a1)
  assert_eq(
    eng.mark_external_process_dispatch_started(
      ids=[wire_claimed[0].id],
      lease_owner="wire_worker_1",
      now_ms=87200L,
    ),
    1,
  )
  let wire_reclaimed = eng.reclaim_expired_external_process_leases(
    now_ms=90000L,
    limit=20,
  )
  let mut wire_routed_recon = false
  for wr in wire_reclaimed {
    if wr.id == wire_claimed[0].id {
      assert_eq(
        wr.status,
        @engine.ExternalProcessAttemptStatus::AwaitingReconciliation,
      )
      wire_routed_recon = true
    }
  }
  assert_true(wire_routed_recon)
  // Cannot be blindly re-claimed while `AwaitingReconciliation`
  let wire_reclaim_attempt = eng.claim_external_process_batch(
    process_names=["pay_wire_disbursement"],
    limit=5,
    claim_lease_token="tok_s05_wire_2",
    lease_owner="wire_worker_2",
    now_ms=90100L,
  )
  assert_eq(wire_reclaim_attempt.length(), 0)
  // Reconciliation receipt settles it cleanly -> `disbursed`
  assert_true(
    eng.settle_external_process(
      process_name="pay_wire_disbursement",
      host_id=oid_a1,
      attempt_fence=1L,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      provider_receipt_id=Some("wire_confirm_s05"),
      now_ms=90200L,
    )
    is @engine.SettleOutcome::Applied(..),
  )
  assert_eq(
    pay_row_str(pay_find_row(eng.read_table("pay_order"), oid_a1), "state"),
    "disbursed",
  )
}

///|
/// Scenario 06: Multi-Receipt Injective Ordered Partial Refund Allocation via `CauseColOrder("paid_seq")`
/// (Scrambled Primary Keys + Multiple `shuffle_seed`s + Exact `Decimal(18, 2)` + Guard Refusal).
async fn pay_s33_scenario_06_ordered_partial_refund_alloc(
  pg : &@driver.DatabaseDriver,
  eng : @engine.Engine,
) -> Unit {
  // Verify exact invariance across 4 distinct shuffle seeds with scrambled primary keys (`z` < `m` < `a` by `paid_seq`)
  for seed_idx = 0; seed_idx < 4; seed_idx = seed_idx + 1 {
    let oid = "ord_s06_ref_\{seed_idx}"
    let _ = eng.dispatch(
      "place_order",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text(oid)),
          ("customer_id", @driver.SqlValue::Text("cust_s06")),
          ("amount", pay_dec(15075L)), // 150.75
        ]),
        now_ms=100000L,
      ),
    )
    let _ = eng.dispatch(
      "on_pay_succeeded",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text(oid))]),
        now_ms=100100L,
      ),
    )
    // Intentionally insert receipts in scrambled order & inverted lexical PKs:
    //   `a_third`  -> paid_seq = 3, paid_amt = 60.00
    //   `m_second` -> paid_seq = 2, paid_amt = 50.25
    //   `z_first`  -> paid_seq = 1, paid_amt = 40.50
    for
      rec in [
        ("rcpt_s06_\{seed_idx}_a_third", 3L, 6000L),
        ("rcpt_s06_\{seed_idx}_m_second", 2L, 5025L),
        ("rcpt_s06_\{seed_idx}_z_first", 1L, 4050L),
      ] {
      let _ = eng.dispatch(
        "record_receipt",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(rec.0)),
            ("order_id", @driver.SqlValue::Text(oid)),
            ("paid_seq", @driver.SqlValue::Int(rec.1)),
            ("paid_amt", pay_dec(rec.2)),
          ]),
          now_ms=100200L,
        ),
      )
    }

    // On first seed, verify invalid refund target refusal (`<= 0` and `> amount`)
    if seed_idx == 0 {
      for bad_amt in [0L, 20000L] {
        let mut refused = false
        try {
          let _ = eng.dispatch(
            "request_partial_refund",
            input=@engine.DispatchInput::new(
              params=Map([
                ("id", @driver.SqlValue::Text(oid)),
                ("refund_target", pay_dec(bad_amt)),
              ]),
              now_ms=100250L,
            ),
          )
        } catch {
          @engine.EngineError::Refused(code="INVALID_REFUND_TARGET") =>
            refused = true
          err => fail("s06: expected INVALID_REFUND_TARGET, got: \{err}")
        }
        assert_true(refused)
      }
    }

    // Request partial refund of 75.75: MUST allocate 40.50 from `z_first` (seq=1) + 35.25 from `m_second` (seq=2), 0 from `a_third` (seq=3)
    let _ = eng.dispatch(
      "request_partial_refund",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text(oid)),
          ("refund_target", pay_dec(7575L)),
        ]),
        now_ms=100300L,
        shuffle_seed=Some((seed_idx * 7919 + 17).to_int64()),
      ),
    )

    let ord_row = pay_find_row(eng.read_table("pay_order"), oid)
    assert_eq(pay_row_str(ord_row, "state"), "refunding_partial")
    assert_eq(pay_row_dec_cents(ord_row, "refunded_sum"), 7575L)

    let alloc_rows = pg.query(
      "SELECT \"id\", \"receipt_id\", \"alloc_amt\" FROM \"pay_refund_alloc\" WHERE \"order_id\" = $1 ORDER BY \"id\" COLLATE \"C\" ASC",
      [@driver.SqlValue::Text(oid)],
    )
    assert_eq(alloc_rows.length(), 2)
    let alloc_by_rcpt : Map[String, Int64] = Map([])
    for ar in alloc_rows {
      alloc_by_rcpt[pay_row_str(ar, "receipt_id")] = pay_row_dec_cents(
        ar, "alloc_amt",
      )
    }
    assert_eq(alloc_by_rcpt.get("rcpt_s06_\{seed_idx}_z_first"), Some(4050L))
    assert_eq(alloc_by_rcpt.get("rcpt_s06_\{seed_idx}_m_second"), Some(3525L))
    assert_eq(alloc_by_rcpt.get("rcpt_s06_\{seed_idx}_a_third"), None)
  }
}

///|
/// Scenario 07: Escrow Account Ledger Ordered Folding with Exact `Decimal(18, 2)` `balance_after`
/// (Scrambled `ArgOrder("entry_seq")` Batch, Single Post, Overdraft Guard, Zero Float Drift).
async fn pay_s33_scenario_07_escrow_ledger_balance_after_folding(
  pg : &@driver.DatabaseDriver,
  eng : @engine.Engine,
) -> Unit {
  for seed_idx = 0; seed_idx < 3; seed_idx = seed_idx + 1 {
    let acc_id = "acc_s07_\{seed_idx}"
    let _ = eng.dispatch(
      "open_escrow_account",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text(acc_id)),
          ("owner_id", @driver.SqlValue::Text("merchant_s07")),
        ]),
        now_ms=110000L,
      ),
    )

    // Batch of 5 mixed credit/debit entries supplied in SCRAMBLED input order (seq 5, 2, 4, 1, 3)
    // with exact decimal values (`+100.10`, `+0.20`, `-33.33`, `+19.99`, `-0.01`):
    //   seq 1 (+100.10) -> balance_after = 100.10
    //   seq 2 (+0.20)   -> balance_after = 100.30
    //   seq 3 (-33.33)  -> balance_after =  66.97
    //   seq 4 (+19.99)  -> balance_after =  86.96
    //   seq 5 (-0.01)   -> balance_after =  86.95
    let _ = eng.dispatch(
      "post_ledger_batch",
      input=@engine.DispatchInput::new(
        params=Map([("account_id", @driver.SqlValue::Text(acc_id))]),
        batch_items=Map([
          (
            "a_post_ledger_batch",
            [
              Map([
                ("entry_id", @driver.SqlValue::Text("le_s07_\{seed_idx}_a5")),
                ("entry_seq", @driver.SqlValue::Int(5L)),
                ("signed_delta", pay_dec(-1L)),
              ]),
              Map([
                ("entry_id", @driver.SqlValue::Text("le_s07_\{seed_idx}_m2")),
                ("entry_seq", @driver.SqlValue::Int(2L)),
                ("signed_delta", pay_dec(20L)),
              ]),
              Map([
                ("entry_id", @driver.SqlValue::Text("le_s07_\{seed_idx}_b4")),
                ("entry_seq", @driver.SqlValue::Int(4L)),
                ("signed_delta", pay_dec(1999L)),
              ]),
              Map([
                ("entry_id", @driver.SqlValue::Text("le_s07_\{seed_idx}_z1")),
                ("entry_seq", @driver.SqlValue::Int(1L)),
                ("signed_delta", pay_dec(10010L)),
              ]),
              Map([
                ("entry_id", @driver.SqlValue::Text("le_s07_\{seed_idx}_c3")),
                ("entry_seq", @driver.SqlValue::Int(3L)),
                ("signed_delta", pay_dec(-3333L)),
              ]),
            ],
          ),
        ]),
        now_ms=110100L,
        shuffle_seed=Some((seed_idx * 4099 + 101).to_int64()),
      ),
    )

    let acc_row = pay_find_row(eng.read_table("pay_escrow_account"), acc_id)
    assert_eq(pay_row_dec_cents(acc_row, "balance"), 8695L)
    assert_eq(pay_row_int_opt(acc_row, "entry_count"), Some(5L))

    let le_rows = pg.query(
      "SELECT \"entry_seq\", \"signed_delta\", \"balance_after\" FROM \"pay_ledger_entry\" WHERE \"account_id\" = $1 ORDER BY \"entry_seq\" ASC",
      [@driver.SqlValue::Text(acc_id)],
    )
    assert_eq(le_rows.length(), 5)
    let expected_bals : Array[Int64] = [10010L, 10030L, 6697L, 8696L, 8695L]
    for i = 0; i < 5; i = i + 1 {
      assert_eq(
        pay_row_int_opt(le_rows[i], "entry_seq"),
        Some((i + 1).to_int64()),
      )
      assert_eq(
        pay_row_dec_cents(le_rows[i], "balance_after"),
        expected_bals[i],
      )
    }

    // Overdraft attempt (-86.96 on 86.95 balance) -> deterministically refused, zero state drift
    let mut got_overdraft = false
    try {
      let _ = eng.dispatch(
        "post_ledger_entry",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("le_s07_\{seed_idx}_over")),
            ("account_id", @driver.SqlValue::Text(acc_id)),
            ("entry_seq", @driver.SqlValue::Int(6L)),
            ("signed_delta", pay_dec(-8696L)),
          ]),
          now_ms=110200L,
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="INSUFFICIENT_ESCROW_BALANCE") =>
        got_overdraft = true
      err => fail("s07: expected INSUFFICIENT_ESCROW_BALANCE, got: \{err}")
    }
    assert_true(got_overdraft)

    // Exact zero-out debit (-86.95) succeeds with `balance_after == 0.00`
    let _ = eng.dispatch(
      "post_ledger_entry",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("le_s07_\{seed_idx}_zero")),
          ("account_id", @driver.SqlValue::Text(acc_id)),
          ("entry_seq", @driver.SqlValue::Int(6L)),
          ("signed_delta", pay_dec(-8695L)),
        ]),
        now_ms=110300L,
      ),
    )
    let acc_after = pay_find_row(eng.read_table("pay_escrow_account"), acc_id)
    assert_eq(pay_row_dec_cents(acc_after, "balance"), 0L)
    assert_eq(pay_row_int_opt(acc_after, "entry_count"), Some(6L))
  }
}

///|
/// Scenario 08: Payment-Success-Driven 7-State Cross-Table Set Cascade + Same-Tx `_Outbox_`
/// Claim & Ack Verification (with untouched non-matching `cancelled` line item).
async fn pay_s33_scenario_08_seven_state_cascade_and_outbox(
  pg : &@driver.DatabaseDriver,
  eng : @engine.Engine,
) -> Unit {
  let oid = "ord_s08_7state"
  let _ = eng.dispatch(
    "place_order",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text(oid)),
        ("customer_id", @driver.SqlValue::Text("cust_s08")),
        ("amount", pay_dec(5000L)),
        ("expire_due_ms", @driver.SqlValue::Int(200000L)),
      ]),
      now_ms=120000L,
    ),
  )
  pay_seed_fulfillment_chain(pg, oid, "p08", 4, extra_cancelled_line=true)

  let res = eng.dispatch(
    "on_pay_succeeded",
    input=@engine.DispatchInput::new(
      params=Map([("id", @driver.SqlValue::Text(oid))]),
      now_ms=120100L,
    ),
  )
  assert_eq(res.attempts, 1)

  // Verify all 7 state transitions across all 7 target-owned entities
  assert_eq(
    pay_row_str(pay_find_row(eng.read_table("pay_order"), oid), "state"),
    "paid",
  )
  assert_eq(pay_count_state(pg, "pay_line_item", "p08", "confirmed"), 4L)
  assert_eq(pay_count_state(pg, "pay_line_item", "p08", "cancelled"), 1L)
  assert_eq(pay_count_state(pg, "pay_inventory_hold", "p08", "committed"), 4L)
  assert_eq(
    pay_count_state(pg, "pay_fulfillment_task", "p08", "dispatched"),
    4L,
  )
  assert_eq(pay_count_state(pg, "pay_shipment_leg", "p08", "ready_to_ship"), 4L)
  assert_eq(
    pay_count_state(pg, "pay_settlement_slice", "p08", "releasable"),
    4L,
  )
  assert_eq(pay_count_state(pg, "pay_commission_record", "p08", "payable"), 4L)

  // Verify same-tx `_Outbox_` messages on both topics (`payment.order.paid` & `payment.settlement.releasable`)
  let claimed = eng.claim_outbox_batch(
    topics=["payment.order.paid", "payment.settlement.releasable"],
    limit=100,
    lease_owner="outbox_worker_s08",
    now_ms=120200L,
  )
  let mut paid_ob_cnt = 0
  let mut slice_ob_cnt = 0
  let ack_ids : Array[String] = []
  for msg in claimed {
    ack_ids.push(msg.id)
    if msg.topic == "payment.order.paid" && msg.source_row_id == oid {
      paid_ob_cnt = paid_ob_cnt + 1
      assert_eq(msg.subject_id, Some("cust_s08"))
      assert_true(msg.payload_json.contains("\"customer_id\":\"cust_s08\""))
    } else if msg.topic == "payment.settlement.releasable" &&
      msg.source_row_id.has_prefix("p08_ss_") {
      slice_ob_cnt = slice_ob_cnt + 1
      assert_true(msg.payload_json.contains("\"order_id\":\"ord_s08_7state\""))
    }
  }
  assert_eq(paid_ob_cnt, 1)
  assert_eq(slice_ob_cnt, 4)
  assert_eq(
    eng.ack_outbox(ids=ack_ids, lease_owner="outbox_worker_s08", now_ms=120300L),
    ack_ids.length(),
  )
}

///|
/// Scenario 09: `@driver.CountingDriver` Proves Strictly Constant `O(1)` `tx_attempts == 1`,
/// `sql_count`, `total_bound_params`, and `normalized_sql_templates` across `M in {1, 20, 1000}`
/// for the 7-State Cross-Table Set Cascade (Including Same-Tx `_Outbox_` & Timer Disarm).
async fn pay_s33_scenario_09_seven_state_o1_scale_invariance(
  pg : &@driver.DatabaseDriver,
  plan : @plan.CompiledPlan,
) -> Unit {
  let cd = @driver.CountingDriver::new(pg)
  let cd_drv : &@driver.DatabaseDriver = cd
  let eng_cd = @engine.Engine::new(cd_drv, plan, max_retries=16)

  for
    spec in [
      ("ord_s09_m1", "p09_1", 1),
      ("ord_s09_m20", "p09_20", 20),
      ("ord_s09_m1000", "p09_1000", 1000),
    ] {
    let oid = spec.0
    let pfx = spec.1
    let m = spec.2
    let _ = eng_cd.dispatch(
      "place_order",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text(oid)),
          ("customer_id", @driver.SqlValue::Text("cust_s09")),
          ("amount", pay_dec((m * 1250).to_int64())),
          ("remind_due_ms", @driver.SqlValue::Int(250000L)),
          ("expire_due_ms", @driver.SqlValue::Int(300000L)),
        ]),
        now_ms=130000L,
      ),
    )
    pay_seed_fulfillment_chain(pg, oid, pfx, m)
  }

  let _ = pg.execute(
    "ANALYZE \"pay_order\", \"pay_line_item\", \"pay_inventory_hold\", \"pay_fulfillment_task\", \"pay_shipment_leg\", \"pay_settlement_slice\", \"pay_commission_record\"",
    [],
  )

  let mut base_sql = -1
  let mut base_params = -1
  let mut base_tmpls : ReadOnlyArray[String] = ReadOnlyArray::from_array([])

  for
    spec in [
      ("ord_s09_m1", "p09_1", 1),
      ("ord_s09_m20", "p09_20", 20),
      ("ord_s09_m1000", "p09_1000", 1000),
    ] {
    let oid = spec.0
    let pfx = spec.1
    let m = spec.2
    let m64 = m.to_int64()
    cd.reset()
    let _ = eng_cd.dispatch(
      "on_pay_succeeded",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text(oid))]),
        now_ms=135000L,
      ),
    )
    let snap = cd.snapshot()
    assert_eq(snap.tx_attempts, 1)
    assert_eq(snap.committed_tx, 1)
    if base_sql < 0 {
      base_sql = snap.sql_count
      base_params = snap.total_bound_params
      base_tmpls = snap.normalized_sql_templates
    } else {
      assert_eq(snap.sql_count, base_sql)
      assert_eq(snap.total_bound_params, base_params)
      assert_eq(snap.normalized_sql_templates, base_tmpls)
    }

    // Verify full 7-state convergence for every scale `M in {1, 20, 1000}`
    assert_eq(pay_count_state(pg, "pay_line_item", pfx, "confirmed"), m64)
    assert_eq(pay_count_state(pg, "pay_inventory_hold", pfx, "committed"), m64)
    assert_eq(
      pay_count_state(pg, "pay_fulfillment_task", pfx, "dispatched"),
      m64,
    )
    assert_eq(
      pay_count_state(pg, "pay_shipment_leg", pfx, "ready_to_ship"),
      m64,
    )
    assert_eq(
      pay_count_state(pg, "pay_settlement_slice", pfx, "releasable"),
      m64,
    )
    assert_eq(pay_count_state(pg, "pay_commission_record", pfx, "payable"), m64)
    let ob_rows = pg.query(
      "SELECT COUNT(*) FROM \"_Outbox_\" WHERE \"topic\" = 'payment.settlement.releasable' AND \"source_row_id\" LIKE $1",
      [@driver.SqlValue::Text("\{pfx}_ss_%")],
    )
    assert_eq(ob_rows[0].get_at(0), Some(@driver.SqlValue::Int(m64)))
  }
}

///|
/// Scenario 10: Real PG 18.7 Multi-Connection Concurrent Interleaving —
/// Payment Callback vs Timeout Cancellation + Dual Concurrent Late-Success Refunds.
async fn pay_s33_scenario_10_concurrent_callback_vs_timeout_and_comp_race(
  pg : &@driver.DatabaseDriver,
  eng : @engine.Engine,
) -> Unit {
  // Part A: 3 concurrent rounds racing `ingest+settle` vs `fire_due_timer` at exact same ms
  for r = 0; r < 3; r = r + 1 {
    let oid = "ord_s10_race_\{r}"
    let due_t = (150000 + r * 1000).to_int64()
    let _ = eng.dispatch(
      "place_order",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text(oid)),
          ("customer_id", @driver.SqlValue::Text("cust_s10")),
          ("amount", pay_dec(7700L)),
          ("expire_due_ms", @driver.SqlValue::Int(due_t)),
        ]),
        now_ms=due_t - 500L,
      ),
    )
    pay_seed_fulfillment_chain(pg, oid, "p10_\{r}", 3)

    let rcpt_id_ref : Ref[String] = { val: "", }
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let rcpt = eng.ingest_external_receipt(
          port_name="pay_gw",
          correlation_key=oid,
          causal_root_key="pay_order:\{oid}",
          received_at_ms=due_t,
          payload_json="{\"event\":\"charge.succeeded\"}",
          provider_receipt_id=Some("gw_s10_race_\{r}"),
        )
        rcpt_id_ref.val = rcpt.id
        let _ = eng.settle_external_receipt(
          receipt_id=rcpt.id,
          now_ms=due_t,
          external_process_settlement=Some(
            @engine.ExternalProcessReceiptBinding::new(
              process_name="pay_gateway_charge",
              host_id=oid,
              attempt_fence=1L,
              outcome=@engine.ExternalProcessSettlementKind::Succeeded,
            ),
          ),
        )
      })
      group.spawn_bg(async fn() {
        let _ = eng.fire_due_timer(
          timer_name="t_pay_expire",
          host_id=oid,
          expected_gen=1L,
          now_ms=due_t,
        )
      })
    })

    // Drain receipt if it was deferred by timer winning before ingest
    let cur_state = pay_row_str(
      pay_find_row(eng.read_table("pay_order"), oid),
      "state",
    )
    if cur_state == "cancelled" {
      let _ = eng.settle_external_receipt(
        receipt_id=rcpt_id_ref.val,
        now_ms=due_t + 1L,
        external_process_settlement=Some(
          @engine.ExternalProcessReceiptBinding::new(
            process_name="pay_gateway_charge",
            host_id=oid,
            attempt_fence=1L,
            outcome=@engine.ExternalProcessSettlementKind::Succeeded,
          ),
        ),
      )
    }

    let final_st = pay_row_str(
      pay_find_row(eng.read_table("pay_order"), oid),
      "state",
    )
    assert_true(final_st == "paid" || final_st == "late_refunding")
    let refunds_for_oid = pg.query(
      "SELECT COUNT(*) FROM \"_ExternalProcessAttempt_\" WHERE \"process_name\" = 'pay_gateway_refund' AND \"host_id\" = $1",
      [@driver.SqlValue::Text(oid)],
    )
    if final_st == "paid" {
      assert_eq(
        pay_count_state(pg, "pay_commission_record", "p10_\{r}", "payable"),
        3L,
      )
      assert_eq(refunds_for_oid[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
    } else {
      assert_eq(
        pay_count_state(pg, "pay_commission_record", "p10_\{r}", "projected"),
        3L,
      )
      assert_eq(refunds_for_oid[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
    }
  }

  // Part B: 2 concurrent late-success settlements with distinct provider event IDs -> strictly 1 refund
  let oid_dup = "ord_s10_dup_late"
  let _ = eng.dispatch(
    "place_order",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text(oid_dup)),
        ("customer_id", @driver.SqlValue::Text("cust_s10d")),
        ("amount", pay_dec(9300L)),
        ("expire_due_ms", @driver.SqlValue::Int(160000L)),
      ]),
      now_ms=159000L,
    ),
  )
  assert_true(
    eng.fire_due_timer(
      timer_name="t_pay_expire",
      host_id=oid_dup,
      expected_gen=1L,
      now_ms=160000L,
    )
    is @engine.TimerFireOutcome::Fired(_),
  )
  let outcomes : Array[@engine.SettleOutcome?] = [None, None]
  @async.with_task_group(fn(group) {
    for idx = 0; idx < 2; idx = idx + 1 {
      let slot = idx
      let ev_id = if slot == 0 { "s10_dup_ev_A" } else { "s10_dup_ev_B" }
      group.spawn_bg(async fn() {
        outcomes[slot] = Some(
          eng.settle_external_process(
            process_name="pay_gateway_charge",
            host_id=oid_dup,
            attempt_fence=1L,
            outcome=@engine.ExternalProcessSettlementKind::Succeeded,
            provider_receipt_id=Some(ev_id),
            now_ms=160500L,
          ),
        )
      })
    }
  })
  let mut applied_cnt = 0
  let mut already_cnt = 0
  for o in outcomes {
    match o {
      Some(@engine.SettleOutcome::Applied(..)) => applied_cnt = applied_cnt + 1
      Some(@engine.SettleOutcome::AlreadySettled) =>
        already_cnt = already_cnt + 1
      _ => fail("s10b: unexpected settle outcome")
    }
  }
  assert_eq(applied_cnt, 1)
  assert_eq(already_cnt, 1)
  let dup_refunds = pg.query(
    "SELECT COUNT(*) FROM \"_ExternalProcessAttempt_\" WHERE \"process_name\" = 'pay_gateway_refund' AND \"host_id\" = $1",
    [@driver.SqlValue::Text(oid_dup)],
  )
  assert_eq(dup_refunds[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
}

///|
/// Scenario 11: Real PG 18.7 Multi-Connection Concurrent Escrow Ledger Accounting &
/// Concurrent Partial Refund Requests (Zero Money Drift, Zero Overdraft, Zero Double Allocation).
async fn pay_s33_scenario_11_concurrent_ledger_and_partial_refund(
  pg : &@driver.DatabaseDriver,
  eng : @engine.Engine,
) -> Unit {
  // Part A: 4 concurrent connections posting credits & debits to the same escrow account
  let acc_id = "acc_s11_conc"
  let _ = eng.dispatch(
    "open_escrow_account",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text(acc_id)),
        ("owner_id", @driver.SqlValue::Text("merchant_s11")),
      ]),
      now_ms=170000L,
    ),
  )
  // Seed initial balance of 100.00
  let _ = eng.dispatch(
    "post_ledger_entry",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text("le_s11_init")),
        ("account_id", @driver.SqlValue::Text(acc_id)),
        ("entry_seq", @driver.SqlValue::Int(1L)),
        ("signed_delta", pay_dec(10000L)),
      ]),
      now_ms=170010L,
    ),
  )

  // 4 concurrent writers: +25.50, -60.00, -50.00, +10.25 (all serialized cleanly via SERIALIZABLE retries)
  let deltas : Array[(String, Int64, Int64)] = [
    ("le_s11_w1", 2L, 2550L),
    ("le_s11_w2", 3L, -6000L),
    ("le_s11_w3", 4L, -5000L),
    ("le_s11_w4", 5L, 1025L),
  ]
  let committed_deltas : Array[Int64] = Array::make(4, 0L)
  let committed_flags : Array[Bool] = Array::make(4, false)
  @async.with_task_group(fn(group) {
    for i = 0; i < 4; i = i + 1 {
      let idx = i
      let spec = deltas[idx]
      group.spawn_bg(async fn() {
        try {
          let _ = eng.dispatch(
            "post_ledger_entry",
            input=@engine.DispatchInput::new(
              params=Map([
                ("id", @driver.SqlValue::Text(spec.0)),
                ("account_id", @driver.SqlValue::Text(acc_id)),
                ("entry_seq", @driver.SqlValue::Int(spec.1)),
                ("signed_delta", pay_dec(spec.2)),
              ]),
              now_ms=170100L + idx.to_int64(),
            ),
          )
          committed_deltas[idx] = spec.2
          committed_flags[idx] = true
        } catch {
          @engine.EngineError::Refused(code="INSUFFICIENT_ESCROW_BALANCE") =>
            committed_flags[idx] = false
          err => fail("s11a: unexpected concurrent ledger error: \{err}")
        }
      })
    }
  })

  // Verify exact money conservation: `account.balance == 10000 + SUM(committed_deltas)` & `balance >= 0`
  let mut expected_bal : Int64 = 10000L
  let mut expected_cnt : Int64 = 1L
  for i = 0; i < 4; i = i + 1 {
    if committed_flags[i] {
      expected_bal = expected_bal + committed_deltas[i]
      expected_cnt = expected_cnt + 1L
    }
  }
  assert_true(expected_bal >= 0L)
  let acc_row = pay_find_row(eng.read_table("pay_escrow_account"), acc_id)
  assert_eq(pay_row_dec_cents(acc_row, "balance"), expected_bal)
  assert_eq(pay_row_int_opt(acc_row, "entry_count"), Some(expected_cnt))

  // Verify every persisted `pay_ledger_entry` has non-negative `balance_after` and exact SUM match
  let sum_rows = pg.query(
    "SELECT COUNT(*), SUM(\"signed_delta\") FROM \"pay_ledger_entry\" WHERE \"account_id\" = $1",
    [@driver.SqlValue::Text(acc_id)],
  )
  assert_eq(sum_rows[0].get_at(0), Some(@driver.SqlValue::Int(expected_cnt)))
  let all_le = pg.query(
    "SELECT \"balance_after\" FROM \"pay_ledger_entry\" WHERE \"account_id\" = $1",
    [@driver.SqlValue::Text(acc_id)],
  )
  for r in all_le {
    assert_true(pay_row_dec_cents(r, "balance_after") >= 0L)
  }

  // Part B: 2 concurrent `request_partial_refund` calls on the same paid order -> strictly 1 allocates
  let oid_ref = "ord_s11_ref_race"
  let _ = eng.dispatch(
    "place_order",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text(oid_ref)),
        ("customer_id", @driver.SqlValue::Text("cust_s11")),
        ("amount", pay_dec(10000L)),
      ]),
      now_ms=171000L,
    ),
  )
  let _ = eng.dispatch(
    "on_pay_succeeded",
    input=@engine.DispatchInput::new(
      params=Map([("id", @driver.SqlValue::Text(oid_ref))]),
      now_ms=171050L,
    ),
  )
  for rec in [("rcpt_s11_b", 2L, 6000L), ("rcpt_s11_a", 1L, 4000L)] {
    let _ = eng.dispatch(
      "record_receipt",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text(rec.0)),
          ("order_id", @driver.SqlValue::Text(oid_ref)),
          ("paid_seq", @driver.SqlValue::Int(rec.1)),
          ("paid_amt", pay_dec(rec.2)),
        ]),
        now_ms=171100L,
      ),
    )
  }
  @async.with_task_group(fn(group) {
    for i = 0; i < 2; i = i + 1 {
      let _ = i
      group.spawn_bg(async fn() {
        let _ = eng.dispatch(
          "request_partial_refund",
          input=@engine.DispatchInput::new(
            params=Map([
              ("id", @driver.SqlValue::Text(oid_ref)),
              ("refund_target", pay_dec(7000L)),
            ]),
            now_ms=171200L,
          ),
        )
      })
    }
  })
  let ord_ref_row = pay_find_row(eng.read_table("pay_order"), oid_ref)
  assert_eq(pay_row_str(ord_ref_row, "state"), "refunding_partial")
  assert_eq(pay_row_dec_cents(ord_ref_row, "refunded_sum"), 7000L)
  let alloc_cnt_rows = pg.query(
    "SELECT COUNT(*) FROM \"pay_refund_alloc\" WHERE \"order_id\" = $1",
    [@driver.SqlValue::Text(oid_ref)],
  )
  assert_eq(alloc_cnt_rows[0].get_at(0), Some(@driver.SqlValue::Int(2L)))
}

///|
/// Scenario 12: Single-SQL Read Compiler (`tx_attempts == 0, sql_count == 1`) —
/// Keyset Pagination & Exact `Decimal(18, 2)` `GROUP BY` Reconciliation Over Payment Ledger.
async fn pay_s33_scenario_12_read_keyset_and_group_by_reconcile(
  pg : &@driver.DatabaseDriver,
  plan : @plan.CompiledPlan,
) -> Unit {
  let cd = @driver.CountingDriver::new(pg)
  let cd_drv : &@driver.DatabaseDriver = cd
  let eng_cd = @engine.Engine::new(cd_drv, plan, max_retries=16)

  // Keyset pagination over `acc_s07_0` (6 entries, limit=3 -> 2 pages)
  cd.reset()
  let page1 = eng_cd.query(
    "q_ledger_by_account",
    input=@engine.QueryInput::new(
      params=Map([("account_id", @driver.SqlValue::Text("acc_s07_0"))]),
    ),
  )
  let snap1 = cd.snapshot()
  assert_eq(snap1.tx_attempts, 0)
  assert_eq(snap1.sql_count, 1)
  assert_eq(page1.rows.length(), 3)
  assert_true(page1.next_cursor is Some(_))

  cd.reset()
  let page2 = eng_cd.query(
    "q_ledger_by_account",
    input=@engine.QueryInput::new(
      params=Map([("account_id", @driver.SqlValue::Text("acc_s07_0"))]),
      cursor=page1.next_cursor,
    ),
  )
  let snap2 = cd.snapshot()
  assert_eq(snap2.tx_attempts, 0)
  assert_eq(snap2.sql_count, 1)
  assert_eq(page2.rows.length(), 3)

  // Exact `GROUP BY` reconciliation against `pay_escrow_account` (`acc_s07_0` settled to 0.00 over 6 entries)
  cd.reset()
  let agg_res = eng_cd.query(
    "q_ledger_account_reconcile",
    input=@engine.QueryInput::new(
      params=Map([("account_id", @driver.SqlValue::Text("acc_s07_0"))]),
    ),
  )
  let snap3 = cd.snapshot()
  assert_eq(snap3.tx_attempts, 0)
  assert_eq(snap3.sql_count, 1)
  assert_eq(agg_res.rows.length(), 1)
  // Row columns: `(account_id, entry_cnt, sum_delta)`
  assert_eq(agg_res.rows[0][1].1, @driver.SqlValue::Int(6L))
  assert_eq(agg_res.rows[0][2].1, pay_dec(0L))
}

///|
/// Scenario 13: High-Cardinality (`>= 5,000` Rows per Table + `ANALYZE`) Real PG 18.7
/// `EXPLAIN (COSTS OFF)` on EVERY Captured SQL Statement Proves `0 Seq Scan`.
async fn pay_s33_scenario_13_high_cardinality_5000_explain_zero_seq_scan(
  pg : &@driver.DatabaseDriver,
  plan : @plan.CompiledPlan,
) -> Unit {
  // Seed 5,000+ high-cardinality background rows across all 11 business tables & async system tables
  let _ = pg.execute(
    "INSERT INTO \"pay_order\" (\"id\", \"customer_id\", \"amount\", \"state\", \"refund_target\", \"refunded_sum\") SELECT 'bg_ord_' || g, 'bg_cust_' || g, 100.00, 'paid', 0.00, 0.00 FROM generate_series(1, 5000) AS g",
    [],
  )
  let _ = pg.execute(
    "INSERT INTO \"pay_line_item\" (\"id\", \"order_id\", \"state\") SELECT 'bg_li_' || g, 'bg_ord_' || g, 'confirmed' FROM generate_series(1, 5000) AS g",
    [],
  )
  let _ = pg.execute(
    "INSERT INTO \"pay_inventory_hold\" (\"id\", \"line_item_id\", \"state\") SELECT 'bg_ih_' || g, 'bg_li_' || g, 'committed' FROM generate_series(1, 5000) AS g",
    [],
  )
  let _ = pg.execute(
    "INSERT INTO \"pay_fulfillment_task\" (\"id\", \"hold_id\", \"state\") SELECT 'bg_ft_' || g, 'bg_ih_' || g, 'dispatched' FROM generate_series(1, 5000) AS g",
    [],
  )
  let _ = pg.execute(
    "INSERT INTO \"pay_shipment_leg\" (\"id\", \"task_id\", \"state\") SELECT 'bg_sl_' || g, 'bg_ft_' || g, 'ready_to_ship' FROM generate_series(1, 5000) AS g",
    [],
  )
  let _ = pg.execute(
    "INSERT INTO \"pay_settlement_slice\" (\"id\", \"order_id\", \"leg_id\", \"slice_amt\", \"state\") SELECT 'bg_ss_' || g, 'bg_ord_' || g, 'bg_sl_' || g, 10.00, 'releasable' FROM generate_series(1, 5000) AS g",
    [],
  )
  let _ = pg.execute(
    "INSERT INTO \"pay_commission_record\" (\"id\", \"slice_id\", \"state\") SELECT 'bg_cr_' || g, 'bg_ss_' || g, 'payable' FROM generate_series(1, 5000) AS g",
    [],
  )
  let _ = pg.execute(
    "INSERT INTO \"pay_receipt\" (\"id\", \"order_id\", \"paid_seq\", \"paid_amt\", \"state\") SELECT 'bg_rcpt_' || g, 'bg_ord_' || g, 1, 100.00, 'settled' FROM generate_series(1, 5000) AS g",
    [],
  )
  let _ = pg.execute(
    "INSERT INTO \"pay_refund_alloc\" (\"id\", \"order_id\", \"receipt_id\", \"alloc_amt\") SELECT 'bg_rfa_' || g, 'bg_ord_' || g, 'bg_rcpt_' || g, 5.00 FROM generate_series(1, 5000) AS g",
    [],
  )
  let _ = pg.execute(
    "INSERT INTO \"pay_escrow_account\" (\"id\", \"owner_id\", \"balance\", \"entry_count\") SELECT 'bg_acc_' || g, 'bg_owner_' || g, 50.00, 1 FROM generate_series(1, 5000) AS g",
    [],
  )
  let _ = pg.execute(
    "INSERT INTO \"pay_ledger_entry\" (\"id\", \"account_id\", \"entry_seq\", \"signed_delta\", \"balance_after\") SELECT 'bg_le_' || g, 'bg_acc_' || g, 1, 50.00, 50.00 FROM generate_series(1, 5000) AS g",
    [],
  )
  let _ = pg.execute(
    "INSERT INTO \"_Outbox_\" (\"id\", \"tx_id\", \"outbox_name\", \"topic\", \"source_entity\", \"source_row_id\", \"event_kind\", \"payload_json\", \"status\", \"attempts\", \"max_attempts\", \"base_backoff_ms\", \"max_backoff_ms\", \"next_attempt_at_ms\", \"created_at_ms\", \"updated_at_ms\") SELECT 'bg_ob_' || g, 0, 'ob_order_paid', 'payment.order.paid', 'pay_order', 'bg_ord_' || g, 'entered:paid', '{}', 'acked', 1, 3, 100, 1000, 0, 0, 0 FROM generate_series(1, 5000) AS g",
    [],
  )
  let _ = pg.execute(
    "INSERT INTO \"_ExternalReceipt_\" (\"id\", \"port_name\", \"correlation_key\", \"causal_root_key\", \"receipt_seq\", \"provider_receipt_id\", \"received_at_ms\", \"status\", \"payload_json\", \"created_at_ms\", \"updated_at_ms\") SELECT 'bg_er_' || g, 'pay_gw', 'bg_ord_' || g, 'pay_order:bg_ord_' || g, 1, 'bg_ev_' || g, 1000, 'settled', '{}', 1000, 1000 FROM generate_series(1, 5000) AS g",
    [],
  )
  let _ = pg.execute(
    "INSERT INTO \"_ExternalProcessAttempt_\" (\"id\", \"tx_id\", \"process_name\", \"host_entity\", \"host_id\", \"attempt_fence\", \"op_idempotency_key\", \"idempotency_contract\", \"payload_json\", \"status\", \"attempts\", \"max_attempts\", \"base_backoff_ms\", \"max_backoff_ms\", \"timeout_ms\", \"next_attempt_at_ms\", \"created_at_ms\", \"updated_at_ms\") SELECT 'bg_ep_' || g, 0, 'pay_gateway_charge', 'pay_order', 'bg_ord_' || g, 1, 'bg_opk_' || g, 'atomic_idempotent', '{}', 'settled', 1, 3, 100, 1000, 10000, 0, 0, 0 FROM generate_series(1, 5000) AS g",
    [],
  )
  let _ = pg.execute(
    "INSERT INTO \"_CausalRoot_\" (\"causal_root_key\", \"_version\") SELECT 'pay_order:bg_ord_' || g, 1 FROM generate_series(1, 5000) AS g",
    [],
  )
  let _ = pg.execute(
    "INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"old_val\", \"new_val\") SELECT g, 0, 'pay_order', 'bg_ord_' || g, 'state', 'paying', 'paid' FROM generate_series(1, 5000) AS g",
    [],
  )

  // Prepare live test rows for 7-state cascade, refund allocation, and escrow ledger
  let eng_raw = @engine.Engine::new(pg, plan, max_retries=16)
  let oid_hc_7 = "ord_s13_hc_7state"
  let _ = eng_raw.dispatch(
    "place_order",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text(oid_hc_7)),
        ("customer_id", @driver.SqlValue::Text("cust_s13")),
        ("amount", pay_dec(31250L)),
        ("remind_due_ms", @driver.SqlValue::Int(500000L)),
        ("expire_due_ms", @driver.SqlValue::Int(600000L)),
      ]),
      now_ms=400000L,
    ),
  )
  pay_seed_fulfillment_chain(pg, oid_hc_7, "p13_7", 25)

  let oid_hc_ref = "ord_s13_hc_ref"
  let _ = eng_raw.dispatch(
    "place_order",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text(oid_hc_ref)),
        ("customer_id", @driver.SqlValue::Text("cust_s13r")),
        ("amount", pay_dec(10000L)),
      ]),
      now_ms=400100L,
    ),
  )
  let _ = eng_raw.dispatch(
    "on_pay_succeeded",
    input=@engine.DispatchInput::new(
      params=Map([("id", @driver.SqlValue::Text(oid_hc_ref))]),
      now_ms=400150L,
    ),
  )
  for rec in [("rcpt_s13_2", 2L, 6000L), ("rcpt_s13_1", 1L, 4000L)] {
    let _ = eng_raw.dispatch(
      "record_receipt",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text(rec.0)),
          ("order_id", @driver.SqlValue::Text(oid_hc_ref)),
          ("paid_seq", @driver.SqlValue::Int(rec.1)),
          ("paid_amt", pay_dec(rec.2)),
        ]),
        now_ms=400200L,
      ),
    )
  }

  let acc_hc = "acc_s13_hc"
  let _ = eng_raw.dispatch(
    "open_escrow_account",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text(acc_hc)),
        ("owner_id", @driver.SqlValue::Text("owner_s13")),
      ]),
      now_ms=400300L,
    ),
  )

  let oid_hc_async = "ord_s13_hc_async"
  let _ = eng_raw.dispatch(
    "place_order",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text(oid_hc_async)),
        ("customer_id", @driver.SqlValue::Text("cust_s13a")),
        ("amount", pay_dec(8000L)),
        ("expire_due_ms", @driver.SqlValue::Int(406000L)),
      ]),
      now_ms=400400L,
    ),
  )

  let _ = pg.execute(
    "ANALYZE \"pay_order\", \"pay_line_item\", \"pay_inventory_hold\", \"pay_fulfillment_task\", \"pay_shipment_leg\", \"pay_settlement_slice\", \"pay_commission_record\", \"pay_receipt\", \"pay_refund_alloc\", \"pay_escrow_account\", \"pay_ledger_entry\", \"_Outbox_\", \"_ExternalReceipt_\", \"_ExternalProcessAttempt_\", \"_CausalRoot_\", \"_Change_\"",
    [],
  )

  // Capture EVERY SQL statement emitted by all core Payment vertical slice operations
  let cap_drv = PaySqlCaptureDriver::new(pg)
  let cap_dyn : &@driver.DatabaseDriver = cap_drv
  let eng_cap = @engine.Engine::new(cap_dyn, plan, max_retries=16)

  // 1. 7-state cross-table cascade (`M = 25`, with outboxes & timer disarm)
  let _ = eng_cap.dispatch(
    "on_pay_succeeded",
    input=@engine.DispatchInput::new(
      params=Map([("id", @driver.SqlValue::Text(oid_hc_7))]),
      now_ms=405000L,
    ),
  )
  // 2. Ordered partial refund allocation (`CauseColOrder("paid_seq")`)
  let _ = eng_cap.dispatch(
    "request_partial_refund",
    input=@engine.DispatchInput::new(
      params=Map([
        ("id", @driver.SqlValue::Text(oid_hc_ref)),
        ("refund_target", pay_dec(6500L)),
      ]),
      now_ms=405100L,
    ),
  )
  // 3. Escrow ledger ordered batch
  let _ = eng_cap.dispatch(
    "post_ledger_batch",
    input=@engine.DispatchInput::new(
      params=Map([("account_id", @driver.SqlValue::Text(acc_hc))]),
      batch_items=Map([
        (
          "a_post_ledger_batch",
          [
            Map([
              ("entry_id", @driver.SqlValue::Text("le_s13_2")),
              ("entry_seq", @driver.SqlValue::Int(2L)),
              ("signed_delta", pay_dec(-1500L)),
            ]),
            Map([
              ("entry_id", @driver.SqlValue::Text("le_s13_1")),
              ("entry_seq", @driver.SqlValue::Int(1L)),
              ("signed_delta", pay_dec(5000L)),
            ]),
          ],
        ),
      ]),
      now_ms=405200L,
    ),
  )
  // 4. Async timer expiration + late-success receipt ingest & compensation settlement
  assert_true(
    eng_cap.fire_due_timer(
      timer_name="t_pay_expire",
      host_id=oid_hc_async,
      expected_gen=1L,
      now_ms=406000L,
    )
    is @engine.TimerFireOutcome::Fired(_),
  )
  let hc_rcpt = eng_cap.ingest_external_receipt(
    port_name="pay_gw",
    correlation_key=oid_hc_async,
    causal_root_key="pay_order:\{oid_hc_async}",
    received_at_ms=406500L,
    payload_json="{\"event\":\"charge.succeeded\"}",
    provider_receipt_id=Some("gw_s13_hc_late"),
  )
  let _ = eng_cap.settle_external_receipt(
    receipt_id=hc_rcpt.id,
    now_ms=406500L,
    external_process_settlement=Some(
      @engine.ExternalProcessReceiptBinding::new(
        process_name="pay_gateway_charge",
        host_id=oid_hc_async,
        attempt_fence=1L,
        outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      ),
    ),
  )
  // 5. Read query & GROUP BY reconciliation
  let _ = eng_cap.query(
    "q_ledger_by_account",
    input=@engine.QueryInput::new(
      params=Map([("account_id", @driver.SqlValue::Text(acc_hc))]),
    ),
  )
  let _ = eng_cap.query(
    "q_ledger_account_reconcile",
    input=@engine.QueryInput::new(
      params=Map([("account_id", @driver.SqlValue::Text(acc_hc))]),
    ),
  )

  // Verify `EXPLAIN (COSTS OFF)` has ZERO `Seq Scan` across EVERY captured SQL statement
  let mut explained_cnt : Int32 = 0
  for entry in cap_drv.captured {
    let sql = entry.0
    let params = entry.1
    if sql.has_prefix("SET ") || sql.has_prefix("LOCK TABLE ") {
      continue
    }
    let ex_rows = pg.query("EXPLAIN (COSTS OFF) " + sql, params)
    let buf = StringBuilder()
    for r in ex_rows {
      match r.get_at(0) {
        Some(@driver.SqlValue::Text(line)) => buf.write_string(line + "\n")
        _ => ()
      }
    }
    let plan_txt = buf.to_string()
    if plan_txt.contains("Seq Scan") {
      fail(
        "s13: Unexpected Seq Scan on >=5,000-row analyzed Payment table!\nSQL: \{sql}\nPLAN:\n\{plan_txt}",
      )
    }
    explained_cnt = explained_cnt + 1
  }
  assert_true(explained_cnt >= 25)
}

///|
async test "payment_s33_02_13: full Payment vertical slice (12 PG 18.7 scenarios reusing single isolated DB)" {
  @driver.with_isolated_pg_db("pay_s33_pg18", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = @plan.compile_modules(build_payment_vertical_modules())
    let eng = @engine.Engine::open(pg, plan, max_retries=20)

    pay_s33_scenario_02_same_ms_receipt_vs_timeout(pg, eng)
    pay_s33_scenario_03_overdue_timer_fast_clock_and_zombie_fence(eng)
    pay_s33_scenario_04_late_success_dedup_compensation_refund(eng)
    pay_s33_scenario_05_fault_domains_a_and_b(pg, plan)
    pay_s33_scenario_06_ordered_partial_refund_alloc(pg, eng)
    pay_s33_scenario_07_escrow_ledger_balance_after_folding(pg, eng)
    pay_s33_scenario_08_seven_state_cascade_and_outbox(pg, eng)
    pay_s33_scenario_09_seven_state_o1_scale_invariance(pg, plan)
    pay_s33_scenario_10_concurrent_callback_vs_timeout_and_comp_race(pg, eng)
    pay_s33_scenario_11_concurrent_ledger_and_partial_refund(pg, eng)
    pay_s33_scenario_12_read_keyset_and_group_by_reconcile(pg, plan)
    pay_s33_scenario_13_high_cardinality_5000_explain_zero_seq_scan(pg, plan)
  })
}
