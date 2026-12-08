///|
fn mk_gw_inter(name : String) -> @core.Interaction {
  @core.Interaction::new(
    name~,
    action=@core.Action::new(name, kind=@core.ActionKind::Custom(name)),
  )
}

///|
fn assert_gw_state_rt(
  call : @activity.ActivityCall,
  state : @activity.ActivityStateData,
) -> Unit raise {
  call.validate_state(state, activity_id="gw_rt")
  let canonical = state.to_canonical_json_string()
  let parsed = @activity.ActivityStateData::parse_json_string(
    canonical,
    activity=call.activity.name,
    activity_id="gw_rt",
  )
  assert_eq(parsed, state)
}

///|
fn gw_advance_err(
  call : @activity.ActivityCall,
  state : @activity.ActivityStateData,
  interaction_name : String,
  ctx~ : @runtime.InteractionContext = @runtime.InteractionContext::new(),
  named_guards~ : Map[String, (@runtime.InteractionContext) -> Bool] = Map([]),
) -> @activity.ActivityStateError? {
  let _ = call.advance_state(
    state,
    interaction_name,
    ctx~,
    named_guards~,
    activity_id="gw_aid",
  ) catch {
    err => return Some(err)
  }
  None
}

///|
fn gw_validate_err(
  call : @activity.ActivityCall,
  state : @activity.ActivityStateData,
) -> @activity.ActivityStateError? {
  call.validate_state(state, activity_id="gw_aid") catch {
    err => return Some(err)
  }
  None
}

