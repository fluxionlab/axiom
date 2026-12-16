///|
priv struct BtDirectHookSpy {
  mut before_commit_calls : Int32
  mut after_commit_calls : Int32
  after_commit_op_ids : Array[String]
  after_commit_events : Array[@storage.RecordMutationEvent]
}

///|
fn BtDirectHookSpy::new() -> BtDirectHookSpy {
  {
    before_commit_calls: 0,
    after_commit_calls: 0,
    after_commit_op_ids: [],
    after_commit_events: [],
  }
}

///|
impl @runtime.RuntimeHook for BtDirectHookSpy with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for BtDirectHookSpy with fn requires_full_old_record(
  _self,
  _record_name,
) {
  false
}

///|
impl @runtime.RuntimeHook for BtDirectHookSpy with fn before_commit(
  self,
  _tx,
  _events,
) {
  self.before_commit_calls = self.before_commit_calls + 1
}

///|
impl @runtime.RuntimeHook for BtDirectHookSpy with fn after_commit(
  self,
  op_id,
  events,
) {
  self.after_commit_calls = self.after_commit_calls + 1
  self.after_commit_op_ids.push(op_id)
  for ev in events {
    self.after_commit_events.push(ev)
  }
}

///|
impl @runtime.RuntimeHook for BtDirectHookSpy with fn on_async_scheduled(
  _self,
  _ctx,
  _comp_id,
  _target,
  _host_id,
  _payload,
) {
  ()
}

///|
fn build_bt_direct_hooks_schema() -> @core.Schema raise @core.SchemaError {
  let job = @core.Entity::new("BtDirectJob", properties=[
    @core.Property::string("kind"),
    @core.Property::string(
      "ep_state",
      default_value=Some(
        @core.DefaultValueSpec::Literal(Json::string("queued")),
      ),
    ),
    @core.Property::int(
      "attempt_fence",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @core.Property::int("due_at", nullable=true),
    @core.Property::boolean(
      "expired",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::boolean(false))),
    ),
    @core.Property::string("label"),
    @core.Property::string(
      "secret_token",
      nullable=true,
      sensitivity=@core.FieldSensitivity::Secret,
    ),
  ])
  let tag = @core.Entity::new("BtDirectTag", properties=[
    @core.Property::string("name"),
  ])
  let job_tags = @core.Relation::new(
    name=Some("BtDirectJobTags"),
    source="BtDirectJob",
    target="BtDirectTag",
    source_property="tags",
    target_property="jobs",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("role")],
  )
  let fail_or_create = @core.Interaction::new(
    name="BtFailOrCreateJob",
    action=@core.Action::new("create_job", kind=@core.ActionKind::Create),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "job_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
        @core.PayloadItem::new(
          "should_fail",
          @core.PayloadItemType::Scalar(@core.ScalarType::Boolean),
          required=true,
        ),
      ]),
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let ob_jobs = @core.OutboxSpec::new(
    name="ob_bt_direct_jobs",
    topic="bt.jobs.events",
    source_record="BtDirectJob",
    mutation_types=[
      @core.MutationEventKind::Create,
      @core.MutationEventKind::Update,
      @core.MutationEventKind::Delete,
    ],
    include_old_record=true,
  )
  let ob_job_tags = @core.OutboxSpec::new(
    name="ob_bt_direct_job_tags",
    topic="bt.job_tags.events",
    source_record="BtDirectJobTags",
    mutation_types=[
      @core.MutationEventKind::Create,
      @core.MutationEventKind::Update,
      @core.MutationEventKind::Delete,
    ],
  )
  let ep_job = @core.ExternalProcessSpec::new(
    name="ep_bt_direct_job",
    host_entity="BtDirectJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="bt.jobs.ep.cmd",
    state_property=Some("ep_state"),
    trigger_state=Some("queued"),
    trigger_match=Some(
      @core.BoolExp::atom("kind", @core.MatchOp::Eq(Json::string("ep"))),
    ),
    timeout_ms=Some(5000L),
    on_completed=[
      @core.FieldPatchSpec::new(
        property="ep_state",
        expr=@core.FieldPatchExpr::Literal(Json::string("done")),
      ),
    ],
  )
  let sched_job = @core.ScheduledTriggerSpec::new(
    name="st_bt_direct_job_due",
    host_entity="BtDirectJob",
    due_at_property="due_at",
    fence_property=Some("attempt_fence"),
    match_exp=Some(
      @core.BoolExp::atom("kind", @core.MatchOp::Eq(Json::string("scheduled"))),
    ),
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="expired",
        expr=@core.FieldPatchExpr::Literal(Json::boolean(true)),
      ),
    ],
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "bt_direct_hooks_mod",
      entities=[job, tag],
      relations=[job_tags],
      interactions=[fail_or_create],
      outboxes=[ob_jobs, ob_job_tags],
      external_processes=[ep_job],
      scheduled_triggers=[sched_job],
    ),
  ])
}

