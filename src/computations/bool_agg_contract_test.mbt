///|
fn assert_bool_sql(
  actual : @driver.SqlValue?,
  expected : Bool,
  context : String,
) -> Unit raise Error {
  match actual {
    Some(@driver.SqlValue::Bool(b)) =>
      if b != expected {
        fail(
          context +
          ": expected Bool(" +
          expected.to_string() +
          "), got Bool(" +
          b.to_string() +
          ")",
        )
      }
    Some(@driver.SqlValue::Int(i)) => {
      let b = i != 0L
      if b != expected {
        fail(
          context +
          ": expected Bool(" +
          expected.to_string() +
          "), got Int(" +
          i.to_string() +
          ")",
        )
      }
    }
    None =>
      fail(context + ": expected Bool(" + expected.to_string() + "), got None")
    Some(_) =>
      fail(
        context +
        ": expected Bool(" +
        expected.to_string() +
        "), got non-boolean SqlValue",
      )
  }
}

///|
fn is_plan_incremental(plan : @runtime.IncrementalPlan) -> Bool {
  match plan {
    @runtime.IncrementalPlan::Incremental(_, _) => true
    _ => false
  }
}

///|
fn is_plan_full_recompute(plan : @runtime.IncrementalPlan) -> Bool {
  match plan {
    @runtime.IncrementalPlan::FullRecompute(_) => true
    _ => false
  }
}

///|
fn is_plan_skip(plan : @runtime.IncrementalPlan) -> Bool {
  match plan {
    @runtime.IncrementalPlan::Skip(_) => true
    _ => false
  }
}

///|
/// Builds the core boolean aggregation schema covering:
/// - Global `Every(not_empty=false)`, `Every(not_empty=true)`, `Any`
/// - 3VL `NULL` predicates (`score > 10`, `Not(score == 10)`)
/// - Custom callback predicates for `Every` and `Any`
/// - `InlineFkChild` (`1:n` Team -> Task) with FK rebind support
/// - `InlineFkHost` (`n:1` Member -> Badge)
/// - Relation-hosted `Property` (`BoolAuditLink.all_items_high`)
fn build_c1_a4_core_schema() -> @core.Schema raise Error {
  let score_gt_10 = @core.BoolExp::atom(
    "score",
    @core.MatchOp::gt(Json::number(10.0)),
  )
  let not_score_eq_10 = @core.BoolExp::Not(
    @core.BoolExp::atom("score", @core.MatchOp::eq(Json::number(10.0))),
  )
  let status_done = @core.BoolExp::atom(
    "status",
    @core.MatchOp::eq(Json::string("done")),
  )
  let badge_ok = @core.BoolExp::atom(
    "verified",
    @core.MatchOp::eq(Json::boolean(true)),
  )

  let item = @core.Entity::new("BoolItem", properties=[
    @core.Property::string("label", nullable=false),
    @core.Property::int("score", nullable=true),
    @core.Property::string("note", nullable=true),
  ])

  let team = @core.Entity::new("BoolTeam", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::boolean(
      "all_done_vacuous",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BoolTask",
          property_name: Some("tasks"),
          match_exp: Some(status_done),
          attribute_query: ["status"],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
    @core.Property::boolean(
      "all_done_nonempty",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BoolTask",
          property_name: Some("tasks"),
          match_exp: Some(status_done),
          attribute_query: ["status"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.Property::boolean(
      "any_done",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "BoolTask",
          property_name: Some("tasks"),
          match_exp: Some(status_done),
          attribute_query: ["status"],
          callback_name: None,
        }),
      ),
    ),
  ])

  let task = @core.Entity::new("BoolTask", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::string("status", nullable=false),
    @core.Property::string("tag", nullable=true),
  ])

  let badge = @core.Entity::new("BoolBadge", properties=[
    @core.Property::string("code", nullable=false),
    @core.Property::boolean("verified", nullable=false),
    @core.Property::string("memo", nullable=true),
  ])

  let member_ent = @core.Entity::new("BoolMember", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::boolean(
      "every_badge_ok_vacuous",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BoolBadge",
          property_name: Some("badge"),
          match_exp: Some(badge_ok),
          attribute_query: ["verified"],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
    @core.Property::boolean(
      "every_badge_ok_nonempty",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BoolBadge",
          property_name: Some("badge"),
          match_exp: Some(badge_ok),
          attribute_query: ["verified"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.Property::boolean(
      "any_badge_ok",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "BoolBadge",
          property_name: Some("badge"),
          match_exp: Some(badge_ok),
          attribute_query: ["verified"],
          callback_name: None,
        }),
      ),
    ),
  ])

  let team_tasks = @core.Relation::new(
    name=Some("BoolTeamTasks"),
    source="BoolTeam",
    source_property="tasks",
    target="BoolTask",
    target_property="team",
    cardinality=@core.Cardinality::OneToMany,
  )

  let member_badge = @core.Relation::new(
    name=Some("BoolMemberBadge"),
    source="BoolMember",
    source_property="badge",
    target="BoolBadge",
    target_property="members",
    cardinality=@core.Cardinality::ManyToOne,
  )

  // Relation-hosted boolean property (Unbound global-style over BoolItem)
  let audit_link = @core.Relation::new(
    name=Some("BoolAuditLink"),
    source="BoolTeam",
    source_property="auditors",
    target="BoolMember",
    target_property="audited_teams",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::boolean(
        "all_items_high",
        computation=Some(
          @core.ComputationSpec::Every({
            record_name: "BoolItem",
            property_name: None,
            match_exp: Some(score_gt_10),
            attribute_query: ["score"],
            callback_name: None,
            not_empty: true,
          }),
        ),
      ),
    ],
  )

  let dictionaries = [
    @core.RealDictionary::new(
      "g_every_vacuous",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BoolItem",
          property_name: None,
          match_exp: Some(score_gt_10),
          attribute_query: ["score"],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_every_nonempty",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BoolItem",
          property_name: None,
          match_exp: Some(score_gt_10),
          attribute_query: ["score"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_any_high",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "BoolItem",
          property_name: None,
          match_exp: Some(score_gt_10),
          attribute_query: ["score"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_every_not_eq10",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BoolItem",
          property_name: None,
          match_exp: Some(not_score_eq_10),
          attribute_query: ["score"],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_every_cb",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BoolItem",
          property_name: None,
          match_exp: None,
          attribute_query: ["label", "score"],
          callback_name: Some("cb_item_ok"),
          not_empty: true,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_any_cb",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "BoolItem",
          property_name: None,
          match_exp: None,
          attribute_query: ["label", "score"],
          callback_name: Some("cb_item_special"),
        }),
      ),
    ),
  ]

  let fail_tx_interaction = @core.Interaction::new(
    name="create_item_and_fail",
    action=@core.Action::new("create_item_and_fail"),
  )

  @core.Schema::new(
    entities=[item, team, task, badge, member_ent],
    relations=[team_tasks, member_badge, audit_link],
    dictionaries~,
    interactions=[fail_tx_interaction],
  )
}

///|
fn make_c1_a4_core_callbacks() -> @computations.ComputationCallbacks {
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_every_predicate("cb_item_ok", fn(rec) {
    match rec.get("score") {
      Some(@driver.SqlValue::Int(s)) => s >= 50L
      _ => false
    }
  })
  cbs.register_any_predicate("cb_item_special", fn(rec) {
    match rec.get("label") {
      Some(@driver.SqlValue::Text(s)) => s.has_prefix("vip_")
      _ => false
    }
  })
  cbs
}

