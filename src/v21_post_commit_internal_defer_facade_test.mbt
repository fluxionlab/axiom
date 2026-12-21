///|
async fn run_v21_post_commit_internal_defer_facade_e2e(
  driver : &@axiom.DatabaseDriver,
) -> Unit {
  let user_ent = @axiom.Entity::new("FacUser", properties=[
    @axiom.Property::string(
      "email",
      sensitivity=@axiom.FieldSensitivity::Pii(
        subject_kind="FacUser",
        subject_key_path="id",
      ),
    ),
  ])
  let task_ent = @axiom.Entity::new("FacTask", properties=[
    @axiom.Property::string("status"),
    @axiom.Property::new(
      "due_at_ms",
      @axiom.PropertyKind::Scalar(@axiom.ScalarType::Timestamp),
    ),
  ])
  let internal_tick = @axiom.Interaction::internal(
    name="FacInternalTick",
    action=@axiom.Action::new("FacInternalTick", kind=@axiom.ActionKind::Update),
  )
  let close_user = @axiom.Interaction::public(
    name="FacCloseUser",
    action=@axiom.Action::new("FacCloseUser", kind=@axiom.ActionKind::Delete),
    auto_erase_subject=Some(
      @axiom.AutoEraseSubjectSpec::new(
        subject_kind="FacUser",
        subject_id_path="user_id",
        mode=@axiom.AutoEraseMode::Erase,
      ),
    ),
  )
  let trig_spec = @axiom.ScheduledTriggerSpec::new(
    name="fac_task_timer",
    host_entity="FacTask",
    due_at_property="due_at_ms",
    match_exp=Some(
      @axiom.BoolExp::atom("status", @axiom.MatchOp::Eq(Json::string("open"))),
    ),
    target_interaction=Some("FacInternalTick"),
  )

  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "fac_v21_post_commit_defer",
      entities=[user_ent, task_ent],
      interactions=[internal_tick, close_user],
      scheduled_triggers=[trig_spec],
    ),
  ])

  // Verify InteractionManifest re-export & non-default encoding
  let manifest = @axiom.build_migration_manifest(schema)
  let ims : Array[@axiom.InteractionManifest] = manifest.interactions
  assert_eq(ims.length(), 2)
  assert_eq(@axiom.max_post_commit_dispatch_depth, 16)
  assert_true(@axiom.scheduled_trigger_defer_due_at_key.length() > 0)

  let clock = @axiom.ManualClock::new(initial_ms=1000L)
  let managed = @axiom.new_managed_controller(schema, driver, clock~)
  let ctrl = managed.controller
  ctrl.setup()

  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FacUser",
      Map([
        ("id", @axiom.SqlValue::Text("u_fac_1")),
        ("email", @axiom.SqlValue::Text("fac@example.com")),
      ]),
    )
  let _ = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "FacTask",
      Map([
        ("id", @axiom.SqlValue::Text("t_fac_1")),
        ("status", @axiom.SqlValue::Text("open")),
        ("due_at_ms", @axiom.SqlValue::Int(5000L)),
      ]),
    )

  let mut defer_once = true
  ctrl.register_action("FacInternalTick", async fn(wctx, ictx) {
    if defer_once {
      defer_once = false
      wctx.defer_scheduled_trigger(9000L)
    } else {
      let rid = match ictx.payload.get("record_id") {
        Some(@axiom.SqlValue::Text(s)) => s
        _ => "t_fac_1"
      }
      let _ = wctx.update_fact(
        "FacTask",
        @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(rid)),
        Map([("status", @axiom.SqlValue::Text("done"))]),
      )
    }
  })
  ctrl.register_action("FacCloseUser", fn(_wctx, _ictx) { () })

  // External dispatch to Internal interaction fails closed
  let mut denied = false
  try {
    let _ = managed.dispatch(
      "FacInternalTick",
      @axiom.InteractionContext::new(),
    )
  } catch {
    @axiom.RuntimeError::AdmissionDenied(code~, status_hint~, ..) => {
      assert_eq(code, Some("INTERNAL_INTERACTION_FORBIDDEN"))
      assert_eq(status_hint, Some(403))
      denied = true
    }
    err => abort("unexpected error: " + Debug::to_repr(err).to_string())
  }
  assert_true(denied)

  // ManagedRuntime::dispatch_internal succeeds and exposes extract_deferred_trigger_due_at_ms
  let direct_int_res = managed.dispatch_internal(
    "FacInternalTick",
    @axiom.InteractionContext::new(),
    credential=@axiom.InternalDispatchCredential::system("facade_test"),
  )
  assert_eq(
    @axiom.extract_deferred_trigger_due_at_ms(direct_int_res),
    Some(9000L),
  )

  // ScheduledTrigger drain uses Path A deferral -> Rescheduled, then Fires!
  defer_once = true
  let out1 = managed.drain_due_triggers(now_ms=Some(5000L))
  assert_eq(out1.length(), 1)
  match out1[0] {
    @axiom.DrainTriggerOutcome::Rescheduled(next_due_at_ms~, ..) =>
      assert_eq(next_due_at_ms, 9000L)
    other =>
      abort("expected Rescheduled, got " + Debug::to_repr(other).to_string())
  }
  let out2 = managed.drain_due_triggers(now_ms=Some(9000L))
  assert_eq(out2.length(), 1)
  assert_true(out2[0] is @axiom.DrainTriggerOutcome::Fired(..))
  assert_eq(
    managed
    .find_one(
      "FacTask",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("t_fac_1")),
    )
    .unwrap()
    .get("status"),
    Some(@axiom.SqlValue::Text("done")),
  )

  // Declarative auto_erase_subject through facade
  let _ = managed.dispatch(
    "FacCloseUser",
    @axiom.InteractionContext::new(user_id=Some("u_fac_1")),
  )
  assert_true(
    managed.find_one(
      "FacUser",
      @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text("u_fac_1")),
    )
    is None,
  )
}

///|
async test "Facade E2E: PostCommitContext, auto_erase_subject, Internal visibility, and ScheduledTrigger deferral on SQLite and PostgreSQL" {
  let s_drv = @axiom.SqliteDriver::open_memory()
  run_v21_post_commit_internal_defer_facade_e2e(s_drv)
  @axiom.DatabaseDriver::close(s_drv)

  @axiom.with_isolated_pg_db("v21_post_commit_defer_facade", async fn(p_drv) {
    run_v21_post_commit_internal_defer_facade_e2e(p_drv)
  })
}