///|
async fn run_bt_direct_hooks_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let schema = build_bt_direct_hooks_schema()
  let clock = @runtime.ManualClock::new(initial_ms=1700000000000L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  let outbox = @async_computations.OutboxEngine::new(schema, clock~)
  let ep = @async_computations.ExternalProcessEngine::new(schema, clock~)
  let sched_eng = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
  )
  let spy = BtDirectHookSpy::new()
  outbox.attach(ctrl)
  ep.attach(ctrl)
  sched_eng.attach(ctrl)
  ctrl.register_hook(spy)

  ctrl.register_action("BtFailOrCreateJob", async fn(wctx, ictx) {
    let jid = ictx.payload.get("job_id").unwrap().as_text().unwrap()
    let should_fail = match ictx.payload.get("should_fail") {
      Some(@driver.SqlValue::Bool(b)) => b
      _ => false
    }
    let _ = wctx.create_fact(
      "BtDirectJob",
      Map([
        ("id", @driver.SqlValue::Text(jid)),
        ("kind", @driver.SqlValue::Text("ep")),
        ("label", @driver.SqlValue::Text("via_dispatch")),
      ]),
    )
    if should_fail {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="BtFailOrCreateJob",
        message="intentional dispatch failure inside business transaction",
      )
    }
  })

  ctrl.setup()

  // Seed one record outside BT so we can test direct delete_fact inside BT.
  let _ = ctrl.create_fact(
    "BtDirectJob",
    Map([
      ("id", @driver.SqlValue::Text("j_to_delete")),
      ("kind", @driver.SqlValue::Text("idle")),
      ("label", @driver.SqlValue::Text("pre_existing")),
    ]),
  )
  let outbox_before = outbox.list_entries(driver, topic=Some("bt.jobs.events"))
  assert_eq(outbox_before.length(), 1)
  spy.after_commit_op_ids.clear()
  spy.after_commit_events.clear()

  // 1. Direct fact & relation writes inside run_in_business_transaction must atomically trigger
  //    OutboxSpec, ExternalProcessSpec (Phase 1 attempt_fence + Phase 2 outbox/timeout),
  //    ScheduledTriggerSpec, and redacted after_commit.
  let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_direct_all"),
    async fn(bt) {
      let _ = bt.create_fact(
        "BtDirectJob",
        Map([
          ("id", @driver.SqlValue::Text("j_ep")),
          ("kind", @driver.SqlValue::Text("ep")),
          ("label", @driver.SqlValue::Text("ep_direct")),
          ("secret_token", @driver.SqlValue::Text("top_secret_direct_123")),
        ]),
      )
      let _ = bt.create_fact(
        "BtDirectJob",
        Map([
          ("id", @driver.SqlValue::Text("j_sched")),
          ("kind", @driver.SqlValue::Text("scheduled")),
          ("due_at", @driver.SqlValue::Int(1700000010000L)),
          ("label", @driver.SqlValue::Text("sched_v1")),
        ]),
      )
      let _ = bt.update_fact(
        "BtDirectJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("j_sched")),
        Map([("label", @driver.SqlValue::Text("sched_v2"))]),
      )
      let _ = bt.delete_fact(
        "BtDirectJob",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("j_to_delete")),
      )
      let _ = bt.create_fact(
        "BtDirectTag",
        Map([
          ("id", @driver.SqlValue::Text("tag_1")),
          ("name", @driver.SqlValue::Text("urgent")),
        ]),
      )
      let link = bt.create_relation(
        "BtDirectJobTags",
        "j_ep",
        "tag_1",
        properties=Map([("role", @driver.SqlValue::Text("primary"))]),
      )
      let link_id = link.id().unwrap()
      let _ = bt.update_relation(
        "BtDirectJobTags",
        link_id,
        Map([("role", @driver.SqlValue::Text("secondary"))]),
      )
      let _ = bt.delete_relation("BtDirectJobTags", "j_ep", "tag_1")
    },
  )

  // Verify ExternalProcessSpec ran Phase 1 (attempt_fence -> 1) and Phase 2 (command outbox + timeout trigger)
  let j_ep_rec = ctrl
    .find_one(
      "BtDirectJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("j_ep")),
    )
    .unwrap()
  assert_eq(j_ep_rec.get("attempt_fence"), Some(@driver.SqlValue::Int(1L)))

  let ep_cmds = outbox.list_entries(driver, topic=Some("bt.jobs.ep.cmd"))
  assert_eq(ep_cmds.length(), 1)
  assert_eq(ep_cmds[0].record_id, "j_ep")

  let ep_timeouts = sched_eng.list_triggers(
    driver,
    trigger_kind=Some(
      @async_computations.ScheduledTriggerKind::ExternalProcessTimeout,
    ),
  )
  assert_eq(ep_timeouts.length(), 1)
  assert_eq(ep_timeouts[0].record_id, "j_ep")
  assert_eq(ep_timeouts[0].generation_fence, 1L)

  // Verify ScheduledTriggerSpec persisted atomically for j_sched
  let spec_triggers = sched_eng.list_triggers(
    driver,
    trigger_kind=Some(@async_computations.ScheduledTriggerKind::Spec),
    spec_name=Some("st_bt_direct_job_due"),
  )
  assert_eq(spec_triggers.length(), 1)
  assert_eq(spec_triggers[0].record_id, "j_sched")
  assert_eq(spec_triggers[0].due_at_ms, 1700000010000L)

  // Verify OutboxSpec persisted for BtDirectJob direct create/update/delete + Phase 1 fence update
  let job_ob = outbox.list_entries(driver, topic=Some("bt.jobs.events"))
  let mut has_j_ep_create = false
  let mut has_j_sched_update = false
  let mut has_j_del_delete = false
  for entry in job_ob {
    if entry.record_id == "j_ep" && entry.mutation_kind == "create" {
      has_j_ep_create = true
      assert_true(!entry.payload.stringify().contains("top_secret_direct_123"))
    }
    if entry.record_id == "j_sched" && entry.mutation_kind == "update" {
      has_j_sched_update = true
    }
    if entry.record_id == "j_to_delete" && entry.mutation_kind == "delete" {
      has_j_del_delete = true
    }
  }
  assert_true(has_j_ep_create)
  assert_true(has_j_sched_update)
  assert_true(has_j_del_delete)

  // Verify relation OutboxSpec persisted for create_relation / update_relation / delete_relation
  let tag_ob = outbox.list_entries(driver, topic=Some("bt.job_tags.events"))
  assert_eq(tag_ob.length(), 3)
  assert_eq(tag_ob[0].mutation_kind, "create")
  assert_eq(tag_ob[1].mutation_kind, "update")
  assert_eq(tag_ob[2].mutation_kind, "delete")

  // Verify after_commit received redacted direct_events with op_id == options.name
  assert_true(spy.after_commit_op_ids.contains("bt_direct_all"))
  for ev in spy.after_commit_events {
    match ev.record {
      Some(r) =>
        assert_true(
          r.get("secret_token") !=
          Some(@driver.SqlValue::Text("top_secret_direct_123")),
        )
      None => ()
    }
  }

  // 2. Mixed direct write + failed bt.dispatch (Continue mode -> SAVEPOINT rollback):
  //    failed bt.dispatch must NOT leak Outbox/ExternalProcess/ScheduledTrigger nor wipe surviving direct writes.
  let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(
      name="bt_mixed_continue",
      on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
    ),
    async fn(bt) {
      let _ = bt.create_fact(
        "BtDirectJob",
        Map([
          ("id", @driver.SqlValue::Text("j_survive")),
          ("kind", @driver.SqlValue::Text("ep")),
          ("label", @driver.SqlValue::Text("surviving_direct")),
        ]),
      )
      let failed_res = bt.dispatch(
        "BtFailOrCreateJob",
        @runtime.InteractionContext::new(
          payload=Map([
            ("job_id", @driver.SqlValue::Text("j_failed_disp")),
            ("should_fail", @driver.SqlValue::Bool(true)),
          ]),
        ),
      )
      assert_true(failed_res.error is Some(_))
      let ok_res = bt.dispatch(
        "BtFailOrCreateJob",
        @runtime.InteractionContext::new(
          payload=Map([
            ("job_id", @driver.SqlValue::Text("j_ok_disp")),
            ("should_fail", @driver.SqlValue::Bool(false)),
          ]),
        ),
      )
      assert_true(ok_res.error is None)
    },
  )

  assert_eq(
    ctrl.find_one(
      "BtDirectJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("j_failed_disp")),
    ),
    None,
  )
  let j_survive = ctrl
    .find_one(
      "BtDirectJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("j_survive")),
    )
    .unwrap()
  assert_eq(j_survive.get("attempt_fence"), Some(@driver.SqlValue::Int(1L)))
  let j_ok_disp = ctrl
    .find_one(
      "BtDirectJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("j_ok_disp")),
    )
    .unwrap()
  assert_eq(j_ok_disp.get("attempt_fence"), Some(@driver.SqlValue::Int(1L)))

  let ep_cmds_after_mixed = outbox.list_entries(
    driver,
    topic=Some("bt.jobs.ep.cmd"),
  )
  let ep_cmd_ids = ep_cmds_after_mixed.map(fn(e) { e.record_id })
  assert_true(ep_cmd_ids.contains("j_survive"))
  assert_true(ep_cmd_ids.contains("j_ok_disp"))
  assert_true(!ep_cmd_ids.contains("j_failed_disp"))

  // 3. Outer business transaction rollback leaves ZERO Outbox / ExternalProcess / ScheduledTrigger rows.
  let ob_count_before_rb = outbox
    .list_entries(driver, topic=Some("bt.jobs.events"))
    .length()
  let ep_count_before_rb = outbox
    .list_entries(driver, topic=Some("bt.jobs.ep.cmd"))
    .length()
  let trig_count_before_rb = sched_eng.list_triggers(driver).length()
  let ac_count_before_rb = spy.after_commit_calls
  let rb_err : String = try {
    let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(name="bt_outer_rb_direct"),
      async fn(bt) {
        let _ = bt.create_fact(
          "BtDirectJob",
          Map([
            ("id", @driver.SqlValue::Text("j_outer_rb")),
            ("kind", @driver.SqlValue::Text("ep")),
            ("label", @driver.SqlValue::Text("must_rollback")),
          ]),
        )
        let _ = bt.create_fact(
          "BtDirectJob",
          Map([
            ("id", @driver.SqlValue::Text("j_outer_rb_sched")),
            ("kind", @driver.SqlValue::Text("scheduled")),
            ("due_at", @driver.SqlValue::Int(1700000020000L)),
            ("label", @driver.SqlValue::Text("must_rollback_sched")),
          ]),
        )
        raise @runtime.RuntimeError::ActionFailed(
          interaction="bt_outer_rb_direct",
          message="intentional outer rollback",
        )
      },
    )
    "NO_ERROR"
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => "ROLLED_BACK"
    other => {
      let generic : Error = other
      "OTHER:" + generic.to_string()
    }
  }
  assert_eq(rb_err, "ROLLED_BACK")
  assert_eq(
    outbox.list_entries(driver, topic=Some("bt.jobs.events")).length(),
    ob_count_before_rb,
  )
  assert_eq(
    outbox.list_entries(driver, topic=Some("bt.jobs.ep.cmd")).length(),
    ep_count_before_rb,
  )
  assert_eq(sched_eng.list_triggers(driver).length(), trig_count_before_rb)
  assert_eq(spy.after_commit_calls, ac_count_before_rb)
}

