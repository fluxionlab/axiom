///|
/// `M-03-S2` whitebox defense-in-depth test (`D-08.6`, `D-12`):
/// Proves that `Engine` strictly forbids Mode A (`CrossTableWarSiblingCte`) under
/// `IsolationLevel::ReadCommitted`, even when invoked directly with a synthetic
/// `CompiledInteractionPlan` carrying `isolation = ReadCommitted` AND
/// `layers[0].has_cross_table_war_cycle = true` — falling back cleanly to Mode D
/// with 0 `CrossTableWarSiblingCteTag` executions and exact cross-table swap semantics!

///|
priv enum WbM3S2WarA {
  Witness
}

///|
priv enum WbM3S2WarB {
  Witness
}

///|
async test "m03_s2_wb_rc_skips_mode_a: Engine ReadCommitted branch strictly skips CrossTableWarSiblingCte and falls back cleanly to Mode D" {
  assert_false(allow_mode_a_for_isolation(@plan.IsolationLevel::ReadCommitted))
  assert_true(allow_mode_a_for_isolation(@plan.IsolationLevel::Serializable))

  @driver.with_isolated_pg_db("m3s2_wb_modea", max_connections=2, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_a, _ent_a, a_v) = @ontology.define_entity(
      WbM3S2WarA::Witness,
      "wb_m3s2_war_a",
      fn(m) { m.registered_int("v") },
    )
    let (auth_b, _ent_b, b_v) = @ontology.define_entity(
      WbM3S2WarB::Witness,
      "wb_m3s2_war_b",
      fn(m) { m.registered_int("v") },
    )
    let b_a = auth_a.export_birth(
      "b_a",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_v, @ontology.Expr::Param("v")),
      ]),
    )
    let b_b = auth_b.export_birth(
      "b_b",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_b, b_v, @ontology.Expr::Param("v")),
      ]),
    )
    let tr_a = auth_a.export_transition(
      "tr_a",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_a,
          a_v,
          @ontology.Expr::EntityCol(
            entity="wb_m3s2_war_b",
            row_id_expr=@ontology.Expr::LitString("b1"),
            col="v",
          ),
        ),
      ]),
    )
    let tr_b = auth_b.export_transition(
      "tr_b",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_b,
          b_v,
          @ontology.Expr::EntityCol(
            entity="wb_m3s2_war_a",
            row_id_expr=@ontology.Expr::LitString("a1"),
            col="v",
          ),
        ),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "wb_m3s2_war_mod",
        entities=[auth_a.build_spec(), auth_b.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed",
            params=[
              {
                name: "va",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
              {
                name: "vb",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "ba",
                b_a,
                id_expr=@ontology.Expr::LitString("a1"),
                binding_ordinal=1,
              ),
              @ontology.bind_birth_action(
                "bb",
                b_b,
                id_expr=@ontology.Expr::LitString("b1"),
                binding_ordinal=2,
              ),
            ],
          ),
          @ontology.InteractionDecl::new("swap_ab", actions=[
            @ontology.bind_action(
              "act_a",
              tr_a,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
              binding_ordinal=1,
            ),
            @ontology.bind_action(
              "act_b",
              tr_b,
              match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
              binding_ordinal=2,
            ),
          ]),
        ],
      ),
    ])

    let eng = Engine::open(pg, plan)
    let _ = pg.execute(
      "INSERT INTO \"wb_m3s2_war_a\" (\"id\", \"v\") VALUES ('a1', 10)",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"wb_m3s2_war_b\" (\"id\", \"v\") VALUES ('b1', 25)",
      [],
    )

    let orig_ip = plan.interaction("swap_ab").unwrap()
    assert_true(orig_ip.layers[0].has_cross_table_war_cycle)
    assert_eq(orig_ip.isolation, @plan.IsolationLevel::Serializable)

    // 1. Positive control: under Serializable, swap_ab executes Mode A (CrossTableWarSiblingCteTag)
    eng.reset_executed_op_tags()
    let _ = eng.dispatch("swap_ab")
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag),
    )
    assert_eq(
      eng.read_table("wb_m3s2_war_a")[0].get("v"),
      Some(@driver.SqlValue::Int(25L)),
    )
    assert_eq(
      eng.read_table("wb_m3s2_war_b")[0].get("v"),
      Some(@driver.SqlValue::Int(10L)),
    )

    // 2. Defense-in-depth test: force a synthetic ReadCommitted CompiledInteractionPlan with
    //    `has_cross_table_war_cycle == true` directly through `execute_dispatch_attempt_in_tx`.
    //    Engine MUST skip Mode A (0 CrossTableWarSiblingCteTag) and produce exact swap via Mode D!
    let synthetic_rc_ip : @plan.CompiledInteractionPlan = {
      ..orig_ip,
      isolation: @plan.IsolationLevel::ReadCommitted,
      group_gate_mode: @plan.GroupGateMode::NoGate,
    }
    let inter_decl = plan.interaction_decl("swap_ab").unwrap()
    let (root_decls, rule_decls) = eng.build_runtime_decls_for_interaction(
      inter_decl,
    )
    eng.reset_executed_op_tags()
    let tx = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let out = eng.execute_dispatch_attempt_in_tx(
      tx,
      synthetic_rc_ip,
      inter_decl,
      root_decls,
      rule_decls,
      DispatchInput::new(),
      1,
    )
    pg.commit(tx)
    match out {
      DispatchTxOutcome::Completed(_) => ()
      DispatchTxOutcome::EscalateToExclusiveGroupGate =>
        fail("unexpected escalation in NoGate whitebox test")
    }
    let mut mode_a_cnt : Int32 = 0
    for pair in eng.executed_op_tag_counts() {
      if pair.0 == @sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag {
        mode_a_cnt = pair.1
      }
    }
    assert_eq(mode_a_cnt, 0)
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::FoldWriteBackWithChangeTag),
    )
    // Values swapped back (25, 10) -> (10, 25) cleanly via Mode D!
    assert_eq(
      eng.read_table("wb_m3s2_war_a")[0].get("v"),
      Some(@driver.SqlValue::Int(10L)),
    )
    assert_eq(
      eng.read_table("wb_m3s2_war_b")[0].get("v"),
      Some(@driver.SqlValue::Int(25L)),
    )
  })
}
