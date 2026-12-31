///|
/// `M-05 / S5.1` Deep-Water Black-Box Regression Suite (`REQ-09` C1–C6, 39 architecture-
/// independent deep-water defects from `evidence/r7/03-full-126-defect-manifest-r7.txt`):
///
/// Organized into 6 independent, cohesive black-box test groups for `M-05 / S5.4` C-audit:
/// - **C1** (`m05_s51_c1_pg_ordered_locking_scc_and_fairness_gate`):
///     `DEF-C46-01` `[D1, C1, D2]` strict `G_tbl` lock order + cross-segment refusal priority +
///     `#10` filtered-out referenced row held against concurrent mutation + deduplicated ascending
///     `OrderedLateralLock` + dynamic reverse-maintenance SCC write-cycle gate + 4-connection
///     all-member reader/writer fairness gate (`finish_order == ["R1", "W1", "R2"]`, `deadlocks == 0`).
/// - **C2** (`m05_s51_c2_toctou_idempotency_and_deterministic_refusal`):
///     In-tx caller & referenced row re-verification against concurrent suspension (TOCTOU) +
///     idempotency auth-before-lookup & SHA-256 digest + `#11` concurrent same-`idempotency_key`
///     replay race (exact-once business mutation) + `#46/#47` flipped PK lexicographic order
///     (`row_a/row_z` vs `row_z/row_a`) proving unordered multi-row rule/branch & multi-gate
///     (`LayerEndGateCheck`) refusals strictly obey declaration order.
/// - **C3** (`m05_s51_c3_dual_fault_domains_disconnect_and_reconciliation`):
///     Black-box `@driver.DatabaseDriver` fault-injection wrapper on real PG 18.7 proving:
///     mid-tx disconnect -> `ConnectionLost` (never `ConstraintRefused`, 0 blind retries, clean rollback);
///     `COMMIT` disconnect -> `IndeterminateCommit` (0 blind retries) converging safely via
///     `idempotency_key`; Fault Domain A (`claim_or_reconcile_external_process_batch` 0 retry budget
///     lost across both committed & rolled-back EOF); Fault Domain B (`AtomicIdempotent` 0 duplicate
///     key / `NonIdempotent` parked in `AwaitingReconciliation`).
/// - **C4** (`m05_s51_c4_clock_skew_causal_arbitration_rearm_and_cross_table_timer`):
///     Multi-node wall-clock skew (`-50ms / 0ms / +1h`), same-ms receipt priority (`Receipt@100`
///     beats `Timer@100`), overdue timer precedence (`Timer@100` beats `Receipt@101`), multi-overdue
///     non-interleaved timers (`T1@100 < T2@120`), `#05` parent row leave-and-reenter timer rearm
///     with fresh `_timer_gen`, and `#06` cross-table timer cascade locking target row against
///     concurrent direct writes (`deadlocks == 0`, 0 lost updates).
/// - **C5** (`m05_s51_c5_erasure_unblock_concurrent_subjects_and_canary`):
///     Multi-hop post-erasure late write refused (`SUBJECT_ERASED`) with 0 aggregate/canary pollution,
///     `#01` erased subject's `failed_manual_review` receipt auto-dismissed to unblock subsequent
///     receipts & timers on the same `causal_root_key`, `#02` concurrent `erase_subject(A)` vs
///     concurrent writes to same-entity subject `B` (zero cross-subject blocking/refusal),
///     `#03` unattributed rejected receipt personal-field erasure on dismissal, and dynamic
///     `pg_catalog.pg_tables` full-database canary `== 0`.
/// - **C6** (`m05_s51_c6_3vl_left_join_cursor_and_paired_world_indistinguishability`):
///     Multi-hop nullable `LEFT JOIN` true 3VL existence witness (missing parent vs present parent
///     with NULL col vs value), `AscNullsFirst`/`DescNullsLast` + `COLLATE "C"` seek cursor pagination,
///     static `Q1..Q13` & control-flow `L_pc` compile-time rejection, and real PG 18.7 paired-world
///     multi-interaction indistinguishability.

///|
priv enum DwC1Root {
  Witness
}

///|
priv enum DwC1A {
  Witness
}

///|
priv enum DwC1B {
  Witness
}

///|
priv enum DwC1C {
  Witness
}

///|
priv enum DwC1GateParent {
  Witness
}

///|
priv enum DwC1GateChild {
  Witness
}

///|
priv enum DwC1SccA {
  Witness
}

///|
priv enum DwC1SccB {
  Witness
}

///|
priv enum DwC2Actor {
  Witness
}

///|
priv enum DwC2Wallet {
  Witness
}

///|
priv enum DwC2Item {
  Witness
}

///|
priv enum DwC3Job {
  Witness
}

///|
priv enum DwC3Ledger {
  Witness
}

///|
priv enum DwC4Order {
  Witness
}

///|
priv enum DwC4Aux {
  Witness
}

///|
priv enum DwC5User {
  Witness
}

///|
priv enum DwC5Profile {
  Witness
}

///|
priv enum DwC5Note {
  Witness
}

///|
priv enum DwC5Room {
  Witness
}

///|
priv enum DwC6Org {
  Witness
}

///|
priv enum DwC6Dept {
  Witness
}

///|
priv enum DwC6Emp {
  Witness
}

///|
priv enum DwC6Acct {
  Witness
}

///|
priv enum DwFaultMode {
  NoFault
  MidTxDisconnectOnQueryContaining(String)
  CommitDisconnectAfterRealCommit
  CommitDisconnectBeforeRealCommit
}

///|
priv struct DwFaultState {
  mut mode : DwFaultMode
  mut begin_count : Int32
  mut injected : Int32
}

///|
priv struct DwFaultTx {
  inner : &@driver.TransactionConn
  state : DwFaultState
}

///|
priv struct DwFaultDriver {
  inner : &@driver.DatabaseDriver
  state : DwFaultState
  tx_map : Map[Int64, &@driver.TransactionConn]
}

///|
fn DwFaultDriver::new(
  inner : &@driver.DatabaseDriver,
) -> (DwFaultDriver, DwFaultState) {
  let state : DwFaultState = {
    mode: DwFaultMode::NoFault,
    begin_count: 0,
    injected: 0,
  }
  ({ inner, state, tx_map: Map([]), }, state)
}

