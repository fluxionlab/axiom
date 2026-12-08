///|
fn mk_simple_interaction(
  name : String,
  idempotency~ : @core.IdempotencySpec? = None,
  conditions~ : @core.Conditions? = None,
  payload~ : @core.Payload? = None,
) -> @core.Interaction {
  @core.Interaction::new(
    name~,
    action=@core.Action::new(name, kind=@core.ActionKind::Custom(name)),
    payload~,
    conditions~,
    idempotency~,
  )
}

///|
fn build_linear_order_activity() -> @activity.Activity {
  let submit = mk_simple_interaction(
    "submit",
    idempotency=Some(
      @core.IdempotencySpec::new(
        "metadata.idem_key",
        scope=@core.IdempotencyScope::InteractionScope,
      ),
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "item",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  let approve = mk_simple_interaction(
    "approve",
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "not_self_approver",
          handler_name=Some("not_self_approver"),
        ),
      ),
    ),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "metadata.idem_key",
        scope=@core.IdempotencyScope::InteractionScope,
      ),
    ),
  )
  let reject = mk_simple_interaction("reject")
  let finalize = mk_simple_interaction("finalize")

  let approve_branch = @activity.Activity::new(
    "approveBranch",
    interactions=[approve, finalize],
    transfers=[
      @activity.Transfer::new("t_app_fin", source="approve", target="finalize"),
    ],
  )
  let reject_branch = @activity.Activity::new("rejectBranch", interactions=[
    reject,
  ])
  let decision_group = @activity.ActivityGroup::any("decision", [
    approve_branch, reject_branch,
  ])

  @activity.Activity::new(
    "orderFlow",
    interactions=[submit],
    groups=[decision_group],
    transfers=[
      @activity.Transfer::new("t_sub_dec", source="submit", target="decision"),
    ],
    events=[
      @activity.ActivityEvent::new(
        "orderSubmitted",
        description=Some("Order workflow entered decision phase"),
      ),
    ],
  )
}

