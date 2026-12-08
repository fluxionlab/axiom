///|
fn mk_wf_inter(
  name : String,
  conditions~ : @core.Conditions? = None,
  payload~ : @core.Payload? = None,
) -> @core.Interaction {
  @core.Interaction::new(
    name~,
    action=@core.Action::new(name, kind=@core.ActionKind::Custom(name)),
    payload~,
    conditions~,
  )
}

///|
fn parse_payload_text_field(rec : @storage.Record, field : String) -> String? {
  match rec.get("payload_json") {
    Some(@driver.SqlValue::Text(pj)) => {
      let parsed = @json.parse(pj) catch { _ => return None }
      match parsed {
        Object(obj) =>
          match obj.get(field) {
            Some(String(s)) => Some(s)
            _ => None
          }
        _ => None
      }
    }
    _ => None
  }
}

///|
/// Plugin DataBased `ComputationHandle` maintaining `WfUser.friend_count`
/// from `WfFriendship` fact writes without depending on `fluxionlab/axiom/computations`.
priv struct FriendCountHandle {
  handle_id : String
}

///|
impl @runtime.ComputationHandle for FriendCountHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for FriendCountHandle with fn target(_self) {
  @runtime.ComputationTarget::Property(entity="WfUser", property="friend_count")
}

///|
impl @runtime.ComputationHandle for FriendCountHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for FriendCountHandle with fn data_dep_sources(
  _self,
) {
  ["WfFriendship"]
}

///|
impl @runtime.ComputationHandle for FriendCountHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for FriendCountHandle with fn plan_incremental(
  _self,
  _event,
) {
  @runtime.IncrementalPlan::FullRecompute("recount user friendships")
}

///|
impl @runtime.ComputationHandle for FriendCountHandle with fn resolve_target_ids(
  _self,
  _ctx,
  event,
) {
  let ids : Array[String] = []
  let rec_opt = match event.record {
    Some(r) => Some(r)
    None => event.old_record
  }
  match rec_opt {
    Some(rec) => {
      match rec.get("user_a_id") {
        Some(@driver.SqlValue::Text(a)) => ids.push(a)
        _ => ()
      }
      match rec.get("user_b_id") {
        Some(@driver.SqlValue::Text(b)) => if !ids.contains(b) { ids.push(b) }
        _ => ()
      }
    }
    None => ()
  }
  ids
}

///|
impl @runtime.ComputationHandle for FriendCountHandle with fn compute_full(
  _self,
  ctx,
  host_id,
) {
  let uid = match host_id {
    Some(u) => u
    None => return @runtime.ComputationOutput::Value(@driver.SqlValue::Int(0L))
  }
  let all_links = ctx.find_records("WfFriendship")
  let mut cnt = 0L
  for link in all_links {
    let is_a = link.get("user_a_id") == Some(@driver.SqlValue::Text(uid))
    let is_b = link.get("user_b_id") == Some(@driver.SqlValue::Text(uid))
    if is_a || is_b {
      cnt = cnt + 1L
    }
  }
  @runtime.ComputationOutput::Value(@driver.SqlValue::Int(cnt))
}

///|
impl @runtime.ComputationHandle for FriendCountHandle with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _host_id,
  _last_value,
) {
  @runtime.ComputationOutput::FullRecomputeFallback("use full count")
}

///|
impl @runtime.ComputationHandle for FriendCountHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Plugin EventBased `ComputationHandle` implementing a derived state machine on
/// `WfFriendRequest.derived_stage` (`"pending"` -> `"accepted"` | `"rejected"` | `"cancelled"`).
priv struct FriendRequestStageHandle {
  handle_id : String
}

///|
impl @runtime.ComputationHandle for FriendRequestStageHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for FriendRequestStageHandle with fn target(
  _self,
) {
  @runtime.ComputationTarget::Property(
    entity="WfFriendRequest",
    property="derived_stage",
  )
}

///|
impl @runtime.ComputationHandle for FriendRequestStageHandle with fn kind(_self) {
  @runtime.ComputationKind::EventBased
}

///|
impl @runtime.ComputationHandle for FriendRequestStageHandle with fn data_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for FriendRequestStageHandle with fn event_dep_sources(
  _self,
) {
  [@core.interaction_event_entity_name]
}

///|
impl @runtime.ComputationHandle for FriendRequestStageHandle with fn plan_incremental(
  _self,
  _event,
) {
  @runtime.IncrementalPlan::Skip("event-based")
}

///|
impl @runtime.ComputationHandle for FriendRequestStageHandle with fn resolve_target_ids(
  _self,
  ctx,
  event,
) {
  match event.record {
    Some(rec) => {
      let iname = match rec.get("interaction_name") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => return []
      }
      if !iname.has_prefix("friendRequest:") {
        return []
      }
      let aid = match rec.get("activity") {
        Some(@driver.SqlValue::Text(a)) => a
        _ => {
          // Fallback: lookup activityInteraction relation by target_id = event.record_id
          let links = ctx.find_relations(
            @activity.activity_interaction_relation_name,
            target_id=Some(event.record_id),
          )
          if links.is_empty() {
            return []
          }
          match links[0].get("source_id") {
            Some(@driver.SqlValue::Text(a)) => a
            _ => return []
          }
        }
      }
      let reqs = ctx.find_records(
        "WfFriendRequest",
        match_exp=@storage.MatchExp::Eq(
          "activity_ref",
          @driver.SqlValue::Text(aid),
        ),
      )
      let ids : Array[String] = []
      for r in reqs {
        match r.id() {
          Some(id) => ids.push(id)
          None => ()
        }
      }
      ids
    }
    None => []
  }
}

///|
impl @runtime.ComputationHandle for FriendRequestStageHandle with fn compute_full(
  _self,
  _ctx,
  _host_id,
) {
  @runtime.ComputationOutput::Value(@driver.SqlValue::Text("pending"))
}

