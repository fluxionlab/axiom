///|
priv struct BtCountComputation {
  id_str : String
  target_val : @runtime.ComputationTarget
  source_entity : String
}

///|
impl @runtime.ComputationHandle for BtCountComputation with fn id(self) {
  self.id_str
}

///|
impl @runtime.ComputationHandle for BtCountComputation with fn target(self) {
  self.target_val
}

///|
impl @runtime.ComputationHandle for BtCountComputation with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for BtCountComputation with fn data_dep_sources(
  self,
) {
  ["entity:" + self.source_entity]
}

///|
impl @runtime.ComputationHandle for BtCountComputation with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for BtCountComputation with fn plan_incremental(
  self,
  ev,
) {
  if ev.record_name == self.source_entity {
    @runtime.IncrementalPlan::FullRecompute("recount")
  } else {
    @runtime.IncrementalPlan::Skip("unrelated")
  }
}

///|
impl @runtime.ComputationHandle for BtCountComputation with fn resolve_target_ids(
  _self,
  _ctx,
  _ev,
) {
  []
}

///|
impl @runtime.ComputationHandle for BtCountComputation with fn compute_full(
  self,
  ctx,
  _host_id,
) {
  let rows = ctx.find_records(self.source_entity)
  @runtime.ComputationOutput::Value(
    @driver.SqlValue::Int(rows.length().to_int64()),
  )
}

///|
impl @runtime.ComputationHandle for BtCountComputation with fn compute_incremental(
  self,
  ctx,
  _ev,
  _host_id,
  _last,
) {
  let rows = ctx.find_records(self.source_entity)
  @runtime.ComputationOutput::Value(
    @driver.SqlValue::Int(rows.length().to_int64()),
  )
}

///|
impl @runtime.ComputationHandle for BtCountComputation with fn apply_event(
  _self,
  _ctx,
  _ev,
  _host_id,
  _last,
) {
  @runtime.ComputationOutput::Skip
}

///|
priv struct BtHookSpy {
  mut before_commit_calls : Int32
  mut after_commit_calls : Int32
  after_commit_events : Array[String]
}

///|
fn BtHookSpy::new() -> BtHookSpy {
  { before_commit_calls: 0, after_commit_calls: 0, after_commit_events: [], }
}

///|
impl @runtime.RuntimeHook for BtHookSpy with fn on_setup(
  _self,
  _storage,
  _driver,
) {
  ()
}

///|
impl @runtime.RuntimeHook for BtHookSpy with fn before_commit(
  self,
  _tx,
  _events,
) {
  self.before_commit_calls = self.before_commit_calls + 1
}

///|
impl @runtime.RuntimeHook for BtHookSpy with fn after_commit(
  self,
  event_id,
  _events,
) {
  self.after_commit_calls = self.after_commit_calls + 1
  self.after_commit_events.push(event_id)
}

///|
impl @runtime.RuntimeHook for BtHookSpy with fn on_async_scheduled(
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
fn build_bt_and_post_commit_schema() -> @core.Schema raise @core.SchemaError {
  let item = @core.Entity::new(
    "WorkItem",
    properties=[
      @core.Property::string("code"),
      @core.Property::string("status"),
    ],
    constraints=[@core.UniqueConstraint::new("uniq_workitem_code", ["code"])],
  )
  let tag = @core.Entity::new("WorkTag", properties=[
    @core.Property::string("label"),
  ])
  let item_tags = @core.Relation::new(
    name=Some("WorkItemTags"),
    source="WorkItem",
    target="WorkTag",
    source_property="tags",
    target_property="items",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let total_items = @core.RealDictionary::new(
    "total_work_items",
    @core.ScalarType::Int,
  )
  let event_entity = @core.Entity::new(@core.interaction_event_entity_name, properties=[
    @core.Property::string("interaction_name"),
    @core.Property::string("user_id", nullable=true),
    @core.Property::string("payload_json"),
    @core.Property::timestamp("created_at"),
  ])
  let add_item = @core.Interaction::new(
    name="add_item",
    action=@core.Action::new("add_item", kind=@core.ActionKind::Create),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "code",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "metadata.idem_key",
        scope=@core.IdempotencyScope::InteractionScope,
      ),
    ),
  )
  let update_item = @core.Interaction::new(
    name="update_item",
    action=@core.Action::new("update_item", kind=@core.ActionKind::Update),
  )
  let delete_item = @core.Interaction::new(
    name="delete_item",
    action=@core.Action::new("delete_item", kind=@core.ActionKind::Delete),
  )
  let link_tag = @core.Interaction::new(
    name="link_tag",
    action=@core.Action::new("link_tag", kind=@core.ActionKind::Create),
  )
  let guarded_nested = @core.Interaction::new(
    name="guarded_nested",
    action=@core.Action::new(
      "guarded_nested",
      kind=@core.ActionKind::Custom("test"),
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new("cond_nested", handler_name=Some("cond_nested")),
      ),
    ),
  )
  let se_item_create = @core.RecordMutationSideEffect::new(
    name="se_item_create",
    record_name="WorkItem",
    handler_name="on_item_create",
    mutation_types=[@core.MutationEventKind::Create],
  )
  let se_item_create_secondary = @core.RecordMutationSideEffect::new(
    name="se_item_create_secondary",
    record_name="WorkItem",
    handler_name="on_item_create_secondary",
    mutation_types=[@core.MutationEventKind::Create],
  )
  let se_item_update = @core.RecordMutationSideEffect::new(
    name="se_item_update",
    record_name="WorkItem",
    handler_name="on_item_update",
    mutation_types=[@core.MutationEventKind::Update],
  )
  let se_tag_link_create = @core.RecordMutationSideEffect::new(
    name="se_tag_link_create",
    record_name="WorkItemTags",
    handler_name="on_tag_link_create",
    mutation_types=[@core.MutationEventKind::Create],
  )
  @core.Schema::new(
    entities=[item, tag, event_entity],
    relations=[item_tags],
    dictionaries=[total_items],
    interactions=[add_item, update_item, delete_item, link_tag, guarded_nested],
    side_effects=[
      se_item_create, se_item_create_secondary, se_item_update, se_tag_link_create,
    ],
  )
}