///|
async fn run_c1_a4_core_scenario(
  driver : &@driver.DatabaseDriver,
  fresh_driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let schema = build_c1_a4_core_schema()
  let cbs = make_c1_a4_core_callbacks()

  // 1. Direct plan_incremental contract verification (explicit FullRecompute vs Incremental vs Skip)
  let direct_every_vac : &@runtime.ComputationHandle = @computations.EveryHandle::new(
    "direct_every_vac",
    @runtime.ComputationTarget::Global("g_every_vacuous"),
    {
      record_name: "BoolItem",
      property_name: None,
      match_exp: Some(
        @core.BoolExp::atom("score", @core.MatchOp::gt(Json::number(10.0))),
      ),
      attribute_query: ["score"],
      callback_name: None,
      not_empty: false,
    },
    schema=Some(schema),
  )
  let direct_every_ne : &@runtime.ComputationHandle = @computations.EveryHandle::new(
    "direct_every_ne",
    @runtime.ComputationTarget::Global("g_every_nonempty"),
    {
      record_name: "BoolItem",
      property_name: None,
      match_exp: Some(
        @core.BoolExp::atom("score", @core.MatchOp::gt(Json::number(10.0))),
      ),
      attribute_query: ["score"],
      callback_name: None,
      not_empty: true,
    },
    schema=Some(schema),
  )
  let direct_any : &@runtime.ComputationHandle = @computations.AnyHandle::new(
    "direct_any",
    @runtime.ComputationTarget::Global("g_any_high"),
    {
      record_name: "BoolItem",
      property_name: None,
      match_exp: Some(
        @core.BoolExp::atom("score", @core.MatchOp::gt(Json::number(10.0))),
      ),
      attribute_query: ["score"],
      callback_name: None,
    },
    schema=Some(schema),
  )

  let rec_t = @storage.Record::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("x")),
      ("score", @driver.SqlValue::Int(20L)),
    ]),
  )
  let rec_f = @storage.Record::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("x")),
      ("score", @driver.SqlValue::Int(5L)),
    ]),
  )
  let ev_del_f = @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Delete,
    record_name="BoolItem",
    record_id="x",
    old_record=Some(rec_f),
  )
  let ev_del_t = @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Delete,
    record_name="BoolItem",
    record_id="x",
    old_record=Some(rec_t),
  )
  let ev_f_to_t = @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Update,
    record_name="BoolItem",
    record_id="x",
    old_record=Some(rec_f),
    record=Some(rec_t),
    changed_keys=["score"],
  )
  let ev_t_to_f = @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Update,
    record_name="BoolItem",
    record_id="x",
    old_record=Some(rec_t),
    record=Some(rec_f),
    changed_keys=["score"],
  )
  let ev_create_f = @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Create,
    record_name="BoolItem",
    record_id="x",
    record=Some(rec_f),
  )
  let ev_create_t = @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Create,
    record_name="BoolItem",
    record_id="x",
    record=Some(rec_t),
  )

  let ev_unrelated = @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Update,
    record_name="BoolItem",
    record_id="x",
    old_record=Some(rec_t),
    record=Some(rec_t),
    changed_keys=["note"],
  )
  let ev_generic = @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Any,
    record_name="BoolItem",
    record_id="x",
  )

  // Persisted dual-counter O(1) planning: all witness-loss, flip, create, and delete
  // transitions stay strictly Incremental (zero FullRecompute); unrelated updates Skip;
  // generic Any events fall back to FullRecompute.
  assert_true(is_plan_incremental(direct_every_vac.plan_incremental(ev_del_f)))
  assert_true(is_plan_incremental(direct_every_vac.plan_incremental(ev_del_t)))
  assert_true(is_plan_incremental(direct_every_ne.plan_incremental(ev_del_t)))
  assert_true(is_plan_incremental(direct_every_vac.plan_incremental(ev_f_to_t)))
  assert_true(is_plan_incremental(direct_every_vac.plan_incremental(ev_t_to_f)))
  assert_true(
    is_plan_incremental(direct_every_vac.plan_incremental(ev_create_f)),
  )
  assert_true(is_plan_skip(direct_every_vac.plan_incremental(ev_unrelated)))
  assert_true(
    is_plan_full_recompute(direct_every_vac.plan_incremental(ev_generic)),
  )

  assert_true(is_plan_incremental(direct_any.plan_incremental(ev_create_f)))
  assert_true(is_plan_incremental(direct_any.plan_incremental(ev_create_t)))
  assert_true(is_plan_incremental(direct_any.plan_incremental(ev_del_f)))
  assert_true(is_plan_incremental(direct_any.plan_incremental(ev_del_t)))
  assert_true(is_plan_incremental(direct_any.plan_incremental(ev_f_to_t)))
  assert_true(is_plan_incremental(direct_any.plan_incremental(ev_t_to_f)))
  assert_true(is_plan_skip(direct_any.plan_incremental(ev_unrelated)))
  assert_true(is_plan_full_recompute(direct_any.plan_incremental(ev_generic)))

  // Unregistered callback must fail fast on setup
  let bad_cb_schema = @core.Schema::new(
    entities=[@core.Entity::new("Probe", properties=[@core.Property::int("v")])],
    dictionaries=[
      @core.RealDictionary::new(
        "bad_every",
        @core.ScalarType::Boolean,
        computation=Some(
          @core.ComputationSpec::Every({
            record_name: "Probe",
            property_name: None,
            match_exp: None,
            attribute_query: ["v"],
            callback_name: Some("missing_cb"),
            not_empty: false,
          }),
        ),
      ),
    ],
  )
  let bad_drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let bad_ctrl = @runtime.Controller::new(bad_cb_schema, bad_drv)
  @computations.register_builtin_computations_on_controller(bad_ctrl)
  let mut saw_missing_cb_err = false
  bad_ctrl.setup() catch {
    @runtime.RuntimeError::HandlersMissing(
      [{ kind: ComputationCallback, name: "missing_cb", .. }],
    ) => saw_missing_cb_err = true
    _ => ()
  }
  assert_true(saw_missing_cb_err)
  bad_drv.close()

  // 2. Full Controller setup with ExecutionTraceBook
  let tracer = @computations.ExecutionTraceBook::new()
  let controller = @runtime.Controller::new(schema, driver)
  @computations.register_builtin_computations_on_controller(
    controller,
    tracer=Some(tracer),
    callbacks=Some(cbs),
  )
  controller.register_action("create_item_and_fail", async fn(wctx, _ictx) {
    let _ = wctx.create_fact(
      "BoolItem",
      Map([
        ("label", @driver.SqlValue::Text("vip_rolled_back")),
        ("score", @driver.SqlValue::Int(1L)),
      ]),
    )
    raise @runtime.RuntimeError::ComputationFailed(
      computation="create_item_and_fail",
      message="intentional abort for rollback verification",
    )
  })
  controller.setup()

  let tr_ev_vac = tracer.get("global:g_every_vacuous").unwrap()
  let tr_ev_ne = tracer.get("global:g_every_nonempty").unwrap()
  let tr_any = tracer.get("global:g_any_high").unwrap()
  let tr_team_ev_vac = tracer.get("BoolTeam.all_done_vacuous").unwrap()
  let tr_team_ev_ne = tracer.get("BoolTeam.all_done_nonempty").unwrap()
  let tr_team_any = tracer.get("BoolTeam.any_done").unwrap()

  // Empty-set initial values
  assert_bool_sql(
    controller.get_global_value("g_every_vacuous"),
    true,
    "empty g_every_vacuous",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_nonempty"),
    false,
    "empty g_every_nonempty",
  )
  assert_bool_sql(
    controller.get_global_value("g_any_high"),
    false,
    "empty g_any_high",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_not_eq10"),
    true,
    "empty g_every_not_eq10",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_cb"),
    false,
    "empty g_every_cb",
  )
  assert_bool_sql(
    controller.get_global_value("g_any_cb"),
    false,
    "empty g_any_cb",
  )

  tracer.reset_all()

  // --- Global Every(vacuous), Every(not_empty), Any, 3VL NULL & Callback trace matrix ---

  // Create i1 (score=60, true for >10, true for !=10, true for cb>=50, false for vip_)
  let i1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolItem",
      Map([
        ("label", @driver.SqlValue::Text("a")),
        ("score", @driver.SqlValue::Int(60L)),
        ("note", @driver.SqlValue::Text("n1")),
      ]),
    )
  let i1_id = i1.id().unwrap()
  assert_bool_sql(
    controller.get_global_value("g_every_vacuous"),
    true,
    "after i1 vac",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_nonempty"),
    true,
    "after i1 ne",
  )
  assert_bool_sql(
    controller.get_global_value("g_any_high"),
    true,
    "after i1 any",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_cb"),
    true,
    "after i1 cb",
  )
  assert_bool_sql(
    controller.get_global_value("g_any_cb"),
    false,
    "after i1 any_cb",
  )
  // Trace check: persisted dual counters keep all three strictly O(1) Incremental (full=0).
  assert_eq(tr_ev_vac.incremental_count(), 1)
  assert_eq(tr_ev_vac.full_recompute_count(), 0)
  assert_eq(tr_ev_ne.incremental_count(), 1)
  assert_eq(tr_ev_ne.full_recompute_count(), 0)
  assert_eq(tr_any.incremental_count(), 1)
  assert_eq(tr_any.full_recompute_count(), 0)

  // Create i2 (score=80, true) -> all three stay Incremental (full=0)
  let i2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolItem",
      Map([
        ("label", @driver.SqlValue::Text("b")),
        ("score", @driver.SqlValue::Int(80L)),
      ]),
    )
  let i2_id = i2.id().unwrap()
  assert_bool_sql(
    controller.get_global_value("g_every_nonempty"),
    true,
    "after i2 ne",
  )
  assert_eq(tr_ev_vac.incremental_count(), 2)
  assert_eq(tr_ev_vac.full_recompute_count(), 0)
  assert_eq(tr_ev_ne.incremental_count(), 2)
  assert_eq(tr_ev_ne.full_recompute_count(), 0)
  assert_eq(tr_any.incremental_count(), 2)
  assert_eq(tr_any.full_recompute_count(), 0)

  // Unrelated field update (note) -> pure Skip across all three!
  let skip_before_vac = tr_ev_vac.skip_count()
  let skip_before_ne = tr_ev_ne.skip_count()
  let skip_before_any = tr_any.skip_count()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(i1_id)),
      Map([("note", @driver.SqlValue::Text("updated_note"))]),
    )
  assert_eq(tr_ev_vac.skip_count(), skip_before_vac + 1)
  assert_eq(tr_ev_ne.skip_count(), skip_before_ne + 1)
  assert_eq(tr_any.skip_count(), skip_before_any + 1)
  assert_eq(tr_ev_vac.full_recompute_count(), 0)
  assert_eq(tr_ev_ne.full_recompute_count(), 0)
  assert_eq(tr_any.full_recompute_count(), 0)

  // Same-truth update (score: 60 -> 70, still >10) -> Skip (zero delta)!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(i1_id)),
      Map([("score", @driver.SqlValue::Int(70L))]),
    )
  assert_eq(tr_ev_vac.skip_count(), skip_before_vac + 2)
  assert_eq(tr_ev_ne.skip_count(), skip_before_ne + 2)
  assert_eq(tr_any.skip_count(), skip_before_any + 2)
  assert_eq(tr_ev_vac.full_recompute_count(), 0)

  // Update i2: score 80 -> 5 (true -> false):
  // All three update persisted dual counters in O(1) Incremental (full stays 0)!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(i2_id)),
      Map([("score", @driver.SqlValue::Int(5L))]),
    )
  assert_bool_sql(
    controller.get_global_value("g_every_vacuous"),
    false,
    "i2 -> 5 vac",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_nonempty"),
    false,
    "i2 -> 5 ne",
  )
  assert_bool_sql(
    controller.get_global_value("g_any_high"),
    true,
    "i2 -> 5 any",
  )
  assert_eq(tr_ev_vac.incremental_count(), 3)
  assert_eq(tr_ev_vac.full_recompute_count(), 0)
  assert_eq(tr_ev_ne.incremental_count(), 3)
  assert_eq(tr_ev_ne.full_recompute_count(), 0)
  assert_eq(tr_any.incremental_count(), 3)
  assert_eq(tr_any.full_recompute_count(), 0)

  // Create i3 (score=90, true) while g_every_nonempty last==false (with i2=5 STILL false!):
  // Dual counters distinguish empty vs has-false in O(1) Incremental (full stays 0)!
  let i3 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolItem",
      Map([
        ("label", @driver.SqlValue::Text("vip_three")),
        ("score", @driver.SqlValue::Int(90L)),
      ]),
    )
  let i3_id = i3.id().unwrap()
  assert_bool_sql(
    controller.get_global_value("g_every_vacuous"),
    false,
    "after i3 vac",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_nonempty"),
    false,
    "after i3 ne",
  )
  assert_bool_sql(
    controller.get_global_value("g_any_cb"),
    true,
    "after i3 any_cb",
  )
  assert_eq(tr_ev_vac.incremental_count(), 4)
  assert_eq(tr_ev_vac.full_recompute_count(), 0)
  assert_eq(tr_ev_ne.incremental_count(), 4)
  assert_eq(tr_ev_ne.full_recompute_count(), 0)

  // Create i4 with score = NULL -> 3VL NULL > 10 is false, Not(NULL == 10) is false!
  // All three update persisted dual counters in O(1) Incremental (full=0)!
  let i4 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolItem",
      Map([
        ("label", @driver.SqlValue::Text("null_score")),
        ("score", @driver.SqlValue::Null),
      ]),
    )
  let i4_id = i4.id().unwrap()
  assert_bool_sql(
    controller.get_global_value("g_every_not_eq10"),
    false,
    "3VL Not(NULL == 10) is false",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_vacuous"),
    false,
    "null vac",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_nonempty"),
    false,
    "null ne",
  )
  assert_eq(tr_any.full_recompute_count(), 0)

  // Delete i4 (false member for both >10 and Not(==10)):
  // O(1) dual counters restore g_every_not_eq10 to true while g_every_vacuous stays false (full=0)!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "BoolItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(i4_id)),
    )
  assert_bool_sql(
    controller.get_global_value("g_every_not_eq10"),
    true,
    "after del null restored",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_vacuous"),
    false,
    "still i2=5",
  )
  assert_eq(tr_ev_vac.full_recompute_count(), 0)
  assert_eq(tr_ev_ne.full_recompute_count(), 0)
  assert_eq(tr_any.full_recompute_count(), 0)

  // Delete i3 (true member while i2=5 is still false) -> O(1) Incremental (full=0)!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "BoolItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(i3_id)),
    )
  assert_bool_sql(
    controller.get_global_value("g_every_vacuous"),
    false,
    "del i3 vac",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_nonempty"),
    false,
    "del i3 ne",
  )
  assert_bool_sql(controller.get_global_value("g_any_high"), true, "del i3 any")
  assert_bool_sql(
    controller.get_global_value("g_any_cb"),
    false,
    "del i3 any_cb",
  )
  assert_eq(tr_ev_vac.full_recompute_count(), 0)
  assert_eq(tr_ev_ne.full_recompute_count(), 0)
  assert_eq(tr_any.full_recompute_count(), 0)

  // Update i2: 5 -> 55 (false -> true) -> O(1) Incremental restores Every to true (full=0)!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(i2_id)),
      Map([("score", @driver.SqlValue::Int(55L))]),
    )
  assert_bool_sql(
    controller.get_global_value("g_every_vacuous"),
    true,
    "i2->55 vac",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_nonempty"),
    true,
    "i2->55 ne",
  )
  assert_bool_sql(controller.get_global_value("g_every_cb"), true, "i2->55 cb")
  assert_eq(tr_ev_vac.full_recompute_count(), 0)
  assert_eq(tr_ev_ne.full_recompute_count(), 0)
  assert_eq(tr_any.full_recompute_count(), 0)

  // Delete i2 and i1 to empty collection -> O(1) dual counters handle empty boundary (full=0)!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "BoolItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(i2_id)),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "BoolItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(i1_id)),
    )
  assert_bool_sql(
    controller.get_global_value("g_every_vacuous"),
    true,
    "empty again vac",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_nonempty"),
    false,
    "empty again ne",
  )
  assert_bool_sql(
    controller.get_global_value("g_any_high"),
    false,
    "empty again any",
  )
  assert_eq(tr_ev_vac.full_recompute_count(), 0)
  assert_eq(tr_ev_ne.full_recompute_count(), 0)
  assert_eq(tr_any.full_recompute_count(), 0)

  // Re-insert one good item and verify transactional rollback does NOT corrupt Global Every/Any
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolItem",
      Map([
        ("label", @driver.SqlValue::Text("good_item")),
        ("score", @driver.SqlValue::Int(75L)),
      ]),
    )
  assert_bool_sql(
    controller.get_global_value("g_every_vacuous"),
    true,
    "pre-abort vac",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_nonempty"),
    true,
    "pre-abort ne",
  )
  assert_bool_sql(
    controller.get_global_value("g_any_cb"),
    false,
    "pre-abort any_cb",
  )

  let mut saw_abort = false
  try {
    let _ = controller.dispatch(
      "create_item_and_fail",
      @runtime.InteractionContext::new(),
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(..) => saw_abort = true
    _ => ()
  }
  assert_true(saw_abort)
  assert_bool_sql(
    controller.get_global_value("g_every_vacuous"),
    true,
    "post-rollback vac unchanged",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_nonempty"),
    true,
    "post-rollback ne unchanged",
  )
  assert_bool_sql(
    controller.get_global_value("g_any_cb"),
    false,
    "post-rollback any_cb unchanged",
  )

  // --- Property InlineFkChild (1:n) with FK Rebind + Attach + Detach ---
  let team1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("BoolTeam", Map([("name", @driver.SqlValue::Text("Alpha"))]))
  let team2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("BoolTeam", Map([("name", @driver.SqlValue::Text("Beta"))]))
  let t1_id = team1.id().unwrap()
  let t2_id = team2.id().unwrap()

  // Initial empty teams
  let r_t1_0 = controller
    .find_one(
      "BoolTeam",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
  assert_bool_sql(r_t1_0.get("all_done_vacuous"), true, "t1 empty vac")
  assert_bool_sql(r_t1_0.get("all_done_nonempty"), false, "t1 empty ne")
  assert_bool_sql(r_t1_0.get("any_done"), false, "t1 empty any")

  tracer.reset_all()

  // Create done task on team1 -> all three run O(1) Incremental (full=0)
  let tk1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolTask",
      Map([
        ("title", @driver.SqlValue::Text("tk1")),
        ("status", @driver.SqlValue::Text("done")),
        ("team", @driver.SqlValue::Text(t1_id)),
      ]),
    )
  let tk1_id = tk1.id().unwrap()
  assert_eq(tr_team_ev_vac.full_recompute_count(), 0)
  assert_eq(tr_team_ev_ne.full_recompute_count(), 0)
  assert_eq(tr_team_any.full_recompute_count(), 0)

  // Create todo task on team1 -> all three run O(1) Incremental (full=0)
  let tk2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolTask",
      Map([
        ("title", @driver.SqlValue::Text("tk2")),
        ("status", @driver.SqlValue::Text("todo")),
        ("team", @driver.SqlValue::Text(t1_id)),
      ]),
    )
  let tk2_id = tk2.id().unwrap()
  let r_t1_1 = controller
    .find_one(
      "BoolTeam",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
  assert_bool_sql(r_t1_1.get("all_done_vacuous"), false, "t1 with todo vac")
  assert_bool_sql(r_t1_1.get("all_done_nonempty"), false, "t1 with todo ne")
  assert_bool_sql(r_t1_1.get("any_done"), true, "t1 with todo any")
  assert_eq(tr_team_ev_vac.full_recompute_count(), 0)
  assert_eq(tr_team_ev_ne.full_recompute_count(), 0)
  assert_eq(tr_team_any.full_recompute_count(), 0)

  // FK Rebind 1: Move FALSE task (tk2) from team1 -> team2:
  // O(1) dual counters update both hosts incrementally with ZERO FullRecompute!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tk2_id)),
      Map([("team", @driver.SqlValue::Text(t2_id))]),
    )
  let r_t1_2 = controller
    .find_one(
      "BoolTeam",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
  let r_t2_2 = controller
    .find_one(
      "BoolTeam",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t2_id)),
    )
    .unwrap()
  assert_bool_sql(r_t1_2.get("all_done_vacuous"), true, "t1 after rebind f vac")
  assert_bool_sql(r_t1_2.get("all_done_nonempty"), true, "t1 after rebind f ne")
  assert_bool_sql(r_t1_2.get("any_done"), true, "t1 after rebind f any")
  assert_bool_sql(
    r_t2_2.get("all_done_vacuous"),
    false,
    "t2 after rebind f vac",
  )
  assert_bool_sql(
    r_t2_2.get("all_done_nonempty"),
    false,
    "t2 after rebind f ne",
  )
  assert_bool_sql(r_t2_2.get("any_done"), false, "t2 after rebind f any")
  assert_eq(tr_team_ev_vac.full_recompute_count(), 0)
  assert_eq(tr_team_ev_ne.full_recompute_count(), 0)
  assert_eq(tr_team_any.full_recompute_count(), 0)

  // FK Rebind 2: Move TRUE task (tk1) from team1 -> team2:
  // O(1) dual counters update both hosts incrementally with ZERO FullRecompute!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tk1_id)),
      Map([("team", @driver.SqlValue::Text(t2_id))]),
    )
  let r_t1_3 = controller
    .find_one(
      "BoolTeam",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
  let r_t2_3 = controller
    .find_one(
      "BoolTeam",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t2_id)),
    )
    .unwrap()
  assert_bool_sql(r_t1_3.get("all_done_vacuous"), true, "t1 after rebind t vac")
  assert_bool_sql(
    r_t1_3.get("all_done_nonempty"),
    false,
    "t1 after rebind t ne (now empty!)",
  )
  assert_bool_sql(r_t1_3.get("any_done"), false, "t1 after rebind t any")
  assert_bool_sql(
    r_t2_3.get("all_done_vacuous"),
    false,
    "t2 after rebind t vac",
  )
  assert_bool_sql(
    r_t2_3.get("all_done_nonempty"),
    false,
    "t2 after rebind t ne",
  )
  assert_bool_sql(r_t2_3.get("any_done"), true, "t2 after rebind t any")
  assert_eq(tr_team_ev_vac.full_recompute_count(), 0)
  assert_eq(tr_team_ev_ne.full_recompute_count(), 0)
  assert_eq(tr_team_any.full_recompute_count(), 0)

  // Unattached task created with NULL fk -> attached to empty team1 (None -> Some(t1_id))
  let tk3 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolTask",
      Map([
        ("title", @driver.SqlValue::Text("tk3_orphan")),
        ("status", @driver.SqlValue::Text("done")),
      ]),
    )
  let tk3_id = tk3.id().unwrap()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tk3_id)),
      Map([("team", @driver.SqlValue::Text(t1_id))]),
    )
  let r_t1_4 = controller
    .find_one(
      "BoolTeam",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
  assert_bool_sql(r_t1_4.get("all_done_nonempty"), true, "t1 after attach done")
  assert_bool_sql(r_t1_4.get("any_done"), true, "t1 after attach any")

  // --- Property InlineFkHost (n:1) + Relation-hosted Property ---
  let b_ok = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolBadge",
      Map([
        ("code", @driver.SqlValue::Text("GOLD")),
        ("verified", @driver.SqlValue::Bool(true)),
      ]),
    )
  let b_bad = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolBadge",
      Map([
        ("code", @driver.SqlValue::Text("TEMP")),
        ("verified", @driver.SqlValue::Bool(false)),
      ]),
    )
  let b_ok_id = b_ok.id().unwrap()
  let b_bad_id = b_bad.id().unwrap()

  let mem = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("BoolMember", Map([("name", @driver.SqlValue::Text("Mina"))]))
  let mem_id = mem.id().unwrap()
  let m0 = controller
    .find_one(
      "BoolMember",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(mem_id)),
    )
    .unwrap()
  assert_bool_sql(m0.get("every_badge_ok_vacuous"), true, "mem null fk vac")
  assert_bool_sql(m0.get("every_badge_ok_nonempty"), false, "mem null fk ne")
  assert_bool_sql(m0.get("any_badge_ok"), false, "mem null fk any")

  // Point member -> b_bad (verified=false)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolMember",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(mem_id)),
      Map([("badge", @driver.SqlValue::Text(b_bad_id))]),
    )
  let m1 = controller
    .find_one(
      "BoolMember",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(mem_id)),
    )
    .unwrap()
  assert_bool_sql(m1.get("every_badge_ok_vacuous"), false, "mem->bad vac")
  assert_bool_sql(m1.get("every_badge_ok_nonempty"), false, "mem->bad ne")
  assert_bool_sql(m1.get("any_badge_ok"), false, "mem->bad any")

  // Flip b_bad verified: false -> true (target update)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolBadge",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b_bad_id)),
      Map([("verified", @driver.SqlValue::Bool(true))]),
    )
  let m2 = controller
    .find_one(
      "BoolMember",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(mem_id)),
    )
    .unwrap()
  assert_bool_sql(m2.get("every_badge_ok_vacuous"), true, "bad->true vac")
  assert_bool_sql(m2.get("every_badge_ok_nonempty"), true, "bad->true ne")
  assert_bool_sql(m2.get("any_badge_ok"), true, "bad->true any")

  // Flip b_bad verified: true -> false (short-circuit for Every, FullRecompute for Any)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolBadge",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(b_bad_id)),
      Map([("verified", @driver.SqlValue::Bool(false))]),
    )
  let m3 = controller
    .find_one(
      "BoolMember",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(mem_id)),
    )
    .unwrap()
  assert_bool_sql(m3.get("every_badge_ok_vacuous"), false, "bad->false vac")
  assert_bool_sql(m3.get("every_badge_ok_nonempty"), false, "bad->false ne")
  assert_bool_sql(m3.get("any_badge_ok"), false, "bad->false any")

  // Switch member -> b_ok (verified=true)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BoolMember",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(mem_id)),
      Map([("badge", @driver.SqlValue::Text(b_ok_id))]),
    )
  let m4 = controller
    .find_one(
      "BoolMember",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(mem_id)),
    )
    .unwrap()
  assert_bool_sql(m4.get("every_badge_ok_vacuous"), true, "mem->ok vac")
  assert_bool_sql(m4.get("every_badge_ok_nonempty"), true, "mem->ok ne")
  assert_bool_sql(m4.get("any_badge_ok"), true, "mem->ok any")

  // Relation-hosted Property on BoolAuditLink
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation("BoolAuditLink", t1_id, mem_id)
  let l0 = controller.find_relations(
    "BoolAuditLink",
    source_id=Some(t1_id),
    target_id=Some(mem_id),
  )
  assert_eq(l0.length(), 1)
  assert_bool_sql(
    l0[0].get("all_items_high"),
    true,
    "relation-hosted all_items_high initially true",
  )
  // Add a low-score BoolItem -> relation-hosted property flips to false
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BoolItem",
      Map([
        ("label", @driver.SqlValue::Text("low")),
        ("score", @driver.SqlValue::Int(2L)),
      ]),
    )
  let l1 = controller.find_relations(
    "BoolAuditLink",
    source_id=Some(t1_id),
    target_id=Some(mem_id),
  )
  assert_bool_sql(
    l1[0].get("all_items_high"),
    false,
    "relation-hosted all_items_high flipped false",
  )

  // --- Fresh-DB full-recompute oracle reconciliation ---
  let raw_storage = @storage.ERStorage::new(schema, fresh_driver.dialect())
  raw_storage.setup(fresh_driver)
  let mut_sink : Array[@storage.RecordMutationEvent] = []
  for row in controller.find_records("BoolItem") {
    let f : Map[String, @driver.SqlValue] = Map([])
    f.set("id", row.get("id").unwrap())
    f.set("label", row.get("label").unwrap())
    match row.get("score") {
      Some(v) => f.set("score", v)
      None => ()
    }
    match row.get("note") {
      Some(v) => f.set("note", v)
      None => ()
    }
    let _ = raw_storage.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "BoolItem",
      f,
      mut_sink,
    )
  }
  for row in controller.find_records("BoolBadge") {
    let _ = raw_storage.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "BoolBadge",
      Map([
        ("id", row.get("id").unwrap()),
        ("code", row.get("code").unwrap()),
        ("verified", row.get("verified").unwrap()),
      ]),
      mut_sink,
    )
  }
  for row in controller.find_records("BoolTeam") {
    let _ = raw_storage.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "BoolTeam",
      Map([("id", row.get("id").unwrap()), ("name", row.get("name").unwrap())]),
      mut_sink,
    )
  }
  for row in controller.find_records("BoolTask") {
    let f : Map[String, @driver.SqlValue] = Map([
      ("id", row.get("id").unwrap()),
      ("title", row.get("title").unwrap()),
      ("status", row.get("status").unwrap()),
    ])
    match row.get("team") {
      Some(v) => f.set("team", v)
      None => ()
    }
    let _ = raw_storage.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "BoolTask",
      f,
      mut_sink,
    )
  }
  for row in controller.find_records("BoolMember") {
    let f : Map[String, @driver.SqlValue] = Map([
      ("id", row.get("id").unwrap()),
      ("name", row.get("name").unwrap()),
    ])
    match row.get("badge") {
      Some(v) => f.set("badge", v)
      None => ()
    }
    let _ = raw_storage.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "BoolMember",
      f,
      mut_sink,
    )
  }
  for row in controller.find_relations("BoolAuditLink") {
    let sid = match row.get("source_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let tid = match row.get("target_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = raw_storage.create_relation(
      @kernel.Cap::mint(),
      fresh_driver,
      "BoolAuditLink",
      sid,
      tid,
      mut_sink,
    )
  }

  let oracle_ctrl = @runtime.Controller::new(schema, fresh_driver)
  @computations.register_builtin_computations_on_controller(
    oracle_ctrl,
    callbacks=Some(make_c1_a4_core_callbacks()),
  )
  oracle_ctrl.setup()
  for
    gkey in [
      "g_every_vacuous", "g_every_nonempty", "g_any_high", "g_every_not_eq10", "g_every_cb",
      "g_any_cb",
    ] {
    assert_eq(
      controller.get_global_value(gkey),
      oracle_ctrl.get_global_value(gkey),
    )
  }
  for tid in [t1_id, t2_id] {
    let inc_r = controller
      .find_one(
        "BoolTeam",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
      )
      .unwrap()
    let ora_r = oracle_ctrl
      .find_one(
        "BoolTeam",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
      )
      .unwrap()
    assert_eq(inc_r.get("all_done_vacuous"), ora_r.get("all_done_vacuous"))
    assert_eq(inc_r.get("all_done_nonempty"), ora_r.get("all_done_nonempty"))
    assert_eq(inc_r.get("any_done"), ora_r.get("any_done"))
  }
  let inc_m = controller
    .find_one(
      "BoolMember",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(mem_id)),
    )
    .unwrap()
  let ora_m = oracle_ctrl
    .find_one(
      "BoolMember",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(mem_id)),
    )
    .unwrap()
  assert_eq(
    inc_m.get("every_badge_ok_vacuous"),
    ora_m.get("every_badge_ok_vacuous"),
  )
  assert_eq(
    inc_m.get("every_badge_ok_nonempty"),
    ora_m.get("every_badge_ok_nonempty"),
  )
  assert_eq(inc_m.get("any_badge_ok"), ora_m.get("any_badge_ok"))
  let ora_links = oracle_ctrl.find_relations(
    "BoolAuditLink",
    source_id=Some(t1_id),
    target_id=Some(mem_id),
  )
  assert_eq(l1[0].get("all_items_high"), ora_links[0].get("all_items_high"))
}

///|
/// Builds the advanced boolean aggregation schema covering:
/// - `JoinTableLink`: pure link predicate, forward `target.*`, reverse `source.*`,
///   mixed `&.approved && target.ready`, nested `target.cat.active`, symmetric self-relation
/// - Colliding link vs `FilteredEntity` endpoint field (`status`)
/// - `FilteredEntity`, `FilteredRelation`, `MergedEntity` as boolean aggregation sources
/// - 3-level agg-over-agg (`BA_Line.amount` -> `BA_Order.total` Summation -> `BA_Cust.all_big_orders` Every -> `Global.g_any_vip_cust` Any)
fn build_c1_a4_advanced_schema() -> @core.Schema raise Error {
  let category = @core.Entity::new("BA_Category", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::boolean("active", nullable=false),
  ])

  let rev_owner = @core.Entity::new("BA_RevOwner", properties=[
    @core.Property::string("name", nullable=false),
  ])

  let doc_with_rev = @core.Entity::new("BA_Doc", properties=[
    @core.Property::string("title", nullable=false),
    @core.Property::boolean("active", nullable=false),
    @core.Property::string("status", nullable=false),
    @core.Property::boolean("ready", nullable=false),
    @core.Property::string("memo", nullable=true),
    @core.Property::boolean(
      "any_alpha_owner",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "BA_OwnerDoc",
          property_name: Some("owners"),
          match_exp: Some(
            @core.BoolExp::atom(
              "source.name",
              @core.MatchOp::eq(Json::string("Alpha")),
            ),
          ),
          attribute_query: ["source.name"],
          callback_name: None,
        }),
      ),
    ),
  ])

  let active_doc = @core.Entity::filtered(
    "BA_ActiveDoc",
    base_entity="BA_Doc",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )

  let project = @core.Entity::new("BA_Project", properties=[
    @core.Property::string("name", nullable=false),
    // Pure link-only predicate (!needs_target_record)
    @core.Property::boolean(
      "every_link_approved",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BA_ProjectDoc",
          property_name: Some("docs"),
          match_exp: Some(
            @core.BoolExp::atom(
              "approved",
              @core.MatchOp::eq(Json::boolean(true)),
            ),
          ),
          attribute_query: ["approved"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    // Mixed link + target predicate
    @core.Property::boolean(
      "any_approved_ready",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "BA_ProjectDoc",
          property_name: Some("docs"),
          match_exp: Some(
            @core.BoolExp::And(
              @core.BoolExp::atom(
                "approved",
                @core.MatchOp::eq(Json::boolean(true)),
              ),
              @core.BoolExp::atom(
                "target.ready",
                @core.MatchOp::eq(Json::boolean(true)),
              ),
            ),
          ),
          attribute_query: ["approved", "target.ready"],
          callback_name: None,
        }),
      ),
    ),
    // Nested relation path on join target (`target.cat.active == true`)
    @core.Property::boolean(
      "every_doc_cat_active",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BA_ProjectDoc",
          property_name: Some("docs"),
          match_exp: Some(
            @core.BoolExp::atom(
              "target.cat.active",
              @core.MatchOp::eq(Json::boolean(true)),
            ),
          ),
          attribute_query: [],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    // Colliding field `status` on relation vs FilteredEntity target:
    // Case A: record_name = relation ("BA_ActiveReview") -> unprefixed `status` MUST read LINK status!
    @core.Property::boolean(
      "every_active_review_link_ok",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BA_ActiveReview",
          property_name: Some("active_docs"),
          match_exp: Some(
            @core.BoolExp::atom("status", @core.MatchOp::eq(Json::string("ok"))),
          ),
          attribute_query: ["status"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    // Case B: record_name = FilteredEntity ("BA_ActiveDoc") -> unprefixed `status` MUST read DOC status!
    @core.Property::boolean(
      "any_active_doc_status_pub",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "BA_ActiveDoc",
          property_name: Some("active_docs"),
          match_exp: Some(
            @core.BoolExp::atom(
              "status",
              @core.MatchOp::eq(Json::string("published")),
            ),
          ),
          attribute_query: ["status"],
          callback_name: None,
        }),
      ),
    ),
    // FilteredRelation source
    @core.Property::boolean(
      "every_approved_link_ready",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BA_ApprovedProjectDoc",
          property_name: Some("approved_docs"),
          match_exp: Some(
            @core.BoolExp::atom(
              "target.ready",
              @core.MatchOp::eq(Json::boolean(true)),
            ),
          ),
          attribute_query: ["target.ready"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
  ])

  // Symmetric self-relation entity
  let peer = @core.Entity::new("BA_Peer", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::boolean("trusted", nullable=false),
    @core.Property::boolean(
      "every_peer_trusted",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BA_Peer",
          property_name: Some("peers"),
          match_exp: Some(
            @core.BoolExp::atom(
              "trusted",
              @core.MatchOp::eq(Json::boolean(true)),
            ),
          ),
          attribute_query: ["trusted"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.Property::boolean(
      "any_peer_trusted",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "BA_Peer",
          property_name: Some("peers"),
          match_exp: Some(
            @core.BoolExp::atom(
              "trusted",
              @core.MatchOp::eq(Json::boolean(true)),
            ),
          ),
          attribute_query: ["trusted"],
          callback_name: None,
        }),
      ),
    ),
  ])

  // MergedEntity sources
  let src_a = @core.Entity::new("BA_SrcA", properties=[
    @core.Property::boolean("ok", nullable=false),
  ])
  let src_b = @core.Entity::new("BA_SrcB", properties=[
    @core.Property::boolean("ok", nullable=false),
  ])
  let merged_src = @core.Entity::merged(
    "BA_MergedSrc",
    input_entities=["BA_SrcA", "BA_SrcB"],
    common_properties=[@core.Property::boolean("ok", nullable=false)],
  )

  // 3-level agg-over-agg chain: BA_Line.amount -> BA_Order.total (Summation) -> BA_Cust.all_big (Every) -> Global.g_any_vip_cust (Any)
  let cust = @core.Entity::new("BA_Cust", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::boolean(
      "all_big_orders",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BA_Order",
          property_name: Some("orders"),
          match_exp: Some(
            @core.BoolExp::atom(
              "total",
              @core.MatchOp::gte(Json::number(100.0)),
            ),
          ),
          attribute_query: ["total"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
  ])
  let order = @core.Entity::new("BA_Order", properties=[
    @core.Property::string("code", nullable=false),
    @core.Property::float(
      "total",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "BA_Line",
          property_name: Some("lines"),
          value_field: "amount",
          match_exp: None,
          attribute_query: ["amount"],
          callback_name: None,
        }),
      ),
    ),
  ])
  let line = @core.Entity::new("BA_Line", properties=[
    @core.Property::float("amount", nullable=false),
  ])

  let doc_cat = @core.Relation::new(
    name=Some("BA_DocCat"),
    source="BA_Doc",
    source_property="cat",
    target="BA_Category",
    target_property="docs",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let owner_doc = @core.Relation::new(
    name=Some("BA_OwnerDoc"),
    source="BA_RevOwner",
    source_property="owned_docs",
    target="BA_Doc",
    target_property="owners",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let proj_doc = @core.Relation::new(
    name=Some("BA_ProjectDoc"),
    source="BA_Project",
    source_property="docs",
    target="BA_Doc",
    target_property="projects",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[
      @core.Property::boolean("approved", nullable=false),
      @core.Property::string("note", nullable=true),
    ],
  )
  let approved_proj_doc = @core.Relation::filtered(
    name="BA_ApprovedProjectDoc",
    base_relation="BA_ProjectDoc",
    source="BA_Project",
    source_property="approved_docs",
    target="BA_Doc",
    target_property="approved_projects",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "approved",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )
  let active_review = @core.Relation::new(
    name=Some("BA_ActiveReview"),
    source="BA_Project",
    source_property="active_docs",
    target="BA_ActiveDoc",
    target_property="review_projects",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("status", nullable=false)],
  )
  let peer_rel = @core.Relation::new(
    name=Some("BA_PeerLink"),
    source="BA_Peer",
    source_property="peers",
    target="BA_Peer",
    target_property="peers",
    cardinality=@core.Cardinality::ManyToMany,
    is_symmetric=true,
  )
  let cust_orders = @core.Relation::new(
    name=Some("BA_CustOrders"),
    source="BA_Cust",
    source_property="orders",
    target="BA_Order",
    target_property="cust",
    cardinality=@core.Cardinality::OneToMany,
  )
  let order_lines = @core.Relation::new(
    name=Some("BA_OrderLines"),
    source="BA_Order",
    source_property="lines",
    target="BA_Line",
    target_property="order",
    cardinality=@core.Cardinality::OneToMany,
  )

  let dictionaries = [
    @core.RealDictionary::new(
      "g_every_active_doc_ready",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BA_ActiveDoc",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::atom("ready", @core.MatchOp::eq(Json::boolean(true))),
          ),
          attribute_query: ["ready"],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_every_merged_ok",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BA_MergedSrc",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::atom("ok", @core.MatchOp::eq(Json::boolean(true))),
          ),
          attribute_query: ["ok"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_any_merged_ok",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "BA_MergedSrc",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::atom("ok", @core.MatchOp::eq(Json::boolean(true))),
          ),
          attribute_query: ["ok"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_any_vip_cust",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "BA_Cust",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::atom(
              "all_big_orders",
              @core.MatchOp::eq(Json::boolean(true)),
            ),
          ),
          attribute_query: ["all_big_orders"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_every_proj_doc_approved",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BA_ProjectDoc",
          property_name: None,
          match_exp: Some(
            @core.BoolExp::atom(
              "approved",
              @core.MatchOp::eq(Json::boolean(true)),
            ),
          ),
          attribute_query: ["approved"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_any_approved_proj_doc",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "BA_ApprovedProjectDoc",
          property_name: None,
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ]

  @core.Schema::new(
    entities=[
      category, rev_owner, doc_with_rev, active_doc, project, peer, src_a, src_b,
      merged_src, cust, order, line,
    ],
    relations=[
      doc_cat, owner_doc, proj_doc, approved_proj_doc, active_review, peer_rel, cust_orders,
      order_lines,
    ],
    dictionaries~,
  )
}