///|
impl @driver.TransactionConn for DwFaultTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for DwFaultTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for DwFaultTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for DwFaultTx with fn query(self, sql, params) {
  match self.state.mode {
    DwFaultMode::MidTxDisconnectOnQueryContaining(needle) =>
      if sql.contains(needle) {
        self.state.mode = DwFaultMode::NoFault
        self.state.injected = self.state.injected + 1
        raise @driver.DriverError::ConnectionFailed(
          "simulated mid-tx TCP reset on query",
        )
      }
    _ => ()
  }
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for DwFaultTx with fn execute(self, sql, params) {
  match self.state.mode {
    DwFaultMode::MidTxDisconnectOnQueryContaining(needle) =>
      if sql.contains(needle) {
        self.state.mode = DwFaultMode::NoFault
        self.state.injected = self.state.injected + 1
        raise @driver.DriverError::ConnectionFailed(
          "simulated mid-tx TCP reset on execute",
        )
      }
    _ => ()
  }
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for DwFaultTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for DwFaultTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.TransactionConn for DwFaultTx with fn release_savepoint(self, name) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for DwFaultTx with fn last_constraint_name(self) {
  self.inner.last_constraint_name()
}

///|
impl @driver.DatabaseDriver for DwFaultDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for DwFaultDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for DwFaultDriver with fn close(self) {
  self.inner.close()
}

///|
impl @driver.DatabaseDriver for DwFaultDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for DwFaultDriver with fn execute(self, sql, params) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for DwFaultDriver with fn begin_transaction(
  self,
  iso,
) {
  self.state.begin_count = self.state.begin_count + 1
  let inner_tx = self.inner.begin_transaction(iso)
  self.tx_map[inner_tx.tx_id()] = inner_tx
  let w : DwFaultTx = { inner: inner_tx, state: self.state, }
  w
}

///|
impl @driver.DatabaseDriver for DwFaultDriver with fn commit(self, tx) {
  let id = tx.tx_id()
  let inner_tx = self.tx_map.get(id).unwrap_or(tx)
  let _ = self.tx_map.remove(id)
  match self.state.mode {
    DwFaultMode::CommitDisconnectAfterRealCommit => {
      self.state.mode = DwFaultMode::NoFault
      self.state.injected = self.state.injected + 1
      self.inner.commit(inner_tx)
      raise @driver.DriverError::ConnectionFailed(
        "simulated EOF right after PG COMMIT",
      )
    }
    DwFaultMode::CommitDisconnectBeforeRealCommit => {
      self.state.mode = DwFaultMode::NoFault
      self.state.injected = self.state.injected + 1
      self.inner.rollback(inner_tx) catch {
        _ => ()
      }
      raise @driver.DriverError::ConnectionFailed(
        "simulated EOF right before PG COMMIT",
      )
    }
    _ => self.inner.commit(inner_tx)
  }
}

///|
impl @driver.DatabaseDriver for DwFaultDriver with fn rollback(self, tx) {
  let id = tx.tx_id()
  let inner_tx = self.tx_map.get(id).unwrap_or(tx)
  let _ = self.tx_map.remove(id)
  self.inner.rollback(inner_tx)
}

///|
/// **C1**: PG ordered hybrid locking (`DEF-C46-01` `[D1, C1, D2]` + cross-segment refusal
/// priority + `#10` filtered-out referenced row lock + `OrderedLateralLock` + dynamic
/// reverse-maintenance SCC gate + 4-connection reader/writer fairness gate, `deadlocks == 0`).
async test "m05_s51_c1: PG ordered hybrid locking, filtered-out ref lock (#10), SCC gate, and 4-conn fairness gate" {
  @driver.with_isolated_pg_db("m05_s51_c1", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let dl_start = c46_pg_deadlocks(pg)

    // --- Part 1: DEF-C46-01 [D1, C1, D2] strict G_tbl lock order + cross-segment refusal priority ---
    let (auth_r, ent_r, r_st) = @ontology.define_entity(
      DwC1Root::Witness,
      "dw_c1_root",
      fn(m) {
        m.state_col("state", states=["open", "closed"], initial_states=["open"])
      },
    )
    let (auth_a, _ea, (a_r, a_st, a_blk)) = @ontology.define_entity(
      DwC1A::Witness,
      "dw_c1_a",
      fn(m) {
        (
          m.fact_ref(ent_r, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.fact_bool("blk"),
        )
      },
    )
    let (auth_b, _eb, (b_r, b_st)) = @ontology.define_entity(
      DwC1B::Witness,
      "dw_c1_b",
      fn(m) {
        (
          m.fact_ref(ent_r, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
        )
      },
    )
    let (auth_c, _ec, (c_r, c_st, c_blk)) = @ontology.define_entity(
      DwC1C::Witness,
      "dw_c1_c",
      fn(m) {
        (
          m.fact_ref(ent_r, "root_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.fact_bool("blk"),
        )
      },
    )
    let br = auth_r.export_birth(
      "br",
      body=@ontology.patch_stmt([@ontology.birth_state(auth_r, r_st, "open")]),
    )
    let tr = auth_r.export_transition(
      "tr",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_r, r_st, "closed")]),
    )
    let ba = auth_a.export_birth(
      "ba",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_a, a_st, "open"),
        @ontology.birth_set(auth_a, a_blk, @ontology.Expr::Param("blk_a")),
      ]),
    )
    let ta = auth_a.export_transition(
      "ta",
      from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(a_blk),
          @ontology.Expr::LitBool(true),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="REFUSE_A_LATER_ORD",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_a, a_st, "closed"),
        ]),
      ),
    )
    let bb = auth_b.export_birth(
      "bb",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_b, b_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_b, b_st, "open"),
      ]),
    )
    let tb = auth_b.export_transition(
      "tb",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_b, b_st, "closed")]),
    )
    let bc = auth_c.export_birth(
      "bc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c, c_r, @ontology.Expr::Param("root_id")),
        @ontology.birth_state(auth_c, c_st, "open"),
        @ontology.birth_set(auth_c, c_blk, @ontology.Expr::Param("blk_c")),
      ]),
    )
    let tc = auth_c.export_transition(
      "tc",
      from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(c_blk),
          @ontology.Expr::LitBool(true),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="REFUSE_C_EARLIER_ORD",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_c, c_st, "closed"),
        ]),
      ),
    )

    // Note: `dw_c1_c` has `decl_ordinal=1` < `dw_c1_a` (`decl_ordinal=2`), even though
    // `G_tbl` lock order is `dw_c1_a < dw_c1_b < dw_c1_c`! Both refusing MUST return `REFUSE_C_EARLIER_ORD`!
    let plan_c1 = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_dw_c1_dcd",
        entities=[
          auth_r.build_spec(),
          auth_a.build_spec(),
          auth_b.build_spec(),
          auth_c.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_dcd",
            params=[
              deact_param("root_id", @ontology.ColumnValueType::Text),
              deact_param("a_id", @ontology.ColumnValueType::Text),
              deact_param("b_id", @ontology.ColumnValueType::Text),
              deact_param("c_id", @ontology.ColumnValueType::Text),
              deact_param("blk_a", @ontology.ColumnValueType::Bool),
              deact_param("blk_c", @ontology.ColumnValueType::Bool),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ar",
                br,
                id_expr=@ontology.Expr::Param("root_id"),
              ),
              @ontology.bind_birth_action(
                "aa",
                ba,
                id_expr=@ontology.Expr::Param("a_id"),
              ),
              @ontology.bind_birth_action(
                "ab",
                bb,
                id_expr=@ontology.Expr::Param("b_id"),
              ),
              @ontology.bind_birth_action(
                "ac",
                bc,
                id_expr=@ontology.Expr::Param("c_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_dcd",
            params=[deact_param("root_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "acl",
                tr,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("root_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "ra",
            ent_r,
            cause_state="closed",
            ta,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
            decl_ordinal=2,
          ),
          @ontology.bind_transition_on_enter(
            "rb",
            ent_r,
            cause_state="closed",
            tb,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
            decl_ordinal=3,
          ),
          @ontology.bind_transition_on_enter(
            "rc",
            ent_r,
            cause_state="closed",
            tc,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="root_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
            decl_ordinal=1,
          ),
        ],
      ),
    ])
    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let cap_as_drv : &@driver.DatabaseDriver = cap_drv
    let eng_c1 = @engine.Engine::open(cap_as_drv, plan_c1, max_retries=16)

    // Happy path: lock order strictly dw_c1_a -> dw_c1_b -> dw_c1_c, dw_c1_b zero-row-pull Mode C
    let _ = eng_c1.dispatch(
      "seed_dcd",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("r_ok")),
          ("a_id", @driver.SqlValue::Text("a_ok")),
          ("b_id", @driver.SqlValue::Text("b_ok")),
          ("c_id", @driver.SqlValue::Text("c_ok")),
          ("blk_a", @driver.SqlValue::Bool(false)),
          ("blk_c", @driver.SqlValue::Bool(false)),
        ]),
      ),
    )
    cap_drv.captured.clear()
    let _ = eng_c1.dispatch(
      "close_dcd",
      input=@engine.DispatchInput::new(
        params=Map([("root_id", @driver.SqlValue::Text("r_ok"))]),
      ),
    )
    assert_eq(
      c46_extract_lock_seq(cap_drv.captured, ["dw_c1_a", "dw_c1_b", "dw_c1_c"]),
      ["dw_c1_a", "dw_c1_b", "dw_c1_c"],
    )
    assert_false(c46_has_fold_read(cap_drv.captured, "dw_c1_b"))

    // Cross-segment refusal priority: BOTH D1 (ord=2) and D2 (ord=1) refuse -> D2 (`REFUSE_C_EARLIER_ORD`) wins!
    let _ = eng_c1.dispatch(
      "seed_dcd",
      input=@engine.DispatchInput::new(
        params=Map([
          ("root_id", @driver.SqlValue::Text("r_ref")),
          ("a_id", @driver.SqlValue::Text("a_ref")),
          ("b_id", @driver.SqlValue::Text("b_ref")),
          ("c_id", @driver.SqlValue::Text("c_ref")),
          ("blk_a", @driver.SqlValue::Bool(true)),
          ("blk_c", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )
    let mut got_c_refusal = false
    try {
      let _ = eng_c1.dispatch(
        "close_dcd",
        input=@engine.DispatchInput::new(
          params=Map([("root_id", @driver.SqlValue::Text("r_ref"))]),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="REFUSE_C_EARLIER_ORD") =>
        got_c_refusal = true
      err => fail("expected REFUSE_C_EARLIER_ORD, got \{err}")
    }
    assert_true(got_c_refusal)

    // --- Part 2: #10 Filtered-out referenced row held against concurrent mutation ---
    let (auth_gp, ent_gp, gp_open) = @ontology.define_entity(
      DwC1GateParent::Witness,
      "dw_c1_gp",
      fn(m) { m.registered_bool("is_open") },
    )
    let (auth_gc, _egc, (gc_p, gc_st)) = @ontology.define_entity(
      DwC1GateChild::Witness,
      "dw_c1_gc",
      fn(m) {
        (
          m.fact_ref(ent_gp, "parent_id"),
          m.state_col("state", states=["pending", "done"], initial_states=[
            "pending",
          ]),
        )
      },
    )
    let bgp = auth_gp.export_birth(
      "bgp",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_gp, gp_open, @ontology.Expr::Param("is_open")),
      ]),
    )
    let tgp_flip = auth_gp.export_transition(
      "tgp_flip",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_gp, gp_open, @ontology.Expr::LitBool(true)),
      ]),
    )
    let bgc = auth_gc.export_birth(
      "bgc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_gc, gc_p, @ontology.Expr::Param("pid")),
        @ontology.birth_state(auth_gc, gc_st, "pending"),
      ]),
    )
    // Child is LEFT OUT when referenced parent `is_open == false`, updated only when `is_open == true`!
    let tgc_sweep = auth_gc.export_transition(
      "tgc_sweep",
      from_states=Some(["pending"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::EntityCol(
            entity="dw_c1_gp",
            row_id_expr=@ontology.field_expr(gc_p),
            col="is_open",
          ),
          @ontology.Expr::LitBool(true),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_gc, gc_st, "done"),
        ]),
        else_branch=@ontology.TransitionStmt::Skip,
      ),
    )
    let plan_10 = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_dw_c1_10",
        entities=[auth_gp.build_spec(), auth_gc.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_10",
            params=[
              deact_param("pid", @ontology.ColumnValueType::Text),
              deact_param("cid", @ontology.ColumnValueType::Text),
              deact_param("is_open", @ontology.ColumnValueType::Bool),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ap",
                bgp,
                id_expr=@ontology.Expr::Param("pid"),
              ),
              @ontology.bind_birth_action(
                "ac",
                bgc,
                id_expr=@ontology.Expr::Param("cid"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "sweep_if_open",
            params=[deact_param("pid", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "asw",
                tgc_sweep,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="parent_id",
                  scalar=@ontology.ScalarRef::ParamScalar("pid"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "open_parent",
            params=[deact_param("pid", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "aop",
                tgp_flip,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("pid"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      ),
    ])
    let eng_10 = @engine.Engine::open(cap_as_drv, plan_10, max_retries=16)
    let _ = eng_10.dispatch(
      "seed_10",
      input=@engine.DispatchInput::new(
        params=Map([
          ("pid", @driver.SqlValue::Text("p10")),
          ("cid", @driver.SqlValue::Text("c10")),
          ("is_open", @driver.SqlValue::Bool(false)),
        ]),
      ),
    )
    cap_drv.captured.clear()
    let _ = eng_10.dispatch(
      "sweep_if_open",
      input=@engine.DispatchInput::new(
        params=Map([("pid", @driver.SqlValue::Text("p10"))]),
      ),
    )
    // D-07.2 / D-08.5: `sweep_if_open` (non-PK scan + dynamic EntityCol) takes Exclusive group gate
    // in the same conflict group as `open_parent`/`seed_10` (Shared), enforcing strict mutual exclusion!
    let sweep_ip = plan_10.interaction("sweep_if_open").unwrap()
    let open_p_ip = plan_10.interaction("open_parent").unwrap()
    assert_eq(sweep_ip.conflict_group_id, open_p_ip.conflict_group_id)
    assert_eq(sweep_ip.isolation, @plan.IsolationLevel::ReadCommitted)
    match (sweep_ip.group_gate_mode, open_p_ip.group_gate_mode) {
      (
        @plan.GroupGateMode::Exclusive(gate_id=g1),
        @plan.GroupGateMode::Shared(gate_id=g2),
      ) => assert_eq(g1, g2)
      _ =>
        fail(
          "expected Exclusive(g) for sweep_if_open and Shared(g) for open_parent",
        )
    }
    let mut saw_gp_ref_in_sql = false
    for entry in cap_drv.captured {
      if entry.0.contains("\"dw_c1_gp\"") {
        saw_gp_ref_in_sql = true
      }
    }
    assert_true(saw_gp_ref_in_sql)
    assert_eq(
      deact_row_str(
        deact_find_row(eng_10.read_table("dw_c1_gc"), "c10"),
        "state",
      ),
      "pending",
    )
    // Concurrent race: flipping `p10.is_open = true` concurrently with `sweep_if_open`
    // serializes cleanly under PG 18.7 SSI; a subsequent sweep transitions `c10 -> done`.
    @async.with_task_group(async fn(group) {
      let t_open = group.spawn(async fn() {
        let _ = eng_10.dispatch(
          "open_parent",
          input=@engine.DispatchInput::new(
            params=Map([("pid", @driver.SqlValue::Text("p10"))]),
          ),
        )
      })
      let t_sw = group.spawn(async fn() {
        let _ = eng_10.dispatch(
          "sweep_if_open",
          input=@engine.DispatchInput::new(
            params=Map([("pid", @driver.SqlValue::Text("p10"))]),
          ),
        )
      })
      t_open.wait()
      t_sw.wait()
    })
    let _ = eng_10.dispatch(
      "sweep_if_open",
      input=@engine.DispatchInput::new(
        params=Map([("pid", @driver.SqlValue::Text("p10"))]),
      ),
    )
    assert_eq(
      deact_row_str(
        deact_find_row(eng_10.read_table("dw_c1_gc"), "c10"),
        "state",
      ),
      "done",
    )

    // --- Part 3: OrderedLateralLock deduplicated ascending lock ---
    let tx_lat = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let locked_ids = eng_c1.execute_ordered_lateral_lock(
      @kernel.Cap::mint(),
      tx_lat,
      "dw_c1_root",
      ["r_ref", "r_ok", "r_ref", "r_ok"],
    )
    pg.commit(tx_lat)
    assert_eq(locked_ids, ["r_ok", "r_ref"])

    // --- Part 4: Dynamic reverse-maintenance SCC write-cycle gate (A <-> B Lookup) ---
    let (auth_sa, ent_sa, (sa_lbl, sa_b_ref, sa_b_lbl)) = @ontology.define_entity(
      DwC1SccA::Witness,
      "dw_c1_scca",
      fn(m) {
        (
          m.registered_string("lbl"),
          m.registered_string("b_id", nullable=true),
          m.derived_string("b_lbl", nullable=true),
        )
      },
    )
    let (auth_sb, _esb, (sb_lbl, sb_a_ref, sb_a_lbl)) = @ontology.define_entity(
      DwC1SccB::Witness,
      "dw_c1_sccb",
      fn(m) {
        (
          m.registered_string("lbl"),
          m.registered_ref(ent_sa, "a_id", nullable=true),
          m.derived_string("a_lbl", nullable=true),
        )
      },
    )
    let b_sa = auth_sa.export_birth(
      "b_sa",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_sa, sa_lbl, @ontology.Expr::Param("lbl")),
        @ontology.birth_set(auth_sa, sa_b_ref, @ontology.Expr::LitNull),
      ]),
    )
    let t_sa_upd = auth_sa.export_transition(
      "t_sa_upd",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_sa, sa_lbl, @ontology.Expr::Param("lbl")),
        @ontology.patch_set(auth_sa, sa_b_ref, @ontology.Expr::Param("b_id")),
      ]),
    )
    let b_sb = auth_sb.export_birth(
      "b_sb",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_sb, sb_lbl, @ontology.Expr::Param("lbl")),
        @ontology.birth_set(auth_sb, sb_a_ref, @ontology.Expr::LitNull),
      ]),
    )
    let t_sb_upd = auth_sb.export_transition(
      "t_sb_upd",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_sb, sb_lbl, @ontology.Expr::Param("lbl")),
        @ontology.patch_set(auth_sb, sb_a_ref, @ontology.Expr::Param("a_id")),
      ]),
    )
    let plan_scc = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_dw_c1_scc",
        entities=[
          auth_sa.build_spec(derived=[
            auth_sa.define_derived(
              sa_b_lbl,
              @ontology.DerivedDef::Lookup(
                pointer_fk=@ontology.FkPair::new("b_id"),
                target_entity="dw_c1_sccb",
                target_col="lbl",
              ),
            ),
          ]),
          auth_sb.build_spec(derived=[
            auth_sb.define_derived(
              sb_a_lbl,
              @ontology.DerivedDef::Lookup(
                pointer_fk=@ontology.FkPair::new("a_id"),
                target_entity="dw_c1_scca",
                target_col="lbl",
              ),
            ),
          ]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_ab",
            params=[deact_param("lbl", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "asa",
                b_sa,
                id_expr=@ontology.Expr::LitString("sa1"),
              ),
              @ontology.bind_birth_action(
                "asb",
                b_sb,
                id_expr=@ontology.Expr::LitString("sb1"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "upd_sa",
            params=[
              deact_param("lbl", @ontology.ColumnValueType::Text),
              deact_param("b_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "usa",
                t_sa_upd,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="sa1"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "upd_sb",
            params=[
              deact_param("lbl", @ontology.ColumnValueType::Text),
              deact_param("a_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "usb",
                t_sb_upd,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="sb1"),
              ),
            ],
          ),
        ],
      ),
    ])
    // Verify compiler synthesized SCC advisory gate for mutual Lookup cycle
    assert_true(
      plan_scc.interaction("upd_sa").unwrap().required_scc_gates.length() > 0,
    )
    let eng_scc = @engine.Engine::open(pg, plan_scc, max_retries=24)
    let _ = eng_scc.dispatch(
      "mk_ab",
      input=@engine.DispatchInput::new(
        params=Map([("lbl", @driver.SqlValue::Text("v0"))]),
      ),
    )
    @async.with_task_group(fn(group) {
      for i = 0; i < 4; i = i + 1 {
        let idx = i
        group.spawn_bg(async fn() {
          for step = 0; step < 4; step = step + 1 {
            if idx % 2 == 0 {
              let _ = eng_scc.dispatch(
                "upd_sa",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("lbl", @driver.SqlValue::Text("a_\{idx}_\{step}")),
                    ("b_id", @driver.SqlValue::Text("sb1")),
                  ]),
                ),
              )
            } else {
              let _ = eng_scc.dispatch(
                "upd_sb",
                input=@engine.DispatchInput::new(
                  params=Map([
                    ("lbl", @driver.SqlValue::Text("b_\{idx}_\{step}")),
                    ("a_id", @driver.SqlValue::Text("sa1")),
                  ]),
                ),
              )
            }
          }
        })
      }
    })
    // Lookup materializations must match target labels identically
    let sa_row = deact_find_row(eng_scc.read_table("dw_c1_scca"), "sa1")
    let sb_row = deact_find_row(eng_scc.read_table("dw_c1_sccb"), "sb1")
    assert_eq(
      deact_row_str_opt(sa_row, "b_lbl"),
      Some(deact_row_str(sb_row, "lbl")),
    )
    assert_eq(
      deact_row_str_opt(sb_row, "a_lbl"),
      Some(deact_row_str(sa_row, "lbl")),
    )

    // --- Part 5: 4-connection all-member reader/writer fairness gate (no writer starvation) ---
    let cap = @kernel.Cap::mint()
    let bucket_key = 551001L
    let finish_order : Array[String] = []
    let r1_locked : Ref[Bool] = { val: false, }
    let release_r1 : Ref[Bool] = { val: false, }
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let tx = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
        eng_c1.acquire_fairness_gate(cap, tx, bucket_key, exclusive=false)
        r1_locked.val = true
        while !release_r1.val {
          @async.sleep(5)
        }
        finish_order.push("R1")
        pg.commit(tx)
      })
      group.spawn_bg(async fn() {
        while !r1_locked.val {
          @async.sleep(5)
        }
        let tx = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
        eng_c1.acquire_fairness_gate(cap, tx, bucket_key, exclusive=true)
        finish_order.push("W1")
        pg.commit(tx)
      })
      group.spawn_bg(async fn() {
        while !r1_locked.val {
          @async.sleep(5)
        }
        let mut w1_queued = false
        for _step = 0; _step < 200; _step = _step + 1 {
          let rows = pg.query(
            "SELECT count(*)::bigint FROM pg_locks WHERE locktype = 'advisory' AND database = (SELECT oid FROM pg_database WHERE datname = current_database()) AND objid = 551001 AND granted = false AND mode = 'ExclusiveLock'",
            [],
          )
          let cnt = match rows[0].get_at(0) {
            Some(@driver.SqlValue::Int(n)) => n
            _ => 0L
          }
          if cnt >= 1L {
            w1_queued = true
            break
          }
          @async.sleep(5)
        }
        assert_true(w1_queued)
        group.spawn_bg(async fn() {
          let tx = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
          eng_c1.acquire_fairness_gate(cap, tx, bucket_key, exclusive=false)
          finish_order.push("R2")
          pg.commit(tx)
        })
        let mut r2_queued = false
        for _step = 0; _step < 200; _step = _step + 1 {
          let rows = pg.query(
            "SELECT count(*)::bigint FROM pg_locks WHERE locktype = 'advisory' AND database = (SELECT oid FROM pg_database WHERE datname = current_database()) AND objid = 551001 AND granted = false AND mode = 'ShareLock'",
            [],
          )
          let cnt = match rows[0].get_at(0) {
            Some(@driver.SqlValue::Int(n)) => n
            _ => 0L
          }
          if cnt >= 1L {
            r2_queued = true
            break
          }
          @async.sleep(5)
        }
        assert_true(r2_queued)
        release_r1.val = true
      })
    })
    assert_eq(finish_order, ["R1", "W1", "R2"])
    assert_eq(c46_pg_deadlocks(pg) - dl_start, 0L)
  })
}

