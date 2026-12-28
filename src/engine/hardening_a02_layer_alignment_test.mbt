///|
/// End-to-end PG 18.7 regression test for `A-02`:
/// Verifies that a subset cascade layer with non-monotonic `mixed_fold_set_entities`
/// gets its `CompiledLayerPlan` with exact `layer_index == 2`, generates `_FoldStage_<Entity>`
/// DDL, and executes cleanly in `Engine::dispatch` with `lp.layer_index == layer` lookup.

///|
priv enum A02PgN1 {
  W
}

///|
priv enum A02PgN2 {
  W
}

///|
priv enum A02PgN3 {
  W
}

///|
priv enum A02PgD {
  W
}

///|
priv enum A02PgT {
  W
}

///|
async test "hardening_a02_pg: subset layer mixed_fold_set_entities generates _FoldStage_ DDL and executes layer 2 cleanly" {
  let (n1_auth, n1_ent, n1_st) = @ontology.define_entity(A02PgN1::W, "a02_n1", fn(
    m,
  ) {
    m.state_col("state", states=["a0", "a1"], initial_states=["a0"])
  })
  let (n2_auth, n2_ent, n2_st) = @ontology.define_entity(A02PgN2::W, "a02_n2", fn(
    m,
  ) {
    m.state_col("state", states=["b0", "b1"], initial_states=["b0"])
  })
  let (n3_auth, n3_ent, n3_st) = @ontology.define_entity(A02PgN3::W, "a02_n3", fn(
    m,
  ) {
    m.state_col("state", states=["c0", "c1"], initial_states=["c0"])
  })
  let (d_auth, d_ent, d_st) = @ontology.define_entity(A02PgD::W, "a02_d", fn(
    m,
  ) {
    m.state_col("state", states=["d0", "d1"], initial_states=["d0"])
  })
  let (t_auth, _t_ent, (t_x, t_y)) = @ontology.define_entity(
    A02PgT::W,
    "a02_t",
    fn(m) { (m.registered_int("x"), m.registered_int("y")) },
  )

  let tr_n1 = n1_auth.export_transition(
    "tr_n1",
    from_states=Some(["a0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(n1_auth, n1_st, "a1")]),
  )
  let tr_n2 = n2_auth.export_transition(
    "tr_n2",
    from_states=Some(["b0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(n2_auth, n2_st, "b1")]),
  )
  let tr_n3 = n3_auth.export_transition(
    "tr_n3",
    from_states=Some(["c0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(n3_auth, n3_st, "c1")]),
  )
  let tr_d = d_auth.export_transition(
    "tr_d",
    from_states=Some(["d0"]),
    body=@ontology.patch_stmt([@ontology.patch_state(d_auth, d_st, "d1")]),
  )
  let tr_x1 = t_auth.export_transition(
    "tr_x1",
    body=@ontology.patch_stmt([
      @ontology.patch_set(t_auth, t_x, @ontology.Expr::LitInt(11L)),
    ]),
  )
  let tr_x2 = t_auth.export_transition(
    "tr_x2",
    body=@ontology.patch_stmt([
      @ontology.patch_set(t_auth, t_x, @ontology.Expr::LitInt(22L)),
    ]),
  )
  let tr_bridge = t_auth.export_transition(
    "tr_bridge",
    body=@ontology.patch_stmt([
      @ontology.patch_set(t_auth, t_x, @ontology.Expr::LitInt(33L)),
      @ontology.patch_set(t_auth, t_y, @ontology.Expr::LitInt(330L)),
    ]),
  )
  let tr_y = t_auth.export_transition(
    "tr_y",
    body=@ontology.patch_stmt([
      @ontology.patch_set(t_auth, t_y, @ontology.Expr::LitInt(440L)),
    ]),
  )

  let m = @ontology.SchemaModule::new(
    "a02_pg_mod",
    entities=[
      n1_auth.build_spec(),
      n2_auth.build_spec(),
      n3_auth.build_spec(),
      d_auth.build_spec(),
      t_auth.build_spec(),
    ],
    interactions=[
      @ontology.InteractionDecl::new("go_a02", actions=[
        @ontology.bind_action(
          "a_n1",
          tr_n1,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="n1_a"),
          binding_ordinal=1,
        ),
        @ontology.bind_action(
          "a_n2",
          tr_n2,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="n2_a"),
          binding_ordinal=2,
        ),
        @ontology.bind_action(
          "a_n3",
          tr_n3,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="n3_a"),
          binding_ordinal=3,
        ),
        @ontology.bind_action(
          "a_d",
          tr_d,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="d_a"),
          binding_ordinal=4,
        ),
      ]),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "r_x1",
        n1_ent,
        cause_state="a1",
        tr_x1,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
        order=Some(@ontology.OrderSpec::ConstOrder(1L)),
        binding_ordinal=1,
      ),
      @ontology.bind_transition_on_enter(
        "r_x2",
        n1_ent,
        cause_state="a1",
        tr_x2,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
        order=Some(@ontology.OrderSpec::ConstOrder(2L)),
        binding_ordinal=2,
      ),
      @ontology.bind_transition_on_enter(
        "r_bridge",
        n2_ent,
        cause_state="b1",
        tr_bridge,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
        order=Some(@ontology.OrderSpec::ConstOrder(3L)),
        binding_ordinal=3,
      ),
      @ontology.bind_transition_on_enter(
        "r_y",
        n3_ent,
        cause_state="c1",
        tr_y,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="t1"),
        order=Some(@ontology.OrderSpec::ConstOrder(4L)),
        binding_ordinal=4,
      ),
      @ontology.bind_transition_on_enter(
        "r_reemit_n1",
        d_ent,
        cause_state="d1",
        tr_n1,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="n1_b"),
        binding_ordinal=5,
      ),
      @ontology.bind_transition_on_enter(
        "r_reemit_n3",
        d_ent,
        cause_state="d1",
        tr_n3,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="n3_b"),
        binding_ordinal=6,
      ),
    ],
  )
  let plan = @plan.compile_modules([m])
  let ddl = @sql_compiler.compile_all_ddl(plan)
  let mut has_fold_stage_ddl = false
  for stmt in ddl {
    if stmt.contains("_FoldStage_a02_t") {
      has_fold_stage_ddl = true
    }
  }
  assert_true(has_fold_stage_ddl)

  @driver.with_isolated_pg_db("hardening_a02", async fn(pg) {
    let db : &@driver.DatabaseDriver = pg
    let eng = @engine.Engine::open(db, plan)
    let _ = db.execute(
      "INSERT INTO \"a02_n1\" (\"id\", \"state\") VALUES ('n1_a', 'a0'), ('n1_b', 'a0')",
      [],
    )
    let _ = db.execute(
      "INSERT INTO \"a02_n2\" (\"id\", \"state\") VALUES ('n2_a', 'b0')",
      [],
    )
    let _ = db.execute(
      "INSERT INTO \"a02_n3\" (\"id\", \"state\") VALUES ('n3_a', 'c0'), ('n3_b', 'c0')",
      [],
    )
    let _ = db.execute(
      "INSERT INTO \"a02_d\" (\"id\", \"state\") VALUES ('d_a', 'd0')",
      [],
    )
    let _ = db.execute(
      "INSERT INTO \"a02_t\" (\"id\", \"x\", \"y\") VALUES ('t1', 0, 0)",
      [],
    )

    // Verify `_FoldStage_a02_t` actually exists in PG catalog!
    let tbl_rows = db.query(
      "SELECT count(*) FROM pg_tables WHERE schemaname = 'public' AND tablename = '_FoldStage_a02_t'",
      [],
    )
    assert_eq(tbl_rows[0].get_at(0), Some(@driver.SqlValue::Int(1L)))

    let _ = eng.dispatch("go_a02")

    // Layer 1 ran r_x1(1), r_x2(2), r_bridge(3), r_y(4) -> x=33, y=440.
    // Layer 2 ran r_x1(1), r_x2(2) (fold -> x=22) AND r_y (set -> y=440).
    let rows = db.query(
      "SELECT \"x\", \"y\" FROM \"a02_t\" WHERE \"id\" = 't1'",
      [],
    )
    assert_eq(rows.length(), 1)
    assert_eq(rows[0].get_at(0), Some(@driver.SqlValue::Int(22L)))
    assert_eq(rows[0].get_at(1), Some(@driver.SqlValue::Int(440L)))
  })
}