///|
async fn run_c1_a4_advanced_scenario(
  driver : &@driver.DatabaseDriver,
  fresh_driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let schema = build_c1_a4_advanced_schema()
  let tracer = @computations.ExecutionTraceBook::new()
  let controller = @runtime.Controller::new(schema, driver)
  @computations.register_builtin_computations_on_controller(
    controller,
    tracer=Some(tracer),
  )
  controller.setup()

  let tr_link_every = tracer.get("BA_Project.every_link_approved").unwrap()
  let tr_mixed_any = tracer.get("BA_Project.any_approved_ready").unwrap()
  let tr_nested_every = tracer.get("BA_Project.every_doc_cat_active").unwrap()

  // 1. JoinTableLink: pure link, mixed link+target, reverse source.*, nested target.cat.active, FilteredRelation
  let cat1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BA_Category",
      Map([
        ("name", @driver.SqlValue::Text("Eng")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    )
  let cat1_id = cat1.id().unwrap()

  let d1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BA_Doc",
      Map([
        ("title", @driver.SqlValue::Text("Spec")),
        ("active", @driver.SqlValue::Bool(true)),
        ("status", @driver.SqlValue::Text("draft")),
        ("ready", @driver.SqlValue::Bool(false)),
        ("cat", @driver.SqlValue::Text(cat1_id)),
      ]),
    )
  let d1_id = d1.id().unwrap()

  // Global FilteredEntity Every(vacuous): d1 is active & ready=false -> false
  assert_bool_sql(
    controller.get_global_value("g_every_active_doc_ready"),
    false,
    "active doc not ready",
  )

  let ow1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BA_RevOwner",
      Map([("name", @driver.SqlValue::Text("Alpha"))]),
    )
  let ow1_id = ow1.id().unwrap()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation("BA_OwnerDoc", ow1_id, d1_id)

  let p1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("BA_Project", Map([("name", @driver.SqlValue::Text("Alpha"))]))
  let p1_id = p1.id().unwrap()

  tracer.reset_all()

  // Link p1 -> d1 with approved=true (d1.ready=false, cat1.active=true)
  let pd1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "BA_ProjectDoc",
      p1_id,
      d1_id,
      properties=Map([
        ("approved", @driver.SqlValue::Bool(true)),
        ("note", @driver.SqlValue::Text("init")),
      ]),
    )
  let pd1_id = pd1.id().unwrap()
  let p1_r1 = controller
    .find_one(
      "BA_Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_bool_sql(p1_r1.get("every_link_approved"), true, "pd1 approved=true")
  assert_bool_sql(p1_r1.get("any_approved_ready"), false, "pd1 d1.ready=false")
  assert_bool_sql(p1_r1.get("every_doc_cat_active"), true, "pd1 cat active")
  assert_bool_sql(
    p1_r1.get("every_approved_link_ready"),
    false,
    "filtered rel d1 not ready",
  )
  let d1_r1 = controller
    .find_one(
      "BA_Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)),
    )
    .unwrap()
  assert_bool_sql(
    d1_r1.get("any_alpha_owner"),
    true,
    "reverse source.name == Alpha",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_proj_doc_approved"),
    true,
    "global relation Every approved=true",
  )
  assert_bool_sql(
    controller.get_global_value("g_any_approved_proj_doc"),
    true,
    "global filtered relation Any non-empty",
  )
  assert_true(tr_nested_every.full_recompute_count() >= 1)

  // Unrelated link note update -> Skip!
  let skip_before = tr_link_every.skip_count()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "BA_ProjectDoc",
      pd1_id,
      Map([("note", @driver.SqlValue::Text("edited"))]),
    )
  assert_eq(tr_link_every.skip_count(), skip_before + 1)

  // Flip d1.ready: false -> true (target update!):
  // - any_approved_ready short-circuits to true via Incremental (zero full recompute!)
  // - every_approved_link_ready (FilteredRelation) restores true via FullRecomputeFallback!
  // - g_every_active_doc_ready restores true!
  let mixed_full_before = tr_mixed_any.full_recompute_count()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BA_Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)),
      Map([("ready", @driver.SqlValue::Bool(true))]),
    )
  let p1_r2 = controller
    .find_one(
      "BA_Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_bool_sql(p1_r2.get("any_approved_ready"), true, "d1.ready->true any")
  assert_eq(tr_mixed_any.full_recompute_count(), mixed_full_before)
  assert_true(tr_mixed_any.incremental_count() >= 1)
  assert_bool_sql(
    p1_r2.get("every_approved_link_ready"),
    true,
    "filtered rel now ready",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_active_doc_ready"),
    true,
    "active doc now ready",
  )

  // Flip cat1.active: true -> false (nested relation dependency!) -> every_doc_cat_active flips false!
  let nested_full_before = tr_nested_every.full_recompute_count()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BA_Category",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cat1_id)),
      Map([("active", @driver.SqlValue::Bool(false))]),
    )
  let p1_r3 = controller
    .find_one(
      "BA_Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_bool_sql(
    p1_r3.get("every_doc_cat_active"),
    false,
    "cat1->false nested",
  )
  assert_true(tr_nested_every.full_recompute_count() > nested_full_before)

  // Flip pd1.approved: true -> false:
  // - every_link_approved short-circuits to false via Incremental!
  // - any_approved_ready flips to false via FullRecomputeFallback!
  // - every_approved_link_ready (FilteredRelation) becomes empty -> false!
  let link_full_before = tr_link_every.full_recompute_count()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_relation(
      "BA_ProjectDoc",
      pd1_id,
      Map([("approved", @driver.SqlValue::Bool(false))]),
    )
  let p1_r4 = controller
    .find_one(
      "BA_Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_bool_sql(
    p1_r4.get("every_link_approved"),
    false,
    "pd1 approved->false",
  )
  assert_eq(tr_link_every.full_recompute_count(), link_full_before)
  assert_bool_sql(
    p1_r4.get("any_approved_ready"),
    false,
    "pd1 approved->false any",
  )
  assert_bool_sql(
    p1_r4.get("every_approved_link_ready"),
    false,
    "filtered rel empty -> false",
  )
  assert_bool_sql(
    controller.get_global_value("g_every_proj_doc_approved"),
    false,
    "global relation Every flipped false",
  )
  assert_bool_sql(
    controller.get_global_value("g_any_approved_proj_doc"),
    false,
    "global filtered relation Any empty -> false",
  )

  // 2. Colliding `status` field on BA_ActiveReview (link) vs BA_ActiveDoc (FilteredEntity target)
  // Link has status="ok", Doc d1 has status="draft" (active=true).
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "BA_ActiveReview",
      p1_id,
      d1_id,
      properties=Map([("status", @driver.SqlValue::Text("ok"))]),
    )
  let p1_c1 = controller
    .find_one(
      "BA_Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  // Link status is "ok" -> every_active_review_link_ok MUST be true (NOT confused with doc.status="draft"!)
  assert_bool_sql(
    p1_c1.get("every_active_review_link_ok"),
    true,
    "relation-priority link status=ok wins over doc status=draft",
  )
  // Doc status is "draft" -> any_active_doc_status_pub MUST be false!
  assert_bool_sql(
    p1_c1.get("any_active_doc_status_pub"),
    false,
    "relation-priority doc status=draft",
  )
  // Update d1.status -> "published": any_active_doc_status_pub becomes true, link status still "ok" -> true!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BA_Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)),
      Map([("status", @driver.SqlValue::Text("published"))]),
    )
  let p1_c2 = controller
    .find_one(
      "BA_Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_bool_sql(
    p1_c2.get("every_active_review_link_ok"),
    true,
    "relation-priority link status still ok",
  )
  assert_bool_sql(
    p1_c2.get("any_active_doc_status_pub"),
    true,
    "relation-priority doc status->published",
  )
  // Now make d1 inactive (leaves BA_ActiveDoc view!): BOTH must become false!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BA_Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)),
      Map([("active", @driver.SqlValue::Bool(false))]),
    )
  let p1_c3 = controller
    .find_one(
      "BA_Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_bool_sql(
    p1_c3.get("every_active_review_link_ok"),
    false,
    "relation-priority doc left view -> empty -> false",
  )
  assert_bool_sql(
    p1_c3.get("any_active_doc_status_pub"),
    false,
    "relation-priority doc left view -> any false",
  )
  // Re-activate d1 (re-enters BA_ActiveDoc view!): BOTH restore true!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BA_Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)),
      Map([("active", @driver.SqlValue::Bool(true))]),
    )
  let p1_c4 = controller
    .find_one(
      "BA_Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_bool_sql(
    p1_c4.get("every_active_review_link_ok"),
    true,
    "relation-priority doc re-entered view -> true",
  )
  assert_bool_sql(
    p1_c4.get("any_active_doc_status_pub"),
    true,
    "relation-priority doc re-entered view -> any true",
  )

  // 3. Symmetric self-relation (including self-loop!)
  let n1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BA_Peer",
      Map([
        ("name", @driver.SqlValue::Text("N1")),
        ("trusted", @driver.SqlValue::Bool(true)),
      ]),
    )
  let n2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BA_Peer",
      Map([
        ("name", @driver.SqlValue::Text("N2")),
        ("trusted", @driver.SqlValue::Bool(false)),
      ]),
    )
  let n1_id = n1.id().unwrap()
  let n2_id = n2.id().unwrap()
  // Self-loop n1 <-> n1 (n1 is trusted=true)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation("BA_PeerLink", n1_id, n1_id)
  let n1_s1 = controller
    .find_one(
      "BA_Peer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n1_id)),
    )
    .unwrap()
  assert_bool_sql(n1_s1.get("every_peer_trusted"), true, "self-loop trusted")
  assert_bool_sql(n1_s1.get("any_peer_trusted"), true, "self-loop any trusted")
  // Link n1 <-> n2 (n2 is untrusted): n1.every -> false, n2.every -> true (n1 is trusted!)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation("BA_PeerLink", n1_id, n2_id)
  let n1_s2 = controller
    .find_one(
      "BA_Peer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n1_id)),
    )
    .unwrap()
  let n2_s2 = controller
    .find_one(
      "BA_Peer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n2_id)),
    )
    .unwrap()
  assert_bool_sql(
    n1_s2.get("every_peer_trusted"),
    false,
    "n1 linked untrusted n2",
  )
  assert_bool_sql(
    n1_s2.get("any_peer_trusted"),
    true,
    "n1 still has self trusted",
  )
  assert_bool_sql(
    n2_s2.get("every_peer_trusted"),
    true,
    "n2 peer n1 is trusted",
  )
  assert_bool_sql(n2_s2.get("any_peer_trusted"), true, "n2 any trusted")
  // Flip n2.trusted: false -> true => n1.every restores true!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BA_Peer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n2_id)),
      Map([("trusted", @driver.SqlValue::Bool(true))]),
    )
  let n1_s3 = controller
    .find_one(
      "BA_Peer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n1_id)),
    )
    .unwrap()
  assert_bool_sql(
    n1_s3.get("every_peer_trusted"),
    true,
    "n2->trusted restores n1",
  )

  // 4. MergedEntity as Every & Any source
  assert_bool_sql(
    controller.get_global_value("g_every_merged_ok"),
    false,
    "merged empty ne",
  )
  assert_bool_sql(
    controller.get_global_value("g_any_merged_ok"),
    false,
    "merged empty any",
  )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("BA_SrcA", Map([("ok", @driver.SqlValue::Bool(true))]))
  assert_bool_sql(
    controller.get_global_value("g_every_merged_ok"),
    true,
    "merged +A(T)",
  )
  assert_bool_sql(
    controller.get_global_value("g_any_merged_ok"),
    true,
    "merged +A(T) any",
  )
  let sb1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("BA_SrcB", Map([("ok", @driver.SqlValue::Bool(false))]))
  let sb1_id = sb1.id().unwrap()
  assert_bool_sql(
    controller.get_global_value("g_every_merged_ok"),
    false,
    "merged +B(F)",
  )
  assert_bool_sql(
    controller.get_global_value("g_any_merged_ok"),
    true,
    "merged +B(F) any",
  )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "BA_SrcB",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sb1_id)),
      Map([("ok", @driver.SqlValue::Bool(true))]),
    )
  assert_bool_sql(
    controller.get_global_value("g_every_merged_ok"),
    true,
    "merged B->T",
  )

  // 5. 3-level agg-over-agg chain: Line -> Order.total (Summation) -> Cust.all_big_orders (Every) -> Global.g_any_vip_cust (Any)
  assert_bool_sql(
    controller.get_global_value("g_any_vip_cust"),
    false,
    "no vip yet",
  )
  let c1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("BA_Cust", Map([("name", @driver.SqlValue::Text("C1"))]))
  let c1_id = c1.id().unwrap()
  let o1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BA_Order",
      Map([
        ("code", @driver.SqlValue::Text("O1")),
        ("cust", @driver.SqlValue::Text(c1_id)),
      ]),
    )
  let o1_id = o1.id().unwrap()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BA_Line",
      Map([
        ("amount", @driver.SqlValue::Float(60.0)),
        ("order", @driver.SqlValue::Text(o1_id)),
      ]),
    )
  assert_bool_sql(
    controller.get_global_value("g_any_vip_cust"),
    false,
    "O1=60 < 100",
  )
  let l2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "BA_Line",
      Map([
        ("amount", @driver.SqlValue::Float(50.0)),
        ("order", @driver.SqlValue::Text(o1_id)),
      ]),
    )
  let l2_id = l2.id().unwrap()
  // O1.total = 110 >= 100 => C1.all_big_orders = true => g_any_vip_cust = true!
  let c1_r1 = controller
    .find_one(
      "BA_Cust",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
  assert_bool_sql(
    c1_r1.get("all_big_orders"),
    true,
    "3-level C1 all_big_orders",
  )
  assert_bool_sql(
    controller.get_global_value("g_any_vip_cust"),
    true,
    "3-level g_any_vip_cust",
  )

  // Drop l2 -> O1.total = 60 < 100 => C1.all_big_orders = false => g_any_vip_cust = false!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "BA_Line",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(l2_id)),
    )
  let c1_r2 = controller
    .find_one(
      "BA_Cust",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
  assert_bool_sql(
    c1_r2.get("all_big_orders"),
    false,
    "3-level dropped -> false",
  )
  assert_bool_sql(
    controller.get_global_value("g_any_vip_cust"),
    false,
    "3-level global -> false",
  )

  // 6. Fresh-DB full-recompute oracle reconciliation across all entities & globals
  let raw = @storage.ERStorage::new(schema, fresh_driver.dialect())
  raw.setup(fresh_driver)
  let mut_sink : Array[@storage.RecordMutationEvent] = []
  for row in controller.find_records("BA_Category") {
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "BA_Category",
      Map([
        ("id", row.get("id").unwrap()),
        ("name", row.get("name").unwrap()),
        ("active", row.get("active").unwrap()),
      ]),
      mut_sink,
    )
  }
  for row in controller.find_records("BA_RevOwner") {
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "BA_RevOwner",
      Map([("id", row.get("id").unwrap()), ("name", row.get("name").unwrap())]),
      mut_sink,
    )
  }
  for row in controller.find_records("BA_Doc") {
    let f : Map[String, @driver.SqlValue] = Map([
      ("id", row.get("id").unwrap()),
      ("title", row.get("title").unwrap()),
      ("active", row.get("active").unwrap()),
      ("status", row.get("status").unwrap()),
      ("ready", row.get("ready").unwrap()),
    ])
    match row.get("cat") {
      Some(v) => f.set("cat", v)
      None => ()
    }
    let _ = raw.create(@kernel.Cap::mint(), fresh_driver, "BA_Doc", f, mut_sink)
  }
  for row in controller.find_records("BA_Project") {
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "BA_Project",
      Map([("id", row.get("id").unwrap()), ("name", row.get("name").unwrap())]),
      mut_sink,
    )
  }
  for row in controller.find_records("BA_Peer") {
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "BA_Peer",
      Map([
        ("id", row.get("id").unwrap()),
        ("name", row.get("name").unwrap()),
        ("trusted", row.get("trusted").unwrap()),
      ]),
      mut_sink,
    )
  }
  for row in controller.find_records("BA_SrcA") {
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "BA_SrcA",
      Map([("id", row.get("id").unwrap()), ("ok", row.get("ok").unwrap())]),
      mut_sink,
    )
  }
  for row in controller.find_records("BA_SrcB") {
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "BA_SrcB",
      Map([("id", row.get("id").unwrap()), ("ok", row.get("ok").unwrap())]),
      mut_sink,
    )
  }
  for row in controller.find_records("BA_Cust") {
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "BA_Cust",
      Map([("id", row.get("id").unwrap()), ("name", row.get("name").unwrap())]),
      mut_sink,
    )
  }
  for row in controller.find_records("BA_Order") {
    let f : Map[String, @driver.SqlValue] = Map([
      ("id", row.get("id").unwrap()),
      ("code", row.get("code").unwrap()),
    ])
    match row.get("cust") {
      Some(v) => f.set("cust", v)
      None => ()
    }
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "BA_Order",
      f,
      mut_sink,
    )
  }
  for row in controller.find_records("BA_Line") {
    let f : Map[String, @driver.SqlValue] = Map([
      ("id", row.get("id").unwrap()),
      ("amount", row.get("amount").unwrap()),
    ])
    match row.get("order") {
      Some(v) => f.set("order", v)
      None => ()
    }
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "BA_Line",
      f,
      mut_sink,
    )
  }
  for row in controller.find_relations("BA_OwnerDoc") {
    let sid = match row.get("source_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let tid = match row.get("target_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = raw.create_relation(
      @kernel.Cap::mint(),
      fresh_driver,
      "BA_OwnerDoc",
      sid,
      tid,
      mut_sink,
    )
  }
  for row in controller.find_relations("BA_ProjectDoc") {
    let sid = match row.get("source_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let tid = match row.get("target_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = raw.create_relation(
      @kernel.Cap::mint(),
      fresh_driver,
      "BA_ProjectDoc",
      sid,
      tid,
      mut_sink,
      properties=Map([("approved", row.get("approved").unwrap())]),
    )
  }
  for row in controller.find_relations("BA_ActiveReview") {
    let sid = match row.get("source_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let tid = match row.get("target_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = raw.create_relation(
      @kernel.Cap::mint(),
      fresh_driver,
      "BA_ActiveReview",
      sid,
      tid,
      mut_sink,
      properties=Map([("status", row.get("status").unwrap())]),
    )
  }
  for row in controller.find_relations("BA_PeerLink") {
    let sid = match row.get("source_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let tid = match row.get("target_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = raw.create_relation(
      @kernel.Cap::mint(),
      fresh_driver,
      "BA_PeerLink",
      sid,
      tid,
      mut_sink,
    )
  }

  let oracle = @runtime.Controller::new(schema, fresh_driver)
  @computations.register_builtin_computations_on_controller(oracle)
  oracle.setup()

  for
    gkey in [
      "g_every_active_doc_ready", "g_every_merged_ok", "g_any_merged_ok", "g_any_vip_cust",
      "g_every_proj_doc_approved", "g_any_approved_proj_doc",
    ] {
    assert_eq(controller.get_global_value(gkey), oracle.get_global_value(gkey))
  }
  let p1_inc = controller
    .find_one(
      "BA_Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  let p1_ora = oracle
    .find_one(
      "BA_Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  for
    f in [
      "every_link_approved", "any_approved_ready", "every_doc_cat_active", "every_active_review_link_ok",
      "any_active_doc_status_pub", "every_approved_link_ready",
    ] {
    assert_eq(p1_inc.get(f), p1_ora.get(f))
  }
  for pid in [n1_id, n2_id] {
    let inc_p = controller
      .find_one(
        "BA_Peer",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
      )
      .unwrap()
    let ora_p = oracle
      .find_one(
        "BA_Peer",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
      )
      .unwrap()
    assert_eq(inc_p.get("every_peer_trusted"), ora_p.get("every_peer_trusted"))
    assert_eq(inc_p.get("any_peer_trusted"), ora_p.get("any_peer_trusted"))
  }
  let inc_d = controller
    .find_one(
      "BA_Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)),
    )
    .unwrap()
  let ora_d = oracle
    .find_one(
      "BA_Doc",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(d1_id)),
    )
    .unwrap()
  assert_eq(inc_d.get("any_alpha_owner"), ora_d.get("any_alpha_owner"))
  let inc_c = controller
    .find_one(
      "BA_Cust",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
  let ora_c = oracle
    .find_one(
      "BA_Cust",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
  assert_eq(inc_c.get("all_big_orders"), ora_c.get("all_big_orders"))
}

///|
async test "Every(not_empty=false/true) & Any across Global/InlineFkChild(FK rebind)/InlineFkHost/Relation-hosted, 3VL NULL, callbacks, rollback & ExecutionTrace on SQLite" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let fresh : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c1_a4_core_scenario(drv, fresh)
  drv.close()
  fresh.close()
}

///|
async test "Every(not_empty=false/true) & Any across Global/InlineFkChild(FK rebind)/InlineFkHost/Relation-hosted, 3VL NULL, callbacks, rollback & ExecutionTrace on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_a4_core_main", async fn(drv) {
    @driver.with_isolated_pg_db("q04_c1_a4_core_oracle", async fn(fresh) {
      run_c1_a4_core_scenario(drv, fresh)
    })
  })
}

///|
async test "Every & Any across JoinTableLink (forward/reverse/mixed/nested/symmetric/colliding FilteredEntity), views & 3-level agg-over-agg on SQLite" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let fresh : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c1_a4_advanced_scenario(drv, fresh)
  drv.close()
  fresh.close()
}

///|
async test "Every & Any across JoinTableLink (forward/reverse/mixed/nested/symmetric/colliding FilteredEntity), views & 3-level agg-over-agg on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_a4_adv_main", async fn(drv) {
    @driver.with_isolated_pg_db("q04_c1_a4_adv_oracle", async fn(fresh) {
      run_c1_a4_advanced_scenario(drv, fresh)
    })
  })
}