///|
impl @runtime.ComputationHandle for FriendRequestStageHandle with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _host_id,
  _last_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for FriendRequestStageHandle with fn apply_event(
  _self,
  _ctx,
  event,
  _host_id,
  _current_value,
) {
  match event.record {
    Some(rec) =>
      match rec.get("interaction_name") {
        Some(@driver.SqlValue::Text("friendRequest:sendRequest")) =>
          @runtime.ComputationOutput::Value(@driver.SqlValue::Text("pending"))
        Some(@driver.SqlValue::Text("friendRequest:approve")) =>
          @runtime.ComputationOutput::Value(@driver.SqlValue::Text("accepted"))
        Some(@driver.SqlValue::Text("friendRequest:reject")) =>
          @runtime.ComputationOutput::Value(@driver.SqlValue::Text("rejected"))
        Some(@driver.SqlValue::Text("friendRequest:cancel")) =>
          @runtime.ComputationOutput::Value(@driver.SqlValue::Text("cancelled"))
        _ => @runtime.ComputationOutput::Skip
      }
    None => @runtime.ComputationOutput::Skip
  }
}

///|
async fn expect_wf_error(
  manager : @activity.ActivityManager,
  ctrl : @runtime.Controller,
  activity_name : String,
  interaction_name : String,
  ctx : @runtime.InteractionContext,
  activity_id~ : String? = None,
) -> @activity.ActivityStateError {
  let caught : Ref[@runtime.RuntimeError?] = Ref(None)
  ignore(
    manager.dispatch(ctrl, activity_name, interaction_name, ctx, activity_id~),
  ) catch {
    err => caught.val = Some(err)
  }
  match caught.val {
    Some(e) =>
      match @activity.classify_runtime_error(e) {
        Some(se) => se
        None => fail("expected ActivityStateError, got: " + rt_err_text(e))
      }
    None =>
      fail("expected failure for " + activity_name + ":" + interaction_name)
  }
}