///|
/// **C2**: In-tx caller/ref TOCTOU re-verification, auth-before-idempotency + SHA-256 digest,
/// `#11` concurrent same-`idempotency_key` replay race (exact-once mutation), and `#46/#47`
/// flipped PK lexicographic order (`row_a/row_z` vs `row_z/row_a`) deterministic refusal priority.
async test "m05_s51_c2: TOCTOU reverify, idempotency auth-first + concurrent replay (#11), deterministic refusal (#46/#47)" {
  @driver.with_isolated_pg_db("m05_s51_c2", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_act, _eact, act_st) = @ontology.define_entity(
      DwC2Actor::Witness,
      "dw_c2_actor",
      fn(m) {
        m.state_col("state", states=["active", "suspended"], initial_states=[
          "active",
        ])
      },
    )
    let (auth_w, _ew, w_bal) = @ontology.define_entity(
      DwC2Wallet::Witness,
      "dw_c2_wallet",
      fn(m) { m.registered_int("balance") },
    )
    let (auth_it, _eit, (it_grp, it_st, it_v1, it_v2)) = @ontology.define_entity(
      DwC2Item::Witness,
      "dw_c2_item",
      fn(m) {
        (
          m.fact_string("grp"),
          m.state_col("state", states=["open", "checking", "closed"], initial_states=[
            "open",
          ]),
          m.registered_int("v1"),
          m.registered_int("v2"),
        )
      },
    )

    let b_act = auth_act.export_birth(
      "b_act",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_act, act_st, "active"),
      ]),
    )
    let t_suspend = auth_act.export_transition(
      "t_suspend",
      from_states=Some(["active"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_act, act_st, "suspended"),
      ]),
    )
    let b_w = auth_w.export_birth(
      "b_w",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_w, w_bal, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_credit = auth_w.export_transition(
      "t_credit",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_w, w_bal, @ontology.Expr::Param("delta")),
      ]),
    )
    let b_it = auth_it.export_birth(
      "b_it",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_it, it_grp, @ontology.Expr::Param("grp")),
        @ontology.birth_state(auth_it, it_st, "open"),
        @ontology.birth_set(auth_it, it_v1, @ontology.Expr::Param("v1")),
        @ontology.birth_set(auth_it, it_v2, @ontology.Expr::Param("v2")),
      ]),
    )
    // Two refusal branches on the same multi-row action: branch_ordinal=1 (`ERR_V1_NEG`)
    // MUST beat branch_ordinal=2 (`ERR_V2_NEG`) regardless of which row has smaller PK!
    let t_it_check_branch = auth_it.export_transition(
      "t_it_check_branch",
      from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Lt,
          @ontology.field_expr(it_v1),
          @ontology.Expr::LitInt(0L),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="ERR_V1_NEG",
          branch_ordinal=1,
        ),
        else_branch=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Lt,
            @ontology.field_expr(it_v2),
            @ontology.Expr::LitInt(0L),
          ),
          then_branch=@ontology.TransitionStmt::Refuse(
            code="ERR_V2_NEG",
            branch_ordinal=2,
          ),
          else_branch=@ontology.patch_stmt([
            @ontology.patch_state(auth_it, it_st, "closed"),
          ]),
        ),
      ),
    )
    // State entry triggering TWO LayerEndGateChecks with decl_ordinal=1 (`GATE_V1_FAIL`)
    // and decl_ordinal=2 (`GATE_V2_FAIL`) across unordered rows!
    let t_it_enter_checking = auth_it.export_transition(
      "t_it_enter_checking",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_it, it_st, "checking"),
      ]),
    )

    let plan_c2 = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_dw_c2",
        entities=[
          auth_act.build_spec(),
          auth_w.build_spec(),
          auth_it.build_spec(gates=[
            auth_it.define_gate(
              "g_v2_late",
              entered_state="checking",
              refusal_code="GATE_V2_FAIL",
              predicate=@ontology.Expr::Binary(
                @ontology.BinaryOp::Gte,
                @ontology.field_expr(it_v2),
                @ontology.Expr::LitInt(0L),
              ),
              decl_ordinal=2,
            ),
            auth_it.define_gate(
              "g_v1_early",
              entered_state="checking",
              refusal_code="GATE_V1_FAIL",
              predicate=@ontology.Expr::Binary(
                @ontology.BinaryOp::Gte,
                @ontology.field_expr(it_v1),
                @ontology.Expr::LitInt(0L),
              ),
              decl_ordinal=1,
            ),
          ]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_actor",
            params=[deact_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "a_ma",
                b_act,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "suspend_actor",
            params=[deact_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "a_sa",
                t_suspend,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_wallet",
            params=[deact_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "a_mw",
                b_w,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "credit_wallet",
            params=[
              deact_param("wid", @ontology.ColumnValueType::Text),
              deact_param("delta", @ontology.ColumnValueType::Int64),
            ],
            reverify_caller_in_tx=true,
            caller_policy=Some(
              @ontology.PolicyExpr::Has(
                entity="dw_c2_actor",
                predicate=@ontology.PolicyExpr::Predicate(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::And,
                    @ontology.Expr::Binary(
                      @ontology.BinaryOp::Eq,
                      @ontology.Expr::TargetPk,
                      @ontology.Expr::CallerId,
                    ),
                    @ontology.Expr::Binary(
                      @ontology.BinaryOp::Eq,
                      @ontology.field_expr(act_st),
                      @ontology.Expr::LitString("active"),
                    ),
                  ),
                ),
              ),
            ),
            actions=[
              @ontology.bind_action(
                "a_cw",
                t_credit,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("wid"),
                  extra_filter=None,
                ),
              ),
            ],
            outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="dw_c2_wallet"),
          ),
          @ontology.InteractionDecl::new(
            "mk_item",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("grp", @ontology.ColumnValueType::Text),
              deact_param("v1", @ontology.ColumnValueType::Int64),
              deact_param("v2", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_mi",
                b_it,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "check_items_branch",
            params=[deact_param("grp", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "a_cib",
                t_it_check_branch,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="grp",
                  scalar=@ontology.ScalarRef::ParamScalar("grp"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "check_items_gate",
            params=[deact_param("grp", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "a_cig",
                t_it_enter_checking,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="grp",
                  scalar=@ontology.ScalarRef::ParamScalar("grp"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      ),
    ])
    let eng = @engine.Engine::open(pg, plan_c2, max_retries=24)

    let _ = eng.dispatch(
      "mk_actor",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("actor_ok"))]),
      ),
    )
    let _ = eng.dispatch(
      "mk_actor",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("actor_bad"))]),
      ),
    )
    let _ = eng.dispatch(
      "suspend_actor",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("actor_bad"))]),
      ),
    )
    let _ = eng.dispatch(
      "mk_wallet",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("w1"))]),
      ),
    )

    // --- Part 1: #11 Concurrent same-idempotency_key replay race -> exact-once balance credit! ---
    let outcomes : Array[@engine.DispatchOutcome] = []
    @async.with_task_group(async fn(group) {
      let t1 = group.spawn(async fn() {
        let r = eng.dispatch(
          "credit_wallet",
          input=@engine.DispatchInput::new(
            params=Map([
              ("wid", @driver.SqlValue::Text("w1")),
              ("delta", @driver.SqlValue::Int(100L)),
            ]),
            caller_id=Some("actor_ok"),
            idempotency_key=Some("idem_race_01"),
          ),
        )
        r.outcome
      })
      let t2 = group.spawn(async fn() {
        let r = eng.dispatch(
          "credit_wallet",
          input=@engine.DispatchInput::new(
            params=Map([
              ("wid", @driver.SqlValue::Text("w1")),
              ("delta", @driver.SqlValue::Int(100L)),
            ]),
            caller_id=Some("actor_ok"),
            idempotency_key=Some("idem_race_01"),
          ),
        )
        r.outcome
      })
      let t3 = group.spawn(async fn() {
        let r = eng.dispatch(
          "credit_wallet",
          input=@engine.DispatchInput::new(
            params=Map([
              ("wid", @driver.SqlValue::Text("w1")),
              ("delta", @driver.SqlValue::Int(100L)),
            ]),
            caller_id=Some("actor_ok"),
            idempotency_key=Some("idem_race_01"),
          ),
        )
        r.outcome
      })
      outcomes.push(t1.wait())
      outcomes.push(t2.wait())
      outcomes.push(t3.wait())
    })
    assert_eq(outcomes[0], outcomes[1])
    assert_eq(outcomes[1], outcomes[2])
    // Balance MUST be credited ONCE (100L), never 200L or 300L!
    assert_eq(
      deact_row_int(
        deact_find_row(eng.read_table("dw_c2_wallet"), "w1"),
        "balance",
      ),
      100L,
    )

    // --- Part 2: Auth-before-idempotency & SHA-256 payload mismatch ---
    // Suspended caller passing actor_ok's key with DIFFERENT payload gets auth refusal, NEVER IdempotencyPayloadMismatch!
    let mut got_auth_refused = false
    try {
      let _ = eng.dispatch(
        "credit_wallet",
        input=@engine.DispatchInput::new(
          params=Map([
            ("wid", @driver.SqlValue::Text("w1")),
            ("delta", @driver.SqlValue::Int(999L)),
          ]),
          caller_id=Some("actor_bad"),
          idempotency_key=Some("idem_race_01"),
        ),
      )
    } catch {
      @engine.EngineError::Refused(_) => got_auth_refused = true
      err => fail("expected auth Refused before idempotency check, got \{err}")
    }
    assert_true(got_auth_refused)

    // Authorized caller with DIFFERENT payload on same key MUST get IdempotencyPayloadMismatch!
    let mut got_sha_mismatch = false
    try {
      let _ = eng.dispatch(
        "credit_wallet",
        input=@engine.DispatchInput::new(
          params=Map([
            ("wid", @driver.SqlValue::Text("w1")),
            ("delta", @driver.SqlValue::Int(999L)),
          ]),
          caller_id=Some("actor_ok"),
          idempotency_key=Some("idem_race_01"),
        ),
      )
    } catch {
      @engine.EngineError::IdempotencyPayloadMismatch(key="idem_race_01") =>
        got_sha_mismatch = true
      err => fail("expected IdempotencyPayloadMismatch, got \{err}")
    }
    assert_true(got_sha_mismatch)

    // TOCTOU: suspend actor_ok, subsequent credit MUST immediately be refused inside tx
    let _ = eng.dispatch(
      "suspend_actor",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("actor_ok"))]),
      ),
    )
    let mut got_toctou_refused = false
    try {
      let _ = eng.dispatch(
        "credit_wallet",
        input=@engine.DispatchInput::new(
          params=Map([
            ("wid", @driver.SqlValue::Text("w1")),
            ("delta", @driver.SqlValue::Int(50L)),
          ]),
          caller_id=Some("actor_ok"),
          idempotency_key=Some("idem_after_suspend"),
        ),
      )
    } catch {
      @engine.EngineError::Refused(_) => got_toctou_refused = true
      err => fail("expected Refused after actor suspension, got \{err}")
    }
    assert_true(got_toctou_refused)
    assert_eq(
      deact_row_int(
        deact_find_row(eng.read_table("dw_c2_wallet"), "w1"),
        "balance",
      ),
      100L,
    )

    // --- Part 3: #46/#47 Flipped PK lexicographic order (row_a/row_z vs row_z/row_a) ---
    // Group g_az: row_a fails v2 (ord=2), row_z fails v1 (ord=1)
    let _ = eng.dispatch(
      "mk_item",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("row_a")),
          ("grp", @driver.SqlValue::Text("g_az")),
          ("v1", @driver.SqlValue::Int(10L)),
          ("v2", @driver.SqlValue::Int(-1L)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "mk_item",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("row_z")),
          ("grp", @driver.SqlValue::Text("g_az")),
          ("v1", @driver.SqlValue::Int(-1L)),
          ("v2", @driver.SqlValue::Int(10L)),
        ]),
      ),
    )
    // Group g_za (flipped PKs!): row_a2 fails v1 (ord=1), row_z2 fails v2 (ord=2)
    let _ = eng.dispatch(
      "mk_item",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("row_a2")),
          ("grp", @driver.SqlValue::Text("g_za")),
          ("v1", @driver.SqlValue::Int(-1L)),
          ("v2", @driver.SqlValue::Int(10L)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "mk_item",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("row_z2")),
          ("grp", @driver.SqlValue::Text("g_za")),
          ("v1", @driver.SqlValue::Int(10L)),
          ("v2", @driver.SqlValue::Int(-1L)),
        ]),
      ),
    )

    for grp_name in ["g_az", "g_za"] {
      for seed in [1L, 7L, 42L] {
        // Multi-row rule branch refusal MUST ALWAYS return `ERR_V1_NEG` (branch_ordinal=1 < 2)
        let mut got_br_code = ""
        try {
          let _ = eng.dispatch(
            "check_items_branch",
            input=@engine.DispatchInput::new(
              params=Map([("grp", @driver.SqlValue::Text(grp_name))]),
              shuffle_seed=Some(seed),
            ),
          )
        } catch {
          @engine.EngineError::Refused(code~) => got_br_code = code
          err => fail("expected Refused(ERR_V1_NEG), got \{err}")
        }
        assert_eq(got_br_code, "ERR_V1_NEG")

        // Multi-gate LayerEndGateCheck refusal MUST ALWAYS return `GATE_V1_FAIL` (decl_ordinal=1 < 2)
        let mut got_gate_code = ""
        try {
          let _ = eng.dispatch(
            "check_items_gate",
            input=@engine.DispatchInput::new(
              params=Map([("grp", @driver.SqlValue::Text(grp_name))]),
              shuffle_seed=Some(seed),
            ),
          )
        } catch {
          @engine.EngineError::Refused(code~) => got_gate_code = code
          err => fail("expected Refused(GATE_V1_FAIL), got \{err}")
        }
        assert_eq(got_gate_code, "GATE_V1_FAIL")
      }
    }
  })
}