///|
test "[Q05-C1-Z4] ExclusiveSplit BoolExp operators, declaration-order priority, NamedGuard, DefaultBranch & NoMatchingGatewayBranch" {
  // Activity exercising every BoolExp operator, key path (payload., metadata., user_id, bare),
  // NamedGuard, and DefaultBranch placed FIRST to verify conditional branches still take priority.
  let act = @activity.Activity::new(
    "exclusiveOps",
    interactions=[
      mk_gw_inter("intake"),
      mk_gw_inter("bDefault"),
      mk_gw_inter("bVipNum"),
      mk_gw_inter("bTagStr"),
      mk_gw_inter("bNullMeta"),
      mk_gw_inter("bInList"),
      mk_gw_inter("bGuard"),
      mk_gw_inter("complete"),
    ],
    gateways=[
      @activity.Gateway::exclusive_split("route"),
      @activity.Gateway::exclusive_join("merge"),
    ],
    transfers=[
      @activity.Transfer::new("t_in", source="intake", target="route"),
      // Put DefaultBranch FIRST to prove all predicates/guards are evaluated before fallback
      @activity.Transfer::default_branch(
        "t_def",
        source="route",
        target="bDefault",
      ),
      // Branch 1: And / Gt / Lte / Ne / payload. & bare key
      @activity.Transfer::conditional(
        "t_vip",
        source="route",
        target="bVipNum",
        predicate=@core.BoolExp::all([
          @core.BoolExp::atom(
            "payload.amount",
            @core.MatchOp::Gt(Json::number(100.0)),
          ),
          @core.BoolExp::atom("amount", @core.MatchOp::Lte(Json::number(500.0))),
          @core.BoolExp::atom(
            "payload.tier",
            @core.MatchOp::Ne(Json::string("blocked")),
          ),
        ]),
      ),
      // Branch 2: Or / Contains / StartsWith / EndsWith / Not
      @activity.Transfer::conditional(
        "t_str",
        source="route",
        target="bTagStr",
        predicate=@core.BoolExp::and_(
          @core.BoolExp::or_(
            @core.BoolExp::atom(
              "payload.code",
              @core.MatchOp::StartsWith("VIP-"),
            ),
            @core.BoolExp::atom(
              "payload.code",
              @core.MatchOp::EndsWith("-URGENT"),
            ),
          ),
          @core.BoolExp::and_(
            @core.BoolExp::atom(
              "payload.note",
              @core.MatchOp::Contains("express"),
            ),
            @core.BoolExp::not_(
              @core.BoolExp::atom(
                "payload.cancelled",
                @core.MatchOp::Eq(Json::boolean(true)),
              ),
            ),
          ),
        ),
      ),
      // Branch 3: IsNull / IsNotNull / metadata.* / user_id
      @activity.Transfer::conditional(
        "t_null_meta",
        source="route",
        target="bNullMeta",
        predicate=@core.BoolExp::all([
          @core.BoolExp::atom("payload.optionalRef", @core.MatchOp::IsNull),
          @core.BoolExp::atom("metadata.region", @core.MatchOp::IsNotNull),
          @core.BoolExp::atom(
            "metadata.region",
            @core.MatchOp::Eq(Json::string("eu")),
          ),
          @core.BoolExp::atom(
            "user_id",
            @core.MatchOp::Eq(Json::string("u_eu")),
          ),
        ]),
      ),
      // Branch 4: In / NotIn / Gte / Lt (with float)
      @activity.Transfer::conditional(
        "t_in_list",
        source="route",
        target="bInList",
        predicate=@core.BoolExp::all([
          @core.BoolExp::atom(
            "payload.channel",
            @core.MatchOp::In([Json::string("web"), Json::string("mobile")]),
          ),
          @core.BoolExp::atom(
            "payload.risk",
            @core.MatchOp::NotIn([Json::string("high"), Json::string("banned")]),
          ),
          @core.BoolExp::atom(
            "payload.score",
            @core.MatchOp::Gte(Json::number(0.5)),
          ),
          @core.BoolExp::atom(
            "payload.score",
            @core.MatchOp::Lt(Json::number(1.0)),
          ),
        ]),
      ),
      // Branch 5: NamedGuard
      @activity.Transfer::guarded(
        "t_guard",
        source="route",
        target="bGuard",
        guard_name="is_special_actor",
      ),
      @activity.Transfer::new("t_m0", source="bDefault", target="merge"),
      @activity.Transfer::new("t_m1", source="bVipNum", target="merge"),
      @activity.Transfer::new("t_m2", source="bTagStr", target="merge"),
      @activity.Transfer::new("t_m3", source="bNullMeta", target="merge"),
      @activity.Transfer::new("t_m4", source="bInList", target="merge"),
      @activity.Transfer::new("t_m5", source="bGuard", target="merge"),
      @activity.Transfer::new("t_out", source="merge", target="complete"),
    ],
  )
  let call = @activity.ActivityCall::compile(act)
  let s0 = call.initial_state()
  let guards : Map[String, (@runtime.InteractionContext) -> Bool] = Map([
    ("is_special_actor", fn(c) { c.user_id == Some("u_special") }),
  ])

  // Priority check: matches BOTH bVipNum and bGuard -> bVipNum declared first so bVipNum wins!
  let s_vip = call.advance_state(
    s0,
    "intake",
    ctx=@runtime.InteractionContext::new(
      user_id=Some("u_special"),
      payload=Map([
        ("amount", @driver.SqlValue::Int(250L)),
        ("tier", @driver.SqlValue::Text("gold")),
      ]),
    ),
    named_guards=guards,
  )
  assert_eq(call.available_interactions(s_vip), ["bVipNum"])
  assert_gw_state_rt(call, s_vip)
  assert_eq(call.available_interactions(call.advance_state(s_vip, "bVipNum")), [
    "complete",
  ])

  // String & Not operators
  let s_str = call.advance_state(
    s0,
    "intake",
    ctx=@runtime.InteractionContext::new(
      payload=Map([
        ("code", @driver.SqlValue::Text("ORD-URGENT")),
        ("note", @driver.SqlValue::Text("ship via express courier")),
        ("cancelled", @driver.SqlValue::Bool(false)),
      ]),
    ),
    named_guards=guards,
  )
  assert_eq(call.available_interactions(s_str), ["bTagStr"])

  // IsNull / IsNotNull / metadata.* / user_id
  let s_meta = call.advance_state(
    s0,
    "intake",
    ctx=@runtime.InteractionContext::new(
      user_id=Some("u_eu"),
      payload=Map([("optionalRef", @driver.SqlValue::Null)]),
      metadata=Map([("region", @driver.SqlValue::Text("eu"))]),
    ),
    named_guards=guards,
  )
  assert_eq(call.available_interactions(s_meta), ["bNullMeta"])

  // In / NotIn / Gte / Lt with Float
  let s_in = call.advance_state(
    s0,
    "intake",
    ctx=@runtime.InteractionContext::new(
      payload=Map([
        ("channel", @driver.SqlValue::Text("mobile")),
        ("risk", @driver.SqlValue::Text("low")),
        ("score", @driver.SqlValue::Float(0.75)),
      ]),
    ),
    named_guards=guards,
  )
  assert_eq(call.available_interactions(s_in), ["bInList"])

  // NamedGuard hit
  let s_guard = call.advance_state(
    s0,
    "intake",
    ctx=@runtime.InteractionContext::new(user_id=Some("u_special")),
    named_guards=guards,
  )
  assert_eq(call.available_interactions(s_guard), ["bGuard"])

  // DefaultBranch fallback when nothing matches (even with unregistered guard)
  let s_def = call.advance_state(
    s0,
    "intake",
    ctx=@runtime.InteractionContext::new(user_id=Some("u_other")),
  )
  assert_eq(call.available_interactions(s_def), ["bDefault"])
  let s_done = call.advance_state(
    call.advance_state(s_def, "bDefault"),
    "complete",
  )
  assert_true(s_done.is_completed())

  // Strict ExclusiveSplit without DefaultBranch -> NoMatchingGatewayBranch
  let strict_act = @activity.Activity::new(
    "strictExclusive",
    interactions=[mk_gw_inter("start"), mk_gw_inter("p1"), mk_gw_inter("p2")],
    gateways=[
      @activity.Gateway::exclusive_split("xs"),
      @activity.Gateway::exclusive_join("xj"),
    ],
    transfers=[
      @activity.Transfer::new("t0", source="start", target="xs"),
      @activity.Transfer::conditional(
        "t1",
        source="xs",
        target="p1",
        predicate=@core.BoolExp::atom(
          "payload.kind",
          @core.MatchOp::Eq(Json::string("a")),
        ),
      ),
      @activity.Transfer::conditional(
        "t2",
        source="xs",
        target="p2",
        predicate=@core.BoolExp::atom(
          "payload.kind",
          @core.MatchOp::Eq(Json::string("b")),
        ),
      ),
      @activity.Transfer::new("t3", source="p1", target="xj"),
      @activity.Transfer::new("t4", source="p2", target="xj"),
    ],
  )
  let strict_call = @activity.ActivityCall::compile(strict_act)
  assert_eq(
    gw_advance_err(
      strict_call,
      strict_call.initial_state(),
      "start",
      ctx=@runtime.InteractionContext::new(
        payload=Map([("kind", @driver.SqlValue::Text("unknown"))]),
      ),
    ),
    Some(
      @activity.ActivityStateError::NoMatchingGatewayBranch(
        activity="strictExclusive",
        activity_id="gw_aid",
        gateway="xs",
      ),
    ),
  )
  // Terminal ExclusiveJoin completes immediately when chosen branch finishes
  let st_p2 = strict_call.advance_state(
    strict_call.initial_state(),
    "start",
    ctx=@runtime.InteractionContext::new(
      payload=Map([("kind", @driver.SqlValue::Text("b"))]),
    ),
  )
  assert_eq(strict_call.available_interactions(st_p2), ["p2"])
  assert_true(strict_call.advance_state(st_p2, "p2").is_completed())
}