///|
/// Builds the regression schema covering single-transaction
/// `Controller.dispatch` dual updates of `JoinTableLink` + opposite-endpoint
/// entity fields and `FilteredEntity` view membership across:
/// - Forward `SourceToTarget`: `Any AND`, `Every OR (not_empty=false/true)`,
///   `Every AND (not_empty=false/true)`, plus sibling `Count` parity check
/// - `FilteredEntity` target (`D4ActiveProjTag -> D4ActiveTag`) with link-only
///   predicate (`needs_target_record == true` via view membership)
/// - Reverse `TargetToSource`: `Any AND` & `Every OR (not_empty=true)` on `D4Tag`
/// - Symmetric `JoinTableLink`: `Any AND` & `Every OR (not_empty=true)` on `D4Node`
/// - `after_dispatch` transaction rollback atomicity for persisted `__axiom_agg_item__`
fn build_c1_a4_d_c4_01_dual_update_schema() -> @core.Schema raise Error {
  let score_ge_5 = @core.BoolExp::atom(
    "score",
    @core.MatchOp::gte(Json::number(5.0)),
  )
  let target_active = @core.BoolExp::atom(
    "target.active",
    @core.MatchOp::eq(Json::boolean(true)),
  )
  let source_enabled = @core.BoolExp::atom(
    "source.enabled",
    @core.MatchOp::eq(Json::boolean(true)),
  )
  let weight_ge_5 = @core.BoolExp::atom(
    "weight",
    @core.MatchOp::gte(Json::number(5.0)),
  )
  let target_online = @core.BoolExp::atom(
    "target.online",
    @core.MatchOp::eq(Json::boolean(true)),
  )

  let proj = @core.Entity::new("D4Proj", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::boolean("enabled", nullable=false),
    // Sibling Count using same agg_common.mbt per-edge item state
    @core.Property::int(
      "cnt_and",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D4ProjTag",
          property_name: Some("tags"),
          match_exp: Some(@core.BoolExp::And(score_ge_5, target_active)),
          attribute_query: ["score", "target.active"],
          callback_name: None,
        }),
      ),
    ),
    // Case 1: Any AND (score >= 5 && target.active == true)
    @core.Property::boolean(
      "any_and",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "D4ProjTag",
          property_name: Some("tags"),
          match_exp: Some(@core.BoolExp::And(score_ge_5, target_active)),
          attribute_query: ["score", "target.active"],
          callback_name: None,
        }),
      ),
    ),
    // Case 2: Every OR (not_empty=false & not_empty=true)
    @core.Property::boolean(
      "every_or_vac",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "D4ProjTag",
          property_name: Some("tags"),
          match_exp: Some(@core.BoolExp::Or(score_ge_5, target_active)),
          attribute_query: ["score", "target.active"],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
    @core.Property::boolean(
      "every_or_ne",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "D4ProjTag",
          property_name: Some("tags"),
          match_exp: Some(@core.BoolExp::Or(score_ge_5, target_active)),
          attribute_query: ["score", "target.active"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    // Case 3: Every AND (not_empty=false & not_empty=true)
    @core.Property::boolean(
      "every_and_vac",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "D4ProjTag",
          property_name: Some("tags"),
          match_exp: Some(@core.BoolExp::And(score_ge_5, target_active)),
          attribute_query: ["score", "target.active"],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
    @core.Property::boolean(
      "every_and_ne",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "D4ProjTag",
          property_name: Some("tags"),
          match_exp: Some(@core.BoolExp::And(score_ge_5, target_active)),
          attribute_query: ["score", "target.active"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    // Case 4: FilteredEntity target (D4ActiveProjTag -> D4ActiveTag), link-only score >= 5
    @core.Property::boolean(
      "any_active_high",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "D4ActiveProjTag",
          property_name: Some("active_tags"),
          match_exp: Some(score_ge_5),
          attribute_query: ["score"],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "every_active_high_ne",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "D4ActiveProjTag",
          property_name: Some("active_tags"),
          match_exp: Some(score_ge_5),
          attribute_query: ["score"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.Property::boolean(
      "every_active_high_vac",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "D4ActiveProjTag",
          property_name: Some("active_tags"),
          match_exp: Some(score_ge_5),
          attribute_query: ["score"],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
  ])

  // Case 5: Reverse TargetToSource aggregations on D4RevTag (separate D4RevProj source to keep DAG acyclic)
  let rev_proj = @core.Entity::new("D4RevProj", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::boolean("enabled", nullable=false),
  ])
  let rev_tag = @core.Entity::new("D4RevTag", properties=[
    @core.Property::string("label", nullable=false),
    @core.Property::boolean(
      "any_rev_and",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "D4RevProjTag",
          property_name: Some("rev_projects"),
          match_exp: Some(@core.BoolExp::And(score_ge_5, source_enabled)),
          attribute_query: ["score", "source.enabled"],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "every_rev_or_ne",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "D4RevProjTag",
          property_name: Some("rev_projects"),
          match_exp: Some(@core.BoolExp::Or(score_ge_5, source_enabled)),
          attribute_query: ["score", "source.enabled"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
  ])

  let tag = @core.Entity::new("D4Tag", properties=[
    @core.Property::string("label", nullable=false),
    @core.Property::boolean("active", nullable=false),
  ])

  let active_tag = @core.Entity::filtered(
    "D4ActiveTag",
    base_entity="D4Tag",
    match_exp=@core.BoolExp::atom(
      "active",
      @core.MatchOp::eq(Json::boolean(true)),
    ),
  )

  // Case 6: Symmetric JoinTableLink entity
  let node = @core.Entity::new("D4Node", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::boolean("online", nullable=false),
    @core.Property::boolean(
      "any_sym_and",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "D4NodeLink",
          property_name: Some("links"),
          match_exp: Some(@core.BoolExp::And(weight_ge_5, target_online)),
          attribute_query: ["weight", "target.online"],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "every_sym_or_ne",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "D4NodeLink",
          property_name: Some("links"),
          match_exp: Some(@core.BoolExp::Or(weight_ge_5, target_online)),
          attribute_query: ["weight", "target.online"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
  ])

  let proj_tag = @core.Relation::new(
    name=Some("D4ProjTag"),
    source="D4Proj",
    source_property="tags",
    target="D4Tag",
    target_property="projects",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("score", nullable=false)],
  )
  let rev_proj_tag = @core.Relation::new(
    name=Some("D4RevProjTag"),
    source="D4RevProj",
    source_property="rev_tags",
    target="D4RevTag",
    target_property="rev_projects",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("score", nullable=false)],
  )
  let active_proj_tag = @core.Relation::new(
    name=Some("D4ActiveProjTag"),
    source="D4Proj",
    source_property="active_tags",
    target="D4ActiveTag",
    target_property="active_projects",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("score", nullable=false)],
  )
  let node_link = @core.Relation::new(
    name=Some("D4NodeLink"),
    source="D4Node",
    source_property="links",
    target="D4Node",
    target_property="links",
    cardinality=@core.Cardinality::ManyToMany,
    is_symmetric=true,
    properties=[@core.Property::int("weight", nullable=false)],
  )

  let interactions = [
    @core.Interaction::new(
      name="dual_link_then_target",
      action=@core.Action::new("dual_link_then_target"),
    ),
    @core.Interaction::new(
      name="dual_target_then_link",
      action=@core.Action::new("dual_target_then_link"),
    ),
    @core.Interaction::new(
      name="dual_reverse_link_and_source",
      action=@core.Action::new("dual_reverse_link_and_source"),
    ),
    @core.Interaction::new(
      name="dual_sym_link_and_peer",
      action=@core.Action::new("dual_sym_link_and_peer"),
    ),
    @core.Interaction::new(
      name="dual_update_abort_after_dispatch",
      action=@core.Action::new("dual_update_abort_after_dispatch"),
    ),
  ]

  @core.Schema::new(
    entities=[proj, tag, active_tag, rev_proj, rev_tag, node],
    relations=[proj_tag, rev_proj_tag, active_proj_tag, node_link],
    interactions~,
  )
}

///|
async fn run_c1_a4_d_c4_01_dual_update_scenario(
  driver : &@driver.DatabaseDriver,
  fresh_driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let schema = build_c1_a4_d_c4_01_dual_update_schema()
  let tracer = @computations.ExecutionTraceBook::new()
  let controller = @runtime.Controller::new(schema, driver)
  @computations.register_builtin_computations_on_controller(
    controller,
    tracer=Some(tracer),
  )

  controller.register_action("dual_link_then_target", async fn(wctx, ictx) {
    let rel_name = match ictx.payload.get("rel") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "D4ProjTag"
    }
    let link_id = match ictx.payload.get("link_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let tag_id = match ictx.payload.get("tag_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let next_score = ictx.payload.get("score").unwrap()
    let next_active = ictx.payload.get("active").unwrap()
    let _ = wctx.update_relation(
      rel_name,
      link_id,
      Map([("score", next_score)]),
    )
    let _ = wctx.update_fact(
      "D4Tag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tag_id)),
      Map([("active", next_active)]),
    )
  })

  controller.register_action("dual_target_then_link", async fn(wctx, ictx) {
    let rel_name = match ictx.payload.get("rel") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "D4ActiveProjTag"
    }
    let link_id = match ictx.payload.get("link_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let tag_id = match ictx.payload.get("tag_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let next_score = ictx.payload.get("score").unwrap()
    let next_active = ictx.payload.get("active").unwrap()
    let _ = wctx.update_fact(
      "D4Tag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tag_id)),
      Map([("active", next_active)]),
    )
    let _ = wctx.update_relation(
      rel_name,
      link_id,
      Map([("score", next_score)]),
    )
  })

  controller.register_action("dual_reverse_link_and_source", async fn(
    wctx,
    ictx,
  ) {
    let link_id = match ictx.payload.get("link_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let proj_id = match ictx.payload.get("proj_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let next_score = ictx.payload.get("score").unwrap()
    let next_enabled = ictx.payload.get("enabled").unwrap()
    let _ = wctx.update_relation(
      "D4RevProjTag",
      link_id,
      Map([("score", next_score)]),
    )
    let _ = wctx.update_fact(
      "D4RevProj",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(proj_id)),
      Map([("enabled", next_enabled)]),
    )
  })

  controller.register_action("dual_sym_link_and_peer", async fn(wctx, ictx) {
    let link_id = match ictx.payload.get("link_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let peer_id = match ictx.payload.get("peer_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let next_weight = ictx.payload.get("weight").unwrap()
    let next_online = ictx.payload.get("online").unwrap()
    let _ = wctx.update_relation(
      "D4NodeLink",
      link_id,
      Map([("weight", next_weight)]),
    )
    let _ = wctx.update_fact(
      "D4Node",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(peer_id)),
      Map([("online", next_online)]),
    )
  })

  controller.register_action("dual_update_abort_after_dispatch", async fn(
    wctx,
    ictx,
  ) {
    let link_id = match ictx.payload.get("link_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let tag_id = match ictx.payload.get("tag_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.update_relation(
      "D4ProjTag",
      link_id,
      Map([("score", @driver.SqlValue::Int(1L))]),
    )
    let _ = wctx.update_fact(
      "D4Tag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tag_id)),
      Map([("active", @driver.SqlValue::Bool(false))]),
    )
  })
  // Abort strictly inside after_dispatch (AFTER Scheduler::propagate wrote __axiom_agg_item__)
  controller.register_after_dispatch("dual_update_abort_after_dispatch", _adctx => {
    raise @runtime.RuntimeError::ComputationFailed(
      computation="dual_update_abort_after_dispatch",
      message="intentional post-propagation rollback for __axiom_agg_item__ verification",
    )
  })

  controller.setup()

  let tr_any_and = tracer.get("D4Proj.any_and").unwrap()
  let tr_every_or_ne = tracer.get("D4Proj.every_or_ne").unwrap()
  let tr_every_and_ne = tracer.get("D4Proj.every_and_ne").unwrap()
  let tr_any_active = tracer.get("D4Proj.any_active_high").unwrap()

  // --- Setup Case 1 & Case 3 & Case 5: p1 <-> t1 (score=10, active=true, enabled=true) ---
  let p1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D4Proj",
      Map([
        ("name", @driver.SqlValue::Text("P1")),
        ("enabled", @driver.SqlValue::Bool(true)),
      ]),
    )
  let p1_id = p1.id().unwrap()
  let t1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D4Tag",
      Map([
        ("label", @driver.SqlValue::Text("T1")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    )
  let t1_id = t1.id().unwrap()
  let l1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "D4ProjTag",
      p1_id,
      t1_id,
      properties=Map([("score", @driver.SqlValue::Int(10L))]),
    )
  let l1_id = l1.id().unwrap()

  let p1_init = controller
    .find_one(
      "D4Proj",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_eq(p1_init.get("cnt_and"), Some(@driver.SqlValue::Int(1L)))
  assert_bool_sql(p1_init.get("any_and"), true, "p1 init any_and")
  assert_bool_sql(p1_init.get("every_and_vac"), true, "p1 init every_and_vac")
  assert_bool_sql(p1_init.get("every_and_ne"), true, "p1 init every_and_ne")
  assert_bool_sql(p1_init.get("every_or_vac"), true, "p1 init every_or_vac")
  assert_bool_sql(p1_init.get("every_or_ne"), true, "p1 init every_or_ne")

  // Case 7 (Rollback atomicity): run dual update that aborts in after_dispatch
  // (after Scheduler::propagate has already mutated derived fields & __axiom_agg_item__).
  let mut saw_rollback = false
  try {
    let _ = controller.dispatch(
      "dual_update_abort_after_dispatch",
      @runtime.InteractionContext::new(
        payload=Map([
          ("link_id", @driver.SqlValue::Text(l1_id)),
          ("tag_id", @driver.SqlValue::Text(t1_id)),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(..) => saw_rollback = true
    _ => ()
  }
  assert_true(saw_rollback)
  let p1_after_abort = controller
    .find_one(
      "D4Proj",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_eq(p1_after_abort.get("cnt_and"), Some(@driver.SqlValue::Int(1L)))
  assert_bool_sql(
    p1_after_abort.get("any_and"),
    true,
    "p1 post-abort any_and still true",
  )
  assert_bool_sql(
    p1_after_abort.get("every_and_ne"),
    true,
    "p1 post-abort every_and_ne still true",
  )

  // Now commit the SAME single-tx dual update (link.score: 10->1 AND tag.active: true->false)!
  // Proves BOTH Case 1 (Any AND), Case 3 (Every AND short-circuit!), AND Case 7 (__axiom_agg_item__ rolled back cleanly)!
  tracer.reset_all()
  let _ = controller.dispatch(
    "dual_link_then_target",
    @runtime.InteractionContext::new(
      payload=Map([
        ("rel", @driver.SqlValue::Text("D4ProjTag")),
        ("link_id", @driver.SqlValue::Text(l1_id)),
        ("tag_id", @driver.SqlValue::Text(t1_id)),
        ("score", @driver.SqlValue::Int(1L)),
        ("active", @driver.SqlValue::Bool(false)),
      ]),
    ),
  )
  let p1_after_drop = controller
    .find_one(
      "D4Proj",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_eq(p1_after_drop.get("cnt_and"), Some(@driver.SqlValue::Int(0L)))
  assert_bool_sql(
    p1_after_drop.get("any_and"),
    false,
    "dual-predicate Case 1: Any AND dual (10,true)->(1,false) MUST become false",
  )
  assert_bool_sql(
    p1_after_drop.get("every_and_vac"),
    false,
    "dual-predicate Case 3: Every AND vac dual -> false",
  )
  assert_bool_sql(
    p1_after_drop.get("every_and_ne"),
    false,
    "dual-predicate Case 3: Every AND ne dual -> false",
  )
  assert_bool_sql(
    p1_after_drop.get("every_or_vac"),
    false,
    "dual-predicate Case 2 prep: Every OR vac -> false",
  )
  assert_bool_sql(
    p1_after_drop.get("every_or_ne"),
    false,
    "dual-predicate Case 2 prep: Every OR ne -> false",
  )
  // ExecutionTrace verification:
  // Persisted dual counters keep BOTH Any AND and Every AND strictly O(1) Incremental (full=0)!
  assert_eq(tr_any_and.full_recompute_count(), 0)
  assert_true(tr_any_and.incremental_count() >= 1)
  assert_eq(tr_every_and_ne.full_recompute_count(), 0)
  assert_true(tr_every_and_ne.incremental_count() >= 1)

  // --- Case 2: Every OR dual update (1, false) -> (10, true) in single tx ---
  let or_full_before = tr_every_or_ne.full_recompute_count()
  let and_full_before = tr_every_and_ne.full_recompute_count()
  let or_inc_before = tr_every_or_ne.incremental_count()
  let and_inc_before = tr_every_and_ne.incremental_count()
  let any_inc_before = tr_any_and.incremental_count()
  let any_full_before = tr_any_and.full_recompute_count()
  let _ = controller.dispatch(
    "dual_link_then_target",
    @runtime.InteractionContext::new(
      payload=Map([
        ("rel", @driver.SqlValue::Text("D4ProjTag")),
        ("link_id", @driver.SqlValue::Text(l1_id)),
        ("tag_id", @driver.SqlValue::Text(t1_id)),
        ("score", @driver.SqlValue::Int(10L)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    ),
  )
  let p1_after_restore = controller
    .find_one(
      "D4Proj",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_eq(p1_after_restore.get("cnt_and"), Some(@driver.SqlValue::Int(1L)))
  assert_bool_sql(
    p1_after_restore.get("every_or_vac"),
    true,
    "dual-predicate Case 2: Every OR vac dual (1,false)->(10,true) MUST restore true",
  )
  assert_bool_sql(
    p1_after_restore.get("every_or_ne"),
    true,
    "dual-predicate Case 2: Every OR ne dual (1,false)->(10,true) MUST restore true",
  )
  assert_bool_sql(
    p1_after_restore.get("every_and_vac"),
    true,
    "dual-predicate Case 3: Every AND vac dual (1,false)->(10,true) MUST restore true",
  )
  assert_bool_sql(
    p1_after_restore.get("every_and_ne"),
    true,
    "dual-predicate Case 3: Every AND ne dual (1,false)->(10,true) MUST restore true",
  )
  assert_bool_sql(
    p1_after_restore.get("any_and"),
    true,
    "dual-predicate Case 1 restore: Any AND short-circuits to true",
  )
  // ExecutionTrace verification:
  // Persisted dual counters keep Every OR, Every AND, and Any AND strictly O(1) Incremental (ZERO full recompute)!
  assert_eq(tr_every_or_ne.full_recompute_count(), or_full_before)
  assert_eq(tr_every_and_ne.full_recompute_count(), and_full_before)
  assert_eq(tr_any_and.full_recompute_count(), any_full_before)
  assert_true(tr_every_or_ne.incremental_count() > or_inc_before)
  assert_true(tr_every_and_ne.incremental_count() > and_inc_before)
  assert_true(tr_any_and.incremental_count() > any_inc_before)

  // --- Case 3B: Multi-edge host (p1 linked to 2 tags t1 & t1b): single-tx dual update on 1st edge ---
  // While 2nd edge remains (10, true), Any stays true and Every flips false; dropping 2nd edge flips Any false!
  let t1b = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D4Tag",
      Map([
        ("label", @driver.SqlValue::Text("T1B")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    )
  let t1b_id = t1b.id().unwrap()
  let l1b = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "D4ProjTag",
      p1_id,
      t1b_id,
      properties=Map([("score", @driver.SqlValue::Int(10L))]),
    )
  let l1b_id = l1b.id().unwrap()
  let _ = controller.dispatch(
    "dual_link_then_target",
    @runtime.InteractionContext::new(
      payload=Map([
        ("rel", @driver.SqlValue::Text("D4ProjTag")),
        ("link_id", @driver.SqlValue::Text(l1_id)),
        ("tag_id", @driver.SqlValue::Text(t1_id)),
        ("score", @driver.SqlValue::Int(1L)),
        ("active", @driver.SqlValue::Bool(false)),
      ]),
    ),
  )
  let p1_multi_1 = controller
    .find_one(
      "D4Proj",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_eq(p1_multi_1.get("cnt_and"), Some(@driver.SqlValue::Int(1L)))
  assert_bool_sql(
    p1_multi_1.get("any_and"),
    true,
    "multi-edge: l1b still (10,true) keeps Any true",
  )
  assert_bool_sql(
    p1_multi_1.get("every_and_ne"),
    false,
    "multi-edge: l1 (1,false) flips Every AND false",
  )
  assert_bool_sql(
    p1_multi_1.get("every_or_ne"),
    false,
    "multi-edge: l1 (1,false) flips Every OR false",
  )
  // Now dual-drop 2nd edge l1b/t1b too -> Any MUST flip false!
  let _ = controller.dispatch(
    "dual_link_then_target",
    @runtime.InteractionContext::new(
      payload=Map([
        ("rel", @driver.SqlValue::Text("D4ProjTag")),
        ("link_id", @driver.SqlValue::Text(l1b_id)),
        ("tag_id", @driver.SqlValue::Text(t1b_id)),
        ("score", @driver.SqlValue::Int(1L)),
        ("active", @driver.SqlValue::Bool(false)),
      ]),
    ),
  )
  let p1_multi_2 = controller
    .find_one(
      "D4Proj",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_eq(p1_multi_2.get("cnt_and"), Some(@driver.SqlValue::Int(0L)))
  assert_bool_sql(
    p1_multi_2.get("any_and"),
    false,
    "multi-edge: both edges (1,false) flips Any false",
  )
  // Restore l1/t1 -> Any true, Every OR STILL false because l1b/t1b is (1,false)!
  let _ = controller.dispatch(
    "dual_link_then_target",
    @runtime.InteractionContext::new(
      payload=Map([
        ("rel", @driver.SqlValue::Text("D4ProjTag")),
        ("link_id", @driver.SqlValue::Text(l1_id)),
        ("tag_id", @driver.SqlValue::Text(t1_id)),
        ("score", @driver.SqlValue::Int(10L)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    ),
  )
  let p1_multi_3 = controller
    .find_one(
      "D4Proj",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_eq(p1_multi_3.get("cnt_and"), Some(@driver.SqlValue::Int(1L)))
  assert_bool_sql(
    p1_multi_3.get("any_and"),
    true,
    "multi-edge: restoring l1 flips Any true",
  )
  assert_bool_sql(
    p1_multi_3.get("every_or_ne"),
    false,
    "multi-edge: l1b still (1,false) keeps Every OR false",
  )
  // Restore l1b/t1b -> Every OR & Every AND BOTH restore true!
  let _ = controller.dispatch(
    "dual_link_then_target",
    @runtime.InteractionContext::new(
      payload=Map([
        ("rel", @driver.SqlValue::Text("D4ProjTag")),
        ("link_id", @driver.SqlValue::Text(l1b_id)),
        ("tag_id", @driver.SqlValue::Text(t1b_id)),
        ("score", @driver.SqlValue::Int(10L)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    ),
  )
  let p1_multi_4 = controller
    .find_one(
      "D4Proj",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_eq(p1_multi_4.get("cnt_and"), Some(@driver.SqlValue::Int(2L)))
  assert_bool_sql(
    p1_multi_4.get("every_or_ne"),
    true,
    "multi-edge: restoring l1b restores Every OR true",
  )
  assert_bool_sql(
    p1_multi_4.get("every_and_ne"),
    true,
    "multi-edge: restoring l1b restores Every AND true",
  )

  // --- Case 4: FilteredEntity view exit/re-entry + link update in single tx (BOTH mutation orders!) ---
  let p2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D4Proj",
      Map([
        ("name", @driver.SqlValue::Text("P2_View")),
        ("enabled", @driver.SqlValue::Bool(true)),
      ]),
    )
  let p2_id = p2.id().unwrap()
  let t2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D4Tag",
      Map([
        ("label", @driver.SqlValue::Text("T2_View")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    )
  let t2_id = t2.id().unwrap()
  let al1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "D4ActiveProjTag",
      p2_id,
      t2_id,
      properties=Map([("score", @driver.SqlValue::Int(10L))]),
    )
  let al1_id = al1.id().unwrap()
  let p2_init = controller
    .find_one(
      "D4Proj",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p2_id)),
    )
    .unwrap()
  assert_bool_sql(p2_init.get("any_active_high"), true, "p2 init any_active")
  assert_bool_sql(
    p2_init.get("every_active_high_ne"),
    true,
    "p2 init every_active ne",
  )
  assert_bool_sql(
    p2_init.get("every_active_high_vac"),
    true,
    "p2 init every_active vac",
  )

  // Order A: update link (score: 10->1) THEN target exits D4ActiveTag (active: true->false)
  let active_full_before = tr_any_active.full_recompute_count()
  let active_inc_before = tr_any_active.incremental_count()
  let _ = controller.dispatch(
    "dual_link_then_target",
    @runtime.InteractionContext::new(
      payload=Map([
        ("rel", @driver.SqlValue::Text("D4ActiveProjTag")),
        ("link_id", @driver.SqlValue::Text(al1_id)),
        ("tag_id", @driver.SqlValue::Text(t2_id)),
        ("score", @driver.SqlValue::Int(1L)),
        ("active", @driver.SqlValue::Bool(false)),
      ]),
    ),
  )
  let p2_exited = controller
    .find_one(
      "D4Proj",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p2_id)),
    )
    .unwrap()
  assert_bool_sql(
    p2_exited.get("any_active_high"),
    false,
    "dual-predicate Case 4A: FilteredEntity exit + link drop MUST flip Any to false",
  )
  assert_bool_sql(
    p2_exited.get("every_active_high_ne"),
    false,
    "dual-predicate Case 4A: FilteredEntity exit -> empty -> Every(not_empty=true) false",
  )
  assert_bool_sql(
    p2_exited.get("every_active_high_vac"),
    true,
    "dual-predicate Case 4A: FilteredEntity exit -> empty -> Every(not_empty=false) true",
  )
  assert_eq(tr_any_active.full_recompute_count(), active_full_before)
  assert_true(tr_any_active.incremental_count() > active_inc_before)

  // Order B: target re-enters D4ActiveTag (active: false->true) THEN update link (score: 1->10)
  let _ = controller.dispatch(
    "dual_target_then_link",
    @runtime.InteractionContext::new(
      payload=Map([
        ("rel", @driver.SqlValue::Text("D4ActiveProjTag")),
        ("link_id", @driver.SqlValue::Text(al1_id)),
        ("tag_id", @driver.SqlValue::Text(t2_id)),
        ("score", @driver.SqlValue::Int(10L)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    ),
  )
  let p2_reentered = controller
    .find_one(
      "D4Proj",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p2_id)),
    )
    .unwrap()
  assert_bool_sql(
    p2_reentered.get("any_active_high"),
    true,
    "dual-predicate Case 4B: FilteredEntity re-entry + link restore -> Any true",
  )
  assert_bool_sql(
    p2_reentered.get("every_active_high_ne"),
    true,
    "dual-predicate Case 4B: FilteredEntity re-entry + link restore -> Every(ne) true",
  )
  assert_bool_sql(
    p2_reentered.get("every_active_high_vac"),
    true,
    "dual-predicate Case 4B: FilteredEntity re-entry + link restore -> Every(vac) true",
  )

  // Order B reverse: target exits D4ActiveTag FIRST, THEN link score drops 10 -> 1
  let _ = controller.dispatch(
    "dual_target_then_link",
    @runtime.InteractionContext::new(
      payload=Map([
        ("rel", @driver.SqlValue::Text("D4ActiveProjTag")),
        ("link_id", @driver.SqlValue::Text(al1_id)),
        ("tag_id", @driver.SqlValue::Text(t2_id)),
        ("score", @driver.SqlValue::Int(1L)),
        ("active", @driver.SqlValue::Bool(false)),
      ]),
    ),
  )
  let p2_exited_rev = controller
    .find_one(
      "D4Proj",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p2_id)),
    )
    .unwrap()
  assert_bool_sql(
    p2_exited_rev.get("any_active_high"),
    false,
    "dual-predicate Case 4C: target-first view exit + link drop -> Any false",
  )
  assert_bool_sql(
    p2_exited_rev.get("every_active_high_ne"),
    false,
    "dual-predicate Case 4C: target-first view exit -> Every(ne) false",
  )
  assert_bool_sql(
    p2_exited_rev.get("every_active_high_vac"),
    true,
    "dual-predicate Case 4C: target-first view exit -> Every(vac) true",
  )

  // --- Case 5: Reverse TargetToSource dual update (link.score + source D4RevProj.enabled) ---
  let rp1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D4RevProj",
      Map([
        ("name", @driver.SqlValue::Text("RP1")),
        ("enabled", @driver.SqlValue::Bool(true)),
      ]),
    )
  let rp1_id = rp1.id().unwrap()
  let rt1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("D4RevTag", Map([("label", @driver.SqlValue::Text("RT1"))]))
  let rt1_id = rt1.id().unwrap()
  let rl1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "D4RevProjTag",
      rp1_id,
      rt1_id,
      properties=Map([("score", @driver.SqlValue::Int(10L))]),
    )
  let rl1_id = rl1.id().unwrap()

  let t1_before_rev = controller
    .find_one(
      "D4RevTag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rt1_id)),
    )
    .unwrap()
  assert_bool_sql(
    t1_before_rev.get("any_rev_and"),
    true,
    "rev init any_rev_and",
  )
  assert_bool_sql(
    t1_before_rev.get("every_rev_or_ne"),
    true,
    "rev init every_rev_or_ne",
  )

  let _ = controller.dispatch(
    "dual_reverse_link_and_source",
    @runtime.InteractionContext::new(
      payload=Map([
        ("link_id", @driver.SqlValue::Text(rl1_id)),
        ("proj_id", @driver.SqlValue::Text(rp1_id)),
        ("score", @driver.SqlValue::Int(1L)),
        ("enabled", @driver.SqlValue::Bool(false)),
      ]),
    ),
  )
  let t1_rev_drop = controller
    .find_one(
      "D4RevTag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rt1_id)),
    )
    .unwrap()
  assert_bool_sql(
    t1_rev_drop.get("any_rev_and"),
    false,
    "dual-predicate Case 5: Reverse TargetToSource Any AND dual (10,true)->(1,false) MUST become false",
  )
  assert_bool_sql(
    t1_rev_drop.get("every_rev_or_ne"),
    false,
    "dual-predicate Case 5: Reverse TargetToSource Every OR dual -> false",
  )

  let _ = controller.dispatch(
    "dual_reverse_link_and_source",
    @runtime.InteractionContext::new(
      payload=Map([
        ("link_id", @driver.SqlValue::Text(rl1_id)),
        ("proj_id", @driver.SqlValue::Text(rp1_id)),
        ("score", @driver.SqlValue::Int(10L)),
        ("enabled", @driver.SqlValue::Bool(true)),
      ]),
    ),
  )
  let t1_rev_restore = controller
    .find_one(
      "D4RevTag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rt1_id)),
    )
    .unwrap()
  assert_bool_sql(
    t1_rev_restore.get("any_rev_and"),
    true,
    "dual-predicate Case 5: Reverse TargetToSource Any AND dual restore -> true",
  )
  assert_bool_sql(
    t1_rev_restore.get("every_rev_or_ne"),
    true,
    "dual-predicate Case 5: Reverse TargetToSource Every OR dual (1,false)->(10,true) MUST restore true",
  )

  // --- Case 6: Symmetric JoinTableLink dual update (link.weight + peer.online) ---
  let n1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D4Node",
      Map([
        ("name", @driver.SqlValue::Text("N1")),
        ("online", @driver.SqlValue::Bool(true)),
      ]),
    )
  let n2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D4Node",
      Map([
        ("name", @driver.SqlValue::Text("N2")),
        ("online", @driver.SqlValue::Bool(true)),
      ]),
    )
  let n1_id = n1.id().unwrap()
  let n2_id = n2.id().unwrap()
  let nl1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation(
      "D4NodeLink",
      n1_id,
      n2_id,
      properties=Map([("weight", @driver.SqlValue::Int(10L))]),
    )
  let nl1_id = nl1.id().unwrap()

  let _ = controller.dispatch(
    "dual_sym_link_and_peer",
    @runtime.InteractionContext::new(
      payload=Map([
        ("link_id", @driver.SqlValue::Text(nl1_id)),
        ("peer_id", @driver.SqlValue::Text(n2_id)),
        ("weight", @driver.SqlValue::Int(1L)),
        ("online", @driver.SqlValue::Bool(false)),
      ]),
    ),
  )
  let n1_sym_drop = controller
    .find_one(
      "D4Node",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n1_id)),
    )
    .unwrap()
  assert_bool_sql(
    n1_sym_drop.get("any_sym_and"),
    false,
    "dual-predicate Case 6: Symmetric Any AND dual (10,true)->(1,false) MUST become false",
  )
  assert_bool_sql(
    n1_sym_drop.get("every_sym_or_ne"),
    false,
    "dual-predicate Case 6: Symmetric Every OR dual -> false",
  )

  let _ = controller.dispatch(
    "dual_sym_link_and_peer",
    @runtime.InteractionContext::new(
      payload=Map([
        ("link_id", @driver.SqlValue::Text(nl1_id)),
        ("peer_id", @driver.SqlValue::Text(n2_id)),
        ("weight", @driver.SqlValue::Int(10L)),
        ("online", @driver.SqlValue::Bool(true)),
      ]),
    ),
  )
  let n1_sym_restore = controller
    .find_one(
      "D4Node",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n1_id)),
    )
    .unwrap()
  assert_bool_sql(
    n1_sym_restore.get("any_sym_and"),
    true,
    "dual-predicate Case 6: Symmetric Any AND restore -> true",
  )
  assert_bool_sql(
    n1_sym_restore.get("every_sym_or_ne"),
    true,
    "dual-predicate Case 6: Symmetric Every OR dual (1,false)->(10,true) MUST restore true",
  )

  // --- Case 8: Fresh-DB full-recompute oracle reconciliation ---
  let raw = @storage.ERStorage::new(schema, fresh_driver.dialect())
  raw.setup(fresh_driver)
  let mut_sink : Array[@storage.RecordMutationEvent] = []
  for row in controller.find_records("D4Proj") {
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "D4Proj",
      Map([
        ("id", row.get("id").unwrap()),
        ("name", row.get("name").unwrap()),
        ("enabled", row.get("enabled").unwrap()),
      ]),
      mut_sink,
    )
  }
  let inactive_tag_ids : Array[String] = []
  for row in controller.find_records("D4Tag") {
    let tid = match row.get("id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let is_active = match row.get("active") {
      Some(@driver.SqlValue::Bool(b)) => b
      Some(@driver.SqlValue::Int(i)) => i != 0L
      _ => false
    }
    if !is_active {
      inactive_tag_ids.push(tid)
    }
    // Insert active=true first so FilteredEntity relation D4ActiveProjTag links can be replayed,
    // then flip inactive tags back to active=false before running oracle.setup().
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "D4Tag",
      Map([
        ("id", row.get("id").unwrap()),
        ("label", row.get("label").unwrap()),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
      mut_sink,
    )
  }
  for row in controller.find_records("D4RevProj") {
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "D4RevProj",
      Map([
        ("id", row.get("id").unwrap()),
        ("name", row.get("name").unwrap()),
        ("enabled", row.get("enabled").unwrap()),
      ]),
      mut_sink,
    )
  }
  for row in controller.find_records("D4RevTag") {
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "D4RevTag",
      Map([("id", row.get("id").unwrap()), ("label", row.get("label").unwrap())]),
      mut_sink,
    )
  }
  for row in controller.find_records("D4Node") {
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "D4Node",
      Map([
        ("id", row.get("id").unwrap()),
        ("name", row.get("name").unwrap()),
        ("online", row.get("online").unwrap()),
      ]),
      mut_sink,
    )
  }
  for row in controller.find_relations("D4ProjTag") {
    let sid = match row.get("source_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let tid = match row.get("target_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = raw.create_relation(
      @kernel.Cap::mint(),
      fresh_driver,
      "D4ProjTag",
      sid,
      tid,
      mut_sink,
      properties=Map([("score", row.get("score").unwrap())]),
    )
  }
  for row in controller.find_relations("D4RevProjTag") {
    let sid = match row.get("source_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let tid = match row.get("target_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = raw.create_relation(
      @kernel.Cap::mint(),
      fresh_driver,
      "D4RevProjTag",
      sid,
      tid,
      mut_sink,
      properties=Map([("score", row.get("score").unwrap())]),
    )
  }
  for row in controller.find_relations("D4ActiveProjTag") {
    let sid = match row.get("source_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let tid = match row.get("target_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = raw.create_relation(
      @kernel.Cap::mint(),
      fresh_driver,
      "D4ActiveProjTag",
      sid,
      tid,
      mut_sink,
      properties=Map([("score", row.get("score").unwrap())]),
    )
  }
  for tid in inactive_tag_ids {
    let _ = raw.update(
      @kernel.Cap::mint(),
      fresh_driver,
      "D4Tag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
      Map([("active", @driver.SqlValue::Bool(false))]),
      mut_sink,
    )
  }
  for row in controller.find_relations("D4NodeLink") {
    let sid = match row.get("source_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let tid = match row.get("target_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = raw.create_relation(
      @kernel.Cap::mint(),
      fresh_driver,
      "D4NodeLink",
      sid,
      tid,
      mut_sink,
      properties=Map([("weight", row.get("weight").unwrap())]),
    )
  }

  let oracle = @runtime.Controller::new(schema, fresh_driver)
  @computations.register_builtin_computations_on_controller(oracle)
  oracle.setup()

  for pid in [p1_id, p2_id] {
    let inc_p = controller
      .find_one(
        "D4Proj",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
      )
      .unwrap()
    let ora_p = oracle
      .find_one(
        "D4Proj",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
      )
      .unwrap()
    for
      f in [
        "cnt_and", "any_and", "every_or_vac", "every_or_ne", "every_and_vac", "every_and_ne",
        "any_active_high", "every_active_high_ne", "every_active_high_vac",
      ] {
      assert_eq(inc_p.get(f), ora_p.get(f))
    }
  }
  let inc_rt = controller
    .find_one(
      "D4RevTag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rt1_id)),
    )
    .unwrap()
  let ora_rt = oracle
    .find_one(
      "D4RevTag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rt1_id)),
    )
    .unwrap()
  for f in ["any_rev_and", "every_rev_or_ne"] {
    assert_eq(inc_rt.get(f), ora_rt.get(f))
  }
  for nid in [n1_id, n2_id] {
    let inc_n = controller
      .find_one(
        "D4Node",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(nid)),
      )
      .unwrap()
    let ora_n = oracle
      .find_one(
        "D4Node",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(nid)),
      )
      .unwrap()
    for f in ["any_sym_and", "every_sym_or_ne"] {
      assert_eq(inc_n.get(f), ora_n.get(f))
    }
  }
}

///|
async test "single-tx JoinTableLink + target dual update, FilteredEntity exit/re-entry, reverse/symmetric & rollback on SQLite" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let fresh : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c1_a4_d_c4_01_dual_update_scenario(drv, fresh)
  drv.close()
  fresh.close()
}

///|
async test "single-tx JoinTableLink + target dual update, FilteredEntity exit/re-entry, reverse/symmetric & rollback on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_a4_dc401_main", async fn(drv) {
    @driver.with_isolated_pg_db("q04_c1_a4_dc401_oracle", async fn(fresh) {
      run_c1_a4_d_c4_01_dual_update_scenario(drv, fresh)
    })
  })
}

///|
/// Builds the regression schema covering self-referencing `InlineFkHost`
/// (`D6Emp.manager -> D6Emp`, `ManyToOne`) across ALL 6 aggregation operators
/// (`Count`, `Summation`, `WeightedSummation`, `Average`, `Every(not_empty=false/true)`,
/// `Any`), plus unfiltered self-ref `InlineFkHost` (`match_exp = None`) and
/// `after_dispatch` rollback verification.
fn build_c1_a4_d_c6_01_self_inline_host_schema() -> @core.Schema raise Error {
  let mgr_active = @core.BoolExp::atom(
    "active",
    @core.MatchOp::eq(Json::boolean(true)),
  )
  let emp = @core.Entity::new("D6Emp", properties=[
    @core.Property::string("name", nullable=false),
    @core.Property::boolean("active", nullable=false),
    @core.Property::int("level", nullable=false),
    @core.Property::float("bonus", nullable=false),
    // Filtered self-referencing InlineFkHost across all 6 aggregation operators
    @core.Property::int(
      "mgr_cnt",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D6Emp",
          property_name: Some("manager"),
          match_exp: Some(mgr_active),
          attribute_query: ["active"],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::int(
      "mgr_sum",
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "D6Emp",
          property_name: Some("manager"),
          value_field: "level",
          match_exp: Some(mgr_active),
          attribute_query: ["active", "level"],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "mgr_wsum",
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "D6Emp",
          property_name: Some("manager"),
          weight_field: "level",
          value_field: "bonus",
          match_exp: Some(mgr_active),
          attribute_query: ["active", "level", "bonus"],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "mgr_avg",
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "D6Emp",
          property_name: Some("manager"),
          value_field: "bonus",
          match_exp: Some(mgr_active),
          attribute_query: ["active", "bonus"],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "mgr_any",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "D6Emp",
          property_name: Some("manager"),
          match_exp: Some(mgr_active),
          attribute_query: ["active"],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "mgr_every_vac",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "D6Emp",
          property_name: Some("manager"),
          match_exp: Some(mgr_active),
          attribute_query: ["active"],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
    @core.Property::boolean(
      "mgr_every_ne",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "D6Emp",
          property_name: Some("manager"),
          match_exp: Some(mgr_active),
          attribute_query: ["active"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    // Unfiltered self-referencing InlineFkHost (match_exp = None)
    @core.Property::int(
      "mgr_cnt_unfiltered",
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D6Emp",
          property_name: Some("manager"),
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "has_mgr_any",
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "D6Emp",
          property_name: Some("manager"),
          match_exp: None,
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])

  let mgr_rel = @core.Relation::new(
    name=Some("D6EmpManager"),
    source="D6Emp",
    source_property="manager",
    target="D6Emp",
    target_property="reports",
    cardinality=@core.Cardinality::ManyToOne,
  )

  let abort_interaction = @core.Interaction::new(
    name="d6_emp_update_and_abort",
    action=@core.Action::new("d6_emp_update_and_abort"),
  )

  @core.Schema::new(entities=[emp], relations=[mgr_rel], interactions=[
    abort_interaction,
  ])
}

///|
async fn run_c1_a4_d_c6_01_self_inline_host_scenario(
  driver : &@driver.DatabaseDriver,
  fresh_driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let schema = build_c1_a4_d_c6_01_self_inline_host_schema()
  let tracer = @computations.ExecutionTraceBook::new()
  let controller = @runtime.Controller::new(schema, driver)
  @computations.register_builtin_computations_on_controller(
    controller,
    tracer=Some(tracer),
  )

  controller.register_action("d6_emp_update_and_abort", async fn(wctx, ictx) {
    let target_id = match ictx.payload.get("id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.update_fact(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(target_id)),
      Map([("active", @driver.SqlValue::Bool(true))]),
    )
  })
  controller.register_after_dispatch("d6_emp_update_and_abort", _adctx => {
    raise @runtime.RuntimeError::ComputationFailed(
      computation="d6_emp_update_and_abort",
      message="intentional rollback for self-referencing inline FK verification",
    )
  })

  controller.setup()

  let tr_any = tracer.get("D6Emp.mgr_any").unwrap()
  let tr_ev_vac = tracer.get("D6Emp.mgr_every_vac").unwrap()
  let tr_ev_ne = tracer.get("D6Emp.mgr_every_ne").unwrap()

  let ceo = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D6Emp",
      Map([
        ("name", @driver.SqlValue::Text("CEO")),
        ("active", @driver.SqlValue::Bool(true)),
        ("level", @driver.SqlValue::Int(10L)),
        ("bonus", @driver.SqlValue::Float(100.0)),
      ]),
    )
  let ceo_id = ceo.id().unwrap()

  let boss = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D6Emp",
      Map([
        ("name", @driver.SqlValue::Text("Boss")),
        ("active", @driver.SqlValue::Bool(false)),
        ("level", @driver.SqlValue::Int(5L)),
        ("bonus", @driver.SqlValue::Float(50.0)),
      ]),
    )
  let boss_id = boss.id().unwrap()

  let emp1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D6Emp",
      Map([
        ("name", @driver.SqlValue::Text("Emp1")),
        ("active", @driver.SqlValue::Bool(false)),
        ("level", @driver.SqlValue::Int(2L)),
        ("bonus", @driver.SqlValue::Float(20.0)),
        ("manager", @driver.SqlValue::Text(boss_id)),
      ]),
    )
  let emp1_id = emp1.id().unwrap()

  // Initial check: emp1 -> boss(active=false)
  let e1_0 = controller
    .find_one(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(emp1_id)),
    )
    .unwrap()
  assert_eq(e1_0.get("mgr_cnt"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(e1_0.get("mgr_cnt_unfiltered"), Some(@driver.SqlValue::Int(1L)))
  assert_bool_sql(e1_0.get("has_mgr_any"), true, "emp1 init has_mgr_any")
  assert_bool_sql(e1_0.get("mgr_any"), false, "emp1 init mgr_any")
  assert_bool_sql(e1_0.get("mgr_every_vac"), false, "emp1 init mgr_every_vac")
  assert_bool_sql(e1_0.get("mgr_every_ne"), false, "emp1 init mgr_every_ne")

  // Rollback check on boss.active=true before real Case A
  let mut saw_abort = false
  try {
    let _ = controller.dispatch(
      "d6_emp_update_and_abort",
      @runtime.InteractionContext::new(
        payload=Map([("id", @driver.SqlValue::Text(boss_id))]),
      ),
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(..) => saw_abort = true
    _ => ()
  }
  assert_true(saw_abort)
  let e1_post_abort = controller
    .find_one(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(emp1_id)),
    )
    .unwrap()
  assert_bool_sql(
    e1_post_abort.get("mgr_any"),
    false,
    "emp1 post-abort mgr_any still false",
  )

  // --- Case A: boss.active: false -> true (without changing boss.manager!) ---
  tracer.reset_all()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(boss_id)),
      Map([("active", @driver.SqlValue::Bool(true))]),
    )
  let e1_a = controller
    .find_one(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(emp1_id)),
    )
    .unwrap()
  let b_a = controller
    .find_one(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(boss_id)),
    )
    .unwrap()
  assert_eq(e1_a.get("mgr_cnt"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(e1_a.get("mgr_sum"), Some(@driver.SqlValue::Int(5L)))
  assert_bool_sql(
    e1_a.get("mgr_any"),
    true,
    "self-ref Case A: emp1 mgr_any after boss.active=true",
  )
  assert_bool_sql(
    e1_a.get("mgr_every_vac"),
    true,
    "self-ref Case A: emp1 mgr_every_vac after boss.active=true",
  )
  assert_bool_sql(
    e1_a.get("mgr_every_ne"),
    true,
    "self-ref Case A: emp1 mgr_every_ne after boss.active=true",
  )
  // Boss itself has manager == null -> MUST NOT be corrupted by boss.active=true!
  assert_eq(b_a.get("mgr_cnt"), Some(@driver.SqlValue::Int(0L)))
  assert_bool_sql(b_a.get("mgr_any"), false, "Case A: boss own mgr_any false")
  assert_bool_sql(
    b_a.get("mgr_every_vac"),
    true,
    "Case A: boss own mgr_every_vac true",
  )
  assert_bool_sql(
    b_a.get("mgr_every_ne"),
    false,
    "Case A: boss own mgr_every_ne false",
  )
  // ExecutionTrace: Persisted dual counters keep Any and Every strictly O(1) Incremental (full=0)!
  assert_eq(tr_any.full_recompute_count(), 0)
  assert_true(tr_any.incremental_count() >= 1)
  assert_eq(tr_ev_vac.full_recompute_count(), 0)
  assert_true(tr_ev_vac.incremental_count() >= 1)
  assert_eq(tr_ev_ne.full_recompute_count(), 0)
  assert_true(tr_ev_ne.incremental_count() >= 1)

  // Case A reverse: boss.active: true -> false
  let ev_vac_full_before = tr_ev_vac.full_recompute_count()
  let ev_ne_full_before = tr_ev_ne.full_recompute_count()
  let any_full_before = tr_any.full_recompute_count()
  let any_inc_before = tr_any.incremental_count()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(boss_id)),
      Map([("active", @driver.SqlValue::Bool(false))]),
    )
  let e1_a2 = controller
    .find_one(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(emp1_id)),
    )
    .unwrap()
  assert_bool_sql(e1_a2.get("mgr_any"), false, "Case A rev: emp1 mgr_any false")
  assert_bool_sql(
    e1_a2.get("mgr_every_vac"),
    false,
    "Case A rev: emp1 mgr_every_vac false",
  )
  assert_bool_sql(
    e1_a2.get("mgr_every_ne"),
    false,
    "Case A rev: emp1 mgr_every_ne false",
  )
  // ExecutionTrace: Persisted dual counters keep Every and Any strictly O(1) Incremental (full unchanged)!
  assert_eq(tr_ev_vac.full_recompute_count(), ev_vac_full_before)
  assert_eq(tr_ev_ne.full_recompute_count(), ev_ne_full_before)
  assert_eq(tr_any.full_recompute_count(), any_full_before)
  assert_true(tr_any.incremental_count() > any_inc_before)

  // Unrelated field update on boss (name only) -> Skip!
  let any_skip_before = tr_any.skip_count()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(boss_id)),
      Map([("name", @driver.SqlValue::Text("BossV2"))]),
    )
  assert_true(tr_any.skip_count() > any_skip_before)

  // --- Case E: Unfiltered self-ref InlineFkHost: updating boss.manager=ceo MUST NOT corrupt emp1.mgr_cnt_unfiltered! ---
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(boss_id)),
      Map([("manager", @driver.SqlValue::Text(ceo_id))]),
    )
  let e1_e = controller
    .find_one(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(emp1_id)),
    )
    .unwrap()
  let b_e = controller
    .find_one(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(boss_id)),
    )
    .unwrap()
  assert_eq(
    e1_e.get("mgr_cnt_unfiltered"),
    Some(@driver.SqlValue::Int(1L)),
    msg="unfiltered self-ref count on emp1 must stay 1 when boss binds manager",
  )
  assert_eq(b_e.get("mgr_cnt_unfiltered"), Some(@driver.SqlValue::Int(1L)))
  assert_bool_sql(b_e.get("has_mgr_any"), true, "boss has_mgr_any true")
  assert_bool_sql(b_e.get("mgr_any"), true, "boss->ceo(active) mgr_any true")

  // --- Case B: jr.manager: null -> ceo (ceo.active=true, jr.active=false) ---
  let jr = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D6Emp",
      Map([
        ("name", @driver.SqlValue::Text("Jr")),
        ("active", @driver.SqlValue::Bool(false)),
        ("level", @driver.SqlValue::Int(1L)),
        ("bonus", @driver.SqlValue::Float(10.0)),
      ]),
    )
  let jr_id = jr.id().unwrap()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jr_id)),
      Map([("manager", @driver.SqlValue::Text(ceo_id))]),
    )
  let jr_b = controller
    .find_one(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jr_id)),
    )
    .unwrap()
  assert_eq(jr_b.get("mgr_cnt"), Some(@driver.SqlValue::Int(1L)))
  assert_bool_sql(
    jr_b.get("mgr_any"),
    true,
    "self-ref Case B: jr after manager=ceo(active) mgr_any",
  )
  assert_bool_sql(
    jr_b.get("mgr_every_vac"),
    true,
    "self-ref Case B: jr after manager=ceo(active) mgr_every_vac",
  )
  assert_bool_sql(
    jr_b.get("mgr_every_ne"),
    true,
    "self-ref Case B: jr after manager=ceo(active) mgr_every_ne",
  )

  // --- Case C: jr2.manager: null -> inact (inact.active=false, jr2.active=true) ---
  let inact = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D6Emp",
      Map([
        ("name", @driver.SqlValue::Text("Inact")),
        ("active", @driver.SqlValue::Bool(false)),
        ("level", @driver.SqlValue::Int(4L)),
        ("bonus", @driver.SqlValue::Float(40.0)),
      ]),
    )
  let inact_id = inact.id().unwrap()
  let jr2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D6Emp",
      Map([
        ("name", @driver.SqlValue::Text("Jr2")),
        ("active", @driver.SqlValue::Bool(true)),
        ("level", @driver.SqlValue::Int(1L)),
        ("bonus", @driver.SqlValue::Float(10.0)),
      ]),
    )
  let jr2_id = jr2.id().unwrap()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jr2_id)),
      Map([("manager", @driver.SqlValue::Text(inact_id))]),
    )
  let jr2_c = controller
    .find_one(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(jr2_id)),
    )
    .unwrap()
  assert_eq(jr2_c.get("mgr_cnt"), Some(@driver.SqlValue::Int(0L)))
  assert_bool_sql(
    jr2_c.get("mgr_every_vac"),
    false,
    "self-ref Case C: jr2 after manager=inact(inactive) mgr_every_vac",
  )
  assert_bool_sql(
    jr2_c.get("mgr_every_ne"),
    false,
    "self-ref Case C: jr2 after manager=inact(inactive) mgr_every_ne",
  )
  assert_bool_sql(
    jr2_c.get("mgr_any"),
    false,
    "self-ref Case C: jr2 after manager=inact(inactive) mgr_any",
  )

  // --- Case D: Self-loop solo.manager = solo + active flips + unbind + simultaneous bind+activate ---
  let solo = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D6Emp",
      Map([
        ("name", @driver.SqlValue::Text("Solo")),
        ("active", @driver.SqlValue::Bool(false)),
        ("level", @driver.SqlValue::Int(7L)),
        ("bonus", @driver.SqlValue::Float(70.0)),
      ]),
    )
  let solo_id = solo.id().unwrap()

  // D1: Bind self-loop while inactive
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(solo_id)),
      Map([("manager", @driver.SqlValue::Text(solo_id))]),
    )
  let s_d1 = controller
    .find_one(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(solo_id)),
    )
    .unwrap()
  assert_bool_sql(
    s_d1.get("mgr_every_vac"),
    false,
    "self-ref Case D1: solo self-loop inactive mgr_every_vac",
  )
  assert_bool_sql(s_d1.get("mgr_every_ne"), false, "Case D1 mgr_every_ne")
  assert_bool_sql(s_d1.get("mgr_any"), false, "Case D1 mgr_any")

  // D2: Flip solo.active: false -> true
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(solo_id)),
      Map([("active", @driver.SqlValue::Bool(true))]),
    )
  let s_d2 = controller
    .find_one(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(solo_id)),
    )
    .unwrap()
  assert_bool_sql(
    s_d2.get("mgr_any"),
    true,
    "self-ref Case D2: solo self-loop active=true mgr_any",
  )
  assert_bool_sql(
    s_d2.get("mgr_every_vac"),
    true,
    "self-ref Case D2: solo self-loop active=true mgr_every_vac",
  )
  assert_bool_sql(
    s_d2.get("mgr_every_ne"),
    true,
    "self-ref Case D2: solo self-loop active=true mgr_every_ne",
  )

  // D3: Flip solo.active: true -> false
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(solo_id)),
      Map([("active", @driver.SqlValue::Bool(false))]),
    )
  let s_d3 = controller
    .find_one(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(solo_id)),
    )
    .unwrap()
  assert_bool_sql(
    s_d3.get("mgr_every_vac"),
    false,
    "self-ref Case D3: solo self-loop active=false mgr_every_vac",
  )
  assert_bool_sql(s_d3.get("mgr_every_ne"), false, "Case D3 mgr_every_ne")
  assert_bool_sql(s_d3.get("mgr_any"), false, "Case D3 mgr_any")

  // D4: Unbind solo.manager = Null -> empty collection (vac=true, ne=false, any=false)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(solo_id)),
      Map([("manager", @driver.SqlValue::Null)]),
    )
  let s_d4 = controller
    .find_one(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(solo_id)),
    )
    .unwrap()
  assert_bool_sql(s_d4.get("mgr_every_vac"), true, "Case D4 unbind vac=true")
  assert_bool_sql(s_d4.get("mgr_every_ne"), false, "Case D4 unbind ne=false")
  assert_bool_sql(s_d4.get("mgr_any"), false, "Case D4 unbind any=false")
  assert_eq(s_d4.get("mgr_cnt_unfiltered"), Some(@driver.SqlValue::Int(0L)))

  // D5: Simultaneous manager=solo AND active=true in a single update_fact
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(solo_id)),
      Map([
        ("manager", @driver.SqlValue::Text(solo_id)),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    )
  let s_d5 = controller
    .find_one(
      "D6Emp",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(solo_id)),
    )
    .unwrap()
  assert_bool_sql(s_d5.get("mgr_any"), true, "Case D5 combined bind+active any")
  assert_bool_sql(
    s_d5.get("mgr_every_vac"),
    true,
    "Case D5 combined bind+active vac",
  )
  assert_bool_sql(
    s_d5.get("mgr_every_ne"),
    true,
    "Case D5 combined bind+active ne",
  )
  assert_eq(s_d5.get("mgr_cnt"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(s_d5.get("mgr_sum"), Some(@driver.SqlValue::Int(7L)))

  // --- Fresh-DB full-recompute oracle reconciliation across EVERY D6Emp ---
  let raw = @storage.ERStorage::new(schema, fresh_driver.dialect())
  raw.setup(fresh_driver)
  let mut_sink : Array[@storage.RecordMutationEvent] = []
  let rows = controller.find_records("D6Emp")
  // Insert all rows first without self-FK, then update self-FKs cleanly
  for row in rows {
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "D6Emp",
      Map([
        ("id", row.get("id").unwrap()),
        ("name", row.get("name").unwrap()),
        ("active", row.get("active").unwrap()),
        ("level", row.get("level").unwrap()),
        ("bonus", row.get("bonus").unwrap()),
      ]),
      mut_sink,
    )
  }
  for row in rows {
    match row.get("manager") {
      Some(@driver.SqlValue::Text(mid)) => {
        let rid = match row.get("id") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        let _ = raw.update(
          @kernel.Cap::mint(),
          fresh_driver,
          "D6Emp",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(rid)),
          Map([("manager", @driver.SqlValue::Text(mid))]),
          mut_sink,
        )
      }
      _ => ()
    }
  }
  let oracle = @runtime.Controller::new(schema, fresh_driver)
  @computations.register_builtin_computations_on_controller(oracle)
  oracle.setup()

  for eid in [ceo_id, boss_id, emp1_id, jr_id, inact_id, jr2_id, solo_id] {
    let inc_e = controller
      .find_one(
        "D6Emp",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(eid)),
      )
      .unwrap()
    let ora_e = oracle
      .find_one(
        "D6Emp",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(eid)),
      )
      .unwrap()
    for
      f in [
        "mgr_cnt", "mgr_sum", "mgr_wsum", "mgr_avg", "mgr_any", "mgr_every_vac",
        "mgr_every_ne", "mgr_cnt_unfiltered", "has_mgr_any",
      ] {
      assert_eq(inc_e.get(f), ora_e.get(f))
    }
  }
}

