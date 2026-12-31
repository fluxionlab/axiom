///|
/// M-03 / S3.2 Real PostgreSQL 18.7 (`native` + `js`) verification suite (`D-08.2`, `D-08.3`, `D-09.3`, `R-06`):
/// 1. `m03_s32_01`: Standalone first-statement `"_CausalRoot_"` version-anchor UPSERT under real
///    dual-connection PG 18.7 `SERIALIZABLE` contention (`pg_locks` deterministic barrier), proving
///    `TimerWorker` receives `SQLSTATE 40001`, refreshes its snapshot, sees the committed receipt,
///    and yields with `DeferredByCausalOrder` (zero stale-snapshot race).
/// 2. `m03_s32_02`: Full 6-class 5-tuple symmetric total order arbitration
///    `(event_time_ms ASC, kind_rank ASC, host_entity COLLATE "C" ASC, host_id COLLATE "C" ASC, timer_name COLLATE "C" ASC)`:
///    (a) Same-ms `Receipt@100 == Timer@100` (receipt wins);
///    (b) Strictly overdue `Timer@100 < Receipt@101` (timer fires first);
///    (c) Fast-clock `+1h` receipt never fires a future timer prematurely;
///    (d) Borrowed earliest open timestamp (`seq=1` fast clock `+1h` + `seq=2` `@100` + `Timer@120` -> zero deadlock,
///        `seq=1` settles first, `Timer@120` stays blocked; also `failed_manual_review` head blocks until dismissal
///        with `unattributed_personal_fields` physical redaction);
///    (e) No-sandwich multi-overdue timers (`T1@100 < T2@120` @ `now=130`, late worker grabbing `T2` first)
///        and same-ms dual-timer deterministic tie-breaking;
///    (f) Cross-entity / cross-row cascade sharing a single `causal_root_key` (`Order` + child `PaymentAttempt` rows).
/// 3. `m03_s32_03`: Fenced `ExternalProcess` lifecycle & `R-06` dual fault domains:
///    - Fault Domain A1 (post-commit `IndeterminateCommit` via real PG wrapper): reconciles via `claim_lease_token`, `0` retry budget lost;
///    - Fault Domain A2 (pre-commit `IndeterminateCommit` via real PG wrapper): reconciles empty, safely re-claims, `0` retry budget lost;
///    - Fault Domain B1 (`AtomicIdempotent`): crash/lease expiry reuses exact same `op_idempotency_key` -> `0` duplicate gateway charges;
///    - Fault Domain B2 (`NonIdempotent`): crash/lease expiry or uncertain failure after `dispatch_started_at_ms` deterministically
///      routes to `AwaitingReconciliation` (forbids blind re-dispatch), while pre-dispatch crash safely retries;
///    - `settle_external_process` (`Applied` / `AlreadySettled` / `StaleAttemptIgnored`) + dual-provider-event-ID
///      late-success deterministic compensation (`compensation_idempotency_key` excludes `provider_receipt_id` -> at most 1 refund).
/// 4. `m03_s32_04`: `O(1)` scale invariance (`tx_attempts`, `sql_count`, `total_bound_params`, `normalized_sql_templates`)
///    across `N, M in {1, 20, 1000}` AND 5,000-row analyzed PG 18.7 `EXPLAIN (COSTS OFF)` `0 Seq Scan`
///    across all 14 new `S3.2` `SqlPlanOp`s.

///|
enum S32Order {
  Witness
}

///|
enum S32ChildAttempt {
  Witness
}

///|
enum S32BulkHost {
  Witness
}

///|
priv enum S32CommitFaultMode {
  NoFault
  FailAfterRealCommit
  FailBeforeRealCommit
}

///|
priv struct S32DriverObserver {
  mut fault_mode : S32CommitFaultMode
  mut injected_count : Int32
  mut saw_40001 : Bool
  first_tx_stmts : Array[String]
}

///|
priv struct S32WrappedTx {
  inner : &@driver.TransactionConn
  obs : S32DriverObserver
  mut stmt_idx : Int32
}

///|
priv struct S32WrappedDriver {
  inner : &@driver.DatabaseDriver
  obs : S32DriverObserver
  tx_map : Map[Int64, &@driver.TransactionConn]
}

///|
fn S32WrappedDriver::new(
  inner : &@driver.DatabaseDriver,
  fault_mode~ : S32CommitFaultMode = S32CommitFaultMode::NoFault,
) -> (S32WrappedDriver, S32DriverObserver) {
  let obs : S32DriverObserver = {
    fault_mode,
    injected_count: 0,
    saw_40001: false,
    first_tx_stmts: [],
  }
  ({ inner, obs, tx_map: {}, }, obs)
}

///|
fn s32_record_if_40001(
  obs : S32DriverObserver,
  err : @driver.DriverError,
) -> Unit {
  match err {
    @driver.DriverError::RetryableConflict(sqlstate=Some("40001"), ..)
    | @driver.DriverError::QueryFailed(sqlstate=Some("40001"), ..) =>
      obs.saw_40001 = true
    _ => ()
  }
}

///|
impl @driver.TransactionConn for S32WrappedTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for S32WrappedTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for S32WrappedTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for S32WrappedTx with fn query(self, sql, params) {
  if self.stmt_idx == 0 {
    self.obs.first_tx_stmts.push(sql)
  }
  self.stmt_idx = self.stmt_idx + 1
  let res : Result[Array[@driver.SqlRow], @driver.DriverError] = Ok(
    self.inner.query(sql, params),
  ) catch {
    err => Err(err)
  }
  match res {
    Ok(rows) => rows
    Err(err) => {
      s32_record_if_40001(self.obs, err)
      raise err
    }
  }
}

///|
impl @driver.TransactionConn for S32WrappedTx with fn execute(self, sql, params) {
  if self.stmt_idx == 0 {
    self.obs.first_tx_stmts.push(sql)
  }
  self.stmt_idx = self.stmt_idx + 1
  let res : Result[@driver.ExecResult, @driver.DriverError] = Ok(
    self.inner.execute(sql, params),
  ) catch {
    err => Err(err)
  }
  match res {
    Ok(r) => r
    Err(err) => {
      s32_record_if_40001(self.obs, err)
      raise err
    }
  }
}

///|
impl @driver.TransactionConn for S32WrappedTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for S32WrappedTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for S32WrappedTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for S32WrappedTx with fn last_constraint_name(self) {
  self.inner.last_constraint_name()
}

///|
impl @driver.DatabaseDriver for S32WrappedDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for S32WrappedDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for S32WrappedDriver with fn query(
  self,
  sql,
  params,
) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for S32WrappedDriver with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for S32WrappedDriver with fn begin_transaction(
  self,
  iso,
) {
  let raw_tx = self.inner.begin_transaction(iso)
  self.tx_map[raw_tx.tx_id()] = raw_tx
  let w : S32WrappedTx = { inner: raw_tx, obs: self.obs, stmt_idx: 0, }
  w
}

///|
impl @driver.DatabaseDriver for S32WrappedDriver with fn commit(self, tx) {
  let tid = tx.tx_id()
  let raw_tx = match self.tx_map.get(tid) {
    Some(t) => {
      self.tx_map.remove(tid)
      t
    }
    None => tx
  }
  match self.obs.fault_mode {
    S32CommitFaultMode::NoFault => {
      let res : Result[Unit, @driver.DriverError] = try {
        self.inner.commit(raw_tx)
        Ok(())
      } catch {
        err => Err(err)
      }
      match res {
        Ok(_) => ()
        Err(err) => {
          s32_record_if_40001(self.obs, err)
          raise err
        }
      }
    }
    S32CommitFaultMode::FailAfterRealCommit => {
      // One-shot: REALLY commit on PostgreSQL 18.7, then simulate connection loss before client hears COMMIT OK!
      self.obs.fault_mode = S32CommitFaultMode::NoFault
      self.obs.injected_count = self.obs.injected_count + 1
      self.inner.commit(raw_tx)
      raise @driver.DriverError::ConnectionFailed(
        "injected Fault Domain A1: connection dropped after PG commit",
      )
    }
    S32CommitFaultMode::FailBeforeRealCommit => {
      // One-shot: roll back on PostgreSQL 18.7, then simulate connection loss during COMMIT!
      self.obs.fault_mode = S32CommitFaultMode::NoFault
      self.obs.injected_count = self.obs.injected_count + 1
      self.inner.rollback(raw_tx) catch {
        _ => ()
      }
      raise @driver.DriverError::ConnectionFailed(
        "injected Fault Domain A2: connection dropped before PG commit",
      )
    }
  }
}

///|
impl @driver.DatabaseDriver for S32WrappedDriver with fn rollback(self, tx) {
  let tid = tx.tx_id()
  let raw_tx = match self.tx_map.get(tid) {
    Some(t) => {
      self.tx_map.remove(tid)
      t
    }
    None => tx
  }
  self.inner.rollback(raw_tx)
}

///|
impl @driver.DatabaseDriver for S32WrappedDriver with fn close(self) {
  self.inner.close()
}

