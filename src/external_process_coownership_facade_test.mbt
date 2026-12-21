///|
/// Root `@axiom` facade end-to-end tests for `ExternalProcessSpec.co_owned_properties`,
/// `ExternalProcessSpec.settle_host_match`, `DerivedFieldGuard`, downstream `Count`,
/// and `SettleOutcome::HostConditionUnsatisfied` on both SQLite and real PostgreSQL.

///|
async fn run_external_process_coownership_facade_case(
  drv : &@axiom.DatabaseDriver,
  label : String,
) -> Unit {
  let job = @axiom.Entity::new("FacCoOwnJob", properties=[
    @axiom.Property::string("status", nullable=false),
    @axiom.Property::int("ver", nullable=false),
    @axiom.Property::int(
      "attempt_fence",
      default_value=Some(@axiom.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @axiom.Property::string("result_url", nullable=true),
    @axiom.Property::boolean(
      "admin_locked",
      default_value=Some(@axiom.DefaultValueSpec::Literal(Json::boolean(false))),
    ),
    @axiom.Property::string("bucket"),
  ])
  let completed_view = @axiom.Entity::filtered(
    "FacCompletedJob",
    base_entity="FacCoOwnJob",
    match_exp=@axiom.BoolExp::atom(
      "status",
      @axiom.MatchOp::Eq(Json::string("completed")),
    ),
  )
  let bucket_stats = @axiom.Entity::new(
    "FacBucketStats",
    properties=[
      @axiom.Property::string("bucket"),
      @axiom.Property::int("completed_count", nullable=true),
    ],
    identity=Some(@axiom.EntityIdentity::new("uk_fac_stats", ["bucket"])),
  )
  let evt = @axiom.Entity::new("FacCoOwnStartEvt", properties=[
    @axiom.Property::string("job_id"),
  ])
  let allow_cond = @axiom.Conditions::single(
    @axiom.Condition::new(
      "allow_fac_admin",
      handler_name=Some("allow_fac_admin"),
    ),
  )
  let create_it = @axiom.Interaction::new(
    name="FacCreateJob",
    action=@axiom.Action::new("create"),
    conditions=Some(allow_cond),
    visibility=@axiom.InteractionVisibility::Protected,
  )
  let start_it = @axiom.Interaction::new(
    name="FacStartJob",
    action=@axiom.Action::new("create"),
    conditions=Some(allow_cond),
    visibility=@axiom.InteractionVisibility::Protected,
  )
  let override_it = @axiom.Interaction::new(
    name="FacAdminOverride",
    action=@axiom.Action::new("update"),
    conditions=Some(allow_cond),
    visibility=@axiom.InteractionVisibility::Protected,
  )

  let rsm = @axiom.RecordStateMachineSpec::new(
    state_property="status",
    version_property=Some("ver"),
    states=[
      @axiom.StateNodeSpec::new("queued"),
      @axiom.StateNodeSpec::new("running"),
      @axiom.StateNodeSpec::new("completed"),
    ],
    initial_state="queued",
    transfers=[
      @axiom.RecordStateTransferSpec::new(
        current="queued",
        next="running",
        trigger_record="FacCoOwnStartEvt",
        target_id_path="job_id",
      ),
    ],
  )
  let ep = @axiom.ExternalProcessSpec::new(
    name="fac_coown_ep",
    host_entity="FacCoOwnJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="fac.coown",
    state_property=Some("status"),
    trigger_state=Some("running"),
    on_completed=[
      @axiom.FieldPatchSpec::new(
        property="status",
        expr=@axiom.FieldPatchExpr::Literal(Json::string("completed")),
      ),
      @axiom.FieldPatchSpec::new(
        property="result_url",
        expr=@axiom.FieldPatchExpr::OutcomePath("url"),
      ),
    ],
    co_owned_properties=["result_url"],
    settle_host_match=Some(
      @axiom.BoolExp::atom(
        "admin_locked",
        @axiom.MatchOp::Eq(Json::boolean(false)),
      ),
    ),
  )
  let stats_jk = @axiom.JoinKeySpec::equi_join([
    @axiom.KeyEquiJoinPair::new(
      host_property="bucket",
      source_property="bucket",
    ),
  ])

  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "fac_coown_mod",
      entities=[job, completed_view, bucket_stats, evt],
      interactions=[create_it, start_it, override_it],
      computation_bindings=[
        @axiom.ComputationBinding::new(
          id=Some("fac_coown_rsm"),
          target=@axiom.BindingTarget::Properties(record="FacCoOwnJob", properties=[
            "status", "ver",
          ]),
          spec=@axiom.ComputationSpec::RecordStateMachine(rsm),
        ),
        @axiom.ComputationBinding::new(
          id=Some("fac_completed_cnt"),
          target=@axiom.BindingTarget::Property(
            record="FacBucketStats",
            property="completed_count",
          ),
          spec=@axiom.ComputationSpec::Count(
            @axiom.CountSpec::new(record_name="FacCompletedJob"),
          ),
          join_key=Some(stats_jk),
        ),
      ],
      external_processes=[ep],
    ),
  ])

  let rt = @axiom.new_managed_controller(schema, drv)
  rt.setup()
  rt.controller.register_condition("allow_fac_admin", fn(_ctx) { true })
  rt.controller.register_action("FacCreateJob", async fn(wctx, ctx) {
    let _ = wctx.create_fact(
      "FacCoOwnJob",
      Map([
        ("id", ctx.payload.get("id").unwrap()),
        ("bucket", @axiom.SqlValue::Text("b1")),
        ("result_url", @axiom.SqlValue::Text("https://fac.seed")),
      ]),
    )
  })
  rt.controller.register_action("FacStartJob", async fn(wctx, ctx) {
    let _ = wctx.create_fact(
      "FacCoOwnStartEvt",
      Map([("job_id", ctx.payload.get("job_id").unwrap())]),
    )
  })
  rt.controller.register_action("FacAdminOverride", async fn(wctx, ctx) {
    let updated = wctx.update_fact(
      "FacCoOwnJob",
      @axiom.MatchExp::And(
        @axiom.MatchExp::Eq("id", ctx.payload.get("id").unwrap()),
        @axiom.MatchExp::Eq("ver", ctx.payload.get("ver").unwrap()),
      ),
      Map([
        ("result_url", ctx.payload.get("url").unwrap()),
        ("admin_locked", ctx.payload.get("locked").unwrap()),
      ]),
    )
    assert_eq(updated.length(), 1)
  })

  let _ = rt.controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FacBucketStats",
      Map([("bucket", @axiom.SqlValue::Text("b1"))]),
    )
  let _ = rt.dispatch(
    "FacCreateJob",
    @axiom.InteractionContext::new(
      payload=Map([("id", @axiom.SqlValue::Text("fj-1"))]),
    ),
  )
  let _ = rt.dispatch(
    "FacStartJob",
    @axiom.InteractionContext::new(
      payload=Map([("job_id", @axiom.SqlValue::Text("fj-1"))]),
    ),
  )
  let _ = rt.dispatch(
    "FacAdminOverride",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("fj-1")),
        ("ver", @axiom.SqlValue::Int(1L)),
        ("url", @axiom.SqlValue::Text("https://fac.admin")),
        ("locked", @axiom.SqlValue::Bool(true)),
      ]),
    ),
  )

  let skipped = rt.settle_external_process(
    "fac_coown_ep",
    "fj-1",
    1L,
    @axiom.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://fac.worker"))]),
    ),
  )
  assert_eq(
    skipped,
    @axiom.SettleOutcome::HostConditionUnsatisfied(
      process_name="fac_coown_ep",
      host_entity="FacCoOwnJob",
      record_id="fj-1",
      attempt_fence=1L,
    ),
    msg=label +
      ": facade ManagedRuntime::settle_external_process returns HostConditionUnsatisfied",
  )
  let stats_before = rt
    .find_one(
      "FacBucketStats",
      @axiom.MatchExp::Eq("bucket", @axiom.SqlValue::Text("b1")),
    )
    .unwrap()
  assert_eq(
    stats_before.fields.get("completed_count"),
    Some(@axiom.SqlValue::Int(0L)),
    msg=label + ": downstream Count unchanged on HostConditionUnsatisfied",
  )

  let _ = rt.dispatch(
    "FacAdminOverride",
    @axiom.InteractionContext::new(
      payload=Map([
        ("id", @axiom.SqlValue::Text("fj-1")),
        ("ver", @axiom.SqlValue::Int(1L)),
        ("url", @axiom.SqlValue::Text("https://fac.admin")),
        ("locked", @axiom.SqlValue::Bool(false)),
      ]),
    ),
  )
  let applied = rt.settle_external_process(
    "fac_coown_ep",
    "fj-1",
    1L,
    @axiom.ExternalProcessOutcome::Completed(
      Map([("url", Json::string("https://fac.worker.ok"))]),
    ),
  )
  assert_true(
    applied is @axiom.SettleOutcome::Applied(..),
    msg=label +
      ": facade ManagedRuntime::settle_external_process applies once unlocked",
  )
  let final_rec = rt
    .find_one(
      "FacCoOwnJob",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("fj-1")),
    )
    .unwrap()
  assert_eq(
    final_rec.fields.get("status"),
    Some(@axiom.SqlValue::Text("completed")),
  )
  assert_eq(
    final_rec.fields.get("result_url"),
    Some(@axiom.SqlValue::Text("https://fac.worker.ok")),
  )
  let stats_after = rt
    .find_one(
      "FacBucketStats",
      @axiom.MatchExp::Eq("bucket", @axiom.SqlValue::Text("b1")),
    )
    .unwrap()
  assert_eq(
    stats_after.fields.get("completed_count"),
    Some(@axiom.SqlValue::Int(1L)),
  )
}

///|
async test "ExternalProcess co_owned_properties and settle_host_match facade E2E on SQLite" {
  let drv = @axiom.SqliteDriver::open_memory()
  run_external_process_coownership_facade_case(drv, "SQLite")
  @axiom.DatabaseDriver::close(drv)
}

///|
async test "ExternalProcess co_owned_properties and settle_host_match facade E2E on PostgreSQL" {
  @axiom.with_isolated_pg_db("fac_ep_coown", async fn(pg) {
    run_external_process_coownership_facade_case(pg, "PostgreSQL")
  })
}