///|
/// Regression test: SQL 3VL semantics of `MatchOp::In([10, Null])`,
/// `Not(MatchOp::In([10, Null]))`, and `MatchOp::NotIn([10, Null])` across ALL 6
/// aggregation operators (`Count`, `Summation`, `WeightedSummation`, `Average`,
/// `Every(not_empty=false/true)`, `Any`), reconciling incremental results against
/// a fresh-DB SQL full-recompute oracle on SQLite and PostgreSQL.
async fn run_c1_a4_d_c6_02_in_null_3vl_scenario(
  driver : &@driver.DatabaseDriver,
  fresh_driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let in_10_null = @core.BoolExp::atom(
    "score",
    @core.MatchOp::in_([Json::number(10.0), Json::null()]),
  )
  let not_in_10_null = @core.BoolExp::Not(in_10_null)
  let op_not_in_10_null = @core.BoolExp::atom(
    "score",
    @core.MatchOp::not_in([Json::number(10.0), Json::null()]),
  )
  let in_10_only = @core.BoolExp::atom(
    "score",
    @core.MatchOp::in_([Json::number(10.0)]),
  )
  let not_in_10_only = @core.BoolExp::Not(in_10_only)

  let item = @core.Entity::new("D6InItem", properties=[
    @core.Property::int("score", nullable=true),
    @core.Property::float("amount", nullable=false),
    @core.Property::float("weight", nullable=false),
  ])

  let dictionaries = [
    @core.RealDictionary::new(
      "cnt_in_null",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D6InItem",
          property_name: None,
          match_exp: Some(in_10_null),
          attribute_query: ["score"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "cnt_not_in_null",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D6InItem",
          property_name: None,
          match_exp: Some(not_in_10_null),
          attribute_query: ["score"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "cnt_op_not_in_null",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D6InItem",
          property_name: None,
          match_exp: Some(op_not_in_10_null),
          attribute_query: ["score"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "cnt_not_in_10_only",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D6InItem",
          property_name: None,
          match_exp: Some(not_in_10_only),
          attribute_query: ["score"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "sum_in_null",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "D6InItem",
          property_name: None,
          value_field: "amount",
          match_exp: Some(in_10_null),
          attribute_query: ["score", "amount"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "sum_not_in_null",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "D6InItem",
          property_name: None,
          value_field: "amount",
          match_exp: Some(not_in_10_null),
          attribute_query: ["score", "amount"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "wsum_in_null",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "D6InItem",
          property_name: None,
          weight_field: "weight",
          value_field: "amount",
          match_exp: Some(in_10_null),
          attribute_query: ["score", "weight", "amount"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "avg_in_null",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "D6InItem",
          property_name: None,
          value_field: "amount",
          match_exp: Some(in_10_null),
          attribute_query: ["score", "amount"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "any_in_null",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "D6InItem",
          property_name: None,
          match_exp: Some(in_10_null),
          attribute_query: ["score"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "any_not_in_null",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "D6InItem",
          property_name: None,
          match_exp: Some(not_in_10_null),
          attribute_query: ["score"],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "every_in_null_vac",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "D6InItem",
          property_name: None,
          match_exp: Some(in_10_null),
          attribute_query: ["score"],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "every_not_in_null_ne",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "D6InItem",
          property_name: None,
          match_exp: Some(not_in_10_null),
          attribute_query: ["score"],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
  ]

  let schema = @core.Schema::new(entities=[item], dictionaries~)
  let controller = @runtime.Controller::new(schema, driver)
  @computations.register_builtin_computations_on_controller(controller)
  controller.setup()

  // Step 1: Insert score = NULL -> NULL IN (10, NULL) is UNKNOWN, NOT(UNKNOWN) is UNKNOWN!
  let r_null = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D6InItem",
      Map([
        ("score", @driver.SqlValue::Null),
        ("amount", @driver.SqlValue::Float(100.0)),
        ("weight", @driver.SqlValue::Float(2.0)),
      ]),
    )
  let r_null_id = r_null.id().unwrap()
  assert_eq(
    controller.get_global_value("cnt_in_null"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("cnt_not_in_null"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("cnt_op_not_in_null"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("cnt_not_in_10_only"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_bool_sql(
    controller.get_global_value("any_in_null"),
    false,
    "3VL IN: NULL IN (10, NULL) must be UNKNOWN (false)",
  )
  assert_bool_sql(
    controller.get_global_value("any_not_in_null"),
    false,
    "3VL IN: NOT(NULL IN (10, NULL)) must be UNKNOWN (false)",
  )
  assert_bool_sql(
    controller.get_global_value("every_in_null_vac"),
    false,
    "3VL IN: Every with NULL row -> false",
  )

  // Step 2: Insert score = 20 -> 20 IN (10, NULL) is UNKNOWN, NOT(20 IN (10, NULL)) is UNKNOWN!
  // Meanwhile 20 NOT IN (10) (without NULL in list) IS TRUE!
  let r_20 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D6InItem",
      Map([
        ("score", @driver.SqlValue::Int(20L)),
        ("amount", @driver.SqlValue::Float(50.0)),
        ("weight", @driver.SqlValue::Float(3.0)),
      ]),
    )
  let r_20_id = r_20.id().unwrap()
  assert_eq(
    controller.get_global_value("cnt_in_null"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("cnt_not_in_null"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("cnt_op_not_in_null"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("cnt_not_in_10_only"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller.get_global_value("sum_not_in_null"),
    Some(@driver.SqlValue::Float(0.0)),
  )
  assert_bool_sql(
    controller.get_global_value("any_not_in_null"),
    false,
    "3VL IN: NOT(20 IN (10, NULL)) must be UNKNOWN (false)",
  )
  assert_bool_sql(
    controller.get_global_value("every_not_in_null_ne"),
    false,
    "3VL IN: Every NOT(In([10, Null])) false",
  )

  // Step 3: Insert score = 10 -> 10 IN (10, NULL) IS TRUE!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D6InItem",
      Map([
        ("score", @driver.SqlValue::Int(10L)),
        ("amount", @driver.SqlValue::Float(30.0)),
        ("weight", @driver.SqlValue::Float(4.0)),
      ]),
    )
  assert_eq(
    controller.get_global_value("cnt_in_null"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller.get_global_value("cnt_not_in_null"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("sum_in_null"),
    Some(@driver.SqlValue::Float(30.0)),
  )
  assert_eq(
    controller.get_global_value("wsum_in_null"),
    Some(@driver.SqlValue::Float(120.0)),
  )
  assert_eq(
    controller.get_global_value("avg_in_null"),
    Some(@driver.SqlValue::Float(30.0)),
  )
  assert_bool_sql(
    controller.get_global_value("any_in_null"),
    true,
    "3VL IN: 10 IN (10, NULL) is TRUE -> Any true",
  )
  assert_bool_sql(
    controller.get_global_value("every_in_null_vac"),
    false,
    "3VL IN: NULL & 20 rows keep Every false",
  )

  // Step 4: Update score=20 -> 10 and delete score=NULL -> Every(in_10_null) MUST restore true!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D6InItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r_20_id)),
      Map([("score", @driver.SqlValue::Int(10L))]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "D6InItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(r_null_id)),
    )
  assert_eq(
    controller.get_global_value("cnt_in_null"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    controller.get_global_value("sum_in_null"),
    Some(@driver.SqlValue::Float(80.0)),
  )
  assert_eq(
    controller.get_global_value("avg_in_null"),
    Some(@driver.SqlValue::Float(40.0)),
  )
  assert_bool_sql(
    controller.get_global_value("every_in_null_vac"),
    true,
    "3VL IN: after updating 20->10 and deleting NULL, Every restores true",
  )

  // Re-insert NULL & 20 so the final DB snapshot exercises ALL 3 values (Null, 10, 20) in oracle parity!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D6InItem",
      Map([
        ("score", @driver.SqlValue::Null),
        ("amount", @driver.SqlValue::Float(100.0)),
        ("weight", @driver.SqlValue::Float(2.0)),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D6InItem",
      Map([
        ("score", @driver.SqlValue::Int(20L)),
        ("amount", @driver.SqlValue::Float(50.0)),
        ("weight", @driver.SqlValue::Float(3.0)),
      ]),
    )

  // --- Fresh-DB SQL full-recompute oracle parity across ALL 12 globals ---
  let raw = @storage.ERStorage::new(schema, fresh_driver.dialect())
  raw.setup(fresh_driver)
  let mut_sink : Array[@storage.RecordMutationEvent] = []
  for row in controller.find_records("D6InItem") {
    let f : Map[String, @driver.SqlValue] = Map([
      ("id", row.get("id").unwrap()),
      ("amount", row.get("amount").unwrap()),
      ("weight", row.get("weight").unwrap()),
    ])
    match row.get("score") {
      Some(v) => f.set("score", v)
      None => ()
    }
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "D6InItem",
      f,
      mut_sink,
    )
  }
  let oracle = @runtime.Controller::new(schema, fresh_driver)
  @computations.register_builtin_computations_on_controller(oracle)
  oracle.setup()

  for
    gkey in [
      "cnt_in_null", "cnt_not_in_null", "cnt_op_not_in_null", "cnt_not_in_10_only",
      "sum_in_null", "sum_not_in_null", "wsum_in_null", "avg_in_null", "any_in_null",
      "any_not_in_null", "every_in_null_vac", "every_not_in_null_ne",
    ] {
    assert_eq(controller.get_global_value(gkey), oracle.get_global_value(gkey))
  }
}

///|
async test "self-referencing InlineFkHost Every/Any/Numeric (Cases A-E, self-loop, rollback, ExecutionTrace & oracle) on SQLite" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let fresh : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c1_a4_d_c6_01_self_inline_host_scenario(drv, fresh)
  drv.close()
  fresh.close()
}

///|
async test "self-referencing InlineFkHost Every/Any/Numeric (Cases A-E, self-loop, rollback, ExecutionTrace & oracle) on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_a4_dc601_main", async fn(drv) {
    @driver.with_isolated_pg_db("q04_c1_a4_dc601_oracle", async fn(fresh) {
      run_c1_a4_d_c6_01_self_inline_host_scenario(drv, fresh)
    })
  })
}

///|
async test "MatchOp::In & Not(In) with Null SQL 3VL parity across all 6 aggregation operators on SQLite" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let fresh : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c1_a4_d_c6_02_in_null_3vl_scenario(drv, fresh)
  drv.close()
  fresh.close()
}

///|
/// Regression test: single authoritative `@storage.bool_exp_to_match_exp`
/// compilation across ALL 6 aggregation operators (`Count`, `Summation`,
/// `WeightedSummation`, `Average`, `Every(not_empty=false/true)`, `Any`) and ALL 4
/// bindings (`Unbound`, `InlineFkChild`, `InlineFkHost`, `JoinTableLink`) on nested
/// relation paths and mixed nested+local `And`/`Or`/`Not` predicates using `NotIn`
/// (including `[]` and `[..., Null]` 3VL), `Contains` (with `%`/`_`/`\` literal escape
/// and case-sensitivity), `StartsWith`, `EndsWith`, plus `Gt/Gte/Lt/Lte(Null)` safety
/// without `InvalidQuery`, reconciled against authoritative `ERStorage::find` SQL and
/// a fresh-DB full-recompute oracle on SQLite & PostgreSQL.
async fn run_c1_a4_d_c7_01_nested_match_ops_scenario(
  driver : &@driver.DatabaseDriver,
  fresh_driver : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let e_nested_not_in = @core.BoolExp::atom(
    "vendor.tier",
    @core.MatchOp::not_in([Json::string("blocked")]),
  )
  let e_nested_not_in_empty = @core.BoolExp::atom(
    "vendor.tier",
    @core.MatchOp::NotIn([]),
  )
  let e_nested_not_in_null = @core.BoolExp::atom(
    "vendor.tier",
    @core.MatchOp::not_in([Json::string("blocked"), Json::null()]),
  )
  let e_nested_contains = @core.BoolExp::atom(
    "vendor.name",
    @core.MatchOp::Contains("vip_100%\\"),
  )
  let e_nested_starts_with = @core.BoolExp::atom(
    "vendor.name",
    @core.MatchOp::StartsWith("eu_"),
  )
  let e_nested_ends_with = @core.BoolExp::atom(
    "vendor.name",
    @core.MatchOp::EndsWith("_hq"),
  )
  let e_mixed_and = @core.BoolExp::And(
    @core.BoolExp::atom("vendor.tier", @core.MatchOp::eq(Json::string("gold"))),
    @core.BoolExp::atom("note", @core.MatchOp::Contains("urgent")),
  )
  let e_mixed_or_not = @core.BoolExp::Or(
    @core.BoolExp::Not(
      @core.BoolExp::atom(
        "vendor.tier",
        @core.MatchOp::not_in([Json::string("blocked")]),
      ),
    ),
    @core.BoolExp::atom("note", @core.MatchOp::EndsWith("!ok")),
  )
  let e_nested_contains_vip = @core.BoolExp::atom(
    "vendor.name",
    @core.MatchOp::Contains("vip"),
  )
  let e_cust_mixed = @core.BoolExp::And(
    @core.BoolExp::atom(
      "vendor.tier",
      @core.MatchOp::not_in([Json::string("blocked")]),
    ),
    @core.BoolExp::atom("note", @core.MatchOp::Contains("urgent")),
  )
  let e_gt_gte_null = @core.BoolExp::And(
    @core.BoolExp::atom("score", @core.MatchOp::gt(Json::null())),
    @core.BoolExp::atom("score", @core.MatchOp::gte(Json::null())),
  )
  let e_lt_lte_null = @core.BoolExp::Or(
    @core.BoolExp::atom("score", @core.MatchOp::lt(Json::null())),
    @core.BoolExp::atom("score", @core.MatchOp::lte(Json::null())),
  )
  let e_o2m_contains = @core.BoolExp::atom(
    "orders.note",
    @core.MatchOp::Contains("urgent"),
  )
  let e_m2m_2hop_ew = @core.BoolExp::atom(
    "tags.vendor.name",
    @core.MatchOp::EndsWith("_hq"),
  )

  let org = @core.Entity::new("D7Org", properties=[
    @core.Property::string("tier", nullable=true),
    @core.Property::string("label", nullable=true),
  ])
  let account = @core.Entity::new("D7Account", properties=[
    @core.Property::string("name", nullable=true),
    @core.Property::float("credit", nullable=false),
  ])
  let vendor = @core.Entity::new("D7Vendor", properties=[
    @core.Property::string("name", nullable=true),
    @core.Property::string("tier", nullable=true),
  ])
  let customer = @core.Entity::new("D7Customer", properties=[
    @core.Property::string("name", nullable=true),
    // InlineFkChild aggregates on D7Customer.orders (all 6 operators)
    @core.Property::int(
      "c_cnt_mixed",
      nullable=false,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D7Order",
          property_name: Some("orders"),
          match_exp: Some(e_cust_mixed),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "c_sum_sw",
      nullable=false,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "D7Order",
          property_name: Some("orders"),
          value_field: "amount",
          match_exp: Some(e_nested_starts_with),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "c_wsum_ew",
      nullable=false,
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "D7Order",
          property_name: Some("orders"),
          weight_field: "weight",
          value_field: "amount",
          match_exp: Some(e_nested_ends_with),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "c_avg_contains",
      nullable=false,
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "D7Order",
          property_name: Some("orders"),
          value_field: "amount",
          match_exp: Some(e_nested_contains),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "c_any_not_in_null",
      nullable=false,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "D7Order",
          property_name: Some("orders"),
          match_exp: Some(e_nested_not_in_null),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "c_every_ne_not_in",
      nullable=false,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "D7Order",
          property_name: Some("orders"),
          match_exp: Some(e_nested_not_in),
          attribute_query: [],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
  ])
  let order = @core.Entity::new("D7Order", properties=[
    @core.Property::float("amount", nullable=false),
    @core.Property::float("weight", nullable=false),
    @core.Property::string("note", nullable=true),
    @core.Property::int("score", nullable=true),
    // InlineFkHost aggregates on D7Order.account -> D7Account -> D7Org
    @core.Property::int(
      "h_cnt_org_contains",
      nullable=false,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D7Account",
          property_name: Some("account"),
          match_exp: Some(
            @core.BoolExp::atom(
              "org.label",
              @core.MatchOp::Contains("vip_100%\\"),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "h_any_org_not_in",
      nullable=false,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "D7Account",
          property_name: Some("account"),
          match_exp: Some(
            @core.BoolExp::atom(
              "org.tier",
              @core.MatchOp::not_in([Json::string("banned")]),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "h_every_ne_org_sw",
      nullable=false,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "D7Account",
          property_name: Some("account"),
          match_exp: Some(
            @core.BoolExp::atom("org.label", @core.MatchOp::StartsWith("HQ_")),
          ),
          attribute_query: [],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.Property::float(
      "h_sum_org_ew_mixed",
      nullable=false,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "D7Account",
          property_name: Some("account"),
          value_field: "credit",
          match_exp: Some(
            @core.BoolExp::And(
              @core.BoolExp::atom("org.label", @core.MatchOp::EndsWith("_pro")),
              @core.BoolExp::atom(
                "name",
                @core.MatchOp::not_in([Json::string("blocked_cust")]),
              ),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])
  let tag = @core.Entity::new("D7Tag", properties=[
    @core.Property::string("label", nullable=true),
    @core.Property::float("amount", nullable=false),
    @core.Property::float("weight", nullable=false),
  ])
  let project = @core.Entity::new("D7Project", properties=[
    @core.Property::string("title", nullable=false),
    // JoinTableLink aggregates on D7Project.tags -> D7Tag -> D7Vendor (all 6 operators + Not 3VL)
    @core.Property::int(
      "p_cnt_nested_not_in",
      nullable=false,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D7ProjTag",
          property_name: Some("tags"),
          match_exp: Some(
            @core.BoolExp::atom(
              "target.vendor.tier",
              @core.MatchOp::not_in([Json::string("blocked")]),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "p_sum_mixed_contains",
      nullable=false,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "D7ProjTag",
          property_name: Some("tags"),
          value_field: "target.amount",
          match_exp: Some(
            @core.BoolExp::And(
              @core.BoolExp::atom(
                "target.vendor.name",
                @core.MatchOp::Contains("vip_100%\\"),
              ),
              @core.BoolExp::atom(
                "target.label",
                @core.MatchOp::StartsWith("core_"),
              ),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "p_wsum_nested_ew",
      nullable=false,
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "D7ProjTag",
          property_name: Some("tags"),
          weight_field: "target.weight",
          value_field: "target.amount",
          match_exp: Some(
            @core.BoolExp::atom(
              "target.vendor.name",
              @core.MatchOp::EndsWith("_hq"),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::float(
      "p_avg_not_in_empty",
      nullable=false,
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "D7ProjTag",
          property_name: Some("tags"),
          value_field: "target.amount",
          match_exp: Some(
            @core.BoolExp::atom("target.vendor.tier", @core.MatchOp::NotIn([])),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "p_any_not_in_null",
      nullable=false,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "D7ProjTag",
          property_name: Some("tags"),
          match_exp: Some(
            @core.BoolExp::atom(
              "target.vendor.tier",
              @core.MatchOp::not_in([Json::string("blocked"), Json::null()]),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.Property::boolean(
      "p_every_ne_not_eq",
      nullable=false,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "D7ProjTag",
          property_name: Some("tags"),
          match_exp: Some(
            @core.BoolExp::Not(
              @core.BoolExp::atom(
                "target.vendor.tier",
                @core.MatchOp::eq(Json::string("blocked")),
              ),
            ),
          ),
          attribute_query: [],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.Property::int(
      "p_cnt_not_in_null_3vl",
      nullable=false,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D7ProjTag",
          property_name: Some("tags"),
          match_exp: Some(
            @core.BoolExp::Not(
              @core.BoolExp::atom(
                "target.vendor.tier",
                @core.MatchOp::in_([Json::string("blocked"), Json::null()]),
              ),
            ),
          ),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ])

  let rel_acc_org = @core.Relation::new(
    name=Some("D7AccOrg"),
    source="D7Account",
    source_property="org",
    target="D7Org",
    target_property="accounts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_ord_acc = @core.Relation::new(
    name=Some("D7OrderAcc"),
    source="D7Order",
    source_property="account",
    target="D7Account",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_ord_cust = @core.Relation::new(
    name=Some("D7OrderCust"),
    source="D7Order",
    source_property="customer",
    target="D7Customer",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_ord_vendor = @core.Relation::new(
    name=Some("D7OrderVendor"),
    source="D7Order",
    source_property="vendor",
    target="D7Vendor",
    target_property="orders",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_tag_vendor = @core.Relation::new(
    name=Some("D7TagVendor"),
    source="D7Tag",
    source_property="vendor",
    target="D7Vendor",
    target_property="tags",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_proj_tag = @core.Relation::new(
    name=Some("D7ProjTag"),
    source="D7Project",
    source_property="tags",
    target="D7Tag",
    target_property="projects",
    cardinality=@core.Cardinality::ManyToMany,
  )

  let dictionaries = [
    @core.RealDictionary::new(
      "g_cnt_nested_not_in",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D7Order",
          property_name: None,
          match_exp: Some(e_nested_not_in),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_cnt_nested_not_in_empty",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D7Order",
          property_name: None,
          match_exp: Some(e_nested_not_in_empty),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_cnt_nested_not_in_null",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D7Order",
          property_name: None,
          match_exp: Some(e_nested_not_in_null),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_sum_nested_contains",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "D7Order",
          property_name: None,
          value_field: "amount",
          match_exp: Some(e_nested_contains),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_wsum_nested_sw",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::WeightedSummation({
          record_name: "D7Order",
          property_name: None,
          weight_field: "weight",
          value_field: "amount",
          match_exp: Some(e_nested_starts_with),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_avg_nested_ew",
      @core.ScalarType::Float,
      computation=Some(
        @core.ComputationSpec::Average({
          record_name: "D7Order",
          property_name: None,
          value_field: "amount",
          match_exp: Some(e_nested_ends_with),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_any_mixed_and",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Any({
          record_name: "D7Order",
          property_name: None,
          match_exp: Some(e_mixed_and),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_every_vac_mixed_or_not",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "D7Order",
          property_name: None,
          match_exp: Some(e_mixed_or_not),
          attribute_query: [],
          callback_name: None,
          not_empty: false,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_every_ne_contains_vip",
      @core.ScalarType::Boolean,
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "D7Order",
          property_name: None,
          match_exp: Some(e_nested_contains_vip),
          attribute_query: [],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_cnt_gt_gte_null_safe",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D7Order",
          property_name: None,
          match_exp: Some(e_gt_gte_null),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_cnt_lt_lte_null_safe",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D7Order",
          property_name: None,
          match_exp: Some(e_lt_lte_null),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_cnt_o2m_orders_contains",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D7Customer",
          property_name: None,
          match_exp: Some(e_o2m_contains),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
    @core.RealDictionary::new(
      "g_cnt_m2m_2hop_tags_vendor_ew",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count({
          record_name: "D7Project",
          property_name: None,
          match_exp: Some(e_m2m_2hop_ew),
          attribute_query: [],
          callback_name: None,
        }),
      ),
    ),
  ]

  let schema = @core.Schema::new(
    entities=[org, account, vendor, customer, order, tag, project],
    relations=[
      rel_acc_org, rel_ord_acc, rel_ord_cust, rel_ord_vendor, rel_tag_vendor, rel_proj_tag,
    ],
    dictionaries~,
  )

  let controller = @runtime.Controller::new(schema, driver)
  @computations.register_builtin_computations_on_controller(controller)
  controller.setup()

  // --- Seed entities covering %, _, \ literal escape, case sensitivity, Null tier/FK ---
  let org_vip = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D7Org",
      Map([
        ("tier", @driver.SqlValue::Text("gold")),
        ("label", @driver.SqlValue::Text("HQ_vip_100%\\_pro")),
      ]),
    )
    .id()
    .unwrap()
  let org_ban = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D7Org",
      Map([
        ("tier", @driver.SqlValue::Text("banned")),
        ("label", @driver.SqlValue::Text("hq_VIPX100ZZ_std")),
      ]),
    )
    .id()
    .unwrap()

  // v_match matches: NotIn(["blocked"]), Contains("vip_100%\\"), StartsWith("eu_"), EndsWith("_hq")
  let v_match = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D7Vendor",
      Map([
        ("name", @driver.SqlValue::Text("eu_vip_100%\\_hq")),
        ("tier", @driver.SqlValue::Text("gold")),
      ]),
    )
    .id()
    .unwrap()
  // v_upper fails case-sensitive Contains("vip_100%\\"), StartsWith("eu_"), EndsWith("_hq")
  let v_upper = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D7Vendor",
      Map([
        ("name", @driver.SqlValue::Text("EU_VIP_100%\\_HQ")),
        ("tier", @driver.SqlValue::Text("silver")),
      ]),
    )
    .id()
    .unwrap()
  // v_wild probes LIKE wildcard escaping: '_' and '%' must NOT match 'X' or 'ZZ'
  let v_wild = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D7Vendor",
      Map([
        ("name", @driver.SqlValue::Text("eu_vipX100ZZ_std")),
        ("tier", @driver.SqlValue::Text("blocked")),
      ]),
    )
    .id()
    .unwrap()
  // v_null has NULL tier & NULL name (3VL Unknown)
  let v_null = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D7Vendor",
      Map([("name", @driver.SqlValue::Null), ("tier", @driver.SqlValue::Null)]),
    )
    .id()
    .unwrap()

  let a1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D7Account",
      Map([
        ("name", @driver.SqlValue::Text("acme")),
        ("credit", @driver.SqlValue::Float(40.0)),
        ("org", @driver.SqlValue::Text(org_vip)),
      ]),
    )
    .id()
    .unwrap()
  let a2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D7Account",
      Map([
        ("name", @driver.SqlValue::Text("blocked_cust")),
        ("credit", @driver.SqlValue::Float(90.0)),
        ("org", @driver.SqlValue::Text(org_ban)),
      ]),
    )
    .id()
    .unwrap()
  let c1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("D7Customer", Map([("name", @driver.SqlValue::Text("acme"))]))
    .id()
    .unwrap()
  let c2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D7Customer",
      Map([("name", @driver.SqlValue::Text("blocked_cust"))]),
    )
    .id()
    .unwrap()

  let o1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D7Order",
      Map([
        ("amount", @driver.SqlValue::Float(10.0)),
        ("weight", @driver.SqlValue::Float(2.0)),
        ("note", @driver.SqlValue::Text("urgent_ship!ok")),
        ("score", @driver.SqlValue::Int(5L)),
        ("account", @driver.SqlValue::Text(a1)),
        ("customer", @driver.SqlValue::Text(c1)),
        ("vendor", @driver.SqlValue::Text(v_match)),
      ]),
    )
    .id()
    .unwrap()
  let o2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D7Order",
      Map([
        ("amount", @driver.SqlValue::Float(30.0)),
        ("weight", @driver.SqlValue::Float(3.0)),
        ("note", @driver.SqlValue::Text("urgent_upper")),
        ("score", @driver.SqlValue::Int(10L)),
        ("account", @driver.SqlValue::Text(a1)),
        ("customer", @driver.SqlValue::Text(c1)),
        ("vendor", @driver.SqlValue::Text(v_upper)),
      ]),
    )
    .id()
    .unwrap()
  let o3 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D7Order",
      Map([
        ("amount", @driver.SqlValue::Float(50.0)),
        ("weight", @driver.SqlValue::Float(4.0)),
        ("note", @driver.SqlValue::Text("urgent_blocked")),
        ("score", @driver.SqlValue::Null),
        ("account", @driver.SqlValue::Text(a2)),
        ("customer", @driver.SqlValue::Text(c2)),
        ("vendor", @driver.SqlValue::Text(v_wild)),
      ]),
    )
    .id()
    .unwrap()
  let o4 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D7Order",
      Map([
        ("amount", @driver.SqlValue::Float(70.0)),
        ("weight", @driver.SqlValue::Float(5.0)),
        ("note", @driver.SqlValue::Text("no_vendor!ok")),
        ("score", @driver.SqlValue::Int(15L)),
        ("account", @driver.SqlValue::Text(a2)),
        ("customer", @driver.SqlValue::Text(c2)),
        ("vendor", @driver.SqlValue::Null),
      ]),
    )
    .id()
    .unwrap()

  // Projects & Tags (JoinTableLink)
  let t1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D7Tag",
      Map([
        ("label", @driver.SqlValue::Text("core_alpha")),
        ("amount", @driver.SqlValue::Float(12.0)),
        ("weight", @driver.SqlValue::Float(2.0)),
        ("vendor", @driver.SqlValue::Text(v_match)),
      ]),
    )
    .id()
    .unwrap()
  let t2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D7Tag",
      Map([
        ("label", @driver.SqlValue::Text("core_blocked")),
        ("amount", @driver.SqlValue::Float(25.0)),
        ("weight", @driver.SqlValue::Float(3.0)),
        ("vendor", @driver.SqlValue::Text(v_wild)),
      ]),
    )
    .id()
    .unwrap()
  let t3 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "D7Tag",
      Map([
        ("label", @driver.SqlValue::Text("core_unlinked")),
        ("amount", @driver.SqlValue::Float(40.0)),
        ("weight", @driver.SqlValue::Float(1.0)),
        ("vendor", @driver.SqlValue::Null),
      ]),
    )
    .id()
    .unwrap()
  let p1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("D7Project", Map([("title", @driver.SqlValue::Text("P1"))]))
    .id()
    .unwrap()
  let p2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("D7Project", Map([("title", @driver.SqlValue::Text("P2"))]))
    .id()
    .unwrap()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation("D7ProjTag", p1, t1)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation("D7ProjTag", p1, t3)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation("D7ProjTag", p2, t1)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation("D7ProjTag", p2, t2)

  // --- Phase 1 assertions: exact values + direct ERStorage::find SQL reconciliation ---
  // Unbound (Global) on D7Order:
  // o1(v_match: gold, "eu_vip_100%\\_hq", note="urgent_ship!ok", 10, w=2)
  // o2(v_upper: silver, "EU_VIP_100%\\_HQ", note="urgent_upper", 30, w=3)
  // o3(v_wild: blocked, "eu_vipX100ZZ_std", note="urgent_blocked", 50, w=4)
  // o4(v=Null, note="no_vendor!ok", 70, w=5)
  assert_eq(
    controller.get_global_value("g_cnt_nested_not_in"),
    Some(@driver.SqlValue::Int(2L)),
  ) // o1, o2 (o3 is blocked, o4 has NULL vendor -> UNKNOWN)
  assert_eq(
    controller.get_global_value("g_cnt_nested_not_in_empty"),
    Some(@driver.SqlValue::Int(4L)),
  ) // NotIn([]) -> 1 = 1 on DirectOrToOne (matches ERStorage::find)
  assert_eq(
    controller.get_global_value("g_cnt_nested_not_in_null"),
    Some(@driver.SqlValue::Int(0L)),
  ) // SQL 3VL: x NOT IN ('blocked', NULL) is never TRUE
  assert_eq(
    controller.get_global_value("g_sum_nested_contains"),
    Some(@driver.SqlValue::Float(10.0)),
  ) // ONLY o1 (v_upper fails case sensitivity; v_wild fails literal %/\_ escape!)
  assert_eq(
    controller.get_global_value("g_wsum_nested_sw"),
    Some(@driver.SqlValue::Float(220.0)),
  ) // o1(10*2=20) + o3(50*4=200) = 220 (v_upper is "EU_", case sensitive)
  assert_eq(
    controller.get_global_value("g_avg_nested_ew"),
    Some(@driver.SqlValue::Float(10.0)),
  ) // ONLY o1 ends with "_hq" (v_upper ends with "_HQ")
  assert_eq(
    controller.get_global_value("g_any_mixed_and"),
    Some(@driver.SqlValue::Bool(true)),
  ) // o1: vendor.tier="gold" AND note contains "urgent"
  assert_eq(
    controller.get_global_value("g_every_vac_mixed_or_not"),
    Some(@driver.SqlValue::Bool(false)),
  ) // o2 has vendor.tier="silver" -> Not(NotIn(["blocked"]))=False, note doesn't end with "!ok"
  assert_eq(
    controller.get_global_value("g_every_ne_contains_vip"),
    Some(@driver.SqlValue::Bool(false)),
  )
  assert_eq(
    controller.get_global_value("g_cnt_gt_gte_null_safe"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("g_cnt_lt_lte_null_safe"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("g_cnt_o2m_orders_contains"),
    Some(@driver.SqlValue::Int(2L)),
  ) // c1(o1,o2) & c2(o3) both have an order with note containing "urgent"
  assert_eq(
    controller.get_global_value("g_cnt_m2m_2hop_tags_vendor_ew"),
    Some(@driver.SqlValue::Int(2L)),
  ) // p1 & p2 both link t1 whose vendor.name ends with "_hq"

  // Direct reconciliation against authoritative ERStorage::find SQL for Unbound predicates
  assert_eq(
    controller
    .find_records(
      "D7Order",
      match_exp=@storage.bool_exp_to_match_exp(e_nested_not_in),
    )
    .length()
    .to_int64(),
    2L,
  )
  assert_eq(
    controller
    .find_records(
      "D7Order",
      match_exp=@storage.bool_exp_to_match_exp(e_nested_not_in_empty),
    )
    .length()
    .to_int64(),
    4L,
  )
  assert_eq(
    controller
    .find_records(
      "D7Order",
      match_exp=@storage.bool_exp_to_match_exp(e_nested_not_in_null),
    )
    .length()
    .to_int64(),
    0L,
  )
  assert_eq(
    controller
    .find_records(
      "D7Order",
      match_exp=@storage.bool_exp_to_match_exp(e_nested_contains),
    )
    .length()
    .to_int64(),
    1L,
  )
  assert_eq(
    controller
    .find_records(
      "D7Order",
      match_exp=@storage.bool_exp_to_match_exp(e_mixed_and),
    )
    .length()
    .to_int64(),
    1L,
  )

  // InlineFkChild on c1 (orders o1, o2):
  let c1_r1 = controller
    .find_one(
      "D7Customer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1)),
    )
    .unwrap()
  assert_eq(c1_r1.get("c_cnt_mixed"), Some(@driver.SqlValue::Int(2L))) // o1, o2
  assert_eq(c1_r1.get("c_sum_sw"), Some(@driver.SqlValue::Float(10.0))) // o1
  assert_eq(c1_r1.get("c_wsum_ew"), Some(@driver.SqlValue::Float(20.0))) // o1 (10*2)
  assert_eq(c1_r1.get("c_avg_contains"), Some(@driver.SqlValue::Float(10.0))) // o1
  assert_eq(c1_r1.get("c_any_not_in_null"), Some(@driver.SqlValue::Bool(false)))
  assert_eq(c1_r1.get("c_every_ne_not_in"), Some(@driver.SqlValue::Bool(true))) // both o1, o2 not blocked

  // InlineFkHost on o1 (c1 -> org_vip) vs o3 (c2 -> org_ban):
  let o1_r1 = controller
    .find_one(
      "D7Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1)),
    )
    .unwrap()
  assert_eq(o1_r1.get("h_cnt_org_contains"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(o1_r1.get("h_any_org_not_in"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(o1_r1.get("h_every_ne_org_sw"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(
    o1_r1.get("h_sum_org_ew_mixed"),
    Some(@driver.SqlValue::Float(40.0)),
  )
  let o3_r1 = controller
    .find_one(
      "D7Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o3)),
    )
    .unwrap()
  assert_eq(o3_r1.get("h_cnt_org_contains"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(o3_r1.get("h_any_org_not_in"), Some(@driver.SqlValue::Bool(false)))
  assert_eq(o3_r1.get("h_every_ne_org_sw"), Some(@driver.SqlValue::Bool(false)))
  assert_eq(o3_r1.get("h_sum_org_ew_mixed"), Some(@driver.SqlValue::Float(0.0)))

  // JoinTableLink on p1 (t1[gold], t3[vendor=Null]) and p2 (t1[gold], t2[blocked]):
  let p1_r1 = controller
    .find_one(
      "D7Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1)),
    )
    .unwrap()
  assert_eq(p1_r1.get("p_cnt_nested_not_in"), Some(@driver.SqlValue::Int(1L))) // only t1; t3 has NULL vendor
  assert_eq(
    p1_r1.get("p_sum_mixed_contains"),
    Some(@driver.SqlValue::Float(12.0)),
  )
  assert_eq(p1_r1.get("p_wsum_nested_ew"), Some(@driver.SqlValue::Float(24.0))) // t1: 12*2
  assert_eq(
    p1_r1.get("p_avg_not_in_empty"),
    Some(@driver.SqlValue::Float(26.0)),
  ) // (12 + 40) / 2 = 26
  assert_eq(p1_r1.get("p_any_not_in_null"), Some(@driver.SqlValue::Bool(false)))
  // SQL 3VL under Not: t3 has vendor=Null -> Not(Null = 'blocked') = Unknown -> p_every_ne_not_eq MUST be false!
  assert_eq(p1_r1.get("p_every_ne_not_eq"), Some(@driver.SqlValue::Bool(false)))
  // SQL 3VL under Not: t1 has tier='gold' -> 'gold' IN ('blocked', NULL) = Unknown -> Not(Unknown) = Unknown -> 0!
  assert_eq(p1_r1.get("p_cnt_not_in_null_3vl"), Some(@driver.SqlValue::Int(0L)))

  // --- Phase 2 mutations: nested target updates, local field updates, FK rebinds, delete ---
  // 1) Update v_wild: unblock & make its name match "eu_vip_100%\\_hq"
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D7Vendor",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(v_wild)),
      Map([
        ("tier", @driver.SqlValue::Text("gold")),
        ("name", @driver.SqlValue::Text("eu_vip_100%\\_hq")),
      ]),
    )
  assert_eq(
    controller.get_global_value("g_cnt_nested_not_in"),
    Some(@driver.SqlValue::Int(3L)),
  ) // o1, o2, o3
  assert_eq(
    controller.get_global_value("g_sum_nested_contains"),
    Some(@driver.SqlValue::Float(60.0)),
  ) // o1(10) + o3(50)
  assert_eq(
    controller.get_global_value("g_avg_nested_ew"),
    Some(@driver.SqlValue::Float(30.0)),
  ) // (10 + 50) / 2 = 30
  let p2_r2 = controller
    .find_one(
      "D7Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p2)),
    )
    .unwrap()
  assert_eq(p2_r2.get("p_cnt_nested_not_in"), Some(@driver.SqlValue::Int(2L))) // t1, t2
  assert_eq(
    p2_r2.get("p_sum_mixed_contains"),
    Some(@driver.SqlValue::Float(37.0)),
  ) // t1(12) + t2(25)
  assert_eq(p2_r2.get("p_every_ne_not_eq"), Some(@driver.SqlValue::Bool(true))) // both t1, t2 have non-null tier != "blocked"

  // 2) Update local note on o1 (drops "urgent") and update org_ban (InlineFkHost nested dep)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D7Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o1)),
      Map([("note", @driver.SqlValue::Text("normal!ok"))]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D7Org",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(org_ban)),
      Map([
        ("tier", @driver.SqlValue::Text("silver")),
        ("label", @driver.SqlValue::Text("HQ_vip_100%\\_pro")),
      ]),
    )
  let c1_r2 = controller
    .find_one(
      "D7Customer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1)),
    )
    .unwrap()
  assert_eq(c1_r2.get("c_cnt_mixed"), Some(@driver.SqlValue::Int(1L))) // o1 dropped "urgent", o2 still matches
  let o3_r2 = controller
    .find_one(
      "D7Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o3)),
    )
    .unwrap()
  assert_eq(o3_r2.get("h_cnt_org_contains"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(o3_r2.get("h_any_org_not_in"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(o3_r2.get("h_every_ne_org_sw"), Some(@driver.SqlValue::Bool(true)))
  // c2.name == "blocked_cust" fails NotIn(["blocked_cust"]) even though org_ban now ends with "_pro"
  assert_eq(o3_r2.get("h_sum_org_ew_mixed"), Some(@driver.SqlValue::Float(0.0)))

  // 3) Rebind t3.vendor -> v_null (still Null tier) then -> v_match; delete o4; rebind o2.vendor -> v_match
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D7Tag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t3)),
      Map([("vendor", @driver.SqlValue::Text(v_null))]),
    )
  let p1_r3 = controller
    .find_one(
      "D7Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1)),
    )
    .unwrap()
  // v_null.tier is NULL -> Not(NULL = 'blocked') is STILL Unknown -> false!
  assert_eq(p1_r3.get("p_every_ne_not_eq"), Some(@driver.SqlValue::Bool(false)))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D7Tag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t3)),
      Map([("vendor", @driver.SqlValue::Text(v_match))]),
    )
  let p1_r4 = controller
    .find_one(
      "D7Project",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1)),
    )
    .unwrap()
  assert_eq(p1_r4.get("p_every_ne_not_eq"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(p1_r4.get("p_cnt_nested_not_in"), Some(@driver.SqlValue::Int(2L)))
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "D7Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o2)),
      Map([("vendor", @driver.SqlValue::Text(v_match))]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "D7Order",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(o4)),
    )

  // --- Phase 3: Reconcile against BOTH ERStorage::find SQL AND fresh-DB full-recompute oracle ---
  assert_eq(
    controller.get_global_value("g_cnt_nested_not_in"),
    Some(
      @driver.SqlValue::Int(
        controller
        .find_records(
          "D7Order",
          match_exp=@storage.bool_exp_to_match_exp(e_nested_not_in),
        )
        .length()
        .to_int64(),
      ),
    ),
  )
  assert_eq(
    controller.get_global_value("g_cnt_nested_not_in_empty"),
    Some(
      @driver.SqlValue::Int(
        controller
        .find_records(
          "D7Order",
          match_exp=@storage.bool_exp_to_match_exp(e_nested_not_in_empty),
        )
        .length()
        .to_int64(),
      ),
    ),
  )
  assert_eq(
    controller.get_global_value("g_cnt_nested_not_in_null"),
    Some(
      @driver.SqlValue::Int(
        controller
        .find_records(
          "D7Order",
          match_exp=@storage.bool_exp_to_match_exp(e_nested_not_in_null),
        )
        .length()
        .to_int64(),
      ),
    ),
  )
  assert_eq(
    controller.get_global_value("g_any_mixed_and"),
    Some(
      @driver.SqlValue::Bool(
        controller
        .find_records(
          "D7Order",
          match_exp=@storage.bool_exp_to_match_exp(e_mixed_and),
        )
        .length() >
        0,
      ),
    ),
  )
  assert_eq(
    controller.get_global_value("g_cnt_o2m_orders_contains"),
    Some(
      @driver.SqlValue::Int(
        controller
        .find_records(
          "D7Customer",
          match_exp=@storage.bool_exp_to_match_exp(e_o2m_contains),
        )
        .length()
        .to_int64(),
      ),
    ),
  )
  assert_eq(
    controller.get_global_value("g_cnt_m2m_2hop_tags_vendor_ew"),
    Some(
      @driver.SqlValue::Int(
        controller
        .find_records(
          "D7Project",
          match_exp=@storage.bool_exp_to_match_exp(e_m2m_2hop_ew),
        )
        .length()
        .to_int64(),
      ),
    ),
  )

  let raw = @storage.ERStorage::new(schema, fresh_driver.dialect())
  raw.setup(fresh_driver)
  let mut_sink : Array[@storage.RecordMutationEvent] = []
  for row in controller.find_records("D7Org") {
    let f : Map[String, @driver.SqlValue] = Map([
      ("id", row.get("id").unwrap()),
      ("tier", row.get("tier").unwrap_or(@driver.SqlValue::Null)),
      ("label", row.get("label").unwrap_or(@driver.SqlValue::Null)),
    ])
    let _ = raw.create(@kernel.Cap::mint(), fresh_driver, "D7Org", f, mut_sink)
  }
  for row in controller.find_records("D7Vendor") {
    let f : Map[String, @driver.SqlValue] = Map([
      ("id", row.get("id").unwrap()),
      ("name", row.get("name").unwrap_or(@driver.SqlValue::Null)),
      ("tier", row.get("tier").unwrap_or(@driver.SqlValue::Null)),
    ])
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "D7Vendor",
      f,
      mut_sink,
    )
  }
  for row in controller.find_records("D7Account") {
    let f : Map[String, @driver.SqlValue] = Map([
      ("id", row.get("id").unwrap()),
      ("name", row.get("name").unwrap_or(@driver.SqlValue::Null)),
      ("credit", row.get("credit").unwrap()),
      ("org", row.get("org").unwrap_or(@driver.SqlValue::Null)),
    ])
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "D7Account",
      f,
      mut_sink,
    )
  }
  for row in controller.find_records("D7Customer") {
    let f : Map[String, @driver.SqlValue] = Map([
      ("id", row.get("id").unwrap()),
      ("name", row.get("name").unwrap_or(@driver.SqlValue::Null)),
    ])
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "D7Customer",
      f,
      mut_sink,
    )
  }
  for row in controller.find_records("D7Order") {
    let f : Map[String, @driver.SqlValue] = Map([
      ("id", row.get("id").unwrap()),
      ("amount", row.get("amount").unwrap()),
      ("weight", row.get("weight").unwrap()),
      ("note", row.get("note").unwrap_or(@driver.SqlValue::Null)),
      ("score", row.get("score").unwrap_or(@driver.SqlValue::Null)),
      ("account", row.get("account").unwrap_or(@driver.SqlValue::Null)),
      ("customer", row.get("customer").unwrap_or(@driver.SqlValue::Null)),
      ("vendor", row.get("vendor").unwrap_or(@driver.SqlValue::Null)),
    ])
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "D7Order",
      f,
      mut_sink,
    )
  }
  for row in controller.find_records("D7Tag") {
    let f : Map[String, @driver.SqlValue] = Map([
      ("id", row.get("id").unwrap()),
      ("label", row.get("label").unwrap_or(@driver.SqlValue::Null)),
      ("amount", row.get("amount").unwrap()),
      ("weight", row.get("weight").unwrap()),
      ("vendor", row.get("vendor").unwrap_or(@driver.SqlValue::Null)),
    ])
    let _ = raw.create(@kernel.Cap::mint(), fresh_driver, "D7Tag", f, mut_sink)
  }
  for row in controller.find_records("D7Project") {
    let f : Map[String, @driver.SqlValue] = Map([
      ("id", row.get("id").unwrap()),
      ("title", row.get("title").unwrap()),
    ])
    let _ = raw.create(
      @kernel.Cap::mint(),
      fresh_driver,
      "D7Project",
      f,
      mut_sink,
    )
  }
  for rel in controller.find_relations("D7ProjTag") {
    let sid = match rel.get("source_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let tid = match rel.get("target_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = raw.create_relation(
      @kernel.Cap::mint(),
      fresh_driver,
      "D7ProjTag",
      sid,
      tid,
      mut_sink,
    )
  }

  let oracle = @runtime.Controller::new(schema, fresh_driver)
  @computations.register_builtin_computations_on_controller(oracle)
  oracle.setup()

  for
    gkey in [
      "g_cnt_nested_not_in", "g_cnt_nested_not_in_empty", "g_cnt_nested_not_in_null",
      "g_sum_nested_contains", "g_wsum_nested_sw", "g_avg_nested_ew", "g_any_mixed_and",
      "g_every_vac_mixed_or_not", "g_every_ne_contains_vip", "g_cnt_gt_gte_null_safe",
      "g_cnt_lt_lte_null_safe", "g_cnt_o2m_orders_contains", "g_cnt_m2m_2hop_tags_vendor_ew",
    ] {
    assert_eq(controller.get_global_value(gkey), oracle.get_global_value(gkey))
  }
  for cid in [c1, c2] {
    let inc_c = controller
      .find_one(
        "D7Customer",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
      )
      .unwrap()
    let ora_c = oracle
      .find_one(
        "D7Customer",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(cid)),
      )
      .unwrap()
    for
      f in [
        "c_cnt_mixed", "c_sum_sw", "c_wsum_ew", "c_avg_contains", "c_any_not_in_null",
        "c_every_ne_not_in",
      ] {
      assert_eq(inc_c.get(f), ora_c.get(f))
    }
  }
  for oid in [o1, o2, o3] {
    let inc_o = controller
      .find_one(
        "D7Order",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)),
      )
      .unwrap()
    let ora_o = oracle
      .find_one(
        "D7Order",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(oid)),
      )
      .unwrap()
    for
      f in [
        "h_cnt_org_contains", "h_any_org_not_in", "h_every_ne_org_sw", "h_sum_org_ew_mixed",
      ] {
      assert_eq(inc_o.get(f), ora_o.get(f))
    }
  }
  for pid in [p1, p2] {
    let inc_p = controller
      .find_one(
        "D7Project",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
      )
      .unwrap()
    let ora_p = oracle
      .find_one(
        "D7Project",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
      )
      .unwrap()
    for
      f in [
        "p_cnt_nested_not_in", "p_sum_mixed_contains", "p_wsum_nested_ew", "p_avg_not_in_empty",
        "p_any_not_in_null", "p_every_ne_not_eq", "p_cnt_not_in_null_3vl",
      ] {
      assert_eq(inc_p.get(f), ora_p.get(f))
    }
  }
}

///|
async test "MatchOp::In & Not(In) with Null SQL 3VL parity across all 6 aggregation operators on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_a4_dc602_main", async fn(drv) {
    @driver.with_isolated_pg_db("q04_c1_a4_dc602_oracle", async fn(fresh) {
      run_c1_a4_d_c6_02_in_null_3vl_scenario(drv, fresh)
    })
  })
}

///|
async test "nested relation paths & mixed predicates NotIn/Contains/StartsWith/EndsWith across all 6 operators and 4 bindings on SQLite" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let fresh : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c1_a4_d_c7_01_nested_match_ops_scenario(drv, fresh)
  drv.close()
  fresh.close()
}

///|
async test "nested relation paths & mixed predicates NotIn/Contains/StartsWith/EndsWith across all 6 operators and 4 bindings on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_a4_dc701_main", async fn(drv) {
    @driver.with_isolated_pg_db("q04_c1_a4_dc701_oracle", async fn(fresh) {
      run_c1_a4_d_c7_01_nested_match_ops_scenario(drv, fresh)
    })
  })
}