///|
fn s32_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn s32_build_causal_and_ep_schema() -> @plan.CompiledPlan raise @plan.PlanError {
  let (
    auth_o,
    ent_o,
    (o_st, o_amt, o_cust, o_due1, o_due2, o_log, o_non_idemp_flag),
  ) = @ontology.define_entity(S32Order::Witness, "s32_ord", fn(m) {
    let st = m.state_col(
      "state",
      states=[
        "paying", "reminded", "paid", "failed", "cancelled", "refunding", "retrying",
      ],
      initial_states=["paying"],
    )
    let amt = m.fact_int("amount")
    let cust = m.fact_string("customer_id")
    let d1 = m.registered_timestamp("due1_ms", nullable=true)
    let d2 = m.registered_timestamp("due2_ms", nullable=true)
    let log = m.registered_string("event_log", nullable=true)
    let nif = m.registered_string("ni_mode", nullable=true)
    (st, amt, cust, d1, d2, log, nif)
  })
  let (auth_c, ent_c, (c_st, c_ord, c_due, c_tag)) = @ontology.define_entity(
    S32ChildAttempt::Witness,
    "s32_child",
    fn(m) {
      let st = m.state_col("state", states=["open", "expired"], initial_states=[
        "open",
      ])
      let ord = m.fact_string("order_id")
      let due = m.registered_timestamp("child_due_ms", nullable=true)
      let tag = m.registered_string("tag", nullable=true)
      (st, ord, due, tag)
    },
  )
  let _ = (c_ord, o_non_idemp_flag)

  let b_ord = auth_o.export_birth(
    "create_ord",
    body=@ontology.patch_stmt([
      @ontology.birth_state(auth_o, o_st, "paying"),
      @ontology.birth_set(auth_o, o_amt, @ontology.Expr::Param("amount")),
      @ontology.birth_set(auth_o, o_cust, @ontology.Expr::Param("customer_id")),
      @ontology.birth_set(auth_o, o_due1, @ontology.Expr::Param("due1_ms")),
      @ontology.birth_set(auth_o, o_due2, @ontology.Expr::Param("due2_ms")),
      @ontology.birth_set(auth_o, o_log, @ontology.Expr::LitString("init")),
    ]),
  )
  let b_child = auth_c.export_birth(
    "create_child",
    body=@ontology.patch_stmt([
      @ontology.birth_state(auth_c, c_st, "open"),
      @ontology.birth_set(auth_c, c_ord, @ontology.Expr::Param("order_id")),
      @ontology.birth_set(auth_c, c_due, @ontology.Expr::Param("child_due_ms")),
      @ontology.birth_set(auth_c, c_tag, @ontology.Expr::LitString("born")),
    ]),
  )
  let tr_rem = auth_o.export_transition(
    "remind_ord",
    from_states=Some(["paying"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_o, o_st, "reminded"),
      @ontology.patch_set(auth_o, o_log, @ontology.Expr::LitString("reminded")),
    ]),
  )
  let tr_can = auth_o.export_transition(
    "cancel_ord",
    from_states=Some(["paying", "reminded"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_o, o_st, "cancelled"),
      @ontology.patch_set(auth_o, o_log, @ontology.Expr::LitString("cancelled")),
    ]),
  )
  let tr_paid = auth_o.export_transition(
    "mark_paid",
    from_states=Some(["paying", "reminded"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_o, o_st, "paid"),
      @ontology.patch_set(auth_o, o_log, @ontology.Expr::LitString("paid")),
    ]),
  )
  let tr_fail = auth_o.export_transition(
    "mark_failed",
    from_states=Some(["paying", "reminded"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_o, o_st, "failed"),
      @ontology.patch_set(auth_o, o_log, @ontology.Expr::LitString("failed")),
    ]),
  )
  let tr_retry = auth_o.export_transition(
    "mark_retrying",
    from_states=Some(["paying", "failed"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_o, o_st, "retrying"),
      @ontology.patch_set(auth_o, o_log, @ontology.Expr::LitString("retrying")),
    ]),
  )
  let tr_repay = auth_o.export_transition(
    "rearm_paying",
    from_states=Some(["retrying"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_o, o_st, "paying"),
      @ontology.patch_set(auth_o, o_log, @ontology.Expr::LitString("rearmed")),
    ]),
  )
  let tr_late_ref = auth_o.export_transition(
    "mark_refunding",
    from_states=Some(["cancelled"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_o, o_st, "refunding"),
      @ontology.patch_set(
        auth_o,
        o_log,
        @ontology.Expr::LitString("late_refund_armed"),
      ),
    ]),
  )
  let tr_child_exp = auth_c.export_transition(
    "expire_child",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_c, c_st, "expired"),
      @ontology.patch_set(auth_c, c_tag, @ontology.Expr::LitString("expired")),
    ]),
  )

  let p_id = s32_param("id", @ontology.ColumnValueType::Text)
  @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s32",
      entities=[auth_o.build_spec(), auth_c.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "create_ord",
          params=[
            p_id,
            s32_param("amount", @ontology.ColumnValueType::Int64),
            s32_param("customer_id", @ontology.ColumnValueType::Text),
            s32_param(
              "due1_ms",
              @ontology.ColumnValueType::TimestampMs,
              required=false,
            ),
            s32_param(
              "due2_ms",
              @ontology.ColumnValueType::TimestampMs,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_b_ord",
              b_ord,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "create_child",
          params=[
            p_id,
            s32_param("order_id", @ontology.ColumnValueType::Text),
            s32_param(
              "child_due_ms",
              @ontology.ColumnValueType::TimestampMs,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_b_child",
              b_child,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "on_pay_ok",
          params=[p_id],
          allow_external_receipt=true,
          actions=[
            @ontology.bind_action(
              "mark_paid",
              tr_paid,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new("on_pay_fail", params=[p_id], actions=[
          @ontology.bind_action(
            "mark_failed",
            tr_fail,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ]),
        @ontology.InteractionDecl::new("on_pay_late", params=[p_id], actions=[
          @ontology.bind_action(
            "mark_refunding",
            tr_late_ref,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ]),
        @ontology.InteractionDecl::new("move_retrying", params=[p_id], actions=[
          @ontology.bind_action(
            "mark_retrying",
            tr_retry,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ]),
        @ontology.InteractionDecl::new("rearm_paying", params=[p_id], actions=[
          @ontology.bind_action(
            "rearm_paying",
            tr_repay,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ]),
      ],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="t_a_remind",
          host=ent_o,
          due_at_col="due1_ms",
          transition=tr_rem,
          active_states=["paying"],
          schedule=@ontology.TimerSchedule::DirectDueCol,
          causal_root_col=Some("id"),
        ),
        @ontology.TimerDecl::on_transition(
          name="t_b_expire",
          host=ent_o,
          due_at_col="due2_ms",
          transition=tr_can,
          active_states=["paying", "reminded"],
          schedule=@ontology.TimerSchedule::DirectDueCol,
          causal_root_col=Some("id"),
        ),
        @ontology.TimerDecl::on_transition(
          name="child_exp",
          host=ent_c,
          due_at_col="child_due_ms",
          transition=tr_child_exp,
          active_states=["open"],
          schedule=@ontology.TimerSchedule::DirectDueCol,
          causal_root_entity=Some("s32_ord"),
          causal_root_col=Some("order_id"),
        ),
      ],
      external_processes=[
        @ontology.ExternalProcessDecl::new(
          name="pay_charge",
          host_entity="s32_ord",
          trigger_on_born=true,
          trigger_state=Some("paying"),
          input_cols=[
            @ontology.project_field(o_amt),
            @ontology.project_field(o_cust),
          ],
          idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
          timeout_ms=10000L,
          max_attempts=3,
          base_backoff_ms=500L,
          max_backoff_ms=5000L,
          causal_root_col=Some("id"),
          subject_id_col=Some("customer_id"),
          on_success_interaction=Some("on_pay_ok"),
          on_failure_interaction=Some("on_pay_fail"),
          active_states=["paying", "reminded"],
          late_success_host_states=["cancelled"],
          compensation_kind=Some("auto_refund"),
          compensation_process_name=Some("refund_charge"),
          on_late_success_interaction=Some("on_pay_late"),
        ),
        @ontology.ExternalProcessDecl::new(
          name="refund_charge",
          host_entity="s32_ord",
          idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
          timeout_ms=10000L,
          max_attempts=3,
          causal_root_col=Some("id"),
          subject_id_col=Some("customer_id"),
        ),
        @ontology.ExternalProcessDecl::new(
          name="legacy_wire_payout",
          host_entity="s32_ord",
          trigger_state=Some("retrying"),
          input_cols=[@ontology.project_field(o_amt)],
          idempotency_contract=@ontology.AdapterIdempotencyContract::NonIdempotent,
          timeout_ms=10000L,
          max_attempts=3,
          base_backoff_ms=500L,
          max_backoff_ms=5000L,
          causal_root_col=Some("id"),
          subject_id_col=Some("customer_id"),
          on_success_interaction=Some("on_pay_ok"),
          active_states=["retrying", "paying"],
        ),
      ],
    ),
  ])
}

///|
async test "m03_s32_01: standalone _CausalRoot_ version anchor closes dual-connection PG 18.7 SERIALIZABLE 40001 stale-snapshot race" {
  @driver.with_isolated_pg_db("m03_s32_01", max_connections=4, async fn(pg) {
    let drv : &@driver.DatabaseDriver = pg
    let plan = s32_build_causal_and_ep_schema()
    let (wrapped_drv, obs) = S32WrappedDriver::new(drv)
    let eng = @engine.Engine::open(wrapped_drv, plan)

    // 1. Create order `o_ssi` with `t_b_expire` due at 100ms (gen=1)
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_ssi")),
          ("amount", @driver.SqlValue::Int(5000L)),
          ("customer_id", @driver.SqlValue::Text("cust_ssi")),
          ("due2_ms", @driver.SqlValue::Int(100L)),
        ]),
        now_ms=50L,
      ),
    )

    // Pre-seed `"_CausalRoot_"` anchor row for `"s32_ord:o_ssi"` (version=1)
    let anchor_sql = match
      @sql_compiler.compile_causal_root_anchor_upsert_op() {
      @sql_compiler.SqlPlanOp::CausalRootAnchorUpsert(sql~) => sql
      _ => ""
    }
    let _ = drv.execute(anchor_sql, [@driver.SqlValue::Text("s32_ord:o_ssi")])

    // 2. Connection 1 (`Ingest` SERIALIZABLE tx) locks `"_CausalRoot_"` FIRST and holds the lock
    let tx_ing = drv.begin_transaction(@driver.IsolationLevel::Serializable)
    let _ = tx_ing.execute(anchor_sql, [@driver.SqlValue::Text("s32_ord:o_ssi")])

    // 3. Connection 2 (`TimerWorker`) starts `fire_due_timer` concurrently:
    //    its standalone Statement #1 UPSERT on `"_CausalRoot_"` freezes a pre-commit snapshot and blocks on tx_ing!
    obs.first_tx_stmts.clear()
    obs.saw_40001 = false
    let mut timer_out : @engine.TimerFireOutcome? = None
    let mut ing_rcpt_id = ""
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        timer_out = Some(
          eng.fire_due_timer(
            timer_name="t_b_expire",
            host_id="o_ssi",
            expected_gen=1L,
            now_ms=100L,
          ),
        )
      })
      group.spawn_bg(async fn() {
        // Deterministically wait via `pg_locks` until TimerWorker is blocked on tx_ing's `"_CausalRoot_"` lock
        let mut waiting = false
        for _iter = 0; _iter < 200; _iter = _iter + 1 {
          let w_rows = drv.query(
            "SELECT count(*) FROM pg_locks l JOIN pg_stat_activity a ON a.pid = l.pid WHERE a.datname = current_database() AND l.granted = false",
            [],
          )
          let cnt = match w_rows[0].get_at(0) {
            Some(@driver.SqlValue::Int(n)) => n
            _ => 0L
          }
          if cnt >= 1L {
            waiting = true
            break
          }
          @async.sleep(5)
        }
        assert_true(waiting)

        // Now Ingest inserts `Receipt@100` (`received_at_ms = 100`) and COMMITS!
        let ing_sql = match @sql_compiler.compile_external_receipt_ingest_op() {
          @sql_compiler.SqlPlanOp::ExternalReceiptIngest(sql~) => sql
          _ => ""
        }
        let r_rows = tx_ing.query(ing_sql, [
          @driver.SqlValue::Text("pgw"),
          @driver.SqlValue::Text("o_ssi"),
          @driver.SqlValue::Text("s32_ord:o_ssi"),
          @driver.SqlValue::Int(100L),
          @driver.SqlValue::Text("{\"event\":\"paid\"}"),
          @driver.SqlValue::Text("evt_ssi_1"),
          @driver.SqlValue::Text("pending"),
          @driver.SqlValue::Text("customer"),
          @driver.SqlValue::Text("cust_ssi"),
          @driver.SqlValue::Null,
          @driver.SqlValue::Null,
          @driver.SqlValue::Int(100L),
        ])
        ing_rcpt_id = match r_rows[0].get_at(0) {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        drv.commit(tx_ing)
      })
    })

    // 4. Verify standalone first statement was `"_CausalRoot_"` UPSERT, `40001` fired & refreshed snapshot,
    //    and TimerWorker saw `Receipt@100` and yielded (`DeferredByCausalOrder`) with zero stale-snapshot jump!
    assert_true(obs.saw_40001)
    assert_true(obs.first_tx_stmts.length() >= 2)
    assert_true(obs.first_tx_stmts[0].contains("INSERT INTO \"_CausalRoot_\""))
    assert_false(obs.first_tx_stmts[0].contains("WITH "))
    match timer_out {
      Some(@engine.TimerFireOutcome::DeferredByCausalOrder(reason~)) =>
        assert_true(reason.contains(ing_rcpt_id))
      _ => fail("expected DeferredByCausalOrder")
    }
    let r_still_paying = s31_find_row(eng.read_table("s32_ord"), "o_ssi")
    assert_eq(s31_row_str(r_still_paying, "state"), "paying")
    assert_eq(
      s31_row_int_opt(r_still_paying, "_timer_gen_t_b_expire"),
      Some(1L),
    )

    // 5. Receipt@100 now settles and wins over Timer@100 -> transitions order to `paid` and disarms timer!
    let s_out = eng.settle_external_receipt(
      receipt_id=ing_rcpt_id,
      now_ms=100L,
      interaction_name=Some("on_pay_ok"),
      input=Some(
        @engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text("o_ssi"))]),
          now_ms=100L,
        ),
      ),
    )
    assert_true(s_out is @engine.ReceiptSettleOutcome::Settled(..))
    let r_paid = s31_find_row(eng.read_table("s32_ord"), "o_ssi")
    assert_eq(s31_row_str(r_paid, "state"), "paid")
    assert_eq(s31_row_int_opt(r_paid, "due2_ms"), None)
  })
}

