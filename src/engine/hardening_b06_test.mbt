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

///|
priv enum C4P {
  Witness
}

///|
priv enum C4A {
  Witness
}

///|
priv enum C4H {
  Witness
}

///|
priv enum C4B {
  Witness
}

///|
priv enum C4KpS1 {
  Witness
}

///|
priv enum C4KpS2 {
  Witness
}

///|
priv enum C4KpHost {
  Witness
}

///|
priv enum C4TH {
  Witness
}

///|
priv enum C4TB {
  Witness
}

///|
async test "hardening_b06_4: DEF-C4-01 cross-layer IVM -> Mode D backward Extremum source lock-order inversion yields 0 deadlocks" {
  @driver.with_isolated_pg_db("hard_b06_4", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_p, ent_p, (p_acnt, p_bsum, p_active)) = @ontology.define_entity(
      C4P::Witness,
      "c4_p",
      fn(m) {
        (
          m.derived_int("a_cnt"),
          m.derived_int("b_sum"),
          m.registered_bool("active"),
        )
      },
    )
    let (auth_a, ent_a, (a_p, a_st)) = @ontology.define_entity(
      C4A::Witness,
      "c4_a",
      fn(m) {
        (
          m.fact_ref(ent_p, "p_id"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
        )
      },
    )
    let (auth_h, ent_h, (h_a, h_bmax, h_seen, h_st)) = @ontology.define_entity(
      C4H::Witness,
      "c4_h",
      fn(m) {
        (
          m.fact_ref(ent_a, "a_id"),
          m.derived_int("b_max", nullable=true),
          m.registered_int("seen_max"),
          m.state_col("state", states=["open", "done"], initial_states=["open"]),
        )
      },
    )
    let (auth_b, _ent_b, (b_h, b_p, b_val, b_active)) = @ontology.define_entity(
      C4B::Witness,
      "c4_b",
      fn(m) {
        (
          m.fact_ref(ent_h, "h_id"),
          m.fact_ref(ent_p, "p_id"),
          m.registered_int("val"),
          m.registered_bool("active"),
        )
      },
    )

    let b_p_tr = auth_p.export_birth(
      "b_p",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_p, p_active, @ontology.Expr::LitBool(true)),
      ]),
    )
    let b_a_tr = auth_a.export_birth(
      "b_a",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_p, @ontology.Expr::Param("p_id")),
        @ontology.birth_state(auth_a, a_st, "open"),
      ]),
    )
    let t_a_close = auth_a.export_transition(
      "t_a_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_a, a_st, "closed")]),
    )
    let b_h_tr = auth_h.export_birth(
      "b_h",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_h, h_a, @ontology.Expr::Param("a_id")),
        @ontology.birth_set(auth_h, h_seen, @ontology.Expr::LitInt(0L)),
        @ontology.birth_state(auth_h, h_st, "open"),
      ]),
    )
    // Mode D forced via Refuse branch reading derived Extremum `c4_h.b_max`!
    let t_h_snap = auth_h.export_transition(
      "t_h_snap",
      from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Lt,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Coalesce,
            @ontology.field_expr(h_bmax),
            @ontology.Expr::LitInt(0L),
          ),
          @ontology.Expr::LitInt(0L),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="NEG_MAX",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_h,
            h_seen,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Coalesce,
              @ontology.field_expr(h_bmax),
              @ontology.Expr::LitInt(0L),
            ),
          ),
          @ontology.patch_state(auth_h, h_st, "done"),
        ]),
      ),
    )
    let b_b_tr = auth_b.export_birth(
      "b_b",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_b, b_h, @ontology.Expr::Param("h_id")),
        @ontology.birth_set(auth_b, b_p, @ontology.Expr::Param("p_id")),
        @ontology.birth_set(auth_b, b_val, @ontology.Expr::LitInt(10L)),
        @ontology.birth_set(auth_b, b_active, @ontology.Expr::LitBool(true)),
      ]),
    )
    let t_b_bump = auth_b.export_transition(
      "t_b_bump",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_b, b_val, @ontology.Expr::LitInt(5L)),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "hard_b06_4",
        entities=[
          auth_p.build_spec(derived=[
            auth_p.define_derived(
              p_acnt,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="c4_a",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("p_id"),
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
            auth_p.define_derived(
              p_bsum,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="c4_b",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("p_id"),
                ]),
                agg=@ontology.AggOp::Sum(@ontology.field_expr(b_val)),
                filter=None,
              ),
            ),
          ]),
          auth_a.build_spec(),
          auth_h.build_spec(derived=[
            auth_h.define_derived(
              h_bmax,
              @ontology.DerivedDef::Extremum(
                source_entity="c4_b",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("h_id"),
                ]),
                kind=@ontology.ExtremumKind::Latest,
                order_col="val",
                value_col="val",
                filter=None,
              ),
            ),
          ]),
          auth_b.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed",
            params=[
              deact_param("p_id", @ontology.ColumnValueType::Text),
              deact_param("a_id", @ontology.ColumnValueType::Text),
              deact_param("h_id", @ontology.ColumnValueType::Text),
              deact_param("b_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_p",
                b_p_tr,
                id_expr=@ontology.Expr::Param("p_id"),
              ),
              @ontology.bind_birth_action(
                "mk_a",
                b_a_tr,
                id_expr=@ontology.Expr::Param("a_id"),
              ),
              @ontology.bind_birth_action(
                "mk_h",
                b_h_tr,
                id_expr=@ontology.Expr::Param("h_id"),
              ),
              @ontology.bind_birth_action(
                "mk_b",
                b_b_tr,
                id_expr=@ontology.Expr::Param("b_id"),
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
            "bump_b",
            params=[deact_param("b_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_bump_b",
                t_b_bump,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("b_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_a_to_h",
            ent_a,
            cause_state="closed",
            t_h_snap,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="a_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan, max_retries=8)
    let _ = eng.dispatch(
      "seed",
      input=@engine.DispatchInput::new(
        params=Map([
          ("p_id", @driver.SqlValue::Text("p1")),
          ("a_id", @driver.SqlValue::Text("a1")),
          ("h_id", @driver.SqlValue::Text("h1")),
          ("b_id", @driver.SqlValue::Text("b1")),
        ]),
      ),
    )

    let delay_drv : B06DelayDriver = {
      inner: pg,
      trigger_substr: "UPDATE \"c4_p\"",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let eng_close = @engine.Engine::new(
      (delay_drv : &@driver.DatabaseDriver),
      plan,
      max_retries=8,
    )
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
            "bump_b",
            input=@engine.DispatchInput::new(
              params=Map([("b_id", @driver.SqlValue::Text("b1"))]),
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
      fail("DEF-C4-01 close_a failed (deadlocks_delta=\{dl_delta}): \{e}")
    }
    if err2 is Some(e) {
      fail("DEF-C4-01 bump_b failed (deadlocks_delta=\{dl_delta}): \{e}")
    }
    assert_eq(dl_delta, 0L)
    let p_row = deact_find_row(eng.read_table("c4_p"), "p1")
    assert_eq(deact_row_int(p_row, "a_cnt"), 1L)
    assert_eq(deact_row_int(p_row, "b_sum"), 15L)
  })
}

///|
async test "hardening_b06_5: DEF-C4-01 Step 1c caller_policy -> Mode D backward Extremum source lock-order inversion AND FOR SHARE -> FOR NO KEY UPDATE lock-upgrade yield 0 deadlocks" {
  @driver.with_isolated_pg_db("hard_b06_5", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_p, ent_p, (p_bsum, p_active)) = @ontology.define_entity(
      C4P::Witness,
      "c4_5p",
      fn(m) { (m.derived_int("b_sum"), m.registered_bool("active")) },
    )
    let (auth_h, ent_h, (h_bmax, h_seen)) = @ontology.define_entity(
      C4H::Witness,
      "c4_5h",
      fn(m) {
        (m.derived_int("b_max", nullable=true), m.registered_int("seen"))
      },
    )
    let (auth_b, _ent_b, (b_h, b_p, b_val, b_active)) = @ontology.define_entity(
      C4B::Witness,
      "c4_5b",
      fn(m) {
        (
          m.fact_ref(ent_h, "h_id"),
          m.fact_ref(ent_p, "p_id"),
          m.registered_int("val"),
          m.registered_bool("active"),
        )
      },
    )

    let b_p_tr = auth_p.export_birth(
      "b_p",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_p, p_active, @ontology.Expr::LitBool(true)),
      ]),
    )
    let b_h_tr = auth_h.export_birth(
      "b_h",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_h, h_seen, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let b_b_tr = auth_b.export_birth(
      "b_b",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_b, b_h, @ontology.Expr::Param("h_id")),
        @ontology.birth_set(auth_b, b_p, @ontology.Expr::Param("p_id")),
        @ontology.birth_set(auth_b, b_val, @ontology.Expr::LitInt(10L)),
        @ontology.birth_set(auth_b, b_active, @ontology.Expr::LitBool(true)),
      ]),
    )
    let t_h_snap = auth_h.export_transition(
      "t_h_snap",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Lt,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Coalesce,
            @ontology.field_expr(h_bmax),
            @ontology.Expr::LitInt(0L),
          ),
          @ontology.Expr::LitInt(0L),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="NEG_MAX",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_h,
            h_seen,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Coalesce,
              @ontology.field_expr(h_bmax),
              @ontology.Expr::LitInt(0L),
            ),
          ),
        ]),
      ),
    )
    let t_b_bump = auth_b.export_transition(
      "t_b_bump",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_b, b_val, @ontology.Expr::LitInt(5L)),
      ]),
    )

    let pol_p = @ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::EntityCol(
          entity="c4_5p",
          row_id_expr=@ontology.Expr::Param("p_id"),
          col="active",
        ),
        @ontology.Expr::LitBool(true),
      ),
    )
    let pol_b = @ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::EntityCol(
          entity="c4_5b",
          row_id_expr=@ontology.Expr::Param("b_id"),
          col="active",
        ),
        @ontology.Expr::LitBool(true),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "hard_b06_5",
        entities=[
          auth_p.build_spec(derived=[
            auth_p.define_derived(
              p_bsum,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="c4_5b",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("p_id"),
                ]),
                agg=@ontology.AggOp::Sum(@ontology.field_expr(b_val)),
                filter=None,
              ),
            ),
          ]),
          auth_h.build_spec(derived=[
            auth_h.define_derived(
              h_bmax,
              @ontology.DerivedDef::Extremum(
                source_entity="c4_5b",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("h_id"),
                ]),
                kind=@ontology.ExtremumKind::Latest,
                order_col="val",
                value_col="val",
                filter=None,
              ),
            ),
          ]),
          auth_b.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed",
            params=[
              deact_param("p_id", @ontology.ColumnValueType::Text),
              deact_param("h_id", @ontology.ColumnValueType::Text),
              deact_param("b_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_p",
                b_p_tr,
                id_expr=@ontology.Expr::Param("p_id"),
              ),
              @ontology.bind_birth_action(
                "mk_h",
                b_h_tr,
                id_expr=@ontology.Expr::Param("h_id"),
              ),
              @ontology.bind_birth_action(
                "mk_b",
                b_b_tr,
                id_expr=@ontology.Expr::Param("b_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_h",
            params=[deact_param("h_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "mk_h2",
                b_h_tr,
                id_expr=@ontology.Expr::Param("h_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "check_h_via_p",
            params=[
              deact_param("p_id", @ontology.ColumnValueType::Text),
              deact_param("h_id", @ontology.ColumnValueType::Text),
            ],
            reverify_caller_in_tx=true,
            caller_policy=Some(pol_p),
            actions=[
              @ontology.bind_action(
                "do_snap_p",
                t_h_snap,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("h_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "check_h_via_b",
            params=[
              deact_param("b_id", @ontology.ColumnValueType::Text),
              deact_param("h_id", @ontology.ColumnValueType::Text),
            ],
            reverify_caller_in_tx=true,
            caller_policy=Some(pol_b),
            actions=[
              @ontology.bind_action(
                "do_snap_b",
                t_h_snap,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("h_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "bump_b",
            params=[deact_param("b_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_bump_b",
                t_b_bump,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("b_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      ),
    ])

    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let eng_cap = @engine.Engine::open(
      (cap_drv : &@driver.DatabaseDriver),
      plan,
      max_retries=8,
    )
    let _ = eng_cap.dispatch(
      "seed",
      input=@engine.DispatchInput::new(
        params=Map([
          ("p_id", @driver.SqlValue::Text("p1")),
          ("h_id", @driver.SqlValue::Text("h1")),
          ("b_id", @driver.SqlValue::Text("b1")),
        ]),
      ),
    )
    let _ = eng_cap.dispatch(
      "add_h",
      input=@engine.DispatchInput::new(
        params=Map([("h_id", @driver.SqlValue::Text("h2"))]),
      ),
    )

    // 5A: Step 1c `caller_policy` locks `c4_5p` -> Mode D backward locks `c4_5b` vs `bump_b` (`c4_5b -> c4_5p`)
    let delay_5a : B06DelayDriver = {
      inner: pg,
      trigger_substr: "CROSS JOIN LATERAL",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let eng_5a = @engine.Engine::new(
      (delay_5a : &@driver.DatabaseDriver),
      plan,
      max_retries=8,
    )
    let eng_plain = @engine.Engine::new(pg, plan, max_retries=8)
    let dl_before_5a = c46_pg_deadlocks(pg)
    let mut e5a_1 : String? = None
    let mut e5a_2 : String? = None
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_5a.dispatch(
            "check_h_via_p",
            input=@engine.DispatchInput::new(
              params=Map([
                ("p_id", @driver.SqlValue::Text("p1")),
                ("h_id", @driver.SqlValue::Text("h1")),
              ]),
              caller_id=Some("u1"),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => e5a_1 = Some(Show::to_string(e))
        }
      })
      group.spawn_bg(async fn() {
        let _ = pg.query("SELECT pg_sleep(0.03)", [])
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_plain.dispatch(
            "bump_b",
            input=@engine.DispatchInput::new(
              params=Map([("b_id", @driver.SqlValue::Text("b1"))]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => e5a_2 = Some(Show::to_string(e))
        }
      })
    })
    let dl_delta_5a = c46_pg_deadlocks(pg) - dl_before_5a
    if e5a_1 is Some(e) {
      fail(
        "DEF-C4-01 5A check_h_via_p failed (deadlocks_delta=\{dl_delta_5a}): \{e}",
      )
    }
    if e5a_2 is Some(e) {
      fail("DEF-C4-01 5A bump_b failed (deadlocks_delta=\{dl_delta_5a}): \{e}")
    }

    // 5B: Two concurrent `check_h_via_b` on same `b1` (Step 1c locks `c4_5b` -> Mode D backward locks `c4_5b`)
    let delay_5b_1 : B06DelayDriver = {
      inner: pg,
      trigger_substr: "CROSS JOIN LATERAL",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let delay_5b_2 : B06DelayDriver = {
      inner: pg,
      trigger_substr: "CROSS JOIN LATERAL",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let eng_5b1 = @engine.Engine::new(
      (delay_5b_1 : &@driver.DatabaseDriver),
      plan,
      max_retries=8,
    )
    let eng_5b2 = @engine.Engine::new(
      (delay_5b_2 : &@driver.DatabaseDriver),
      plan,
      max_retries=8,
    )
    let dl_before_5b = c46_pg_deadlocks(pg)
    let mut e5b_1 : String? = None
    let mut e5b_2 : String? = None
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_5b1.dispatch(
            "check_h_via_b",
            input=@engine.DispatchInput::new(
              params=Map([
                ("b_id", @driver.SqlValue::Text("b1")),
                ("h_id", @driver.SqlValue::Text("h1")),
              ]),
              caller_id=Some("u1"),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => e5b_1 = Some(Show::to_string(e))
        }
      })
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_5b2.dispatch(
            "check_h_via_b",
            input=@engine.DispatchInput::new(
              params=Map([
                ("b_id", @driver.SqlValue::Text("b1")),
                ("h_id", @driver.SqlValue::Text("h2")),
              ]),
              caller_id=Some("u2"),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => e5b_2 = Some(Show::to_string(e))
        }
      })
    })
    let dl_delta_5b = c46_pg_deadlocks(pg) - dl_before_5b
    if e5b_1 is Some(e) {
      fail(
        "DEF-C4-01 5B check_h_via_b#1 failed (deadlocks_delta=\{dl_delta_5b}): \{e}",
      )
    }
    if e5b_2 is Some(e) {
      fail(
        "DEF-C4-01 5B check_h_via_b#2 failed (deadlocks_delta=\{dl_delta_5b}): \{e}",
      )
    }
    assert_eq((dl_delta_5a, dl_delta_5b), (0L, 0L))

    // Verify Step 1c locks `c4_5b` directly with `FOR NO KEY UPDATE` (NOT `FOR SHARE`)
    cap_drv.captured.clear()
    let _ = eng_cap.dispatch(
      "check_h_via_b",
      input=@engine.DispatchInput::new(
        params=Map([
          ("b_id", @driver.SqlValue::Text("b1")),
          ("h_id", @driver.SqlValue::Text("h1")),
        ]),
        caller_id=Some("u3"),
      ),
    )
    let mut saw_b_nokey = false
    for entry in cap_drv.captured {
      if entry.0.contains("CROSS JOIN LATERAL") &&
        entry.0.contains("\"c4_5b\"") &&
        entry.0.contains("FOR NO KEY UPDATE") {
        saw_b_nokey = true
      }
    }
    assert_true(saw_b_nokey)
  })
}

///|
async test "hardening_b06_6: DEF-C4-01 sibling KeyedProjection extra_sources Step 1c upgrade AND TimerDecl host pre-lock -> Mode D backward source inversion yield 0 deadlocks" {
  @driver.with_isolated_pg_db("hard_b06_6", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw

    // --- Part 6A: KeyedProjection sibling `extra_sources` Step 1c lock-upgrade ---
    let (auth_s1, _ent_s1, (s1_k, s1_v)) = @ontology.define_entity(
      C4KpS1::Witness,
      "c4_kps1",
      fn(m) { (m.fact_string("k"), m.registered_int("v1")) },
    )
    let (auth_s2, _ent_s2, (s2_k, s2_v, s2_active)) = @ontology.define_entity(
      C4KpS2::Witness,
      "c4_kps2",
      fn(m) {
        (
          m.fact_string("k"),
          m.registered_int("v2"),
          m.registered_bool("active"),
        )
      },
    )
    let (auth_kh, _ent_kh, (_kh_k, kh_tot)) = @ontology.define_entity(
      C4KpHost::Witness,
      "c4_kphost",
      fn(m) { (m.fact_string("k"), m.derived_int("total")) },
    )
    let b_s1 = auth_s1.export_birth(
      "b_s1",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_s1, s1_k, @ontology.Expr::Param("k")),
        @ontology.birth_set(auth_s1, s1_v, @ontology.Expr::LitInt(1L)),
      ]),
    )
    let b_s2 = auth_s2.export_birth(
      "b_s2",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_s2, s2_k, @ontology.Expr::Param("k")),
        @ontology.birth_set(auth_s2, s2_v, @ontology.Expr::LitInt(2L)),
        @ontology.birth_set(auth_s2, s2_active, @ontology.Expr::LitBool(true)),
      ]),
    )
    // Mode D forced via Refuse branch updating `c4_kps1.v1`, which triggers KP host `c4_kphost`
    // and backward-locks sibling extra_source `c4_kps2` with `FOR NO KEY UPDATE`!
    let t_s1_upd = auth_s1.export_transition(
      "t_s1_upd",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Lt,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Coalesce,
            @ontology.Expr::EntityCol(
              entity="c4_kphost",
              row_id_expr=@ontology.Expr::Param("kh_id"),
              col="total",
            ),
            @ontology.Expr::LitInt(0L),
          ),
          @ontology.Expr::LitInt(0L),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="NEG_TOTAL",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_add(auth_s1, s1_v, @ontology.Expr::Param("delta")),
        ]),
      ),
    )
    let pol_s2 = @ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::EntityCol(
          entity="c4_kps2",
          row_id_expr=@ontology.Expr::Param("s2_id"),
          col="active",
        ),
        @ontology.Expr::LitBool(true),
      ),
    )
    let plan_6a = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "hard_b06_6a",
        entities=[
          auth_s1.build_spec(),
          auth_s2.build_spec(),
          auth_kh.build_spec(
            uniques=[
              @ontology.UniqueConstraint::UniqueCols(
                name="uq_c4_kphost_k",
                cols=ReadOnlyArray::from_array(["k"]),
              ),
            ],
            derived=[
              auth_kh.define_derived(
                kh_tot,
                @ontology.DerivedDef::keyed_projection(
                  source_entity="c4_kps1",
                  key_cols=ReadOnlyArray::from_array(["k"]),
                  value_expr=@ontology.field_expr(s1_v),
                  reducer=Some(
                    @ontology.ProjectionReducer::Sum(@ontology.field_expr(s1_v)),
                  ),
                  extra_sources=ReadOnlyArray::from_array([
                    @ontology.KeyedProjectionSource::new(
                      source_entity="c4_kps2",
                      key_cols=ReadOnlyArray::from_array(["k"]),
                      value_expr=@ontology.field_expr(s2_v),
                      reducer=Some(
                        @ontology.ProjectionReducer::Sum(
                          @ontology.field_expr(s2_v),
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ],
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_kp",
            params=[
              deact_param("s1_id", @ontology.ColumnValueType::Text),
              deact_param("s2_id", @ontology.ColumnValueType::Text),
              deact_param("k", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_s1",
                b_s1,
                id_expr=@ontology.Expr::Param("s1_id"),
              ),
              @ontology.bind_birth_action(
                "mk_s2",
                b_s2,
                id_expr=@ontology.Expr::Param("s2_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_s1",
            params=[
              deact_param("s1_id", @ontology.ColumnValueType::Text),
              deact_param("k", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_s1_extra",
                b_s1,
                id_expr=@ontology.Expr::Param("s1_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "upd_s1_checked",
            params=[
              deact_param("s1_id", @ontology.ColumnValueType::Text),
              deact_param("s2_id", @ontology.ColumnValueType::Text),
              deact_param("kh_id", @ontology.ColumnValueType::Text),
              deact_param("delta", @ontology.ColumnValueType::Int64),
            ],
            reverify_caller_in_tx=true,
            caller_policy=Some(pol_s2),
            actions=[
              @ontology.bind_action(
                "do_upd_s1",
                t_s1_upd,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("s1_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      ),
    ])

    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let eng_6a = @engine.Engine::open(
      (cap_drv : &@driver.DatabaseDriver),
      plan_6a,
      max_retries=8,
    )
    let _ = eng_6a.dispatch(
      "seed_kp",
      input=@engine.DispatchInput::new(
        params=Map([
          ("s1_id", @driver.SqlValue::Text("s1_a")),
          ("s2_id", @driver.SqlValue::Text("s2_a")),
          ("k", @driver.SqlValue::Text("k1")),
        ]),
      ),
    )
    let _ = eng_6a.dispatch(
      "add_s1",
      input=@engine.DispatchInput::new(
        params=Map([
          ("s1_id", @driver.SqlValue::Text("s1_b")),
          ("k", @driver.SqlValue::Text("k1")),
        ]),
      ),
    )

    let kh_rows = eng_6a.read_table("c4_kphost")
    assert_eq(kh_rows.length(), 1)
    let kh_id = match kh_rows[0].get("id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => fail("expected c4_kphost row id")
    }

    let d6a_1 : B06DelayDriver = {
      inner: pg,
      trigger_substr: "CROSS JOIN LATERAL",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let d6a_2 : B06DelayDriver = {
      inner: pg,
      trigger_substr: "CROSS JOIN LATERAL",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let eng_6a1 = @engine.Engine::new(
      (d6a_1 : &@driver.DatabaseDriver),
      plan_6a,
      max_retries=8,
    )
    let eng_6a2 = @engine.Engine::new(
      (d6a_2 : &@driver.DatabaseDriver),
      plan_6a,
      max_retries=8,
    )
    let dl_before_6a = c46_pg_deadlocks(pg)
    let mut e6a_1 : String? = None
    let mut e6a_2 : String? = None
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_6a1.dispatch(
            "upd_s1_checked",
            input=@engine.DispatchInput::new(
              params=Map([
                ("s1_id", @driver.SqlValue::Text("s1_a")),
                ("s2_id", @driver.SqlValue::Text("s2_a")),
                ("kh_id", @driver.SqlValue::Text(kh_id)),
                ("delta", @driver.SqlValue::Int(10L)),
              ]),
              caller_id=Some("u1"),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => e6a_1 = Some(Show::to_string(e))
        }
      })
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_6a2.dispatch(
            "upd_s1_checked",
            input=@engine.DispatchInput::new(
              params=Map([
                ("s1_id", @driver.SqlValue::Text("s1_b")),
                ("s2_id", @driver.SqlValue::Text("s2_a")),
                ("kh_id", @driver.SqlValue::Text(kh_id)),
                ("delta", @driver.SqlValue::Int(20L)),
              ]),
              caller_id=Some("u2"),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => e6a_2 = Some(Show::to_string(e))
        }
      })
    })
    let dl_delta_6a = c46_pg_deadlocks(pg) - dl_before_6a
    if e6a_1 is Some(e) {
      fail(
        "DEF-C4-01 6A upd_s1#1 failed (deadlocks_delta=\{dl_delta_6a}): \{e}",
      )
    }
    if e6a_2 is Some(e) {
      fail(
        "DEF-C4-01 6A upd_s1#2 failed (deadlocks_delta=\{dl_delta_6a}): \{e}",
      )
    }
    cap_drv.captured.clear()
    let _ = eng_6a.dispatch(
      "upd_s1_checked",
      input=@engine.DispatchInput::new(
        params=Map([
          ("s1_id", @driver.SqlValue::Text("s1_a")),
          ("s2_id", @driver.SqlValue::Text("s2_a")),
          ("kh_id", @driver.SqlValue::Text(kh_id)),
          ("delta", @driver.SqlValue::Int(1L)),
        ]),
        caller_id=Some("u3"),
      ),
    )
    let mut saw_s2_nokey = false
    for entry in cap_drv.captured {
      if entry.0.contains("CROSS JOIN LATERAL") &&
        entry.0.contains("\"c4_kps2\"") &&
        entry.0.contains("FOR NO KEY UPDATE") {
        saw_s2_nokey = true
      }
    }

    // --- Part 6B: TimerDecl host pre-lock (`c4_th`) -> Mode D backward Extremum source (`c4_tb`) vs `bump_tb` ---
    let _ = pg.execute("DROP SCHEMA public CASCADE", [])
    let _ = pg.execute("CREATE SCHEMA public", [])
    let (auth_th, ent_th, (th_created, th_due, th_st, th_bmax, th_seen)) = @ontology.define_entity(
      C4TH::Witness,
      "c4_th",
      fn(m) {
        (
          m.fact_int("created_at_ms"),
          m.registered_int("due_at_ms", nullable=true),
          m.state_col("state", states=["armed", "done"], initial_states=[
            "armed",
          ]),
          m.derived_int("b_max", nullable=true),
          m.registered_int("seen_max"),
        )
      },
    )
    let (auth_tb, _ent_tb, (tb_th, tb_val)) = @ontology.define_entity(
      C4TB::Witness,
      "c4_tb",
      fn(m) { (m.fact_ref(ent_th, "th_id"), m.registered_int("val")) },
    )
    let b_th = auth_th.export_birth(
      "b_th",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_th,
          th_created,
          @ontology.Expr::Param("created_at_ms"),
        ),
        @ontology.birth_set(auth_th, th_due, @ontology.Expr::LitNull),
        @ontology.birth_state(auth_th, th_st, "armed"),
        @ontology.birth_set(auth_th, th_seen, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let b_tb = auth_tb.export_birth(
      "b_tb",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_tb, tb_th, @ontology.Expr::Param("th_id")),
        @ontology.birth_set(auth_tb, tb_val, @ontology.Expr::LitInt(10L)),
      ]),
    )
    let t_th_expire = auth_th.export_transition(
      "t_th_expire",
      from_states=Some(["armed"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Lt,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Coalesce,
            @ontology.field_expr(th_bmax),
            @ontology.Expr::LitInt(0L),
          ),
          @ontology.Expr::LitInt(0L),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="NEG_MAX",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_th,
            th_seen,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Coalesce,
              @ontology.field_expr(th_bmax),
              @ontology.Expr::LitInt(0L),
            ),
          ),
          @ontology.patch_state(auth_th, th_st, "done"),
        ]),
      ),
    )
    let t_tb_bump = auth_tb.export_transition(
      "t_tb_bump",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_tb, tb_val, @ontology.Expr::LitInt(5L)),
      ]),
    )
    let plan_6b = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "hard_b06_6b",
        entities=[
          auth_th.build_spec(derived=[
            auth_th.define_derived(
              th_bmax,
              @ontology.DerivedDef::Extremum(
                source_entity="c4_tb",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("th_id"),
                ]),
                kind=@ontology.ExtremumKind::Latest,
                order_col="val",
                value_col="val",
                filter=None,
              ),
            ),
          ]),
          auth_tb.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_tm",
            params=[
              deact_param("th_id", @ontology.ColumnValueType::Text),
              deact_param("tb_id", @ontology.ColumnValueType::Text),
              deact_param("created_at_ms", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_th",
                b_th,
                id_expr=@ontology.Expr::Param("th_id"),
              ),
              @ontology.bind_birth_action(
                "mk_tb",
                b_tb,
                id_expr=@ontology.Expr::Param("tb_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "bump_tb",
            params=[deact_param("tb_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_bump_tb",
                t_tb_bump,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("tb_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_th_exp",
            host=ent_th,
            due_at_col="due_at_ms",
            transition=t_th_expire,
            active_states=["armed"],
            schedule=@ontology.TimerSchedule::DelayFromSource(
              source_ts_col="created_at_ms",
              delay_ms=1000L,
            ),
          ),
        ],
      ),
    ])

    let eng_6b = @engine.Engine::open(pg, plan_6b, max_retries=8)
    let _ = eng_6b.dispatch(
      "seed_tm",
      input=@engine.DispatchInput::new(
        params=Map([
          ("th_id", @driver.SqlValue::Text("th1")),
          ("tb_id", @driver.SqlValue::Text("tb1")),
          ("created_at_ms", @driver.SqlValue::Int(1000L)),
        ]),
        now_ms=1000L,
      ),
    )
    let due = eng_6b.scan_due_timers(timer_name="tm_th_exp", now_ms=5000L)
    assert_eq(due.length(), 1)
    let exp_gen = due[0].timer_gen

    // Trigger sleep right after Step 3 host lock on `"c4_th"` before Mode D locks `"c4_tb"`!
    let delay_6b : B06DelayDriver = {
      inner: pg,
      trigger_substr: "FROM \"c4_th\"",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let eng_tm = @engine.Engine::new(
      (delay_6b : &@driver.DatabaseDriver),
      plan_6b,
      max_retries=8,
    )
    let eng_tb = @engine.Engine::new(pg, plan_6b, max_retries=8)
    let dl_before_6b = c46_pg_deadlocks(pg)
    let mut e6b_1 : String? = None
    let mut e6b_2 : String? = None
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[@engine.TimerFireOutcome, @engine.EngineError] = Ok(
          eng_tm.fire_due_timer(
            timer_name="tm_th_exp",
            host_id="th1",
            expected_gen=exp_gen,
            now_ms=5000L,
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(@engine.TimerFireOutcome::Fired(_)) => ()
          Ok(_) => e6b_1 = Some("unexpected TimerFireOutcome")
          Err(e) => e6b_1 = Some(Show::to_string(e))
        }
      })
      group.spawn_bg(async fn() {
        let _ = pg.query("SELECT pg_sleep(0.03)", [])
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_tb.dispatch(
            "bump_tb",
            input=@engine.DispatchInput::new(
              params=Map([("tb_id", @driver.SqlValue::Text("tb1"))]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => e6b_2 = Some(Show::to_string(e))
        }
      })
    })
    let dl_delta_6b = c46_pg_deadlocks(pg) - dl_before_6b
    if e6b_1 is Some(e) {
      fail(
        "DEF-C4-01 6B fire_due_timer failed (deadlocks_delta=\{dl_delta_6b}): \{e}",
      )
    }
    if e6b_2 is Some(e) {
      fail("DEF-C4-01 6B bump_tb failed (deadlocks_delta=\{dl_delta_6b}): \{e}")
    }
    assert_eq((dl_delta_6a, dl_delta_6b), (0L, 0L))
    assert_true(saw_s2_nokey)
  })
}

///|
priv enum C5IZ {
  Witness
}

///|
priv enum C5IA {
  Witness
}

///|
priv enum C5IB {
  Witness
}

///|
priv enum C5IIAZ {
  Witness
}

///|
priv enum C5IIAA {
  Witness
}

///|
priv enum C5IIAB {
  Witness
}

///|
priv enum C5IIBZ {
  Witness
}

///|
priv enum C5IIBA {
  Witness
}

///|
priv enum C5IIBB {
  Witness
}

///|
priv enum C5IIIZ {
  Witness
}

///|
priv enum C5IIIA {
  Witness
}

///|
priv enum C5IIIQ {
  Witness
}

///|
priv enum C5IIIB {
  Witness
}

///|
priv enum C5IVZ {
  Witness
}

///|
priv enum C5IVA {
  Witness
}

///|
priv enum C5IVQ {
  Witness
}

///|
priv enum C5IVB {
  Witness
}

///|
priv enum C5VZ {
  Witness
}

///|
priv enum C5VA {
  Witness
}

///|
priv enum C5VB {
  Witness
}

///|
async fn c5_assert_cause_ent_pk_scoped_no_seq_scan(
  pg : &@driver.DatabaseDriver,
  captured : Array[(String, Array[@driver.SqlValue])],
  table_name : String,
  expected_pk : String,
) -> Unit {
  let quoted = "\"\{table_name}\""
  let mut matched_opt : (String, Array[@driver.SqlValue])? = None
  for entry in captured {
    let sql = entry.0
    if sql.contains("SELECT ") &&
      (
        sql.contains("FROM \{quoted} WHERE") ||
        sql.contains("FROM \{quoted} ORDER BY")
      ) &&
      sql.contains("FOR NO KEY UPDATE") {
      matched_opt = Some(entry)
    }
  }
  let (sql, params) = match matched_opt {
    Some(pair) => pair
    None =>
      fail(
        "expected Layer 1 Mode D FoldReadLocked SELECT FOR NO KEY UPDATE on \{quoted}, got none",
      )
  }
  if !sql.contains("WHERE \"id\" = ANY($1::text[])") {
    fail(
      "DEF-C5-01 regression: read-only cause_ent \{quoted} was NOT strictly scoped to WHERE \"id\" = ANY($1::text[]): \{sql}",
    )
  }
  assert_eq(params.length(), 1)
  assert_eq(params[0], @driver.SqlValue::Text("{\"\{expected_pk}\"}"))
  let _ = pg.execute("ANALYZE \{quoted}", [])
  let exp_rows = pg.query("EXPLAIN \{sql}", params)
  let mut saw_seq_scan = false
  let mut saw_index_scan = false
  let plan_buf = StringBuilder()
  for r in exp_rows {
    match r.get_at(0) {
      Some(@driver.SqlValue::Text(line)) => {
        plan_buf.write_string(line)
        plan_buf.write_char('\n')
        if line.contains("Seq Scan") {
          saw_seq_scan = true
        }
        if line.contains("Index Scan") ||
          line.contains("Bitmap Index Scan") ||
          line.contains("Index Only Scan") {
          saw_index_scan = true
        }
      }
      _ => ()
    }
  }
  if saw_seq_scan || !saw_index_scan {
    fail(
      "DEF-C5-01 EXPLAIN regression on \{quoted} (saw_seq_scan=\{saw_seq_scan}, saw_index_scan=\{saw_index_scan}):\n\{plan_buf.to_string()}",
    )
  }
}

///|
/// `DEF-C5-01` Scenario (i): 3-table acyclic `A -> Z(Extremum)` + `A -> B`, Layer 1 Mode D
/// reading plain `CauseCol(A, "val")`. Must keep `required_scc_gates == 0`, strict
/// `WHERE "id" = ANY(cause_pks)` (`0 Seq Scan`), and `deadlocks_delta == 0` under concurrent
/// `bump_a(a2)`.
async test "hardening_b06_7_c5_i: 3-table A -> Z(Extremum) + L1 Mode D CauseCol(A, plain) keeps 0 SCC gates, 0 Seq Scan, 0 deadlocks" {
  @driver.with_isolated_pg_db("hard_b06_7_c5i", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_z, ent_z, z_amax) = @ontology.define_entity(
      C5IZ::Witness,
      "c5_i_z",
      fn(m) { m.derived_int("a_max", nullable=true) },
    )
    let (auth_a, ent_a, (a_z, a_val, a_st)) = @ontology.define_entity(
      C5IA::Witness,
      "c5_i_a",
      fn(m) {
        (
          m.fact_ref(ent_z, "z_id"),
          m.registered_int("val"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
        )
      },
    )
    let (auth_b, _ent_b, (b_af, b_copied)) = @ontology.define_entity(
      C5IB::Witness,
      "c5_i_b",
      fn(m) { (m.fact_ref(ent_a, "a_id"), m.registered_int("copied_val")) },
    )
    let b_z = auth_z.export_birth("b_z", body=@ontology.patch_stmt([]))
    let b_a = auth_a.export_birth(
      "b_a",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_z, @ontology.Expr::Param("z_id")),
        @ontology.birth_set(auth_a, a_val, @ontology.Expr::Param("val")),
        @ontology.birth_state(auth_a, a_st, "open"),
      ]),
    )
    let b_a_bulk = auth_a.export_birth(
      "b_a_bulk",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_z, @ontology.Expr::Param("z_id")),
        @ontology.birth_set(auth_a, a_val, @ontology.Expr::LitInt(1L)),
        @ontology.birth_state(auth_a, a_st, "open"),
      ]),
    )
    let b_b = auth_b.export_birth(
      "b_b",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_b, b_af, @ontology.Expr::Param("a_id")),
        @ontology.birth_set(auth_b, b_copied, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_a_close = auth_a.export_transition(
      "t_a_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_a, a_val, @ontology.Expr::LitInt(1L)),
        @ontology.patch_state(auth_a, a_st, "closed"),
      ]),
    )
    let t_a_bump = auth_a.export_transition(
      "t_a_bump",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_a, a_val, @ontology.Expr::LitInt(5L)),
      ]),
    )
    let t_b_copy = auth_b.export_transition(
      "t_b_copy",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Lt,
          @ontology.cause_field_expr(a_val),
          @ontology.Expr::LitInt(0L),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="NEG_VAL",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_b,
            b_copied,
            @ontology.cause_field_expr(a_val),
          ),
        ]),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "hard_b06_7_c5i",
        entities=[
          auth_z.build_spec(derived=[
            auth_z.define_derived(
              z_amax,
              @ontology.DerivedDef::Extremum(
                source_entity="c5_i_a",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("z_id"),
                ]),
                kind=@ontology.ExtremumKind::Latest,
                order_col="val",
                value_col="val",
                filter=None,
              ),
            ),
          ]),
          auth_a.build_spec(),
          auth_b.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_z",
            params=[deact_param("z_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "mk_z",
                b_z,
                id_expr=@ontology.Expr::Param("z_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_ab",
            params=[
              deact_param("z_id", @ontology.ColumnValueType::Text),
              deact_param("a_id", @ontology.ColumnValueType::Text),
              deact_param("b_id", @ontology.ColumnValueType::Text),
              deact_param("val", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_a",
                b_a,
                id_expr=@ontology.Expr::Param("a_id"),
              ),
              @ontology.bind_birth_action(
                "mk_b",
                b_b,
                id_expr=@ontology.Expr::Param("b_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_bulk_a",
            params=[deact_param("z_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "mk_a_bulk",
                b_a_bulk,
                id_expr=@ontology.Expr::ArgField("aid"),
                is_batch=true,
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
            "bump_a",
            params=[deact_param("a_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_bump_a",
                t_a_bump,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("a_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_a_to_b",
            ent_a,
            cause_state="closed",
            t_b_copy,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="a_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])

    // Acyclic 3-table topology MUST have 0 false-positive SCC gates (R-03)
    assert_eq(
      plan.interaction("close_a").unwrap().required_scc_gates.length(),
      0,
    )
    assert_eq(
      plan.interaction("bump_a").unwrap().required_scc_gates.length(),
      0,
    )

    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let eng = @engine.Engine::open(
      (cap_drv : &@driver.DatabaseDriver),
      plan,
      max_retries=1,
    )
    let _ = eng.dispatch(
      "seed_z",
      input=@engine.DispatchInput::new(
        params=Map([("z_id", @driver.SqlValue::Text("z1"))]),
      ),
    )
    for pair in [("a1", "b1", 10L), ("a2", "b2", 20L), ("a3", "b3", 15L)] {
      let _ = eng.dispatch(
        "seed_ab",
        input=@engine.DispatchInput::new(
          params=Map([
            ("z_id", @driver.SqlValue::Text("z1")),
            ("a_id", @driver.SqlValue::Text(pair.0)),
            ("b_id", @driver.SqlValue::Text(pair.1)),
            ("val", @driver.SqlValue::Int(pair.2)),
          ]),
        ),
      )
    }
    let bulk_items : Array[Map[String, @driver.SqlValue]] = []
    for i = 0; i < 2000; i = i + 1 {
      bulk_items.push(Map([("aid", @driver.SqlValue::Text("bg_\{i}"))]))
    }
    let _ = eng.dispatch(
      "seed_bulk_a",
      input=@engine.DispatchInput::new(
        params=Map([("z_id", @driver.SqlValue::Text("z1"))]),
        batch_items=Map([("mk_a_bulk", bulk_items)]),
      ),
    )

    // 1. Concurrency test: close_a(a1) holds c5_i_z(z1) before L1 Mode D, racing bump_a(a2)
    let delay_drv : B06DelayDriver = {
      inner: pg,
      trigger_substr: "UPDATE \"c5_i_z\"",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let eng_close = @engine.Engine::new(
      (delay_drv : &@driver.DatabaseDriver),
      plan,
      max_retries=8,
    )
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
            "bump_a",
            input=@engine.DispatchInput::new(
              params=Map([("a_id", @driver.SqlValue::Text("a2"))]),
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
      fail("DEF-C5-01(i) close_a failed (deadlocks_delta=\{dl_delta}): \{e}")
    }
    if err2 is Some(e) {
      fail("DEF-C5-01(i) bump_a failed (deadlocks_delta=\{dl_delta}): \{e}")
    }
    assert_eq(dl_delta, 0L)
    assert_eq(
      deact_row_int(
        deact_find_row(eng.read_table("c5_i_b"), "b1"),
        "copied_val",
      ),
      11L,
    )
    assert_eq(
      deact_row_int(deact_find_row(eng.read_table("c5_i_z"), "z1"), "a_max"),
      25L,
    )

    // 2. Verify strict cause_pks PK-index scope and 0 Seq Scan on 250+ rows
    cap_drv.captured.clear()
    let _ = eng.dispatch(
      "close_a",
      input=@engine.DispatchInput::new(
        params=Map([("a_id", @driver.SqlValue::Text("a3"))]),
      ),
    )
    c5_assert_cause_ent_pk_scoped_no_seq_scan(
      pg,
      cap_drv.captured,
      "c5_i_a",
      "a3",
    )
    assert_eq(
      deact_row_int(
        deact_find_row(eng.read_table("c5_i_b"), "b3"),
        "copied_val",
      ),
      16L,
    )
  })
}

///|
/// `DEF-C5-01` Scenario (ii-A): 3-table acyclic `A -> Z(Extremum)` + `A -> B`, Layer 1 Mode D
/// via `MatchUpFk(A -> B)` with zero `CauseCol` reads.
async test "hardening_b06_8a_c5_ii_matchupfk: 3-table A -> Z(Extremum) + L1 Mode D MatchUpFk keeps 0 SCC gates, 0 Seq Scan, 0 deadlocks" {
  @driver.with_isolated_pg_db("hard_b06_8a_c5iia", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw

    // --- Part A: MatchUpFk(A -> B) with zero CauseCol/EntityCol reads ---
    let (auth_z, ent_z, z_amax) = @ontology.define_entity(
      C5IIAZ::Witness,
      "c5_iia_z",
      fn(m) { m.derived_int("a_max", nullable=true) },
    )
    let (auth_b, ent_b, b_cnt) = @ontology.define_entity(
      C5IIAB::Witness,
      "c5_iia_b",
      fn(m) { m.registered_int("cnt") },
    )
    let (auth_a, ent_a, (a_z, a_b, a_val, a_st)) = @ontology.define_entity(
      C5IIAA::Witness,
      "c5_iia_a",
      fn(m) {
        (
          m.fact_ref(ent_z, "z_id"),
          m.fact_ref(ent_b, "b_id"),
          m.registered_int("val"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
        )
      },
    )
    let b_z = auth_z.export_birth("b_z", body=@ontology.patch_stmt([]))
    let b_b = auth_b.export_birth(
      "b_b",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_b, b_cnt, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let b_a = auth_a.export_birth(
      "b_a",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_z, @ontology.Expr::Param("z_id")),
        @ontology.birth_set(auth_a, a_b, @ontology.Expr::Param("b_id")),
        @ontology.birth_set(auth_a, a_val, @ontology.Expr::Param("val")),
        @ontology.birth_state(auth_a, a_st, "open"),
      ]),
    )
    let b_a_bulk = auth_a.export_birth(
      "b_a_bulk",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_z, @ontology.Expr::Param("z_id")),
        @ontology.birth_set(auth_a, a_b, @ontology.Expr::Param("b_id")),
        @ontology.birth_set(auth_a, a_val, @ontology.Expr::LitInt(1L)),
        @ontology.birth_state(auth_a, a_st, "open"),
      ]),
    )
    let t_a_close = auth_a.export_transition(
      "t_a_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_a, a_val, @ontology.Expr::LitInt(1L)),
        @ontology.patch_state(auth_a, a_st, "closed"),
      ]),
    )
    let t_a_bump = auth_a.export_transition(
      "t_a_bump",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_a, a_val, @ontology.Expr::LitInt(5L)),
      ]),
    )
    let t_b_inc = auth_b.export_transition(
      "t_b_inc",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Lt,
          @ontology.field_expr(b_cnt),
          @ontology.Expr::LitInt(0L),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="NEG_CNT",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_add(auth_b, b_cnt, @ontology.Expr::LitInt(1L)),
        ]),
      ),
    )
    let plan_a = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "hard_b06_8_c5iia",
        entities=[
          auth_z.build_spec(derived=[
            auth_z.define_derived(
              z_amax,
              @ontology.DerivedDef::Extremum(
                source_entity="c5_iia_a",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("z_id"),
                ]),
                kind=@ontology.ExtremumKind::Latest,
                order_col="val",
                value_col="val",
                filter=None,
              ),
            ),
          ]),
          auth_b.build_spec(),
          auth_a.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_zb",
            params=[
              deact_param("z_id", @ontology.ColumnValueType::Text),
              deact_param("b_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_z",
                b_z,
                id_expr=@ontology.Expr::Param("z_id"),
              ),
              @ontology.bind_birth_action(
                "mk_b",
                b_b,
                id_expr=@ontology.Expr::Param("b_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_a",
            params=[
              deact_param("z_id", @ontology.ColumnValueType::Text),
              deact_param("b_id", @ontology.ColumnValueType::Text),
              deact_param("a_id", @ontology.ColumnValueType::Text),
              deact_param("val", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_a",
                b_a,
                id_expr=@ontology.Expr::Param("a_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_bulk_a",
            params=[
              deact_param("z_id", @ontology.ColumnValueType::Text),
              deact_param("b_id", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_a_bulk",
                b_a_bulk,
                id_expr=@ontology.Expr::ArgField("aid"),
                is_batch=true,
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
            "bump_a",
            params=[deact_param("a_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_bump_a",
                t_a_bump,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("a_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_upfk_a_to_b",
            ent_a,
            cause_state="closed",
            t_b_inc,
            match_spec=@ontology.MatchSpec::MatchUpFk(
              fk_col="b_id",
              parent_ref_col="id",
            ),
          ),
        ],
      ),
    ])

    assert_eq(
      plan_a.interaction("close_a").unwrap().required_scc_gates.length(),
      0,
    )
    assert_eq(
      plan_a.interaction("bump_a").unwrap().required_scc_gates.length(),
      0,
    )

    let cap_a : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let eng_a = @engine.Engine::open(
      (cap_a : &@driver.DatabaseDriver),
      plan_a,
      max_retries=1,
    )
    let _ = eng_a.dispatch(
      "seed_zb",
      input=@engine.DispatchInput::new(
        params=Map([
          ("z_id", @driver.SqlValue::Text("z1")),
          ("b_id", @driver.SqlValue::Text("b1")),
        ]),
      ),
    )
    for pair in [("a1", 10L), ("a2", 20L), ("a3", 15L)] {
      let _ = eng_a.dispatch(
        "seed_a",
        input=@engine.DispatchInput::new(
          params=Map([
            ("z_id", @driver.SqlValue::Text("z1")),
            ("b_id", @driver.SqlValue::Text("b1")),
            ("a_id", @driver.SqlValue::Text(pair.0)),
            ("val", @driver.SqlValue::Int(pair.1)),
          ]),
        ),
      )
    }
    let bulk_a : Array[Map[String, @driver.SqlValue]] = []
    for i = 0; i < 2000; i = i + 1 {
      bulk_a.push(Map([("aid", @driver.SqlValue::Text("bg_\{i}"))]))
    }
    let _ = eng_a.dispatch(
      "seed_bulk_a",
      input=@engine.DispatchInput::new(
        params=Map([
          ("z_id", @driver.SqlValue::Text("z1")),
          ("b_id", @driver.SqlValue::Text("b1")),
        ]),
        batch_items=Map([("mk_a_bulk", bulk_a)]),
      ),
    )

    let delay_a : B06DelayDriver = {
      inner: pg,
      trigger_substr: "UPDATE \"c5_iia_z\"",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let eng_a_close = @engine.Engine::new(
      (delay_a : &@driver.DatabaseDriver),
      plan_a,
      max_retries=8,
    )
    let eng_a_bump = @engine.Engine::new(pg, plan_a, max_retries=8)
    let dl_before_a = c46_pg_deadlocks(pg)
    let mut ea1 : String? = None
    let mut ea2 : String? = None
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_a_close.dispatch(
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
          Err(e) => ea1 = Some(Show::to_string(e))
        }
      })
      group.spawn_bg(async fn() {
        let _ = pg.query("SELECT pg_sleep(0.03)", [])
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_a_bump.dispatch(
            "bump_a",
            input=@engine.DispatchInput::new(
              params=Map([("a_id", @driver.SqlValue::Text("a2"))]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => ea2 = Some(Show::to_string(e))
        }
      })
    })
    let dl_delta_a = c46_pg_deadlocks(pg) - dl_before_a
    if ea1 is Some(e) {
      fail("DEF-C5-01(ii-A MatchUpFk) close_a failed (dl=\{dl_delta_a}): \{e}")
    }
    if ea2 is Some(e) {
      fail("DEF-C5-01(ii-A MatchUpFk) bump_a failed (dl=\{dl_delta_a}): \{e}")
    }
    assert_eq(dl_delta_a, 0L)
    assert_eq(
      deact_row_int(deact_find_row(eng_a.read_table("c5_iia_b"), "b1"), "cnt"),
      1L,
    )
    cap_a.captured.clear()
    let _ = eng_a.dispatch(
      "close_a",
      input=@engine.DispatchInput::new(
        params=Map([("a_id", @driver.SqlValue::Text("a3"))]),
      ),
    )
    c5_assert_cause_ent_pk_scoped_no_seq_scan(
      pg,
      cap_a.captured,
      "c5_iia_a",
      "a3",
    )
  })
}

///|
/// `DEF-C5-01` Scenario (ii-B): 3-table acyclic `A -> Z(Extremum)` + `A -> B`, Layer 1 Mode D
/// via `CauseColOrder(A, "prio")` plain ordering column.
async test "hardening_b06_8b_c5_ii_causecolorder: 3-table A -> Z(Extremum) + L1 Mode D CauseColOrder keeps 0 SCC gates, 0 Seq Scan, 0 deadlocks" {
  @driver.with_isolated_pg_db("hard_b06_8b_c5iib", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_zb, ent_zb, zb_amax) = @ontology.define_entity(
      C5IIBZ::Witness,
      "c5_iib_z",
      fn(m) { m.derived_int("a_max", nullable=true) },
    )
    let (auth_ab, ent_ab, (ab_z, ab_val, ab_prio, ab_st)) = @ontology.define_entity(
      C5IIBA::Witness,
      "c5_iib_a",
      fn(m) {
        (
          m.fact_ref(ent_zb, "z_id"),
          m.registered_int("val"),
          m.registered_int("prio"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
        )
      },
    )
    let (auth_bb, _ent_bb, (bb_a, bb_x)) = @ontology.define_entity(
      C5IIBB::Witness,
      "c5_iib_b",
      fn(m) { (m.fact_ref(ent_ab, "a_id"), m.registered_int("x")) },
    )
    let b_zb = auth_zb.export_birth("b_zb", body=@ontology.patch_stmt([]))
    let b_ab = auth_ab.export_birth(
      "b_ab",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_ab, ab_z, @ontology.Expr::Param("z_id")),
        @ontology.birth_set(auth_ab, ab_val, @ontology.Expr::Param("val")),
        @ontology.birth_set(auth_ab, ab_prio, @ontology.Expr::LitInt(1L)),
        @ontology.birth_state(auth_ab, ab_st, "open"),
      ]),
    )
    let b_ab_bulk = auth_ab.export_birth(
      "b_ab_bulk",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_ab, ab_z, @ontology.Expr::Param("z_id")),
        @ontology.birth_set(auth_ab, ab_val, @ontology.Expr::LitInt(1L)),
        @ontology.birth_set(auth_ab, ab_prio, @ontology.Expr::LitInt(1L)),
        @ontology.birth_state(auth_ab, ab_st, "open"),
      ]),
    )
    let b_bb = auth_bb.export_birth(
      "b_bb",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_bb, bb_a, @ontology.Expr::Param("a_id")),
        @ontology.birth_set(auth_bb, bb_x, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_ab_close = auth_ab.export_transition(
      "t_ab_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_ab, ab_val, @ontology.Expr::LitInt(1L)),
        @ontology.patch_state(auth_ab, ab_st, "closed"),
      ]),
    )
    let t_ab_bump = auth_ab.export_transition(
      "t_ab_bump",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_ab, ab_val, @ontology.Expr::LitInt(5L)),
      ]),
    )
    let t_bb_set1 = auth_bb.export_transition(
      "t_bb_set1",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_bb, bb_x, @ontology.Expr::LitInt(7L)),
      ]),
    )
    let t_bb_set2 = auth_bb.export_transition(
      "t_bb_set2",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_bb, bb_x, @ontology.Expr::LitInt(9L)),
      ]),
    )
    let plan_b = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "hard_b06_8_c5iib",
        entities=[
          auth_zb.build_spec(derived=[
            auth_zb.define_derived(
              zb_amax,
              @ontology.DerivedDef::Extremum(
                source_entity="c5_iib_a",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("z_id"),
                ]),
                kind=@ontology.ExtremumKind::Latest,
                order_col="val",
                value_col="val",
                filter=None,
              ),
            ),
          ]),
          auth_ab.build_spec(),
          auth_bb.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_z",
            params=[deact_param("z_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "mk_z",
                b_zb,
                id_expr=@ontology.Expr::Param("z_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_ab",
            params=[
              deact_param("z_id", @ontology.ColumnValueType::Text),
              deact_param("a_id", @ontology.ColumnValueType::Text),
              deact_param("b_id", @ontology.ColumnValueType::Text),
              deact_param("val", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_a",
                b_ab,
                id_expr=@ontology.Expr::Param("a_id"),
              ),
              @ontology.bind_birth_action(
                "mk_b",
                b_bb,
                id_expr=@ontology.Expr::Param("b_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_bulk_a",
            params=[deact_param("z_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "mk_a_bulk",
                b_ab_bulk,
                id_expr=@ontology.Expr::ArgField("aid"),
                is_batch=true,
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_a",
            params=[deact_param("a_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_close_a",
                t_ab_close,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("a_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "bump_a",
            params=[deact_param("a_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_bump_a",
                t_ab_bump,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("a_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_ord_1",
            ent_ab,
            cause_state="closed",
            t_bb_set1,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="a_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
            order=Some(@ontology.OrderSpec::CauseColOrder(col="prio")),
            binding_ordinal=0,
          ),
          @ontology.bind_transition_on_enter(
            "r_ord_2",
            ent_ab,
            cause_state="closed",
            t_bb_set2,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="a_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
            order=Some(@ontology.OrderSpec::CauseColOrder(col="prio")),
            binding_ordinal=1,
          ),
        ],
      ),
    ])

    assert_eq(
      plan_b.interaction("close_a").unwrap().required_scc_gates.length(),
      0,
    )
    assert_eq(
      plan_b.interaction("bump_a").unwrap().required_scc_gates.length(),
      0,
    )

    let cap_b : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let eng_b = @engine.Engine::open(
      (cap_b : &@driver.DatabaseDriver),
      plan_b,
      max_retries=1,
    )
    let _ = eng_b.dispatch(
      "seed_z",
      input=@engine.DispatchInput::new(
        params=Map([("z_id", @driver.SqlValue::Text("z1"))]),
      ),
    )
    for pair in [("a1", "b1", 10L), ("a2", "b2", 20L), ("a3", "b3", 15L)] {
      let _ = eng_b.dispatch(
        "seed_ab",
        input=@engine.DispatchInput::new(
          params=Map([
            ("z_id", @driver.SqlValue::Text("z1")),
            ("a_id", @driver.SqlValue::Text(pair.0)),
            ("b_id", @driver.SqlValue::Text(pair.1)),
            ("val", @driver.SqlValue::Int(pair.2)),
          ]),
        ),
      )
    }
    let bulk_b : Array[Map[String, @driver.SqlValue]] = []
    for i = 0; i < 2000; i = i + 1 {
      bulk_b.push(Map([("aid", @driver.SqlValue::Text("bg_\{i}"))]))
    }
    let _ = eng_b.dispatch(
      "seed_bulk_a",
      input=@engine.DispatchInput::new(
        params=Map([("z_id", @driver.SqlValue::Text("z1"))]),
        batch_items=Map([("mk_a_bulk", bulk_b)]),
      ),
    )

    let delay_b : B06DelayDriver = {
      inner: pg,
      trigger_substr: "UPDATE \"c5_iib_z\"",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let eng_b_close = @engine.Engine::new(
      (delay_b : &@driver.DatabaseDriver),
      plan_b,
      max_retries=8,
    )
    let eng_b_bump = @engine.Engine::new(pg, plan_b, max_retries=8)
    let dl_before_b = c46_pg_deadlocks(pg)
    let mut eb1 : String? = None
    let mut eb2 : String? = None
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_b_close.dispatch(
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
          Err(e) => eb1 = Some(Show::to_string(e))
        }
      })
      group.spawn_bg(async fn() {
        let _ = pg.query("SELECT pg_sleep(0.03)", [])
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_b_bump.dispatch(
            "bump_a",
            input=@engine.DispatchInput::new(
              params=Map([("a_id", @driver.SqlValue::Text("a2"))]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => eb2 = Some(Show::to_string(e))
        }
      })
    })
    let dl_delta_b = c46_pg_deadlocks(pg) - dl_before_b
    if eb1 is Some(e) {
      fail(
        "DEF-C5-01(ii-B CauseColOrder) close_a failed (dl=\{dl_delta_b}): \{e}",
      )
    }
    if eb2 is Some(e) {
      fail(
        "DEF-C5-01(ii-B CauseColOrder) bump_a failed (dl=\{dl_delta_b}): \{e}",
      )
    }
    assert_eq(dl_delta_b, 0L)
    assert_eq(
      deact_row_int(deact_find_row(eng_b.read_table("c5_iib_b"), "b1"), "x"),
      9L,
    )
    cap_b.captured.clear()
    let _ = eng_b.dispatch(
      "close_a",
      input=@engine.DispatchInput::new(
        params=Map([("a_id", @driver.SqlValue::Text("a3"))]),
      ),
    )
    c5_assert_cause_ent_pk_scoped_no_seq_scan(
      pg,
      cap_b.captured,
      "c5_iib_a",
      "a3",
    )
  })
}

///|
/// `DEF-C5-01` Scenario (iii): 4-table acyclic `Q -> A(Extremum)` + `A -> Z(GroupAggregate)`
/// + `A -> B`, Layer 1 Mode D reading plain `CauseCol(A, "val")` (unrelated to `A.q_max`).
/// Must keep `required_scc_gates == 0`, strict `cause_pks` (`0 Seq Scan`), and
/// `deadlocks_delta == 0`.
async test "hardening_b06_9_c5_iii: 4-table Q -> A(Extremum) + A -> Z(GroupAgg) + L1 Mode D CauseCol(A, plain) keeps 0 SCC gates, 0 Seq Scan, 0 deadlocks" {
  @driver.with_isolated_pg_db("hard_b06_9_c5iii", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_z, ent_z, z_asum) = @ontology.define_entity(
      C5IIIZ::Witness,
      "c5_iii_z",
      fn(m) { m.derived_int("a_sum") },
    )
    let (auth_a, ent_a, (a_z, a_val, a_st, a_qmax)) = @ontology.define_entity(
      C5IIIA::Witness,
      "c5_iii_a",
      fn(m) {
        (
          m.fact_ref(ent_z, "z_id"),
          m.registered_int("val"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.derived_int("q_max", nullable=true),
        )
      },
    )
    let (auth_q, _ent_q, (q_a, q_val)) = @ontology.define_entity(
      C5IIIQ::Witness,
      "c5_iii_q",
      fn(m) { (m.fact_ref(ent_a, "a_id"), m.registered_int("qval")) },
    )
    let (auth_b, _ent_b, (b_af, b_copied)) = @ontology.define_entity(
      C5IIIB::Witness,
      "c5_iii_b",
      fn(m) { (m.fact_ref(ent_a, "a_id"), m.registered_int("copied_val")) },
    )
    let b_z = auth_z.export_birth("b_z", body=@ontology.patch_stmt([]))
    let b_a = auth_a.export_birth(
      "b_a",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_z, @ontology.Expr::Param("z_id")),
        @ontology.birth_set(auth_a, a_val, @ontology.Expr::Param("val")),
        @ontology.birth_state(auth_a, a_st, "open"),
      ]),
    )
    let b_a_bulk = auth_a.export_birth(
      "b_a_bulk",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_z, @ontology.Expr::Param("z_id")),
        @ontology.birth_set(auth_a, a_val, @ontology.Expr::LitInt(1L)),
        @ontology.birth_state(auth_a, a_st, "open"),
      ]),
    )
    let b_q = auth_q.export_birth(
      "b_q",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_q, q_a, @ontology.Expr::Param("a_id")),
        @ontology.birth_set(auth_q, q_val, @ontology.Expr::Param("qval")),
      ]),
    )
    let b_b = auth_b.export_birth(
      "b_b",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_b, b_af, @ontology.Expr::Param("a_id")),
        @ontology.birth_set(auth_b, b_copied, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_a_close = auth_a.export_transition(
      "t_a_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_a, a_val, @ontology.Expr::LitInt(1L)),
        @ontology.patch_state(auth_a, a_st, "closed"),
      ]),
    )
    let t_a_bump = auth_a.export_transition(
      "t_a_bump",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_a, a_val, @ontology.Expr::LitInt(5L)),
      ]),
    )
    let t_b_copy = auth_b.export_transition(
      "t_b_copy",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Lt,
          @ontology.cause_field_expr(a_val),
          @ontology.Expr::LitInt(0L),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="NEG_VAL",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_b,
            b_copied,
            @ontology.cause_field_expr(a_val),
          ),
        ]),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "hard_b06_9_c5iii",
        entities=[
          auth_z.build_spec(derived=[
            auth_z.define_derived(
              z_asum,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="c5_iii_a",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("z_id"),
                ]),
                agg=@ontology.AggOp::Sum(@ontology.field_expr(a_val)),
                filter=None,
              ),
            ),
          ]),
          auth_a.build_spec(derived=[
            auth_a.define_derived(
              a_qmax,
              @ontology.DerivedDef::Extremum(
                source_entity="c5_iii_q",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("a_id"),
                ]),
                kind=@ontology.ExtremumKind::Latest,
                order_col="qval",
                value_col="qval",
                filter=None,
              ),
            ),
          ]),
          auth_q.build_spec(),
          auth_b.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_z",
            params=[deact_param("z_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "mk_z",
                b_z,
                id_expr=@ontology.Expr::Param("z_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_aqb",
            params=[
              deact_param("z_id", @ontology.ColumnValueType::Text),
              deact_param("a_id", @ontology.ColumnValueType::Text),
              deact_param("q_id", @ontology.ColumnValueType::Text),
              deact_param("b_id", @ontology.ColumnValueType::Text),
              deact_param("val", @ontology.ColumnValueType::Int64),
              deact_param("qval", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_a",
                b_a,
                id_expr=@ontology.Expr::Param("a_id"),
              ),
              @ontology.bind_birth_action(
                "mk_q",
                b_q,
                id_expr=@ontology.Expr::Param("q_id"),
              ),
              @ontology.bind_birth_action(
                "mk_b",
                b_b,
                id_expr=@ontology.Expr::Param("b_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_bulk_a",
            params=[deact_param("z_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "mk_a_bulk",
                b_a_bulk,
                id_expr=@ontology.Expr::ArgField("aid"),
                is_batch=true,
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
            "bump_a",
            params=[deact_param("a_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_bump_a",
                t_a_bump,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("a_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_a_to_b",
            ent_a,
            cause_state="closed",
            t_b_copy,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="a_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])

    assert_eq(
      plan.interaction("close_a").unwrap().required_scc_gates.length(),
      0,
    )
    assert_eq(
      plan.interaction("bump_a").unwrap().required_scc_gates.length(),
      0,
    )

    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let eng = @engine.Engine::open(
      (cap_drv : &@driver.DatabaseDriver),
      plan,
      max_retries=1,
    )
    let _ = eng.dispatch(
      "seed_z",
      input=@engine.DispatchInput::new(
        params=Map([("z_id", @driver.SqlValue::Text("z1"))]),
      ),
    )
    for
      row in [
        ("a1", "q1", "b1", 10L, 100L),
        ("a2", "q2", "b2", 20L, 200L),
        ("a3", "q3", "b3", 15L, 150L),
      ] {
      let _ = eng.dispatch(
        "seed_aqb",
        input=@engine.DispatchInput::new(
          params=Map([
            ("z_id", @driver.SqlValue::Text("z1")),
            ("a_id", @driver.SqlValue::Text(row.0)),
            ("q_id", @driver.SqlValue::Text(row.1)),
            ("b_id", @driver.SqlValue::Text(row.2)),
            ("val", @driver.SqlValue::Int(row.3)),
            ("qval", @driver.SqlValue::Int(row.4)),
          ]),
        ),
      )
    }
    let bulk_items : Array[Map[String, @driver.SqlValue]] = []
    for i = 0; i < 2000; i = i + 1 {
      bulk_items.push(Map([("aid", @driver.SqlValue::Text("bg_\{i}"))]))
    }
    let _ = eng.dispatch(
      "seed_bulk_a",
      input=@engine.DispatchInput::new(
        params=Map([("z_id", @driver.SqlValue::Text("z1"))]),
        batch_items=Map([("mk_a_bulk", bulk_items)]),
      ),
    )

    let delay_drv : B06DelayDriver = {
      inner: pg,
      trigger_substr: "UPDATE \"c5_iii_z\"",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let eng_close = @engine.Engine::new(
      (delay_drv : &@driver.DatabaseDriver),
      plan,
      max_retries=8,
    )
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
            "bump_a",
            input=@engine.DispatchInput::new(
              params=Map([("a_id", @driver.SqlValue::Text("a2"))]),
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
      fail("DEF-C5-01(iii) close_a failed (deadlocks_delta=\{dl_delta}): \{e}")
    }
    if err2 is Some(e) {
      fail("DEF-C5-01(iii) bump_a failed (deadlocks_delta=\{dl_delta}): \{e}")
    }
    assert_eq(dl_delta, 0L)
    assert_eq(
      deact_row_int(
        deact_find_row(eng.read_table("c5_iii_b"), "b1"),
        "copied_val",
      ),
      11L,
    )

    cap_drv.captured.clear()
    let _ = eng.dispatch(
      "close_a",
      input=@engine.DispatchInput::new(
        params=Map([("a_id", @driver.SqlValue::Text("a3"))]),
      ),
    )
    c5_assert_cause_ent_pk_scoped_no_seq_scan(
      pg,
      cap_drv.captured,
      "c5_iii_a",
      "a3",
    )
  })
}

///|
/// `DEF-C5-01` Scenario (iv): 4-table derived read `Q -> A(Extremum)` + `Q -> Z(GroupAggregate)`
/// + `A -> Z(GroupAggregate)` + `A -> B`, Layer 1 Mode D reading derived `CauseCol(A, "q_max")`.
/// `Q ∈ F_1` produces shared `{Q, Z}` SCC gate while `A` stays strictly `cause_pks`-scoped
/// (`0 Seq Scan`), so BOTH concurrent `bump_q` AND concurrent `bump_a(a2)` yield
/// `deadlocks_delta == 0`.
async test "hardening_b06_10_c5_iv: 4-table derived CauseCol(A, q_max) shares {Q,Z} SCC gate, keeps A cause_pks-scoped, and yields 0 deadlocks vs bump_q and bump_a" {
  @driver.with_isolated_pg_db("hard_b06_10_c5iv", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_z, ent_z, (z_asum, z_qsum)) = @ontology.define_entity(
      C5IVZ::Witness,
      "c5_iv_z",
      fn(m) { (m.derived_int("a_sum"), m.derived_int("q_sum")) },
    )
    let (auth_a, ent_a, (a_z, a_val, a_st, a_qmax)) = @ontology.define_entity(
      C5IVA::Witness,
      "c5_iv_a",
      fn(m) {
        (
          m.fact_ref(ent_z, "z_id"),
          m.registered_int("val"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
          m.derived_int("q_max", nullable=true),
        )
      },
    )
    let (auth_q, _ent_q, (q_a, q_z, q_val)) = @ontology.define_entity(
      C5IVQ::Witness,
      "c5_iv_q",
      fn(m) {
        (
          m.fact_ref(ent_a, "a_id"),
          m.fact_ref(ent_z, "z_id"),
          m.registered_int("qval"),
        )
      },
    )
    let (auth_b, _ent_b, (b_af, b_copied)) = @ontology.define_entity(
      C5IVB::Witness,
      "c5_iv_b",
      fn(m) { (m.fact_ref(ent_a, "a_id"), m.registered_int("copied_max")) },
    )
    let b_z = auth_z.export_birth("b_z", body=@ontology.patch_stmt([]))
    let b_a = auth_a.export_birth(
      "b_a",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_z, @ontology.Expr::Param("z_id")),
        @ontology.birth_set(auth_a, a_val, @ontology.Expr::Param("val")),
        @ontology.birth_state(auth_a, a_st, "open"),
      ]),
    )
    let b_a_bulk = auth_a.export_birth(
      "b_a_bulk",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_z, @ontology.Expr::Param("z_id")),
        @ontology.birth_set(auth_a, a_val, @ontology.Expr::LitInt(1L)),
        @ontology.birth_state(auth_a, a_st, "open"),
      ]),
    )
    let b_q = auth_q.export_birth(
      "b_q",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_q, q_a, @ontology.Expr::Param("a_id")),
        @ontology.birth_set(auth_q, q_z, @ontology.Expr::Param("z_id")),
        @ontology.birth_set(auth_q, q_val, @ontology.Expr::Param("qval")),
      ]),
    )
    let b_b = auth_b.export_birth(
      "b_b",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_b, b_af, @ontology.Expr::Param("a_id")),
        @ontology.birth_set(auth_b, b_copied, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_a_close = auth_a.export_transition(
      "t_a_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_a, a_val, @ontology.Expr::LitInt(1L)),
        @ontology.patch_state(auth_a, a_st, "closed"),
      ]),
    )
    let t_a_bump = auth_a.export_transition(
      "t_a_bump",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_a, a_val, @ontology.Expr::LitInt(5L)),
      ]),
    )
    let t_q_bump = auth_q.export_transition(
      "t_q_bump",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_q, q_val, @ontology.Expr::LitInt(3L)),
      ]),
    )
    let t_b_copy_max = auth_b.export_transition(
      "t_b_copy_max",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Lt,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Coalesce,
            @ontology.cause_field_expr(a_qmax),
            @ontology.Expr::LitInt(0L),
          ),
          @ontology.Expr::LitInt(0L),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="NEG_MAX",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_b,
            b_copied,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Coalesce,
              @ontology.cause_field_expr(a_qmax),
              @ontology.Expr::LitInt(0L),
            ),
          ),
        ]),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "hard_b06_10_c5iv",
        entities=[
          auth_z.build_spec(derived=[
            auth_z.define_derived(
              z_asum,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="c5_iv_a",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("z_id"),
                ]),
                agg=@ontology.AggOp::Sum(@ontology.field_expr(a_val)),
                filter=None,
              ),
            ),
            auth_z.define_derived(
              z_qsum,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="c5_iv_q",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("z_id"),
                ]),
                agg=@ontology.AggOp::Sum(@ontology.field_expr(q_val)),
                filter=None,
              ),
            ),
          ]),
          auth_a.build_spec(derived=[
            auth_a.define_derived(
              a_qmax,
              @ontology.DerivedDef::Extremum(
                source_entity="c5_iv_q",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("a_id"),
                ]),
                kind=@ontology.ExtremumKind::Latest,
                order_col="qval",
                value_col="qval",
                filter=None,
              ),
            ),
          ]),
          auth_q.build_spec(),
          auth_b.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_z",
            params=[deact_param("z_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "mk_z",
                b_z,
                id_expr=@ontology.Expr::Param("z_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_aqb",
            params=[
              deact_param("z_id", @ontology.ColumnValueType::Text),
              deact_param("a_id", @ontology.ColumnValueType::Text),
              deact_param("q_id", @ontology.ColumnValueType::Text),
              deact_param("b_id", @ontology.ColumnValueType::Text),
              deact_param("val", @ontology.ColumnValueType::Int64),
              deact_param("qval", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_a",
                b_a,
                id_expr=@ontology.Expr::Param("a_id"),
              ),
              @ontology.bind_birth_action(
                "mk_q",
                b_q,
                id_expr=@ontology.Expr::Param("q_id"),
              ),
              @ontology.bind_birth_action(
                "mk_b",
                b_b,
                id_expr=@ontology.Expr::Param("b_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_bulk_a",
            params=[deact_param("z_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "mk_a_bulk",
                b_a_bulk,
                id_expr=@ontology.Expr::ArgField("aid"),
                is_batch=true,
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
            "bump_a",
            params=[deact_param("a_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_bump_a",
                t_a_bump,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("a_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "bump_q",
            params=[deact_param("q_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_bump_q",
                t_q_bump,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("q_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_a_to_b_max",
            ent_a,
            cause_state="closed",
            t_b_copy_max,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="a_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])

    // Q ∈ F_1 + Z ∈ F_0 + Q -> Z forms a genuine {Q, Z} SCC gate shared by close_a & bump_q!
    let close_gates = plan.interaction("close_a").unwrap().required_scc_gates
    let bump_q_gates = plan.interaction("bump_q").unwrap().required_scc_gates
    assert_true(close_gates.length() > 0)
    assert_true(bump_q_gates.length() > 0)
    let mut shared_qz = false
    for g1 in close_gates {
      for g2 in bump_q_gates {
        if g1 == g2 {
          shared_qz = true
        }
      }
    }
    assert_true(shared_qz)

    let cap_drv : DeactLiveCaptureDriver = {
      inner: pg,
      captured: [],
      tx_map: Map([]),
    }
    let eng = @engine.Engine::open(
      (cap_drv : &@driver.DatabaseDriver),
      plan,
      max_retries=1,
    )
    let _ = eng.dispatch(
      "seed_z",
      input=@engine.DispatchInput::new(
        params=Map([("z_id", @driver.SqlValue::Text("z1"))]),
      ),
    )
    for
      row in [
        ("a1", "q1", "b1", 10L, 100L),
        ("a2", "q2", "b2", 20L, 200L),
        ("a3", "q3", "b3", 15L, 150L),
        ("a4", "q4", "b4", 12L, 120L),
      ] {
      let _ = eng.dispatch(
        "seed_aqb",
        input=@engine.DispatchInput::new(
          params=Map([
            ("z_id", @driver.SqlValue::Text("z1")),
            ("a_id", @driver.SqlValue::Text(row.0)),
            ("q_id", @driver.SqlValue::Text(row.1)),
            ("b_id", @driver.SqlValue::Text(row.2)),
            ("val", @driver.SqlValue::Int(row.3)),
            ("qval", @driver.SqlValue::Int(row.4)),
          ]),
        ),
      )
    }
    let bulk_items : Array[Map[String, @driver.SqlValue]] = []
    for i = 0; i < 2000; i = i + 1 {
      bulk_items.push(Map([("aid", @driver.SqlValue::Text("bg_\{i}"))]))
    }
    let _ = eng.dispatch(
      "seed_bulk_a",
      input=@engine.DispatchInput::new(
        params=Map([("z_id", @driver.SqlValue::Text("z1"))]),
        batch_items=Map([("mk_a_bulk", bulk_items)]),
      ),
    )

    // 1. Concurrent close_a(a1) vs bump_q(q1) (protected by shared {Q, Z} SCC gate)
    let delay_q : B06DelayDriver = {
      inner: pg,
      trigger_substr: "UPDATE \"c5_iv_z\"",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let eng_close_q = @engine.Engine::new(
      (delay_q : &@driver.DatabaseDriver),
      plan,
      max_retries=8,
    )
    let eng_bump_q = @engine.Engine::new(pg, plan, max_retries=8)
    let dl_before_q = c46_pg_deadlocks(pg)
    let mut eq1 : String? = None
    let mut eq2 : String? = None
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_close_q.dispatch(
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
          Err(e) => eq1 = Some(Show::to_string(e))
        }
      })
      group.spawn_bg(async fn() {
        let _ = pg.query("SELECT pg_sleep(0.03)", [])
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_bump_q.dispatch(
            "bump_q",
            input=@engine.DispatchInput::new(
              params=Map([("q_id", @driver.SqlValue::Text("q1"))]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => eq2 = Some(Show::to_string(e))
        }
      })
    })
    let dl_delta_q = c46_pg_deadlocks(pg) - dl_before_q
    if eq1 is Some(e) {
      fail("DEF-C5-01(iv) close_a vs bump_q failed (dl=\{dl_delta_q}): \{e}")
    }
    if eq2 is Some(e) {
      fail("DEF-C5-01(iv) bump_q failed (dl=\{dl_delta_q}): \{e}")
    }
    assert_eq(dl_delta_q, 0L)

    // 2. Concurrent close_a(a4) vs bump_a(a2): A stays strictly cause_pks-scoped -> 0 deadlocks!
    let delay_a : B06DelayDriver = {
      inner: pg,
      trigger_substr: "UPDATE \"c5_iv_z\"",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let eng_close_a = @engine.Engine::new(
      (delay_a : &@driver.DatabaseDriver),
      plan,
      max_retries=8,
    )
    let eng_bump_a = @engine.Engine::new(pg, plan, max_retries=8)
    let dl_before_a = c46_pg_deadlocks(pg)
    let mut ea1 : String? = None
    let mut ea2 : String? = None
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_close_a.dispatch(
            "close_a",
            input=@engine.DispatchInput::new(
              params=Map([("a_id", @driver.SqlValue::Text("a4"))]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => ea1 = Some(Show::to_string(e))
        }
      })
      group.spawn_bg(async fn() {
        let _ = pg.query("SELECT pg_sleep(0.03)", [])
        let r : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
          eng_bump_a.dispatch(
            "bump_a",
            input=@engine.DispatchInput::new(
              params=Map([("a_id", @driver.SqlValue::Text("a2"))]),
            ),
          ),
        ) catch {
          e => Err(e)
        }
        match r {
          Ok(_) => ()
          Err(e) => ea2 = Some(Show::to_string(e))
        }
      })
    })
    let dl_delta_a = c46_pg_deadlocks(pg) - dl_before_a
    if ea1 is Some(e) {
      fail("DEF-C5-01(iv) close_a vs bump_a failed (dl=\{dl_delta_a}): \{e}")
    }
    if ea2 is Some(e) {
      fail("DEF-C5-01(iv) bump_a failed (dl=\{dl_delta_a}): \{e}")
    }
    assert_eq(dl_delta_a, 0L)

    // 3. Verify c5_iv_a remains strictly cause_pks-scoped (0 Seq Scan) while reading q_max!
    cap_drv.captured.clear()
    let _ = eng.dispatch(
      "close_a",
      input=@engine.DispatchInput::new(
        params=Map([("a_id", @driver.SqlValue::Text("a3"))]),
      ),
    )
    c5_assert_cause_ent_pk_scoped_no_seq_scan(
      pg,
      cap_drv.captured,
      "c5_iv_a",
      "a3",
    )
    assert_eq(
      deact_row_int(
        deact_find_row(eng.read_table("c5_iv_b"), "b3"),
        "copied_max",
      ),
      150L,
    )
  })
}

///|
/// `DEF-C5-01` Scenario (v): 3-table `A -> Z(Extremum)` + `A -> B`, Layer 1 Mode D reading
/// arbitrary row via `EntityCol(A, Param("other_a"), "val")`. `A ∈ F_1` MUST produce a shared
/// `{A, Z}` SCC gate and concurrent `bump_a(a2)` yields `deadlocks_delta == 0`.
async test "hardening_b06_11_c5_v: 3-table A -> Z(Extremum) + L1 Mode D EntityCol(A, other_a) shares {A,Z} SCC gate and yields 0 deadlocks" {
  @driver.with_isolated_pg_db("hard_b06_11_c5v", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_z, ent_z, z_amax) = @ontology.define_entity(
      C5VZ::Witness,
      "c5_v_z",
      fn(m) { m.derived_int("a_max", nullable=true) },
    )
    let (auth_a, ent_a, (a_z, a_val, a_st)) = @ontology.define_entity(
      C5VA::Witness,
      "c5_v_a",
      fn(m) {
        (
          m.fact_ref(ent_z, "z_id"),
          m.registered_int("val"),
          m.state_col("state", states=["open", "closed"], initial_states=[
            "open",
          ]),
        )
      },
    )
    let (auth_b, _ent_b, (b_af, b_other)) = @ontology.define_entity(
      C5VB::Witness,
      "c5_v_b",
      fn(m) { (m.fact_ref(ent_a, "a_id"), m.registered_int("other_val")) },
    )
    let b_z = auth_z.export_birth("b_z", body=@ontology.patch_stmt([]))
    let b_a = auth_a.export_birth(
      "b_a",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_z, @ontology.Expr::Param("z_id")),
        @ontology.birth_set(auth_a, a_val, @ontology.Expr::Param("val")),
        @ontology.birth_state(auth_a, a_st, "open"),
      ]),
    )
    let b_b = auth_b.export_birth(
      "b_b",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_b, b_af, @ontology.Expr::Param("a_id")),
        @ontology.birth_set(auth_b, b_other, @ontology.Expr::LitInt(0L)),
      ]),
    )
    let t_a_close = auth_a.export_transition(
      "t_a_close",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_a, a_val, @ontology.Expr::LitInt(1L)),
        @ontology.patch_state(auth_a, a_st, "closed"),
      ]),
    )
    let t_a_bump = auth_a.export_transition(
      "t_a_bump",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_a, a_val, @ontology.Expr::LitInt(5L)),
      ]),
    )
    let other_a_val = @ontology.Expr::EntityCol(
      entity="c5_v_a",
      row_id_expr=@ontology.Expr::Param("other_a"),
      col="val",
    )
    let t_b_copy_other = auth_b.export_transition(
      "t_b_copy_other",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Lt,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Coalesce,
            other_a_val,
            @ontology.Expr::LitInt(0L),
          ),
          @ontology.Expr::LitInt(0L),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="NEG_OTHER",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_b,
            b_other,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Coalesce,
              other_a_val,
              @ontology.Expr::LitInt(0L),
            ),
          ),
        ]),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "hard_b06_11_c5v",
        entities=[
          auth_z.build_spec(derived=[
            auth_z.define_derived(
              z_amax,
              @ontology.DerivedDef::Extremum(
                source_entity="c5_v_a",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("z_id"),
                ]),
                kind=@ontology.ExtremumKind::Latest,
                order_col="val",
                value_col="val",
                filter=None,
              ),
            ),
          ]),
          auth_a.build_spec(),
          auth_b.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_z",
            params=[deact_param("z_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "mk_z",
                b_z,
                id_expr=@ontology.Expr::Param("z_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "seed_ab",
            params=[
              deact_param("z_id", @ontology.ColumnValueType::Text),
              deact_param("a_id", @ontology.ColumnValueType::Text),
              deact_param("b_id", @ontology.ColumnValueType::Text),
              deact_param("val", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "mk_a",
                b_a,
                id_expr=@ontology.Expr::Param("a_id"),
              ),
              @ontology.bind_birth_action(
                "mk_b",
                b_b,
                id_expr=@ontology.Expr::Param("b_id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_a",
            params=[
              deact_param("a_id", @ontology.ColumnValueType::Text),
              deact_param("other_a", @ontology.ColumnValueType::Text),
            ],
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
            "bump_a",
            params=[deact_param("a_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_bump_a",
                t_a_bump,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("a_id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_a_to_b_other",
            ent_a,
            cause_state="closed",
            t_b_copy_other,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="a_id",
              scalar=@ontology.ScalarRef::CausePkScalar,
              extra_filter=None,
            ),
          ),
        ],
      ),
    ])

    // EntityCol(A, Param("other_a")) puts A ∈ F_1 -> genuine {A, Z} SCC gate!
    let close_gates = plan.interaction("close_a").unwrap().required_scc_gates
    let bump_gates = plan.interaction("bump_a").unwrap().required_scc_gates
    assert_true(close_gates.length() > 0)
    assert_true(bump_gates.length() > 0)
    let mut shared_az = false
    for g1 in close_gates {
      for g2 in bump_gates {
        if g1 == g2 {
          shared_az = true
        }
      }
    }
    assert_true(shared_az)

    let eng = @engine.Engine::open(pg, plan, max_retries=1)
    let _ = eng.dispatch(
      "seed_z",
      input=@engine.DispatchInput::new(
        params=Map([("z_id", @driver.SqlValue::Text("z1"))]),
      ),
    )
    for pair in [("a1", "b1", 10L), ("a2", "b2", 20L)] {
      let _ = eng.dispatch(
        "seed_ab",
        input=@engine.DispatchInput::new(
          params=Map([
            ("z_id", @driver.SqlValue::Text("z1")),
            ("a_id", @driver.SqlValue::Text(pair.0)),
            ("b_id", @driver.SqlValue::Text(pair.1)),
            ("val", @driver.SqlValue::Int(pair.2)),
          ]),
        ),
      )
    }

    let delay_drv : B06DelayDriver = {
      inner: pg,
      trigger_substr: "UPDATE \"c5_v_z\"",
      sleep_sec: "0.14",
      tx_fired: Map([]),
    }
    let eng_close = @engine.Engine::new(
      (delay_drv : &@driver.DatabaseDriver),
      plan,
      max_retries=8,
    )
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
              params=Map([
                ("a_id", @driver.SqlValue::Text("a1")),
                ("other_a", @driver.SqlValue::Text("a2")),
              ]),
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
            "bump_a",
            input=@engine.DispatchInput::new(
              params=Map([("a_id", @driver.SqlValue::Text("a2"))]),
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
      fail("DEF-C5-01(v) close_a failed (deadlocks_delta=\{dl_delta}): \{e}")
    }
    if err2 is Some(e) {
      fail("DEF-C5-01(v) bump_a failed (deadlocks_delta=\{dl_delta}): \{e}")
    }
    assert_eq(dl_delta, 0L)
    let b1_other = deact_row_int(
      deact_find_row(eng.read_table("c5_v_b"), "b1"),
      "other_val",
    )
    assert_true(b1_other == 20L || b1_other == 25L)
  })
}