///|
test "[Q05-C1-Z1] arena acyclic constructors, NodeId/SeqId graph compilation & canonical state JSON" {
  // Verify immutable constructors for Activity, ActivityGroup, Gateway, Transfer, ActivityEvent
  let gw_unconf = @activity.Gateway::unconfigured("raw_gw")
  assert_eq(gw_unconf.kind, @activity.GatewayKind::Unconfigured)
  assert_eq(gw_unconf.kind.as_str(), "unconfigured")
  assert_eq(
    @activity.Gateway::exclusive_split("xs").kind,
    @activity.GatewayKind::ExclusiveSplit,
  )
  assert_eq(
    @activity.Gateway::exclusive_join("xj").kind,
    @activity.GatewayKind::ExclusiveJoin,
  )
  assert_eq(
    @activity.Gateway::parallel_split("ps").kind,
    @activity.GatewayKind::ParallelSplit,
  )
  assert_eq(
    @activity.Gateway::parallel_join("pj").kind,
    @activity.GatewayKind::ParallelJoin,
  )
  assert_eq(@activity.GroupKind::Any.as_str(), "any")
  assert_eq(@activity.GroupKind::Every.as_str(), "every")
  assert_eq(@activity.GroupKind::Race.as_str(), "race")

  let act = build_linear_order_activity()
  assert_eq(act.uuid, "activity:orderFlow")
  assert_eq(act.events.length(), 1)
  assert_eq(act.all_interactions().map(fn(i) { i.name }), [
    "submit", "approve", "finalize", "reject",
  ])

  // Compile into Arena-indexed ActivityCall
  let call = @activity.ActivityCall::compile(act)
  assert_eq(call.root_seq, @activity.SeqId::{ index: 0, })
  // 5 nodes: submit, decision (Group), approve, finalize, reject
  assert_eq(call.nodes.length(), 5)
  // 3 seqs: root, approveBranch, rejectBranch
  assert_eq(call.seqs.length(), 3)
  // 2 transfers: submit->decision, approve->finalize
  assert_eq(call.transfers.length(), 2)

  // Verify Arena index lookups and head/start/end helpers
  let submit_node = call.find_interaction_node("submit").unwrap()
  let decision_node = call.find_node_by_name("decision").unwrap()
  assert_true(call.is_head_interaction("submit"))
  assert_false(call.is_head_interaction("approve"))
  assert_false(call.is_head_interaction("reject"))
  assert_true(call.is_start_node(submit_node.id))
  assert_false(call.is_end_node(submit_node.id))
  assert_true(call.is_end_node(decision_node.id))
  assert_eq(call.transfer(submit_node.outgoing[0]).target, decision_node.id)

  // Initial state & canonical JSON round-trip (including PG JSONB whitespace normalization)
  let s0 = call.initial_state()
  assert_false(s0.is_completed())
  assert_eq(call.available_interactions(s0), ["submit"])
  let canon0 = s0.to_canonical_json_string()
  assert_eq(
    canon0, "{\"current\":{\"kind\":\"interaction\",\"node\":\"submit\"}}",
  )
  let pg_spaced = "{ \"current\" : { \"node\" : \"submit\" , \"kind\" : \"interaction\" } }"
  let parsed_pg = @activity.ActivityStateData::parse_json_string(
    pg_spaced,
    activity="orderFlow",
    activity_id="a1",
  )
  assert_eq(parsed_pg, s0)

  // Advance submit -> Any(approveBranch, rejectBranch)
  let s1 = call.advance_state(s0, "submit")
  assert_false(s1.is_completed())
  assert_eq(call.available_interactions(s1), ["approve", "reject"])
  let s1_rt = @activity.ActivityStateData::parse_json_string(
    s1.to_canonical_json_string(),
  )
  assert_eq(s1_rt, s1)

  // Advance approve (multi-step branch) -> prunes reject branch immediately!
  let s2 = call.advance_state(s1, "approve")
  assert_false(s2.is_completed())
  assert_eq(call.available_interactions(s2), ["finalize"])
  assert_false(call.is_interaction_available(s2, "reject"))

  // Advance finalize -> completes workflow!
  let s3 = call.advance_state(s2, "finalize")
  assert_true(s3.is_completed())
  assert_eq(call.available_interactions(s3), [])
  assert_eq(s3.to_canonical_json_string(), "{\"current\":null}")

  // Alternative path from s1: reject (single-step branch) -> completes immediately!
  let s_rej = call.advance_state(s1, "reject")
  assert_true(s_rej.is_completed())
  assert_eq(call.available_interactions(s_rej), [])

  // Verify encode/decode round-trip for all ActivityStateError variants
  let sample_errors : Array[@activity.ActivityStateError] = [
    @activity.ActivityStateError::MissingActivityId(
      activity="a",
      interaction="step",
    ),
    @activity.ActivityStateError::ActivityNotFound(
      activity="a",
      activity_id="id1",
    ),
    @activity.ActivityStateError::ActivityInstanceMismatch(
      expected_activity="a",
      actual_activity="b",
      activity_id="id1",
    ),
    @activity.ActivityStateError::DefinitionDrift(
      activity="a",
      activity_id="id1",
      detail="branch mismatch",
    ),
    @activity.ActivityStateError::CorruptedState(
      activity="a",
      activity_id="id1",
      detail="bad json",
    ),
    @activity.ActivityStateError::InteractionNotAvailable(
      activity="a",
      activity_id="id1",
      interaction="step",
    ),
    @activity.ActivityStateError::ConcurrentModification(
      activity="a",
      activity_id="id1",
      interaction="step",
    ),
    @activity.ActivityStateError::NoMatchingGatewayBranch(
      activity="a",
      activity_id="id1",
      gateway="gw1",
    ),
    @activity.ActivityStateError::AdmissionDenied(
      activity="a",
      interaction="step",
      reason="forbidden",
    ),
    @activity.ActivityStateError::UnknownActivity("ghost"),
  ]
  for sample in sample_errors {
    let encoded = @activity.encode_activity_state_error(sample)
    assert_eq(@activity.decode_activity_state_error(encoded), Some(sample))
  }

  // Verify extract_activity_id precedence: metadata["activityId"] > payload["activityId"]
  let ctx_payload_only = @runtime.InteractionContext::new(
    payload=Map([("activityId", @driver.SqlValue::Text("from_payload"))]),
  )
  assert_eq(
    @activity.extract_activity_id(ctx_payload_only),
    Some("from_payload"),
  )
  let ctx_both = @runtime.InteractionContext::new(
    payload=Map([("activityId", @driver.SqlValue::Text("from_payload"))]),
    metadata=Map([("activityId", @driver.SqlValue::Text("from_meta"))]),
  )
  assert_eq(@activity.extract_activity_id(ctx_both), Some("from_meta"))

  // Verify empty ActivityManager produces empty output
  let empty_mgr = @activity.ActivityManager::new([])
  assert_eq(empty_mgr.output().entities.length(), 0)
  assert_eq(empty_mgr.output().relations.length(), 0)
  assert_eq(empty_mgr.output().event_sources.length(), 0)
  assert_eq(empty_mgr.output().interactions.length(), 0)
}