///|
/// **C3**: Black-box `@driver.DatabaseDriver` fault injection on real PG 18.7 verifying:
/// mid-tx disconnect -> `ConnectionLost` (0 blind retry, never `ConstraintRefused`),
/// `COMMIT` disconnect -> `IndeterminateCommit` (0 blind retry) + safe `idempotency_key`
/// convergence, Fault Domain A (`claim_or_reconcile_external_process_batch`, 0 retry budget lost),
/// and Fault Domain B (`AtomicIdempotent` 0 duplicates / `NonIdempotent` `AwaitingReconciliation`).
async test "m05_s51_c3: mid-tx ConnectionLost, COMMIT IndeterminateCommit, and Fault Domains A & B reconciliation" {
  @driver.with_isolated_pg_db("m05_s51_c3", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_l, _el, l_amt) = @ontology.define_entity(
      DwC3Ledger::Witness,
      "dw_c3_ledger",
      fn(m) { m.registered_int("amount") },
    )
    let (auth_j, _ej, (j_st, j_ref)) = @ontology.define_entity(
      DwC3Job::Witness,
      "dw_c3_job",
      fn(m) {
        (
          m.state_col("state", states=["queued", "done"], initial_states=[
            "queued",
          ]),
          m.fact_string("ref_code"),
        )
      },
    )
    let b_l = auth_l.export_birth(
      "b_l",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_l, l_amt, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_l_add = auth_l.export_transition(
      "t_l_add",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_l, l_amt, @ontology.Expr::Param("delta")),
      ]),
    )
    let b_j = auth_j.export_birth(
      "b_j",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_j, j_st, "queued"),
        @ontology.birth_set(auth_j, j_ref, @ontology.Expr::Param("ref_code")),
      ]),
    )

    let plan_c3 = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_dw_c3",
        entities=[auth_l.build_spec(), auth_j.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_ledger",
            params=[deact_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "aml",
                b_l,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_ledger",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("delta", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_action(
                "aal",
                t_l_add,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
            outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="dw_c3_ledger"),
          ),
          @ontology.InteractionDecl::new(
            "mk_job",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("ref_code", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "amj",
                b_j,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        external_processes=[
          @ontology.ExternalProcessDecl::new(
            name="ep_idem",
            host_entity="dw_c3_job",
            trigger_on_born=true,
            input_cols=[@ontology.project_field(j_ref)],
            idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
            max_attempts=3,
          ),
          @ontology.ExternalProcessDecl::new(
            name="ep_nonidem",
            host_entity="dw_c3_job",
            trigger_on_born=true,
            input_cols=[@ontology.project_field(j_ref)],
            idempotency_contract=@ontology.AdapterIdempotencyContract::NonIdempotent,
            max_attempts=3,
          ),
        ],
      ),
    ])

    let (fault_drv, fstate) = DwFaultDriver::new(pg)
    let drv : &@driver.DatabaseDriver = fault_drv
    let eng = @engine.Engine::open(drv, plan_c3, max_retries=8)
    let _ = eng.dispatch(
      "mk_ledger",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("l1"))]),
      ),
    )

    // 1. Mid-tx disconnect -> MUST return ConnectionLost (never ConstraintRefused), 0 blind retries!
    fstate.begin_count = 0
    fstate.mode = DwFaultMode::MidTxDisconnectOnQueryContaining("dw_c3_ledger")
    let mut got_conn_lost = false
    try {
      let _ = eng.dispatch(
        "add_ledger",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("l1")),
            ("delta", @driver.SqlValue::Int(50L)),
          ]),
          idempotency_key=Some("c3_k_mid"),
        ),
      )
    } catch {
      @engine.EngineError::ConnectionLost(_) => got_conn_lost = true
      err => fail("expected ConnectionLost on mid-tx EOF, got \{err}")
    }
    assert_true(got_conn_lost)
    assert_eq(fstate.begin_count, 1)
    assert_eq(
      deact_row_int(
        deact_find_row(eng.read_table("dw_c3_ledger"), "l1"),
        "amount",
      ),
      0L,
    )

    // 2. COMMIT disconnect AFTER real PG commit -> IndeterminateCommit, 0 blind retries,
    //    and safe idempotency_key replay returns cached outcome with 0 double charge!
    fstate.begin_count = 0
    fstate.mode = DwFaultMode::CommitDisconnectAfterRealCommit
    let mut got_indet_after = false
    try {
      let _ = eng.dispatch(
        "add_ledger",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("l1")),
            ("delta", @driver.SqlValue::Int(75L)),
          ]),
          idempotency_key=Some("c3_k_after"),
        ),
      )
    } catch {
      @engine.EngineError::IndeterminateCommit(_) => got_indet_after = true
      err =>
        fail("expected IndeterminateCommit after PG COMMIT EOF, got \{err}")
    }
    assert_true(got_indet_after)
    assert_eq(fstate.begin_count, 1)
    let replay_after = eng.dispatch(
      "add_ledger",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("l1")),
          ("delta", @driver.SqlValue::Int(75L)),
        ]),
        idempotency_key=Some("c3_k_after"),
      ),
    )
    assert_eq(replay_after.layers_executed, 0)
    assert_eq(
      deact_row_int(
        deact_find_row(eng.read_table("dw_c3_ledger"), "l1"),
        "amount",
      ),
      75L,
    )

    // 3. COMMIT disconnect BEFORE real PG commit -> IndeterminateCommit, 0 blind retries,
    //    and idempotency_key retry executes once cleanly (75 + 25 = 100)!
    fstate.begin_count = 0
    fstate.mode = DwFaultMode::CommitDisconnectBeforeRealCommit
    let mut got_indet_before = false
    try {
      let _ = eng.dispatch(
        "add_ledger",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("l1")),
            ("delta", @driver.SqlValue::Int(25L)),
          ]),
          idempotency_key=Some("c3_k_before"),
        ),
      )
    } catch {
      @engine.EngineError::IndeterminateCommit(_) => got_indet_before = true
      err =>
        fail("expected IndeterminateCommit before PG COMMIT EOF, got \{err}")
    }
    assert_true(got_indet_before)
    assert_eq(fstate.begin_count, 1)
    let _ = eng.dispatch(
      "add_ledger",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("l1")),
          ("delta", @driver.SqlValue::Int(25L)),
        ]),
        idempotency_key=Some("c3_k_before"),
      ),
    )
    assert_eq(
      deact_row_int(
        deact_find_row(eng.read_table("dw_c3_ledger"), "l1"),
        "amount",
      ),
      100L,
    )

    // 4. Fault Domain A: claim_or_reconcile_external_process_batch (both committed & rolled-back EOF -> 0 retry budget lost!)
    let _ = eng.dispatch(
      "mk_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("j1")),
          ("ref_code", @driver.SqlValue::Text("REF_1")),
        ]),
        now_ms=1000L,
      ),
    )
    let _ = eng.dispatch(
      "mk_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("j2")),
          ("ref_code", @driver.SqlValue::Text("REF_2")),
        ]),
        now_ms=1000L,
      ),
    )
    // 4a. Committed-before-EOF -> reconciled_existing == true, attempts == 1
    fstate.mode = DwFaultMode::CommitDisconnectAfterRealCommit
    let claim_a = eng.claim_or_reconcile_external_process_batch(
      process_names=["ep_idem"],
      limit=1,
      claim_lease_token="tok_a_1",
      fallback_claim_lease_token="tok_a_fb",
      lease_owner="worker_a",
      now_ms=1000L,
      lease_duration_ms=5000L,
    )
    assert_true(claim_a.reconciled_existing)
    assert_false(claim_a.reclaimed_after_rollback)
    assert_eq(claim_a.attempts.length(), 1)
    assert_eq(claim_a.attempts[0].attempts, 1)
    let orig_idem_key = claim_a.attempts[0].op_idempotency_key

    // 4b. Rolled-back-before-EOF -> reclaimed_after_rollback == true, attempts == 1 (0 budget lost!)
    fstate.mode = DwFaultMode::CommitDisconnectBeforeRealCommit
    let claim_b = eng.claim_or_reconcile_external_process_batch(
      process_names=["ep_nonidem"],
      limit=1,
      claim_lease_token="tok_b_1",
      fallback_claim_lease_token="tok_b_fb",
      lease_owner="worker_b",
      now_ms=1000L,
      lease_duration_ms=5000L,
    )
    assert_false(claim_b.reconciled_existing)
    assert_true(claim_b.reclaimed_after_rollback)
    assert_eq(claim_b.attempts.length(), 1)
    assert_eq(claim_b.attempts[0].attempts, 1)

    // 5. Fault Domain B: mark dispatch_started + lease expiry reclaim
    assert_eq(
      eng.mark_external_process_dispatch_started(
        ids=[claim_a.attempts[0].id],
        lease_owner="worker_a",
        now_ms=1100L,
      ),
      1,
    )
    assert_eq(
      eng.mark_external_process_dispatch_started(
        ids=[claim_b.attempts[0].id],
        lease_owner="worker_b",
        now_ms=1100L,
      ),
      1,
    )
    let reclaimed = eng.reclaim_expired_external_process_leases(now_ms=9000L)
    assert_eq(reclaimed.length(), 2)
    let mut saw_idem_pending = false
    let mut saw_nonidem_await = false
    for r in reclaimed {
      if r.id == claim_a.attempts[0].id {
        assert_eq(r.status, @engine.ExternalProcessAttemptStatus::Pending)
        assert_eq(r.op_idempotency_key, orig_idem_key)
        saw_idem_pending = true
      } else if r.id == claim_b.attempts[0].id {
        assert_eq(
          r.status,
          @engine.ExternalProcessAttemptStatus::AwaitingReconciliation,
        )
        saw_nonidem_await = true
      }
    }
    assert_true(saw_idem_pending)
    assert_true(saw_nonidem_await)
    // Explicit operator reconciliation unparks NonIdempotent attempt cleanly
    assert_eq(
      eng.reconcile_non_idempotent_attempt(
        attempt_id=claim_b.attempts[0].id,
        action=@engine.NonIdempotentReconcileAction::ConfirmNeverApplied,
        now_ms=9100L,
      ),
      @engine.ExternalProcessAttemptStatus::Pending,
    )
  })
}

