///|
/// Phase 4 M-01 / S1.1 PostgreSQL 18.7 dual-target (`native` + `js`) runtime regression
/// for `R3-A-06` multi-`StateRole` column alignment in both Mode C (`set_pushdown.mbt`)
/// and Mode D (`fold.mbt`):
/// Verifies that an entity with two distinct `StateRole` columns (`order_state` and `pay_state`)
/// executes `from_states`, `valid_from_states`, `Delete` with `from_states`, and `reached_state`
/// against the declared second `StateRole` column (`pay_state`) rather than blindly reading the
/// entity's first `StateRole` column (`order_state`).

///|
priv enum P4A06MultiEnt {
  Witness
}

///|
fn p4a06_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
async test "r3_a06_pg: multi-StateRole entity honors second state column in Mode C and Mode D" {
  @driver.with_isolated_pg_db("p4a06_multi_state", async fn(pg) {
    let (auth, ent, (c_ord, c_pay, c_note)) = @ontology.define_entity(
      P4A06MultiEnt::Witness,
      "p4a06_order",
      fn(m) {
        let ord = m.state_col("order_state", states=["draft", "confirmed"], initial_states=[
          "draft",
        ])
        let pay = m.state_col(
          "pay_state",
          states=["unpaid", "paid", "refunded"],
          initial_states=["unpaid"],
        )
        let note = m.registered_string("note")
        (ord, pay, note)
      },
    )
    let spec = auth.build_spec()

    let b_create = auth.export_birth(
      "create_order",
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth, c_ord, "draft"),
        @ontology.patch_state(auth, c_pay, "unpaid"),
        @ontology.patch_set(auth, c_note, @ontology.Expr::LitString("init")),
      ]),
    )
    // Mode C update targeting the SECOND state column `pay_state` (`from_states = ["unpaid"]`)
    let tr_pay_mode_c = auth.export_transition(
      "mark_paid_mode_c",
      from_states=Some(["unpaid"]),
      valid_from_states=Some(["unpaid"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth, c_pay, "paid"),
        @ontology.patch_set(auth, c_note, @ontology.Expr::LitString("paid_c")),
      ]),
    )
    // Mode D collision pair targeting the SECOND state column `pay_state` (`from_states = ["paid"]`)
    let tr_refund_1 = auth.export_transition(
      "refund_step1",
      from_states=Some(["paid"]),
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth, c_note, @ontology.Expr::LitString("ref_1")),
      ]),
    )
    let tr_refund_2 = auth.export_transition(
      "refund_step2",
      from_states=Some(["paid"]),
      valid_from_states=Some(["paid"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth, c_pay, "refunded"),
        @ontology.patch_set(auth, c_note, @ontology.Expr::LitString("ref_2")),
      ]),
    )
    // Cascade on entering `pay_state = "refunded"` updates `order_state -> "confirmed"`
    let tr_confirm_on_refund = auth.export_transition(
      "confirm_on_refund",
      from_states=Some(["draft"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth, c_ord, "confirmed"),
      ]),
    )
    let rule_on_refund = @ontology.bind_transition_on_enter(
      "r_confirm_on_refund",
      ent,
      cause_state="refunded",
      tr_confirm_on_refund,
      match_spec=@ontology.MatchSpec::MatchSelf,
    )
    // Mode C delete gated on SECOND state column `pay_state` (`from_states = ["refunded"]`)
    let tr_del_refunded = auth.export_transition(
      "del_refunded",
      from_states=Some(["refunded"]),
      body=@ontology.delete_stmt(auth),
    )

    let match_id = @ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("id"),
      extra_filter=None,
    )
    let inter_create = @ontology.InteractionDecl::new(
      "create_order",
      params=[p4a06_param("id", @ontology.ColumnValueType::Text)],
      actions=[
        @ontology.bind_birth_action(
          "a_create",
          b_create,
          id_expr=@ontology.Expr::Param("id"),
        ),
      ],
    )
    let inter_pay_c = @ontology.InteractionDecl::new(
      "pay_order_c",
      params=[p4a06_param("id", @ontology.ColumnValueType::Text)],
      actions=[
        @ontology.bind_action("a_pay_c", tr_pay_mode_c, match_spec=match_id),
      ],
    )
    // Two colliding ordered actions on the same row force Mode D fold execution!
    let inter_refund_d = @ontology.InteractionDecl::new(
      "refund_order_d",
      params=[p4a06_param("id", @ontology.ColumnValueType::Text)],
      actions=[
        @ontology.bind_action(
          "a_ref_1",
          tr_refund_1,
          match_spec=match_id,
          order=Some(@ontology.OrderSpec::ConstOrder(1L)),
          binding_ordinal=1,
        ),
        @ontology.bind_action(
          "a_ref_2",
          tr_refund_2,
          match_spec=match_id,
          order=Some(@ontology.OrderSpec::ConstOrder(2L)),
          binding_ordinal=2,
        ),
      ],
    )
    let inter_del_c = @ontology.InteractionDecl::new(
      "del_refunded_c",
      params=[p4a06_param("id", @ontology.ColumnValueType::Text)],
      actions=[
        @ontology.bind_action("a_del_c", tr_del_refunded, match_spec=match_id),
      ],
    )

    let mod_s : @ontology.SchemaModule = {
      name: "p4a06_mod",
      entities: ReadOnlyArray::from_array([spec]),
      cascade_rules: ReadOnlyArray::from_array([rule_on_refund]),
      interactions: ReadOnlyArray::from_array([
        inter_create, inter_pay_c, inter_refund_d, inter_del_c,
      ]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    }
    let plan = @plan.compile_modules([mod_s])
    let eng = @engine.Engine::open(pg, plan)

    let inp_o1 = @engine.DispatchInput::new(
      params=Map([("id", @driver.SqlValue::Text("o1"))]),
    )
    let _ = eng.dispatch("create_order", input=inp_o1)

    // 1. Mode C update gated on pay_state="unpaid" MUST match and transition pay_state -> "paid"
    let _ = eng.dispatch("pay_order_c", input=inp_o1)
    let r1 = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"order_state\", \"pay_state\", \"note\" FROM \"p4a06_order\" WHERE \"id\" = 'o1'",
      [],
    )
    assert_eq(r1.length(), 1)
    assert_eq(r1[0].get_at(0), Some(@driver.SqlValue::Text("draft")))
    assert_eq(r1[0].get_at(1), Some(@driver.SqlValue::Text("paid")))
    assert_eq(r1[0].get_at(2), Some(@driver.SqlValue::Text("paid_c")))

    // 2. Mode D fold gated on pay_state="paid" -> "refunded" -> "ref_2", plus cascade -> order_state="confirmed"
    let _ = eng.dispatch("refund_order_d", input=inp_o1)
    let r2 = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"order_state\", \"pay_state\", \"note\" FROM \"p4a06_order\" WHERE \"id\" = 'o1'",
      [],
    )
    assert_eq(r2.length(), 1)
    assert_eq(r2[0].get_at(0), Some(@driver.SqlValue::Text("confirmed")))
    assert_eq(r2[0].get_at(1), Some(@driver.SqlValue::Text("refunded")))
    assert_eq(r2[0].get_at(2), Some(@driver.SqlValue::Text("ref_2")))

    // 3. Mode C delete gated on pay_state="refunded" MUST delete row o1
    let _ = eng.dispatch("del_refunded_c", input=inp_o1)
    let r3 = @driver.DatabaseDriver::query(
      pg,
      "SELECT count(*) FROM \"p4a06_order\"",
      [],
    )
    assert_eq(r3[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
  })
}