///|
fn build_atomic_baseline_schema() -> @core.Schema raise @core.SchemaError {
  let ledger_task = @core.Entity::new("AtomicLedgerTask", properties=[
    @core.Property::string("status"),
    @core.Property::int("balance"),
    @core.Property::int("fence"),
    @core.Property::int("due_at"),
    @core.Property::boolean(
      "expired",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::boolean(false))),
    ),
    @core.Property::string("note"),
  ])
  // BlindTask has NO `include_old_record` OutboxSpec, so Pass 3 chooses BlindSetUpdate/MinimalColumnProjection
  // unless atomic_* baseline forces FullSnapshot!
  let blind_task = @core.Entity::new("AtomicBlindTask", properties=[
    @core.Property::string("status"),
    @core.Property::int("fence"),
    @core.Property::int("due_at"),
    @core.Property::boolean(
      "expired",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::boolean(false))),
    ),
    @core.Property::string("note"),
  ])
  let inc_and_update = @core.Interaction::new(
    name="AtomicIncAndUpdate",
    action=@core.Action::new("inc_update", kind=@core.ActionKind::Update),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "task_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
        @core.PayloadItem::new(
          "blind_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let cas_and_update = @core.Interaction::new(
    name="AtomicCasAndUpdate",
    action=@core.Action::new("cas_update", kind=@core.ActionKind::Update),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "task_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
        @core.PayloadItem::new(
          "expected_fence",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
          required=true,
        ),
        @core.PayloadItem::new(
          "next_fence",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
          required=true,
        ),
      ]),
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let ob_ledger = @core.OutboxSpec::new(
    name="ob_atomic_ledger_upd",
    topic="atomic.ledger.updated",
    source_record="AtomicLedgerTask",
    mutation_types=[@core.MutationEventKind::Update],
    include_old_record=true,
  )
  let st_ledger = @core.ScheduledTriggerSpec::new(
    name="st_atomic_ledger_due",
    host_entity="AtomicLedgerTask",
    due_at_property="due_at",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::atom("status", @core.MatchOp::Eq(Json::string("active"))),
    ),
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="expired",
        expr=@core.FieldPatchExpr::Literal(Json::boolean(true)),
      ),
    ],
  )
  let st_blind = @core.ScheduledTriggerSpec::new(
    name="st_atomic_blind_due",
    host_entity="AtomicBlindTask",
    due_at_property="due_at",
    fence_property=Some("fence"),
    match_exp=Some(
      @core.BoolExp::atom("status", @core.MatchOp::Eq(Json::string("active"))),
    ),
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="expired",
        expr=@core.FieldPatchExpr::Literal(Json::boolean(true)),
      ),
    ],
  )
  @core.Schema::compile([
    @core.SchemaModule::new(
      "atomic_baseline_mod",
      entities=[ledger_task, blind_task],
      interactions=[inc_and_update, cas_and_update],
      outboxes=[ob_ledger],
      scheduled_triggers=[st_ledger, st_blind],
    ),
  ])
}

