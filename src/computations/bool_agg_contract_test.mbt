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
/// Builds the core `Q04-C1-A4` boolean aggregation schema covering:
/// - Global `Every(not_empty=false)`, `Every(not_empty=true)`, `Any`
/// - 3VL `NULL` predicates (`score > 10`, `Not(score == 10)`)
/// - Custom callback predicates for `Every` and `Any`
/// - `InlineFkChild` (`1:n` Team -> Task) with FK rebind support
/// - `InlineFkHost` (`n:1` Member -> Badge)
/// - Relation-hosted `Property` (`BoolAuditLink.all_items_high`)
fn build_c1_a4_core_schema() -> @core.Schema raise Error {
  let score_gt_10 = @core.BoolExp::atom(
    "score",
    @core.MatchOp::Gt(Json::number(10.0)),
  )
  let not_score_eq_10 = @core.BoolExp::Not(
    @core.BoolExp::atom("score", @core.MatchOp::Eq(Json::number(10.0))),
  )
  let status_done = @core.BoolExp::atom(
    "status",
    @core.MatchOp::Eq(Json::string("done")),
  )
  let badge_ok = @core.BoolExp::atom(
    "verified",
    @core.MatchOp::Eq(Json::boolean(true)),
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
        @core.BoolExp::atom("score", @core.MatchOp::Gt(Json::number(10.0))),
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
        @core.BoolExp::atom("score", @core.MatchOp::Gt(Json::number(10.0))),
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
        @core.BoolExp::atom("score", @core.MatchOp::Gt(Json::number(10.0))),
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

  assert_true(
    is_plan_full_recompute(direct_every_vac.plan_incremental(ev_del_f)),
  )
  assert_true(is_plan_incremental(direct_every_vac.plan_incremental(ev_del_t)))
  assert_true(
    is_plan_full_recompute(direct_every_ne.plan_incremental(ev_del_t)),
  )
  assert_true(
    is_plan_full_recompute(direct_every_vac.plan_incremental(ev_f_to_t)),
  )
  assert_true(is_plan_incremental(direct_every_vac.plan_incremental(ev_t_to_f)))
  assert_true(
    is_plan_incremental(direct_every_vac.plan_incremental(ev_create_f)),
  )

  assert_true(is_plan_skip(direct_any.plan_incremental(ev_create_f)))
  assert_true(is_plan_incremental(direct_any.plan_incremental(ev_create_t)))
  assert_true(is_plan_skip(direct_any.plan_incremental(ev_del_f)))
  assert_true(is_plan_full_recompute(direct_any.plan_incremental(ev_del_t)))
  assert_true(is_plan_incremental(direct_any.plan_incremental(ev_f_to_t)))
  assert_true(is_plan_full_recompute(direct_any.plan_incremental(ev_t_to_f)))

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
    @runtime.RuntimeError::ComputationFailed(..) => saw_missing_cb_err = true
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
  let i1 = controller.create_fact(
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
  // Trace check:
  // - g_every_vacuous: Create(true) -> PreserveLast (inc=1, full=0)
  // - g_every_nonempty: Create(true) while last==false -> FullRecomputeFallback (inc=0, full=1)
  // - g_any_high: Create(true) -> ShortCircuitValue(true) (inc=1, full=0)
  assert_eq(tr_ev_vac.incremental_count(), 1)
  assert_eq(tr_ev_vac.full_recompute_count(), 0)
  assert_eq(tr_ev_ne.incremental_count(), 0)
  assert_eq(tr_ev_ne.full_recompute_count(), 1)
  assert_eq(tr_any.incremental_count(), 1)
  assert_eq(tr_any.full_recompute_count(), 0)

  // Create i2 (score=80, true) while g_every_nonempty last==true -> must be Incremental (full stays 1)!
  let i2 = controller.create_fact(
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
  assert_eq(tr_ev_ne.incremental_count(), 1)
  assert_eq(tr_ev_ne.full_recompute_count(), 1)
  assert_eq(tr_any.incremental_count(), 2)
  assert_eq(tr_any.full_recompute_count(), 0)

  // Unrelated field update (note) -> pure Skip across all three!
  let skip_before_vac = tr_ev_vac.skip_count()
  let skip_before_ne = tr_ev_ne.skip_count()
  let skip_before_any = tr_any.skip_count()
  let _ = controller.update_fact(
    "BoolItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(i1_id)),
    Map([("note", @driver.SqlValue::Text("updated_note"))]),
  )
  assert_eq(tr_ev_vac.skip_count(), skip_before_vac + 1)
  assert_eq(tr_ev_ne.skip_count(), skip_before_ne + 1)
  assert_eq(tr_any.skip_count(), skip_before_any + 1)
  assert_eq(tr_ev_vac.full_recompute_count(), 0)
  assert_eq(tr_ev_ne.full_recompute_count(), 1)
  assert_eq(tr_any.full_recompute_count(), 0)

  // Same-truth update (score: 60 -> 70, still >10) -> Skip!
  let _ = controller.update_fact(
    "BoolItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(i1_id)),
    Map([("score", @driver.SqlValue::Int(70L))]),
  )
  assert_eq(tr_ev_vac.skip_count(), skip_before_vac + 2)
  assert_eq(tr_ev_ne.skip_count(), skip_before_ne + 2)
  assert_eq(tr_any.skip_count(), skip_before_any + 2)
  assert_eq(tr_ev_vac.full_recompute_count(), 0)

  // Update i2: score 80 -> 5 (true -> false):
  // - g_every_vacuous & g_every_nonempty: short-circuit Incremental -> false!
  // - g_any_high: irreversible true -> false -> explicit FullRecompute (still true because i1=70)!
  let _ = controller.update_fact(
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
  assert_eq(tr_ev_ne.incremental_count(), 2)
  assert_eq(tr_ev_ne.full_recompute_count(), 1)
  assert_eq(tr_any.full_recompute_count(), 1)

  // Create i3 (score=90, true) while g_every_nonempty last==false (with i2=5 STILL false!):
  // - g_every_nonempty MUST trigger FullRecomputeFallback and stay false (distinguishing empty vs has-false)!
  // - g_every_vacuous preserves false incrementally!
  let i3 = controller.create_fact(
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
  assert_eq(tr_ev_ne.full_recompute_count(), 2)

  // Create i4 with score = NULL -> 3VL NULL > 10 is false, Not(NULL == 10) is false!
  // Short-circuits g_every_not_eq10 to false; Any skips Create(false)!
  let any_skip_before_i4 = tr_any.skip_count()
  let i4 = controller.create_fact(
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
  assert_eq(tr_any.skip_count(), any_skip_before_i4 + 1)
  assert_eq(tr_any.full_recompute_count(), 1)

  // Delete i4 (false member for both >10 and Not(==10)):
  // - Every triggers explicit FullRecompute (g_every_not_eq10 restores true, g_every_vacuous stays false because i2=5)
  // - Any skips Delete(false)!
  let _ = controller.delete_fact(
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
  assert_eq(tr_ev_vac.full_recompute_count(), 1)
  assert_eq(tr_ev_ne.full_recompute_count(), 3)
  assert_eq(tr_any.skip_count(), any_skip_before_i4 + 2)
  assert_eq(tr_any.full_recompute_count(), 1)

  // Delete i3 (true member while i2=5 is still false):
  // - g_every_vacuous: Delete(true) with not_empty=false -> Incremental (PreserveLast), full stays 1!
  // - g_every_nonempty: Delete(true) with not_empty=true -> explicit FullRecompute, full becomes 4!
  // - g_any_high: Delete(true) -> explicit FullRecompute, full becomes 2 (still true via i1=70)!
  let _ = controller.delete_fact(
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
  assert_eq(tr_ev_vac.full_recompute_count(), 1)
  assert_eq(tr_ev_ne.full_recompute_count(), 4)
  assert_eq(tr_any.full_recompute_count(), 2)

  // Update i2: 5 -> 55 (false -> true):
  // - g_every_vacuous & g_every_nonempty: explicit FullRecompute -> BOTH restore true!
  // - g_any_high: short-circuit Incremental -> stays true (full stays 2)!
  let _ = controller.update_fact(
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
  assert_eq(tr_ev_vac.full_recompute_count(), 2)
  assert_eq(tr_ev_ne.full_recompute_count(), 5)
  assert_eq(tr_any.full_recompute_count(), 2)

  // Delete i2 and i1 to empty collection:
  // - g_every_vacuous stays true via Incremental (full stays 2)
  // - g_every_nonempty becomes false via FullRecompute!
  // - g_any_high becomes false via FullRecompute!
  let _ = controller.delete_fact(
    "BoolItem",
    @storage.MatchExp::Eq("id", @driver.SqlValue::Text(i2_id)),
  )
  let _ = controller.delete_fact(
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
  assert_eq(tr_ev_vac.full_recompute_count(), 2)
  assert_eq(tr_ev_ne.full_recompute_count(), 7)
  assert_eq(tr_any.full_recompute_count(), 4)

  // Re-insert one good item and verify transactional rollback does NOT corrupt Global Every/Any
  let _ = controller.create_fact(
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
  let team1 = controller.create_fact(
    "BoolTeam",
    Map([("name", @driver.SqlValue::Text("Alpha"))]),
  )
  let team2 = controller.create_fact(
    "BoolTeam",
    Map([("name", @driver.SqlValue::Text("Beta"))]),
  )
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

  // Create done task on team1 -> t1: vac=true(inc), ne=true(full fallback), any=true(inc)
  let tk1 = controller.create_fact(
    "BoolTask",
    Map([
      ("title", @driver.SqlValue::Text("tk1")),
      ("status", @driver.SqlValue::Text("done")),
      ("team", @driver.SqlValue::Text(t1_id)),
    ]),
  )
  let tk1_id = tk1.id().unwrap()
  assert_eq(tr_team_ev_vac.full_recompute_count(), 0)
  assert_eq(tr_team_ev_ne.full_recompute_count(), 1)
  assert_eq(tr_team_any.full_recompute_count(), 0)

  // Create todo task on team1 -> t1: vac=false(inc), ne=false(inc), any=true(skip)
  let tk2 = controller.create_fact(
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
  assert_eq(tr_team_ev_ne.full_recompute_count(), 1)
  assert_eq(tr_team_any.full_recompute_count(), 0)

  // FK Rebind 1: Move FALSE task (tk2) from team1 -> team2:
  // - all_done_vacuous & all_done_nonempty: explicit FullRecompute (t1 restores true, t2 becomes false!)
  // - any_done: Skip! Zero FullRecompute (moving false task cannot affect Any on either team)!
  let any_skip_before_rebind_f = tr_team_any.skip_count()
  let _ = controller.update_fact(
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
  assert_true(tr_team_ev_vac.full_recompute_count() >= 1)
  assert_true(tr_team_ev_ne.full_recompute_count() >= 2)
  assert_eq(tr_team_any.full_recompute_count(), 0)
  assert_eq(tr_team_any.skip_count(), any_skip_before_rebind_f + 1)

  // FK Rebind 2: Move TRUE task (tk1) from team1 -> team2:
  // - all_done_vacuous: stays Incremental (zero additional FullRecompute! t1 stays true, t2 stays false)
  // - all_done_nonempty: explicit FullRecompute (t1 becomes empty -> false! t2 stays false because tk2=todo)
  // - any_done: explicit FullRecompute (t1 loses true -> false! t2 gains true -> true!)
  let vac_full_before_rebind_t = tr_team_ev_vac.full_recompute_count()
  let ne_full_before_rebind_t = tr_team_ev_ne.full_recompute_count()
  let _ = controller.update_fact(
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
  assert_eq(tr_team_ev_vac.full_recompute_count(), vac_full_before_rebind_t)
  assert_true(tr_team_ev_ne.full_recompute_count() > ne_full_before_rebind_t)
  assert_true(tr_team_any.full_recompute_count() >= 1)

  // Unattached task created with NULL fk -> attached to empty team1 (None -> Some(t1_id))
  let tk3 = controller.create_fact(
    "BoolTask",
    Map([
      ("title", @driver.SqlValue::Text("tk3_orphan")),
      ("status", @driver.SqlValue::Text("done")),
    ]),
  )
  let tk3_id = tk3.id().unwrap()
  let _ = controller.update_fact(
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
  let b_ok = controller.create_fact(
    "BoolBadge",
    Map([
      ("code", @driver.SqlValue::Text("GOLD")),
      ("verified", @driver.SqlValue::Bool(true)),
    ]),
  )
  let b_bad = controller.create_fact(
    "BoolBadge",
    Map([
      ("code", @driver.SqlValue::Text("TEMP")),
      ("verified", @driver.SqlValue::Bool(false)),
    ]),
  )
  let b_ok_id = b_ok.id().unwrap()
  let b_bad_id = b_bad.id().unwrap()

  let mem = controller.create_fact(
    "BoolMember",
    Map([("name", @driver.SqlValue::Text("Mina"))]),
  )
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
  let _ = controller.update_fact(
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
  let _ = controller.update_fact(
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
  let _ = controller.update_fact(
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
  let _ = controller.update_fact(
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
  let _ = controller.create_relation("BoolAuditLink", t1_id, mem_id)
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
  let _ = controller.create_fact(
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
    let _ = raw_storage.create(fresh_driver, "BoolItem", f, mut_sink)
  }
  for row in controller.find_records("BoolBadge") {
    let _ = raw_storage.create(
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
    let _ = raw_storage.create(fresh_driver, "BoolTask", f, mut_sink)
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
    let _ = raw_storage.create(fresh_driver, "BoolMember", f, mut_sink)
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
      fresh_driver, "BoolAuditLink", sid, tid, mut_sink,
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
/// Builds the advanced `Q04-C1-A4` schema covering:
/// - `JoinTableLink`: pure link predicate, forward `target.*`, reverse `source.*`,
///   mixed `&.approved && target.ready`, nested `target.cat.active`, symmetric self-relation
/// - `D-C2-01` colliding link vs `FilteredEntity` endpoint field (`status`)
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
              @core.MatchOp::Eq(Json::string("Alpha")),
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
      @core.MatchOp::Eq(Json::boolean(true)),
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
              @core.MatchOp::Eq(Json::boolean(true)),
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
                @core.MatchOp::Eq(Json::boolean(true)),
              ),
              @core.BoolExp::atom(
                "target.ready",
                @core.MatchOp::Eq(Json::boolean(true)),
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
              @core.MatchOp::Eq(Json::boolean(true)),
            ),
          ),
          attribute_query: [],
          callback_name: None,
          not_empty: true,
        }),
      ),
    ),
    // D-C2-01 colliding field `status` on relation vs FilteredEntity target:
    // Case A: record_name = relation ("BA_ActiveReview") -> unprefixed `status` MUST read LINK status!
    @core.Property::boolean(
      "every_active_review_link_ok",
      computation=Some(
        @core.ComputationSpec::Every({
          record_name: "BA_ActiveReview",
          property_name: Some("active_docs"),
          match_exp: Some(
            @core.BoolExp::atom("status", @core.MatchOp::Eq(Json::string("ok"))),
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
              @core.MatchOp::Eq(Json::string("published")),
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
              @core.MatchOp::Eq(Json::boolean(true)),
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
              @core.MatchOp::Eq(Json::boolean(true)),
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
              @core.MatchOp::Eq(Json::boolean(true)),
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
              @core.MatchOp::Gte(Json::number(100.0)),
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
      @core.MatchOp::Eq(Json::boolean(true)),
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
            @core.BoolExp::atom("ready", @core.MatchOp::Eq(Json::boolean(true))),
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
            @core.BoolExp::atom("ok", @core.MatchOp::Eq(Json::boolean(true))),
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
            @core.BoolExp::atom("ok", @core.MatchOp::Eq(Json::boolean(true))),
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
              @core.MatchOp::Eq(Json::boolean(true)),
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
              @core.MatchOp::Eq(Json::boolean(true)),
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
  let cat1 = controller.create_fact(
    "BA_Category",
    Map([
      ("name", @driver.SqlValue::Text("Eng")),
      ("active", @driver.SqlValue::Bool(true)),
    ]),
  )
  let cat1_id = cat1.id().unwrap()

  let d1 = controller.create_fact(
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

  let ow1 = controller.create_fact(
    "BA_RevOwner",
    Map([("name", @driver.SqlValue::Text("Alpha"))]),
  )
  let ow1_id = ow1.id().unwrap()
  let _ = controller.create_relation("BA_OwnerDoc", ow1_id, d1_id)

  let p1 = controller.create_fact(
    "BA_Project",
    Map([("name", @driver.SqlValue::Text("Alpha"))]),
  )
  let p1_id = p1.id().unwrap()

  tracer.reset_all()

  // Link p1 -> d1 with approved=true (d1.ready=false, cat1.active=true)
  let pd1 = controller.create_relation(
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
  let _ = controller.update_relation(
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
  let _ = controller.update_fact(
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
  let _ = controller.update_fact(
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
  let _ = controller.update_relation(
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

  // 2. D-C2-01 Colliding `status` field on BA_ActiveReview (link) vs BA_ActiveDoc (FilteredEntity target)
  // Link has status="ok", Doc d1 has status="draft" (active=true).
  let _ = controller.create_relation(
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
    "D-C2-01 link status=ok wins over doc status=draft",
  )
  // Doc status is "draft" -> any_active_doc_status_pub MUST be false!
  assert_bool_sql(
    p1_c1.get("any_active_doc_status_pub"),
    false,
    "D-C2-01 doc status=draft",
  )
  // Update d1.status -> "published": any_active_doc_status_pub becomes true, link status still "ok" -> true!
  let _ = controller.update_fact(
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
    "D-C2-01 link status still ok",
  )
  assert_bool_sql(
    p1_c2.get("any_active_doc_status_pub"),
    true,
    "D-C2-01 doc status->published",
  )
  // Now make d1 inactive (leaves BA_ActiveDoc view!): BOTH must become false!
  let _ = controller.update_fact(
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
    "D-C2-01 doc left view -> empty -> false",
  )
  assert_bool_sql(
    p1_c3.get("any_active_doc_status_pub"),
    false,
    "D-C2-01 doc left view -> any false",
  )
  // Re-activate d1 (re-enters BA_ActiveDoc view!): BOTH restore true!
  let _ = controller.update_fact(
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
    "D-C2-01 doc re-entered view -> true",
  )
  assert_bool_sql(
    p1_c4.get("any_active_doc_status_pub"),
    true,
    "D-C2-01 doc re-entered view -> any true",
  )

  // 3. Symmetric self-relation (including self-loop!)
  let n1 = controller.create_fact(
    "BA_Peer",
    Map([
      ("name", @driver.SqlValue::Text("N1")),
      ("trusted", @driver.SqlValue::Bool(true)),
    ]),
  )
  let n2 = controller.create_fact(
    "BA_Peer",
    Map([
      ("name", @driver.SqlValue::Text("N2")),
      ("trusted", @driver.SqlValue::Bool(false)),
    ]),
  )
  let n1_id = n1.id().unwrap()
  let n2_id = n2.id().unwrap()
  // Self-loop n1 <-> n1 (n1 is trusted=true)
  let _ = controller.create_relation("BA_PeerLink", n1_id, n1_id)
  let n1_s1 = controller
    .find_one(
      "BA_Peer",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(n1_id)),
    )
    .unwrap()
  assert_bool_sql(n1_s1.get("every_peer_trusted"), true, "self-loop trusted")
  assert_bool_sql(n1_s1.get("any_peer_trusted"), true, "self-loop any trusted")
  // Link n1 <-> n2 (n2 is untrusted): n1.every -> false, n2.every -> true (n1 is trusted!)
  let _ = controller.create_relation("BA_PeerLink", n1_id, n2_id)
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
  let _ = controller.update_fact(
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
  let _ = controller.create_fact(
    "BA_SrcA",
    Map([("ok", @driver.SqlValue::Bool(true))]),
  )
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
  let sb1 = controller.create_fact(
    "BA_SrcB",
    Map([("ok", @driver.SqlValue::Bool(false))]),
  )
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
  let _ = controller.update_fact(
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
  let c1 = controller.create_fact(
    "BA_Cust",
    Map([("name", @driver.SqlValue::Text("C1"))]),
  )
  let c1_id = c1.id().unwrap()
  let o1 = controller.create_fact(
    "BA_Order",
    Map([
      ("code", @driver.SqlValue::Text("O1")),
      ("cust", @driver.SqlValue::Text(c1_id)),
    ]),
  )
  let o1_id = o1.id().unwrap()
  let _ = controller.create_fact(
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
  let l2 = controller.create_fact(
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
  let _ = controller.delete_fact(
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
    let _ = raw.create(fresh_driver, "BA_Doc", f, mut_sink)
  }
  for row in controller.find_records("BA_Project") {
    let _ = raw.create(
      fresh_driver,
      "BA_Project",
      Map([("id", row.get("id").unwrap()), ("name", row.get("name").unwrap())]),
      mut_sink,
    )
  }
  for row in controller.find_records("BA_Peer") {
    let _ = raw.create(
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
      fresh_driver,
      "BA_SrcA",
      Map([("id", row.get("id").unwrap()), ("ok", row.get("ok").unwrap())]),
      mut_sink,
    )
  }
  for row in controller.find_records("BA_SrcB") {
    let _ = raw.create(
      fresh_driver,
      "BA_SrcB",
      Map([("id", row.get("id").unwrap()), ("ok", row.get("ok").unwrap())]),
      mut_sink,
    )
  }
  for row in controller.find_records("BA_Cust") {
    let _ = raw.create(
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
    let _ = raw.create(fresh_driver, "BA_Order", f, mut_sink)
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
    let _ = raw.create(fresh_driver, "BA_Line", f, mut_sink)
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
    let _ = raw.create_relation(fresh_driver, "BA_OwnerDoc", sid, tid, mut_sink)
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
    let _ = raw.create_relation(fresh_driver, "BA_PeerLink", sid, tid, mut_sink)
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
async test "[Q04-C1-A4] Every(not_empty=false/true) & Any across Global/InlineFkChild(FK rebind)/InlineFkHost/Relation-hosted, 3VL NULL, callbacks, rollback & ExecutionTrace on SQLite" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let fresh : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c1_a4_core_scenario(drv, fresh)
  drv.close()
  fresh.close()
}

///|
async test "[Q04-C1-A4] Every(not_empty=false/true) & Any across Global/InlineFkChild(FK rebind)/InlineFkHost/Relation-hosted, 3VL NULL, callbacks, rollback & ExecutionTrace on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_a4_core_main", async fn(drv) {
    @driver.with_isolated_pg_db("q04_c1_a4_core_oracle", async fn(fresh) {
      run_c1_a4_core_scenario(drv, fresh)
    })
  })
}

///|
async test "[Q04-C1-A4] Every & Any across JoinTableLink (forward/reverse/mixed/nested/symmetric/colliding FilteredEntity), views & 3-level agg-over-agg on SQLite" {
  let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let fresh : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  run_c1_a4_advanced_scenario(drv, fresh)
  drv.close()
  fresh.close()
}

///|
async test "[Q04-C1-A4] Every & Any across JoinTableLink (forward/reverse/mixed/nested/symmetric/colliding FilteredEntity), views & 3-level agg-over-agg on PostgreSQL" {
  @driver.with_isolated_pg_db("q04_c1_a4_adv_main", async fn(drv) {
    @driver.with_isolated_pg_db("q04_c1_a4_adv_oracle", async fn(fresh) {
      run_c1_a4_advanced_scenario(drv, fresh)
    })
  })
}