///|
/// Workflow 1: Friend Request (`sendRequest -> Any(approve / reject / cancel)`)
/// with cross-step `userRef` guards, Friendship entity/relation, and `@runtime.ComputationHandle`
/// derived friend_count + derived_stage state machine.
async fn run_friend_request_workflow(driver : &@driver.DatabaseDriver) -> Unit {
  let send_req = mk_wf_inter(
    "sendRequest",
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "to_user_id",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  let only_recipient = @core.Conditions::single(
    @core.Condition::new(
      "fr_only_recipient",
      handler_name=Some("fr_only_recipient"),
    ),
  )
  let only_requester = @core.Conditions::single(
    @core.Condition::new(
      "fr_only_requester",
      handler_name=Some("fr_only_requester"),
    ),
  )
  let approve = mk_wf_inter("approve", conditions=Some(only_recipient))
  let reject = mk_wf_inter("reject", conditions=Some(only_recipient))
  let cancel = mk_wf_inter("cancel", conditions=Some(only_requester))

  let fr_activity = @activity.Activity::new(
    "friendRequest",
    interactions=[send_req],
    groups=[
      @activity.ActivityGroup::any("decision", [
        @activity.Activity::new("approveBranch", interactions=[approve]),
        @activity.Activity::new("rejectBranch", interactions=[reject]),
        @activity.Activity::new("cancelBranch", interactions=[cancel]),
      ]),
    ],
    transfers=[
      @activity.Transfer::new(
        "t_send_dec",
        source="sendRequest",
        target="decision",
      ),
    ],
  )

  let manager = @activity.ActivityManager::new([fr_activity])

  let user_entity = @core.Entity::new("WfUser", properties=[
    @core.Property::string("username"),
    @core.Property::int(
      "friend_count",
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "wf_friend_count",
          data_deps: [],
          event_deps: [],
          attribute_query: [],
          use_last_value: false,
          async_config: None,
          config: None,
        }),
      ),
    ),
  ])
  let request_entity = @core.Entity::new("WfFriendRequest", properties=[
    @core.Property::string("requester_id"),
    @core.Property::string("recipient_id"),
    @core.Property::string("activity_ref"),
    @core.Property::string(
      "derived_stage",
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "wf_friend_request_stage",
          data_deps: [],
          event_deps: [],
          attribute_query: [],
          use_last_value: false,
          async_config: None,
          config: None,
        }),
      ),
    ),
  ])
  let friendship_entity = @core.Entity::new("WfFriendship", properties=[
    @core.Property::string("user_a_id"),
    @core.Property::string("user_b_id"),
    @core.Property::string("activity_ref"),
  ])
  let friends_rel = @core.Relation::new(
    name=Some("wfFriends"),
    source="WfUser",
    source_property="friends_out",
    target="WfUser",
    target_property="friends_in",
    cardinality=@core.Cardinality::ManyToMany,
  )

  let schema = manager.build_schema(
    entities=[user_entity, request_entity, friendship_entity],
    relations=[friends_rel],
  )
  let ctrl = @runtime.Controller::new(schema, driver)
  ctrl.register_computation(FriendCountHandle::{
    handle_id: "comp:wf_friend_count",
  })
  ctrl.register_computation(FriendRequestStageHandle::{
    handle_id: "comp:wf_friend_request_stage",
  })

  manager.register_step_action("friendRequest", "sendRequest", async fn(
    wctx,
    ictx,
    aid,
  ) {
    let from_uid = ictx.user_id.unwrap_or("")
    let to_uid = match ictx.payload.get("to_user_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    ignore(
      wctx.create_fact(
        "WfFriendRequest",
        Map([
          ("requester_id", @driver.SqlValue::Text(from_uid)),
          ("recipient_id", @driver.SqlValue::Text(to_uid)),
          ("activity_ref", @driver.SqlValue::Text(aid)),
        ]),
      ),
    )
  })
  manager.register_step_action("friendRequest", "approve", async fn(
    wctx,
    _ictx,
    aid,
  ) {
    let req = wctx
      .find_one(
        "WfFriendRequest",
        @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid)),
      )
      .unwrap()
    let user_a = match req.get("requester_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let user_b = match req.get("recipient_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    ignore(
      wctx.create_fact(
        "WfFriendship",
        Map([
          ("user_a_id", @driver.SqlValue::Text(user_a)),
          ("user_b_id", @driver.SqlValue::Text(user_b)),
          ("activity_ref", @driver.SqlValue::Text(aid)),
        ]),
      ),
    )
    ignore(wctx.create_relation("wfFriends", user_a, user_b))
  })
  manager.bind_controller(ctrl)

  // Cross-step userRef guards reading historical `friendRequest:sendRequest` event
  ctrl.register_condition("fr_only_recipient", async fn(check_ctx) {
    let aid = match @activity.extract_activity_id(check_ctx.interaction_ctx) {
      Some(id) => id
      None => return false
    }
    let evs = @activity.find_activity_events_in_condition(
      check_ctx,
      aid,
      interaction_name=Some("friendRequest:sendRequest"),
    )
    if evs.length() != 1 {
      return false
    }
    match
      (
        parse_payload_text_field(evs[0], "to_user_id"),
        check_ctx.interaction_ctx.user_id,
      ) {
      (Some(recipient), Some(caller)) => recipient == caller
      _ => false
    }
  })
  ctrl.register_condition("fr_only_requester", async fn(check_ctx) {
    let aid = match @activity.extract_activity_id(check_ctx.interaction_ctx) {
      Some(id) => id
      None => return false
    }
    let evs = @activity.find_activity_events_in_condition(
      check_ctx,
      aid,
      interaction_name=Some("friendRequest:sendRequest"),
    )
    if evs.length() != 1 {
      return false
    }
    match (evs[0].get("user_id"), check_ctx.interaction_ctx.user_id) {
      (Some(@driver.SqlValue::Text(requester)), Some(caller)) =>
        requester == caller
      _ => false
    }
  })

  ctrl.setup()

  // Seed users Alice, Bob, Charlie
  let alice_id = ctrl
    .create_fact("WfUser", Map([("username", @driver.SqlValue::Text("alice"))]))
    .id()
    .unwrap()
  let bob_id = ctrl
    .create_fact("WfUser", Map([("username", @driver.SqlValue::Text("bob"))]))
    .id()
    .unwrap()
  let charlie_id = ctrl
    .create_fact(
      "WfUser",
      Map([("username", @driver.SqlValue::Text("charlie"))]),
    )
    .id()
    .unwrap()

  // Instance 1: Alice -> Bob (Approved)
  let r1 = manager.dispatch(
    ctrl,
    "friendRequest",
    "sendRequest",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([("to_user_id", @driver.SqlValue::Text(bob_id))]),
    ),
  )
  let aid1 = match r1.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ => fail("expected aid1")
  }
  let req1_pending = ctrl
    .find_one(
      "WfFriendRequest",
      @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid1)),
    )
    .unwrap()
  assert_eq(
    req1_pending.get("derived_stage"),
    Some(@driver.SqlValue::Text("pending")),
  )

  // Unauthorized calls: Alice cannot approve own request; Charlie cannot approve; Bob cannot cancel
  match
    expect_wf_error(
      manager,
      ctrl,
      "friendRequest",
      "approve",
      @runtime.InteractionContext::new(user_id=Some(alice_id)),
      activity_id=Some(aid1),
    ) {
    @activity.ActivityStateError::AdmissionDenied(
      activity="friendRequest",
      interaction="approve",
      ..
    ) => ()
    other =>
      fail(
        "expected AdmissionDenied for self-approve, got " + act_err_text(other),
      )
  }
  match
    expect_wf_error(
      manager,
      ctrl,
      "friendRequest",
      "approve",
      @runtime.InteractionContext::new(user_id=Some(charlie_id)),
      activity_id=Some(aid1),
    ) {
    @activity.ActivityStateError::AdmissionDenied(
      activity="friendRequest",
      interaction="approve",
      ..
    ) => ()
    other =>
      fail(
        "expected AdmissionDenied for charlie approve, got " +
        act_err_text(other),
      )
  }
  match
    expect_wf_error(
      manager,
      ctrl,
      "friendRequest",
      "cancel",
      @runtime.InteractionContext::new(user_id=Some(bob_id)),
      activity_id=Some(aid1),
    ) {
    @activity.ActivityStateError::AdmissionDenied(
      activity="friendRequest",
      interaction="cancel",
      ..
    ) => ()
    other =>
      fail(
        "expected AdmissionDenied for bob cancel, got " + act_err_text(other),
      )
  }
  assert_eq(ctrl.find_records("WfFriendship").length(), 0)
  assert_eq(@activity.find_activity_events(ctrl, aid1).length(), 1)

  // Bob approves -> Friendship + wfFriends relation + derived friend_count == 1 + derived_stage == "accepted"
  let r1_app = manager.dispatch(
    ctrl,
    "friendRequest",
    "approve",
    @runtime.InteractionContext::new(user_id=Some(bob_id)),
    activity_id=Some(aid1),
  )
  assert_eq(
    r1_app.after_dispatch_context.get("completed"),
    Some(Json::boolean(true)),
  )
  assert_eq(
    r1_app.after_dispatch_context.get("stateVersion"),
    Some(Json::number(2.0)),
  )
  assert_eq(ctrl.find_records("WfFriendship").length(), 1)
  assert_eq(
    ctrl.find_relations("wfFriends", source_id=Some(alice_id)).length(),
    1,
  )
  let alice_after = ctrl
    .find_one(
      "WfUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(alice_id)),
    )
    .unwrap()
  let bob_after = ctrl
    .find_one(
      "WfUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bob_id)),
    )
    .unwrap()
  let charlie_after = ctrl
    .find_one(
      "WfUser",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(charlie_id)),
    )
    .unwrap()
  assert_eq(alice_after.get("friend_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(bob_after.get("friend_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(charlie_after.get("friend_count"), Some(@driver.SqlValue::Int(0L)))

  let req1_done = ctrl
    .find_one(
      "WfFriendRequest",
      @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid1)),
    )
    .unwrap()
  assert_eq(
    req1_done.get("derived_stage"),
    Some(@driver.SqlValue::Text("accepted")),
  )

  // Pruned siblings `reject` & `cancel` must fail with InteractionNotAvailable
  assert_eq(
    expect_wf_error(
      manager,
      ctrl,
      "friendRequest",
      "reject",
      @runtime.InteractionContext::new(user_id=Some(bob_id)),
      activity_id=Some(aid1),
    ),
    @activity.ActivityStateError::InteractionNotAvailable(
      activity="friendRequest",
      activity_id=aid1,
      interaction="reject",
    ),
  )

  // Instance 2: Alice -> Charlie (Rejected by Charlie)
  let r2 = manager.dispatch(
    ctrl,
    "friendRequest",
    "sendRequest",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([("to_user_id", @driver.SqlValue::Text(charlie_id))]),
    ),
  )
  let aid2 = match r2.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ => fail("expected aid2")
  }
  ignore(
    manager.dispatch(
      ctrl,
      "friendRequest",
      "reject",
      @runtime.InteractionContext::new(user_id=Some(charlie_id)),
      activity_id=Some(aid2),
    ),
  )
  let req2_done = ctrl
    .find_one(
      "WfFriendRequest",
      @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid2)),
    )
    .unwrap()
  assert_eq(
    req2_done.get("derived_stage"),
    Some(@driver.SqlValue::Text("rejected")),
  )
  assert_eq(ctrl.find_records("WfFriendship").length(), 1)

  // Instance 3: Bob -> Charlie (Cancelled by Bob)
  let r3 = manager.dispatch(
    ctrl,
    "friendRequest",
    "sendRequest",
    @runtime.InteractionContext::new(
      user_id=Some(bob_id),
      payload=Map([("to_user_id", @driver.SqlValue::Text(charlie_id))]),
    ),
  )
  let aid3 = match r3.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ => fail("expected aid3")
  }
  ignore(
    manager.dispatch(
      ctrl,
      "friendRequest",
      "cancel",
      @runtime.InteractionContext::new(user_id=Some(bob_id)),
      activity_id=Some(aid3),
    ),
  )
  let req3_done = ctrl
    .find_one(
      "WfFriendRequest",
      @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid3)),
    )
    .unwrap()
  assert_eq(
    req3_done.get("derived_stage"),
    Some(@driver.SqlValue::Text("cancelled")),
  )
  assert_eq(ctrl.find_records("WfFriendship").length(), 1)
}