///|
async fn run_c2_z1_vertical_contract(driver : &@driver.DatabaseDriver) -> Unit {
  let act = build_linear_order_activity()
  let manager = @activity.ActivityManager::new([act])
  let out = manager.output()

  // Verify ActivityManagerOutput schema artifacts
  assert_eq(out.entities.length(), 2)
  assert_eq(out.relations.length(), 1)
  assert_eq(out.relations[0].name, @activity.activity_interaction_relation_name)
  assert_eq(out.event_sources.length(), 4)
  assert_eq(out.interactions.length(), 4)
  assert_eq(out.event_sources[0].name, "orderFlow:submit")
  assert_true(out.event_sources[0].idempotency is Some(_))

  let order_entity = @core.Entity::new("Order", properties=[
    @core.Property::string("item"),
    @core.Property::string("status"),
    @core.Property::string("activity_ref"),
  ])
  let schema = manager.build_schema(entities=[order_entity])
  let clock = @runtime.ManualClock::new(initial_ms=1_000_000L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)

  manager.register_step_action("orderFlow", "submit", async fn(
    wctx,
    ictx,
    aid,
  ) {
    let item = match ictx.payload.get("item") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => "unknown"
    }
    ignore(
      wctx.create_fact(
        "Order",
        Map([
          ("item", @driver.SqlValue::Text(item)),
          ("status", @driver.SqlValue::Text("submitted")),
          ("activity_ref", @driver.SqlValue::Text(aid)),
        ]),
      ),
    )
  })
  manager.register_step_action("orderFlow", "approve", async fn(
    wctx,
    _ictx,
    aid,
  ) {
    ignore(
      wctx.update_fact(
        "Order",
        @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid)),
        Map([("status", @driver.SqlValue::Text("approved"))]),
      ),
    )
  })
  manager.register_step_action("orderFlow", "finalize", async fn(
    wctx,
    _ictx,
    aid,
  ) {
    ignore(
      wctx.update_fact(
        "Order",
        @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid)),
        Map([("status", @driver.SqlValue::Text("finalized"))]),
      ),
    )
  })
  manager.register_step_after_dispatch("orderFlow", "submit", async fn(
    actx,
    aid,
  ) {
    let found = actx.find_one(
      "Order",
      @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid)),
    )
    let found_flag = if found is Some(_) { "yes" } else { "no" }
    Map([("customTag", Json::string("order:" + aid + ":" + found_flag))])
  })
  manager.bind_controller(ctrl)
  // User-declared cross-step condition: approver must not be the original submitter
  ctrl.register_condition("not_self_approver", async fn(check_ctx) {
    let aid = match @activity.extract_activity_id(check_ctx.interaction_ctx) {
      Some(id) => id
      None => return false
    }
    let prior_submits = @activity.find_activity_events_in_condition(
      check_ctx,
      aid,
      interaction_name=Some("orderFlow:submit"),
    )
    if prior_submits.length() != 1 {
      return false
    }
    let submitter = prior_submits[0].get("user_id")
    match (submitter, check_ctx.interaction_ctx.user_id) {
      (Some(@driver.SqlValue::Text(s)), Some(u)) => s != u
      _ => false
    }
  })
  ctrl.setup()

  // 1. Non-head interaction without activityId must be rejected at admission with zero残留
  let missing_err : Ref[@runtime.RuntimeError?] = Ref(None)
  ignore(
    ctrl.dispatch(
      "orderFlow:approve",
      @runtime.InteractionContext::new(user_id=Some("u1")),
    ) catch {
      err => {
        missing_err.val = Some(err)
        @runtime.DispatchResult::{
          event_id: "",
          interaction_name: "",
          mutations: [],
          entity_retention: None,
          outcome: None,
          attempts: 0,
          isolation: @driver.IsolationLevel::ReadCommitted,
          post_commit_phase: @runtime.PostCommitPhase::not_run(),
          side_effect_results: [],
          after_dispatch_context: Map([]),
          error: Some(err),
        }
      }
    },
  )
  match missing_err.val {
    Some(err) =>
      assert_eq(
        @activity.classify_runtime_error(err),
        Some(
          @activity.ActivityStateError::MissingActivityId(
            activity="orderFlow",
            interaction="approve",
          ),
        ),
      )
    None => fail("expected MissingActivityId error")
  }
  assert_eq(ctrl.find_records(@core.interaction_event_entity_name).length(), 0)
  assert_eq(ctrl.find_records(@activity.activity_entity_name).length(), 0)

  // 2. Head interaction via direct controller.dispatch with idempotency key
  let submit_ctx = @runtime.InteractionContext::new(
    user_id=Some("u_alice"),
    payload=Map([("item", @driver.SqlValue::Text("laptop"))]),
    metadata=Map([("idem_key", @driver.SqlValue::Text("idem-submit-1"))]),
  )
  let res1 = ctrl.dispatch("orderFlow:submit", submit_ctx)
  assert_eq(res1.outcome, Some(@runtime.DispatchOutcome::Applied))
  let aid = match res1.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ => fail("expected activityId in after_dispatch_context")
  }
  assert_eq(
    res1.after_dispatch_context.get("stateVersion"),
    Some(Json::number(1.0)),
  )
  assert_eq(
    res1.after_dispatch_context.get("completed"),
    Some(Json::boolean(false)),
  )
  assert_eq(
    res1.after_dispatch_context.get("customTag"),
    Some(Json::string("order:" + aid + ":yes")),
  )

  // Verify _InteractionEvent_ is uniquely bound via activityInteraction (R-03)
  let evs_after_1 = @activity.find_activity_events(ctrl, aid)
  assert_eq(evs_after_1.length(), 1)
  assert_eq(
    evs_after_1[0].get("interaction_name"),
    Some(@driver.SqlValue::Text("orderFlow:submit")),
  )
  let unbound_after_1 = ctrl.find_records(
    @core.interaction_event_entity_name,
    match_exp=@storage.MatchExp::IsNull("activity"),
  )
  assert_eq(unbound_after_1.length(), 0)

  // 3. Idempotent replay of completed head step returns Replayed with cached activityId,
  //    NOT ActivityStateError::InteractionNotAvailable!
  let replay1 = ctrl.dispatch("orderFlow:submit", submit_ctx)
  assert_eq(replay1.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(replay1.event_id, res1.event_id)
  assert_eq(
    replay1.after_dispatch_context.get("activityId"),
    Some(Json::string(aid)),
  )
  assert_eq(
    replay1.after_dispatch_context.get("stateVersion"),
    Some(Json::number(1.0)),
  )
  assert_eq(ctrl.find_records("Order").length(), 1)
  assert_eq(@activity.find_activity_events(ctrl, aid).length(), 1)

  // 3b. Cross-step userRef condition rejects self-approval (u_alice) with AdmissionDenied & zero mutations
  let self_app_err : Ref[@runtime.RuntimeError?] = Ref(None)
  ignore(
    ctrl.dispatch(
      "orderFlow:approve",
      @runtime.InteractionContext::new(
        user_id=Some("u_alice"),
        payload=Map([("activityId", @driver.SqlValue::Text(aid))]),
      ),
    ) catch {
      err => {
        self_app_err.val = Some(err)
        res1
      }
    },
  )
  match self_app_err.val {
    Some(err) =>
      match @activity.classify_runtime_error(err) {
        Some(
          @activity.ActivityStateError::AdmissionDenied(
            activity="orderFlow",
            interaction="approve",
            ..
          ),
        ) => ()
        _ => fail("expected AdmissionDenied for self-approval")
      }
    None => fail("expected AdmissionDenied on self-approval")
  }
  assert_eq(@activity.find_activity_events(ctrl, aid).length(), 1)

  // 4. Advance approve via ActivityManager::dispatch convenience entry (dual-entry parity)
  let approve_ctx = @runtime.InteractionContext::new(
    user_id=Some("u_bob"),
    metadata=Map([("idem_key", @driver.SqlValue::Text("idem-approve-1"))]),
  )
  let res2 = manager.dispatch(
    ctrl,
    "orderFlow",
    "approve",
    approve_ctx,
    activity_id=Some(aid),
  )
  assert_eq(res2.outcome, Some(@runtime.DispatchOutcome::Applied))
  assert_eq(
    res2.after_dispatch_context.get("stateVersion"),
    Some(Json::number(2.0)),
  )
  assert_eq(
    res2.after_dispatch_context.get("completed"),
    Some(Json::boolean(false)),
  )

  // 5. Pruned sibling branch `reject` must be rejected with InteractionNotAvailable
  let pruned_err : Ref[@runtime.RuntimeError?] = Ref(None)
  ignore(
    manager.dispatch(
      ctrl,
      "orderFlow",
      "reject",
      @runtime.InteractionContext::new(user_id=Some("u_bob")),
      activity_id=Some(aid),
    ) catch {
      err => {
        pruned_err.val = Some(err)
        res2
      }
    },
  )
  match pruned_err.val {
    Some(err) =>
      assert_eq(
        @activity.classify_runtime_error(err),
        Some(
          @activity.ActivityStateError::InteractionNotAvailable(
            activity="orderFlow",
            activity_id=aid,
            interaction="reject",
          ),
        ),
      )
    None => fail("expected InteractionNotAvailable on pruned branch")
  }

  // 6. Replay of already-completed approve step returns Replayed without error
  let replay2 = manager.dispatch(
    ctrl,
    "orderFlow",
    "approve",
    approve_ctx,
    activity_id=Some(aid),
  )
  assert_eq(replay2.outcome, Some(@runtime.DispatchOutcome::Replayed))
  assert_eq(replay2.event_id, res2.event_id)

  // 7. Complete workflow with finalize
  let res3 = manager.dispatch(
    ctrl,
    "orderFlow",
    "finalize",
    @runtime.InteractionContext::new(user_id=Some("u_bob")),
    activity_id=Some(aid),
  )
  assert_eq(
    res3.after_dispatch_context.get("stateVersion"),
    Some(Json::number(3.0)),
  )
  assert_eq(
    res3.after_dispatch_context.get("completed"),
    Some(Json::boolean(true)),
  )

  let (final_state, final_ver) = manager.get_state(ctrl, "orderFlow", aid)
  assert_true(final_state.is_completed())
  assert_eq(final_ver, 3L)
  assert_eq(@activity.find_activity_events(ctrl, aid).length(), 3)

  let orders = ctrl.find_records("Order")
  assert_eq(orders.length(), 1)
  assert_eq(orders[0].get("status"), Some(@driver.SqlValue::Text("finalized")))

  // 8. Verify R-03 multi-step BusinessTransactionScope event binding uniqueness
  let bt_res = ctrl.run_in_business_transaction(
    @runtime.BusinessTransactionOptions::new(name="bt_order_flow"),
    async fn(scope) {
      let r_a = scope.dispatch(
        "orderFlow:submit",
        @runtime.InteractionContext::new(
          user_id=Some("u_bt"),
          payload=Map([("item", @driver.SqlValue::Text("monitor"))]),
          metadata=Map([("idem_key", @driver.SqlValue::Text("bt-sub-1"))]),
        ),
      )
      let bt_aid = match r_a.after_dispatch_context.get("activityId") {
        Some(String(s)) => s
        _ => fail("expected bt activityId")
      }
      ignore(
        scope.dispatch(
          "orderFlow:reject",
          @activity.with_activity_id(
            @runtime.InteractionContext::new(user_id=Some("u_bt")),
            bt_aid,
          ),
        ),
      )
      bt_aid
    },
  )
  let bt_aid = bt_res.value
  let (bt_state, bt_ver) = manager.get_state(ctrl, "orderFlow", bt_aid)
  assert_true(bt_state.is_completed())
  assert_eq(bt_ver, 2L)
  assert_eq(@activity.find_activity_events(ctrl, bt_aid).length(), 2)
  assert_eq(
    ctrl
    .find_records(
      @core.interaction_event_entity_name,
      match_exp=@storage.MatchExp::IsNull("activity"),
    )
    .length(),
    0,
  )
}