///|
async test "[Q05-C1-Z4] cascading ExclusiveSplit, ExclusiveJoin bypass & Controller::dispatch rollback" {
  // Cascading ExclusiveSplit + optional-step direct bypass to ExclusiveJoin
  // start -> xs1 --(tier == "vip")--> xs2 --(amount >= 1000)--> vipReview -> xj2 -> xj1 -> settle
  //                                       --(default)--> xj2 (bypass!)
  //              --(default)--> stdCheck -> xj1
  let cascade_act = @activity.Activity::new(
    "cascadeRoute",
    interactions=[
      mk_gw_inter("start"),
      mk_gw_inter("vipReview"),
      mk_gw_inter("stdCheck"),
      mk_gw_inter("settle"),
    ],
    gateways=[
      @activity.Gateway::exclusive_split("xs1"),
      @activity.Gateway::exclusive_split("xs2"),
      @activity.Gateway::exclusive_join("xj2"),
      @activity.Gateway::exclusive_join("xj1"),
    ],
    transfers=[
      @activity.Transfer::new("t0", source="start", target="xs1"),
      @activity.Transfer::guarded(
        "t_vip",
        source="xs1",
        target="xs2",
        guard_name="is_vip",
      ),
      @activity.Transfer::default_branch(
        "t_std",
        source="xs1",
        target="stdCheck",
      ),
      @activity.Transfer::conditional(
        "t_vip_hi",
        source="xs2",
        target="vipReview",
        predicate=@core.BoolExp::atom(
          "payload.amount",
          @core.MatchOp::Gte(Json::number(1000.0)),
        ),
      ),
      @activity.Transfer::default_branch(
        "t_vip_bypass",
        source="xs2",
        target="xj2",
      ),
      @activity.Transfer::new("t_vr_xj2", source="vipReview", target="xj2"),
      @activity.Transfer::new("t_xj2_xj1", source="xj2", target="xj1"),
      @activity.Transfer::new("t_std_xj1", source="stdCheck", target="xj1"),
      @activity.Transfer::new("t_out", source="xj1", target="settle"),
    ],
  )
  // Also include a strict gateway activity to test full transactional rollback on NoMatchingGatewayBranch
  let strict_act = @activity.Activity::new(
    "strictTx",
    interactions=[mk_gw_inter("go"), mk_gw_inter("optA"), mk_gw_inter("optB")],
    gateways=[
      @activity.Gateway::exclusive_split("xs"),
      @activity.Gateway::exclusive_join("xj"),
    ],
    transfers=[
      @activity.Transfer::new("t0", source="go", target="xs"),
      @activity.Transfer::conditional(
        "t1",
        source="xs",
        target="optA",
        predicate=@core.BoolExp::atom(
          "payload.mode",
          @core.MatchOp::Eq(Json::string("a")),
        ),
      ),
      @activity.Transfer::conditional(
        "t2",
        source="xs",
        target="optB",
        predicate=@core.BoolExp::atom(
          "payload.mode",
          @core.MatchOp::Eq(Json::string("b")),
        ),
      ),
      @activity.Transfer::new("t3", source="optA", target="xj"),
      @activity.Transfer::new("t4", source="optB", target="xj"),
    ],
  )

  let mgr = @activity.ActivityManager::new([cascade_act, strict_act])
  mgr.register_transfer_guard("is_vip", fn(ctx) {
    ctx.payload.get("tier") == Some(@driver.SqlValue::Text("vip"))
  })
  let audit_entity = @core.Entity::new("AuditLog", properties=[
    @core.Property::string("msg"),
  ])
  let schema = mgr.build_schema(entities=[audit_entity])
  let db = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, db)

  mgr.register_step_action("strictTx", "go", async fn(wctx, _ictx, _aid) {
    ignore(
      wctx.create_fact(
        "AuditLog",
        Map([("msg", @driver.SqlValue::Text("should_rollback"))]),
      ),
    )
  })
  mgr.bind_controller(ctrl)
  ctrl.setup()

  // 1. VIP + high amount -> vipReview -> settle
  let r1 = mgr.dispatch(
    ctrl,
    "cascadeRoute",
    "start",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([
        ("tier", @driver.SqlValue::Text("vip")),
        ("amount", @driver.SqlValue::Int(2000L)),
      ]),
    ),
  )
  let aid1 = match r1.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ => fail("expected activityId")
  }
  let (st1, _) = mgr.get_state(ctrl, "cascadeRoute", aid1)
  assert_eq(
    mgr.get_activity_call("cascadeRoute").unwrap().available_interactions(st1),
    ["vipReview"],
  )
  ignore(
    mgr.dispatch(
      ctrl,
      "cascadeRoute",
      "vipReview",
      @runtime.InteractionContext::new(user_id=Some("u1")),
      activity_id=Some(aid1),
    ),
  )
  let r1_end = mgr.dispatch(
    ctrl,
    "cascadeRoute",
    "settle",
    @runtime.InteractionContext::new(user_id=Some("u1")),
    activity_id=Some(aid1),
  )
  assert_eq(
    r1_end.after_dispatch_context.get("completed"),
    Some(Json::boolean(true)),
  )

  // 2. VIP + low amount -> cascades xs1 -> xs2 -> bypasses straight through xj2 -> xj1 -> settle!
  let r2 = mgr.dispatch(
    ctrl,
    "cascadeRoute",
    "start",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([
        ("tier", @driver.SqlValue::Text("vip")),
        ("amount", @driver.SqlValue::Int(200L)),
      ]),
    ),
  )
  let aid2 = match r2.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ => fail("expected activityId")
  }
  let (st2, _) = mgr.get_state(ctrl, "cascadeRoute", aid2)
  assert_eq(
    mgr.get_activity_call("cascadeRoute").unwrap().available_interactions(st2),
    ["settle"],
  )
  let r2_end = mgr.dispatch(
    ctrl,
    "cascadeRoute",
    "settle",
    @runtime.InteractionContext::new(user_id=Some("u1")),
    activity_id=Some(aid2),
  )
  assert_eq(
    r2_end.after_dispatch_context.get("completed"),
    Some(Json::boolean(true)),
  )

  // 3. NoMatchingGatewayBranch inside Controller::dispatch rolls back AuditLog, _Activity_ & _InteractionEvent_!
  let before_acts = ctrl.find_records(@activity.activity_entity_name).length()
  let before_evs = ctrl
    .find_records(@core.interaction_event_entity_name)
    .length()
  let no_match_err : Ref[@runtime.RuntimeError?] = Ref(None)
  ignore(
    mgr.dispatch(
      ctrl,
      "strictTx",
      "go",
      @runtime.InteractionContext::new(
        user_id=Some("u1"),
        payload=Map([("mode", @driver.SqlValue::Text("none"))]),
      ),
    ) catch {
      err => {
        no_match_err.val = Some(err)
        r2_end
      }
    },
  )
  match no_match_err.val {
    Some(err) =>
      match @activity.classify_runtime_error(err) {
        Some(
          @activity.ActivityStateError::NoMatchingGatewayBranch(
            activity="strictTx",
            gateway="xs",
            ..
          ),
        ) => ()
        _ => fail("expected NoMatchingGatewayBranch")
      }
    None => fail("expected NoMatchingGatewayBranch error from dispatch")
  }
  assert_eq(ctrl.find_records("AuditLog").length(), 0)
  assert_eq(
    ctrl.find_records(@activity.activity_entity_name).length(),
    before_acts,
  )
  assert_eq(
    ctrl.find_records(@core.interaction_event_entity_name).length(),
    before_evs,
  )
  @driver.DatabaseDriver::close(db)
}

