///|
/// SQL query-count probes and concurrency verification for O(1) persisted
/// `(total_count, matched_count)` dual-counter maintenance in `Every` and `Any`
/// across `Global`, `InlineFkChild`, `JoinTableLink`, and `KeyEquiJoin` bindings
/// on both SQLite and PostgreSQL.

///|
fn bool_probe_read_bool(v : @driver.SqlValue?) -> Bool {
  match v {
    Some(@driver.SqlValue::Bool(b)) => b
    Some(@driver.SqlValue::Int(i)) => i != 0L
    _ => false
  }
}

///|
fn build_bool_agg_zero_scan_schema() -> @core.Schema raise Error {
  let ok_exp = @core.BoolExp::atom("ok", @core.MatchOp::Eq(Json::boolean(true)))
  let flag_exp = @core.BoolExp::atom(
    "flagged",
    @core.MatchOp::Eq(Json::boolean(true)),
  )
  let link_approved = @core.BoolExp::atom(
    "approved",
    @core.MatchOp::Eq(Json::boolean(true)),
  )
  let cross_ok = @core.BoolExp::And(
    @core.BoolExp::atom("approved", @core.MatchOp::Eq(Json::boolean(true))),
    @core.BoolExp::atom("target.ready", @core.MatchOp::Eq(Json::boolean(true))),
  )

  let global_item = @core.Entity::new("BoolProbeItem", properties=[
    @core.Property::boolean("ok"),
    @core.Property::boolean("flagged"),
  ])

  let team = @core.Entity::new("BoolProbeTeam", properties=[
    @core.Property::string("name"),
    @core.Property::boolean(
      "all_ok_vac",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BoolProbeTask",
          property_name: Some("tasks"),
          match_exp: Some(ok_exp),
          attribute_query: ["ok"],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
    @core.Property::boolean(
      "all_ok_ne",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BoolProbeTask",
          property_name: Some("tasks"),
          match_exp: Some(ok_exp),
          attribute_query: ["ok"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.Property::boolean(
      "any_flagged",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "BoolProbeTask",
          property_name: Some("tasks"),
          match_exp: Some(flag_exp),
          attribute_query: ["flagged"],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "all_links_approved_ne",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BoolProbeTeamTags",
          property_name: Some("tags"),
          match_exp: Some(link_approved),
          attribute_query: ["approved"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.Property::boolean(
      "any_tag_ready_approved",
      nullable=true,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "BoolProbeTeamTags",
          property_name: Some("tags"),
          match_exp: Some(cross_ok),
          attribute_query: ["approved", "target.ready"],
          callback_name: None,
        }),
      ),
    ),
  ])

  let task = @core.Entity::new("BoolProbeTask", properties=[
    @core.Property::boolean("ok"),
    @core.Property::boolean("flagged"),
  ])

  let tag = @core.Entity::new("BoolProbeTag", properties=[
    @core.Property::boolean("ready"),
  ])

  let group = @core.Entity::new("BoolProbeGroup", properties=[
    @core.Property::string("group_key"),
    @core.Property::boolean("all_ok_vac", nullable=true),
    @core.Property::boolean("all_ok_ne", nullable=true),
    @core.Property::boolean("any_flagged", nullable=true),
  ])

  let entry = @core.Entity::new("BoolProbeEntry", properties=[
    @core.Property::string("group_key", nullable=true),
    @core.Property::boolean("ok"),
    @core.Property::boolean("flagged"),
  ])

  let team_tasks = @core.Relation::new(
    name=Some("BoolProbeTeamTasks"),
    source="BoolProbeTeam",
    source_property="tasks",
    target="BoolProbeTask",
    target_property="team",
    cardinality=@core.Cardinality::OneToMany,
  )

  let team_tags = @core.Relation::new(
    name=Some("BoolProbeTeamTags"),
    source="BoolProbeTeam",
    source_property="tags",
    target="BoolProbeTag",
    target_property="teams",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::boolean("approved")],
  )

  let dicts = [
    @core.RealDictionary::new(
      "g_probe_every_vac",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BoolProbeItem",
          property_name: None,
          match_exp: Some(ok_exp),
          attribute_query: ["ok"],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_probe_every_ne",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BoolProbeItem",
          property_name: None,
          match_exp: Some(ok_exp),
          attribute_query: ["ok"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_probe_any_flagged",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "BoolProbeItem",
          property_name: None,
          match_exp: Some(flag_exp),
          attribute_query: ["flagged"],
          callback_name: None,
        }),
      ),
    ),
  ]

  let equi_join = @core.JoinKeySpec::equi_join([
    @core.KeyEquiJoinPair::new(
      host_property="group_key",
      source_property="group_key",
    ),
  ])

  let fail_tx = @core.Interaction::public(
    name="bool_probe_fail_tx",
    action=@core.Action::new("bool_probe_fail_tx"),
  )

  let mod_def = @core.SchemaModule::new(
    "bool_probe_mod",
    entities=[global_item, team, task, tag, group, entry],
    relations=[team_tasks, team_tags],
    dictionaries=dicts,
    interactions=[fail_tx],
    computation_bindings=[
      @core.ComputationBinding::new(
        id=Some("grp_all_ok_vac"),
        target=@core.BindingTarget::Property(
          record="BoolProbeGroup",
          property="all_ok_vac",
        ),
        join_key=Some(equi_join),
        spec=@core.ComputationSpec::Every(
          @core.EverySpec::new(
            record_name="BoolProbeEntry",
            match_exp=Some(ok_exp),
            not_empty=false,
          ),
        ),
      ),
      @core.ComputationBinding::new(
        id=Some("grp_all_ok_ne"),
        target=@core.BindingTarget::Property(
          record="BoolProbeGroup",
          property="all_ok_ne",
        ),
        join_key=Some(equi_join),
        spec=@core.ComputationSpec::Every(
          @core.EverySpec::new(
            record_name="BoolProbeEntry",
            match_exp=Some(ok_exp),
            not_empty=true,
          ),
        ),
      ),
      @core.ComputationBinding::new(
        id=Some("grp_any_flagged"),
        target=@core.BindingTarget::Property(
          record="BoolProbeGroup",
          property="any_flagged",
        ),
        join_key=Some(equi_join),
        spec=@core.ComputationSpec::Any(
          @core.AnySpec::new(
            record_name="BoolProbeEntry",
            match_exp=Some(flag_exp),
          ),
        ),
      ),
    ],
  )
  @core.Schema::compile([mod_def])
}