///|
async fn run_c2_z4_cas_contract(driver : &@driver.DatabaseDriver) -> Unit {
  let step1 = mk_simple_interaction("start")
  let step2 = mk_simple_interaction("finish")
  let act = @activity.Activity::new("casFlow", interactions=[step1, step2], transfers=[
    @activity.Transfer::new("t_1_2", source="start", target="finish"),
  ])
  let manager = @activity.ActivityManager::new([act])
  let order_entity = @core.Entity::new("Order", properties=[
    @core.Property::string("code"),
  ])
  let schema = manager.build_schema(entities=[order_entity])
  let ctrl = @runtime.Controller::new(schema, driver)

  let inject_stale_cas : Ref[Bool] = Ref(false)
  manager.register_step_action("casFlow", "finish", async fn(wctx, _ictx, aid) {
    // Write a business fact inside this transaction
    ignore(
      wctx.create_fact(
        "Order",
        Map([("code", @driver.SqlValue::Text("ORD-CAS-1"))]),
      ),
    )
    if inject_stale_cas.val {
      // Simulate concurrent version bump after ActivityManager read stateVersion=1
      ignore(
        wctx.atomic_increment(
          @storage.AtomicTarget::RecordField(
            entity=@activity.activity_entity_name,
            record_id=aid,
            property="stateVersion",
          ),
          @driver.SqlValue::Int(1L),
        ),
      )
    }
  })
  manager.bind_controller(ctrl)
  // User-declared cross-step condition: approver must not be the original submitter
  ctrl.register_condition("not_self_approver", async fn(check_ctx) {
    let aid = match @activity.extract_activity_id(check_ctx.interaction_ctx) {
      Some(id) => id
      None => return false
    }
    let prior_submits = @activity.find_activity_events_in_condition(
      check_ctx,
      aid,
      interaction_name=Some("orderFlow:submit"),
    )
    if prior_submits.length() != 1 {
      return false
    }
    let submitter = prior_submits[0].get("user_id")
    match (submitter, check_ctx.interaction_ctx.user_id) {
      (Some(@driver.SqlValue::Text(s)), Some(u)) => s != u
      _ => false
    }
  })
  ctrl.setup()

  // Step 1 succeeds: stateVersion 0 -> 1
  let r1 = manager.dispatch(
    ctrl,
    "casFlow",
    "start",
    @runtime.InteractionContext::new(user_id=Some("u1")),
  )
  let aid = match r1.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ => fail("expected activityId")
  }
  assert_eq(
    r1.after_dispatch_context.get("stateVersion"),
    Some(Json::number(1.0)),
  )
  let (_, ver1) = manager.get_state(ctrl, "casFlow", aid)
  assert_eq(ver1, 1L)

  // Step 2 with stale version conflict: CAS returns false -> ConcurrentModification + FULL ROLLBACK
  inject_stale_cas.val = true
  let cas_err : Ref[@runtime.RuntimeError?] = Ref(None)
  ignore(
    manager.dispatch(
      ctrl,
      "casFlow",
      "finish",
      @runtime.InteractionContext::new(user_id=Some("u1")),
      activity_id=Some(aid),
    ) catch {
      err => {
        cas_err.val = Some(err)
        r1
      }
    },
  )
  match cas_err.val {
    Some(err) =>
      assert_eq(
        @activity.classify_runtime_error(err),
        Some(
          @activity.ActivityStateError::ConcurrentModification(
            activity="casFlow",
            activity_id=aid,
            interaction="finish",
          ),
        ),
      )
    None => fail("expected ConcurrentModification on stale CAS")
  }

  // Verify COMPLETE atomic rollback:
  // - Order business table has 0 rows (write rolled back)
  // - _InteractionEvent_ still has only the 1 start event (finish event rolled back)
  // - _Activity_ stateVersion is still 1 (simulated bump rolled back) and finish is still available
  assert_eq(ctrl.find_records("Order").length(), 0)
  assert_eq(@activity.find_activity_events(ctrl, aid).length(), 1)
  let (st_after_fail, ver_after_fail) = manager.get_state(ctrl, "casFlow", aid)
  assert_eq(ver_after_fail, 1L)
  assert_false(st_after_fail.is_completed())
  assert_eq(
    manager
    .get_activity_call("casFlow")
    .unwrap()
    .available_interactions(st_after_fail),
    ["finish"],
  )

  // Retry Step 2 cleanly without stale bump -> succeeds, stateVersion 1 -> 2, Order persisted
  inject_stale_cas.val = false
  let r2 = manager.dispatch(
    ctrl,
    "casFlow",
    "finish",
    @runtime.InteractionContext::new(user_id=Some("u1")),
    activity_id=Some(aid),
  )
  assert_eq(
    r2.after_dispatch_context.get("stateVersion"),
    Some(Json::number(2.0)),
  )
  assert_eq(
    r2.after_dispatch_context.get("completed"),
    Some(Json::boolean(true)),
  )
  assert_eq(ctrl.find_records("Order").length(), 1)
  assert_eq(@activity.find_activity_events(ctrl, aid).length(), 2)
  let (st_done, ver_done) = manager.get_state(ctrl, "casFlow", aid)
  assert_true(st_done.is_completed())
  assert_eq(ver_done, 2L)
}

///|
async test "[Q05-C2-Z1] ActivityManager schema/dispatch/idempotency vertical slice on SQLite" {
  let db = @driver.SqliteDriver::open_memory()
  run_c2_z1_vertical_contract(db)
  @driver.DatabaseDriver::close(db)
}

///|
async test "[Q05-C2-Z1] ActivityManager schema/dispatch/idempotency vertical slice on isolated PostgreSQL" {
  @driver.with_isolated_pg_db("act_c2_z1", max_connections=4, async fn(pg) {
    run_c2_z1_vertical_contract(pg)
  })
}

///|
async test "[Q05-C2-Z4] stateVersion monotonic CAS & stale-version rollback on SQLite" {
  let db = @driver.SqliteDriver::open_memory()
  run_c2_z4_cas_contract(db)
  @driver.DatabaseDriver::close(db)
}

///|
async test "[Q05-C2-Z4] stateVersion monotonic CAS & stale-version rollback on isolated PostgreSQL" {
  @driver.with_isolated_pg_db("act_c2_z4", max_connections=4, async fn(pg) {
    run_c2_z4_cas_contract(pg)
  })
}