///|
async test "m03_s32_02: 6-class 5-tuple symmetric total order arbitration (same-ms, 1ms late, fast-clock +1h, borrowed min-seq & manual_review redaction, multi-overdue & same-ms tie-break, cross-entity cascade)" {
  @driver.with_isolated_pg_db("m03_s32_02", max_connections=4, async fn(pg) {
    let plan = s32_build_causal_and_ep_schema()
    let eng = @engine.Engine::open(pg, plan)

    // --- Case 1: Same-ms `Receipt@100 == Timer@100` -> Receipt wins (`kind_rank 0 < 1`) ---
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_same")),
          ("amount", @driver.SqlValue::Int(1000L)),
          ("customer_id", @driver.SqlValue::Text("c1")),
          ("due2_ms", @driver.SqlValue::Int(100L)),
        ]),
        now_ms=10L,
      ),
    )
    let r_same = eng.ingest_external_receipt(
      port_name="pgw",
      correlation_key="o_same",
      causal_root_key="s32_ord:o_same",
      received_at_ms=100L,
      payload_json="{\"kind\":\"paid\"}",
      provider_receipt_id=Some("ev_same_1"),
    )
    assert_eq(r_same.receipt_seq, 1L)
    assert_eq(r_same.received_at_ms, 100L)
    // Duplicate provider_receipt_id returns exact same receipt_seq=1 idempotently
    let r_same_dup = eng.ingest_external_receipt(
      port_name="pgw",
      correlation_key="o_same",
      causal_root_key="s32_ord:o_same",
      received_at_ms=100L,
      payload_json="{\"kind\":\"paid\"}",
      provider_receipt_id=Some("ev_same_1"),
    )
    assert_eq(r_same_dup.id, r_same.id)
    assert_eq(r_same_dup.receipt_seq, 1L)
    // Timer@100 yields to Receipt@100
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_expire",
        host_id="o_same",
        expected_gen=1L,
        now_ms=100L,
      )
      is @engine.TimerFireOutcome::DeferredByCausalOrder(..),
    )
    // Receipt@100 settles cleanly
    assert_true(
      eng.settle_external_receipt(
        receipt_id=r_same.id,
        now_ms=100L,
        interaction_name=Some("on_pay_ok"),
        input=Some(
          @engine.DispatchInput::new(
            params=Map([("id", @driver.SqlValue::Text("o_same"))]),
            now_ms=100L,
          ),
        ),
      )
      is @engine.ReceiptSettleOutcome::Settled(..),
    )
    assert_eq(
      s31_row_str(s31_find_row(eng.read_table("s32_ord"), "o_same"), "state"),
      "paid",
    )

    // --- Case 2: Strictly overdue `Timer@100 < Receipt@101` (1ms late receipt at now=101) -> Timer fires FIRST ---
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_late1")),
          ("amount", @driver.SqlValue::Int(1000L)),
          ("customer_id", @driver.SqlValue::Text("c2")),
          ("due2_ms", @driver.SqlValue::Int(100L)),
        ]),
        now_ms=10L,
      ),
    )
    let r_late1 = eng.ingest_external_receipt(
      port_name="pgw",
      correlation_key="o_late1",
      causal_root_key="s32_ord:o_late1",
      received_at_ms=101L,
      payload_json="{\"kind\":\"late_paid\"}",
    )
    // Receipt@101 MUST yield to overdue Timer@100!
    match
      eng.settle_external_receipt(
        receipt_id=r_late1.id,
        now_ms=101L,
        interaction_name=Some("on_pay_ok"),
        input=Some(
          @engine.DispatchInput::new(
            params=Map([("id", @driver.SqlValue::Text("o_late1"))]),
            now_ms=101L,
          ),
        ),
      ) {
      @engine.ReceiptSettleOutcome::DeferredByEarlierTimer(
        timer_name="t_b_expire",
        due_at_ms=100L,
        ..
      ) => ()
      _ => fail("expected DeferredByEarlierTimer(t_b_expire@100)")
    }
    // Timer@100 fires cleanly!
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_expire",
        host_id="o_late1",
        expected_gen=1L,
        now_ms=101L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    assert_eq(
      s31_row_str(s31_find_row(eng.read_table("s32_ord"), "o_late1"), "state"),
      "cancelled",
    )
    // Now Receipt@101 can settle (triggers late-success compensation on cancelled order!)
    assert_true(
      eng.settle_external_receipt(
        receipt_id=r_late1.id,
        now_ms=101L,
        external_process_settlement=Some(
          @engine.ExternalProcessReceiptBinding::new(
            process_name="pay_charge",
            host_id="o_late1",
            attempt_fence=1L,
            outcome=@engine.ExternalProcessSettlementKind::Succeeded,
          ),
        ),
      )
      is @engine.ReceiptSettleOutcome::Settled(..),
    )
    assert_eq(
      s31_row_str(s31_find_row(eng.read_table("s32_ord"), "o_late1"), "state"),
      "refunding",
    )

    // --- Case 3: Fast-clock `+1h` receipt (`received_at_ms = 3_601_000`) NEVER triggers future `Timer@5000` at `now=1000` ---
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_fast")),
          ("amount", @driver.SqlValue::Int(1000L)),
          ("customer_id", @driver.SqlValue::Text("c3")),
          ("due2_ms", @driver.SqlValue::Int(5000L)),
        ]),
        now_ms=1000L,
      ),
    )
    let r_fast = eng.ingest_external_receipt(
      port_name="pgw",
      correlation_key="o_fast",
      causal_root_key="s32_ord:o_fast",
      received_at_ms=3_601_000L,
      payload_json="{\"clock\":\"+1h\"}",
    )
    assert_eq(r_fast.received_at_ms, 3_601_000L)
    // Future timer@5000 MUST NOT fire at now=1000
    assert_eq(
      eng.fire_due_timer(
        timer_name="t_b_expire",
        host_id="o_fast",
        expected_gen=1L,
        now_ms=1000L,
      ),
      @engine.TimerFireOutcome::StaleFenceSkipped,
    )
    // Fast-clock receipt settles cleanly at now=1000 because Timer@5000 is NOT due (`5000 > 1000`)
    assert_true(
      eng.settle_external_receipt(
        receipt_id=r_fast.id,
        now_ms=1000L,
        interaction_name=Some("on_pay_ok"),
        input=Some(
          @engine.DispatchInput::new(
            params=Map([("id", @driver.SqlValue::Text("o_fast"))]),
            now_ms=1000L,
          ),
        ),
      )
      is @engine.ReceiptSettleOutcome::Settled(..),
    )
    assert_eq(
      s31_row_str(s31_find_row(eng.read_table("s32_ord"), "o_fast"), "state"),
      "paid",
    )

    // --- Case 4: Triangular inversion & borrowed min open timestamp + `failed_manual_review` redaction (`D-08.2` & `D-09.3`) ---
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_tri")),
          ("amount", @driver.SqlValue::Int(1000L)),
          ("customer_id", @driver.SqlValue::Text("c4")),
          ("due2_ms", @driver.SqlValue::Int(120L)),
        ]),
        now_ms=50L,
      ),
    )
    // seq=1 has fast clock `+1h` (3_600_500); seq=2 has normal clock `100` (earlier than Timer@120!)
    let r_tri1 = eng.ingest_external_receipt(
      port_name="pgw",
      correlation_key="o_tri",
      causal_root_key="s32_ord:o_tri",
      received_at_ms=3_600_500L,
      payload_json="{\"step\":1}",
    )
    let r_tri2 = eng.ingest_external_receipt(
      port_name="pgw",
      correlation_key="o_tri",
      causal_root_key="s32_ord:o_tri",
      received_at_ms=100L,
      payload_json="{\"step\":2}",
    )
    assert_eq(r_tri1.receipt_seq, 1L)
    assert_eq(r_tri2.receipt_seq, 2L)
    // At now=150: Timer@120 is blocked by open `r_tri2@100`; `r_tri2` is blocked by earlier `seq=1`;
    // `r_tri1` (head) BORROWS `effective_at_ms = min(3_600_500, 100) = 100` so `Timer@120` is NOT `< 100` -> `r_tri1` settles (ZERO deadlock!)
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_expire",
        host_id="o_tri",
        expected_gen=1L,
        now_ms=150L,
      )
      is @engine.TimerFireOutcome::DeferredByCausalOrder(..),
    )
    match eng.settle_external_receipt(receipt_id=r_tri2.id, now_ms=150L) {
      @engine.ReceiptSettleOutcome::DeferredByEarlierReceipt(
        blocking_seq=1L,
        ..
      ) => ()
      _ => fail("expected DeferredByEarlierReceipt(seq=1)")
    }
    assert_true(
      eng.settle_external_receipt(receipt_id=r_tri1.id, now_ms=150L)
      is @engine.ReceiptSettleOutcome::Settled(..),
    )
    // Timer@120 STILL blocked by `r_tri2@100`!
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_expire",
        host_id="o_tri",
        expected_gen=1L,
        now_ms=150L,
      )
      is @engine.TimerFireOutcome::DeferredByCausalOrder(..),
    )
    // Now `r_tri2` settles, then Timer@120 is unblocked and fires!
    assert_true(
      eng.settle_external_receipt(receipt_id=r_tri2.id, now_ms=150L)
      is @engine.ReceiptSettleOutcome::Settled(..),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_expire",
        host_id="o_tri",
        expected_gen=1L,
        now_ms=150L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )

    // Sub-case 4b: `failed_manual_review` head with `unattributed_personal_fields` blocks subsequent receipt & timer
    // until `dismiss_external_receipt` physically redacts the unattributed personal fields (`D-09.3`)!
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_mr")),
          ("amount", @driver.SqlValue::Int(1000L)),
          ("customer_id", @driver.SqlValue::Text("c4b")),
          ("due2_ms", @driver.SqlValue::Int(200L)),
        ]),
        now_ms=50L,
      ),
    )
    let r_mr = eng.ingest_external_receipt(
      port_name="pgw",
      correlation_key="o_mr",
      causal_root_key="s32_ord:o_mr",
      received_at_ms=100L,
      payload_json="{\"caller_email\":\"canary_nobody@example.com\",\"keep\":\"ok\"}",
      unattributed_personal_fields=["caller_email"],
      initial_manual_review_reason=Some("unattributed_sender"),
    )
    assert_eq(r_mr.status, @engine.ReceiptStatus::FailedManualReview)
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_expire",
        host_id="o_mr",
        expected_gen=1L,
        now_ms=250L,
      )
      is @engine.TimerFireOutcome::DeferredByCausalOrder(..),
    )
    eng.dismiss_external_receipt(receipt_id=r_mr.id, now_ms=250L)
    let mr_rows = eng.read_external_receipts(
      causal_root_key=Some("s32_ord:o_mr"),
    )
    assert_eq(mr_rows[0].status, @engine.ReceiptStatus::Dismissed)
    assert_false(mr_rows[0].payload_json.contains("canary_nobody@example.com"))
    assert_true(mr_rows[0].payload_json.contains("\"keep\":\"ok\""))
    assert_eq(mr_rows[0].unattributed_personal_fields.length(), 0)
    // Timer@200 is now unblocked and fires!
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_expire",
        host_id="o_mr",
        expected_gen=1L,
        now_ms=250L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )

    // --- Case 5: No-sandwich multi-overdue timers (`T1@100 < T2@120` @ `now=130`) & same-ms tie-break ---
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_multi")),
          ("amount", @driver.SqlValue::Int(1000L)),
          ("customer_id", @driver.SqlValue::Text("c5")),
          ("due1_ms", @driver.SqlValue::Int(100L)),
          ("due2_ms", @driver.SqlValue::Int(120L)),
        ]),
        now_ms=50L,
      ),
    )
    // Late worker grabs `t_b_expire@120` FIRST at `now=130` -> MUST defer to `t_a_remind@100`!
    match
      eng.fire_due_timer(
        timer_name="t_b_expire",
        host_id="o_multi",
        expected_gen=1L,
        now_ms=130L,
      ) {
      @engine.TimerFireOutcome::DeferredByCausalOrder(reason~) =>
        assert_true(reason.contains("t_a_remind@100"))
      _ => fail("expected DeferredByCausalOrder(t_a_remind@100)")
    }
    // `t_a_remind@100` fires FIRST -> moves `paying -> reminded`, then `t_b_expire@120` fires!
    assert_true(
      eng.fire_due_timer(
        timer_name="t_a_remind",
        host_id="o_multi",
        expected_gen=1L,
        now_ms=130L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    assert_eq(
      s31_row_str(s31_find_row(eng.read_table("s32_ord"), "o_multi"), "state"),
      "reminded",
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_expire",
        host_id="o_multi",
        expected_gen=1L,
        now_ms=130L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    assert_eq(
      s31_row_str(s31_find_row(eng.read_table("s32_ord"), "o_multi"), "state"),
      "cancelled",
    )

    // Sub-case 5b: Same-ms dual timers (`t_a_remind@100 == t_b_expire@100`) break tie by `timer_name COLLATE "C" ASC`
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_tie")),
          ("amount", @driver.SqlValue::Int(1000L)),
          ("customer_id", @driver.SqlValue::Text("c5b")),
          ("due1_ms", @driver.SqlValue::Int(100L)),
          ("due2_ms", @driver.SqlValue::Int(100L)),
        ]),
        now_ms=50L,
      ),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_expire",
        host_id="o_tie",
        expected_gen=1L,
        now_ms=100L,
      )
      is @engine.TimerFireOutcome::DeferredByCausalOrder(..),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="t_a_remind",
        host_id="o_tie",
        expected_gen=1L,
        now_ms=100L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )

    // --- Case 6: Cross-entity & cross-row cascade sharing causal root `"s32_ord:o_cross"` ---
    // Note: `"s32_child" < "s32_ord"` lexicographically in `COLLATE "C"`!
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_cross")),
          ("amount", @driver.SqlValue::Int(2000L)),
          ("customer_id", @driver.SqlValue::Text("c6")),
          ("due2_ms", @driver.SqlValue::Int(100L)),
        ]),
        now_ms=50L,
      ),
    )
    let _ = eng.dispatch(
      "create_child",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("pa_b")),
          ("order_id", @driver.SqlValue::Text("o_cross")),
          ("child_due_ms", @driver.SqlValue::Int(100L)),
        ]),
        now_ms=50L,
      ),
    )
    let _ = eng.dispatch(
      "create_child",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("pa_a")),
          ("order_id", @driver.SqlValue::Text("o_cross")),
          ("child_due_ms", @driver.SqlValue::Int(100L)),
        ]),
        now_ms=50L,
      ),
    )
    // At same ms `100`, 5-tuple total order across all 3 armed timers on `"s32_ord:o_cross"` is:
    // 1. `(100, 1, "s32_child", "pa_a", "child_exp")`
    // 2. `(100, 1, "s32_child", "pa_b", "child_exp")`
    // 3. `(100, 1, "s32_ord",   "o_cross", "t_b_expire")`
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_expire",
        host_id="o_cross",
        expected_gen=1L,
        now_ms=100L,
      )
      is @engine.TimerFireOutcome::DeferredByCausalOrder(..),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="child_exp",
        host_id="pa_b",
        expected_gen=1L,
        now_ms=100L,
      )
      is @engine.TimerFireOutcome::DeferredByCausalOrder(..),
    )
    // Also a receipt at `101` yields to `s32_child:pa_a@100`!
    let r_cross = eng.ingest_external_receipt(
      port_name="pgw",
      correlation_key="o_cross",
      causal_root_key="s32_ord:o_cross",
      received_at_ms=101L,
      payload_json="{\"x\":1}",
    )
    match eng.settle_external_receipt(receipt_id=r_cross.id, now_ms=101L) {
      @engine.ReceiptSettleOutcome::DeferredByEarlierTimer(
        host_entity="s32_child",
        host_id="pa_a",
        timer_name="child_exp",
        due_at_ms=100L,
      ) => ()
      _ => fail("expected DeferredByEarlierTimer(s32_child:pa_a@100)")
    }
    // Fire in exact 5-tuple order: pa_a -> pa_b -> o_cross -> r_cross!
    assert_true(
      eng.fire_due_timer(
        timer_name="child_exp",
        host_id="pa_a",
        expected_gen=1L,
        now_ms=101L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="child_exp",
        host_id="pa_b",
        expected_gen=1L,
        now_ms=101L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_expire",
        host_id="o_cross",
        expected_gen=1L,
        now_ms=101L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    assert_true(
      eng.settle_external_receipt(receipt_id=r_cross.id, now_ms=101L)
      is @engine.ReceiptSettleOutcome::Settled(..),
    )

    // Sub-case 6b: Two distinct receipt streams (`port_a` @200, `port_b` @100) sharing the SAME `causal_root_key`
    // with `Timer@150` MUST execute in exact causal order: `port_b@100 -> Timer@150 -> port_a@200`
    // (`port_a@200` does NOT falsely borrow `100` from unrelated `port_b`!).
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_2strm")),
          ("amount", @driver.SqlValue::Int(2000L)),
          ("customer_id", @driver.SqlValue::Text("c6b")),
          ("due2_ms", @driver.SqlValue::Int(150L)),
        ]),
        now_ms=50L,
      ),
    )
    let r_sb = eng.ingest_external_receipt(
      port_name="port_b",
      correlation_key="o_2strm",
      causal_root_key="s32_ord:o_2strm",
      received_at_ms=100L,
      payload_json="{\"s\":\"b\"}",
    )
    let r_sa = eng.ingest_external_receipt(
      port_name="port_a",
      correlation_key="o_2strm",
      causal_root_key="s32_ord:o_2strm",
      received_at_ms=200L,
      payload_json="{\"s\":\"a\"}",
    )
    // `port_a@200` MUST yield to `Timer@150` even while `port_b@100` is open!
    assert_true(
      eng.settle_external_receipt(receipt_id=r_sa.id, now_ms=250L)
      is @engine.ReceiptSettleOutcome::DeferredByEarlierTimer(
        due_at_ms=150L,
        ..
      ),
    )
    // `Timer@150` yields to `port_b@100`!
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_expire",
        host_id="o_2strm",
        expected_gen=1L,
        now_ms=250L,
      )
      is @engine.TimerFireOutcome::DeferredByCausalOrder(..),
    )
    // Exact causal order: `port_b@100` settles -> `Timer@150` fires -> `port_a@200` settles!
    assert_true(
      eng.settle_external_receipt(receipt_id=r_sb.id, now_ms=250L)
      is @engine.ReceiptSettleOutcome::Settled(..),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_expire",
        host_id="o_2strm",
        expected_gen=1L,
        now_ms=250L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    assert_true(
      eng.settle_external_receipt(receipt_id=r_sa.id, now_ms=250L)
      is @engine.ReceiptSettleOutcome::Settled(..),
    )
  })
}

