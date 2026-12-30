///|
/// `D-12` static planner regression test:
/// Any conflict group containing a cross-table WAR cycle (`has_cross_table_war_cycle == true`)
/// MUST fail closed to `IsolationLevel::Serializable` with `fail_closed_reason = Some("has_cross_table_war_cycle")`
/// so Mode A (`CrossTableWarSiblingCte`) runs strictly under `Serializable` while `ReadCommitted`
/// strictly forbids Mode A (`D-08.6`).

///|
priv enum M03S2WarA {
  Witness
}

///|
priv enum M03S2WarB {
  Witness
}

///|
test "m03_s2_d12_war_cycle_fail_closed_serializable: cross-table WAR cycle conflict group stays Serializable" {
  let (auth_a, _ent_a, a_v) = @ontology.define_entity(
    M03S2WarA::Witness,
    "m3s2_war_a",
    fn(m) { m.registered_int("v") },
  )
  let (auth_b, _ent_b, b_v) = @ontology.define_entity(
    M03S2WarB::Witness,
    "m3s2_war_b",
    fn(m) { m.registered_int("v") },
  )
  let tr_a = auth_a.export_transition(
    "tr_a",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_a,
        a_v,
        @ontology.Expr::EntityCol(
          entity="m3s2_war_b",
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
          entity="m3s2_war_a",
          row_id_expr=@ontology.Expr::LitString("a1"),
          col="v",
        ),
      ),
    ]),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m3s2_war_mod",
      entities=[auth_a.build_spec(), auth_b.build_spec()],
      interactions=[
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
  let swap_ip = plan.interaction("swap_ab").unwrap()
  assert_true(swap_ip.layers[0].has_cross_table_war_cycle)
  assert_eq(swap_ip.isolation, @plan.IsolationLevel::Serializable)
  assert_eq(swap_ip.group_gate_mode, @plan.GroupGateMode::NoGate)
  assert_false(swap_ip.requires_step2_runtime_protocol)
  let cg = plan.conflict_group(swap_ip.conflict_group_id).unwrap()
  assert_false(cg.whole_group_rc)
  assert_eq(cg.gate_id, None)
  assert_eq(cg.fail_closed_reason, Some("has_cross_table_war_cycle"))
}