///|
fn read_json_int(obj : Json, key : String) -> Int64? {
  match obj {
    Object(m) =>
      match m.get(key) {
        Some(Number(n, ..)) => Some(n.to_int64())
        _ => None
      }
    _ => None
  }
}

///|
fn read_json_str(obj : Json, key : String) -> String? {
  match obj {
    Object(m) =>
      match m.get(key) {
        Some(String(s)) => Some(s)
        _ => None
      }
    _ => None
  }
}

///|
async fn run_atomic_baseline_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let schema = build_atomic_baseline_schema()
  // Confirm AtomicBlindTask has requires_full_old_record_snapshot == false (BlindSetUpdate/MinimalColumnProjection eligible)
  assert_eq(
    schema.plan().find_record_plan("AtomicBlindTask").unwrap().requires_full_old_record_snapshot,
    false,
  )
  let clock = @runtime.ManualClock::new(initial_ms=1700000000000L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  let outbox = @async_computations.OutboxEngine::new(schema, clock~)
  let sched_eng = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
  )
  outbox.attach(ctrl)
  sched_eng.attach(ctrl)

  ctrl.register_action("AtomicIncAndUpdate", async fn(wctx, ictx) {
    let tid = ictx.payload.get("task_id").unwrap().as_text().unwrap()
    let bid = ictx.payload.get("blind_id").unwrap().as_text().unwrap()
    let _ = wctx.atomic_increment(
      @storage.AtomicTarget::RecordField(
        entity="AtomicLedgerTask",
        record_id=tid,
        property="balance",
      ),
      @driver.SqlValue::Int(50L),
    )
    let _ = wctx.atomic_increment(
      @storage.AtomicTarget::RecordField(
        entity="AtomicLedgerTask",
        record_id=tid,
        property="fence",
      ),
      @driver.SqlValue::Int(1L),
    )
    // First update_fact only touches unrelated `note`, must still receive pre-tx baseline (balance=100, fence=1)
    let _ = wctx.update_fact(
      "AtomicLedgerTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
      Map([("note", @driver.SqlValue::Text("step_1"))]),
    )
    // Second update_fact in same tx must see post-step_1 state (balance=150, fence=2, note="step_1") as old_record!
    let _ = wctx.update_fact(
      "AtomicLedgerTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
      Map([("note", @driver.SqlValue::Text("step_2"))]),
    )
    // On AtomicBlindTask (PlanDriven without include_old_record): atomic_increment(fence) + update_fact(note)
    // must override BlindSetUpdate/MinimalColumnProjection and re-arm ScheduledTriggerSpec!
    let _ = wctx.atomic_increment(
      @storage.AtomicTarget::RecordField(
        entity="AtomicBlindTask",
        record_id=bid,
        property="fence",
      ),
      @driver.SqlValue::Int(1L),
    )
    let _ = wctx.update_fact(
      "AtomicBlindTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bid)),
      Map([("note", @driver.SqlValue::Text("blind_step_1"))]),
    )
  })

  ctrl.register_action("AtomicCasAndUpdate", async fn(wctx, ictx) {
    let tid = ictx.payload.get("task_id").unwrap().as_text().unwrap()
    let expected = ictx.payload.get("expected_fence").unwrap()
    let next = ictx.payload.get("next_fence").unwrap()
    let ok = wctx.atomic_compare_and_set(
      @storage.AtomicTarget::RecordField(
        entity="AtomicLedgerTask",
        record_id=tid,
        property="fence",
      ),
      expected,
      next,
    )
    let note_val = if ok { "cas_ok" } else { "cas_miss" }
    let _ = wctx.update_fact(
      "AtomicLedgerTask",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
      Map([("note", @driver.SqlValue::Text(note_val))]),
    )
  })

  ctrl.setup()

  // Seed initial records for ActionWriteContext test
  let _ = ctrl.create_fact(
    "AtomicLedgerTask",
    Map([
      ("id", @driver.SqlValue::Text("awc_t1")),
      ("status", @driver.SqlValue::Text("active")),
      ("balance", @driver.SqlValue::Int(100L)),
      ("fence", @driver.SqlValue::Int(1L)),
      ("due_at", @driver.SqlValue::Int(1700000010000L)),
      ("note", @driver.SqlValue::Text("init")),
    ]),
  )
  let _ = ctrl.create_fact(
    "AtomicBlindTask",
    Map([
      ("id", @driver.SqlValue::Text("awc_b1")),
      ("status", @driver.SqlValue::Text("active")),
      ("fence", @driver.SqlValue::Int(1L)),
      ("due_at", @driver.SqlValue::Int(1700000010000L)),
      ("note", @driver.SqlValue::Text("init")),
    ]),
  )

  // Verify initial triggers have generation_fence == 1
  let awc_l_trig0 = sched_eng
    .find_trigger_by_key(driver, "spec:st_atomic_ledger_due:awc_t1")
    .unwrap()
  assert_eq(awc_l_trig0.generation_fence, 1L)
  let awc_b_trig0 = sched_eng
    .find_trigger_by_key(driver, "spec:st_atomic_blind_due:awc_b1")
    .unwrap()
  assert_eq(awc_b_trig0.generation_fence, 1L)

  // 1. ActionWriteContext: atomic_increment + 2x update_fact (and BlindTask re-arm)
  let disp_res = ctrl.dispatch(
    "AtomicIncAndUpdate",
    @runtime.InteractionContext::new(
      payload=Map([
        ("task_id", @driver.SqlValue::Text("awc_t1")),
        ("blind_id", @driver.SqlValue::Text("awc_b1")),
      ]),
    ),
  )
  assert_true(disp_res.error is None)

  // Check emitted Update events on AtomicLedgerTask:
  let awc_upd_events = disp_res.mutations.filter(fn(ev) {
    ev.record_name == "AtomicLedgerTask" &&
    ev.kind == @core.MutationEventKind::Update
  })
  assert_eq(awc_upd_events.length(), 2)
  // Event 0: old_record must be pre-tx baseline (balance=100, fence=1, note="init") and changed_keys includes balance & fence
  let ev0_old = awc_upd_events[0].old_record.unwrap()
  assert_eq(ev0_old.get("balance"), Some(@driver.SqlValue::Int(100L)))
  assert_eq(ev0_old.get("fence"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(ev0_old.get("note"), Some(@driver.SqlValue::Text("init")))
  assert_true(awc_upd_events[0].changed_keys.contains("balance"))
  assert_true(awc_upd_events[0].changed_keys.contains("fence"))
  assert_true(awc_upd_events[0].changed_keys.contains("note"))
  // Event 1: baseline already consumed -> old_record must be post-step_1 (balance=150, fence=2, note="step_1")
  let ev1_old = awc_upd_events[1].old_record.unwrap()
  assert_eq(ev1_old.get("balance"), Some(@driver.SqlValue::Int(150L)))
  assert_eq(ev1_old.get("fence"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(ev1_old.get("note"), Some(@driver.SqlValue::Text("step_1")))

  // Check Outbox entries for awc_t1 carry exact old_record snapshots
  let ob_entries = outbox
    .list_entries(driver, topic=Some("atomic.ledger.updated"))
    .filter(fn(e) { e.record_id == "awc_t1" })
  assert_eq(ob_entries.length(), 2)
  assert_eq(
    read_json_int(ob_entries[0].old_record.unwrap(), "balance"),
    Some(100L),
  )
  assert_eq(read_json_int(ob_entries[0].old_record.unwrap(), "fence"), Some(1L))
  assert_eq(
    read_json_str(ob_entries[0].old_record.unwrap(), "note"),
    Some("init"),
  )
  assert_eq(read_json_int(ob_entries[0].payload, "balance"), Some(150L))
  assert_eq(read_json_int(ob_entries[0].payload, "fence"), Some(2L))
  assert_eq(
    read_json_int(ob_entries[1].old_record.unwrap(), "balance"),
    Some(150L),
  )
  assert_eq(read_json_int(ob_entries[1].old_record.unwrap(), "fence"), Some(2L))
  assert_eq(
    read_json_str(ob_entries[1].old_record.unwrap(), "note"),
    Some("step_1"),
  )

  // Check ScheduledTriggerSpec re-armed to generation_fence == 2 on BOTH AtomicLedgerTask AND AtomicBlindTask!
  let awc_l_trig1 = sched_eng
    .find_trigger_by_key(driver, "spec:st_atomic_ledger_due:awc_t1")
    .unwrap()
  assert_eq(awc_l_trig1.generation_fence, 2L)
  let awc_b_trig1 = sched_eng
    .find_trigger_by_key(driver, "spec:st_atomic_blind_due:awc_b1")
    .unwrap()
  assert_eq(awc_b_trig1.generation_fence, 2L)

  // 2. ActionWriteContext: failed CAS (returns false) must NOT pollute changed_keys or record baseline;
  //    successful CAS (returns true) MUST preserve pre-CAS baseline and re-arm trigger to fence=5.
  let cas_miss_res = ctrl.dispatch(
    "AtomicCasAndUpdate",
    @runtime.InteractionContext::new(
      payload=Map([
        ("task_id", @driver.SqlValue::Text("awc_t1")),
        ("expected_fence", @driver.SqlValue::Int(999L)),
        ("next_fence", @driver.SqlValue::Int(1000L)),
      ]),
    ),
  )
  let miss_upds = cas_miss_res.mutations.filter(fn(ev) {
    ev.record_name == "AtomicLedgerTask" &&
    ev.kind == @core.MutationEventKind::Update
  })
  assert_eq(miss_upds.length(), 1)
  assert_true(!miss_upds[0].changed_keys.contains("fence"))
  assert_eq(
    sched_eng
    .find_trigger_by_key(driver, "spec:st_atomic_ledger_due:awc_t1")
    .unwrap().generation_fence,
    2L,
  )

  let cas_ok_res = ctrl.dispatch(
    "AtomicCasAndUpdate",
    @runtime.InteractionContext::new(
      payload=Map([
        ("task_id", @driver.SqlValue::Text("awc_t1")),
        ("expected_fence", @driver.SqlValue::Int(2L)),
        ("next_fence", @driver.SqlValue::Int(5L)),
      ]),
    ),
  )
  let ok_upds = cas_ok_res.mutations.filter(fn(ev) {
    ev.record_name == "AtomicLedgerTask" &&
    ev.kind == @core.MutationEventKind::Update
  })
  assert_eq(ok_upds.length(), 1)
  assert_eq(
    ok_upds[0].old_record.unwrap().get("fence"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    ok_upds[0].record.unwrap().get("fence"),
    Some(@driver.SqlValue::Int(5L)),
  )
  assert_true(ok_upds[0].changed_keys.contains("fence"))
  assert_eq(
    sched_eng
    .find_trigger_by_key(driver, "spec:st_atomic_ledger_due:awc_t1")
    .unwrap().generation_fence,
    5L,
  )

  // 3. BusinessTransactionScope: atomic_increment + atomic_compare_and_set + 2x update_fact
  //    plus BlindTask re-arm!
  let _ = ctrl.create_fact(
    "AtomicLedgerTask",
    Map([
      ("id", @driver.SqlValue::Text("bt_t1")),
      ("status", @driver.SqlValue::Text("active")),
      ("balance", @driver.SqlValue::Int(200L)),
      ("fence", @driver.SqlValue::Int(10L)),
      ("due_at", @driver.SqlValue::Int(1700000010000L)),
      ("note", @driver.SqlValue::Text("bt_init")),
    ]),
  )
  let _ = ctrl.create_fact(
    "AtomicBlindTask",
    Map([
      ("id", @driver.SqlValue::Text("bt_b1")),
      ("status", @driver.SqlValue::Text("active")),
      ("fence", @driver.SqlValue::Int(10L)),
      ("due_at", @driver.SqlValue::Int(1700000010000L)),
      ("note", @driver.SqlValue::Text("bt_blind_init")),
    ]),
  )

  let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_atomic_baseline"),
    async fn(bt) {
      let _ = bt.atomic_increment(
        @storage.AtomicTarget::RecordField(
          entity="AtomicLedgerTask",
          record_id="bt_t1",
          property="balance",
        ),
        @driver.SqlValue::Int(75L),
      )
      let cas_ok = bt.atomic_compare_and_set(
        @storage.AtomicTarget::RecordField(
          entity="AtomicLedgerTask",
          record_id="bt_t1",
          property="fence",
        ),
        @driver.SqlValue::Int(10L),
        @driver.SqlValue::Int(11L),
      )
      assert_true(cas_ok)
      let _ = bt.update_fact(
        "AtomicLedgerTask",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_t1")),
        Map([("note", @driver.SqlValue::Text("bt_step_1"))]),
      )
      // Second update_fact in same BT must see post-bt_step_1 snapshot (baseline consumed)
      let _ = bt.update_fact(
        "AtomicLedgerTask",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_t1")),
        Map([("note", @driver.SqlValue::Text("bt_step_2"))]),
      )
      // BlindTask inside BT
      let _ = bt.atomic_increment(
        @storage.AtomicTarget::RecordField(
          entity="AtomicBlindTask",
          record_id="bt_b1",
          property="fence",
        ),
        @driver.SqlValue::Int(2L),
      )
      let _ = bt.update_fact(
        "AtomicBlindTask",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_b1")),
        Map([("note", @driver.SqlValue::Text("bt_blind_step_1"))]),
      )
    },
  )

  let bt_ob_entries = outbox
    .list_entries(driver, topic=Some("atomic.ledger.updated"))
    .filter(fn(e) { e.record_id == "bt_t1" })
  assert_eq(bt_ob_entries.length(), 2)
  assert_eq(
    read_json_int(bt_ob_entries[0].old_record.unwrap(), "balance"),
    Some(200L),
  )
  assert_eq(
    read_json_int(bt_ob_entries[0].old_record.unwrap(), "fence"),
    Some(10L),
  )
  assert_eq(
    read_json_str(bt_ob_entries[0].old_record.unwrap(), "note"),
    Some("bt_init"),
  )
  assert_eq(read_json_int(bt_ob_entries[0].payload, "balance"), Some(275L))
  assert_eq(read_json_int(bt_ob_entries[0].payload, "fence"), Some(11L))
  assert_eq(
    read_json_int(bt_ob_entries[1].old_record.unwrap(), "balance"),
    Some(275L),
  )
  assert_eq(
    read_json_int(bt_ob_entries[1].old_record.unwrap(), "fence"),
    Some(11L),
  )
  assert_eq(
    read_json_str(bt_ob_entries[1].old_record.unwrap(), "note"),
    Some("bt_step_1"),
  )

  assert_eq(
    sched_eng
    .find_trigger_by_key(driver, "spec:st_atomic_ledger_due:bt_t1")
    .unwrap().generation_fence,
    11L,
  )
  assert_eq(
    sched_eng
    .find_trigger_by_key(driver, "spec:st_atomic_blind_due:bt_b1")
    .unwrap().generation_fence,
    12L,
  )

  // 4. Fired trigger re-arm on AtomicBlindTask (requires_full_old_record_snapshot == false):
  //    Drain to Fired -> failed CAS + update_fact(note) keeps Fired -> successful atomic_increment(fence) + update_fact(note) re-arms to Pending!
  clock.advance(20000L)
  let drained = sched_eng.drain_due_triggers(ctrl)
  assert_true(drained.length() > 0)
  let fired_blind = sched_eng
    .find_trigger_by_key(driver, "spec:st_atomic_blind_due:bt_b1")
    .unwrap()
  assert_eq(
    fired_blind.status,
    @async_computations.ScheduledTriggerStatus::Fired,
  )

  // Failed CAS + unrelated note update must NOT spuriously resurrect a Fired trigger
  let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_blind_failed_cas"),
    async fn(bt) {
      let ok = bt.atomic_compare_and_set(
        @storage.AtomicTarget::RecordField(
          entity="AtomicBlindTask",
          record_id="bt_b1",
          property="fence",
        ),
        @driver.SqlValue::Int(999L),
        @driver.SqlValue::Int(1000L),
      )
      assert_eq(ok, false)
      let _ = bt.update_fact(
        "AtomicBlindTask",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_b1")),
        Map([("note", @driver.SqlValue::Text("still_fired"))]),
      )
    },
  )
  assert_eq(
    sched_eng
    .find_trigger_by_key(driver, "spec:st_atomic_blind_due:bt_b1")
    .unwrap().status,
    @async_computations.ScheduledTriggerStatus::Fired,
  )

  // Successful atomic_increment(fence) + unrelated note update MUST override BlindSetUpdate and re-arm Fired -> Pending!
  let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_blind_rearm_fired"),
    async fn(bt) {
      let _ = bt.atomic_increment(
        @storage.AtomicTarget::RecordField(
          entity="AtomicBlindTask",
          record_id="bt_b1",
          property="fence",
        ),
        @driver.SqlValue::Int(1L),
      )
      let _ = bt.update_fact(
        "AtomicBlindTask",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("bt_b1")),
        Map([("note", @driver.SqlValue::Text("rearmed_now"))]),
      )
    },
  )
  let rearmed_blind = sched_eng
    .find_trigger_by_key(driver, "spec:st_atomic_blind_due:bt_b1")
    .unwrap()
  assert_eq(
    rearmed_blind.status,
    @async_computations.ScheduledTriggerStatus::Pending,
  )
  assert_eq(rearmed_blind.generation_fence, 13L)
}