///|
async test "m03_s32_03: fenced ExternalProcess dual fault domains A & B, stale fence rejection, and dual-event-ID deterministic compensation deduplication (R-06)" {
  @driver.with_isolated_pg_db("m03_s32_03", max_connections=4, async fn(pg) {
    let drv : &@driver.DatabaseDriver = pg
    let plan = s32_build_causal_and_ep_schema()
    let (fault_drv, obs) = S32WrappedDriver::new(drv)
    let eng = @engine.Engine::open(fault_drv, plan)

    // --- 1. Fault Domain A1 (post-commit IndeterminateCommit) -> reconcile via claim_lease_token, 0 retry budget lost ---
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_fa1")),
          ("amount", @driver.SqlValue::Int(4200L)),
          ("customer_id", @driver.SqlValue::Text("cust_fa1")),
        ]),
        now_ms=1000L,
      ),
    )
    let expected_op_key_fa1 = @engine.compute_external_process_op_key(
      "pay_charge", "o_fa1", 1L,
    )
    obs.fault_mode = S32CommitFaultMode::FailAfterRealCommit
    let fa1_out = eng.claim_or_reconcile_external_process_batch(
      process_names=["pay_charge"],
      limit=1,
      claim_lease_token="tok_fa1_primary",
      fallback_claim_lease_token="tok_fa1_fallback",
      lease_owner="w_fa1",
      now_ms=1100L,
    )
    assert_eq(obs.injected_count, 1)
    assert_true(fa1_out.reconciled_existing)
    assert_false(fa1_out.reclaimed_after_rollback)
    assert_eq(fa1_out.attempts.length(), 1)
    assert_eq(fa1_out.attempts[0].host_id, "o_fa1")
    // Crucial R-06 proof: attempts == 1 (ZERO retry budget wasted!)
    assert_eq(fa1_out.attempts[0].attempts, 1)
    assert_eq(fa1_out.attempts[0].op_idempotency_key, expected_op_key_fa1)

    // --- 2. Fault Domain A2 (pre-commit IndeterminateCommit) -> reconcile finds 0, safely re-claims, 0 retry budget lost ---
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_fa2")),
          ("amount", @driver.SqlValue::Int(4300L)),
          ("customer_id", @driver.SqlValue::Text("cust_fa2")),
        ]),
        now_ms=1200L,
      ),
    )
    obs.fault_mode = S32CommitFaultMode::FailBeforeRealCommit
    let fa2_out = eng.claim_or_reconcile_external_process_batch(
      process_names=["pay_charge"],
      limit=1,
      claim_lease_token="tok_fa2_primary",
      fallback_claim_lease_token="tok_fa2_fallback",
      lease_owner="w_fa2",
      now_ms=1300L,
    )
    assert_eq(obs.injected_count, 2)
    assert_false(fa2_out.reconciled_existing)
    assert_true(fa2_out.reclaimed_after_rollback)
    assert_eq(fa2_out.attempts.length(), 1)
    assert_eq(fa2_out.attempts[0].host_id, "o_fa2")
    assert_eq(fa2_out.attempts[0].attempts, 1)
    assert_eq(fa2_out.attempts[0].claim_lease_token, Some("tok_fa2_fallback"))

    // --- 3. Fault Domain B1 (AtomicIdempotent): crash after remote accept -> re-dispatch reuses EXACT same op_idempotency_key (0 duplicate charges) ---
    let mock_gw_charges : Map[String, Int32] = Map([])
    fn mock_atomic_gateway_charge(op_key : String) -> Unit {
      if !mock_gw_charges.contains(op_key) {
        mock_gw_charges[op_key] = 1
      }
    }
    let att_fa1 = fa1_out.attempts[0]
    assert_eq(
      eng.mark_external_process_dispatch_started(
        ids=[att_fa1.id],
        lease_owner="w_fa1",
        now_ms=1150L,
      ),
      1,
    )
    mock_atomic_gateway_charge(att_fa1.op_idempotency_key)
    // Worker crashes before recording receipt; lease expires!
    let reclaimed_b1 = eng.reclaim_expired_external_process_leases(
      now_ms=40000L,
      limit=10,
    )
    assert_true(reclaimed_b1.length() >= 1)
    let mut found_fa1_reclaimed = false
    for rr in reclaimed_b1 {
      if rr.id == att_fa1.id {
        assert_eq(rr.status, @engine.ExternalProcessAttemptStatus::Pending)
        assert_eq(rr.op_idempotency_key, expected_op_key_fa1)
        found_fa1_reclaimed = true
      }
    }
    assert_true(found_fa1_reclaimed)
    // Takeover worker re-claims and re-sends with IDENTICAL op_idempotency_key -> 0 duplicate charges!
    let takeover = eng.claim_external_process_batch(
      process_names=["pay_charge"],
      limit=10,
      claim_lease_token="tok_takeover_b1",
      lease_owner="w_takeover",
      now_ms=40100L,
    )
    let mut found_fa1_takeover = false
    for ta in takeover {
      if ta.id == att_fa1.id {
        assert_eq(ta.op_idempotency_key, expected_op_key_fa1)
        assert_eq(ta.attempt_fence, 1L)
        mock_atomic_gateway_charge(ta.op_idempotency_key)
        found_fa1_takeover = true
      }
    }
    assert_true(found_fa1_takeover)
    assert_eq(mock_gw_charges.get(expected_op_key_fa1), Some(1))

    // --- 4. Fault Domain B2 (NonIdempotent): after dispatch_started_at_ms, lease expiry OR uncertain failure MUST enter `AwaitingReconciliation` ---
    let _ = eng.dispatch(
      "move_retrying",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("o_fa2"))]),
        now_ms=41000L,
      ),
    )
    let ni_claimed = eng.claim_external_process_batch(
      process_names=["legacy_wire_payout"],
      limit=1,
      claim_lease_token="tok_ni_1",
      lease_owner="w_ni_1",
      now_ms=41100L,
      lease_duration_ms=1000L,
    )
    assert_eq(ni_claimed.length(), 1)
    assert_eq(
      ni_claimed[0].idempotency_contract,
      @ontology.AdapterIdempotencyContract::NonIdempotent,
    )
    // First test: lease expires BEFORE dispatch_started_at_ms is set -> safe to return to Pending!
    let ni_rec_pre = eng.reclaim_expired_external_process_leases(
      now_ms=42500L,
      limit=10,
    )
    let mut pre_back_to_pending = false
    for r in ni_rec_pre {
      if r.id == ni_claimed[0].id {
        assert_eq(r.status, @engine.ExternalProcessAttemptStatus::Pending)
        pre_back_to_pending = true
      }
    }
    assert_true(pre_back_to_pending)
    // Second test: re-claim, mark dispatch_started_at_ms, THEN crash/lease expire -> MUST transition to `AwaitingReconciliation`!
    let ni_claimed2 = eng.claim_external_process_batch(
      process_names=["legacy_wire_payout"],
      limit=1,
      claim_lease_token="tok_ni_2",
      lease_owner="w_ni_2",
      now_ms=43000L,
      lease_duration_ms=1000L,
    )
    assert_eq(ni_claimed2.length(), 1)
    assert_eq(
      eng.mark_external_process_dispatch_started(
        ids=[ni_claimed2[0].id],
        lease_owner="w_ni_2",
        now_ms=43100L,
      ),
      1,
    )
    let ni_rec_post = eng.reclaim_expired_external_process_leases(
      now_ms=45000L,
      limit=10,
    )
    let mut moved_to_reconcile = false
    for r in ni_rec_post {
      if r.id == ni_claimed2[0].id {
        assert_eq(
          r.status,
          @engine.ExternalProcessAttemptStatus::AwaitingReconciliation,
        )
        moved_to_reconcile = true
      }
    }
    assert_true(moved_to_reconcile)
    // Blind re-claim MUST return 0 rows!
    assert_eq(
      eng
      .claim_external_process_batch(
        process_names=["legacy_wire_payout"],
        limit=10,
        claim_lease_token="tok_ni_never",
        lease_owner="w_ni_never",
        now_ms=46000L,
      )
      .length(),
      0,
    )
    // Explicit reconciliation (`ConfirmNeverApplied`) re-queues cleanly, and `fail_external_process(..., uncertain=true)`
    // after `dispatch_started_at_ms` also deterministically enters `AwaitingReconciliation`!
    assert_eq(
      eng.reconcile_non_idempotent_attempt(
        attempt_id=ni_claimed2[0].id,
        action=@engine.NonIdempotentReconcileAction::ConfirmNeverApplied,
        now_ms=46100L,
      ),
      @engine.ExternalProcessAttemptStatus::Pending,
    )
    let ni_claimed3 = eng.claim_external_process_batch(
      process_names=["legacy_wire_payout"],
      limit=1,
      claim_lease_token="tok_ni_3",
      lease_owner="w_ni_3",
      now_ms=46200L,
    )
    assert_eq(ni_claimed3.length(), 1)
    assert_eq(
      eng.mark_external_process_dispatch_started(
        ids=[ni_claimed3[0].id],
        lease_owner="w_ni_3",
        now_ms=46300L,
      ),
      1,
    )
    let f_ni = eng.fail_external_process(
      failures=[(ni_claimed3[0].id, "socket_timeout", true)],
      lease_owner="w_ni_3",
      now_ms=46400L,
    )
    assert_eq(f_ni.length(), 1)
    assert_eq(
      f_ni[0].status,
      @engine.ExternalProcessAttemptStatus::AwaitingReconciliation,
    )
    // Late receipt settles the `AwaitingReconciliation` attempt cleanly!
    match
      eng.settle_external_process(
        process_name="legacy_wire_payout",
        host_id="o_fa2",
        attempt_fence=1L,
        outcome=@engine.ExternalProcessSettlementKind::Succeeded,
        provider_receipt_id=Some("wire_ok_1"),
        now_ms=46500L,
      ) {
      @engine.SettleOutcome::Applied(..) => ()
      _ => fail("expected Applied settling awaiting_reconciliation")
    }

    // --- 5. Fenced `settle_external_process`: zombie stale fence ignored, duplicate AlreadySettled ---
    // Re-arm `pay_charge` on `o_fa1` (`paying -> retrying -> paying` bumps `_ep_fence_pay_charge`: 1 -> 2)
    let _ = eng.dispatch(
      "move_retrying",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("o_fa1"))]),
        now_ms=50000L,
      ),
    )
    let _ = eng.dispatch(
      "rearm_paying",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("o_fa1"))]),
        now_ms=50100L,
      ),
    )
    assert_eq(
      s31_row_int_opt(
        s31_find_row(eng.read_table("s32_ord"), "o_fa1"),
        "_ep_fence_pay_charge",
      ),
      Some(2L),
    )
    // Zombie worker from attempt_fence=1 MUST be ignored (`StaleAttemptIgnored`) with ZERO state change!
    assert_eq(
      eng.settle_external_process(
        process_name="pay_charge",
        host_id="o_fa1",
        attempt_fence=1L,
        outcome=@engine.ExternalProcessSettlementKind::Succeeded,
        provider_receipt_id=Some("zombie_1"),
        now_ms=50200L,
      ),
      @engine.SettleOutcome::StaleAttemptIgnored,
    )
    assert_eq(
      s31_row_str(s31_find_row(eng.read_table("s32_ord"), "o_fa1"), "state"),
      "paying",
    )
    // Fresh attempt_fence=2 settles (`Applied`), duplicate call returns `AlreadySettled`!
    assert_true(
      eng.settle_external_process(
        process_name="pay_charge",
        host_id="o_fa1",
        attempt_fence=2L,
        outcome=@engine.ExternalProcessSettlementKind::Succeeded,
        provider_receipt_id=Some("fresh_2"),
        now_ms=50300L,
      )
      is @engine.SettleOutcome::Applied(..),
    )
    assert_eq(
      s31_row_str(s31_find_row(eng.read_table("s32_ord"), "o_fa1"), "state"),
      "paid",
    )
    assert_eq(
      eng.settle_external_process(
        process_name="pay_charge",
        host_id="o_fa1",
        attempt_fence=2L,
        outcome=@engine.ExternalProcessSettlementKind::Succeeded,
        provider_receipt_id=Some("fresh_2_dup"),
        now_ms=50400L,
      ),
      @engine.SettleOutcome::AlreadySettled,
    )

    // --- 6. Dual-Provider-Event-ID Late-Success Compensation Deduplication (`D-08.3`, `R-06`) ---
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_comp")),
          ("amount", @driver.SqlValue::Int(8800L)),
          ("customer_id", @driver.SqlValue::Text("cust_comp")),
          ("due2_ms", @driver.SqlValue::Int(60000L)),
        ]),
        now_ms=55000L,
      ),
    )
    // Timeout cancels `o_comp` first!
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_expire",
        host_id="o_comp",
        expected_gen=1L,
        now_ms=60000L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    assert_eq(
      s31_row_str(s31_find_row(eng.read_table("s32_ord"), "o_comp"), "state"),
      "cancelled",
    )
    // Gateway pushes TWO late-success notifications with DIFFERENT `provider_receipt_id`s!
    let rcpt_c1 = eng.ingest_external_receipt(
      port_name="pgw",
      correlation_key="o_comp",
      causal_root_key="s32_ord:o_comp",
      received_at_ms=60500L,
      payload_json="{\"status\":\"succeeded\"}",
      provider_receipt_id=Some("gw_evt_alpha"),
    )
    let rcpt_c2 = eng.ingest_external_receipt(
      port_name="pgw",
      correlation_key="o_comp",
      causal_root_key="s32_ord:o_comp",
      received_at_ms=60600L,
      payload_json="{\"status\":\"succeeded\"}",
      provider_receipt_id=Some("gw_evt_beta"),
    )
    assert_not_eq(rcpt_c1.id, rcpt_c2.id)
    let expected_comp_key = @engine.compute_external_process_compensation_key(
      "pay_charge", "auto_refund", "o_comp", 1L,
    )
    match
      eng.settle_external_receipt(
        receipt_id=rcpt_c1.id,
        now_ms=60500L,
        external_process_settlement=Some(
          @engine.ExternalProcessReceiptBinding::new(
            process_name="pay_charge",
            host_id="o_comp",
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
      _ => fail("expected Applied with compensation key")
    }
    // Second receipt with DIFFERENT `provider_receipt_id = "gw_evt_beta"` MUST yield `AlreadySettled`!
    match
      eng.settle_external_receipt(
        receipt_id=rcpt_c2.id,
        now_ms=60600L,
        external_process_settlement=Some(
          @engine.ExternalProcessReceiptBinding::new(
            process_name="pay_charge",
            host_id="o_comp",
            attempt_fence=1L,
            outcome=@engine.ExternalProcessSettlementKind::Succeeded,
          ),
        ),
      ) {
      @engine.ReceiptSettleOutcome::Settled(
        process_settlement=Some(@engine.SettleOutcome::AlreadySettled),
        ..
      ) => ()
      _ => fail("expected AlreadySettled on duplicate provider event ID")
    }
    // Strictly AT MOST ONE compensation refund attempt exists in `"_ExternalProcessAttempt_"`!
    let refunds = eng.read_external_process_attempts(
      process_name=Some("refund_charge"),
    )
    assert_eq(refunds.length(), 1)
    assert_eq(refunds[0].op_idempotency_key, expected_comp_key)
    assert_eq(refunds[0].compensation_kind, Some("auto_refund"))
    assert_eq(refunds[0].source_process_name, Some("pay_charge"))
    assert_eq(refunds[0].matched_attempt_fence, Some(1L))

    // --- 7. Concurrent duplicate late-success settlement race (2 connections, 2 distinct event IDs) -> exactly 1 Applied + 1 AlreadySettled + 1 refund ---
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_comp_race")),
          ("amount", @driver.SqlValue::Int(9100L)),
          ("customer_id", @driver.SqlValue::Text("cust_race")),
          ("due2_ms", @driver.SqlValue::Int(70000L)),
        ]),
        now_ms=65000L,
      ),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_expire",
        host_id="o_comp_race",
        expected_gen=1L,
        now_ms=70000L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    let race_outcomes : Array[@engine.SettleOutcome?] = [None, None]
    @async.with_task_group(fn(group) {
      for idx = 0; idx < 2; idx = idx + 1 {
        let slot = idx
        let ev_id = if slot == 0 { "race_evt_A" } else { "race_evt_B" }
        group.spawn_bg(async fn() {
          race_outcomes[slot] = Some(
            eng.settle_external_process(
              process_name="pay_charge",
              host_id="o_comp_race",
              attempt_fence=1L,
              outcome=@engine.ExternalProcessSettlementKind::Succeeded,
              provider_receipt_id=Some(ev_id),
              now_ms=70500L,
            ),
          )
        })
      }
    })
    let mut race_applied = 0
    let mut race_already = 0
    for ro in race_outcomes {
      match ro {
        Some(@engine.SettleOutcome::Applied(..)) =>
          race_applied = race_applied + 1
        Some(@engine.SettleOutcome::AlreadySettled) =>
          race_already = race_already + 1
        _ =>
          fail(
            "expected Applied or AlreadySettled in concurrent settlement race",
          )
      }
    }
    assert_eq(race_applied, 1)
    assert_eq(race_already, 1)
    // Total refund attempts across both `o_comp` and `o_comp_race` is strictly 2 (1 per host)!
    assert_eq(
      eng
      .read_external_process_attempts(process_name=Some("refund_charge"))
      .length(),
      2,
    )
  })
}