///|
async fn run_q02_c3_r4_suite(
  driver : &@driver.DatabaseDriver,
  is_pg : Bool,
) -> Unit {
  let schema = build_bt_and_post_commit_schema()
  let clock = @runtime.ManualClock::new(initial_ms=5000L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  let count_comp : BtCountComputation = {
    id_str: "global:total_work_items",
    target_val: @runtime.ComputationTarget::Global("total_work_items"),
    source_entity: "WorkItem",
  }
  ctrl.register_computation(@kernel.Cap::mint(), count_comp)
  let hook = BtHookSpy::new()
  ctrl.register_hook(hook)

  let stage_p_log : Array[String] = []
  let retry_state : Ref[Int32] = { val: 0, }
  let fail_mode : Ref[String] = { val: "none", }
  let action_calls : Ref[Int32] = { val: 0, }
  let nested_from_cond : Ref[Bool] = { val: false, }
  let nested_from_action : Ref[Bool] = { val: false, }
  let nested_from_after : Ref[Bool] = { val: false, }

  ctrl.register_condition("cond_nested", fn(check_ctx) raise {
    if nested_from_cond.val {
      let _ = check_ctx.dispatch("add_item", @runtime.InteractionContext::new())
    }
    true
  })

  ctrl.register_action("guarded_nested", fn(write_ctx, _ctx) raise {
    if nested_from_action.val {
      let _ = write_ctx.dispatch("add_item", @runtime.InteractionContext::new())
    }
  })

  ctrl.register_after_dispatch("guarded_nested", fn(after_ctx) raise {
    if nested_from_after.val {
      let _ = after_ctx.dispatch("add_item", @runtime.InteractionContext::new())
    }
    Map([])
  })

  ctrl.register_action("add_item", async fn(write_ctx, ctx) {
    action_calls.val = action_calls.val + 1
    let code = match ctx.payload.get("code") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "missing"
    }
    let data : Map[String, @driver.SqlValue] = Map([])
    data.set("code", @driver.SqlValue::Text(code))
    data.set("status", @driver.SqlValue::Text("open"))
    let _ = write_ctx.create_fact("WorkItem", data)

    let mode = fail_mode.val
    if mode == "fail_after_write" {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="add_item",
        message="intentional action failure after tentative write",
      )
    }
    if mode == "retry_40001_once" && retry_state.val == 0 {
      retry_state.val = 1
      raise @runtime.RuntimeError::Driver(
        @driver.DriverError::RetryableConflict(
          sqlstate=Some("40001"),
          message="simulated 40001 serialization conflict",
        ),
      )
    }
    if mode == "retry_40P01_once" && retry_state.val == 0 {
      retry_state.val = 1
      raise @runtime.RuntimeError::Driver(
        @driver.DriverError::RetryableConflict(
          sqlstate=Some("40P01"),
          message="simulated 40P01 deadlock conflict",
        ),
      )
    }
    if mode == "retry_write_conflict_once" && retry_state.val == 0 {
      retry_state.val = 1
      raise @runtime.RuntimeError::RetryableWriteConflict(
        reason="simulated retryable write conflict",
      )
    }
    if mode == "require_serializable_retry" {
      raise @runtime.RuntimeError::RequireSerializableRetry(
        reason="cannot upgrade outer BT isolation",
      )
    }
    if mode == "connection_fatal_closed" {
      raise @runtime.RuntimeError::Driver(@driver.DriverError::Closed)
    }
    if mode == "connection_fatal_sqlite_busy" {
      raise @runtime.RuntimeError::Driver(
        @driver.DriverError::RetryableConflict(
          sqlstate=Some("SQLITE_BUSY"),
          message="database is locked",
        ),
      )
    }
  })

  ctrl.register_post_commit("add_item", fn(pc_ctx) {
    let code = match pc_ctx.interaction_ctx.payload.get("code") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "?"
    }
    stage_p_log.push("post_commit:" + code)
    Some(Json::string("pc:" + code))
  })
  ctrl.register_side_effect_handler("on_item_create", fn(_se_ctx, ev) {
    let code = match ev.record {
      Some(r) =>
        match r.get("code") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => "?"
        }
      None => "?"
    }
    stage_p_log.push("se_create:" + code)
    Some(Json::string("se:" + code))
  })
  ctrl.register_side_effect_handler("on_item_create_secondary", fn(
    _se_ctx,
    _ev,
  ) {
    Some(Json::boolean(true))
  })
  ctrl.register_side_effect_handler("on_item_update", fn(_se_ctx, _ev) { None })
  ctrl.register_side_effect_handler("on_tag_link_create", fn(_se_ctx, _ev) {
    None
  })

  ctrl.setup()

  // 1. Atomic multi-step BT: storage write + sequential dispatches, Stage P deferred until outer COMMIT
  let captured_bt_ref : Ref[@runtime.BusinessTransactionScope?] = { val: None, }
  let bt_ok = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_commit_ok"),
    async fn(bt) {
      captured_bt_ref.val = Some(bt)
      let seed_data : Map[String, @driver.SqlValue] = Map([])
      seed_data.set("code", @driver.SqlValue::Text("seed_0"))
      seed_data.set("status", @driver.SqlValue::Text("seed"))
      let _ = bt.create_fact("WorkItem", seed_data)

      let p1 : Map[String, @driver.SqlValue] = Map([])
      p1.set("code", @driver.SqlValue::Text("bt_1"))
      let m1 : Map[String, @driver.SqlValue] = Map([])
      m1.set("idem_key", @driver.SqlValue::Text("idem-bt-1"))
      let r1 = bt.dispatch(
        "add_item",
        @runtime.InteractionContext::new(payload=p1, metadata=m1),
      )
      assert_eq(
        r1.post_commit_phase.status,
        @runtime.PostCommitPhaseStatus::NotRun,
      )
      assert_eq(r1.outcome, Some(@runtime.DispatchOutcome::Applied))

      // Replayed dispatch inside the same BT must NOT enqueue deferred Stage P
      let r1_replay = bt.dispatch(
        "add_item",
        @runtime.InteractionContext::new(payload=p1, metadata=m1),
      )
      assert_eq(r1_replay.outcome, Some(@runtime.DispatchOutcome::Replayed))
      assert_eq(
        r1_replay.post_commit_phase.status,
        @runtime.PostCommitPhaseStatus::NotRun,
      )

      let p2 : Map[String, @driver.SqlValue] = Map([])
      p2.set("code", @driver.SqlValue::Text("bt_2"))
      let r2 = bt.dispatch(
        "add_item",
        @runtime.InteractionContext::new(payload=p2),
      )
      assert_eq(
        r2.post_commit_phase.status,
        @runtime.PostCommitPhaseStatus::NotRun,
      )
      // Deferred Stage P has NOT executed before outer COMMIT!
      assert_eq(stage_p_log.length(), 0)
      assert_eq(bt.deferred_count(), 2)
      // Re-entry inside BT must raise Reentrant
      let reentrant_err : String = try {
        let _ = bt.run_in_business_transaction(
          @runtime.BusinessTransactionOptions::new(name="bt_nested"),
          fn(_inner) { 1 },
        )
        "NO_ERROR"
      } catch {
        @runtime.RuntimeError::BusinessTransactionBoundary(
          code=@runtime.BusinessTransactionBoundaryCode::Reentrant,
          ..
        ) => "REENTRANT"
        other => rt_err_str(other)
      }
      assert_eq(reentrant_err, "REENTRANT")
      (r1.event_id, r2.event_id)
    },
  )
  assert_eq(bt_ok.dispatch_results.length(), 2)
  assert_true(@runtime.is_post_commit_phase_complete(bt_ok.dispatch_results[0]))
  assert_true(@runtime.is_post_commit_phase_complete(bt_ok.dispatch_results[1]))
  // Deferred Stage P flushed strictly in dispatch order AFTER outer COMMIT (replay skipped)
  assert_eq(stage_p_log, [
    "post_commit:bt_1", "se_create:bt_1", "post_commit:bt_2", "se_create:bt_2",
  ])
  assert_eq(
    ctrl.get_global_value("total_work_items"),
    Some(@driver.SqlValue::Int(3L)),
  )

  // Using captured bt handle after BT closed must raise Aborted
  let closed_bt_err : String = match captured_bt_ref.val {
    Some(stale_bt) =>
      try {
        let p_stale : Map[String, @driver.SqlValue] = Map([])
        p_stale.set("code", @driver.SqlValue::Text("stale"))
        let _ = stale_bt.dispatch(
          "add_item",
          @runtime.InteractionContext::new(payload=p_stale),
        )
        "NO_ERROR"
      } catch {
        @runtime.RuntimeError::BusinessTransactionBoundary(
          code=@runtime.BusinessTransactionBoundaryCode::Aborted,
          ..
        ) => "ABORTED"
        other => rt_err_str(other)
      }
    None => "NO_HANDLE"
  }
  assert_eq(closed_bt_err, "ABORTED")

  // 2. Outer rollback discards all writes AND all deferred Stage P
  stage_p_log.clear()
  let hooks_before_rb = hook.after_commit_calls
  let outer_rb_err : String = try {
    let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(name="bt_outer_rollback"),
      async fn(bt) {
        let p_rb : Map[String, @driver.SqlValue] = Map([])
        p_rb.set("code", @driver.SqlValue::Text("rb_item"))
        let _ = bt.dispatch(
          "add_item",
          @runtime.InteractionContext::new(payload=p_rb),
        )
        assert_eq(bt.deferred_count(), 1)
        raise @runtime.RuntimeError::ActionFailed(
          interaction="bt_outer_rollback",
          message="force outer rollback",
        )
      },
    )
    "NO_ERROR"
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => "ROLLED_BACK"
    other => rt_err_str(other)
  }
  assert_eq(outer_rb_err, "ROLLED_BACK")
  assert_eq(stage_p_log.length(), 0)
  assert_eq(hook.after_commit_calls, hooks_before_rb)
  assert_eq(
    ctrl.find_one(
      "WorkItem",
      @storage.MatchExp::Eq("code", @driver.SqlValue::Text("rb_item")),
    ),
    None,
  )
  assert_eq(
    ctrl.get_global_value("total_work_items"),
    Some(@driver.SqlValue::Int(3L)),
  )

  // 3. Abort mode: failed dispatch aborts BT, rejects subsequent dispatch with Aborted,
  // and even swallowing the aborting error inside callback still rolls back outer tx!
  stage_p_log.clear()
  let abort_swallow_err : String = try {
    let _ = ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(
        name="bt_abort_mode",
        on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Abort,
      ),
      async fn(bt) {
        let p_ok : Map[String, @driver.SqlValue] = Map([])
        p_ok.set("code", @driver.SqlValue::Text("abort_first_ok"))
        let _ = bt.dispatch(
          "add_item",
          @runtime.InteractionContext::new(payload=p_ok),
        )

        fail_mode.val = "fail_after_write"
        let p_bad : Map[String, @driver.SqlValue] = Map([])
        p_bad.set("code", @driver.SqlValue::Text("abort_second_bad"))
        let caught_first : String = try {
          let _ = bt.dispatch(
            "add_item",
            @runtime.InteractionContext::new(payload=p_bad),
          )
          "NO_ERROR"
        } catch {
          @runtime.RuntimeError::ActionFailed(..) => "ACTION_FAILED"
          other => rt_err_str(other)
        }
        fail_mode.val = "none"
        assert_eq(caught_first, "ACTION_FAILED")
        assert_true(bt.is_aborted())

        // Subsequent dispatch on aborted BT MUST fail with Aborted
        let after_abort : String = try {
          let p_after : Map[String, @driver.SqlValue] = Map([])
          p_after.set("code", @driver.SqlValue::Text("abort_third"))
          let _ = bt.dispatch(
            "add_item",
            @runtime.InteractionContext::new(payload=p_after),
          )
          "NO_ERROR"
        } catch {
          @runtime.RuntimeError::BusinessTransactionBoundary(
            code=@runtime.BusinessTransactionBoundaryCode::Aborted,
            ..
          ) => "ABORTED"
          other => rt_err_str(other)
        }
        assert_eq(after_abort, "ABORTED")
        // Intentionally return normally — outer BT must still reject & roll back!
        "swallowed"
      },
    )
    "NO_ERROR"
  } catch {
    @runtime.RuntimeError::BusinessTransactionBoundary(
      code=@runtime.BusinessTransactionBoundaryCode::Aborted,
      ..
    ) => "OUTER_ABORTED"
    other => rt_err_str(other)
  }
  assert_eq(abort_swallow_err, "OUTER_ABORTED")
  assert_eq(stage_p_log.length(), 0)
  assert_eq(
    ctrl.find_one(
      "WorkItem",
      @storage.MatchExp::Eq("code", @driver.SqlValue::Text("abort_first_ok")),
    ),
    None,
  )
  assert_eq(
    ctrl.find_one(
      "WorkItem",
      @storage.MatchExp::Eq("code", @driver.SqlValue::Text("abort_second_bad")),
    ),
    None,
  )

  // 4. Continue mode + SAVEPOINT partial rollback (including real DB UNIQUE constraint failure!)
  stage_p_log.clear()
  let bt_cont = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(
      name="bt_continue_mode",
      on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
    ),
    async fn(bt) {
      let pre : Map[String, @driver.SqlValue] = Map([])
      pre.set("code", @driver.SqlValue::Text("cont_pre_fact"))
      pre.set("status", @driver.SqlValue::Text("seed"))
      let _ = bt.create_fact("WorkItem", pre)

      let p_ok1 : Map[String, @driver.SqlValue] = Map([])
      p_ok1.set("code", @driver.SqlValue::Text("cont_ok_1"))
      let r1 = bt.dispatch(
        "add_item",
        @runtime.InteractionContext::new(payload=p_ok1),
      )
      assert_eq(r1.error, None)

      // Failed dispatch #1: action writes a row then fails -> SAVEPOINT must roll back that row!
      fail_mode.val = "fail_after_write"
      let p_fail1 : Map[String, @driver.SqlValue] = Map([])
      p_fail1.set("code", @driver.SqlValue::Text("cont_rolled_back_1"))
      let r_fail1 = bt.dispatch(
        "add_item",
        @runtime.InteractionContext::new(payload=p_fail1),
      )
      fail_mode.val = "none"
      assert_true(
        r_fail1.error is Some(@runtime.RuntimeError::ActionFailed(..)),
      )
      assert_eq(r_fail1.mutations.length(), 0)
      assert_eq(
        r_fail1.post_commit_phase.status,
        @runtime.PostCommitPhaseStatus::NotRun,
      )
      // Verify tentative write is GONE inside the same BT transaction!
      assert_eq(
        bt.find_one(
          "WorkItem",
          @storage.MatchExp::Eq(
            "code",
            @driver.SqlValue::Text("cont_rolled_back_1"),
          ),
        ),
        None,
      )

      // Failed dispatch #2: real DB UNIQUE constraint violation on "cont_ok_1" -> SAVEPOINT recovers PG 25P02!
      let p_dup : Map[String, @driver.SqlValue] = Map([])
      p_dup.set("code", @driver.SqlValue::Text("cont_ok_1"))
      let r_dup = bt.dispatch(
        "add_item",
        @runtime.InteractionContext::new(payload=p_dup),
      )
      assert_true(r_dup.error is Some(_))
      assert_eq(r_dup.mutations.length(), 0)

      // Subsequent dispatch succeeds cleanly after both SAVEPOINT rollbacks!
      let p_ok2 : Map[String, @driver.SqlValue] = Map([])
      p_ok2.set("code", @driver.SqlValue::Text("cont_ok_2"))
      let r2 = bt.dispatch(
        "add_item",
        @runtime.InteractionContext::new(payload=p_ok2),
      )
      assert_eq(r2.error, None)
      assert_eq(bt.deferred_count(), 2)
      true
    },
  )
  assert_true(bt_cont.value)
  assert_eq(bt_cont.dispatch_results.length(), 2)
  assert_eq(stage_p_log, [
    "post_commit:cont_ok_1", "se_create:cont_ok_1", "post_commit:cont_ok_2", "se_create:cont_ok_2",
  ])
  assert_true(
    ctrl.find_one(
      "WorkItem",
      @storage.MatchExp::Eq("code", @driver.SqlValue::Text("cont_pre_fact")),
    )
    is Some(_),
  )
  assert_true(
    ctrl.find_one(
      "WorkItem",
      @storage.MatchExp::Eq("code", @driver.SqlValue::Text("cont_ok_1")),
    )
    is Some(_),
  )
  assert_eq(
    ctrl.find_one(
      "WorkItem",
      @storage.MatchExp::Eq(
        "code",
        @driver.SqlValue::Text("cont_rolled_back_1"),
      ),
    ),
    None,
  )
  assert_true(
    ctrl.find_one(
      "WorkItem",
      @storage.MatchExp::Eq("code", @driver.SqlValue::Text("cont_ok_2")),
    )
    is Some(_),
  )
  // 3 from test #1 + 3 from Continue BT = 6
  assert_eq(
    ctrl.get_global_value("total_work_items"),
    Some(@driver.SqlValue::Int(6L)),
  )

  // 5. SAVEPOINT retry on 40001 / 40P01 / RetryableWriteConflict (zero leaked writes/events)
  //    AND fast-fail (zero retries) on RequireSerializableRetry & connection-fatal errors
  stage_p_log.clear()
  let bt_retry = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(
      name="bt_sp_retry",
      on_dispatch_error=@runtime.BusinessTransactionOnDispatchError::Continue,
      max_retries=3,
      retry_backoff_ms=[0],
    ),
    async fn(bt) {
      // 5a: 40001 retries via SAVEPOINT and discards failed attempt's write & events
      retry_state.val = 0
      fail_mode.val = "retry_40001_once"
      let p40001 : Map[String, @driver.SqlValue] = Map([])
      p40001.set("code", @driver.SqlValue::Text("sp_retry_40001"))
      let r40001 = bt.dispatch(
        "add_item",
        @runtime.InteractionContext::new(payload=p40001),
      )
      fail_mode.val = "none"
      assert_eq(r40001.error, None)
      assert_eq(r40001.attempts, 2)
      // Must only contain the committed attempt's mutations (_InteractionEvent_ + WorkItem + global update = 3, zero leaked from attempt 1)
      assert_eq(r40001.mutations.length(), 3)
      let mut wi_creates_40001 = 0
      for ev in r40001.mutations {
        if ev.record_name == "WorkItem" &&
          ev.kind == @core.MutationEventKind::Create {
          wi_creates_40001 = wi_creates_40001 + 1
        }
      }
      assert_eq(wi_creates_40001, 1)

      // 5b: 40P01 retries via SAVEPOINT
      retry_state.val = 0
      fail_mode.val = "retry_40P01_once"
      let p40p01 : Map[String, @driver.SqlValue] = Map([])
      p40p01.set("code", @driver.SqlValue::Text("sp_retry_40P01"))
      let r40p01 = bt.dispatch(
        "add_item",
        @runtime.InteractionContext::new(payload=p40p01),
      )
      fail_mode.val = "none"
      assert_eq(r40p01.error, None)
      assert_eq(r40p01.attempts, 2)
      assert_eq(r40p01.mutations.length(), 3)

      // 5c: RetryableWriteConflict retries via SAVEPOINT
      retry_state.val = 0
      fail_mode.val = "retry_write_conflict_once"
      let prwc : Map[String, @driver.SqlValue] = Map([])
      prwc.set("code", @driver.SqlValue::Text("sp_retry_rwc"))
      let rrwc = bt.dispatch(
        "add_item",
        @runtime.InteractionContext::new(payload=prwc),
      )
      fail_mode.val = "none"
      assert_eq(rrwc.error, None)
      assert_eq(rrwc.attempts, 2)
      assert_eq(rrwc.mutations.length(), 3)

      // 5d: RequireSerializableRetry MUST fail fast (attempts == 1, ZERO retry!)
      let calls_before_rsr = action_calls.val
      fail_mode.val = "require_serializable_retry"
      let prsr : Map[String, @driver.SqlValue] = Map([])
      prsr.set("code", @driver.SqlValue::Text("sp_no_retry_rsr"))
      let rrsr = bt.dispatch(
        "add_item",
        @runtime.InteractionContext::new(payload=prsr),
      )
      fail_mode.val = "none"
      assert_eq(action_calls.val - calls_before_rsr, 1)
      assert_eq(rrsr.attempts, 1)
      assert_true(
        rrsr.error is Some(@runtime.RuntimeError::RequireSerializableRetry(..)),
      )

      // 5e: Connection-fatal DriverError::Closed MUST fail fast (attempts == 1, ZERO retry!)
      let calls_before_closed = action_calls.val
      fail_mode.val = "connection_fatal_closed"
      let pclosed : Map[String, @driver.SqlValue] = Map([])
      pclosed.set("code", @driver.SqlValue::Text("sp_no_retry_closed"))
      let rclosed = bt.dispatch(
        "add_item",
        @runtime.InteractionContext::new(payload=pclosed),
      )
      fail_mode.val = "none"
      assert_eq(action_calls.val - calls_before_closed, 1)
      assert_eq(rclosed.attempts, 1)
      assert_true(
        rclosed.error
        is Some(@runtime.RuntimeError::Driver(@driver.DriverError::Closed)),
      )

      // 5f: SQLITE_BUSY is connection-level in BT -> MUST fail fast (attempts == 1, ZERO retry!)
      let calls_before_busy = action_calls.val
      fail_mode.val = "connection_fatal_sqlite_busy"
      let pbusy : Map[String, @driver.SqlValue] = Map([])
      pbusy.set("code", @driver.SqlValue::Text("sp_no_retry_busy"))
      let rbusy = bt.dispatch(
        "add_item",
        @runtime.InteractionContext::new(payload=pbusy),
      )
      fail_mode.val = "none"
      assert_eq(action_calls.val - calls_before_busy, 1)
      assert_eq(rbusy.attempts, 1)
      assert_true(
        rbusy.error
        is Some(
          @runtime.RuntimeError::Driver(
            @driver.DriverError::RetryableConflict(
              sqlstate=Some("SQLITE_BUSY"),
              ..
            ),
          ),
        ),
      )
      ()
    },
  )
  assert_eq(bt_retry.dispatch_results.length(), 3)
  assert_eq(
    ctrl.get_global_value("total_work_items"),
    Some(@driver.SqlValue::Int(9L)),
  )

  // 6. NestedDispatch interception in all 3 execution contexts (Condition, Action, AfterDispatch)
  nested_from_cond.val = true
  let nd_cond : String = try {
    let _ = ctrl.dispatch("guarded_nested", @runtime.InteractionContext::new())
    "NO_ERROR"
  } catch {
    @runtime.RuntimeError::NestedDispatch(
      outer_interaction="guarded_nested",
      nested_interaction="add_item",
      ..
    ) => "NESTED_COND"
    other => rt_err_str(other)
  }
  nested_from_cond.val = false
  assert_eq(nd_cond, "NESTED_COND")

  nested_from_action.val = true
  let nd_action : String = try {
    let _ = ctrl.dispatch("guarded_nested", @runtime.InteractionContext::new())
    "NO_ERROR"
  } catch {
    @runtime.RuntimeError::NestedDispatch(
      outer_interaction="guarded_nested",
      nested_interaction="add_item",
      ..
    ) => "NESTED_ACTION"
    other => rt_err_str(other)
  }
  nested_from_action.val = false
  assert_eq(nd_action, "NESTED_ACTION")

  nested_from_after.val = true
  let nd_after : String = try {
    let _ = ctrl.dispatch("guarded_nested", @runtime.InteractionContext::new())
    "NO_ERROR"
  } catch {
    @runtime.RuntimeError::NestedDispatch(
      outer_interaction="guarded_nested",
      nested_interaction="add_item",
      ..
    ) => "NESTED_AFTER"
    other => rt_err_str(other)
  }
  nested_from_after.val = false
  assert_eq(nd_after, "NESTED_AFTER")

  // 7. Remaining BusinessTransactionBoundaryError codes:
  //    DispatchInNonBtTransaction, NestedStorageTransaction, TransactionsUnsupported, SavepointUnsupported
  let (non_bt_dispatch_err, nested_storage_bt_err) = ctrl.run_in_storage_transaction(fn(
      tx_scope,
    ) {
      let e1 : String = try {
        let _ = tx_scope.dispatch(
          "add_item",
          @runtime.InteractionContext::new(),
        )
        "NO_ERROR"
      } catch {
        @runtime.RuntimeError::BusinessTransactionBoundary(
          code=@runtime.BusinessTransactionBoundaryCode::DispatchInNonBtTransaction,
          ..
        ) => "DISPATCH_IN_NON_BT"
        other => rt_err_str(other)
      }
      let e2 : String = try {
        let _ = tx_scope.run_in_business_transaction(
          @runtime.BusinessTransactionOptions::new(name="nested_under_storage"),
          fn(_bt) { 1 },
        )
        "NO_ERROR"
      } catch {
        @runtime.RuntimeError::BusinessTransactionBoundary(
          code=@runtime.BusinessTransactionBoundaryCode::NestedStorageTransaction,
          ..
        ) => "NESTED_STORAGE_TX"
        other => rt_err_str(other)
      }
      (e1, e2)
    },
  )
  assert_eq(non_bt_dispatch_err, "DISPATCH_IN_NON_BT")
  assert_eq(nested_storage_bt_err, "NESTED_STORAGE_TX")

  let no_tx_driver : CapabilityOverrideDriver = {
    inner: driver,
    caps: { ..driver.capabilities(), supports_transactions: false, },
  }
  let no_tx_ctrl = @runtime.Controller::new(schema, no_tx_driver, clock~)
  let no_tx_err : String = try {
    let _ = no_tx_ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(name="bt_no_tx"),
      fn(_bt) { 1 },
    )
    "NO_ERROR"
  } catch {
    @runtime.RuntimeError::BusinessTransactionBoundary(
      code=@runtime.BusinessTransactionBoundaryCode::TransactionsUnsupported,
      ..
    ) => "TX_UNSUPPORTED"
    other => rt_err_str(other)
  }
  assert_eq(no_tx_err, "TX_UNSUPPORTED")

  let no_sp_driver : CapabilityOverrideDriver = {
    inner: driver,
    caps: { ..driver.capabilities(), supports_savepoints: false, },
  }
  let no_sp_ctrl = @runtime.Controller::new(schema, no_sp_driver, clock~)
  let no_sp_err : String = try {
    let _ = no_sp_ctrl.run_in_business_transaction(
      @runtime.BusinessTransactionOptions::new(name="bt_no_sp"),
      fn(_bt) { 1 },
    )
    "NO_ERROR"
  } catch {
    @runtime.RuntimeError::BusinessTransactionBoundary(
      code=@runtime.BusinessTransactionBoundaryCode::SavepointUnsupported,
      ..
    ) => "SP_UNSUPPORTED"
    other => rt_err_str(other)
  }
  assert_eq(no_sp_err, "SP_UNSUPPORTED")

  // 8. Real PostgreSQL multi-connection concurrent run_in_business_transaction on the SAME Controller
  if is_pg {
    stage_p_log.clear()
    let conc_rb_err : Ref[String] = { val: "", }
    let conc_ok_count : Ref[Int32] = { val: 0, }
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        let res = ctrl.run_in_business_transaction(
          @runtime.BusinessTransactionOptions::new(name="bt_conc_commit"),
          async fn(bt) {
            let p : Map[String, @driver.SqlValue] = Map([])
            p.set("code", @driver.SqlValue::Text("pg_conc_bt_commit"))
            let _ = bt.dispatch(
              "add_item",
              @runtime.InteractionContext::new(payload=p),
            )
            @async.sleep(15)
            1
          },
        )
        conc_ok_count.val = res.dispatch_results.length()
      })
      group.spawn_bg(async fn() {
        let status : String = try {
          let _ : @runtime.BusinessTransactionResult[Unit] = ctrl.run_in_business_transaction(
            @runtime.BusinessTransactionOptions::new(name="bt_conc_rollback"),
            async fn(bt) {
              let p : Map[String, @driver.SqlValue] = Map([])
              p.set("code", @driver.SqlValue::Text("pg_conc_bt_rollback"))
              let _ = bt.dispatch(
                "add_item",
                @runtime.InteractionContext::new(payload=p),
              )
              @async.sleep(5)
              raise @runtime.RuntimeError::ActionFailed(
                interaction="bt_conc_rollback",
                message="concurrent rollback",
              )
            },
          )
          "NO_ERROR"
        } catch {
          @runtime.RuntimeError::ActionFailed(..) => "ROLLED_BACK"
          other => rt_err_str(other)
        }
        conc_rb_err.val = status
      })
    })
    assert_eq(conc_ok_count.val, 1)
    assert_eq(conc_rb_err.val, "ROLLED_BACK")
    assert_true(
      ctrl.find_one(
        "WorkItem",
        @storage.MatchExp::Eq(
          "code",
          @driver.SqlValue::Text("pg_conc_bt_commit"),
        ),
      )
      is Some(_),
    )
    assert_eq(
      ctrl.find_one(
        "WorkItem",
        @storage.MatchExp::Eq(
          "code",
          @driver.SqlValue::Text("pg_conc_bt_rollback"),
        ),
      ),
      None,
    )
    assert_true(stage_p_log.contains("post_commit:pg_conc_bt_commit"))
    assert_false(stage_p_log.contains("post_commit:pg_conc_bt_rollback"))
  }
}

