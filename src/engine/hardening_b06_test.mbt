///|
/// Regression suite for `B-06` (`M-01 / S1.3`, `D-03`, `N-04`):
///   1. `hardening_b06_1_cross_layer_ivm_deadlock`: previously-acyclic `G_tbl` where
///      Layer 0 updates `b06_a` (+ IVM on high-rank `b06_z`) and Layer 1 cascades to
///      low-rank `b06_y` (+ IVM on `b06_z`), racing concurrently against `bump_y`
///      (`b06_y -> b06_z`). Verifies `deadlocks_delta == 0`, `0` retries (`max_retries=1`),
///      and exact derived convergence.
///   2. `hardening_b06_2_caller_policy_lock_order_and_upgrade_deadlock`:
///      - (2A) Step 1c `reverify_caller_in_tx && caller_policy` locks high-rank `b06_host`
///        before Layer 0 writes low-rank `b06_item` (+ IVM on `b06_host`), racing against
///        `update_item_plain` (`b06_item -> b06_host`).
///      - (2B) Step 1c `caller_policy` locks `b06_vault` which is ONLY written via Layer 1
///        cascade (`b06_ticket -> b06_entry`) IVM (`b06_entry -> b06_vault`); two concurrent
///        `submit_ticket` calls must acquire `FOR NO KEY UPDATE` directly in Step 1c (never
///        `FOR SHARE -> FOR NO KEY UPDATE` lock-upgrade deadlock).
///   3. `hardening_b06_3_synthetic_timer_cross_layer_ivm_deadlock` (`N-04`):
///      `TimerDecl::on_transition` synthetic timer interaction transitions `b06_job`
///      (+ IVM on `b06_agg`) and cascades in Layer 1 to `b06_step` (+ IVM on `b06_agg`),
///      racing against `bump_step` (`b06_step -> b06_agg`).

///|
priv enum B06A {
  Witness
}

///|
priv enum B06Y {
  Witness
}

///|
priv enum B06Z {
  Witness
}

///|
priv enum B06Item {
  Witness
}

///|
priv enum B06Host {
  Witness
}

///|
priv enum B06Ticket {
  Witness
}

///|
priv enum B06Entry {
  Witness
}

///|
priv enum B06Vault {
  Witness
}

///|
priv enum B06Job {
  Witness
}

///|
priv enum B06Step {
  Witness
}

///|
priv enum B06Agg {
  Witness
}

///|
/// Deterministic interleaving driver wrapper: once per transaction, immediately after
/// a statement whose SQL contains `trigger_substr`, executes `SELECT pg_sleep(sleep_sec)`
/// inside the same transaction so a concurrent transaction reliably hits the lock-inversion
/// or lock-upgrade window on unfixed code.
priv struct B06DelayDriver {
  inner : &@driver.DatabaseDriver
  trigger_substr : String
  sleep_sec : String
  tx_fired : Map[Int64, Bool]
}

///|
priv struct B06DelayTx {
  inner : &@driver.TransactionConn
  trigger_substr : String
  sleep_sec : String
  tx_fired : Map[Int64, Bool]
}

///|
impl @driver.TransactionConn for B06DelayTx with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for B06DelayTx with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for B06DelayTx with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for B06DelayTx with fn query(self, sql, params) {
  let rows = self.inner.query(sql, params)
  let tid = self.inner.tx_id()
  if !self.tx_fired.contains(tid) && sql.contains(self.trigger_substr) {
    self.tx_fired[tid] = true
    let _ = self.inner.query("SELECT pg_sleep(\{self.sleep_sec})", [])
  }
  rows
}

///|
impl @driver.TransactionConn for B06DelayTx with fn execute(self, sql, params) {
  let n = self.inner.execute(sql, params)
  let tid = self.inner.tx_id()
  if !self.tx_fired.contains(tid) && sql.contains(self.trigger_substr) {
    self.tx_fired[tid] = true
    let _ = self.inner.query("SELECT pg_sleep(\{self.sleep_sec})", [])
  }
  n
}