///|
async fn run_bt_with_savepoint_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let job = @core.Entity::new("SpJob", properties=[
    @core.Property::string("kind"),
    @core.Property::string(
      "ep_state",
      default_value=Some(
        @core.DefaultValueSpec::Literal(Json::string("queued")),
      ),
    ),
    @core.Property::int(
      "attempt_fence",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
    ),
    @core.Property::int("due_at", nullable=true),
    @core.Property::boolean(
      "expired",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::boolean(false))),
    ),
  ])
  let acct = @core.Entity::new("SpAccount", properties=[
    @core.Property::int("balance"),
    @core.Property::int("fence"),
    @core.Property::string("note"),
  ])
  let create_sp_job = @core.Interaction::new(
    name="CreateSpJob",
    action=@core.Action::new("create_sp_job", kind=@core.ActionKind::Create),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "job_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
    visibility=@core.InteractionVisibility::Public,
  )
  let ob_job = @core.OutboxSpec::new(
    name="ob_sp_job",
    topic="sp.jobs.events",
    source_record="SpJob",
    mutation_types=[@core.MutationEventKind::Create],
  )
  let ob_acct = @core.OutboxSpec::new(
    name="ob_sp_acct",
    topic="sp.acct.updated",
    source_record="SpAccount",
    mutation_types=[@core.MutationEventKind::Update],
    include_old_record=true,
  )
  let ep_job = @core.ExternalProcessSpec::new(
    name="ep_sp_job",
    host_entity="SpJob",
    attempt_fence_property="attempt_fence",
    outbox_topic="sp.jobs.ep.cmd",
    state_property=Some("ep_state"),
    trigger_state=Some("queued"),
    trigger_match=Some(
      @core.BoolExp::atom("kind", @core.MatchOp::Eq(Json::string("ep"))),
    ),
    timeout_ms=Some(5000L),
    on_completed=[
      @core.FieldPatchSpec::new(
        property="ep_state",
        expr=@core.FieldPatchExpr::Literal(Json::string("done")),
      ),
    ],
  )
  let st_job = @core.ScheduledTriggerSpec::new(
    name="st_sp_job_due",
    host_entity="SpJob",
    due_at_property="due_at",
    fence_property=Some("attempt_fence"),
    match_exp=Some(
      @core.BoolExp::atom("kind", @core.MatchOp::Eq(Json::string("scheduled"))),
    ),
    on_due_patches=[
      @core.FieldPatchSpec::new(
        property="expired",
        expr=@core.FieldPatchExpr::Literal(Json::boolean(true)),
      ),
    ],
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "sp_savepoint_mod",
      entities=[job, acct],
      interactions=[create_sp_job],
      outboxes=[ob_job, ob_acct],
      external_processes=[ep_job],
      scheduled_triggers=[st_job],
    ),
  ])
  let clock = @runtime.ManualClock::new(initial_ms=1700000000000L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  let outbox = @async_computations.OutboxEngine::new(schema, clock~)
  let ep = @async_computations.ExternalProcessEngine::new(schema, clock~)
  let sched_eng = @async_computations.ScheduledTriggerEngine::new(
    schema,
    clock~,
  )
  let spy = BtDirectHookSpy::new()
  outbox.attach(ctrl)
  ep.attach(ctrl)
  sched_eng.attach(ctrl)
  ctrl.register_hook(spy)

  let post_commit_fired : Array[String] = []
  ctrl.register_action("CreateSpJob", async fn(wctx, ictx) {
    let jid = ictx.payload.get("job_id").unwrap().as_text().unwrap()
    let _ = wctx.create_fact(
      "SpJob",
      Map([
        ("id", @driver.SqlValue::Text(jid)),
        ("kind", @driver.SqlValue::Text("ep")),
      ]),
    )
  })
  ctrl.register_post_commit("CreateSpJob", fn(pc_ctx) {
    let jid = pc_ctx.interaction_ctx.payload
      .get("job_id")
      .unwrap()
      .as_text()
      .unwrap()
    post_commit_fired.push(jid)
    None
  })
  ctrl.setup()

  let _ = ctrl.create_fact(
    "SpAccount",
    Map([
      ("id", @driver.SqlValue::Text("sp_a1")),
      ("balance", @driver.SqlValue::Int(500L)),
      ("fence", @driver.SqlValue::Int(1L)),
      ("note", @driver.SqlValue::Text("init")),
    ]),
  )
  let _ = ctrl.create_fact(
    "SpAccount",
    Map([
      ("id", @driver.SqlValue::Text("sp_a2")),
      ("balance", @driver.SqlValue::Int(800L)),
      ("fence", @driver.SqlValue::Int(1L)),
      ("note", @driver.SqlValue::Text("init")),
    ]),
  )
  spy.after_commit_events.clear()

  let bt_res : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_with_savepoint_test"),
    async fn(bt) {
      // Surviving outer direct write + outer atomic_increment on sp_a1
      let _ = bt.create_fact(
        "SpJob",
        Map([
          ("id", @driver.SqlValue::Text("sp_outer_ok")),
          ("kind", @driver.SqlValue::Text("ep")),
        ]),
      )
      let _ = bt.atomic_increment(
        @storage.AtomicTarget::RecordField(
          entity="SpAccount",
          record_id="sp_a1",
          property="balance",
        ),
        @driver.SqlValue::Int(30L),
      )

      // Rolled-back savepoint: creates direct EP job, ScheduledTrigger job, succeeds a bt.dispatch,
      // mutates & consumes sp_a1 baseline, creates phantom sp_a2 baseline, then fails!
      let sp_err : String = try {
        let _ : Unit = bt.with_savepoint(async fn(sp) {
          let _ = sp.create_fact(
            "SpJob",
            Map([
              ("id", @driver.SqlValue::Text("sp_rb_ep")),
              ("kind", @driver.SqlValue::Text("ep")),
            ]),
          )
          let _ = sp.create_fact(
            "SpJob",
            Map([
              ("id", @driver.SqlValue::Text("sp_rb_sched")),
              ("kind", @driver.SqlValue::Text("scheduled")),
              ("due_at", @driver.SqlValue::Int(1700000015000L)),
            ]),
          )
          let _ = sp.dispatch(
            "CreateSpJob",
            @runtime.InteractionContext::new(
              payload=Map([("job_id", @driver.SqlValue::Text("sp_rb_disp"))]),
            ),
          )
          // Mutate & consume sp_a1 baseline inside savepoint, plus add phantom sp_a2 baseline
          let _ = sp.atomic_increment(
            @storage.AtomicTarget::RecordField(
              entity="SpAccount",
              record_id="sp_a1",
              property="fence",
            ),
            @driver.SqlValue::Int(9L),
          )
          let _ = sp.update_fact(
            "SpAccount",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sp_a1")),
            Map([("note", @driver.SqlValue::Text("consumed_in_sp"))]),
          )
          let _ = sp.atomic_increment(
            @storage.AtomicTarget::RecordField(
              entity="SpAccount",
              record_id="sp_a2",
              property="balance",
            ),
            @driver.SqlValue::Int(99L),
          )
          raise @runtime.RuntimeError::ActionFailed(
            interaction="sp_rollback",
            message="rollback savepoint intentionally",
          )
        })
        "NO_ERROR"
      } catch {
        @runtime.RuntimeError::ActionFailed(..) => "SP_ROLLED_BACK"
        other => {
          let generic : Error = other
          "OTHER:" + generic.to_string()
        }
      }
      assert_eq(sp_err, "SP_ROLLED_BACK")

      // Succeeding savepoint preserves writes & triggers
      let _ : Unit = bt.with_savepoint(async fn(sp) {
        let _ = sp.create_fact(
          "SpJob",
          Map([
            ("id", @driver.SqlValue::Text("sp_commit_ok")),
            ("kind", @driver.SqlValue::Text("ep")),
          ]),
        )
      })

      // After savepoint rollback, sp_a1's pre-savepoint baseline (balance=500, fence=1, fields=["balance"])
      // MUST be restored intact (not consumed and without "fence"!), and sp_a2's phantom baseline MUST be gone!
      let _ = bt.update_fact(
        "SpAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sp_a1")),
        Map([("note", @driver.SqlValue::Text("outer_final"))]),
      )
      let _ = bt.update_fact(
        "SpAccount",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sp_a2")),
        Map([("note", @driver.SqlValue::Text("a2_final"))]),
      )
    },
  )

  // Rolled-back bt.dispatch inside with_savepoint must NOT run post_commit or appear in dispatch_results
  assert_eq(bt_res.dispatch_results.length(), 0)
  assert_eq(post_commit_fired.length(), 0)

  // Rolled-back jobs must NOT exist in DB, Outbox, ExternalProcess, or ScheduledTrigger
  assert_eq(
    ctrl.find_one(
      "SpJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sp_rb_ep")),
    ),
    None,
  )
  assert_eq(
    ctrl.find_one(
      "SpJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sp_rb_sched")),
    ),
    None,
  )
  assert_eq(
    ctrl.find_one(
      "SpJob",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text("sp_rb_disp")),
    ),
    None,
  )
  let job_ob_ids = outbox
    .list_entries(driver, topic=Some("sp.jobs.events"))
    .map(fn(e) { e.record_id })
  assert_true(job_ob_ids.contains("sp_outer_ok"))
  assert_true(job_ob_ids.contains("sp_commit_ok"))
  assert_true(!job_ob_ids.contains("sp_rb_ep"))
  assert_true(!job_ob_ids.contains("sp_rb_sched"))
  assert_true(!job_ob_ids.contains("sp_rb_disp"))

  let ep_cmd_ids = outbox
    .list_entries(driver, topic=Some("sp.jobs.ep.cmd"))
    .map(fn(e) { e.record_id })
  assert_eq(ep_cmd_ids.length(), 2)
  assert_true(ep_cmd_ids.contains("sp_outer_ok"))
  assert_true(ep_cmd_ids.contains("sp_commit_ok"))

  let spec_trigs = sched_eng.list_triggers(
    driver,
    trigger_kind=Some(@async_computations.ScheduledTriggerKind::Spec),
  )
  assert_eq(spec_trigs.length(), 0)

  // Verify restored baseline snapshot for sp_a1 (old balance=500, new balance=530, fence unchanged=1)
  // and zero phantom baseline for sp_a2 (old balance=800, new balance=800, changed_keys=["note"])
  let a1_ob = outbox
    .list_entries(driver, topic=Some("sp.acct.updated"))
    .filter(fn(e) { e.record_id == "sp_a1" })
  assert_eq(a1_ob.length(), 1)
  assert_eq(read_json_int(a1_ob[0].old_record.unwrap(), "balance"), Some(500L))
  assert_eq(read_json_int(a1_ob[0].old_record.unwrap(), "fence"), Some(1L))
  assert_eq(read_json_int(a1_ob[0].payload, "balance"), Some(530L))
  assert_eq(read_json_int(a1_ob[0].payload, "fence"), Some(1L))
  assert_eq(read_json_str(a1_ob[0].payload, "note"), Some("outer_final"))

  let a1_ev = spy.after_commit_events.filter(fn(ev) {
    ev.record_name == "SpAccount" && ev.record_id == "sp_a1"
  })
  assert_eq(a1_ev.length(), 1)
  assert_true(a1_ev[0].changed_keys.contains("balance"))
  assert_true(a1_ev[0].changed_keys.contains("note"))
  assert_true(!a1_ev[0].changed_keys.contains("fence"))

  let a2_ev = spy.after_commit_events.filter(fn(ev) {
    ev.record_name == "SpAccount" && ev.record_id == "sp_a2"
  })
  assert_eq(a2_ev.length(), 1)
  assert_eq(
    a2_ev[0].old_record.unwrap().get("balance"),
    Some(@driver.SqlValue::Int(800L)),
  )
  assert_eq(
    a2_ev[0].record.unwrap().get("balance"),
    Some(@driver.SqlValue::Int(800L)),
  )
  assert_true(!a2_ev[0].changed_keys.contains("balance"))
  assert_true(a2_ev[0].changed_keys.contains("note"))
}