///|
priv enum P4A06WarA {
  Witness
}

///|
priv enum P4A06WarB {
  Witness
}

///|
priv enum P4A06MixEnt {
  Witness
}

///|
async test "r3_a06_pg_mode_a: CrossTableWarSiblingCte honors second StateRole col and falls back cleanly on valid_from_states" {
  @driver.with_isolated_pg_db("p4a06_mode_a_war", async fn(pg) {
    let (auth_a, _, (a_ord, a_pay, a_note)) = @ontology.define_entity(
      P4A06WarA::Witness,
      "p4a06_war_a",
      fn(m) {
        let ord = m.state_col("ord_state", states=["draft", "confirmed"], initial_states=[
          "draft",
        ])
        let pay = m.state_col(
          "pay_state",
          states=["unpaid", "paid", "refunded"],
          initial_states=["unpaid"],
        )
        let note = m.registered_string("note")
        (ord, pay, note)
      },
    )
    let (auth_b, _, b_note) = @ontology.define_entity(
      P4A06WarB::Witness,
      "p4a06_war_b",
      fn(m) { m.registered_string("note") },
    )
    let spec_a = auth_a.build_spec()
    let spec_b = auth_b.build_spec()

    let b_create_a = auth_a.export_birth(
      "create_a",
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_a, a_ord, "draft"),
        @ontology.patch_state(auth_a, a_pay, "unpaid"),
        @ontology.patch_set(auth_a, a_note, @ontology.Expr::LitString("o_init")),
      ]),
    )
    let b_create_b = auth_b.export_birth(
      "create_b",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_b, b_note, @ontology.Expr::LitString("p_init")),
      ]),
    )

    // True cross-table WAR cycle: A reads B.note & writes A.note + A.pay_state (gated on 2nd StateRole col `pay_state="unpaid"`),
    // while B reads A.note & writes B.note.
    let tr_swap_a = auth_a.export_transition(
      "swap_a",
      from_states=Some(["unpaid"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_a, a_pay, "paid"),
        @ontology.patch_set(
          auth_a,
          a_note,
          @ontology.Expr::EntityCol(
            entity="p4a06_war_b",
            row_id_expr=@ontology.Expr::LitString("b1"),
            col="note",
          ),
        ),
      ]),
    )
    let tr_swap_b = auth_b.export_transition(
      "swap_b",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_b,
          b_note,
          @ontology.Expr::EntityCol(
            entity="p4a06_war_a",
            row_id_expr=@ontology.Expr::LitString("a1"),
            col="note",
          ),
        ),
      ]),
    )

    // WAR cycle with `valid_from_states` on A (should safely fall back from Mode A to Mode D
    // and enforce `valid_from_states` rather than bypassing it!).
    let tr_vf_a = auth_a.export_transition(
      "vf_swap_a",
      valid_from_states=Some(["unpaid"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_a, a_pay, "refunded"),
        @ontology.patch_set(
          auth_a,
          a_note,
          @ontology.Expr::EntityCol(
            entity="p4a06_war_b",
            row_id_expr=@ontology.Expr::LitString("b1"),
            col="note",
          ),
        ),
      ]),
    )

    let inter_seed = @ontology.InteractionDecl::new("seed_war", actions=[
      @ontology.bind_birth_action(
        "seed_a",
        b_create_a,
        id_expr=@ontology.Expr::LitString("a1"),
      ),
      @ontology.bind_birth_action(
        "seed_b",
        b_create_b,
        id_expr=@ontology.Expr::LitString("b1"),
      ),
    ])
    let inter_war = @ontology.InteractionDecl::new("war_swap", actions=[
      @ontology.bind_action(
        "act_a",
        tr_swap_a,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
      ),
      @ontology.bind_action(
        "act_b",
        tr_swap_b,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
      ),
    ])
    let inter_war_vf = @ontology.InteractionDecl::new("war_swap_vf", actions=[
      @ontology.bind_action(
        "act_vf_a",
        tr_vf_a,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
      ),
      @ontology.bind_action(
        "act_vf_b",
        tr_swap_b,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
      ),
    ])

    let mod_s : @ontology.SchemaModule = {
      name: "p4a06_war_mod",
      entities: ReadOnlyArray::from_array([spec_a, spec_b]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([
        inter_seed, inter_war, inter_war_vf,
      ]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    }
    let plan = @plan.compile_modules([mod_s])
    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch("seed_war", input=@engine.DispatchInput::new())

    // 1. Mode A WAR cycle MUST execute CrossTableWarSiblingCteTag and match pay_state="unpaid" -> "paid"
    eng.reset_executed_op_tags()
    let _ = eng.dispatch("war_swap", input=@engine.DispatchInput::new())
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag),
      msg="expected Mode A CrossTableWarSiblingCteTag to execute",
    )
    let ra = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"ord_state\", \"pay_state\", \"note\" FROM \"p4a06_war_a\" WHERE \"id\" = 'a1'",
      [],
    )
    let rb = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"note\" FROM \"p4a06_war_b\" WHERE \"id\" = 'b1'",
      [],
    )
    assert_eq(
      (ra[0].get_at(0), ra[0].get_at(1), ra[0].get_at(2)),
      (
        Some(@driver.SqlValue::Text("draft")),
        Some(@driver.SqlValue::Text("paid")),
        Some(@driver.SqlValue::Text("p_init")),
      ),
    )
    assert_eq(rb[0].get_at(0), Some(@driver.SqlValue::Text("o_init")))

    // 2. WAR cycle with `valid_from_states=Some(["unpaid"])` on row now in `pay_state="paid"`
    // MUST fall back from Mode A to Mode D and raise SafetyViolation("VALID_FROM_STATES_VIOLATION").
    eng.reset_executed_op_tags()
    let mut got_vf_violation = false
    try {
      let _ = eng.dispatch("war_swap_vf", input=@engine.DispatchInput::new())
    } catch {
      @engine.EngineError::SafetyViolation(kind~, ..) =>
        if kind == "VALID_FROM_STATES_VIOLATION" {
          got_vf_violation = true
        }
      _ => ()
    }
    assert_true(
      got_vf_violation,
      msg="Mode A must fall back to Mode D on valid_from_states and raise VALID_FROM_STATES_VIOLATION",
    )
  })
}