///|
/// **C4**: Multi-node clock skew (`-50ms / 0ms / +1h`), same-ms receipt priority,
/// `Timer@100 < Receipt@101`, multi-overdue timers without intervening receipt, `#05` parent
/// leave-and-reenter timer rearm, and `#06` cross-table timer cascade locking target row.
async test "m05_s51_c4: clock skew, same-ms/overdue arbitration, leave-reenter rearm (#05), cross-table timer lock (#06)" {
  @driver.with_isolated_pg_db("m05_s51_c4", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_o, ent_o, (o_st, o_due1, o_due2, o_aux)) = @ontology.define_entity(
      DwC4Order::Witness,
      "dw_c4_order",
      fn(m) {
        (
          m.state_col("state", states=["active", "paused", "expired", "paid"], initial_states=[
            "active",
          ]),
          m.registered_timestamp("due1_ms", nullable=true),
          m.registered_timestamp("due2_ms", nullable=true),
          m.fact_string("aux_id"),
        )
      },
    )
    let (auth_x, _ex, x_cnt) = @ontology.define_entity(
      DwC4Aux::Witness,
      "dw_c4_aux",
      fn(m) { m.registered_int("hits") },
    )
    let b_x = auth_x.export_birth(
      "b_x",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_x, x_cnt, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_x_hit = auth_x.export_transition(
      "t_x_hit",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_x, x_cnt, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let b_o = auth_o.export_birth(
      "b_o",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_o, o_st, "active"),
        @ontology.birth_set(auth_o, o_due1, @ontology.Expr::Param("due1_ms")),
        @ontology.birth_set(auth_o, o_due2, @ontology.Expr::Param("due2_ms")),
        @ontology.birth_set(auth_o, o_aux, @ontology.Expr::Param("aux_id")),
      ]),
    )
    let t_o_pause = auth_o.export_transition(
      "t_o_pause",
      from_states=Some(["active"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "paused")]),
    )
    let t_o_resume = auth_o.export_transition(
      "t_o_resume",
      from_states=Some(["paused"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_o, o_st, "active"),
        @ontology.patch_set(auth_o, o_due1, @ontology.Expr::Param("due1_ms")),
      ]),
    )
    let t_o_expire = auth_o.export_transition(
      "t_o_expire",
      from_states=Some(["active"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "expired")]),
    )
    let t_o_pay = auth_o.export_transition(
      "t_o_pay",
      from_states=Some(["active"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "paid")]),
    )

    let plan_c4 = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_dw_c4",
        entities=[auth_x.build_spec(), auth_o.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_aux",
            params=[deact_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "amx",
                b_x,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "hit_aux",
            params=[deact_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "ahx",
                t_x_hit,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_order",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("due1_ms", @ontology.ColumnValueType::TimestampMs),
              deact_param(
                "due2_ms",
                @ontology.ColumnValueType::TimestampMs,
                required=false,
              ),
              deact_param("aux_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "amo",
                b_o,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "pause_order",
            params=[deact_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "apo",
                t_o_pause,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "resume_order",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("due1_ms", @ontology.ColumnValueType::TimestampMs),
            ],
            actions=[
              @ontology.bind_action(
                "aro",
                t_o_resume,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "pay_order",
            params=[deact_param("id", @ontology.ColumnValueType::Text)],
            allow_external_receipt=true,
            actions=[
              @ontology.bind_action(
                "apay",
                t_o_pay,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          // #06: Timer firing -> `expired` cascades across table to increment `dw_c4_aux.hits`!
          @ontology.bind_transition_on_enter(
            "r_expire_hit_aux",
            ent_o,
            cause_state="expired",
            t_x_hit,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="aux_id",
              parent_ref_col="id",
            ),
          ),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_early",
            host=ent_o,
            due_at_col="due1_ms",
            transition=t_o_expire,
            active_states=["active"],
          ),
          @ontology.TimerDecl::on_transition(
            name="tm_late",
            host=ent_o,
            due_at_col="due2_ms",
            transition=t_o_expire,
            active_states=["active"],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan_c4, max_retries=24)
    let _ = eng.dispatch(
      "mk_aux",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("aux1"))]),
      ),
    )

    // 1. Same-ms tie (Receipt@1000 vs Timer@1000): Receipt wins (`kind_rank 0 < 1`)
    let _ = eng.dispatch(
      "mk_order",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_tie")),
          ("due1_ms", @driver.SqlValue::Int(1000L)),
          ("due2_ms", @driver.SqlValue::Null),
          ("aux_id", @driver.SqlValue::Text("aux1")),
        ]),
        now_ms=500L,
      ),
    )
    let r_tie = eng.ingest_external_receipt(
      port_name="pay_cb",
      correlation_key="o_tie",
      causal_root_key="dw_c4_order:o_tie",
      received_at_ms=1000L,
      payload_json="{\"ok\":true}",
    )
    let due_tie = eng.scan_due_timers(timer_name="tm_early", now_ms=1000L)
    let mut gen_tie = 0L
    for d in due_tie {
      if d.host_id == "o_tie" {
        gen_tie = d.timer_gen
      }
    }
    assert_true(
      eng.fire_due_timer(
        timer_name="tm_early",
        host_id="o_tie",
        expected_gen=gen_tie,
        now_ms=1000L,
      )
      is @engine.TimerFireOutcome::DeferredByCausalOrder(_),
    )
    assert_true(
      eng.settle_external_receipt(
        receipt_id=r_tie.id,
        now_ms=1000L,
        interaction_name=Some("pay_order"),
        input=Some(
          @engine.DispatchInput::new(
            params=Map([("id", @driver.SqlValue::Text("o_tie"))]),
            now_ms=1000L,
          ),
        ),
      )
      is @engine.ReceiptSettleOutcome::Settled(_),
    )
    assert_eq(
      deact_row_str(
        deact_find_row(eng.read_table("dw_c4_order"), "o_tie"),
        "state",
      ),
      "paid",
    )

    // 2. Clock skew (-50ms / 0ms / +1h) & Timer@1000 < Receipt@1001
    let _ = eng.dispatch(
      "mk_order",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_skew")),
          ("due1_ms", @driver.SqlValue::Int(1000L)),
          ("due2_ms", @driver.SqlValue::Null),
          ("aux_id", @driver.SqlValue::Text("aux1")),
        ]),
        now_ms=500L,
      ),
    )
    // Node A (+1h fast clock) ingests seq=1 at 3601001; Node B (-50ms slow clock) ingests seq=2 at 1001
    let r_sk1 = eng.ingest_external_receipt(
      port_name="pay_cb",
      correlation_key="o_skew",
      causal_root_key="dw_c4_order:o_skew",
      received_at_ms=3601001L,
      payload_json="{\"seq\":1}",
    )
    let r_sk2 = eng.ingest_external_receipt(
      port_name="pay_cb",
      correlation_key="o_skew",
      causal_root_key="dw_c4_order:o_skew",
      received_at_ms=1001L,
      payload_json="{\"seq\":2}",
    )
    // Out-of-order seq=2 yields to seq=1
    assert_true(
      eng.settle_external_receipt(receipt_id=r_sk2.id, now_ms=1001L)
      is @engine.ReceiptSettleOutcome::DeferredByEarlierReceipt(_),
    )
    // seq=1 borrows effective_at_ms=1001 (> Timer@1000), so Timer@1000 wins!
    assert_true(
      eng.settle_external_receipt(receipt_id=r_sk1.id, now_ms=1001L)
      is @engine.ReceiptSettleOutcome::DeferredByEarlierTimer(
        timer_name="tm_early",
        ..
      ),
    )
    let due_sk = eng.scan_due_timers(timer_name="tm_early", now_ms=1001L)
    let mut gen_sk = 0L
    for d in due_sk {
      if d.host_id == "o_skew" {
        gen_sk = d.timer_gen
      }
    }
    assert_true(
      eng.fire_due_timer(
        timer_name="tm_early",
        host_id="o_skew",
        expected_gen=gen_sk,
        now_ms=1001L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )

    // 3. Multi-overdue timers without intervening receipt (T1@1000 < T2@1200 at now=1300)
    let _ = eng.dispatch(
      "mk_order",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_multi")),
          ("due1_ms", @driver.SqlValue::Int(1000L)),
          ("due2_ms", @driver.SqlValue::Int(1200L)),
          ("aux_id", @driver.SqlValue::Text("aux1")),
        ]),
        now_ms=500L,
      ),
    )
    let due_late = eng.scan_due_timers(timer_name="tm_late", now_ms=1300L)
    let mut gen_late = 0L
    for d in due_late {
      if d.host_id == "o_multi" {
        gen_late = d.timer_gen
      }
    }
    // Late worker trying to fire tm_late@1200 MUST yield to tm_early@1000!
    assert_true(
      eng.fire_due_timer(
        timer_name="tm_late",
        host_id="o_multi",
        expected_gen=gen_late,
        now_ms=1300L,
      )
      is @engine.TimerFireOutcome::DeferredByCausalOrder(_),
    )

    // 4. #05 Parent row leave-and-reenter active state rearms timer with bumped _timer_gen
    let _ = eng.dispatch(
      "mk_order",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_rearm")),
          ("due1_ms", @driver.SqlValue::Int(2000L)),
          ("due2_ms", @driver.SqlValue::Null),
          ("aux_id", @driver.SqlValue::Text("aux1")),
        ]),
        now_ms=1000L,
      ),
    )
    let gen_before_pause = {
      let mut g = 0L
      for d in eng.scan_due_timers(timer_name="tm_early", now_ms=2500L) {
        if d.host_id == "o_rearm" {
          g = d.timer_gen
        }
      }
      g
    }
    let _ = eng.dispatch(
      "pause_order",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("o_rearm"))]),
        now_ms=1500L,
      ),
    )
    // Stale gen while paused -> StaleFenceSkipped
    assert_eq(
      eng.fire_due_timer(
        timer_name="tm_early",
        host_id="o_rearm",
        expected_gen=gen_before_pause,
        now_ms=2500L,
      ),
      @engine.TimerFireOutcome::StaleFenceSkipped,
    )
    // Re-enter active state -> timer MUST rearm with strictly greater _timer_gen!
    let _ = eng.dispatch(
      "resume_order",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_rearm")),
          ("due1_ms", @driver.SqlValue::Int(3000L)),
        ]),
        now_ms=2600L,
      ),
    )
    let gen_after_resume = {
      let mut g = 0L
      for d in eng.scan_due_timers(timer_name="tm_early", now_ms=3500L) {
        if d.host_id == "o_rearm" {
          g = d.timer_gen
        }
      }
      g
    }
    assert_true(gen_after_resume > gen_before_pause)
    // Stale old gen still rejected, fresh gen fires cleanly!
    assert_eq(
      eng.fire_due_timer(
        timer_name="tm_early",
        host_id="o_rearm",
        expected_gen=gen_before_pause,
        now_ms=3500L,
      ),
      @engine.TimerFireOutcome::StaleFenceSkipped,
    )

    // 5. #06 Cross-table timer cascade (`dw_c4_order -> dw_c4_aux`) concurrent with direct `hit_aux`
    let hits_before = deact_row_int(
      deact_find_row(eng.read_table("dw_c4_aux"), "aux1"),
      "hits",
    )
    let dl_before = c46_pg_deadlocks(pg)
    @async.with_task_group(async fn(group) {
      let t_fire = group.spawn(async fn() {
        eng.fire_due_timer(
          timer_name="tm_early",
          host_id="o_rearm",
          expected_gen=gen_after_resume,
          now_ms=3500L,
        )
      })
      let t_hit1 = group.spawn(async fn() {
        let _ = eng.dispatch(
          "hit_aux",
          input=@engine.DispatchInput::new(
            params=Map([("id", @driver.SqlValue::Text("aux1"))]),
          ),
        )
      })
      let t_hit2 = group.spawn(async fn() {
        let _ = eng.dispatch(
          "hit_aux",
          input=@engine.DispatchInput::new(
            params=Map([("id", @driver.SqlValue::Text("aux1"))]),
          ),
        )
      })
      assert_true(t_fire.wait() is @engine.TimerFireOutcome::Fired(_))
      t_hit1.wait()
      t_hit2.wait()
    })
    assert_eq(c46_pg_deadlocks(pg) - dl_before, 0L)
    // Exact 3 increments: 1 from timer cascade + 2 from concurrent direct `hit_aux` (0 lost updates!)
    assert_eq(
      deact_row_int(deact_find_row(eng.read_table("dw_c4_aux"), "aux1"), "hits"),
      hits_before + 3L,
    )
  })
}