///|
fn role_condition(cond_name : String, role : String) -> @core.Conditions {
  @core.Conditions::single(
    @core.Condition::new(cond_name, handler_name=Some("role_guard_" + role)),
  )
}

///|
fn register_role_guards(
  ctrl : @runtime.Controller,
  roles : Array[String],
) -> Unit {
  for role in roles {
    let expected = role
    ctrl.register_condition("role_guard_" + expected, fn(check_ctx) {
      match check_ctx.interaction_ctx.metadata.get("role") {
        Some(@driver.SqlValue::Text(actual)) => actual == expected
        _ => false
      }
    })
  }
}

///|
/// Workflow 2: Multi-Role Approval (`submitExpense -> ExclusiveSplit(amount) ->
/// [autoApprove | Race(managerApprove, directorApprove) | Every(financeSignoff, legalSignoff)]
/// -> ExclusiveJoin -> archiveExpense`).
async fn run_multi_role_approval_workflow(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let submit = mk_wf_inter(
    "submitExpense",
    conditions=Some(role_condition("exp_emp", "employee")),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "amount",
          @core.PayloadItemType::Scalar(@core.ScalarType::Int),
          required=true,
        ),
        @core.PayloadItem::new(
          "title",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  let auto_app = mk_wf_inter(
    "autoApprove",
    conditions=Some(role_condition("exp_auto_mgr", "manager")),
  )
  let mgr_app = mk_wf_inter(
    "managerApprove",
    conditions=Some(role_condition("exp_race_mgr", "manager")),
  )
  let dir_app = mk_wf_inter(
    "directorApprove",
    conditions=Some(role_condition("exp_race_dir", "director")),
  )
  let fin_sign = mk_wf_inter(
    "financeSignoff",
    conditions=Some(role_condition("exp_every_fin", "finance")),
  )
  let leg_sign = mk_wf_inter(
    "legalSignoff",
    conditions=Some(role_condition("exp_every_leg", "legal")),
  )
  let archive = mk_wf_inter(
    "archiveExpense",
    conditions=Some(role_condition("exp_auditor", "auditor")),
  )

  let race_group = @activity.ActivityGroup::race("midTierRace", [
    @activity.Activity::new("mgrRaceBranch", interactions=[mgr_app]),
    @activity.Activity::new("dirRaceBranch", interactions=[dir_app]),
  ])
  let every_group = @activity.ActivityGroup::every("highTierSignoff", [
    @activity.Activity::new("finSignBranch", interactions=[fin_sign]),
    @activity.Activity::new("legSignBranch", interactions=[leg_sign]),
  ])

  let exp_activity = @activity.Activity::new(
    "expenseApproval",
    interactions=[submit, auto_app, archive],
    groups=[race_group, every_group],
    gateways=[
      @activity.Gateway::exclusive_split("tierRouter"),
      @activity.Gateway::exclusive_join("tierJoin"),
    ],
    transfers=[
      @activity.Transfer::new(
        "t_sub_router",
        source="submitExpense",
        target="tierRouter",
      ),
      @activity.Transfer::conditional(
        "t_small",
        source="tierRouter",
        target="autoApprove",
        predicate=@core.BoolExp::atom(
          "payload.amount",
          @core.MatchOp::Lte(Json::number(100.0)),
        ),
      ),
      @activity.Transfer::conditional(
        "t_mid",
        source="tierRouter",
        target="midTierRace",
        predicate=@core.BoolExp::and_(
          @core.BoolExp::atom(
            "payload.amount",
            @core.MatchOp::Gt(Json::number(100.0)),
          ),
          @core.BoolExp::atom(
            "payload.amount",
            @core.MatchOp::Lte(Json::number(1000.0)),
          ),
        ),
      ),
      @activity.Transfer::default_branch(
        "t_high_default",
        source="tierRouter",
        target="highTierSignoff",
      ),
      @activity.Transfer::new(
        "t_auto_join",
        source="autoApprove",
        target="tierJoin",
      ),
      @activity.Transfer::new(
        "t_mid_join",
        source="midTierRace",
        target="tierJoin",
      ),
      @activity.Transfer::new(
        "t_high_join",
        source="highTierSignoff",
        target="tierJoin",
      ),
      @activity.Transfer::new(
        "t_join_arch",
        source="tierJoin",
        target="archiveExpense",
      ),
    ],
  )

  let manager = @activity.ActivityManager::new([exp_activity])
  let expense_entity = @core.Entity::new("WfExpense", properties=[
    @core.Property::string("title"),
    @core.Property::int("amount"),
    @core.Property::string("status"),
    @core.Property::string("activity_ref"),
  ])
  let audit_entity = @core.Entity::new("WfApprovalAudit", properties=[
    @core.Property::string("activity_ref"),
    @core.Property::string("step"),
    @core.Property::string("actor"),
  ])
  let schema = manager.build_schema(entities=[expense_entity, audit_entity])
  let ctrl = @runtime.Controller::new(schema, driver)

  manager.register_step_action("expenseApproval", "submitExpense", async fn(
    wctx,
    ictx,
    aid,
  ) {
    let title = match ictx.payload.get("title") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let amount = match ictx.payload.get("amount") {
      Some(@driver.SqlValue::Int(v)) => v
      _ => 0L
    }
    ignore(
      wctx.create_fact(
        "WfExpense",
        Map([
          ("title", @driver.SqlValue::Text(title)),
          ("amount", @driver.SqlValue::Int(amount)),
          ("status", @driver.SqlValue::Text("submitted")),
          ("activity_ref", @driver.SqlValue::Text(aid)),
        ]),
      ),
    )
    ignore(
      wctx.create_fact(
        "WfApprovalAudit",
        Map([
          ("activity_ref", @driver.SqlValue::Text(aid)),
          ("step", @driver.SqlValue::Text("submitExpense")),
          ("actor", @driver.SqlValue::Text(ictx.user_id.unwrap_or(""))),
        ]),
      ),
    )
  })
  let approval_steps = [
    ("autoApprove", "approved_small"),
    ("managerApprove", "approved_mid_mgr"),
    ("directorApprove", "approved_mid_dir"),
    ("financeSignoff", "finance_signed"),
    ("legalSignoff", "legal_signed"),
    ("archiveExpense", "archived"),
  ]
  for pair in approval_steps {
    let (step_name, next_status) = pair
    manager.register_step_action("expenseApproval", step_name, async fn(
      wctx,
      ictx,
      aid,
    ) {
      ignore(
        wctx.update_fact(
          "WfExpense",
          @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid)),
          Map([("status", @driver.SqlValue::Text(next_status))]),
        ),
      )
      ignore(
        wctx.create_fact(
          "WfApprovalAudit",
          Map([
            ("activity_ref", @driver.SqlValue::Text(aid)),
            ("step", @driver.SqlValue::Text(step_name)),
            ("actor", @driver.SqlValue::Text(ictx.user_id.unwrap_or(""))),
          ]),
        ),
      )
    })
  }
  manager.bind_controller(ctrl)
  register_role_guards(ctrl, [
    "employee", "manager", "director", "finance", "legal", "auditor",
  ])
  ctrl.setup()

  let role_ctx = fn(
    user : String,
    role : String,
  ) -> @runtime.InteractionContext {
    @runtime.InteractionContext::new(
      user_id=Some(user),
      metadata=Map([("role", @driver.SqlValue::Text(role))]),
    )
  }

  // Path 1: Small expense ($50) -> autoApprove -> archiveExpense
  let r_sm = manager.dispatch(
    ctrl,
    "expenseApproval",
    "submitExpense",
    @runtime.InteractionContext::new(
      user_id=Some("emp1"),
      payload=Map([
        ("title", @driver.SqlValue::Text("notebooks")),
        ("amount", @driver.SqlValue::Int(50L)),
      ]),
      metadata=Map([("role", @driver.SqlValue::Text("employee"))]),
    ),
  )
  let aid_sm = match r_sm.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ => fail("expected aid_sm")
  }
  // Mid/high steps unavailable
  assert_eq(
    expect_wf_error(
      manager,
      ctrl,
      "expenseApproval",
      "financeSignoff",
      role_ctx("fin1", "finance"),
      activity_id=Some(aid_sm),
    ),
    @activity.ActivityStateError::InteractionNotAvailable(
      activity="expenseApproval",
      activity_id=aid_sm,
      interaction="financeSignoff",
    ),
  )
  ignore(
    manager.dispatch(
      ctrl,
      "expenseApproval",
      "autoApprove",
      role_ctx("mgr1", "manager"),
      activity_id=Some(aid_sm),
    ),
  )
  // Wrong role for archiveExpense -> AdmissionDenied + zero audit write
  match
    expect_wf_error(
      manager,
      ctrl,
      "expenseApproval",
      "archiveExpense",
      role_ctx("mgr1", "manager"),
      activity_id=Some(aid_sm),
    ) {
    @activity.ActivityStateError::AdmissionDenied(..) => ()
    other =>
      fail(
        "expected AdmissionDenied for non-auditor archive, got " +
        act_err_text(other),
      )
  }
  let r_sm_done = manager.dispatch(
    ctrl,
    "expenseApproval",
    "archiveExpense",
    role_ctx("aud1", "auditor"),
    activity_id=Some(aid_sm),
  )
  assert_eq(
    r_sm_done.after_dispatch_context.get("completed"),
    Some(Json::boolean(true)),
  )
  assert_eq(
    r_sm_done.after_dispatch_context.get("stateVersion"),
    Some(Json::number(3.0)),
  )

  // Path 2: Mid expense ($500) -> Race(managerApprove, directorApprove) -> director wins -> archive
  let r_mid = manager.dispatch(
    ctrl,
    "expenseApproval",
    "submitExpense",
    @runtime.InteractionContext::new(
      user_id=Some("emp2"),
      payload=Map([
        ("title", @driver.SqlValue::Text("monitor")),
        ("amount", @driver.SqlValue::Int(500L)),
      ]),
      metadata=Map([("role", @driver.SqlValue::Text("employee"))]),
    ),
  )
  let aid_mid = match r_mid.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ => fail("expected aid_mid")
  }
  ignore(
    manager.dispatch(
      ctrl,
      "expenseApproval",
      "directorApprove",
      role_ctx("dir1", "director"),
      activity_id=Some(aid_mid),
    ),
  )
  // Losing race branch `managerApprove` is immediately unavailable
  assert_eq(
    expect_wf_error(
      manager,
      ctrl,
      "expenseApproval",
      "managerApprove",
      role_ctx("mgr1", "manager"),
      activity_id=Some(aid_mid),
    ),
    @activity.ActivityStateError::InteractionNotAvailable(
      activity="expenseApproval",
      activity_id=aid_mid,
      interaction="managerApprove",
    ),
  )
  let r_mid_done = manager.dispatch(
    ctrl,
    "expenseApproval",
    "archiveExpense",
    role_ctx("aud1", "auditor"),
    activity_id=Some(aid_mid),
  )
  assert_eq(
    r_mid_done.after_dispatch_context.get("completed"),
    Some(Json::boolean(true)),
  )
  assert_eq(
    r_mid_done.after_dispatch_context.get("stateVersion"),
    Some(Json::number(3.0)),
  )

  // Path 3: High expense ($5000) -> DefaultBranch -> Every(financeSignoff, legalSignoff) -> archive
  let r_hi = manager.dispatch(
    ctrl,
    "expenseApproval",
    "submitExpense",
    @runtime.InteractionContext::new(
      user_id=Some("emp3"),
      payload=Map([
        ("title", @driver.SqlValue::Text("gpu_cluster")),
        ("amount", @driver.SqlValue::Int(5000L)),
      ]),
      metadata=Map([("role", @driver.SqlValue::Text("employee"))]),
    ),
  )
  let aid_hi = match r_hi.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ => fail("expected aid_hi")
  }
  // Wrong role trying financeSignoff -> AdmissionDenied
  match
    expect_wf_error(
      manager,
      ctrl,
      "expenseApproval",
      "financeSignoff",
      role_ctx("emp3", "employee"),
      activity_id=Some(aid_hi),
    ) {
    @activity.ActivityStateError::AdmissionDenied(..) => ()
    other =>
      fail(
        "expected AdmissionDenied for employee on financeSignoff, got " +
        act_err_text(other),
      )
  }
  // Finance signs off -> archive still blocked until Legal also signs!
  ignore(
    manager.dispatch(
      ctrl,
      "expenseApproval",
      "financeSignoff",
      role_ctx("fin1", "finance"),
      activity_id=Some(aid_hi),
    ),
  )
  assert_eq(
    expect_wf_error(
      manager,
      ctrl,
      "expenseApproval",
      "archiveExpense",
      role_ctx("aud1", "auditor"),
      activity_id=Some(aid_hi),
    ),
    @activity.ActivityStateError::InteractionNotAvailable(
      activity="expenseApproval",
      activity_id=aid_hi,
      interaction="archiveExpense",
    ),
  )
  // Duplicate financeSignoff blocked
  assert_eq(
    expect_wf_error(
      manager,
      ctrl,
      "expenseApproval",
      "financeSignoff",
      role_ctx("fin1", "finance"),
      activity_id=Some(aid_hi),
    ),
    @activity.ActivityStateError::InteractionNotAvailable(
      activity="expenseApproval",
      activity_id=aid_hi,
      interaction="financeSignoff",
    ),
  )
  // Finance trying legalSignoff -> AdmissionDenied
  match
    expect_wf_error(
      manager,
      ctrl,
      "expenseApproval",
      "legalSignoff",
      role_ctx("fin1", "finance"),
      activity_id=Some(aid_hi),
    ) {
    @activity.ActivityStateError::AdmissionDenied(..) => ()
    other =>
      fail(
        "expected AdmissionDenied for finance on legalSignoff, got " +
        act_err_text(other),
      )
  }
  // Legal signs off -> archive unlocks and completes!
  ignore(
    manager.dispatch(
      ctrl,
      "expenseApproval",
      "legalSignoff",
      role_ctx("leg1", "legal"),
      activity_id=Some(aid_hi),
    ),
  )
  let r_hi_done = manager.dispatch(
    ctrl,
    "expenseApproval",
    "archiveExpense",
    role_ctx("aud1", "auditor"),
    activity_id=Some(aid_hi),
  )
  assert_eq(
    r_hi_done.after_dispatch_context.get("completed"),
    Some(Json::boolean(true)),
  )
  assert_eq(
    r_hi_done.after_dispatch_context.get("stateVersion"),
    Some(Json::number(4.0)),
  )

  let hi_audits = ctrl.find_records(
    "WfApprovalAudit",
    match_exp=@storage.MatchExp::Eq(
      "activity_ref",
      @driver.SqlValue::Text(aid_hi),
    ),
  )
  assert_eq(hi_audits.length(), 4)
  let hi_exp = ctrl
    .find_one(
      "WfExpense",
      @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid_hi)),
    )
    .unwrap()
  assert_eq(hi_exp.get("status"), Some(@driver.SqlValue::Text("archived")))
}

