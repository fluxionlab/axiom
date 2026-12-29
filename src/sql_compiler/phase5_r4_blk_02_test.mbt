///|
/// Phase 5 M-01 / S1.1 `R4-BLK-02` SQL compiler regression test (`wasm-gc` + `native` + `js`):
/// Verifies `compile_plan` compiles `ExternalProcessSettleLockCheck` against the exact bound
/// 2nd / 3rd `StateRole` column rather than hardcoding the entity's first `StateRole` column.

///|
priv enum P5SqlMultiEnt {
  Witness
}

///|
fn p5sql_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
test "phase5_r4_blk_02_sql: ExternalProcessSettleLockCheck binds 2nd and 3rd StateRole columns" {
  let (auth_o, _ent_o, (c_ord, c_rev, c_kyc, c_note)) = @ontology.define_entity(
    P5SqlMultiEnt::Witness,
    "p5sql_ord",
    fn(m) {
      let ord = m.state_col("order_state", states=["draft", "active"], initial_states=[
        "draft",
      ])
      let rev = m.state_col(
        "review_state",
        states=["rev_idle", "rev_dispatched", "rev_done", "rev_cancelled"],
        initial_states=["rev_idle"],
      )
      let kyc = m.state_col(
        "kyc_state",
        states=["kyc_idle", "kyc_dispatched", "kyc_verified"],
        initial_states=["kyc_idle"],
      )
      let note = m.registered_string("note")
      (ord, rev, kyc, note)
    },
  )
  let spec_o = auth_o.build_spec()
  let t_rev_ok = auth_o.export_transition(
    "t_rev_ok",
    from_states=Some(["rev_dispatched"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_o, c_rev, "rev_done")]),
  )
  let t_kyc_ok = auth_o.export_transition(
    "t_kyc_ok",
    from_states=Some(["kyc_dispatched"]),
    body=@ontology.patch_stmt([
      @ontology.patch_state(auth_o, c_kyc, "kyc_verified"),
    ]),
  )
  let match_host = @ontology.MatchSpec::MatchByColEq(
    target_col="id",
    scalar=@ontology.ScalarRef::ParamScalar("host_id"),
    extra_filter=None,
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "p5sql_mod",
      entities=[spec_o],
      interactions=[
        @ontology.InteractionDecl::new(
          "rev_ok",
          params=[p5sql_param("host_id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action("a_rev_ok", t_rev_ok, match_spec=match_host),
          ],
        ),
        @ontology.InteractionDecl::new(
          "kyc_ok",
          params=[p5sql_param("host_id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action("a_kyc_ok", t_kyc_ok, match_spec=match_host),
          ],
        ),
      ],
      external_processes=[
        @ontology.ExternalProcessDecl::new(
          name="ep_rev",
          host_entity="p5sql_ord",
          trigger_state=Some("rev_dispatched"),
          active_states=["rev_dispatched"],
          late_success_host_states=["rev_cancelled"],
          compensation_kind=Some("comp_rev"),
          input_cols=[@ontology.project_field(c_note)],
          on_success_interaction=Some("rev_ok"),
          host_id_param="host_id",
        ),
        @ontology.ExternalProcessDecl::new(
          name="ep_kyc",
          host_entity="p5sql_ord",
          trigger_state=Some("kyc_dispatched"),
          active_states=["kyc_dispatched"],
          input_cols=[@ontology.project_field(c_note)],
          on_success_interaction=Some("kyc_ok"),
          host_id_param="host_id",
        ),
      ],
    ),
  ])
  let bundle = @sql_compiler.compile_plan(plan)
  let mut rev_sql = ""
  let mut kyc_sql = ""
  for op in bundle.external_process_ops {
    match op {
      @sql_compiler.SqlPlanOp::ExternalProcessSettleLockCheck(
        process="ep_rev",
        sql~,
        ..
      ) => rev_sql = sql
      @sql_compiler.SqlPlanOp::ExternalProcessSettleLockCheck(
        process="ep_kyc",
        sql~,
        ..
      ) => kyc_sql = sql
      _ => ()
    }
  }
  assert_true(rev_sql.contains("h.\"review_state\"::text"))
  assert_true(!rev_sql.contains("h.\"order_state\""))
  assert_true(kyc_sql.contains("h.\"kyc_state\"::text"))
  assert_true(!kyc_sql.contains("h.\"order_state\""))

  // Also verify compile_plan_time_branches_for_entity uses the exact StateRole column owning from_states[0]
  let mut saw_rev_from = false
  let mut saw_kyc_from = false
  for entry in bundle.interaction_ops {
    for op in entry.1 {
      match op {
        @sql_compiler.SqlPlanOp::SetUpdateWithChange(sql~, ..) => {
          if sql.contains("t.\"review_state\" IN ('rev_dispatched')") {
            saw_rev_from = true
          }
          if sql.contains("t.\"kyc_state\" IN ('kyc_dispatched')") {
            saw_kyc_from = true
          }
        }
        _ => ()
      }
    }
  }
  assert_true(saw_rev_from)
  assert_true(saw_kyc_from)
  let _ = c_ord
}