///|
/// **C5**: Multi-hop post-erasure late write refusal, `#01` erased subject's `failed_manual_review`
/// receipt auto-dismissed to unblock same-root subsequent receipts & timers, `#02` concurrent
/// `erase_subject(A)` vs concurrent writes to same-entity subject `B`, `#03` unattributed rejected
/// receipt personal-field erasure, and dynamic `pg_catalog.pg_tables` full-DB canary `== 0`.
async test "m05_s51_c5: erasure manual-review unblock (#01), concurrent erase A vs write B (#02), unattributed receipt (#03), canary == 0" {
  @driver.with_isolated_pg_db("m05_s51_c5", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_u, ent_u, (u_email, u_cnt)) = @ontology.define_entity(
      DwC5User::Witness,
      "dw_c5_user",
      fn(m) {
        (
          m.registered_personal_string("email", subject_entity="dw_c5_user", subject_path=[
            "id",
          ]),
          m.registered_int("edit_cnt"),
        )
      },
    )
    let (auth_p, ent_p, p_u) = @ontology.define_entity(
      DwC5Profile::Witness,
      "dw_c5_profile",
      fn(m) { m.fact_ref(ent_u, "user_id") },
    )
    let (auth_n, _en, (n_p, n_body)) = @ontology.define_entity(
      DwC5Note::Witness,
      "dw_c5_note",
      fn(m) {
        (
          m.fact_ref(ent_p, "profile_id"),
          m.registered_personal_string("body", subject_entity="dw_c5_user", subject_path=[
            "profile_id", "user_id",
          ]),
        )
      },
    )
    let (auth_rm, ent_rm, (rm_st, rm_due)) = @ontology.define_entity(
      DwC5Room::Witness,
      "dw_c5_room",
      fn(m) {
        (
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.registered_timestamp("due_ms", nullable=true),
        )
      },
    )

    let b_u = auth_u.export_birth(
      "b_u",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
        @ontology.birth_set(auth_u, u_cnt, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_u_edit = auth_u.export_transition(
      "t_u_edit",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_u, u_cnt, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let b_p = auth_p.export_birth(
      "b_p",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_p, p_u, @ontology.Expr::Param("user_id")),
      ]),
    )
    let b_n = auth_n.export_birth(
      "b_n",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_n, n_p, @ontology.Expr::Param("profile_id")),
        @ontology.birth_set(auth_n, n_body, @ontology.Expr::Param("body")),
      ]),
    )
    let b_rm = auth_rm.export_birth(
      "b_rm",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_rm, rm_st, "open"),
        @ontology.birth_set(auth_rm, rm_due, @ontology.Expr::Param("due_ms")),
      ]),
    )
    let t_rm_close = auth_rm.export_transition(
      "t_rm_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_rm, rm_st, "closed"),
      ]),
    )

    let plan_c5 = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_dw_c5",
        entities=[
          auth_u.build_spec(),
          auth_p.build_spec(),
          auth_n.build_spec(),
          auth_rm.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_u",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("email", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "amu",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "edit_u",
            params=[deact_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "aeu",
                t_u_edit,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_p",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("user_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "amp",
                b_p,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_n",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("profile_id", @ontology.ColumnValueType::Text),
              deact_param("body", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "amn",
                b_n,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_room",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("due_ms", @ontology.ColumnValueType::TimestampMs),
            ],
            actions=[
              @ontology.bind_birth_action(
                "amrm",
                b_rm,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_room_close",
            host=ent_rm,
            due_at_col="due_ms",
            transition=t_rm_close,
            active_states=["open"],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan_c5, max_retries=24)
    let canary_a = "CANARY_C5_SUBJ_A_SECRET_9911"
    let canary_unattr = "CANARY_C5_NOBODY_KNOWN_7733"

    let _ = eng.dispatch(
      "mk_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_a")),
          ("email", @driver.SqlValue::Text(canary_a)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "mk_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_b")),
          ("email", @driver.SqlValue::Text("u_b@alive.test")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "mk_p",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("p_a")),
          ("user_id", @driver.SqlValue::Text("u_a")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "mk_n",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("n_a")),
          ("profile_id", @driver.SqlValue::Text("p_a")),
          ("body", @driver.SqlValue::Text("note:\{canary_a}")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "mk_room",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("room_shared")),
          ("due_ms", @driver.SqlValue::Int(5000L)),
        ]),
        now_ms=1000L,
      ),
    )

    // --- Part 1: #01 Erased subject's failed_manual_review receipt blocks shared root until erased ---
    let rcpt_a_bad = eng.ingest_external_receipt(
      port_name="room_hook",
      correlation_key="room_shared",
      causal_root_key="dw_c5_room:room_shared",
      received_at_ms=2000L,
      payload_json="{\"email\":\"\{canary_a}\"}",
      subject_entity=Some("dw_c5_user"),
      subject_id=Some("u_a"),
      initial_manual_review_reason=Some("bad_payload"),
    )
    let rcpt_b_next = eng.ingest_external_receipt(
      port_name="room_hook",
      correlation_key="room_shared",
      causal_root_key="dw_c5_room:room_shared",
      received_at_ms=3000L,
      payload_json="{\"ok\":true}",
      subject_entity=Some("dw_c5_user"),
      subject_id=Some("u_b"),
    )
    // Before erasing u_a, rcpt_b_next is blocked by rcpt_a_bad (failed_manual_review)!
    assert_true(
      eng.settle_external_receipt(receipt_id=rcpt_b_next.id, now_ms=4000L)
      is @engine.ReceiptSettleOutcome::DeferredByEarlierReceipt(
        blocking_receipt_id~,
        ..
      ) &&
      blocking_receipt_id == rcpt_a_bad.id,
    )

    // --- Part 2: #02 Concurrent erase_subject(u_a) vs concurrent writes to same-entity u_b ---
    let dl_before = c46_pg_deadlocks(pg)
    @async.with_task_group(async fn(group) {
      let t_erase = group.spawn(async fn() {
        eng.erase_subject(
          subject_entity="dw_c5_user",
          subject_id="u_a",
          now_ms=4500L,
        )
      })
      let t_w1 = group.spawn(async fn() {
        for _i = 0; _i < 5; _i = _i + 1 {
          let _ = eng.dispatch(
            "edit_u",
            input=@engine.DispatchInput::new(
              params=Map([("id", @driver.SqlValue::Text("u_b"))]),
            ),
          )
        }
      })
      let t_w2 = group.spawn(async fn() {
        for _i = 0; _i < 5; _i = _i + 1 {
          let _ = eng.dispatch(
            "edit_u",
            input=@engine.DispatchInput::new(
              params=Map([("id", @driver.SqlValue::Text("u_b"))]),
            ),
          )
        }
      })
      let erase_res = t_erase.wait()
      assert_true(erase_res.subject_found)
      t_w1.wait()
      t_w2.wait()
    })
    assert_eq(c46_pg_deadlocks(pg) - dl_before, 0L)
    assert_eq(
      deact_row_int(
        deact_find_row(eng.read_table("dw_c5_user"), "u_b"),
        "edit_cnt",
      ),
      10L,
    )

    // After erasing u_a: rcpt_a_bad is auto-dismissed -> rcpt_b_next & timer on room_shared UNBLOCK!
    assert_true(
      eng.settle_external_receipt(receipt_id=rcpt_b_next.id, now_ms=4600L)
      is @engine.ReceiptSettleOutcome::Settled(_),
    )
    let due_rm = eng.scan_due_timers(timer_name="tm_room_close", now_ms=6000L)
    assert_eq(due_rm.length(), 1)
    assert_true(
      eng.fire_due_timer(
        timer_name="tm_room_close",
        host_id="room_shared",
        expected_gen=due_rm[0].timer_gen,
        now_ms=6000L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )

    // Multi-hop late write under erased u_a MUST be refused with SUBJECT_ERASED
    let mut got_late_erased = false
    try {
      let _ = eng.dispatch(
        "mk_n",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("n_late")),
            ("profile_id", @driver.SqlValue::Text("p_a")),
            ("body", @driver.SqlValue::Text(canary_a)),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="SUBJECT_ERASED") =>
        got_late_erased = true
      err => fail("expected SUBJECT_ERASED on late 2-hop write, got \{err}")
    }
    assert_true(got_late_erased)

    // --- Part 3: #03 personal-data-of-nobody-known erased on dismiss_external_receipt ---
    let rcpt_unattr = eng.ingest_external_receipt(
      port_name="anon_hook",
      correlation_key="unknown_01",
      causal_root_key="anon:unknown_01",
      received_at_ms=5000L,
      payload_json="{\"keep\":\"ok\",\"phone\":\"\{canary_unattr}\"}",
      unattributed_personal_fields=["phone"],
      initial_manual_review_reason=Some("unknown_sender"),
    )
    eng.dismiss_external_receipt(receipt_id=rcpt_unattr.id, now_ms=5100L)

    // --- Part 4: Dynamic pg_catalog.pg_tables canary == 0 for BOTH canaries! ---
    let scan_a = eng.scan_canary_across_public_schema(canary_a)
    assert_true(scan_a.tables_scanned >= 8)
    assert_eq(scan_a.total_hits, 0)
    let scan_unattr = eng.scan_canary_across_public_schema(canary_unattr)
    assert_eq(scan_unattr.total_hits, 0)
  })
}

