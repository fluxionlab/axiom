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