///|
/// Workflow 3: Order Fulfillment (`createOrder -> ParallelSplit ->
/// [pickItems -> packOrder || capturePayment -> issueInvoice] -> ParallelJoin
/// -> shipOrder -> confirmDelivery`).
async fn run_order_fulfillment_workflow(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let create_order = mk_wf_inter(
    "createOrder",
    conditions=Some(role_condition("of_cust_create", "customer")),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "sku",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  let pick_items = mk_wf_inter(
    "pickItems",
    conditions=Some(role_condition("of_wh_pick", "warehouse")),
  )
  let pack_order = mk_wf_inter(
    "packOrder",
    conditions=Some(role_condition("of_wh_pack", "warehouse")),
  )
  let capture_payment = mk_wf_inter(
    "capturePayment",
    conditions=Some(role_condition("of_bill_pay", "billing")),
  )
  let issue_invoice = mk_wf_inter(
    "issueInvoice",
    conditions=Some(role_condition("of_bill_inv", "billing")),
  )
  let ship_order = mk_wf_inter(
    "shipOrder",
    conditions=Some(role_condition("of_log_ship", "logistics")),
  )
  let confirm_delivery = mk_wf_inter(
    "confirmDelivery",
    conditions=Some(
      @core.Conditions::and_(
        role_condition("of_cust_confirm", "customer"),
        @core.Conditions::single(
          @core.Condition::new(
            "of_only_order_owner",
            handler_name=Some("of_only_order_owner"),
          ),
        ),
      ),
    ),
  )

  let of_activity = @activity.Activity::new(
    "orderFulfillment",
    interactions=[
      create_order, pick_items, pack_order, capture_payment, issue_invoice, ship_order,
      confirm_delivery,
    ],
    gateways=[
      @activity.Gateway::parallel_split("fulfillSplit"),
      @activity.Gateway::parallel_join("fulfillJoin"),
    ],
    transfers=[
      @activity.Transfer::new(
        "t_of_0",
        source="createOrder",
        target="fulfillSplit",
      ),
      @activity.Transfer::new(
        "t_of_wh1",
        source="fulfillSplit",
        target="pickItems",
      ),
      @activity.Transfer::new(
        "t_of_wh2",
        source="pickItems",
        target="packOrder",
      ),
      @activity.Transfer::new(
        "t_of_wh3",
        source="packOrder",
        target="fulfillJoin",
      ),
      @activity.Transfer::new(
        "t_of_b1",
        source="fulfillSplit",
        target="capturePayment",
      ),
      @activity.Transfer::new(
        "t_of_b2",
        source="capturePayment",
        target="issueInvoice",
      ),
      @activity.Transfer::new(
        "t_of_b3",
        source="issueInvoice",
        target="fulfillJoin",
      ),
      @activity.Transfer::new(
        "t_of_ship",
        source="fulfillJoin",
        target="shipOrder",
      ),
      @activity.Transfer::new(
        "t_of_deliv",
        source="shipOrder",
        target="confirmDelivery",
      ),
    ],
  )

  let manager = @activity.ActivityManager::new([of_activity])
  let order_e = @core.Entity::new("WfFulfillmentOrder", properties=[
    @core.Property::string("sku"),
    @core.Property::string("status"),
    @core.Property::string("activity_ref"),
  ])
  let wh_e = @core.Entity::new("WfWarehouseTask", properties=[
    @core.Property::string("stage"),
    @core.Property::string("activity_ref"),
  ])
  let inv_e = @core.Entity::new("WfInvoice", properties=[
    @core.Property::string("status"),
    @core.Property::string("activity_ref"),
  ])
  let ship_e = @core.Entity::new("WfShipment", properties=[
    @core.Property::string("status"),
    @core.Property::string("activity_ref"),
  ])

  let schema = manager.build_schema(entities=[order_e, wh_e, inv_e, ship_e])
  let ctrl = @runtime.Controller::new(schema, driver)

  manager.register_step_action("orderFulfillment", "createOrder", async fn(
    wctx,
    ictx,
    aid,
  ) {
    let sku = match ictx.payload.get("sku") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    ignore(
      wctx.create_fact(
        "WfFulfillmentOrder",
        Map([
          ("sku", @driver.SqlValue::Text(sku)),
          ("status", @driver.SqlValue::Text("created")),
          ("activity_ref", @driver.SqlValue::Text(aid)),
        ]),
      ),
    )
  })
  manager.register_step_action("orderFulfillment", "pickItems", async fn(
    wctx,
    _ictx,
    aid,
  ) {
    ignore(
      wctx.create_fact(
        "WfWarehouseTask",
        Map([
          ("stage", @driver.SqlValue::Text("picked")),
          ("activity_ref", @driver.SqlValue::Text(aid)),
        ]),
      ),
    )
  })
  manager.register_step_action("orderFulfillment", "packOrder", async fn(
    wctx,
    _ictx,
    aid,
  ) {
    ignore(
      wctx.update_fact(
        "WfWarehouseTask",
        @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid)),
        Map([("stage", @driver.SqlValue::Text("packed"))]),
      ),
    )
  })
  manager.register_step_action("orderFulfillment", "capturePayment", async fn(
    wctx,
    _ictx,
    aid,
  ) {
    ignore(
      wctx.create_fact(
        "WfInvoice",
        Map([
          ("status", @driver.SqlValue::Text("paid")),
          ("activity_ref", @driver.SqlValue::Text(aid)),
        ]),
      ),
    )
  })
  manager.register_step_action("orderFulfillment", "issueInvoice", async fn(
    wctx,
    _ictx,
    aid,
  ) {
    ignore(
      wctx.update_fact(
        "WfInvoice",
        @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid)),
        Map([("status", @driver.SqlValue::Text("invoiced"))]),
      ),
    )
  })
  manager.register_step_action("orderFulfillment", "shipOrder", async fn(
    wctx,
    _ictx,
    aid,
  ) {
    ignore(
      wctx.create_fact(
        "WfShipment",
        Map([
          ("status", @driver.SqlValue::Text("in_transit")),
          ("activity_ref", @driver.SqlValue::Text(aid)),
        ]),
      ),
    )
    ignore(
      wctx.update_fact(
        "WfFulfillmentOrder",
        @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid)),
        Map([("status", @driver.SqlValue::Text("shipped"))]),
      ),
    )
  })
  manager.register_step_action("orderFulfillment", "confirmDelivery", async fn(
    wctx,
    _ictx,
    aid,
  ) {
    ignore(
      wctx.update_fact(
        "WfShipment",
        @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid)),
        Map([("status", @driver.SqlValue::Text("delivered"))]),
      ),
    )
    ignore(
      wctx.update_fact(
        "WfFulfillmentOrder",
        @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid)),
        Map([("status", @driver.SqlValue::Text("delivered"))]),
      ),
    )
  })
  manager.bind_controller(ctrl)
  register_role_guards(ctrl, ["customer", "warehouse", "billing", "logistics"])

  ctrl.register_condition("of_only_order_owner", async fn(check_ctx) {
    let aid = match @activity.extract_activity_id(check_ctx.interaction_ctx) {
      Some(id) => id
      None => return false
    }
    let evs = @activity.find_activity_events_in_condition(
      check_ctx,
      aid,
      interaction_name=Some("orderFulfillment:createOrder"),
    )
    if evs.length() != 1 {
      return false
    }
    match (evs[0].get("user_id"), check_ctx.interaction_ctx.user_id) {
      (Some(@driver.SqlValue::Text(owner)), Some(caller)) => owner == caller
      _ => false
    }
  })

  ctrl.setup()

  let role_ctx = fn(
    user : String,
    role : String,
  ) -> @runtime.InteractionContext {
    @runtime.InteractionContext::new(
      user_id=Some(user),
      metadata=Map([("role", @driver.SqlValue::Text(role))]),
    )
  }

  // 1. Customer creates order -> ParallelSplit activates pickItems + capturePayment
  let r0 = manager.dispatch(
    ctrl,
    "orderFulfillment",
    "createOrder",
    @runtime.InteractionContext::new(
      user_id=Some("cust_alice"),
      payload=Map([("sku", @driver.SqlValue::Text("SKU-42"))]),
      metadata=Map([("role", @driver.SqlValue::Text("customer"))]),
    ),
  )
  let aid = match r0.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ => fail("expected fulfillment aid")
  }
  let (st1, _) = manager.get_state(ctrl, "orderFulfillment", aid)
  assert_eq(
    manager
    .get_activity_call("orderFulfillment")
    .unwrap()
    .available_interactions(st1),
    ["pickItems", "capturePayment"],
  )

  // 2. Interleave branches: pickItems -> capturePayment -> packOrder
  ignore(
    manager.dispatch(
      ctrl,
      "orderFulfillment",
      "pickItems",
      role_ctx("wh1", "warehouse"),
      activity_id=Some(aid),
    ),
  )
  ignore(
    manager.dispatch(
      ctrl,
      "orderFulfillment",
      "capturePayment",
      role_ctx("bill1", "billing"),
      activity_id=Some(aid),
    ),
  )
  ignore(
    manager.dispatch(
      ctrl,
      "orderFulfillment",
      "packOrder",
      role_ctx("wh1", "warehouse"),
      activity_id=Some(aid),
    ),
  )

  // 3. Warehouse branch finished, billing still at issueInvoice -> shipOrder MUST be rejected!
  assert_eq(
    expect_wf_error(
      manager,
      ctrl,
      "orderFulfillment",
      "shipOrder",
      role_ctx("log1", "logistics"),
      activity_id=Some(aid),
    ),
    @activity.ActivityStateError::InteractionNotAvailable(
      activity="orderFulfillment",
      activity_id=aid,
      interaction="shipOrder",
    ),
  )
  assert_eq(ctrl.find_records("WfShipment").length(), 0)

  // 4. Billing finishes issueInvoice -> ParallelJoin releases -> shipOrder unlocks!
  ignore(
    manager.dispatch(
      ctrl,
      "orderFulfillment",
      "issueInvoice",
      role_ctx("bill1", "billing"),
      activity_id=Some(aid),
    ),
  )
  // Wrong role tries shipOrder -> AdmissionDenied + zero Shipment written
  match
    expect_wf_error(
      manager,
      ctrl,
      "orderFulfillment",
      "shipOrder",
      role_ctx("cust_alice", "customer"),
      activity_id=Some(aid),
    ) {
    @activity.ActivityStateError::AdmissionDenied(..) => ()
    other =>
      fail(
        "expected AdmissionDenied for customer shipOrder, got " +
        act_err_text(other),
      )
  }
  assert_eq(ctrl.find_records("WfShipment").length(), 0)

  // Logistics ships order
  ignore(
    manager.dispatch(
      ctrl,
      "orderFulfillment",
      "shipOrder",
      role_ctx("log1", "logistics"),
      activity_id=Some(aid),
    ),
  )

  // Different customer tries confirmDelivery -> AdmissionDenied (userRef mismatch!)
  match
    expect_wf_error(
      manager,
      ctrl,
      "orderFulfillment",
      "confirmDelivery",
      role_ctx("cust_bob", "customer"),
      activity_id=Some(aid),
    ) {
    @activity.ActivityStateError::AdmissionDenied(..) => ()
    other =>
      fail(
        "expected AdmissionDenied for non-owner confirmDelivery, got " +
        act_err_text(other),
      )
  }

  // Original customer confirms delivery -> completed (stateVersion == 7)
  let r_end = manager.dispatch(
    ctrl,
    "orderFulfillment",
    "confirmDelivery",
    role_ctx("cust_alice", "customer"),
    activity_id=Some(aid),
  )
  assert_eq(
    r_end.after_dispatch_context.get("completed"),
    Some(Json::boolean(true)),
  )
  assert_eq(
    r_end.after_dispatch_context.get("stateVersion"),
    Some(Json::number(7.0)),
  )

  let ord = ctrl
    .find_one(
      "WfFulfillmentOrder",
      @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid)),
    )
    .unwrap()
  assert_eq(ord.get("status"), Some(@driver.SqlValue::Text("delivered")))
  let wh = ctrl
    .find_one(
      "WfWarehouseTask",
      @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid)),
    )
    .unwrap()
  assert_eq(wh.get("stage"), Some(@driver.SqlValue::Text("packed")))
  let inv = ctrl
    .find_one(
      "WfInvoice",
      @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid)),
    )
    .unwrap()
  assert_eq(inv.get("status"), Some(@driver.SqlValue::Text("invoiced")))
  let shp = ctrl
    .find_one(
      "WfShipment",
      @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid)),
    )
    .unwrap()
  assert_eq(shp.get("status"), Some(@driver.SqlValue::Text("delivered")))
  assert_eq(@activity.find_activity_events(ctrl, aid).length(), 7)
}

///|
async test "[Q05-C2-Z3] classic multi-role workflows (friend request, approval, order fulfillment) on SQLite" {
  let db1 = @driver.SqliteDriver::open_memory()
  run_friend_request_workflow(db1)
  @driver.DatabaseDriver::close(db1)

  let db2 = @driver.SqliteDriver::open_memory()
  run_multi_role_approval_workflow(db2)
  @driver.DatabaseDriver::close(db2)

  let db3 = @driver.SqliteDriver::open_memory()
  run_order_fulfillment_workflow(db3)
  @driver.DatabaseDriver::close(db3)
}

///|
async test "[Q05-C2-Z3] classic multi-role workflows (friend request, approval, order fulfillment) on isolated PostgreSQL" {
  @driver.with_isolated_pg_db("act_c2_z3_fr", max_connections=4, async fn(pg) {
    run_friend_request_workflow(pg)
  })
  @driver.with_isolated_pg_db("act_c2_z3_ap", max_connections=4, async fn(pg) {
    run_multi_role_approval_workflow(pg)
  })
  @driver.with_isolated_pg_db("act_c2_z3_of", max_connections=4, async fn(pg) {
    run_order_fulfillment_workflow(pg)
  })
}
