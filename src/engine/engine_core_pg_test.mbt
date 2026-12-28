///|
enum CoreItem {
  Witness
}

///|
enum CoreParent {
  Witness
}

///|
enum CoreChild {
  Witness
}

///|
enum CoreMix {
  Witness
}

///|
enum CoreWarP {
  Witness
}

///|
enum CoreWarN {
  Witness
}

///|
enum CoreEmp {
  Witness
}

///|
/// Wrapper driver that injects `n` initial `40P01` deadlock errors on first commit
/// before delegating to the real PostgreSQL driver, testing bounded `40P01` retry.
priv struct DeadlockInjectingDriver {
  inner : &@driver.DatabaseDriver
  remaining_injections : Ref[Int32]
}

///|
impl @driver.DatabaseDriver for DeadlockInjectingDriver with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.DatabaseDriver for DeadlockInjectingDriver with fn capabilities(
  self,
) {
  self.inner.capabilities()
}

///|
impl @driver.DatabaseDriver for DeadlockInjectingDriver with fn query(
  self,
  sql,
  params,
) {
  self.inner.query(sql, params)
}

///|
impl @driver.DatabaseDriver for DeadlockInjectingDriver with fn execute(
  self,
  sql,
  params,
) {
  self.inner.execute(sql, params)
}

///|
impl @driver.DatabaseDriver for DeadlockInjectingDriver with fn begin_transaction(
  self,
  iso,
) {
  self.inner.begin_transaction(iso)
}

///|
impl @driver.DatabaseDriver for DeadlockInjectingDriver with fn commit(self, tx) {
  if self.remaining_injections.val > 0 {
    self.remaining_injections.val = self.remaining_injections.val - 1
    self.inner.rollback(tx) catch {
      _ => ()
    }
    raise @driver.DriverError::RetryableConflict(
      sqlstate=Some("40P01"),
      message="injected deadlock_detected",
    )
  }
  self.inner.commit(tx)
}

///|
impl @driver.DatabaseDriver for DeadlockInjectingDriver with fn rollback(
  self,
  tx,
) {
  self.inner.rollback(tx)
}

///|
impl @driver.DatabaseDriver for DeadlockInjectingDriver with fn close(self) {
  self.inner.close()
}

///|
async fn core_reset_schema(pg : &@driver.DatabaseDriver) -> Unit {
  let _ = pg.execute("DROP SCHEMA public CASCADE", [])
  let _ = pg.execute("CREATE SCHEMA public", [])
}

///|
async test "engine_core: non-PG SqliteDriver rejected Fail-Closed with UnsupportedDialect" {
  let (auth, _ent, f_val) = @ontology.define_entity(
    CoreItem::Witness,
    "core_item",
    fn(m) { m.registered_int("val") },
  )
  let t_set = auth.export_transition(
    "set_val",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth, f_val, @ontology.Expr::LitInt(1L)),
    ]),
  )
  let mod = @ontology.SchemaModule::new(
    "m_dialect",
    entities=[auth.build_spec()],
    interactions=[
      @ontology.InteractionDecl::new("do_set", actions=[
        @ontology.bind_action(
          "a_set",
          t_set,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="i1"),
        ),
      ]),
    ],
  )
  let plan = @plan.compile_modules([mod])
  let sqlite = @driver.SqliteDriver::open_memory()
  let sqlite_drv : &@driver.DatabaseDriver = sqlite
  let mut got_unsupported = false
  try {
    let _ = @engine.Engine::new(sqlite_drv, plan)
  } catch {
    @engine.EngineError::UnsupportedDialect(dialect~) => {
      assert_eq(dialect, "sqlite")
      got_unsupported = true
    }
    err => fail("unexpected error: \{err}")
  }
  assert_true(got_unsupported)
  let mut got_open_unsupported = false
  try {
    let _ = @engine.Engine::open(sqlite_drv, plan)
  } catch {
    @engine.EngineError::UnsupportedDialect(dialect~) => {
      assert_eq(dialect, "sqlite")
      got_open_unsupported = true
    }
    err => fail("unexpected error: \{err}")
  }
  assert_true(got_open_unsupported)
  sqlite_drv.close()
}