///|
async test "BusinessTransactionScope::with_savepoint truncates rolled-back direct writes, deferred dispatches, and restores tx_baseline_snapshots (SQLite + PostgreSQL)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sqlite_drv : &@driver.DatabaseDriver = sqlite
  run_bt_with_savepoint_suite(sqlite_drv)
  sqlite_drv.close()

  let _ : Unit = @driver.with_isolated_pg_db("v21_bt_with_sp", async fn(pg) {
    let pg_drv : &@driver.DatabaseDriver = pg
    run_bt_with_savepoint_suite(pg_drv)
  })
}

///|
async test "BusinessTransactionScope direct writes trigger Outbox/ExternalProcess/ScheduledTrigger with SAVEPOINT isolation (SQLite + PostgreSQL)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sqlite_drv : &@driver.DatabaseDriver = sqlite
  run_bt_direct_hooks_suite(sqlite_drv)
  sqlite_drv.close()

  let _ : Unit = @driver.with_isolated_pg_db("v21_bt_direct_hooks", async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    run_bt_direct_hooks_suite(pg_drv)
  })
}

///|
async test "Same-tx atomic_increment/atomic_compare_and_set + update_fact preserves pre-tx baseline old_record and changed_keys (SQLite + PostgreSQL)" {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sqlite_drv : &@driver.DatabaseDriver = sqlite
  run_atomic_baseline_suite(sqlite_drv)
  sqlite_drv.close()

  let _ : Unit = @driver.with_isolated_pg_db("v21_atomic_baseline", async fn(
    pg,
  ) {
    let pg_drv : &@driver.DatabaseDriver = pg
    run_atomic_baseline_suite(pg_drv)
  })
}