///|
async fn run_bool_agg_witness_loss_probe(
  raw_drv : &@driver.DatabaseDriver,
  label : String,
) -> Unit raise Error {
  let schema = build_bool_agg_zero_scan_schema()
  let spy = CompSqlSpyDriver::new(raw_drv)
  let drv : &@driver.DatabaseDriver = (spy : &@driver.DatabaseDriver)
  let tracer = @computations.ExecutionTraceBook::new()

  let ctrl = @runtime.Controller::new(schema, drv)
  @computations.register_builtin_computations_on_controller(
    ctrl,
    tracer=Some(tracer),
  )
  ctrl.register_action("bool_probe_fail_tx", async fn(wctx, _ictx) {
    let _ = wctx.create_fact(
      "BoolProbeItem",
      Map([
        ("ok", @driver.SqlValue::Bool(false)),
        ("flagged", @driver.SqlValue::Bool(true)),
      ]),
    )
    raise @runtime.RuntimeError::ComputationFailed(
      computation="bool_probe_fail_tx",
      message="intentional rollback to test dual-counter atomicity",
    )
  })
  ctrl.setup()

  // Seed hosts & multi-row source sets across all 4 bindings
  let gi1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolProbeItem",
      Map([
        ("ok", @driver.SqlValue::Bool(true)),
        ("flagged", @driver.SqlValue::Bool(true)),
      ]),
    )
  let gi2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolProbeItem",
      Map([
        ("ok", @driver.SqlValue::Bool(false)),
        ("flagged", @driver.SqlValue::Bool(false)),
      ]),
    )
  let gi1_id = gi1.id().unwrap()
  let gi2_id = gi2.id().unwrap()

  let tm1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolProbeTeam",
      Map([("name", @driver.SqlValue::Text("Team1"))]),
    )
  let tm2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolProbeTeam",
      Map([("name", @driver.SqlValue::Text("Team2"))]),
    )
  let tm1_id = tm1.id().unwrap()
  let tm2_id = tm2.id().unwrap()

  let tk1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolProbeTask",
      Map([
        ("ok", @driver.SqlValue::Bool(true)),
        ("flagged", @driver.SqlValue::Bool(true)),
        ("team", @driver.SqlValue::Text(tm1_id)),
      ]),
    )
  let tk2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolProbeTask",
      Map([
        ("ok", @driver.SqlValue::Bool(false)),
        ("flagged", @driver.SqlValue::Bool(false)),
        ("team", @driver.SqlValue::Text(tm1_id)),
      ]),
    )
  let tk1_id = tk1.id().unwrap()
  let tk2_id = tk2.id().unwrap()

  let tg1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("BoolProbeTag", Map([("ready", @driver.SqlValue::Bool(true))]))
  let tg2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolProbeTag",
      Map([("ready", @driver.SqlValue::Bool(false))]),
    )
  let tg1_id = tg1.id().unwrap()
  let tg2_id = tg2.id().unwrap()
  let lk1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "BoolProbeTeamTags",
      tm1_id,
      tg1_id,
      properties=Map([("approved", @driver.SqlValue::Bool(true))]),
    )
  let lk2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "BoolProbeTeamTags",
      tm1_id,
      tg2_id,
      properties=Map([("approved", @driver.SqlValue::Bool(false))]),
    )
  let lk1_id = lk1.id().unwrap()
  let lk2_id = lk2.id().unwrap()

  let g1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolProbeGroup",
      Map([("group_key", @driver.SqlValue::Text("G1"))]),
    )
  let g2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolProbeGroup",
      Map([("group_key", @driver.SqlValue::Text("G2"))]),
    )
  let g1_id = g1.id().unwrap()
  let g2_id = g2.id().unwrap()
  let e1 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolProbeEntry",
      Map([
        ("group_key", @driver.SqlValue::Text("G1")),
        ("ok", @driver.SqlValue::Bool(true)),
        ("flagged", @driver.SqlValue::Bool(true)),
      ]),
    )
  let e2 = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolProbeEntry",
      Map([
        ("group_key", @driver.SqlValue::Text("G1")),
        ("ok", @driver.SqlValue::Bool(false)),
        ("flagged", @driver.SqlValue::Bool(false)),
      ]),
    )
  let e1_id = e1.id().unwrap()
  let e2_id = e2.id().unwrap()

  tracer.reset_all()

  // --- 1. Global witness-loss delete (false -> restores Every) & true->false flip (clears Any) ---
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "BoolProbeItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(gi2_id)),
    )
  assert_eq(
    spy.count_selects_after_write_on("BoolProbeItem"),
    0,
    msg=label + ": global delete false member scanned BoolProbeItem",
  )
  assert_true(bool_probe_read_bool(ctrl.get_global_value("g_probe_every_vac")))
  assert_true(bool_probe_read_bool(ctrl.get_global_value("g_probe_every_ne")))
  assert_true(
    bool_probe_read_bool(ctrl.get_global_value("g_probe_any_flagged")),
  )

  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolProbeItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(gi1_id)),
      Map([("flagged", @driver.SqlValue::Bool(false))]),
    )
  assert_eq(
    spy.count_selects_after_write_on("BoolProbeItem"),
    0,
    msg=label + ": global Any true->false flip scanned BoolProbeItem",
  )
  assert_false(
    bool_probe_read_bool(ctrl.get_global_value("g_probe_any_flagged")),
  )

  // Rollback atomicity: failed tx inserts a false/flagged row then aborts -> dual counters MUST roll back!
  let mut saw_rollback = false
  try {
    let _ = ctrl.dispatch(
      "bool_probe_fail_tx",
      @runtime.InteractionContext::new(),
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(..) => saw_rollback = true
    _ => ()
  }
  assert_true(saw_rollback)
  assert_true(bool_probe_read_bool(ctrl.get_global_value("g_probe_every_vac")))
  assert_true(bool_probe_read_bool(ctrl.get_global_value("g_probe_every_ne")))
  assert_false(
    bool_probe_read_bool(ctrl.get_global_value("g_probe_any_flagged")),
  )

  // Delete last true member -> Every(not_empty=true) becomes false, Every(vacuous) stays true (0 scans!)
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "BoolProbeItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(gi1_id)),
    )
  assert_eq(
    spy.count_selects_after_write_on("BoolProbeItem"),
    0,
    msg=label + ": global delete last true member scanned BoolProbeItem",
  )
  assert_true(bool_probe_read_bool(ctrl.get_global_value("g_probe_every_vac")))
  assert_false(bool_probe_read_bool(ctrl.get_global_value("g_probe_every_ne")))

  // --- 2. InlineFkChild cross-group rebind (witness loss on team1 + attach on team2) ---
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolProbeTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tk2_id)),
      Map([("team", @driver.SqlValue::Text(tm2_id))]),
    )
  assert_eq(
    spy.count_selects_after_write_on("BoolProbeTask"),
    0,
    msg=label + ": InlineFkChild false-member move scanned BoolProbeTask",
  )
  if drv.dialect() == @driver.Dialect::Postgres {
    assert_true(
      spy.count_for_update_on("BoolProbeTeam") >= 2,
      msg="PG ReadCommitted must lock Entity host rows FOR UPDATE",
    )
  }
  let tm1_after_1 = ctrl
    .find_one(
      "BoolProbeTeam",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tm1_id)),
    )
    .unwrap()
  let tm2_after_1 = ctrl
    .find_one(
      "BoolProbeTeam",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tm2_id)),
    )
    .unwrap()
  assert_true(bool_probe_read_bool(tm1_after_1.get("all_ok_vac")))
  assert_true(bool_probe_read_bool(tm1_after_1.get("all_ok_ne")))
  assert_true(bool_probe_read_bool(tm1_after_1.get("any_flagged")))
  assert_false(bool_probe_read_bool(tm2_after_1.get("all_ok_vac")))
  assert_false(bool_probe_read_bool(tm2_after_1.get("all_ok_ne")))
  assert_false(bool_probe_read_bool(tm2_after_1.get("any_flagged")))

  // Move last true/flagged task tk1 from tm1 -> tm2 (empties tm1, clears Any on tm1)
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolProbeTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tk1_id)),
      Map([("team", @driver.SqlValue::Text(tm2_id))]),
    )
  assert_eq(
    spy.count_selects_after_write_on("BoolProbeTask"),
    0,
    msg=label + ": InlineFkChild true-member move scanned BoolProbeTask",
  )
  let tm1_after_2 = ctrl
    .find_one(
      "BoolProbeTeam",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tm1_id)),
    )
    .unwrap()
  let tm2_after_2 = ctrl
    .find_one(
      "BoolProbeTeam",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tm2_id)),
    )
    .unwrap()
  assert_true(bool_probe_read_bool(tm1_after_2.get("all_ok_vac")))
  assert_false(bool_probe_read_bool(tm1_after_2.get("all_ok_ne")))
  assert_false(bool_probe_read_bool(tm1_after_2.get("any_flagged")))
  assert_false(bool_probe_read_bool(tm2_after_2.get("all_ok_vac")))
  assert_true(bool_probe_read_bool(tm2_after_2.get("any_flagged")))

  // --- 3. JoinTableLink (pure-link Every & cross-entity Any) witness-loss ---
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("BoolProbeTeamTags", tm1_id, tg2_id)
  let _ = lk2_id
  assert_eq(
    spy.count_selects_after_write_on("BoolProbeTeamTags"),
    0,
    msg=label + ": JoinTableLink delete false link scanned BoolProbeTeamTags",
  )
  let tm1_jt1 = ctrl
    .find_one(
      "BoolProbeTeam",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tm1_id)),
    )
    .unwrap()
  assert_true(bool_probe_read_bool(tm1_jt1.get("all_links_approved_ne")))
  assert_true(bool_probe_read_bool(tm1_jt1.get("any_tag_ready_approved")))

  // Flip remaining approved link to false (clears Any & Every without scanning join table)
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "BoolProbeTeamTags",
      lk1_id,
      Map([("approved", @driver.SqlValue::Bool(false))]),
    )
  assert_eq(
    spy.count_selects_after_write_on("BoolProbeTeamTags"),
    0,
    msg=label + ": JoinTableLink flip approved->false scanned BoolProbeTeamTags",
  )
  let tm1_jt2 = ctrl
    .find_one(
      "BoolProbeTeam",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tm1_id)),
    )
    .unwrap()
  assert_false(bool_probe_read_bool(tm1_jt2.get("all_links_approved_ne")))
  assert_false(bool_probe_read_bool(tm1_jt2.get("any_tag_ready_approved")))

  // --- 4. KeyEquiJoin cross-group moves (G1 -> G2, G1 -> NULL, NULL -> G2) & flips ---
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolProbeEntry",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(e2_id)),
      Map([("group_key", @driver.SqlValue::Text("G2"))]),
    )
  assert_eq(
    spy.count_selects_after_write_on("BoolProbeEntry"),
    0,
    msg=label + ": KeyEquiJoin G1->G2 move scanned BoolProbeEntry",
  )
  let g1_r1 = ctrl
    .find_one(
      "BoolProbeGroup",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(g1_id)),
    )
    .unwrap()
  let g2_r1 = ctrl
    .find_one(
      "BoolProbeGroup",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(g2_id)),
    )
    .unwrap()
  assert_true(bool_probe_read_bool(g1_r1.get("all_ok_vac")))
  assert_true(bool_probe_read_bool(g1_r1.get("all_ok_ne")))
  assert_true(bool_probe_read_bool(g1_r1.get("any_flagged")))
  assert_false(bool_probe_read_bool(g2_r1.get("all_ok_vac")))
  assert_false(bool_probe_read_bool(g2_r1.get("all_ok_ne")))
  assert_false(bool_probe_read_bool(g2_r1.get("any_flagged")))

  // Move last true/flagged entry e1 from G1 -> NULL (empties G1, clears Any on G1)
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolProbeEntry",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(e1_id)),
      Map([("group_key", @driver.SqlValue::Null)]),
    )
  assert_eq(
    spy.count_selects_after_write_on("BoolProbeEntry"),
    0,
    msg=label + ": KeyEquiJoin G1->NULL move scanned BoolProbeEntry",
  )
  let g1_r2 = ctrl
    .find_one(
      "BoolProbeGroup",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(g1_id)),
    )
    .unwrap()
  assert_true(bool_probe_read_bool(g1_r2.get("all_ok_vac")))
  assert_false(bool_probe_read_bool(g1_r2.get("all_ok_ne")))
  assert_false(bool_probe_read_bool(g1_r2.get("any_flagged")))

  // Flip e2.ok false -> true on G2 -> restores G2.all_ok_vac & all_ok_ne with 0 source scans!
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolProbeEntry",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(e2_id)),
      Map([("ok", @driver.SqlValue::Bool(true))]),
    )
  assert_eq(
    spy.count_selects_after_write_on("BoolProbeEntry"),
    0,
    msg=label + ": KeyEquiJoin false->true flip scanned BoolProbeEntry",
  )
  let g2_r2 = ctrl
    .find_one(
      "BoolProbeGroup",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(g2_id)),
    )
    .unwrap()
  assert_true(bool_probe_read_bool(g2_r2.get("all_ok_vac")))
  assert_true(bool_probe_read_bool(g2_r2.get("all_ok_ne")))

  // Verify ZERO full recomputations across ALL 11 boolean aggregation handles during all steps above!
  for
    hid in [
      "global:g_probe_every_vac", "global:g_probe_every_ne", "global:g_probe_any_flagged",
      "BoolProbeTeam.all_ok_vac", "BoolProbeTeam.all_ok_ne", "BoolProbeTeam.any_flagged",
      "BoolProbeTeam.all_links_approved_ne", "BoolProbeTeam.any_tag_ready_approved",
      "grp_all_ok_vac", "grp_all_ok_ne", "grp_any_flagged",
    ] {
    let tr = tracer.get(hid).unwrap()
    assert_eq(
      tr.full_recompute_count(),
      0,
      msg=label + ": unexpected full_recompute on handle " + hid,
    )
    assert_true(
      tr.incremental_count() > 0,
      msg=label + ": expected incremental_count > 0 on handle " + hid,
    )
  }

  // --- 5. Legacy DB missing dual-counter recovery: one-time fallback then back to O(1) ---
  let qdict = drv
    .dialect()
    .quote_identifier(@storage.real_dictionary_table_name)
  let qkey = drv.dialect().quote_identifier("key")
  let seed_key = @storage.internal_state_key(
    "grp_all_ok_ne",
    BooleanCounters(host_id=Some(g2_id)),
  )
  let _ = drv.execute(
    "DELETE FROM " +
    qdict +
    " WHERE " +
    qkey +
    " = " +
    drv.dialect().placeholder(1),
    [@driver.SqlValue::Text(seed_key)],
  )
  let tr_grp_ne = tracer.get("grp_all_ok_ne").unwrap()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolProbeEntry",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(e2_id)),
      Map([("ok", @driver.SqlValue::Bool(false))]),
    )
  assert_eq(
    tr_grp_ne.full_recompute_count(),
    1,
    msg=label + ": legacy missing seed should execute exactly one fallback",
  )
  let g2_r3 = ctrl
    .find_one(
      "BoolProbeGroup",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(g2_id)),
    )
    .unwrap()
  assert_false(bool_probe_read_bool(g2_r3.get("all_ok_ne")))

  // Subsequent flip back to true MUST now execute in O(1) with 0 source scans and 0 additional fallbacks!
  spy.reset()
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolProbeEntry",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(e2_id)),
      Map([("ok", @driver.SqlValue::Bool(true))]),
    )
  assert_eq(
    spy.count_selects_after_write_on("BoolProbeEntry"),
    0,
    msg=label + ": post-recovery flip scanned BoolProbeEntry",
  )
  assert_eq(tr_grp_ne.full_recompute_count(), 1)
  let g2_r4 = ctrl
    .find_one(
      "BoolProbeGroup",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(g2_id)),
    )
    .unwrap()
  assert_true(bool_probe_read_bool(g2_r4.get("all_ok_ne")))
}