///|
/// **C6**: Multi-hop nullable `LEFT JOIN` 3VL existence witness, `AscNullsFirst`/`DescNullsLast`
/// `COLLATE "C"` seek cursor pagination, `Q1..Q13` & `L_pc` compile-time rejection, and real
/// PG 18.7 paired-world multi-interaction indistinguishability.
async test "m05_s51_c6: 3VL multi-hop LEFT JOIN, NULLS FIRST/LAST COLLATE C cursor, Q1..Q13/L_pc, paired-world indistinguishability" {
  @driver.with_isolated_pg_db("m05_s51_c6", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw

    // --- Part 1: Multi-hop nullable LEFT JOIN 3VL witness & NULLS FIRST/LAST COLLATE "C" cursor ---
    let (auth_org, _eorg, org_title) = @ontology.define_entity(
      DwC6Org::Witness,
      "dw_c6_org",
      fn(m) { m.registered_string("title", nullable=true) },
    )
    let (auth_dept, _edept, dept_org) = @ontology.define_entity(
      DwC6Dept::Witness,
      "dw_c6_dept",
      fn(m) { m.registered_string("org_id", nullable=true) },
    )
    let (auth_emp, _eemp, (emp_dept, emp_rank)) = @ontology.define_entity(
      DwC6Emp::Witness,
      "dw_c6_emp",
      fn(m) {
        (
          m.registered_string("dept_id", nullable=true),
          m.registered_string("rank_code", nullable=true),
        )
      },
    )
    let b_org = auth_org.export_birth(
      "b_org",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_org, org_title, @ontology.Expr::Param("title")),
      ]),
    )
    let b_dept = auth_dept.export_birth(
      "b_dept",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_dept,
          dept_org,
          @ontology.Expr::Param("org_id"),
        ),
      ]),
    )
    let b_emp = auth_emp.export_birth(
      "b_emp",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_emp,
          emp_dept,
          @ontology.Expr::Param("dept_id"),
        ),
        @ontology.birth_set(
          auth_emp,
          emp_rank,
          @ontology.Expr::Param("rank_code"),
        ),
      ]),
    )
    let plan_3vl = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_dw_c6_3vl",
        entities=[
          auth_org.build_spec(),
          auth_dept.build_spec(),
          auth_emp.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_org",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param(
                "title",
                @ontology.ColumnValueType::Text,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ao",
                b_org,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_dept",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param(
                "org_id",
                @ontology.ColumnValueType::Text,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ad",
                b_dept,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mk_emp",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param(
                "dept_id",
                @ontology.ColumnValueType::Text,
                required=false,
              ),
              deact_param(
                "rank_code",
                @ontology.ColumnValueType::Text,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ae",
                b_emp,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_emp_3vl",
            entity="dw_c6_emp",
            joins=[
              @ontology.QueryJoinHop::new(
                join_alias="d",
                from_fk_col="dept_id",
                target_entity="dw_c6_dept",
              ),
              @ontology.QueryJoinHop::new(
                join_alias="o",
                from_alias="d",
                from_fk_col="org_id",
                target_entity="dw_c6_org",
              ),
            ],
            projections=[@ontology.project_field(emp_rank)],
            join_projections=[
              ("d", "id", "dept_exists_id"),
              ("o", "id", "org_exists_id"),
              ("o", "title", "org_title"),
            ],
            order_by=[("rank_code", @ontology.SortDir::AscNullsFirst)],
            limit=Some(2),
          ),
          @ontology.QuerySpec::new(
            name="q_emp_desc_nulls_last",
            entity="dw_c6_emp",
            projections=[@ontology.project_field(emp_rank)],
            order_by=[("rank_code", @ontology.SortDir::DescNullsLast)],
            limit=Some(2),
          ),
        ],
      ),
    ])
    let eng_3vl = @engine.Engine::open(pg, plan_3vl)
    // Org o1 has title="Acme", Org o2 exists with title=NULL
    let _ = eng_3vl.dispatch(
      "mk_org",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o1")),
          ("title", @driver.SqlValue::Text("Acme")),
        ]),
      ),
    )
    let _ = eng_3vl.dispatch(
      "mk_org",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o2")),
          ("title", @driver.SqlValue::Null),
        ]),
      ),
    )
    let _ = eng_3vl.dispatch(
      "mk_dept",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("org_id", @driver.SqlValue::Text("o1")),
        ]),
      ),
    )
    let _ = eng_3vl.dispatch(
      "mk_dept",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d2")),
          ("org_id", @driver.SqlValue::Text("o2")),
        ]),
      ),
    )
    let _ = eng_3vl.dispatch(
      "mk_dept",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d_no_org")),
          ("org_id", @driver.SqlValue::Null),
        ]),
      ),
    )
    // 5 employees testing NULLS FIRST/LAST + COLLATE "C" ("B" < "a") + 3VL witness!
    let _ = eng_3vl.dispatch(
      "mk_emp",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("e1")),
          ("dept_id", @driver.SqlValue::Text("d1")),
          ("rank_code", @driver.SqlValue::Text("a")),
        ]),
      ),
    )
    let _ = eng_3vl.dispatch(
      "mk_emp",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("e2")),
          ("dept_id", @driver.SqlValue::Text("d2")),
          ("rank_code", @driver.SqlValue::Text("B")),
        ]),
      ),
    )
    let _ = eng_3vl.dispatch(
      "mk_emp",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("e3")),
          ("dept_id", @driver.SqlValue::Text("d_no_org")),
          ("rank_code", @driver.SqlValue::Null),
        ]),
      ),
    )
    let _ = eng_3vl.dispatch(
      "mk_emp",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("e4")),
          ("dept_id", @driver.SqlValue::Null),
          ("rank_code", @driver.SqlValue::Null),
        ]),
      ),
    )

    // Page through `AscNullsFirst` via keyset seek cursor -> exact order: [e3(NULL), e4(NULL), e2("B"), e1("a")]
    let asc_ids : Array[String] = []
    let witness_by_id : Map[String, (Bool, Bool, String?)] = Map([])
    let mut cur_asc : @engine.KeysetCursor? = None
    for _pg = 0; _pg < 5; _pg = _pg + 1 {
      let res = eng_3vl.query(
        "q_emp_3vl",
        input=@engine.QueryInput::new(cursor=cur_asc),
      )
      for row in res.rows {
        let mut rid = ""
        let mut has_dept = false
        let mut has_org = false
        let mut otitle : String? = None
        for pair in row {
          if pair.0 == "id" {
            match pair.1 {
              @driver.SqlValue::Text(s) => rid = s
              _ => ()
            }
          } else if pair.0 == "dept_exists_id" {
            has_dept = pair.1 != @driver.SqlValue::Null
          } else if pair.0 == "org_exists_id" {
            has_org = pair.1 != @driver.SqlValue::Null
          } else if pair.0 == "org_title" {
            match pair.1 {
              @driver.SqlValue::Text(s) => otitle = Some(s)
              _ => ()
            }
          }
        }
        asc_ids.push(rid)
        witness_by_id[rid] = (has_dept, has_org, otitle)
      }
      match res.next_cursor {
        Some(c) => cur_asc = Some(c)
        None => break
      }
    }
    assert_eq(asc_ids, ["e3", "e4", "e2", "e1"])
    // 3VL existence witnesses distinguish ALL 4 cases cleanly!
    assert_eq(witness_by_id["e1"], (true, true, Some("Acme")))
    assert_eq(witness_by_id["e2"], (true, true, None))
    assert_eq(witness_by_id["e3"], (true, false, None))
    assert_eq(witness_by_id["e4"], (false, false, None))

    // Page through `DescNullsLast` via keyset seek cursor -> exact order: [e1("a"), e2("B"), e3(NULL), e4(NULL)]
    let desc_ids : Array[String] = []
    let mut cur_desc : @engine.KeysetCursor? = None
    for _pg = 0; _pg < 5; _pg = _pg + 1 {
      let res = eng_3vl.query(
        "q_emp_desc_nulls_last",
        input=@engine.QueryInput::new(cursor=cur_desc),
      )
      for row in res.rows {
        for pair in row {
          if pair.0 == "id" {
            match pair.1 {
              @driver.SqlValue::Text(s) => desc_ids.push(s)
              _ => ()
            }
          }
        }
      }
      match res.next_cursor {
        Some(c) => cur_desc = Some(c)
        None => break
      }
    }
    assert_eq(desc_ids, ["e1", "e2", "e3", "e4"])

    // --- Part 2: Static Q1..Q13 & L_pc compile-time rejection ---
    let (auth_leak, _el, (lk_pub, lk_sec)) = @ontology.define_entity(
      DwC6Acct::Witness,
      "dw_c6_leak",
      fn(m) {
        (m.registered_string("pub_tag"), m.registered_secret_string("sec_pin"))
      },
    )
    // Implicit control-flow L_pc taint (branching on Secret to mutate Public col) MUST fail compile!
    let t_lpc_bad = auth_leak.export_transition(
      "t_lpc_bad",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(lk_sec),
          @ontology.Expr::LitString("1234"),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_leak,
            lk_pub,
            @ontology.Expr::LitString("hit"),
          ),
        ]),
        else_branch=@ontology.TransitionStmt::Skip,
      ),
    )
    let mut lpc_rejected = false
    try {
      let _ = @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_dw_c6_lpc_bad",
          entities=[auth_leak.build_spec()],
          interactions=[
            @ontology.InteractionDecl::new("bad_lpc", actions=[
              @ontology.bind_action(
                "a_lpc",
                t_lpc_bad,
                match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
              ),
            ]),
          ],
        ),
      ])
    } catch {
      _ => lpc_rejected = true
    }
    assert_true(lpc_rejected)

    // Query filtering on Secret column (Q1..Q13 side channel) MUST fail compile!
    let mut q_sec_rejected = false
    try {
      let _ = @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_dw_c6_q_bad",
          entities=[auth_leak.build_spec()],
          queries=[
            @ontology.QuerySpec::new(
              name="q_leak_pin",
              entity="dw_c6_leak",
              filter=Some(
                @ontology.query_where(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.field_expr(lk_sec),
                    @ontology.Expr::LitString("1234"),
                  ),
                ),
              ),
              projections=[@ontology.project_field(lk_pub)],
            ),
          ],
        ),
      ])
    } catch {
      _ => q_sec_rejected = true
    }
    assert_true(q_sec_rejected)

    // --- Part 3: Real PG 18.7 paired-world multi-interaction indistinguishability ---
    let (auth_pw, _epw, (pw_pub, pw_sec, pw_pii)) = @ontology.define_entity(
      DwC6Acct::Witness,
      "dw_c6_pw",
      fn(m) {
        (
          m.registered_string("pub_label"),
          m.registered_secret_string("sec_token"),
          m.registered_personal_string("email", subject_entity="dw_c6_pw", subject_path=[
            "id",
          ]),
        )
      },
    )
    let b_pw = auth_pw.export_birth(
      "b_pw",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_pw, pw_pub, @ontology.Expr::Param("pub_label")),
        @ontology.birth_set(auth_pw, pw_sec, @ontology.Expr::Param("sec_token")),
        @ontology.birth_set(auth_pw, pw_pii, @ontology.Expr::Param("email")),
      ]),
    )
    let plan_pw = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_dw_c6_pw",
        entities=[auth_pw.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "mk_pw",
            params=[
              deact_param("id", @ontology.ColumnValueType::Text),
              deact_param("pub_label", @ontology.ColumnValueType::Text),
              deact_param("sec_token", @ontology.ColumnValueType::Text),
              deact_param("email", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "apw",
                b_pw,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="dw_c6_pw",
              cols=ReadOnlyArray::from_array([@ontology.project_field(pw_pub)]),
            ),
          ),
        ],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_pw_pub",
            entity="dw_c6_pw",
            shows_cols=["pub_label"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_pw_list",
            entity="dw_c6_pw",
            projections=[@ontology.project_field(pw_pub)],
            order_by=[("pub_label", @ontology.SortDir::AscNullsFirst)],
            limit=Some(10),
          ),
        ],
      ),
    ])
    let eng_pw = @engine.Engine::open(pg, plan_pw)
    // World 1 vs World 2 differ ONLY in hidden `sec_token` and unauthorized `email`:
    let r_w1 = eng_pw.dispatch(
      "mk_pw",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("pw_1")),
          ("pub_label", @driver.SqlValue::Text("same_pub")),
          ("sec_token", @driver.SqlValue::Text("SECRET_ALPHA_111")),
          ("email", @driver.SqlValue::Text("alpha@world1.test")),
        ]),
        caller_id=Some("viewer"),
      ),
    )
    let q_w1 = eng_pw.query(
      "q_pw_list",
      input=@engine.QueryInput::new(caller_id=Some("viewer")),
    )
    let _ = pg.execute("DELETE FROM \"dw_c6_pw\"", [])
    let r_w2 = eng_pw.dispatch(
      "mk_pw",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("pw_1")),
          ("pub_label", @driver.SqlValue::Text("same_pub")),
          ("sec_token", @driver.SqlValue::Text("SECRET_OMEGA_999")),
          ("email", @driver.SqlValue::Text("omega@world2.test")),
        ]),
        caller_id=Some("viewer"),
      ),
    )
    let q_w2 = eng_pw.query(
      "q_pw_list",
      input=@engine.QueryInput::new(caller_id=Some("viewer")),
    )
    assert_eq(r_w1.outcome, r_w2.outcome)
    assert_eq(q_w1.rows, q_w2.rows)
    assert_eq(q_w1.next_cursor, q_w2.next_cursor)
    // Unauthorized runtime optional filter on hidden `email` MUST raise `FilterNotAllowed`!
    let mut got_fna = false
    try {
      let _ = eng_pw.query(
        "q_pw_list",
        input=@engine.QueryInput::new(
          caller_id=Some("viewer"),
          optional_filters=Map([
            ("email", @driver.SqlValue::Text("omega@world2.test")),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::FilterNotAllowed(col="email") => got_fna = true
      err => fail("expected FilterNotAllowed(email), got \{err}")
    }
    assert_true(got_fna)
  })
}