///|
async test "engine_core: PG 18 single-tx, 40P01 retry, native constraints (23505/23503/23514/PK), LATERAL lock, SCC gate, WAR sibling CTE" {
  @driver.with_isolated_pg_db("eng_core", max_connections=4, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    // 1. Constraint mapping: CHECK (23514), immediate UNIQUE (23505), deferred UNIQUE (23505 via SET CONSTRAINTS ALL IMMEDIATE),
    // deferred FK with alternate parent_ref_col (23503), and PK duplicate (DUPLICATE_PRIMARY_KEY:<Entity>)
    core_reset_schema(pg)
    let (auth_p, ent_p, (p_code, p_tag)) = @ontology.define_entity(
      CoreParent::Witness,
      "core_parent",
      fn(m) {
        let code = m.fact_string("code")
        let tag = m.registered_string("tag")
        (code, tag)
      },
    )
    let (auth_c, _ent_c, (c_pcode, c_a, c_b)) = @ontology.define_entity(
      CoreChild::Witness,
      "core_child",
      fn(m) {
        let pcode = m.fact_ref(ent_p, "parent_code", parent_ref_col="code")
        let a = m.registered_int("a")
        let b = m.registered_int("b")
        (pcode, a, b)
      },
    )
    let b_parent = auth_p.export_birth(
      "born_parent",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_p, p_code, @ontology.Expr::Param("code")),
        @ontology.birth_set(auth_p, p_tag, @ontology.Expr::Param("tag")),
      ]),
    )
    let t_set_tag = auth_p.export_transition(
      "set_tag",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_p, p_tag, @ontology.Expr::Param("tag")),
      ]),
    )
    let b_child = auth_c.export_birth(
      "born_child",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c, c_pcode, @ontology.Expr::Param("pcode")),
        @ontology.birth_set(auth_c, c_a, @ontology.Expr::Param("a")),
        @ontology.birth_set(auth_c, c_b, @ontology.Expr::Param("b")),
      ]),
    )

    let mod = @ontology.SchemaModule::new(
      "m_constraints",
      entities=[
        auth_p.build_spec(uniques=[
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_parent_code_imm",
            cols=ReadOnlyArray::from_array(["code"]),
          ),
          @ontology.UniqueConstraint::UniqueCols(
            name="uq_parent_tag_def",
            cols=ReadOnlyArray::from_array(["tag"]),
          ),
        ]),
        auth_c.build_spec(
          checks=[
            @ontology.CheckConstraint::NeqCols(
              name="chk_child_a_neq_b",
              col_a="a",
              col_b="b",
            ),
          ],
          foreign_keys=[
            {
              name: "fk_child_parent_code",
              child_fk_col: "parent_code",
              target_entity: "core_parent",
              parent_ref_col: "code",
            },
          ],
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new("create_parent", actions=[
          @ontology.bind_birth_action(
            "act_bp",
            b_parent,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ]),
        @ontology.InteractionDecl::new("set_parent_tag", actions=[
          @ontology.bind_action(
            "act_st",
            t_set_tag,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ]),
        @ontology.InteractionDecl::new("create_child", actions=[
          @ontology.bind_birth_action(
            "act_bc",
            b_child,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ]),
      ],
    )
    let plan = @plan.compile_modules([mod])
    let counter = @driver.CountingDriver::new(pg)
    let eng = @engine.Engine::open(counter, plan)
    counter.reset()

    // Happy path: single transaction (`tx_attempts == 1 && committed_tx == 1`)
    let r1 = eng.dispatch(
      "create_parent",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("p1")),
          ("code", @driver.SqlValue::Text("C1")),
          ("tag", @driver.SqlValue::Text("T1")),
        ]),
      ),
    )
    assert_eq(r1.attempts, 1)
    assert_eq(counter.tx_attempts(), 1)
    assert_eq(counter.committed_tx(), 1)

    // Duplicate PK -> Refused("DUPLICATE_PRIMARY_KEY:core_parent")
    let mut got_dup_pk = false
    try {
      let _ = eng.dispatch(
        "create_parent",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("p1")),
            ("code", @driver.SqlValue::Text("C2")),
            ("tag", @driver.SqlValue::Text("T2")),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code~) => {
        assert_eq(code, "DUPLICATE_PRIMARY_KEY:core_parent")
        got_dup_pk = true
      }
      err => fail("expected DUPLICATE_PRIMARY_KEY, got \{err}")
    }
    assert_true(got_dup_pk)

    // Immediate UNIQUE 23505 -> ConstraintRefused with exact constraint name
    let mut got_imm_uq = false
    try {
      let _ = eng.dispatch(
        "create_parent",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("p2")),
            ("code", @driver.SqlValue::Text("C1")),
            ("tag", @driver.SqlValue::Text("T2")),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::ConstraintRefused(sqlstate~, constraint~, ..) => {
        assert_eq(sqlstate, Some("23505"))
        assert_eq(constraint, Some("uq_parent_code_imm"))
        got_imm_uq = true
      }
      err => fail("expected ConstraintRefused(23505), got \{err}")
    }
    assert_true(got_imm_uq)

    // Deferred UNIQUE 23505 (caught via SET CONSTRAINTS ALL IMMEDIATE!)
    let _ = eng.dispatch(
      "create_parent",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("p2")),
          ("code", @driver.SqlValue::Text("C2")),
          ("tag", @driver.SqlValue::Text("T2")),
        ]),
      ),
    )
    let mut got_def_uq = false
    try {
      let _ = eng.dispatch(
        "set_parent_tag",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("p2")),
            ("tag", @driver.SqlValue::Text("T1")),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::ConstraintRefused(sqlstate~, constraint~, ..) => {
        assert_eq(sqlstate, Some("23505"))
        assert_eq(constraint, Some("uq_parent_tag_def"))
        got_def_uq = true
      }
      err => fail("expected deferred ConstraintRefused(23505), got \{err}")
    }
    assert_true(got_def_uq)

    // Deferred FK 23503 on alternate parent_ref_col="code" (caught via SET CONSTRAINTS ALL IMMEDIATE!)
    let mut got_def_fk = false
    try {
      let _ = eng.dispatch(
        "create_child",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("ch1")),
            ("pcode", @driver.SqlValue::Text("NONEXISTENT")),
            ("a", @driver.SqlValue::Int(1L)),
            ("b", @driver.SqlValue::Int(2L)),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::ConstraintRefused(sqlstate~, constraint~, ..) => {
        assert_eq(sqlstate, Some("23503"))
        assert_eq(constraint, Some("fk_child_parent_code"))
        got_def_fk = true
      }
      err => fail("expected deferred ConstraintRefused(23503), got \{err}")
    }
    assert_true(got_def_fk)

    // CHECK 23514 -> ConstraintRefused with exact constraint name
    let mut got_chk = false
    try {
      let _ = eng.dispatch(
        "create_child",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("ch1")),
            ("pcode", @driver.SqlValue::Text("C1")),
            ("a", @driver.SqlValue::Int(7L)),
            ("b", @driver.SqlValue::Int(7L)),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::ConstraintRefused(sqlstate~, constraint~, ..) => {
        assert_eq(sqlstate, Some("23514"))
        assert_eq(constraint, Some("chk_child_a_neq_b"))
        got_chk = true
      }
      err => fail("expected ConstraintRefused(23514), got \{err}")
    }
    assert_true(got_chk)

    // Ordered LATERAL lock (unsorted duplicate keys on alternate unique ref_col="code") + fairness gate
    let tx_lock = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    eng.acquire_fairness_gate(@kernel.Cap::mint(), tx_lock, 42L, exclusive=true)
    let locked = eng.execute_ordered_lateral_lock(
      @kernel.Cap::mint(),
      tx_lock,
      "core_parent",
      ["C2", "C1", "C2", "C1"],
      ref_col="code",
    )
    pg.commit(tx_lock)
    assert_eq(locked, ["p1", "p2"])

    // Bounded 40P01 retry (inject 2 deadlocks -> succeeds on attempt 3 with committed_tx == 1)
    let injected : DeadlockInjectingDriver = {
      inner: pg,
      remaining_injections: Ref(2),
    }
    let retry_counter = @driver.CountingDriver::new(injected)
    let retry_eng = @engine.Engine::new(retry_counter, plan, max_retries=5)
    let r_retry = retry_eng.dispatch(
      "create_child",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("ch_ok")),
          ("pcode", @driver.SqlValue::Text("C1")),
          ("a", @driver.SqlValue::Int(1L)),
          ("b", @driver.SqlValue::Int(2L)),
        ]),
      ),
    )
    assert_eq(r_retry.attempts, 3)
    assert_eq(retry_counter.tx_attempts(), 3)
    assert_eq(retry_counter.committed_tx(), 1)

    // 2. Cross-table WAR cycle sibling CTE (Scenario 17): single SQL statement sharing PG 18 s0!
    core_reset_schema(pg)
    let (auth_wp, _ent_wp, wp_st) = @ontology.define_entity(
      CoreWarP::Witness,
      "war_p",
      fn(m) {
        m.state_col("state", states=["refused", "checking"], initial_states=[
          "refused",
        ])
      },
    )
    let (auth_wn, _ent_wn, (wn_hand, wn_was)) = @ontology.define_entity(
      CoreWarN::Witness,
      "war_n",
      fn(m) {
        let hand = m.registered_bool("hand")
        let was = m.registered_string("was", nullable=true)
        (hand, was)
      },
    )
    let t_war_a = auth_wp.export_transition(
      "war_a",
      valid_from_states=Some(["refused"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::EntityCol(
          entity="war_n",
          row_id_expr=@ontology.Expr::LitString("n"),
          col="hand",
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_wp, wp_st, "checking"),
        ]),
        else_branch=@ontology.TransitionStmt::Skip,
      ),
    )
    let t_war_b = auth_wn.export_transition(
      "war_b",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_wn, wn_hand, @ontology.Expr::LitBool(false)),
        @ontology.patch_set(
          auth_wn,
          wn_was,
          @ontology.Expr::EntityCol(
            entity="war_p",
            row_id_expr=@ontology.Expr::LitString("p"),
            col="state",
          ),
        ),
      ]),
    )
    let war_mod = @ontology.SchemaModule::new(
      "m_war",
      entities=[auth_wp.build_spec(), auth_wn.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("run_war", actions=[
          @ontology.bind_action(
            "act_a",
            t_war_a,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="p"),
          ),
          @ontology.bind_action(
            "act_b",
            t_war_b,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="n"),
          ),
        ]),
      ],
    )
    let war_plan = @plan.compile_modules([war_mod])
    assert_true(
      war_plan.interaction("run_war").unwrap().layers[0].has_cross_table_war_cycle,
    )
    let war_cnt = @driver.CountingDriver::new(pg)
    let war_eng = @engine.Engine::open(war_cnt, war_plan)
    war_eng.seed_rows(@kernel.Cap::mint(), "war_p", [
      [
        ("id", @driver.SqlValue::Text("p")),
        ("state", @driver.SqlValue::Text("refused")),
      ],
    ])
    war_eng.seed_rows(@kernel.Cap::mint(), "war_n", [
      [
        ("id", @driver.SqlValue::Text("n")),
        ("hand", @driver.SqlValue::Bool(true)),
        ("was", @driver.SqlValue::Null),
      ],
    ])
    war_cnt.reset()
    let war_res = war_eng.dispatch("run_war")
    assert_eq(war_cnt.tx_attempts(), 1)
    assert_eq(war_cnt.committed_tx(), 1)
    // Entire cross-table WAR cycle executes in ONE single PG 18 sibling-CTE SQL statement!
    assert_eq(war_cnt.sql_count(), 1)
    let p_rows = war_eng.read_table("war_p")
    let n_rows = war_eng.read_table("war_n")
    assert_eq(p_rows[0].get("state"), Some(@driver.SqlValue::Text("checking")))
    assert_eq(n_rows[0].get("hand"), Some(@driver.SqlValue::Bool(false)))
    assert_eq(n_rows[0].get("was"), Some(@driver.SqlValue::Text("refused")))
    let war_changes = war_eng.read_changes(war_res.tx_id)
    assert_eq(war_changes.length(), 3)

    // 3. G_tbl self-referential SCC advisory gate execution verification
    core_reset_schema(pg)
    let (auth_emp, _ent_emp, (e_mgr, e_name, e_mgr_name)) = @ontology.define_entity(
      CoreEmp::Witness,
      "core_emp",
      fn(m) {
        let mgr = m.registered_self_ref("mgr_id", nullable=true)
        let name = m.registered_string("name")
        let mname = m.derived_string("mgr_name", nullable=true)
        (mgr, name, mname)
      },
    )
    let d_mname = auth_emp.define_derived(
      e_mgr_name,
      @ontology.DerivedDef::Lookup(
        pointer_fk=@ontology.FkPair::new("mgr_id"),
        target_entity="core_emp",
        target_col="name",
      ),
    )
    let t_ren = auth_emp.export_transition(
      "rename_emp",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_emp, e_name, @ontology.Expr::Param("name")),
      ]),
    )
    let emp_mod = @ontology.SchemaModule::new(
      "m_emp_scc",
      entities=[auth_emp.build_spec(derived=[d_mname])],
      interactions=[
        @ontology.InteractionDecl::new("rename_mgr", actions=[
          @ontology.bind_action(
            "a_ren",
            t_ren,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="m1"),
          ),
        ]),
      ],
    )
    let emp_plan = @plan.compile_modules([emp_mod])
    assert_true(
      emp_plan.interaction("rename_mgr").unwrap().required_scc_gates.length() >=
      1,
    )
    let emp_eng = @engine.Engine::open(pg, emp_plan)
    emp_eng.seed_rows(@kernel.Cap::mint(), "core_emp", [
      [
        ("id", @driver.SqlValue::Text("m1")),
        ("mgr_id", @driver.SqlValue::Null),
        ("name", @driver.SqlValue::Text("Alice_V1")),
      ],
      [
        ("id", @driver.SqlValue::Text("s1")),
        ("mgr_id", @driver.SqlValue::Text("m1")),
        ("name", @driver.SqlValue::Text("Bob")),
      ],
    ])
    let _ = emp_eng.dispatch(
      "rename_mgr",
      input=@engine.DispatchInput::new(
        params=Map([("name", @driver.SqlValue::Text("Alice_V2"))]),
      ),
    )
    let emp_rows = emp_eng.read_table("core_emp")
    assert_eq(
      emp_rows[1].get("mgr_name"),
      Some(@driver.SqlValue::Text("Alice_V2")),
    )
    let _ = e_mgr
  })
}