///|
impl @driver.TransactionConn for B06DelayTx with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for B06DelayTx with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for B06DelayTx with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
impl @driver.DatabaseDriver for B06DelayDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for B06DelayDriver with fn capabilities(self) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for B06DelayDriver with fn query(self, sql, params) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for B06DelayDriver with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for B06DelayDriver with fn begin_transaction(
  self,
  iso,
) {
  let tx = self.inner.begin_transaction(iso)
  (
    {
      inner: tx,
      trigger_substr: self.trigger_substr,
      sleep_sec: self.sleep_sec,
      tx_fired: self.tx_fired,
    } : B06DelayTx)
}

///|
impl @driver.DatabaseDriver for B06DelayDriver with fn commit(self, tx) {
  let tid = tx.tx_id()
  let _ = self.tx_fired.remove(tid)
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for B06DelayDriver with fn rollback(self, tx) {
  let tid = tx.tx_id()
  let _ = self.tx_fired.remove(tid)
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for B06DelayDriver with fn close(self) {
  self.inner.close()
}

///|
async test "hardening_b06_1: cross-layer IVM lock-order inversion (A -> Z(IVM) then L1 A -> Y vs concurrent Y -> Z) yields 0 deadlocks" {
  @driver.with_isolated_pg_db("hard_b06_1", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_z, ent_z, (z_acnt, z_ysum)) = @ontology.define_entity(
      B06Z::Witness,
      "b06_z",
      fn(m) { (m.derived_int("a_closed_cnt"), m.derived_int("y_sum")) },
    )
    let (auth_a, ent_a, (a_z, a_st)) = @ontology.define_entity(
      B06A::Witness,
      "b06_a",
      fn(m) {
        (
          m.fact_ref(ent_z, "z_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
        )
      },
    )
    let (auth_y, _ent_y, (y_a, y_z, y_val)) = @ontology.define_entity(
      B06Y::Witness,
      "b06_y",
      fn(m) {
        (
          m.fact_ref(ent_a, "a_id"),
          m.fact_ref(ent_z, "z_id"),
          m.registered_int("val"),
        )
      },
    )

    let b_z = auth_z.export_birth("b_z", body=@ontology.patch_stmt([]))
    let b_a = auth_a.export_birth(
      "b_a",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_z, @ontology.Expr::Param("z_id")),
        @ontology.birth_state(auth_a, a_st, "open"),
      ]),
    )
    let t_a_close = auth_a.export_transition(
      "t_a_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_a, a_st, "closed")]),
    )
    let b_y = auth_y.export_birth(
      "b_y",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_y, y_a, @ontology.Expr::Param("a_id")),
        @ontology.birth_set(auth_y, y_z, @ontology.Expr::Param("z_id")),
        @ontology.birth_set(auth_y, y_val, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_y_add10 = auth_y.export_transition(
      "t_y_add10",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_y, y_val, @ontology.Expr::LitInt(10L)),
      ]),
    )
    let t_y_add1 = auth_y.export_transition(
      "t_y_add1",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_y, y_val, @ontology.Expr::LitInt(1L)),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "hard_b06_1",
        entities=[
          auth_z.build_spec(derived=[
            auth_z.define_derived(
              z_acnt,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="b06_a",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("z_id"),
                ]),
                agg=@ontology.AggOp::Count,
                filter=Some(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.field_expr(a_st),
                    @ontology.Expr::LitString("closed"),
                  ),
                ),
              ),
            ),
            auth_z.define_derived(
              z_ysum,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="b06_y",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("z_id"),
                ]),
                agg=@ontology.AggOp::Sum(@ontology.field_expr(y_val)),
                filter=None,
              ),
            ),
          ]),
          auth_a.build_spec(),
          auth_y.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed",
            params=[
              deact_param("z_id", @ontology.ColumnValueType::Text),
              deact_param("a_id", @ontology.ColumnValueType::Text),
              deact_param("y_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_z",
                b_z,
                id_expr=@ontology.Expr::Param("z_id"),
              ),
              @ontology.bind_birth_action(
                "mk_a",
                b_a,
                id_expr=@ontology.Expr::Param("a_id"),
              ),
              @ontology.bind_birth_action(
                "mk_y",
                b_y,
                id_expr=@ontology.Expr::Param("y_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_a",
            params=[deact_param("a_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_close_a",
                t_a_close,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("a_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "bump_y",
            params=[deact_param("y_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_bump_y",
                t_y_add1,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("y_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_a_to_y",
            ent_a,
            cause_state="closed",
            t_y_add10,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="a_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan, max_retries=1)
    let _ = eng.dispatch(
      "seed",
      input=@engine.DispatchInput::new(
        params=Map([
          ("z_id", @driver.SqlValue::Text("z1")),
          ("a_id", @driver.SqlValue::Text("a1")),
          ("y_id", @driver.SqlValue::Text("y1")),
        ]),
      ),
    )

    // Delay Conn 1 right after Layer 0 updates `b06_a` (+ inline IVM on `b06_z`),
    // while holding locks on `b06_a(a1)` and `b06_z(z1)` before Layer 1 locks `b06_y(y1)`.
    let delay_drv : B06DelayDriver = {
      inner: pg,
      trigger_substr: "UPDATE \"b06_z\"",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let delay_as_drv : &@driver.DatabaseDriver = delay_drv
    let eng_close = @engine.Engine::new(delay_as_drv, plan, max_retries=8)
    let eng_bump = @engine.Engine::new(pg, plan, max_retries=8)

    let dl_before = c46_pg_deadlocks(pg)
    let mut err1 : String? = None
    let mut err2 : String? = None

    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_close.dispatch(
            "close_a",
            input=@engine.DispatchInput::new(
              params=Map([("a_id", @driver.SqlValue::Text("a1"))]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => err1 = Some(Show::to_string(e))
        }
      })
      group.spawn_bg(async fn() {
        let _ = pg.query("SELECT pg_sleep(0.03)", [])
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_bump.dispatch(
            "bump_y",
            input=@engine.DispatchInput::new(
              params=Map([("y_id", @driver.SqlValue::Text("y1"))]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => err2 = Some(Show::to_string(e))
        }
      })
    })

    let dl_delta = c46_pg_deadlocks(pg) - dl_before
    if err1 is Some(e) {
      fail(
        "B-06 cross-layer IVM close_a failed (deadlocks_delta=\{dl_delta}): \{e}",
      )
    }
    if err2 is Some(e) {
      fail(
        "B-06 cross-layer IVM bump_y failed (deadlocks_delta=\{dl_delta}): \{e}",
      )
    }
    assert_eq(dl_delta, 0L)
    let z_row = deact_find_row(eng.read_table("b06_z"), "z1")
    assert_eq(deact_row_int(z_row, "a_closed_cnt"), 1L)
    assert_eq(deact_row_int(z_row, "y_sum"), 11L)
  })
}

///|
async test "hardening_b06_2a: Step 1c caller_policy lock-order inversion (host -> item vs concurrent item -> host IVM) yields 0 deadlocks" {
  @driver.with_isolated_pg_db("hard_b06_2a", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw

    // --- Part 2A: Step 1c locks high-rank `b06_host` BEFORE Layer 0 writes low-rank `b06_item` (+ IVM -> `b06_host`) ---
    let (auth_host, ent_host, (h_active, h_sum)) = @ontology.define_entity(
      B06Host::Witness,
      "b06_host",
      fn(m) { (m.registered_bool("active"), m.derived_int("item_sum")) },
    )
    let (auth_item, _ent_item, (i_host, i_val)) = @ontology.define_entity(
      B06Item::Witness,
      "b06_item",
      fn(m) { (m.fact_ref(ent_host, "host_id"), m.registered_int("val")) },
    )
    let b_host = auth_host.export_birth(
      "b_host",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_host, h_active, @ontology.Expr::LitBool(true)),
      ]),
    )
    let b_item = auth_item.export_birth(
      "b_item",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_item, i_host, @ontology.Expr::Param("host_id")),
        @ontology.birth_set(auth_item, i_val, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_i_add5 = auth_item.export_transition(
      "t_i_add5",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_item, i_val, @ontology.Expr::LitInt(5L)),
      ]),
    )
    let t_i_add3 = auth_item.export_transition(
      "t_i_add3",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_item, i_val, @ontology.Expr::LitInt(3L)),
      ]),
    )
    let host_active_pol = @ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::EntityCol(
          entity="b06_host",
          row_id_expr=@ontology.Expr::Param("host_id"),
          col="active",
        ),
        @ontology.Expr::LitBool(true),
      ),
    )

    let plan_2a = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "hard_b06_2a",
        entities=[
          auth_host.build_spec(derived=[
            auth_host.define_derived(
              h_sum,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="b06_item",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("host_id"),
                ]),
                agg=@ontology.AggOp::Sum(@ontology.field_expr(i_val)),
                filter=None,
              ),
            ),
          ]),
          auth_item.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_2a",
            params=[
              deact_param("host_id", @ontology.ColumnValueType::Text),
              deact_param("item_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_h",
                b_host,
                id_expr=@ontology.Expr::Param("host_id"),
              ),
              @ontology.bind_birth_action(
                "mk_i",
                b_item,
                id_expr=@ontology.Expr::Param("item_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_item_checked",
            params=[
              deact_param("host_id", @ontology.ColumnValueType::Text),
              deact_param("item_id", @ontology.ColumnValueType::Text),
            ],
            reverify_caller_in_tx=true,
            caller_policy=Some(host_active_pol),
            actions=[
              @ontology.bind_action(
                "do_add5",
                t_i_add5,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("item_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "update_item_plain",
            params=[deact_param("item_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_add3",
                t_i_add3,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("item_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      ),
    ])

    let eng_2a = @engine.Engine::open(pg, plan_2a, max_retries=1)
    let _ = eng_2a.dispatch(
      "seed_2a",
      input=@engine.DispatchInput::new(
        params=Map([
          ("host_id", @driver.SqlValue::Text("h1")),
          ("item_id", @driver.SqlValue::Text("i1")),
        ]),
      ),
    )

    let delay_2a : B06DelayDriver = {
      inner: pg,
      trigger_substr: "CROSS JOIN LATERAL",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let delay_2a_drv : &@driver.DatabaseDriver = delay_2a
    let eng_checked = @engine.Engine::new(delay_2a_drv, plan_2a, max_retries=8)
    let eng_plain = @engine.Engine::new(pg, plan_2a, max_retries=8)

    let dl_before_2a = c46_pg_deadlocks(pg)
    let mut e2a_1 : String? = None
    let mut e2a_2 : String? = None
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_checked.dispatch(
            "add_item_checked",
            input=@engine.DispatchInput::new(
              params=Map([
                ("host_id", @driver.SqlValue::Text("h1")),
                ("item_id", @driver.SqlValue::Text("i1")),
              ]),
              caller_id=Some("u1"),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => e2a_1 = Some(Show::to_string(e))
        }
      })
      group.spawn_bg(async fn() {
        let _ = pg.query("SELECT pg_sleep(0.03)", [])
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_plain.dispatch(
            "update_item_plain",
            input=@engine.DispatchInput::new(
              params=Map([("item_id", @driver.SqlValue::Text("i1"))]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => e2a_2 = Some(Show::to_string(e))
        }
      })
    })
    let dl_delta_2a = c46_pg_deadlocks(pg) - dl_before_2a
    if e2a_1 is Some(e) {
      fail(
        "B-06 2A add_item_checked failed (deadlocks_delta=\{dl_delta_2a}): \{e}",
      )
    }
    if e2a_2 is Some(e) {
      fail(
        "B-06 2A update_item_plain failed (deadlocks_delta=\{dl_delta_2a}): \{e}",
      )
    }
    assert_eq(dl_delta_2a, 0L)
    assert_eq(
      deact_row_int(
        deact_find_row(eng_2a.read_table("b06_host"), "h1"),
        "item_sum",
      ),
      8L,
    )
  })
}

///|
async test "hardening_b06_2b: Step 1c caller_policy cross-layer IVM FOR SHARE -> FOR NO KEY UPDATE lock-upgrade yields 0 deadlocks" {
  @driver.with_isolated_pg_db("hard_b06_2b", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw

    // Step 1c locks `b06_vault` which is ONLY updated via Layer 1 cascade
    // (`b06_ticket -> b06_entry`) IVM -> `b06_vault`.
    let (auth_vault, ent_vault, (v_active, v_cnt)) = @ontology.define_entity(
      B06Vault::Witness,
      "b06_vault",
      fn(m) { (m.registered_bool("active"), m.derived_int("entry_cnt")) },
    )
    let (auth_tkt, ent_tkt, (t_vault, t_st)) = @ontology.define_entity(
      B06Ticket::Witness,
      "b06_ticket",
      fn(m) {
        (
          m.fact_ref(ent_vault, "vault_id"),
          m.state_col("state", states=["open", "settled"], initial_states=[
            "open",
          ]),
        )
      },
    )
    let (auth_ent, _ent_ent, (e_tkt, e_vault, e_amt)) = @ontology.define_entity(
      B06Entry::Witness,
      "b06_entry",
      fn(m) {
        (
          m.fact_ref(ent_tkt, "ticket_id"),
          m.fact_ref(ent_vault, "vault_id"),
          m.fact_int("amount"),
        )
      },
    )
    let b_vault = auth_vault.export_birth(
      "b_vault",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_vault, v_active, @ontology.Expr::LitBool(true)),
      ]),
    )
    let b_tkt = auth_tkt.export_birth(
      "b_tkt",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_tkt,
          t_vault,
          @ontology.Expr::Param("vault_id"),
        ),
        @ontology.birth_state(auth_tkt, t_st, "open"),
      ]),
    )
    let b_ent = auth_ent.export_birth(
      "b_ent",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_ent, e_tkt, @ontology.Expr::CausePk),
        @ontology.birth_set(
          auth_ent,
          e_vault,
          @ontology.Expr::CauseCol(entity="b06_ticket", col="vault_id"),
        ),
        @ontology.birth_set(auth_ent, e_amt, @ontology.Expr::LitInt(10L)),
      ]),
    )
    let vault_active_pol = @ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::EntityCol(
          entity="b06_vault",
          row_id_expr=@ontology.Expr::Param("vault_id"),
          col="active",
        ),
        @ontology.Expr::LitBool(true),
      ),
    )

    let plan_2b = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "hard_b06_2b",
        entities=[
          auth_vault.build_spec(derived=[
            auth_vault.define_derived(
              v_cnt,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="b06_entry",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("vault_id"),
                ]),
                agg=@ontology.AggOp::Count,
                filter=None,
              ),
            ),
          ]),
          auth_tkt.build_spec(),
          auth_ent.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_vault",
            params=[deact_param("vault_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "mk_v",
                b_vault,
                id_expr=@ontology.Expr::Param("vault_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "submit_ticket",
            params=[
              deact_param("ticket_id", @ontology.ColumnValueType::Text),
              deact_param("vault_id", @ontology.ColumnValueType::Text),
            ],
            reverify_caller_in_tx=true,
            caller_policy=Some(vault_active_pol),
            actions=[
              @ontology.bind_birth_action(
                "mk_tkt",
                b_tkt,
                id_expr=@ontology.Expr::Param("ticket_id"),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_birth_on_born(
            "r_tkt_to_entry",
            ent_tkt,
            b_ent,
            id_expr=@ontology.Expr::CausePk,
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
    let eng_2b_cap = @engine.Engine::open(cap_as_drv, plan_2b, max_retries=1)
    let _ = eng_2b_cap.dispatch(
      "seed_vault",
      input=@engine.DispatchInput::new(
        params=Map([("vault_id", @driver.SqlValue::Text("v1"))]),
      ),
    )

    // Concurrent two-connection lock-upgrade race on same `vault_id = "v1"`
    let delay_2b_1 : B06DelayDriver = {
      inner: pg,
      trigger_substr: "CROSS JOIN LATERAL",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let delay_2b_2 : B06DelayDriver = {
      inner: pg,
      trigger_substr: "CROSS JOIN LATERAL",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let eng_sub1 = @engine.Engine::new(
      (delay_2b_1 : &@driver.DatabaseDriver),
      plan_2b,
      max_retries=8,
    )
    let eng_sub2 = @engine.Engine::new(
      (delay_2b_2 : &@driver.DatabaseDriver),
      plan_2b,
      max_retries=8,
    )
    let dl_before_2b = c46_pg_deadlocks(pg)
    let mut e2b_1 : String? = None
    let mut e2b_2 : String? = None
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_sub1.dispatch(
            "submit_ticket",
            input=@engine.DispatchInput::new(
              params=Map([
                ("ticket_id", @driver.SqlValue::Text("t1")),
                ("vault_id", @driver.SqlValue::Text("v1")),
              ]),
              caller_id=Some("u1"),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => e2b_1 = Some(Show::to_string(e))
        }
      })
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_sub2.dispatch(
            "submit_ticket",
            input=@engine.DispatchInput::new(
              params=Map([
                ("ticket_id", @driver.SqlValue::Text("t2")),
                ("vault_id", @driver.SqlValue::Text("v1")),
              ]),
              caller_id=Some("u2"),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => e2b_2 = Some(Show::to_string(e))
        }
      })
    })
    let dl_delta_2b = c46_pg_deadlocks(pg) - dl_before_2b
    if e2b_1 is Some(e) {
      fail(
        "B-06 2B submit_ticket#1 failed (deadlocks_delta=\{dl_delta_2b}): \{e}",
      )
    }
    if e2b_2 is Some(e) {
      fail(
        "B-06 2B submit_ticket#2 failed (deadlocks_delta=\{dl_delta_2b}): \{e}",
      )
    }
    assert_eq(dl_delta_2b, 0L)

    // Also verify Step 1c locks `b06_vault` directly with `FOR NO KEY UPDATE` (NOT `FOR SHARE`)
    cap_drv.captured.clear()
    let _ = eng_2b_cap.dispatch(
      "submit_ticket",
      input=@engine.DispatchInput::new(
        params=Map([
          ("ticket_id", @driver.SqlValue::Text("t3")),
          ("vault_id", @driver.SqlValue::Text("v1")),
        ]),
        caller_id=Some("u3"),
      ),
    )
    let mut saw_vault_nokey = false
    for entry in cap_drv.captured {
      if entry.0.contains("CROSS JOIN LATERAL") &&
        entry.0.contains("\"b06_vault\"") &&
        entry.0.contains("FOR NO KEY UPDATE") {
        saw_vault_nokey = true
      }
    }
    assert_true(saw_vault_nokey)
    assert_eq(
      deact_row_int(
        deact_find_row(eng_2b_cap.read_table("b06_vault"), "v1"),
        "entry_cnt",
      ),
      3L,
    )
  })
}

///|
async test "hardening_b06_3: synthetic TimerDecl cross-layer IVM lock-order inversion (N-04) yields 0 deadlocks" {
  @driver.with_isolated_pg_db("hard_b06_3", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_agg, ent_agg, (agg_exp, agg_sum)) = @ontology.define_entity(
      B06Agg::Witness,
      "b06_agg",
      fn(m) { (m.derived_int("expired_jobs"), m.derived_int("step_sum")) },
    )
    let (auth_job, ent_job, (j_agg, j_created, j_due, j_st)) = @ontology.define_entity(
      B06Job::Witness,
      "b06_job",
      fn(m) {
        (
          m.fact_ref(ent_agg, "agg_id"),
          m.fact_int("created_at_ms"),
          m.registered_int("due_at_ms", nullable=true),
          m.state_col("state", states=["armed", "expired"], initial_states=[
            "armed",
          ]),
        )
      },
    )
    let (auth_step, _ent_step, (s_job, s_agg, s_val)) = @ontology.define_entity(
      B06Step::Witness,
      "b06_step",
      fn(m) {
        (
          m.fact_ref(ent_job, "job_id"),
          m.fact_ref(ent_agg, "agg_id"),
          m.registered_int("val"),
        )
      },
    )

    let b_agg = auth_agg.export_birth("b_agg", body=@ontology.patch_stmt([]))
    let b_job = auth_job.export_birth(
      "b_job",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_job, j_agg, @ontology.Expr::Param("agg_id")),
        @ontology.birth_set(
          auth_job,
          j_created,
          @ontology.Expr::Param("created_at_ms"),
        ),
        @ontology.birth_set(auth_job, j_due, @ontology.Expr::LitNull),
        @ontology.birth_state(auth_job, j_st, "armed"),
      ]),
    )
    let t_job_expire = auth_job.export_transition(
      "t_job_expire",
      from_states=Some(["armed"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_job, j_st, "expired"),
      ]),
    )
    let b_step = auth_step.export_birth(
      "b_step",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_step, s_job, @ontology.Expr::Param("job_id")),
        @ontology.birth_set(auth_step, s_agg, @ontology.Expr::Param("agg_id")),
        @ontology.birth_set(auth_step, s_val, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_step_add10 = auth_step.export_transition(
      "t_step_add10",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_step, s_val, @ontology.Expr::LitInt(10L)),
      ]),
    )
    let t_step_add1 = auth_step.export_transition(
      "t_step_add1",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_step, s_val, @ontology.Expr::LitInt(1L)),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "hard_b06_3",
        entities=[
          auth_agg.build_spec(derived=[
            auth_agg.define_derived(
              agg_exp,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="b06_job",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("agg_id"),
                ]),
                agg=@ontology.AggOp::Count,
                filter=Some(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.field_expr(j_st),
                    @ontology.Expr::LitString("expired"),
                  ),
                ),
              ),
            ),
            auth_agg.define_derived(
              agg_sum,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="b06_step",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("agg_id"),
                ]),
                agg=@ontology.AggOp::Sum(@ontology.field_expr(s_val)),
                filter=None,
              ),
            ),
          ]),
          auth_job.build_spec(),
          auth_step.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_job",
            params=[
              deact_param("agg_id", @ontology.ColumnValueType::Text),
              deact_param("job_id", @ontology.ColumnValueType::Text),
              deact_param("step_id", @ontology.ColumnValueType::Text),
              deact_param("created_at_ms", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_agg",
                b_agg,
                id_expr=@ontology.Expr::Param("agg_id"),
              ),
              @ontology.bind_birth_action(
                "mk_job",
                b_job,
                id_expr=@ontology.Expr::Param("job_id"),
              ),
              @ontology.bind_birth_action(
                "mk_step",
                b_step,
                id_expr=@ontology.Expr::Param("step_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "bump_step",
            params=[deact_param("step_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_bump_step",
                t_step_add1,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("step_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_job_to_step",
            ent_job,
            cause_state="expired",
            t_step_add10,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="job_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="expire_job",
            host=ent_job,
            due_at_col="due_at_ms",
            transition=t_job_expire,
            active_states=["armed"],
            schedule=@ontology.TimerSchedule::DelayFromSource(
              source_ts_col="created_at_ms",
              delay_ms=1000L,
            ),
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan, max_retries=1)
    let _ = eng.dispatch(
      "seed_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("agg_id", @driver.SqlValue::Text("g1")),
          ("job_id", @driver.SqlValue::Text("j1")),
          ("step_id", @driver.SqlValue::Text("s1")),
          ("created_at_ms", @driver.SqlValue::Int(1000L)),
        ]),
        now_ms=1000L,
      ),
    )

    let due = eng.scan_due_timers(timer_name="expire_job", now_ms=5000L)
    assert_eq(due.length(), 1)
    let exp_gen = due[0].timer_gen

    let delay_timer : B06DelayDriver = {
      inner: pg,
      trigger_substr: "UPDATE \"b06_agg\"",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let eng_timer = @engine.Engine::new(
      (delay_timer : &@driver.DatabaseDriver),
      plan,
      max_retries=8,
    )
    let eng_step = @engine.Engine::new(pg, plan, max_retries=8)

    let dl_before = c46_pg_deadlocks(pg)
    let mut err_t : String? = None
    let mut err_s : String? = None
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[@engine.TimerFireOutcome, @engine.EngineError] = Ok(
          eng_timer.fire_due_timer(
            timer_name="expire_job",
            host_id="j1",
            expected_gen=exp_gen,
            now_ms=5000L,
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(@engine.TimerFireOutcome::Fired(_)) => ()
          Ok(_) => err_t = Some("unexpected TimerFireOutcome")
          Err(e) => err_t = Some(Show::to_string(e))
        }
      })
      group.spawn_bg(async fn() {
        let _ = pg.query("SELECT pg_sleep(0.03)", [])
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_step.dispatch(
            "bump_step",
            input=@engine.DispatchInput::new(
              params=Map([("step_id", @driver.SqlValue::Text("s1"))]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => err_s = Some(Show::to_string(e))
        }
      })
    })

    let dl_delta = c46_pg_deadlocks(pg) - dl_before
    if err_t is Some(e) {
      fail(
        "B-06 synthetic timer fire_due_timer failed (deadlocks_delta=\{dl_delta}): \{e}",
      )
    }
    if err_s is Some(e) {
      fail(
        "B-06 synthetic timer bump_step failed (deadlocks_delta=\{dl_delta}): \{e}",
      )
    }
    assert_eq(dl_delta, 0L)
    let agg_row = deact_find_row(eng.read_table("b06_agg"), "g1")
    assert_eq(deact_row_int(agg_row, "expired_jobs"), 1L)
    assert_eq(deact_row_int(agg_row, "step_sum"), 11L)
  })
}