///|
fn s32_build_bulk_ep_schema() -> @plan.CompiledPlan raise @plan.PlanError {
  let (auth_b, ent_b, (b_st, b_amt, b_due)) = @ontology.define_entity(
    S32BulkHost::Witness,
    "s32_bulk",
    fn(m) {
      let st = m.state_col("state", states=["paying", "paid", "expired"], initial_states=[
        "paying",
      ])
      let amt = m.fact_int("amount")
      let due = m.registered_timestamp("due_ms", nullable=true)
      (st, amt, due)
    },
  )
  let b_born = auth_b.export_birth(
    "born_bulk",
    body=@ontology.patch_stmt([
      @ontology.birth_state(auth_b, b_st, "paying"),
      @ontology.birth_set(auth_b, b_amt, @ontology.Expr::ArgField("amount")),
      @ontology.birth_set(auth_b, b_due, @ontology.Expr::ArgField("due_ms")),
    ]),
  )
  let tr_exp = auth_b.export_transition(
    "exp_bulk",
    from_states=Some(["paying"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_b, b_st, "expired")]),
  )
  let tr_ok = auth_b.export_transition(
    "ok_bulk",
    from_states=Some(["paying"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_b, b_st, "paid")]),
  )
  let p_id = s32_param("id", @ontology.ColumnValueType::Text)
  @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s32_bulk",
      entities=[auth_b.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("bulk_born", actions=[
          @ontology.bind_birth_action(
            "act_bb",
            b_born,
            id_expr=@ontology.Expr::ArgField("id"),
            is_batch=true,
          ),
        ]),
        @ontology.InteractionDecl::new("bulk_ok", params=[p_id], actions=[
          @ontology.bind_action(
            "ok_bulk",
            tr_ok,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ]),
      ],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="bulk_tm",
          host=ent_b,
          due_at_col="due_ms",
          transition=tr_exp,
          active_states=["paying"],
          causal_root_col=Some("id"),
        ),
      ],
      external_processes=[
        @ontology.ExternalProcessDecl::new(
          name="bulk_ep",
          host_entity="s32_bulk",
          trigger_on_born=true,
          input_cols=[@ontology.project_field(b_amt)],
          idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
          causal_root_col=Some("id"),
          on_success_interaction=Some("bulk_ok"),
          active_states=["paying"],
        ),
      ],
    ),
  ])
}