///|
async test "engine_core: _FoldStage_<Entity> single-publish M in {0,1,20,1000} constant SQL/params/templates, 0 Seq Scan on 20k rows, full _Change_, CHECK(a=b), NULL patch, adversarial s0->s1/s1->s2" {
  @driver.with_isolated_pg_db("eng_mix_stage", max_connections=2, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_m, _ent_m, (m_state, m_fold_tag, m_set_tag, m_a, m_b, m_note)) = @ontology.define_entity(
      CoreMix::Witness,
      "mix_ent",
      fn(m) {
        let st = m.state_col("state", states=["s0", "s1", "s2"], initial_states=[
          "s0",
        ])
        let ftag = m.registered_string("fold_tag")
        let stag = m.registered_string("set_tag")
        let a = m.registered_int("a")
        let b = m.registered_int("b")
        let note = m.registered_string("note", nullable=true)
        (st, ftag, stag, a, b, note)
      },
    )
    let _ = m_fold_tag
    let _ = m_set_tag

    // Colliding ordered fold pair on `from_states = ["s0"]`:
    // Step 1 adds +50 to (a, b) and clears `note` to NULL on row `bg_00001`.
    // Step 2 adds +51 to (a, b) and transitions `s0 -> s1` (net a = b = orig + 101).
    let t_fold_1 = auth_m.export_transition(
      "fold_step_1",
      from_states=Some(["s0"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::TargetPk,
          @ontology.Expr::LitString("bg_00001"),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_m,
            m_a,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.field_expr(m_a),
              @ontology.Expr::LitInt(50L),
            ),
          ),
          @ontology.patch_set(
            auth_m,
            m_b,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.field_expr(m_b),
              @ontology.Expr::LitInt(50L),
            ),
          ),
          @ontology.patch_set(auth_m, m_note, @ontology.Expr::LitNull),
        ]),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_m,
            m_a,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.field_expr(m_a),
              @ontology.Expr::LitInt(50L),
            ),
          ),
          @ontology.patch_set(
            auth_m,
            m_b,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.field_expr(m_b),
              @ontology.Expr::LitInt(50L),
            ),
          ),
        ]),
      ),
    )
    let t_fold_2 = auth_m.export_transition(
      "fold_step_2",
      from_states=Some(["s0"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_m, m_state, "s1"),
        @ontology.patch_set(
          auth_m,
          m_a,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(m_a),
            @ontology.Expr::LitInt(51L),
          ),
        ),
        @ontology.patch_set(
          auth_m,
          m_b,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(m_b),
            @ontology.Expr::LitInt(51L),
          ),
        ),
      ]),
    )

    // Non-colliding adversarial chaining set action (`from_states = ["s1"]`, disjoint from `["s0"]`!):
    // Matches `set_tag = 'SET_ME' AND state = 's1'` and moves `s1 -> s2`, setting `a = b = 999`.
    // Crucially: folded rows have `set_tag = 'SET_ME'` too, and fold moves them `s0 -> s1` —
    // they MUST stay in `s1` (NOT double-hop `s0 -> s1 -> s2`) because set predicate evaluates against `s0`!
    let t_set = auth_m.export_transition(
      "set_step",
      from_states=Some(["s1"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_m, m_state, "s2"),
        @ontology.patch_set(auth_m, m_a, @ontology.Expr::LitInt(999L)),
        @ontology.patch_set(auth_m, m_b, @ontology.Expr::LitInt(999L)),
      ]),
    )

    let mix_spec = auth_m.build_spec(checks=[
      @ontology.CheckConstraint::Predicate(
        name="chk_mix_a_eq_b",
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(m_a),
          @ontology.field_expr(m_b),
        ),
      ),
    ])
    let mix_mod = @ontology.SchemaModule::new("m_mix", entities=[mix_spec], interactions=[
      @ontology.InteractionDecl::new("run_mix", actions=[
        @ontology.bind_action(
          "act_fold_1",
          t_fold_1,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="fold_tag",
            scalar=@ontology.ScalarRef::ConstScalar("FOLD_ME"),
            extra_filter=None,
          ),
          order=Some(@ontology.OrderSpec::ConstOrder(0L)),
          binding_ordinal=0,
        ),
        @ontology.bind_action(
          "act_fold_2",
          t_fold_2,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="fold_tag",
            scalar=@ontology.ScalarRef::ConstScalar("FOLD_ME"),
            extra_filter=None,
          ),
          order=Some(@ontology.OrderSpec::ConstOrder(1L)),
          binding_ordinal=1,
        ),
        @ontology.bind_action(
          "act_set",
          t_set,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="set_tag",
            scalar=@ontology.ScalarRef::ConstScalar("SET_ME"),
            extra_filter=None,
          ),
          binding_ordinal=2,
        ),
      ]),
    ])
    let plan = @plan.compile_modules([mix_mod])
    let lp0 = plan.interaction("run_mix").unwrap().layers[0]
    assert_eq(lp0.mixed_fold_set_entities.length(), 1)
    assert_eq(lp0.mixed_fold_set_entities[0], "mix_ent")

    let counter = @driver.CountingDriver::new(pg)
    let eng = @engine.Engine::open(counter, plan)

    // Seed 20,000 background rows + 2 pre-existing `s1` SET_ME rows using fast PG `generate_series`
    let _ = pg.execute(
      "INSERT INTO \"mix_ent\" (\"id\", \"state\", \"fold_tag\", \"set_tag\", \"a\", \"b\", \"note\") SELECT 'bg_' || LPAD(g::text, 5, '0'), 's0', 'BG', CASE WHEN g <= 1050 THEN 'SET_ME' ELSE 'BG' END, 5, 5, 'orig_' || g::text FROM generate_series(1, 20000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"mix_ent\" (\"id\", \"state\", \"fold_tag\", \"set_tag\", \"a\", \"b\", \"note\") VALUES ('pre_s1_a', 's1', 'BG', 'SET_ME', 10, 10, 'keep'), ('pre_s1_b', 's1', 'BG', 'SET_ME', 20, 20, 'keep')",
      [],
    )
    let _ = pg.execute("ANALYZE \"mix_ent\"", [])

    // Measure across M in {0, 1, 20, 1000}
    let scales : Array[Int32] = [0, 1, 20, 1000]
    let snaps : Array[@driver.SqlCountSnapshot] = []
    let mut last_tx_id : Int64 = 0L

    for m_size in scales {
      // Reset the test rows before each scale measurement
      let _ = pg.execute(
        "UPDATE \"mix_ent\" SET \"state\" = 's0', \"fold_tag\" = 'BG', \"a\" = 5, \"b\" = 5, \"note\" = 'orig' WHERE \"id\" <= 'bg_01050'",
        [],
      )
      if m_size > 0 {
        let end_id = "bg_" + m_size.to_string().pad_start(5, '0')
        let _ = pg.execute(
          "UPDATE \"mix_ent\" SET \"fold_tag\" = 'FOLD_ME' WHERE \"id\" >= 'bg_00001' AND \"id\" <= $1::text",
          [@driver.SqlValue::Text(end_id)],
        )
      }
      let _ = pg.execute(
        "UPDATE \"mix_ent\" SET \"state\" = 's1', \"a\" = 10, \"b\" = 10, \"note\" = 'keep' WHERE \"id\" IN ('pre_s1_a', 'pre_s1_b')",
        [],
      )
      let _ = pg.execute("ANALYZE \"mix_ent\"", [])

      counter.reset()
      let res = eng.dispatch("run_mix")
      last_tx_id = res.tx_id
      snaps.push(counter.snapshot())

      // Verify adversarial chaining predicate:
      // - `pre_s1_a` (already `s1` at s0) moved `s1 -> s2` with `a = b = 999`!
      // - `bg_00001` (set_tag='SET_ME', folded `s0 -> s1` in this layer) stayed in `s1` (NO double-hop `s0 -> s1 -> s2`!),
      //   cleared `note` to NULL, and satisfied `CHECK(a = b)` with `a = b = 5 + 50 + 51 = 106`!
      let chk_pre = pg.query(
        "SELECT \"state\", \"a\", \"b\" FROM \"mix_ent\" WHERE \"id\" = 'pre_s1_a'",
        [],
      )
      assert_eq(chk_pre[0].get("state"), Some(@driver.SqlValue::Text("s2")))
      assert_eq(chk_pre[0].get("a"), Some(@driver.SqlValue::Int(999L)))
      assert_eq(chk_pre[0].get("b"), Some(@driver.SqlValue::Int(999L)))
      if m_size >= 1 {
        let chk_fold = pg.query(
          "SELECT \"state\", \"a\", \"b\", \"note\" FROM \"mix_ent\" WHERE \"id\" = 'bg_00001'",
          [],
        )
        assert_eq(chk_fold[0].get("state"), Some(@driver.SqlValue::Text("s1")))
        assert_eq(chk_fold[0].get("a"), Some(@driver.SqlValue::Int(106L)))
        assert_eq(chk_fold[0].get("b"), Some(@driver.SqlValue::Int(106L)))
        assert_eq(chk_fold[0].get("note"), Some(@driver.SqlValue::Null))
      }
      // Verify 0 residual staging rows
      let stage_rem = pg.query("SELECT COUNT(*) FROM \"_FoldStage_mix_ent\"", [])
      assert_eq(stage_rem[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
    }

    // Assert STRICTLY CONSTANT sql_count, bound_param_count, and normalized_sql_templates across M in {0, 1, 20, 1000}!
    for idx = 0; idx < snaps.length(); idx = idx + 1 {
      assert_eq(snaps[idx].tx_attempts, 1)
      assert_eq(snaps[idx].committed_tx, 1)
      assert_eq(snaps[idx].sql_count, snaps[0].sql_count)
      assert_eq(snaps[idx].total_bound_params, snaps[0].total_bound_params)
      assert_eq(
        snaps[idx].max_bound_params_per_stmt,
        snaps[0].max_bound_params_per_stmt,
      )
      assert_eq(
        snaps[idx].normalized_sql_templates,
        snaps[0].normalized_sql_templates,
      )
    }

    // Verify full non-derived column `_Change_` projection on `bg_00001` (state, a, b, note->NULL all audited!)
    let chg_rows = pg.query(
      "SELECT \"col_name\", \"old_val\", \"new_val\" FROM \"_Change_\" WHERE \"tx_id\" = $1::bigint AND \"row_id\" = 'bg_00001' ORDER BY \"col_name\" COLLATE \"C\" ASC",
      [@driver.SqlValue::Int(last_tx_id)],
    )
    let audited_cols : Array[String] = []
    let mut saw_note_null = false
    for r in chg_rows {
      match r.get("col_name") {
        Some(@driver.SqlValue::Text(c)) => {
          audited_cols.push(c)
          if c == "note" && r.get("new_val") == Some(@driver.SqlValue::Null) {
            saw_note_null = true
          }
        }
        _ => ()
      }
    }
    assert_eq(audited_cols, ["a", "b", "note", "state"])
    assert_true(saw_note_null)

    // Verify EXPLAIN (COSTS OFF) on MixedFoldSetSinglePublish over 20,000 rows has ZERO Seq Scan!
    let pub_op = @sql_compiler.compile_mixed_fold_set_single_publish_op(
      mix_spec,
      ReadOnlyArray::from_array([
        {
          predicate_sql: "(t.\"set_tag\" = 'SET_ME' AND t.\"state\" IN ('s1'))",
          col_assignments: ReadOnlyArray::from_array([
            ("state", "'s2'"),
            ("a", "999::bigint"),
            ("b", "999::bigint"),
          ]),
        },
      ]),
    )
    let pub_sql = match pub_op {
      @sql_compiler.SqlPlanOp::MixedFoldSetSinglePublish(sql~, ..) => sql
      _ => ""
    }
    let explain_rows = pg.query("EXPLAIN (COSTS OFF) " + pub_sql, [
      @driver.SqlValue::Int(1L),
      @driver.SqlValue::Text("{\"bg_00001\",\"bg_00002\"}"),
      @driver.SqlValue::Int(0L),
    ])
    let explain_buf = StringBuilder()
    for er in explain_rows {
      match er.get_at(0) {
        Some(@driver.SqlValue::Text(line)) => {
          explain_buf.write_string(line)
          explain_buf.write_char('\n')
        }
        _ => ()
      }
    }
    let explain_text = explain_buf.to_string()
    assert_false(explain_text.contains("Seq Scan on mix_ent"))
  })
}