///|
async test "bool_agg_witness_loss_zero_source_scan on SQLite" {
  let drv : &@driver.DatabaseDriver = (
    @driver.SqliteDriver::open_memory() : &@driver.DatabaseDriver)
  defer @async.protect_from_cancel(async fn() { drv.close() })
  run_bool_agg_witness_loss_probe(drv, "sqlite")
}

///|
async test "bool_agg_witness_loss_zero_source_scan on PostgreSQL" {
  @driver.with_isolated_pg_db("bool_agg_zero_scan", async fn(pg) {
    let drv : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    run_bool_agg_witness_loss_probe(drv, "postgres")
  })
}

///|
async test "bool_agg persisted dual counters survive concurrent PostgreSQL ReadCommitted updates via FOR UPDATE" {
  @driver.with_isolated_pg_db("bool_agg_pg_concurrent", async fn(pg) {
    let ok_exp = @core.BoolExp::atom(
      "ok",
      @core.MatchOp::Eq(Json::boolean(true)),
    )
    let grp = @core.Entity::new("ConcBoolGroup", properties=[
      @core.Property::string("code"),
      @core.Property::boolean("all_ok_ne", nullable=true),
      @core.Property::boolean("any_ok", nullable=true),
    ])
    let item = @core.Entity::new("ConcBoolItem", properties=[
      @core.Property::string("code"),
      @core.Property::boolean("ok"),
    ])
    let jk = @core.JoinKeySpec::equi_join([
      @core.KeyEquiJoinPair::new(host_property="code", source_property="code"),
    ])
    let schema = @core.Schema::compile([
      @core.SchemaModule::new("conc_bool_mod", entities=[grp, item], computation_bindings=[
        @core.ComputationBinding::new(
          id=Some("conc_all_ok_ne"),
          target=@core.BindingTarget::Property(
            record="ConcBoolGroup",
            property="all_ok_ne",
          ),
          join_key=Some(jk),
          spec=@core.ComputationSpec::Every(
            @core.EverySpec::new(
              record_name="ConcBoolItem",
              match_exp=Some(ok_exp),
              not_empty=true,
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("conc_any_ok"),
          target=@core.BindingTarget::Property(
            record="ConcBoolGroup",
            property="any_ok",
          ),
          join_key=Some(jk),
          spec=@core.ComputationSpec::Any(
            @core.AnySpec::new(
              record_name="ConcBoolItem",
              match_exp=Some(ok_exp),
            ),
          ),
        ),
      ]),
    ])
    let drv : &@driver.DatabaseDriver = (pg : &@driver.DatabaseDriver)
    let ctrl = @runtime.Controller::new(schema, drv)
    @computations.register_builtin_computations_on_controller(ctrl)
    ctrl.setup()

    let g = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "ConcBoolGroup",
        Map([("code", @driver.SqlValue::Text("K1"))]),
      )
    let gid = g.id().unwrap()

    // Concurrently insert 4 ok=true items and 2 ok=false items on the same host group
    let created_ids : Array[String] = []
    @async.with_task_group(async fn(group) {
      let mut tasks : Array[@async.Task[String]] = []
      for i = 0; i < 6; i = i + 1 {
        let is_ok = i < 4
        let t = group.spawn(async fn() {
          let rec = ctrl
            .test_writer(@test_support.TestCap::mint())
            .create_fact(
              "ConcBoolItem",
              Map([
                ("code", @driver.SqlValue::Text("K1")),
                ("ok", @driver.SqlValue::Bool(is_ok)),
              ]),
            )
          rec.id().unwrap()
        })
        tasks.push(t)
      }
      for t in tasks {
        created_ids.push(t.wait())
      }
      tasks = []
    })

    // Exact persisted dual counters must equal total=6, matched=4 (zero lost updates!)
    let key_all = @storage.internal_state_key(
      "conc_all_ok_ne",
      BooleanCounters(host_id=Some(gid)),
    )
    let key_any = @storage.internal_state_key(
      "conc_any_ok",
      BooleanCounters(host_id=Some(gid)),
    )
    assert_eq(
      ctrl.storage(@kernel.Cap::mint()).get_global_value(drv, key_all),
      Some(@driver.SqlValue::Text("{\"t\":6,\"m\":4}")),
    )
    assert_eq(
      ctrl.storage(@kernel.Cap::mint()).get_global_value(drv, key_any),
      Some(@driver.SqlValue::Text("{\"t\":6,\"m\":4}")),
    )
    let g_mid = ctrl
      .find_one(
        "ConcBoolGroup",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(gid)),
      )
      .unwrap()
    assert_false(bool_probe_read_bool(g_mid.get("all_ok_ne")))
    assert_true(bool_probe_read_bool(g_mid.get("any_ok")))

    // Concurrently delete the 2 ok=false items (indices 4 & 5) -> all_ok_ne MUST restore true!
    @async.with_task_group(async fn(group) {
      let t1 = group.spawn(async fn() {
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .delete_fact(
            "ConcBoolItem",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(created_ids[4])),
          )
      })
      let t2 = group.spawn(async fn() {
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .delete_fact(
            "ConcBoolItem",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(created_ids[5])),
          )
      })
      t1.wait()
      t2.wait()
    })

    assert_eq(
      ctrl.storage(@kernel.Cap::mint()).get_global_value(drv, key_all),
      Some(@driver.SqlValue::Text("{\"t\":4,\"m\":4}")),
    )
    assert_eq(
      ctrl.storage(@kernel.Cap::mint()).get_global_value(drv, key_any),
      Some(@driver.SqlValue::Text("{\"t\":4,\"m\":4}")),
    )
    let g_end = ctrl
      .find_one(
        "ConcBoolGroup",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(gid)),
      )
      .unwrap()
    assert_true(bool_probe_read_bool(g_end.get("all_ok_ne")))
    assert_true(bool_probe_read_bool(g_end.get("any_ok")))
  })
}