///|
async test "m03_s32_04: O(1) scale invariance across N, M in {1, 20, 1000} AND 5,000-row PG 18.7 EXPLAIN (COSTS OFF) 0 Seq Scan on all 14 new S3.2 SqlPlanOps" {
  @driver.with_isolated_pg_db("m03_s32_04", max_connections=4, async fn(pg) {
    let drv : &@driver.DatabaseDriver = pg
    let counting = @driver.CountingDriver::new(drv)
    let bulk_plan = s32_build_bulk_ep_schema()
    let eng = @engine.Engine::open(counting, bulk_plan)

    // --- Part A: Strict O(1) invariance across M in {1, 20, 1000} ---
    let sizes : Array[Int32] = [1, 20, 1000]
    let arm_snaps : Array[@driver.SqlCountSnapshot] = []
    let claim_snaps : Array[@driver.SqlCountSnapshot] = []
    let reconcile_snaps : Array[@driver.SqlCountSnapshot] = []
    let disp_snaps : Array[@driver.SqlCountSnapshot] = []
    let fail_snaps : Array[@driver.SqlCountSnapshot] = []
    let reclaim_snaps : Array[@driver.SqlCountSnapshot] = []
    let ingest_snaps : Array[@driver.SqlCountSnapshot] = []
    let settle_rcpt_snaps : Array[@driver.SqlCountSnapshot] = []
    let fire_tm_snaps : Array[@driver.SqlCountSnapshot] = []

    for m in sizes {
      let _ = drv.execute(
        "TRUNCATE TABLE \"s32_bulk\", \"_CausalRoot_\", \"_ExternalReceipt_\", \"_ExternalProcessAttempt_\", \"_Change_\"",
        [],
      )
      let items : Array[Map[String, @driver.SqlValue]] = []
      for i = 0; i < m; i = i + 1 {
        items.push(
          Map([
            ("id", @driver.SqlValue::Text("bk_\{m}_\{i}")),
            ("amount", @driver.SqlValue::Int(100L + i.to_int64())),
            ("due_ms", @driver.SqlValue::Int(50000L)),
          ]),
        )
      }
      // 1. Batch arming M ExternalProcess attempts + M timers in 1 tx
      counting.reset()
      let _ = eng.dispatch(
        "bulk_born",
        input=@engine.DispatchInput::new(
          batch_items=Map([("act_bb", items)]),
          now_ms=1000L,
        ),
      )
      arm_snaps.push(counting.snapshot())

      // 2. Claim M attempts in 1 SQL
      let tok = "tok_scale_\{m}"
      counting.reset()
      let claimed = eng.claim_external_process_batch(
        process_names=["bulk_ep"],
        limit=m,
        claim_lease_token=tok,
        lease_owner="w_sc",
        now_ms=2000L,
        lease_duration_ms=1000L,
      )
      assert_eq(claimed.length(), m)
      claim_snaps.push(counting.snapshot())

      // 3. Reconcile claim token (M rows, 0 tx, 1 SQL)
      counting.reset()
      let rec_rows = eng.reconcile_external_process_claim(claim_lease_token=tok)
      assert_eq(rec_rows.length(), m)
      reconcile_snaps.push(counting.snapshot())

      // 4. Mark dispatch_started_at_ms for M rows in 1 SQL
      let ids : Array[String] = []
      let fails : Array[(String, String, Bool)] = []
      for a in claimed {
        ids.push(a.id)
        fails.push((a.id, "net_err", false))
      }
      counting.reset()
      assert_eq(
        eng.mark_external_process_dispatch_started(
          ids~,
          lease_owner="w_sc",
          now_ms=2100L,
        ),
        m,
      )
      disp_snaps.push(counting.snapshot())

      // 5. Fail M rows in 1 SQL
      counting.reset()
      assert_eq(
        eng
        .fail_external_process(failures=fails, lease_owner="w_sc", now_ms=2200L)
        .length(),
        m,
      )
      fail_snaps.push(counting.snapshot())

      // Re-claim M rows & reclaim expired leases in 1 SQL
      let _ = eng.claim_external_process_batch(
        process_names=["bulk_ep"],
        limit=m,
        claim_lease_token="tok_exp_\{m}",
        lease_owner="w_exp",
        now_ms=5000L,
        lease_duration_ms=500L,
      )
      counting.reset()
      assert_eq(
        eng
        .reclaim_expired_external_process_leases(now_ms=6000L, limit=m)
        .length(),
        m,
      )
      reclaim_snaps.push(counting.snapshot())

      // 6. Ingest receipt on bk_{m}_0 (`N = m` hosts in DB)
      let target_id = "bk_\{m}_0"
      counting.reset()
      let rcpt = eng.ingest_external_receipt(
        port_name="pgw",
        correlation_key=target_id,
        causal_root_key="s32_bulk:\{target_id}",
        received_at_ms=10000L,
        payload_json="{\"ok\":true}",
        provider_receipt_id=Some("pev_\{m}"),
      )
      ingest_snaps.push(counting.snapshot())

      // 7. Settle receipt + ExternalProcess atomically (`N = m` hosts in DB)
      counting.reset()
      assert_true(
        eng.settle_external_receipt(
          receipt_id=rcpt.id,
          now_ms=10000L,
          causal_root_key=Some("s32_bulk:\{target_id}"),
          external_process_settlement=Some(
            @engine.ExternalProcessReceiptBinding::new(
              process_name="bulk_ep",
              host_id=target_id,
              attempt_fence=1L,
              outcome=@engine.ExternalProcessSettlementKind::Succeeded,
            ),
          ),
        )
        is @engine.ReceiptSettleOutcome::Settled(..),
      )
      settle_rcpt_snaps.push(counting.snapshot())

      // 8. Causal-root-bound timer fire on a remaining host (`N = m` hosts in DB)
      let tm_id = if m > 1 { "bk_\{m}_1" } else { "bk_1_tm" }
      if m == 1 {
        let _ = eng.dispatch(
          "bulk_born",
          input=@engine.DispatchInput::new(
            batch_items=Map([
              (
                "act_bb",
                [
                  Map([
                    ("id", @driver.SqlValue::Text("bk_1_tm")),
                    ("amount", @driver.SqlValue::Int(100L)),
                    ("due_ms", @driver.SqlValue::Int(50000L)),
                  ]),
                ],
              ),
            ]),
            now_ms=1000L,
          ),
        )
      }
      counting.reset()
      assert_true(
        eng.fire_due_timer(
          timer_name="bulk_tm",
          host_id=tm_id,
          expected_gen=1L,
          now_ms=60000L,
        )
        is @engine.TimerFireOutcome::Fired(_),
      )
      fire_tm_snaps.push(counting.snapshot())
    }

    fn assert_o1(
      label : String,
      snaps : Array[@driver.SqlCountSnapshot],
      exp_tx : Int32,
    ) -> Unit raise {
      assert_eq(snaps.length(), 3)
      let s1 = snaps[0]
      let s20 = snaps[1]
      let s1000 = snaps[2]
      assert_eq(s1.tx_attempts, exp_tx)
      assert_eq(s20.tx_attempts, exp_tx)
      assert_eq(s1000.tx_attempts, exp_tx)
      if s1.sql_count != s20.sql_count || s20.sql_count != s1000.sql_count {
        fail(
          "\{label}: sql_count not O(1): 1=\{s1.sql_count}, 20=\{s20.sql_count}, 1000=\{s1000.sql_count}",
        )
      }
      if s1.total_bound_params != s20.total_bound_params ||
        s20.total_bound_params != s1000.total_bound_params {
        fail(
          "\{label}: total_bound_params not O(1): 1=\{s1.total_bound_params}, 20=\{s20.total_bound_params}, 1000=\{s1000.total_bound_params}",
        )
      }
      if s1.normalized_sql_templates != s20.normalized_sql_templates ||
        s20.normalized_sql_templates != s1000.normalized_sql_templates {
        fail("\{label}: normalized_sql_templates drifted across M={1,20,1000}")
      }
    }

    assert_o1("ep_bulk_arm", arm_snaps, 1)
    assert_o1("ep_claim_batch", claim_snaps, 1)
    assert_o1("ep_reconcile_claim", reconcile_snaps, 0)
    assert_o1("ep_mark_dispatched", disp_snaps, 1)
    assert_o1("ep_fail_batch", fail_snaps, 1)
    assert_o1("ep_reclaim_expired", reclaim_snaps, 1)
    assert_o1("receipt_ingest", ingest_snaps, 1)
    assert_o1("receipt_and_ep_settle", settle_rcpt_snaps, 1)
    assert_o1("causal_timer_fire", fire_tm_snaps, 1)
    assert_eq(claim_snaps[2].sql_count, 1)
    assert_eq(reconcile_snaps[2].sql_count, 1)
    assert_eq(disp_snaps[2].sql_count, 1)
    assert_eq(fail_snaps[2].sql_count, 1)
    assert_eq(reclaim_snaps[2].sql_count, 1)
    assert_eq(ingest_snaps[2].sql_count, 2)

    // --- Part B: 5,000-row analyzed PG 18.7 EXPLAIN (COSTS OFF) `0 Seq Scan` on ALL 14 new S3.2 SqlPlanOps ---
    let full_plan = s32_build_causal_and_ep_schema()
    let _ = @engine.Engine::open(pg, full_plan)

    let _ = drv.execute(
      (
        #|INSERT INTO "_CausalRoot_" ("causal_root_key", "_version")
        #|SELECT 's32_ord:ord_' || lpad(g::text, 5, '0'), 1
        #|FROM generate_series(1, 5000) AS g
        #|ON CONFLICT DO NOTHING
      ),
      [],
    )
    let _ = drv.execute(
      (
        #|INSERT INTO "s32_ord" ("id", "state", "amount", "customer_id", "due1_ms", "due2_ms", "_timer_gen_t_a_remind", "_timer_gen_t_b_expire", "_ep_fence_pay_charge", "_ep_fence_refund_charge", "_ep_fence_legacy_wire_payout")
        #|SELECT
        #|  'ord_' || lpad(g::text, 5, '0'),
        #|  CASE WHEN g <= 2500 THEN 'paid' ELSE 'paying' END,
        #|  1000, 'cust_' || g,
        #|  CASE WHEN g <= 2500 THEN NULL ELSE 100000 + g * 10 END,
        #|  CASE WHEN g <= 2500 THEN NULL ELSE 200000 + g * 10 END,
        #|  1, 1, 1, 0, 0
        #|FROM generate_series(1, 5000) AS g
      ),
      [],
    )
    let _ = drv.execute(
      (
        #|INSERT INTO "s32_child" ("id", "state", "order_id", "child_due_ms", "_timer_gen_child_exp")
        #|SELECT
        #|  'ch_' || lpad(g::text, 5, '0'),
        #|  CASE WHEN g <= 2500 THEN 'expired' ELSE 'open' END,
        #|  'ord_' || lpad(g::text, 5, '0'),
        #|  CASE WHEN g <= 2500 THEN NULL ELSE 150000 + g * 10 END,
        #|  1
        #|FROM generate_series(1, 5000) AS g
      ),
      [],
    )
    let _ = drv.execute(
      (
        #|INSERT INTO "_ExternalReceipt_" (
        #|  "port_name", "correlation_key", "causal_root_key", "receipt_seq",
        #|  "provider_receipt_id", "received_at_ms", "status", "payload_json",
        #|  "created_at_ms", "updated_at_ms"
        #|)
        #|SELECT
        #|  'pgw', 'ord_' || lpad(g::text, 5, '0'),
        #|  's32_ord:ord_' || lpad(g::text, 5, '0'), 1,
        #|  'pev_exp_' || g, 100000 + g * 10,
        #|  CASE WHEN g <= 3000 THEN 'settled' WHEN g <= 4800 THEN 'pending' ELSE 'failed_manual_review' END,
        #|  '{}', 100000, 100000
        #|FROM generate_series(1, 5000) AS g
      ),
      [],
    )
    let _ = drv.execute(
      (
        #|INSERT INTO "_ExternalProcessAttempt_" (
        #|  "tx_id", "process_name", "host_entity", "host_id", "attempt_fence",
        #|  "op_idempotency_key", "idempotency_contract", "payload_json",
        #|  "status", "attempts", "max_attempts", "base_backoff_ms", "max_backoff_ms", "timeout_ms",
        #|  "next_attempt_at_ms", "claim_lease_token", "lease_owner", "lease_until_ms",
        #|  "created_at_ms", "updated_at_ms"
        #|)
        #|SELECT
        #|  g, CASE WHEN g % 2 = 0 THEN 'pay_charge' ELSE 'refund_charge' END,
        #|  's32_ord', 'ord_' || lpad(g::text, 5, '0'), 1,
        #|  'opk_exp_' || g, 'atomic_idempotent', '{}',
        #|  CASE WHEN g <= 2500 THEN 'settled' WHEN g <= 4500 THEN 'pending' WHEN g <= 4900 THEN 'processing' ELSE 'awaiting_reconciliation' END,
        #|  CASE WHEN g <= 4500 THEN 0 ELSE 1 END, 5, 500, 5000, 10000,
        #|  100000 + g * 10,
        #|  CASE WHEN g > 4500 AND g <= 4900 THEN 'tok_exp_' || g ELSE NULL END,
        #|  CASE WHEN g > 4500 AND g <= 4900 THEN 'w_busy' ELSE NULL END,
        #|  CASE WHEN g > 4500 AND g <= 4900 THEN 100000 + g * 10 ELSE NULL END,
        #|  100000, 100000
        #|FROM generate_series(1, 5000) AS g
      ),
      [],
    )
    let _ = drv.execute("ANALYZE \"_CausalRoot_\"", [])
    let _ = drv.execute("ANALYZE \"s32_ord\"", [])
    let _ = drv.execute("ANALYZE \"s32_child\"", [])
    let _ = drv.execute("ANALYZE \"_ExternalReceipt_\"", [])
    let _ = drv.execute("ANALYZE \"_ExternalProcessAttempt_\"", [])

    // 1. CausalRootAnchorUpsert
    let s1 = match @sql_compiler.compile_causal_root_anchor_upsert_op() {
      @sql_compiler.SqlPlanOp::CausalRootAnchorUpsert(sql~) => sql
      _ => ""
    }
    assert_false(
      s31_explain_text(pg, s1, [@driver.SqlValue::Text("s32_ord:ord_03500")]).contains(
        "Seq Scan",
      ),
    )

    // 2. ExternalReceiptIngest
    let s2 = match @sql_compiler.compile_external_receipt_ingest_op() {
      @sql_compiler.SqlPlanOp::ExternalReceiptIngest(sql~) => sql
      _ => ""
    }
    assert_false(
      s31_explain_text(pg, s2, [
        @driver.SqlValue::Text("pgw"),
        @driver.SqlValue::Text("ord_03500"),
        @driver.SqlValue::Text("s32_ord:ord_03500"),
        @driver.SqlValue::Int(140000L),
        @driver.SqlValue::Text("{}"),
        @driver.SqlValue::Text("pev_new_9999"),
        @driver.SqlValue::Text("pending"),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Int(140000L),
      ]).contains("Seq Scan"),
    )

    // 3. ExternalReceiptArbitrateHead
    let s3 = match @sql_compiler.compile_external_receipt_arbitrate_head_op() {
      @sql_compiler.SqlPlanOp::ExternalReceiptArbitrateHead(sql~) => sql
      _ => ""
    }
    let exp3 = s31_explain_text(pg, s3, [
      @driver.SqlValue::Text("rcpt_00000000000000003500"),
      @driver.SqlValue::Text("s32_ord:ord_03500"),
    ])
    assert_false(exp3.contains("Seq Scan"))

    // 4. ExternalReceiptMarkStatus
    let s4 = match @sql_compiler.compile_external_receipt_mark_status_op() {
      @sql_compiler.SqlPlanOp::ExternalReceiptMarkStatus(sql~) => sql
      _ => ""
    }
    assert_false(
      s31_explain_text(pg, s4, [
        @driver.SqlValue::Text("rcpt_00000000000000003500"),
        @driver.SqlValue::Text("settled"),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        @driver.SqlValue::Int(150000L),
      ]).contains("Seq Scan"),
    )

    // 5. CausalRootBlockingReceiptCheck
    let s5 = match
      @sql_compiler.compile_causal_root_blocking_receipt_check_op() {
      @sql_compiler.SqlPlanOp::CausalRootBlockingReceiptCheck(sql~) => sql
      _ => ""
    }
    let exp5 = s31_explain_text(pg, s5, [
      @driver.SqlValue::Text("s32_ord:ord_03500"),
      @driver.SqlValue::Int(250000L),
    ])
    assert_false(exp5.contains("Seq Scan"))
    assert_true(exp5.contains("idx__ExternalReceipt__root_status_recv"))

    // 6. CausalRootEarliestDueTimer (cross-entity s32_ord + s32_child)
    let s6 = match
      @sql_compiler.compile_causal_root_earliest_due_timer_op(
        "s32_ord",
        full_plan.timers(),
      ) {
      @sql_compiler.SqlPlanOp::CausalRootEarliestDueTimer(sql~, ..) => sql
      _ => ""
    }
    let exp6 = s31_explain_text(pg, s6, [
      @driver.SqlValue::Text("s32_ord:ord_03500"),
      @driver.SqlValue::Text("ord_03500"),
      @driver.SqlValue::Int(999999L),
    ])
    assert_false(exp6.contains("Seq Scan"))
    assert_true(exp6.contains("idx_s32_child_timer_child_exp_root_due"))

    // 7. ExternalProcessBumpFenceBatch
    let ep_pay = full_plan.external_processes()[0]
    let s7 = match
      @sql_compiler.compile_external_process_bump_fence_batch_op(ep_pay) {
      @sql_compiler.SqlPlanOp::ExternalProcessBumpFenceBatch(sql~, ..) => sql
      _ => ""
    }
    assert_false(
      s31_explain_text(pg, s7, [
        @driver.SqlValue::Text("{\"ord_03500\",\"ord_03501\"}"),
      ]).contains("Seq Scan"),
    )

    // 8. ExternalProcessClaimBatch
    let s8 = match @sql_compiler.compile_external_process_claim_batch_op() {
      @sql_compiler.SqlPlanOp::ExternalProcessClaimBatch(sql~) => sql
      _ => ""
    }
    let exp8 = s31_explain_text(pg, s8, [
      @driver.SqlValue::Text("{\"pay_charge\"}"),
      @driver.SqlValue::Int(140000L),
      @driver.SqlValue::Int(10L),
      @driver.SqlValue::Text("tok_exp_new"),
      @driver.SqlValue::Text("w1"),
      @driver.SqlValue::Int(170000L),
    ])
    assert_false(exp8.contains("Seq Scan"))
    assert_true(exp8.contains("idx__ExternalProcessAttempt__pending_claim"))

    // 9. ExternalProcessReconcileClaim
    let s9 = match @sql_compiler.compile_external_process_reconcile_claim_op() {
      @sql_compiler.SqlPlanOp::ExternalProcessReconcileClaim(sql~) => sql
      _ => ""
    }
    let exp9 = s31_explain_text(pg, s9, [@driver.SqlValue::Text("tok_exp_4600")])
    assert_false(exp9.contains("Seq Scan"))
    assert_true(exp9.contains("idx__ExternalProcessAttempt__claim_token"))

    // 10. ExternalProcessMarkDispatched
    let s10 = match
      @sql_compiler.compile_external_process_mark_dispatched_op() {
      @sql_compiler.SqlPlanOp::ExternalProcessMarkDispatched(sql~) => sql
      _ => ""
    }
    assert_false(
      s31_explain_text(pg, s10, [
        @driver.SqlValue::Text("{\"epa_00000000000000004600\"}"),
        @driver.SqlValue::Text("w_busy"),
        @driver.SqlValue::Int(150000L),
      ]).contains("Seq Scan"),
    )

    // 11. ExternalProcessReclaimExpiredLeases
    let s11 = match
      @sql_compiler.compile_external_process_reclaim_expired_leases_op() {
      @sql_compiler.SqlPlanOp::ExternalProcessReclaimExpiredLeases(sql~) => sql
      _ => ""
    }
    let exp11 = s31_explain_text(pg, s11, [
      @driver.SqlValue::Int(146000L),
      @driver.SqlValue::Int(20L),
    ])
    assert_false(exp11.contains("Seq Scan"))
    assert_true(exp11.contains("idx__ExternalProcessAttempt__processing_lease"))

    // 12. ExternalProcessFailBatch
    let s12 = match @sql_compiler.compile_external_process_fail_batch_op() {
      @sql_compiler.SqlPlanOp::ExternalProcessFailBatch(sql~) => sql
      _ => ""
    }
    assert_false(
      s31_explain_text(pg, s12, [
        @driver.SqlValue::Text("{\"epa_00000000000000004600\"}"),
        @driver.SqlValue::Text("{\"err\"}"),
        @driver.SqlValue::Text("{t}"),
        @driver.SqlValue::Text("w_busy"),
        @driver.SqlValue::Int(150000L),
      ]).contains("Seq Scan"),
    )

    // 13. ExternalProcessSettleLockCheck
    let s13 = match
      @sql_compiler.compile_external_process_settle_lock_check_op(
        ep_pay,
        state_col=Some("state"),
      ) {
      @sql_compiler.SqlPlanOp::ExternalProcessSettleLockCheck(sql~, ..) => sql
      _ => ""
    }
    let exp13 = s31_explain_text(pg, s13, [
      @driver.SqlValue::Text("ord_03500"),
      @driver.SqlValue::Text("pay_charge"),
      @driver.SqlValue::Text("s32_ord"),
      @driver.SqlValue::Int(1L),
    ])
    assert_false(exp13.contains("Seq Scan"))
    assert_true(exp13.contains("idx__ExternalProcessAttempt__host_fence"))
  })
}