///|
async test "[Q05-C1-Z5] ParallelSplit/ParallelJoin 3-way fork-join, terminal join & root-entry parallel" {
  // 1. 3-way unequal-length ParallelSplit/ParallelJoin -> close
  let par3 = @activity.Activity::new(
    "par3Flow",
    interactions=[
      mk_gw_inter("start"),
      mk_gw_inter("b1a"),
      mk_gw_inter("b1b"),
      mk_gw_inter("b2"),
      mk_gw_inter("b3a"),
      mk_gw_inter("b3b"),
      mk_gw_inter("b3c"),
      mk_gw_inter("close"),
    ],
    gateways=[
      @activity.Gateway::parallel_split("ps"),
      @activity.Gateway::parallel_join("pj"),
    ],
    transfers=[
      @activity.Transfer::new("t0", source="start", target="ps"),
      @activity.Transfer::new("t1", source="ps", target="b1a"),
      @activity.Transfer::new("t2", source="b1a", target="b1b"),
      @activity.Transfer::new("t3", source="b1b", target="pj"),
      @activity.Transfer::new("t4", source="ps", target="b2"),
      @activity.Transfer::new("t5", source="b2", target="pj"),
      @activity.Transfer::new("t6", source="ps", target="b3a"),
      @activity.Transfer::new("t7", source="b3a", target="b3b"),
      @activity.Transfer::new("t8", source="b3b", target="b3c"),
      @activity.Transfer::new("t9", source="b3c", target="pj"),
      @activity.Transfer::new("t10", source="pj", target="close"),
    ],
  )
  let call3 = @activity.ActivityCall::compile(par3)
  let mut st = call3.advance_state(call3.initial_state(), "start")
  assert_eq(call3.available_interactions(st), ["b1a", "b2", "b3a"])
  assert_gw_state_rt(call3, st)

  // Complete b2 first; b1 & b3 remain active, close not yet available
  st = call3.advance_state(st, "b2")
  assert_eq(call3.available_interactions(st), ["b1a", "b3a"])
  assert_false(call3.is_interaction_available(st, "close"))
  assert_true(gw_advance_err(call3, st, "b2") is Some(_))
  assert_gw_state_rt(call3, st)

  st = call3.advance_state(st, "b3a")
  assert_eq(call3.available_interactions(st), ["b1a", "b3b"])
  st = call3.advance_state(st, "b1a")
  assert_eq(call3.available_interactions(st), ["b1b", "b3b"])
  st = call3.advance_state(st, "b1b")
  assert_eq(call3.available_interactions(st), ["b3b"])
  assert_false(call3.is_interaction_available(st, "close"))
  st = call3.advance_state(st, "b3b")
  assert_eq(call3.available_interactions(st), ["b3c"])
  assert_false(call3.is_interaction_available(st, "close"))
  assert_gw_state_rt(call3, st)

  // Final parallel branch reaches pj -> releases pj and unlocks close!
  st = call3.advance_state(st, "b3c")
  assert_eq(call3.available_interactions(st), ["close"])
  assert_gw_state_rt(call3, st)
  st = call3.advance_state(st, "close")
  assert_true(st.is_completed())

  // 2. Terminal ParallelJoin (no outgoing edge after pj)
  let par_term = @activity.Activity::new(
    "parTerminal",
    interactions=[mk_gw_inter("go"), mk_gw_inter("left"), mk_gw_inter("right")],
    gateways=[
      @activity.Gateway::parallel_split("ps"),
      @activity.Gateway::parallel_join("pj"),
    ],
    transfers=[
      @activity.Transfer::new("t0", source="go", target="ps"),
      @activity.Transfer::new("t1", source="ps", target="left"),
      @activity.Transfer::new("t2", source="ps", target="right"),
      @activity.Transfer::new("t3", source="left", target="pj"),
      @activity.Transfer::new("t4", source="right", target="pj"),
    ],
  )
  let term_call = @activity.ActivityCall::compile(par_term)
  let ts1 = term_call.advance_state(term_call.initial_state(), "go")
  let ts2 = term_call.advance_state(ts1, "left")
  assert_false(ts2.is_completed())
  assert_eq(term_call.available_interactions(ts2), ["right"])
  let ts3 = term_call.advance_state(ts2, "right")
  assert_true(ts3.is_completed())

  // 3. Root-entry ParallelSplit driven end-to-end via ActivityManager + Controller::dispatch
  let root_par = @activity.Activity::new(
    "rootPar",
    interactions=[
      mk_gw_inter("taskA"),
      mk_gw_inter("taskB"),
      mk_gw_inter("summary"),
    ],
    gateways=[
      @activity.Gateway::parallel_split("ps"),
      @activity.Gateway::parallel_join("pj"),
    ],
    transfers=[
      @activity.Transfer::new("t1", source="ps", target="taskA"),
      @activity.Transfer::new("t2", source="ps", target="taskB"),
      @activity.Transfer::new("t3", source="taskA", target="pj"),
      @activity.Transfer::new("t4", source="taskB", target="pj"),
      @activity.Transfer::new("t5", source="pj", target="summary"),
    ],
  )
  let rp_call = @activity.ActivityCall::compile(root_par)
  assert_true(rp_call.is_head_interaction("taskA"))
  assert_true(rp_call.is_head_interaction("taskB"))
  assert_false(rp_call.is_head_interaction("summary"))
  assert_eq(rp_call.available_interactions(rp_call.initial_state()), [
    "taskA", "taskB",
  ])

  let mgr = @activity.ActivityManager::new([root_par])
  let schema = mgr.build_schema()
  let db = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, db)
  mgr.bind_controller(ctrl)
  ctrl.setup()

  // Start instance by dispatching taskB without activityId
  let d1 = mgr.dispatch(
    ctrl,
    "rootPar",
    "taskB",
    @runtime.InteractionContext::new(user_id=Some("u1")),
  )
  let aid = match d1.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ => fail("expected activityId from root ParallelSplit head dispatch")
  }
  assert_eq(
    d1.after_dispatch_context.get("stateVersion"),
    Some(Json::number(1.0)),
  )
  assert_eq(
    d1.after_dispatch_context.get("completed"),
    Some(Json::boolean(false)),
  )
  let (cur1, _) = mgr.get_state(ctrl, "rootPar", aid)
  assert_eq(rp_call.available_interactions(cur1), ["taskA"])

  ignore(
    mgr.dispatch(
      ctrl,
      "rootPar",
      "taskA",
      @runtime.InteractionContext::new(user_id=Some("u1")),
      activity_id=Some(aid),
    ),
  )
  let (cur2, _) = mgr.get_state(ctrl, "rootPar", aid)
  assert_eq(rp_call.available_interactions(cur2), ["summary"])

  let d3 = mgr.dispatch(
    ctrl,
    "rootPar",
    "summary",
    @runtime.InteractionContext::new(user_id=Some("u1")),
    activity_id=Some(aid),
  )
  assert_eq(
    d3.after_dispatch_context.get("completed"),
    Some(Json::boolean(true)),
  )
  assert_eq(
    d3.after_dispatch_context.get("stateVersion"),
    Some(Json::number(3.0)),
  )
  @driver.DatabaseDriver::close(db)
}