///|
async fn run_q02_c3_r5_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let schema = build_bt_and_post_commit_schema()
  let clock = @runtime.ManualClock::new(initial_ms=6000L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)
  let count_comp : BtCountComputation = {
    id_str: "global:total_work_items",
    target_val: @runtime.ComputationTarget::Global("total_work_items"),
    source_entity: "WorkItem",
  }
  ctrl.register_computation(@kernel.Cap::mint(), count_comp)

  let fail_after_dispatch : Ref[Bool] = { val: false, }
  let fail_pc_primary : Ref[Bool] = { val: false, }
  let fail_se_primary : Ref[Bool] = { val: false, }
  let trace : Array[String] = []
  let observed_after_ctx_in_pc : Ref[String] = { val: "", }

  ctrl.register_action("add_item", async fn(write_ctx, ctx) {
    let code = match ctx.payload.get("code") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "unknown"
    }
    let data : Map[String, @driver.SqlValue] = Map([])
    data.set("code", @driver.SqlValue::Text(code))
    data.set("status", @driver.SqlValue::Text("new"))
    let _ = write_ctx.create_fact("WorkItem", data)
  })

  ctrl.register_action("update_item", async fn(write_ctx, ctx) {
    let code = match ctx.payload.get("code") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "unknown"
    }
    let patch : Map[String, @driver.SqlValue] = Map([])
    patch.set("status", @driver.SqlValue::Text("done"))
    let _ = write_ctx.update_fact(
      "WorkItem",
      @storage.MatchExp::Eq("code", @driver.SqlValue::Text(code)),
      patch,
    )
  })

  ctrl.register_after_dispatch("add_item", async fn(after_ctx) {
    trace.push("after_dispatch")
    // Must observe newly persisted record + updated derived count inside same tx!
    let count_in_tx = after_ctx.get_global_value("total_work_items")
    if fail_after_dispatch.val {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="add_item",
        message="after_dispatch rejected before commit",
      )
    }
    let out : Map[String, Json] = Map([])
    let c_num = match count_in_tx {
      Some(@driver.SqlValue::Int(n)) => n.to_string()
      _ => "none"
    }
    out.set("tx_count", Json::string(c_num))
    out
  })

  ctrl.register_post_commit(
    "add_item",
    async fn(pc_ctx) {
      trace.push("pc_primary")
      // Verify committed fact is readable outside tx and after_dispatch_context was forwarded
      let rows = pc_ctx.find_records("WorkItem")
      match pc_ctx.after_dispatch_context.get("tx_count") {
        Some(String(s)) =>
          observed_after_ctx_in_pc.val = s +
            "/outside=" +
            rows.length().to_string()
        _ => observed_after_ctx_in_pc.val = "missing"
      }
      if fail_pc_primary.val {
        raise @runtime.RuntimeError::ActionFailed(
          interaction="add_item",
          message="transient post_commit primary outage",
        )
      }
      Some(Json::string("pc_primary_ok"))
    },
    name="pc_primary",
  )

  ctrl.register_post_commit(
    "add_item",
    fn(_pc_ctx) {
      trace.push("pc_secondary")
      Some(Json::string("pc_secondary_ok"))
    },
    name="pc_secondary",
  )

  ctrl.register_side_effect_handler("on_item_create", async fn(se_ctx, ev) {
    trace.push("se_create_primary:" + ev.record_id)
    // Verify committed row readable via SideEffectContext
    let found = se_ctx.find_one(
      "WorkItem",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ev.record_id)),
    )
    assert_true(found is Some(_))
    if fail_se_primary.val {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="se_item_create",
        message="webhook timeout",
      )
    }
    Some(Json::string("se_primary_ok"))
  })

  ctrl.register_side_effect_handler("on_item_create_secondary", fn(
    _se_ctx,
    ev,
  ) {
    trace.push("se_create_secondary:" + ev.record_id)
    Some(Json::string("se_secondary_ok"))
  })

  ctrl.register_side_effect_handler("on_item_update", fn(_se_ctx, ev) {
    trace.push("se_update:" + ev.record_id)
    Some(Json::string("se_update_ok"))
  })

  ctrl.register_side_effect_handler("on_tag_link_create", fn(_se_ctx, _ev) {
    None
  })

  ctrl.setup()

  // 1. In-tx after_dispatch failure rolls back ENTIRE transaction and skips Stage P completely
  fail_after_dispatch.val = true
  trace.clear()
  let p_rb : Map[String, @driver.SqlValue] = Map([])
  p_rb.set("code", @driver.SqlValue::Text("item_after_fail"))
  let ad_err : String = try {
    let _ = ctrl.dispatch(
      "add_item",
      @runtime.InteractionContext::new(payload=p_rb),
    )
    "NO_ERROR"
  } catch {
    @runtime.RuntimeError::ActionFailed(message~, ..) => message
    other => rt_err_str(other)
  }
  fail_after_dispatch.val = false
  assert_eq(ad_err, "after_dispatch rejected before commit")
  assert_eq(trace, ["after_dispatch"])
  assert_eq(ctrl.find_records("WorkItem").length(), 0)
  assert_eq(ctrl.find_records(@core.interaction_event_entity_name).length(), 0)
  assert_eq(
    ctrl.get_global_value("total_work_items"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // 2. post_commit failure preserves committed facts, records structured failure, and STILL runs
  //    subsequent post_commit handlers + RecordMutationSideEffects independently!
  fail_pc_primary.val = true
  trace.clear()
  let p_ok1 : Map[String, @driver.SqlValue] = Map([])
  p_ok1.set("code", @driver.SqlValue::Text("item_pc_fail"))
  let m_ok1 : Map[String, @driver.SqlValue] = Map([])
  m_ok1.set("idem_key", @driver.SqlValue::Text("idem-r5-1"))
  let r_pc_fail = ctrl.dispatch(
    "add_item",
    @runtime.InteractionContext::new(payload=p_ok1, metadata=m_ok1),
  )
  fail_pc_primary.val = false
  assert_eq(r_pc_fail.outcome, Some(@runtime.DispatchOutcome::Applied))
  assert_eq(
    r_pc_fail.post_commit_phase.status,
    @runtime.PostCommitPhaseStatus::Failed,
  )
  assert_false(@runtime.is_post_commit_phase_complete(r_pc_fail))
  assert_eq(r_pc_fail.post_commit_phase.failures.length(), 1)
  assert_eq(r_pc_fail.post_commit_phase.failures[0].name, "pc_primary")
  assert_eq(observed_after_ctx_in_pc.val, "1/outside=1")
  assert_eq(
    r_pc_fail.after_dispatch_context.get("tx_count"),
    Some(Json::string("1")),
  )
  // All 4 Stage P handlers ran independently (pc_primary failed, pc_secondary + 2 create SEs succeeded)
  assert_eq(r_pc_fail.side_effect_results.length(), 4)
  assert_true(
    r_pc_fail.side_effect_results[0].outcome
    is @runtime.SideEffectExecutionOutcome::Failed(_),
  )
  assert_eq(
    r_pc_fail.side_effect_results[1].outcome,
    @runtime.SideEffectExecutionOutcome::Succeeded(
      Some(Json::string("pc_secondary_ok")),
    ),
  )
  assert_eq(
    r_pc_fail.side_effect_results[2].outcome,
    @runtime.SideEffectExecutionOutcome::Succeeded(
      Some(Json::string("se_primary_ok")),
    ),
  )
  assert_eq(
    r_pc_fail.side_effect_results[3].outcome,
    @runtime.SideEffectExecutionOutcome::Succeeded(
      Some(Json::string("se_secondary_ok")),
    ),
  )
  // Committed facts & derived Count MUST still exist!
  assert_eq(ctrl.find_records("WorkItem").length(), 1)
  assert_eq(
    ctrl.get_global_value("total_work_items"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // 3. Idempotent replay skips after_dispatch, post_commit, and RecordMutationSideEffect!
  trace.clear()
  let r_replay = ctrl.dispatch(
    "add_item",
    @runtime.InteractionContext::new(payload=p_ok1, metadata=m_ok1),
  )
  assert_eq(r_replay.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(
    r_replay.post_commit_phase.status,
    @runtime.PostCommitPhaseStatus::NotRun,
  )
  assert_eq(r_replay.side_effect_results.length(), 0)
  assert_eq(
    r_replay.after_dispatch_context.get("tx_count"),
    Some(Json::string("1")),
  )
  assert_eq(trace.length(), 0)

  // 4. RecordMutationSideEffect failure preserves committed facts and runs sibling side effect
  fail_se_primary.val = true
  trace.clear()
  let p_se_fail : Map[String, @driver.SqlValue] = Map([])
  p_se_fail.set("code", @driver.SqlValue::Text("item_se_fail"))
  let r_se_fail = ctrl.dispatch(
    "add_item",
    @runtime.InteractionContext::new(payload=p_se_fail),
  )
  fail_se_primary.val = false
  assert_eq(
    r_se_fail.post_commit_phase.status,
    @runtime.PostCommitPhaseStatus::Failed,
  )
  assert_eq(r_se_fail.post_commit_phase.failures.length(), 1)
  assert_eq(r_se_fail.post_commit_phase.failures[0].name, "se_item_create")
  assert_eq(
    r_se_fail.post_commit_phase.failures[0].record_name,
    Some("WorkItem"),
  )
  assert_eq(
    r_se_fail.post_commit_phase.failures[0].mutation_kind,
    Some(@core.MutationEventKind::Create),
  )
  assert_eq(ctrl.find_records("WorkItem").length(), 2)
  assert_eq(
    ctrl.get_global_value("total_work_items"),
    Some(@driver.SqlValue::Int(2L)),
  )
  // Verify sibling secondary create side effect still succeeded
  assert_eq(
    r_se_fail.side_effect_results[3].outcome,
    @runtime.SideEffectExecutionOutcome::Succeeded(
      Some(Json::string("se_secondary_ok")),
    ),
  )

  // 5. Mutation kind filtering: Update triggers ONLY se_item_update, not se_item_create
  trace.clear()
  let p_upd : Map[String, @driver.SqlValue] = Map([])
  p_upd.set("code", @driver.SqlValue::Text("item_se_fail"))
  let r_upd = ctrl.dispatch(
    "update_item",
    @runtime.InteractionContext::new(payload=p_upd),
  )
  assert_true(@runtime.is_post_commit_phase_complete(r_upd))
  assert_eq(r_upd.side_effect_results.length(), 1)
  assert_eq(r_upd.side_effect_results[0].name, "se_item_update")
}

///|
async fn run_q02_c3_r6_suite(driver : &@driver.DatabaseDriver) -> Unit {
  let schema = build_bt_and_post_commit_schema()
  let clock = @runtime.ManualClock::new(initial_ms=7000L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)

  let fail_pc : Ref[Bool] = { val: true, }
  let fail_se_item : Ref[Bool] = { val: true, }
  let fail_se_rel : Ref[Bool] = { val: true, }
  let pc_calls : Ref[Int32] = { val: 0, }
  let se_item_calls : Ref[Int32] = { val: 0, }
  let se_rel_calls : Ref[Int32] = { val: 0, }

  ctrl.register_action("add_item", async fn(write_ctx, ctx) {
    let code = match ctx.payload.get("code") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "c"
    }
    let data : Map[String, @driver.SqlValue] = Map([])
    data.set("code", @driver.SqlValue::Text(code))
    data.set("status", @driver.SqlValue::Text("active"))
    let _ = write_ctx.create_fact("WorkItem", data)
  })

  ctrl.register_action("link_tag", async fn(write_ctx, ctx) {
    let item_id = match ctx.payload.get("item_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let tag_id = match ctx.payload.get("tag_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = write_ctx.create_relation("WorkItemTags", item_id, tag_id)
  })

  ctrl.register_after_dispatch("add_item", fn(_after_ctx) {
    let m : Map[String, Json] = Map([])
    m.set("trace_tag", Json::string("orig_after_ctx"))
    m
  })

  ctrl.register_post_commit(
    "add_item",
    fn(pc_ctx) raise {
      pc_calls.val = pc_calls.val + 1
      if fail_pc.val {
        raise @runtime.RuntimeError::ActionFailed(
          interaction="add_item",
          message="post_commit transient error",
        )
      }
      Some(
        match pc_ctx.after_dispatch_context.get("trace_tag") {
          Some(v) => v
          None => Json::string("no_tag")
        },
      )
    },
    name="pc_compensate",
  )

  ctrl.register_side_effect_handler("on_item_create", fn(_se_ctx, ev) raise {
    se_item_calls.val = se_item_calls.val + 1
    if fail_se_item.val {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="se_item_create",
        message="se_item transient error",
      )
    }
    Some(Json::string("replayed_item:" + ev.record_id))
  })
  ctrl.register_side_effect_handler("on_item_create_secondary", fn(
    _se_ctx,
    _ev,
  ) {
    Some(Json::string("secondary_ok"))
  })
  ctrl.register_side_effect_handler("on_item_update", fn(_se_ctx, _ev) { None })
  ctrl.register_side_effect_handler("on_tag_link_create", fn(
    _se_ctx,
    ev,
  ) raise {
    se_rel_calls.val = se_rel_calls.val + 1
    if fail_se_rel.val {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="se_tag_link_create",
        message="se_rel transient error",
      )
    }
    Some(Json::string("replayed_rel:" + ev.record_id))
  })

  ctrl.setup()

  // 1. Initial dispatch commits fact while both post_commit & create side effect fail
  let p_item : Map[String, @driver.SqlValue] = Map([])
  p_item.set("code", @driver.SqlValue::Text("rerun_target_1"))
  let orig_ctx = @runtime.InteractionContext::new(payload=p_item)
  let initial_res = ctrl.dispatch("add_item", orig_ctx)
  assert_eq(
    initial_res.post_commit_phase.status,
    @runtime.PostCommitPhaseStatus::Failed,
  )
  assert_eq(initial_res.post_commit_phase.failures.length(), 2)
  assert_eq(pc_calls.val, 1)
  assert_eq(se_item_calls.val, 1)

  let item_row = match
    ctrl.find_one(
      "WorkItem",
      @storage.MatchExp::Eq("code", @driver.SqlValue::Text("rerun_target_1")),
    ) {
    Some(r) => r
    None => fail("committed WorkItem must exist for rerun")
  }
  let item_id = match item_row.id() {
    Some(id) => id
    None => fail("WorkItem must have id")
  }

  // 2. Explicit compensation: rerun_post_commit runs ONLY post_commit (not RecordMutationSideEffect)
  fail_pc.val = false
  let pc_rerun = ctrl.rerun_post_commit(
    "add_item",
    orig_ctx,
    event_id=initial_res.event_id,
    mutations=initial_res.mutations,
    after_dispatch_context=initial_res.after_dispatch_context,
  )
  assert_eq(
    pc_rerun.post_commit_phase.status,
    @runtime.PostCommitPhaseStatus::Complete,
  )
  assert_eq(pc_rerun.post_commit_phase.failures.length(), 0)
  assert_eq(pc_calls.val, 2)
  assert_eq(se_item_calls.val, 1) // unchanged!
  assert_eq(
    pc_rerun.side_effect_results[0].outcome,
    @runtime.SideEffectExecutionOutcome::Succeeded(
      Some(Json::string("orig_after_ctx")),
    ),
  )

  // 3. Explicit compensation: rerun_create_mutation_side_effects for entity row
  //    runs ONLY RecordMutationSideEffect (not post_commit), reconstructing Create from storage
  fail_se_item.val = false
  let se_rerun = ctrl.rerun_create_mutation_side_effects("WorkItem", item_id)
  assert_eq(
    se_rerun.post_commit_phase.status,
    @runtime.PostCommitPhaseStatus::Complete,
  )
  assert_eq(se_rerun.effects.length(), 1)
  assert_eq(se_rerun.effects[0].kind, @core.MutationEventKind::Create)
  assert_eq(se_rerun.effects[0].record_id, item_id)
  assert_eq(pc_calls.val, 2) // unchanged!
  assert_eq(se_item_calls.val, 2)
  assert_eq(
    se_rerun.side_effect_results[0].outcome,
    @runtime.SideEffectExecutionOutcome::Succeeded(
      Some(Json::string("replayed_item:" + item_id)),
    ),
  )

  // 4. Explicit compensation: rerun_create_mutation_side_effects for relation link
  let tag_data : Map[String, @driver.SqlValue] = Map([])
  tag_data.set("label", @driver.SqlValue::Text("urgent"))
  let tag_rec = ctrl
    .test_writer(@test_support.TestCap::mint())
    .create_fact("WorkTag", tag_data)
  let tag_id = match tag_rec.id() {
    Some(id) => id
    None => fail("WorkTag must have id")
  }
  let p_link : Map[String, @driver.SqlValue] = Map([])
  p_link.set("item_id", @driver.SqlValue::Text(item_id))
  p_link.set("tag_id", @driver.SqlValue::Text(tag_id))
  let link_res = ctrl.dispatch(
    "link_tag",
    @runtime.InteractionContext::new(payload=p_link),
  )
  assert_eq(
    link_res.post_commit_phase.status,
    @runtime.PostCommitPhaseStatus::Failed,
  )
  assert_eq(se_rel_calls.val, 1)
  let rels = ctrl.find_relations("WorkItemTags", source_id=Some(item_id))
  assert_eq(rels.length(), 1)
  let rel_id = match rels[0].id() {
    Some(id) => id
    None => fail("relation link must have id")
  }
  fail_se_rel.val = false
  let rel_rerun = ctrl.rerun_create_mutation_side_effects(
    "WorkItemTags", rel_id,
  )
  assert_eq(
    rel_rerun.post_commit_phase.status,
    @runtime.PostCommitPhaseStatus::Complete,
  )
  assert_eq(se_rel_calls.val, 2)
  assert_eq(
    rel_rerun.side_effect_results[0].outcome,
    @runtime.SideEffectExecutionOutcome::Succeeded(
      Some(Json::string("replayed_rel:" + rel_id)),
    ),
  )

  // 5. All 5 PostCommitRerunError validation cases fail fast WITHOUT invoking any handler
  //    and WITHOUT mutating prior failure lists!
  let pc_before_val = pc_calls.val
  let se_before_val = se_item_calls.val
  let prior_failures_before = initial_res.post_commit_phase.failures.length()

  // 5a: InvalidInput (empty record_name, empty record_id, empty interaction_name)
  let e_inv_1 : String = try {
    let _ = ctrl.rerun_create_mutation_side_effects("", item_id)
    "NO_ERROR"
  } catch {
    @runtime.RuntimeError::PostCommitRerun(
      code=@runtime.PostCommitRerunErrorCode::InvalidInput,
      ..
    ) => "INVALID_INPUT"
    other => rt_err_str(other)
  }
  assert_eq(e_inv_1, "INVALID_INPUT")

  let e_inv_2 : String = try {
    let _ = ctrl.rerun_create_mutation_side_effects("WorkItem", "  ")
    "NO_ERROR"
  } catch {
    @runtime.RuntimeError::PostCommitRerun(
      code=@runtime.PostCommitRerunErrorCode::InvalidInput,
      ..
    ) => "INVALID_INPUT"
    other => rt_err_str(other)
  }
  assert_eq(e_inv_2, "INVALID_INPUT")

  let e_inv_3 : String = try {
    let _ = ctrl.rerun_post_commit("", orig_ctx)
    "NO_ERROR"
  } catch {
    @runtime.RuntimeError::PostCommitRerun(
      code=@runtime.PostCommitRerunErrorCode::InvalidInput,
      ..
    ) => "INVALID_INPUT"
    other => rt_err_str(other)
  }
  assert_eq(e_inv_3, "INVALID_INPUT")

  // 5b: UnknownRecordName (entity/relation and interaction)
  let e_unk_1 : String = try {
    let _ = ctrl.rerun_create_mutation_side_effects("NoSuchEntity", item_id)
    "NO_ERROR"
  } catch {
    @runtime.RuntimeError::PostCommitRerun(
      code=@runtime.PostCommitRerunErrorCode::UnknownRecordName,
      ..
    ) => "UNKNOWN_RECORD_NAME"
    other => rt_err_str(other)
  }
  assert_eq(e_unk_1, "UNKNOWN_RECORD_NAME")

  let e_unk_2 : String = try {
    let _ = ctrl.rerun_post_commit("no_such_interaction", orig_ctx)
    "NO_ERROR"
  } catch {
    @runtime.RuntimeError::PostCommitRerun(
      code=@runtime.PostCommitRerunErrorCode::UnknownRecordName,
      ..
    ) => "UNKNOWN_RECORD_NAME"
    other => rt_err_str(other)
  }
  assert_eq(e_unk_2, "UNKNOWN_RECORD_NAME")

  // 5c: RecordNotFound (entity and relation)
  let e_nf_1 : String = try {
    let _ = ctrl.rerun_create_mutation_side_effects(
      "WorkItem", "rec_nonexistent_999",
    )
    "NO_ERROR"
  } catch {
    @runtime.RuntimeError::PostCommitRerun(
      code=@runtime.PostCommitRerunErrorCode::RecordNotFound,
      ..
    ) => "RECORD_NOT_FOUND"
    other => rt_err_str(other)
  }
  assert_eq(e_nf_1, "RECORD_NOT_FOUND")

  let e_nf_2 : String = try {
    let _ = ctrl.rerun_create_mutation_side_effects(
      "WorkItemTags", "rel_nonexistent_999",
    )
    "NO_ERROR"
  } catch {
    @runtime.RuntimeError::PostCommitRerun(
      code=@runtime.PostCommitRerunErrorCode::RecordNotFound,
      ..
    ) => "RECORD_NOT_FOUND"
    other => rt_err_str(other)
  }
  assert_eq(e_nf_2, "RECORD_NOT_FOUND")

  // 5d: UnsupportedMutationType (Update, Delete, Any)
  for
    bad_kind in [
      @core.MutationEventKind::Update,
      @core.MutationEventKind::Delete,
      @core.MutationEventKind::Any,
    ] {
    let e_unsup : String = try {
      let _ = ctrl.rerun_create_mutation_side_effects(
        "WorkItem",
        item_id,
        mutation_kind=bad_kind,
      )
      "NO_ERROR"
    } catch {
      @runtime.RuntimeError::PostCommitRerun(
        code=@runtime.PostCommitRerunErrorCode::UnsupportedMutationType,
        ..
      ) => "UNSUPPORTED_MUTATION_TYPE"
      other => rt_err_str(other)
    }
    assert_eq(e_unsup, "UNSUPPORTED_MUTATION_TYPE")
  }

  // 5e: InBusinessTransaction (both rerun_post_commit and rerun_create_mutation_side_effects)
  let bt_rerun_check = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_forbid_rerun"),
    fn(bt) {
      let e_bt_pc : String = try {
        let _ = bt.rerun_post_commit("add_item", orig_ctx)
        "NO_ERROR"
      } catch {
        @runtime.RuntimeError::PostCommitRerun(
          code=@runtime.PostCommitRerunErrorCode::InBusinessTransaction,
          ..
        ) => "IN_BT"
        other => rt_err_str(other)
      }
      let e_bt_se : String = try {
        let _ = bt.rerun_create_mutation_side_effects("WorkItem", item_id)
        "NO_ERROR"
      } catch {
        @runtime.RuntimeError::PostCommitRerun(
          code=@runtime.PostCommitRerunErrorCode::InBusinessTransaction,
          ..
        ) => "IN_BT"
        other => rt_err_str(other)
      }
      (e_bt_pc, e_bt_se)
    },
  )
  assert_eq(bt_rerun_check.value, ("IN_BT", "IN_BT"))

  // Zero spurious invocations and zero pollution of prior failure list!
  assert_eq(pc_calls.val, pc_before_val)
  assert_eq(se_item_calls.val, se_before_val)
  assert_eq(
    initial_res.post_commit_phase.failures.length(),
    prior_failures_before,
  )
}

///|
async test "run_in_business_transaction SAVEPOINT, Abort/Continue, deferred Stage P, NestedDispatch & all 6 boundary errors on SQLite and PostgreSQL" {
  let sqlite_db = @driver.SqliteDriver::open_memory()
  run_q02_c3_r4_suite(sqlite_db, false) catch {
    @runtime.RuntimeError::ActionFailed(interaction~, message~) =>
      fail("SQLite R4 ActionFailed(" + interaction + "): " + message)
    err => fail("SQLite R4 failed: " + err.to_string())
  }
  @driver.DatabaseDriver::close(sqlite_db)

  @driver.with_isolated_pg_db("rt_c3_r4", async fn(pg_db) {
    run_q02_c3_r4_suite(pg_db, true) catch {
      @runtime.RuntimeError::ActionFailed(interaction~, message~) =>
        fail("PostgreSQL R4 ActionFailed(" + interaction + "): " + message)
      err => fail("PostgreSQL R4 failed: " + err.to_string())
    }
  })
}

///|
async test "Stage separation: in-tx after_dispatch rollback vs post_commit and RecordMutationSideEffect isolated failures on SQLite and PostgreSQL" {
  let sqlite_db = @driver.SqliteDriver::open_memory()
  run_q02_c3_r5_suite(sqlite_db)
  @driver.DatabaseDriver::close(sqlite_db)

  @driver.with_isolated_pg_db("rt_c3_r5", async fn(pg_db) {
    run_q02_c3_r5_suite(pg_db)
  })
}

///|
async test "Idempotent rerun_post_commit & rerun_create_mutation_side_effects plus all 5 PostCommitRerunError validations on SQLite and PostgreSQL" {
  let sqlite_db = @driver.SqliteDriver::open_memory()
  run_q02_c3_r6_suite(sqlite_db)
  @driver.DatabaseDriver::close(sqlite_db)

  @driver.with_isolated_pg_db("rt_c3_r6", async fn(pg_db) {
    run_q02_c3_r6_suite(pg_db)
  })
}