///|
async test "r3_a06_pg_mode_b: MixedFoldSetSinglePublish honors second StateRole col in set_decls" {
  @driver.with_isolated_pg_db("p4a06_mode_b_mix", async fn(pg) {
    let (auth, _, (c_ord, c_pay, c_bal, c_note)) = @ontology.define_entity(
      P4A06MixEnt::Witness,
      "p4a06_mix",
      fn(m) {
        let ord = m.state_col("order_state", states=["draft", "confirmed"], initial_states=[
          "draft",
        ])
        let pay = m.state_col("pay_state", states=["unpaid", "paid"], initial_states=[
          "unpaid",
        ])
        let bal = m.registered_int("bal")
        let note = m.registered_string("note")
        (ord, pay, bal, note)
      },
    )
    let spec = auth.build_spec()

    let b_create = auth.export_birth(
      "create_mix",
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth, c_ord, "draft"),
        @ontology.patch_state(auth, c_pay, "unpaid"),
        @ontology.patch_set(auth, c_bal, @ontology.Expr::LitInt(10L)),
        @ontology.patch_set(auth, c_note, @ontology.Expr::LitString("init")),
      ]),
    )
    // Colliding ordered fold_decls on `bal` (force fold on `p4a06_mix` for `o1`)
    let tr_f1 = auth.export_transition(
      "fold_add_1",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth,
          c_bal,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::TargetCol(entity="p4a06_mix", col="bal"),
            @ontology.Expr::LitInt(5L),
          ),
        ),
      ]),
    )
    let tr_f2 = auth.export_transition(
      "fold_add_2",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth,
          c_bal,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::TargetCol(entity="p4a06_mix", col="bal"),
            @ontology.Expr::LitInt(15L),
          ),
        ),
      ]),
    )
    // Non-colliding set_decl on `o2` writing `pay_state` (gated on 2nd StateRole col `pay_state="unpaid"`)
    let tr_set_pay = auth.export_transition(
      "set_pay_o2",
      from_states=Some(["unpaid"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth, c_pay, "paid")]),
    )
    // Companion non-colliding set_decl on `o2` writing `note` (no `from_states`)
    let tr_set_note = auth.export_transition(
      "set_note_o2",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth, c_note, @ontology.Expr::LitString("n2")),
      ]),
    )

    let inter_seed = @ontology.InteractionDecl::new("seed_mix", actions=[
      @ontology.bind_birth_action(
        "seed_o1",
        b_create,
        id_expr=@ontology.Expr::LitString("o1"),
      ),
      @ontology.bind_birth_action(
        "seed_o2",
        b_create,
        id_expr=@ontology.Expr::LitString("o2"),
      ),
    ])
    let inter_mix = @ontology.InteractionDecl::new("run_mix", actions=[
      @ontology.bind_action(
        "a_f1",
        tr_f1,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
        order=Some(@ontology.OrderSpec::ConstOrder(1L)),
        binding_ordinal=1,
      ),
      @ontology.bind_action(
        "a_f2",
        tr_f2,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="o1"),
        order=Some(@ontology.OrderSpec::ConstOrder(2L)),
        binding_ordinal=2,
      ),
      @ontology.bind_action(
        "a_set_pay",
        tr_set_pay,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="o2"),
      ),
      @ontology.bind_action(
        "a_set_note",
        tr_set_note,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="o2"),
      ),
    ])

    let mod_s : @ontology.SchemaModule = {
      name: "p4a06_mix_mod",
      entities: ReadOnlyArray::from_array([spec]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([inter_seed, inter_mix]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    }
    let plan = @plan.compile_modules([mod_s])
    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch("seed_mix", input=@engine.DispatchInput::new())

    eng.reset_executed_op_tags()
    let _ = eng.dispatch("run_mix", input=@engine.DispatchInput::new())
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::MixedFoldSetSinglePublishTag),
      msg="expected Mode B MixedFoldSetSinglePublishTag to execute",
    )
    let r1 = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"bal\" FROM \"p4a06_mix\" WHERE \"id\" = 'o1'",
      [],
    )
    let r2 = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"order_state\", \"pay_state\", \"note\" FROM \"p4a06_mix\" WHERE \"id\" = 'o2'",
      [],
    )
    assert_eq(r1[0].get_at(0), Some(@driver.SqlValue::Int(30L)))
    assert_eq(
      (r2[0].get_at(0), r2[0].get_at(1), r2[0].get_at(2)),
      (
        Some(@driver.SqlValue::Text("draft")),
        Some(@driver.SqlValue::Text("paid")),
        Some(@driver.SqlValue::Text("n2")),
      ),
    )
  })
}