///|
async test "[Q05-C1-Z5] nested ParallelSplit/ParallelJoin, Parallel + Exclusive + ActivityGroup mixed nesting & drift checks" {
  // 1. Nested ParallelSplit/ParallelJoin:
  //    start -> psOut -> (psIn -> (i1 -> pjIn, i2 -> pjIn) -> afterIn -> pjOut, side1 -> side2 -> pjOut) -> done
  let nested_par = @activity.Activity::new(
    "nestedPar",
    interactions=[
      mk_gw_inter("start"),
      mk_gw_inter("i1"),
      mk_gw_inter("i2"),
      mk_gw_inter("afterIn"),
      mk_gw_inter("side1"),
      mk_gw_inter("side2"),
      mk_gw_inter("done"),
    ],
    gateways=[
      @activity.Gateway::parallel_split("psOut"),
      @activity.Gateway::parallel_split("psIn"),
      @activity.Gateway::parallel_join("pjIn"),
      @activity.Gateway::parallel_join("pjOut"),
    ],
    transfers=[
      @activity.Transfer::new("t0", source="start", target="psOut"),
      @activity.Transfer::new("t1", source="psOut", target="psIn"),
      @activity.Transfer::new("t2", source="psIn", target="i1"),
      @activity.Transfer::new("t3", source="psIn", target="i2"),
      @activity.Transfer::new("t4", source="i1", target="pjIn"),
      @activity.Transfer::new("t5", source="i2", target="pjIn"),
      @activity.Transfer::new("t6", source="pjIn", target="afterIn"),
      @activity.Transfer::new("t7", source="afterIn", target="pjOut"),
      @activity.Transfer::new("t8", source="psOut", target="side1"),
      @activity.Transfer::new("t9", source="side1", target="side2"),
      @activity.Transfer::new("t10", source="side2", target="pjOut"),
      @activity.Transfer::new("t11", source="pjOut", target="done"),
    ],
  )
  let np_call = @activity.ActivityCall::compile(nested_par)
  let mut ns = np_call.advance_state(np_call.initial_state(), "start")
  assert_eq(np_call.available_interactions(ns), ["i1", "i2", "side1"])
  assert_gw_state_rt(np_call, ns)
  ns = np_call.advance_state(ns, "side1")
  assert_eq(np_call.available_interactions(ns), ["i1", "i2", "side2"])
  ns = np_call.advance_state(ns, "i2")
  assert_eq(np_call.available_interactions(ns), ["i1", "side2"])
  ns = np_call.advance_state(ns, "side2")
  assert_eq(np_call.available_interactions(ns), ["i1"])
  ns = np_call.advance_state(ns, "i1") // finishes pjIn -> unlocks afterIn
  assert_eq(np_call.available_interactions(ns), ["afterIn"])
  assert_gw_state_rt(np_call, ns)
  ns = np_call.advance_state(ns, "afterIn") // finishes pjOut -> unlocks done
  assert_eq(np_call.available_interactions(ns), ["done"])
  assert_true(np_call.advance_state(ns, "done").is_completed())

  // 2. Mixed: ParallelSplit containing ExclusiveSplit (immediate using start ctx!),
  //    ActivityGroup (Any), and ActivityGroup (Race); PLUS ActivityGroup containing Exclusive & Parallel!
  let mixed = @activity.Activity::new(
    "mixedWorkflow",
    interactions=[
      mk_gw_inter("submit"),
      mk_gw_inter("fastTrack"),
      mk_gw_inter("fullCheck"),
      mk_gw_inter("close"),
    ],
    groups=[
      @activity.ActivityGroup::any("vendorPick", [
        @activity.Activity::new(
          "vendorA",
          interactions=[mk_gw_inter("va1"), mk_gw_inter("va2")],
          transfers=[
            @activity.Transfer::new("t_va", source="va1", target="va2"),
          ],
        ),
        @activity.Activity::new("vendorB", interactions=[mk_gw_inter("vb1")]),
      ]),
      @activity.ActivityGroup::race("notifyRace", [
        @activity.Activity::new(
          "emailPath",
          interactions=[mk_gw_inter("em1"), mk_gw_inter("em2")],
          transfers=[
            @activity.Transfer::new("t_em", source="em1", target="em2"),
          ],
        ),
        @activity.Activity::new("smsPath", interactions=[mk_gw_inter("sms1")]),
      ]),
      @activity.ActivityGroup::every("postAudit", [
        @activity.Activity::new(
          "auditExclBranch",
          interactions=[mk_gw_inter("prepAudit"), mk_gw_inter("deepAudit")],
          gateways=[
            @activity.Gateway::exclusive_split("auditXs"),
            @activity.Gateway::exclusive_join("auditXj"),
          ],
          transfers=[
            @activity.Transfer::new(
              "t_pa",
              source="prepAudit",
              target="auditXs",
            ),
            @activity.Transfer::conditional(
              "t_deep",
              source="auditXs",
              target="deepAudit",
              predicate=@core.BoolExp::atom(
                "payload.deep",
                @core.MatchOp::Eq(Json::boolean(true)),
              ),
            ),
            @activity.Transfer::default_branch(
              "t_skip_deep",
              source="auditXs",
              target="auditXj",
            ),
            @activity.Transfer::new(
              "t_da_xj",
              source="deepAudit",
              target="auditXj",
            ),
          ],
        ),
        @activity.Activity::new(
          "auditParBranch",
          interactions=[mk_gw_inter("signFin"), mk_gw_inter("signOps")],
          gateways=[
            @activity.Gateway::parallel_split("aPs"),
            @activity.Gateway::parallel_join("aPj"),
          ],
          transfers=[
            @activity.Transfer::new("t_af1", source="aPs", target="signFin"),
            @activity.Transfer::new("t_af2", source="aPs", target="signOps"),
            @activity.Transfer::new("t_af3", source="signFin", target="aPj"),
            @activity.Transfer::new("t_af4", source="signOps", target="aPj"),
          ],
        ),
      ]),
    ],
    gateways=[
      @activity.Gateway::parallel_split("mainPs"),
      @activity.Gateway::exclusive_split("routeXs"),
      @activity.Gateway::exclusive_join("routeXj"),
      @activity.Gateway::parallel_join("mainPj"),
    ],
    transfers=[
      @activity.Transfer::new("t_sub", source="submit", target="mainPs"),
      // Branch 1 of mainPs: immediate ExclusiveSplit evaluated with submit's ctx
      @activity.Transfer::new("t_b1", source="mainPs", target="routeXs"),
      @activity.Transfer::conditional(
        "t_fast",
        source="routeXs",
        target="fastTrack",
        predicate=@core.BoolExp::atom(
          "payload.fast",
          @core.MatchOp::Eq(Json::boolean(true)),
        ),
      ),
      @activity.Transfer::default_branch(
        "t_full",
        source="routeXs",
        target="fullCheck",
      ),
      @activity.Transfer::new("t_ft_xj", source="fastTrack", target="routeXj"),
      @activity.Transfer::new("t_fc_xj", source="fullCheck", target="routeXj"),
      @activity.Transfer::new("t_xj_pj", source="routeXj", target="mainPj"),
      // Branch 2 of mainPs: Any group
      @activity.Transfer::new("t_b2", source="mainPs", target="vendorPick"),
      @activity.Transfer::new("t_vp_pj", source="vendorPick", target="mainPj"),
      // Branch 3 of mainPs: Race group
      @activity.Transfer::new("t_b3", source="mainPs", target="notifyRace"),
      @activity.Transfer::new("t_nr_pj", source="notifyRace", target="mainPj"),
      // After mainPj -> Every group containing Exclusive + Parallel -> close
      @activity.Transfer::new("t_post", source="mainPj", target="postAudit"),
      @activity.Transfer::new("t_close", source="postAudit", target="close"),
    ],
  )

  // Drive mixed workflow end-to-end via ActivityManager + Controller::dispatch on SQLite
  let mgr = @activity.ActivityManager::new([mixed])
  let schema = mgr.build_schema()
  let db = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, db)
  mgr.bind_controller(ctrl)
  ctrl.setup()

  let mcall = mgr.get_activity_call("mixedWorkflow").unwrap()
  let r0 = mgr.dispatch(
    ctrl,
    "mixedWorkflow",
    "submit",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("fast", @driver.SqlValue::Bool(true))]),
    ),
  )
  let aid = match r0.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ => fail("expected activityId")
  }
  let (ms1, ver1) = mgr.get_state(ctrl, "mixedWorkflow", aid)
  assert_eq(ver1, 1L)
  assert_eq(mcall.available_interactions(ms1), [
    "fastTrack", "va1", "vb1", "em1", "sms1",
  ])

  // Advance va1 (prunes vb1), em1 (Race still active), sms1 (wins Race!), fastTrack, va2 -> unlocks postAudit!
  ignore(
    mgr.dispatch(
      ctrl,
      "mixedWorkflow",
      "va1",
      @runtime.InteractionContext::new(),
      activity_id=Some(aid),
    ),
  )
  let (ms2, _) = mgr.get_state(ctrl, "mixedWorkflow", aid)
  assert_eq(mcall.available_interactions(ms2), [
    "fastTrack", "va2", "em1", "sms1",
  ])
  ignore(
    mgr.dispatch(
      ctrl,
      "mixedWorkflow",
      "em1",
      @runtime.InteractionContext::new(),
      activity_id=Some(aid),
    ),
  )
  ignore(
    mgr.dispatch(
      ctrl,
      "mixedWorkflow",
      "sms1",
      @runtime.InteractionContext::new(),
      activity_id=Some(aid),
    ),
  )
  ignore(
    mgr.dispatch(
      ctrl,
      "mixedWorkflow",
      "fastTrack",
      @runtime.InteractionContext::new(),
      activity_id=Some(aid),
    ),
  )
  ignore(
    mgr.dispatch(
      ctrl,
      "mixedWorkflow",
      "va2",
      @runtime.InteractionContext::new(),
      activity_id=Some(aid),
    ),
  )

  // Now inside postAudit (Every of auditExclBranch + auditParBranch)
  let (ms3, ver3) = mgr.get_state(ctrl, "mixedWorkflow", aid)
  assert_eq(ver3, 6L)
  assert_eq(mcall.available_interactions(ms3), [
    "prepAudit", "signFin", "signOps",
  ])

  // prepAudit with deep=false bypasses deepAudit straight to auditXj -> auditExclBranch done!
  ignore(
    mgr.dispatch(
      ctrl,
      "mixedWorkflow",
      "prepAudit",
      @runtime.InteractionContext::new(
        payload=Map([("deep", @driver.SqlValue::Bool(false))]),
      ),
      activity_id=Some(aid),
    ),
  )
  let (ms4, _) = mgr.get_state(ctrl, "mixedWorkflow", aid)
  assert_eq(mcall.available_interactions(ms4), ["signFin", "signOps"])

  ignore(
    mgr.dispatch(
      ctrl,
      "mixedWorkflow",
      "signOps",
      @runtime.InteractionContext::new(),
      activity_id=Some(aid),
    ),
  )
  ignore(
    mgr.dispatch(
      ctrl,
      "mixedWorkflow",
      "signFin",
      @runtime.InteractionContext::new(),
      activity_id=Some(aid),
    ),
  )
  let (ms5, _) = mgr.get_state(ctrl, "mixedWorkflow", aid)
  assert_eq(mcall.available_interactions(ms5), ["close"])

  let r_end = mgr.dispatch(
    ctrl,
    "mixedWorkflow",
    "close",
    @runtime.InteractionContext::new(),
    activity_id=Some(aid),
  )
  assert_eq(
    r_end.after_dispatch_context.get("completed"),
    Some(Json::boolean(true)),
  )
  assert_eq(
    r_end.after_dispatch_context.get("stateVersion"),
    Some(Json::number(10.0)),
  )
  @driver.DatabaseDriver::close(db)

  // 3. ExclusiveSplit routing into a ParallelSplit/ParallelJoin branch vs simple branch
  let excl_par = @activity.Activity::new(
    "exclIntoPar",
    interactions=[
      mk_gw_inter("start"),
      mk_gw_inter("p1"),
      mk_gw_inter("p2"),
      mk_gw_inter("simple"),
      mk_gw_inter("end"),
    ],
    gateways=[
      @activity.Gateway::exclusive_split("xs"),
      @activity.Gateway::parallel_split("ps"),
      @activity.Gateway::parallel_join("pj"),
      @activity.Gateway::exclusive_join("xj"),
    ],
    transfers=[
      @activity.Transfer::new("t0", source="start", target="xs"),
      @activity.Transfer::conditional(
        "t1",
        source="xs",
        target="ps",
        predicate=@core.BoolExp::atom(
          "payload.parallel",
          @core.MatchOp::Eq(Json::boolean(true)),
        ),
      ),
      @activity.Transfer::default_branch("t2", source="xs", target="simple"),
      @activity.Transfer::new("t3", source="ps", target="p1"),
      @activity.Transfer::new("t4", source="ps", target="p2"),
      @activity.Transfer::new("t5", source="p1", target="pj"),
      @activity.Transfer::new("t6", source="p2", target="pj"),
      @activity.Transfer::new("t7", source="pj", target="xj"),
      @activity.Transfer::new("t8", source="simple", target="xj"),
      @activity.Transfer::new("t9", source="xj", target="end"),
    ],
  )
  let ep_call = @activity.ActivityCall::compile(excl_par)
  let ep1 = ep_call.advance_state(
    ep_call.initial_state(),
    "start",
    ctx=@runtime.InteractionContext::new(
      payload=Map([("parallel", @driver.SqlValue::Bool(true))]),
    ),
  )
  assert_eq(ep_call.available_interactions(ep1), ["p1", "p2"])
  let ep2 = ep_call.advance_state(ep_call.advance_state(ep1, "p2"), "p1")
  assert_eq(ep_call.available_interactions(ep2), ["end"])
  assert_true(ep_call.advance_state(ep2, "end").is_completed())

  // 3b. ParallelSplit inside Any group (multi-step branch prunes sibling on ParallelJoin completion)
  //     and ExclusiveSplit bypass inside Race group (bypass to terminal ExclusiveJoin wins Race immediately)
  let any_with_par = @activity.Activity::new("anyWithPar", groups=[
    @activity.ActivityGroup::any("gAny", [
      @activity.Activity::new(
        "parBranch",
        interactions=[
          mk_gw_inter("p1"),
          mk_gw_inter("p2"),
          mk_gw_inter("afterP"),
        ],
        gateways=[
          @activity.Gateway::parallel_split("ps"),
          @activity.Gateway::parallel_join("pj"),
        ],
        transfers=[
          @activity.Transfer::new("t1", source="ps", target="p1"),
          @activity.Transfer::new("t2", source="ps", target="p2"),
          @activity.Transfer::new("t3", source="p1", target="pj"),
          @activity.Transfer::new("t4", source="p2", target="pj"),
          @activity.Transfer::new("t5", source="pj", target="afterP"),
        ],
      ),
      @activity.Activity::new("altBranch", interactions=[mk_gw_inter("alt")]),
    ]),
  ])
  let ap_call = @activity.ActivityCall::compile(any_with_par)
  let ap0 = ap_call.initial_state()
  assert_eq(ap_call.available_interactions(ap0), ["p1", "p2", "alt"])
  let ap1 = ap_call.advance_state(ap0, "p1")
  assert_eq(ap_call.available_interactions(ap1), ["p2", "alt"])
  // Completing p2 completes the head Parallel block -> advances to afterP and prunes alt!
  let ap2 = ap_call.advance_state(ap1, "p2")
  assert_eq(ap_call.available_interactions(ap2), ["afterP"])
  assert_false(ap_call.is_interaction_available(ap2, "alt"))
  assert_true(ap_call.advance_state(ap2, "afterP").is_completed())

  let race_with_bypass = @activity.Activity::new(
    "raceWithBypass",
    interactions=[mk_gw_inter("done")],
    groups=[
      @activity.ActivityGroup::race("gRace", [
        @activity.Activity::new(
          "bFast",
          interactions=[mk_gw_inter("a1"), mk_gw_inter("a2")],
          gateways=[
            @activity.Gateway::exclusive_split("xs"),
            @activity.Gateway::exclusive_join("xj"),
          ],
          transfers=[
            @activity.Transfer::new("t1", source="a1", target="xs"),
            @activity.Transfer::conditional(
              "t2",
              source="xs",
              target="xj",
              predicate=@core.BoolExp::atom(
                "payload.skip",
                @core.MatchOp::Eq(Json::boolean(true)),
              ),
            ),
            @activity.Transfer::default_branch("t3", source="xs", target="a2"),
            @activity.Transfer::new("t4", source="a2", target="xj"),
          ],
        ),
        @activity.Activity::new(
          "bSlow",
          interactions=[mk_gw_inter("b1"), mk_gw_inter("b2")],
          transfers=[@activity.Transfer::new("t_b", source="b1", target="b2")],
        ),
      ]),
    ],
    transfers=[@activity.Transfer::new("t_end", source="gRace", target="done")],
  )
  let rb_call = @activity.ActivityCall::compile(race_with_bypass)
  let rb1 = rb_call.advance_state(
    rb_call.initial_state(),
    "a1",
    ctx=@runtime.InteractionContext::new(
      payload=Map([("skip", @driver.SqlValue::Bool(true))]),
    ),
  )
  // Bypassing straight to terminal xj immediately wins Race and invalidates b1!
  assert_eq(rb_call.available_interactions(rb1), ["done"])
  assert_false(rb_call.is_interaction_available(rb1, "b1"))
  assert_true(rb_call.advance_state(rb1, "done").is_completed())

  // 4. Parallel state DefinitionDrift & CorruptedState validation
  // 4a. Unknown split_name -> DefinitionDrift
  match
    gw_validate_err(np_call, @activity.ActivityStateData::{
      root: {
        current: Some(
          @activity.NodeStateData::Parallel(
            split_name="ghostSplit",
            join_name="pjOut",
            branches=[{ current: None, }, { current: None, }],
          ),
        ),
      },
    }) {
    Some(@activity.ActivityStateError::DefinitionDrift(..)) => ()
    _ => fail("expected DefinitionDrift for unknown split_name")
  }
  // 4b. Mismatched join_name -> DefinitionDrift
  match
    gw_validate_err(np_call, @activity.ActivityStateData::{
      root: {
        current: Some(
          @activity.NodeStateData::Parallel(
            split_name="psOut",
            join_name="pjIn",
            branches=[
              {
                current: Some(
                  @activity.NodeStateData::Interaction(node_name="afterIn"),
                ),
              },
              {
                current: Some(
                  @activity.NodeStateData::Interaction(node_name="side1"),
                ),
              },
            ],
          ),
        ),
      },
    }) {
    Some(@activity.ActivityStateError::DefinitionDrift(..)) => ()
    _ => fail("expected DefinitionDrift for mismatched join_name")
  }
  // 4c. Branch count mismatch -> DefinitionDrift
  match
    gw_validate_err(np_call, @activity.ActivityStateData::{
      root: {
        current: Some(
          @activity.NodeStateData::Parallel(
            split_name="psOut",
            join_name="pjOut",
            branches=[
              {
                current: Some(
                  @activity.NodeStateData::Interaction(node_name="afterIn"),
                ),
              },
            ],
          ),
        ),
      },
    }) {
    Some(@activity.ActivityStateError::DefinitionDrift(..)) => ()
    _ => fail("expected DefinitionDrift for parallel branch count mismatch")
  }
  // 4d. Node from outside branch stuffed into parallel branch -> DefinitionDrift
  match
    gw_validate_err(np_call, @activity.ActivityStateData::{
      root: {
        current: Some(
          @activity.NodeStateData::Parallel(
            split_name="psOut",
            join_name="pjOut",
            branches=[
              {
                current: Some(
                  @activity.NodeStateData::Interaction(node_name="done"),
                ),
              },
              {
                current: Some(
                  @activity.NodeStateData::Interaction(node_name="side1"),
                ),
              },
            ],
          ),
        ),
      },
    }) {
    Some(@activity.ActivityStateError::DefinitionDrift(..)) => ()
    _ => fail("expected DefinitionDrift for out-of-branch node in Parallel")
  }
  // 4e. Active Parallel with ALL branches None -> CorruptedState
  match
    gw_validate_err(np_call, @activity.ActivityStateData::{
      root: {
        current: Some(
          @activity.NodeStateData::Parallel(
            split_name="psOut",
            join_name="pjOut",
            branches=[{ current: None, }, { current: None, }],
          ),
        ),
      },
    }) {
    Some(@activity.ActivityStateError::CorruptedState(..)) => ()
    _ => fail("expected CorruptedState for all-None active Parallel")
  }
}
