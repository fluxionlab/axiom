///|
fn mk_grp_inter(name : String) -> @core.Interaction {
  @core.Interaction::new(
    name~,
    action=@core.Action::new(name, kind=@core.ActionKind::Custom(name)),
  )
}

///|
fn assert_state_json_roundtrip(
  call : @activity.ActivityCall,
  state : @activity.ActivityStateData,
) -> Unit raise {
  call.validate_state(state, activity_id="rt_check")
  let canonical = state.to_canonical_json_string()
  let reparsed = @activity.ActivityStateData::parse_json_string(
    canonical,
    activity=call.activity.name,
    activity_id="rt_check",
  )
  assert_eq(reparsed, state)
  assert_eq(reparsed.to_canonical_json_string(), canonical)
}

///|
fn advance_err(
  call : @activity.ActivityCall,
  state : @activity.ActivityStateData,
  interaction_name : String,
) -> @activity.ActivityStateError? {
  let _ = call.advance_state(state, interaction_name, activity_id="aid1") catch {
    err => return Some(err)
  }
  None
}

///|
fn validate_err(
  call : @activity.ActivityCall,
  state : @activity.ActivityStateData,
) -> @activity.ActivityStateError? {
  call.validate_state(state, activity_id="aid1") catch {
    err => return Some(err)
  }
  None
}

///|
test "[Q05-C1-Z3] Any group single-step completion, multi-step sibling pruning & successor advance" {
  let act = @activity.Activity::new(
    "anyFlow",
    interactions=[mk_grp_inter("start"), mk_grp_inter("wrapUp")],
    groups=[
      @activity.ActivityGroup::any("choice", [
        @activity.Activity::new("singleB", interactions=[mk_grp_inter("s1")]),
        @activity.Activity::new(
          "twoStepB",
          interactions=[mk_grp_inter("m1"), mk_grp_inter("m2")],
          transfers=[@activity.Transfer::new("t_m", source="m1", target="m2")],
        ),
        @activity.Activity::new(
          "threeStepB",
          interactions=[
            mk_grp_inter("t1"),
            mk_grp_inter("t2"),
            mk_grp_inter("t3"),
          ],
          transfers=[
            @activity.Transfer::new("t_12", source="t1", target="t2"),
            @activity.Transfer::new("t_23", source="t2", target="t3"),
          ],
        ),
      ]),
    ],
    transfers=[
      @activity.Transfer::new("t_in", source="start", target="choice"),
      @activity.Transfer::new("t_out", source="choice", target="wrapUp"),
    ],
  )
  let call = @activity.ActivityCall::compile(act)
  let s0 = call.initial_state()
  assert_eq(call.available_interactions(s0), ["start"])
  assert_state_json_roundtrip(call, s0)

  let s1 = call.advance_state(s0, "start")
  assert_eq(call.available_interactions(s1), ["s1", "m1", "t1"])
  assert_state_json_roundtrip(call, s1)

  // Path A: single-step branch s1 completes Any immediately and advances to wrapUp
  let sa1 = call.advance_state(s1, "s1")
  assert_eq(call.available_interactions(sa1), ["wrapUp"])
  assert_state_json_roundtrip(call, sa1)
  assert_eq(
    advance_err(call, sa1, "m1"),
    Some(
      @activity.ActivityStateError::InteractionNotAvailable(
        activity="anyFlow",
        activity_id="aid1",
        interaction="m1",
      ),
    ),
  )
  let sa2 = call.advance_state(sa1, "wrapUp")
  assert_true(sa2.is_completed())

  // Path B: two-step branch m1 immediately prunes s1 & t1
  let sb1 = call.advance_state(s1, "m1")
  assert_eq(call.available_interactions(sb1), ["m2"])
  assert_state_json_roundtrip(call, sb1)
  assert_false(call.is_interaction_available(sb1, "s1"))
  assert_false(call.is_interaction_available(sb1, "t1"))
  assert_true(advance_err(call, sb1, "s1") is Some(_))
  assert_true(advance_err(call, sb1, "t1") is Some(_))
  let sb2 = call.advance_state(sb1, "m2")
  assert_eq(call.available_interactions(sb2), ["wrapUp"])
  assert_state_json_roundtrip(call, sb2)
  let sb3 = call.advance_state(sb2, "wrapUp")
  assert_true(sb3.is_completed())

  // Path C: three-step branch t1 -> t2 -> t3 prunes on t1, advances through t2, exits on t3
  let sc1 = call.advance_state(s1, "t1")
  assert_eq(call.available_interactions(sc1), ["t2"])
  assert_state_json_roundtrip(call, sc1)
  let sc2 = call.advance_state(sc1, "t2")
  assert_eq(call.available_interactions(sc2), ["t3"])
  assert_state_json_roundtrip(call, sc2)
  let sc3 = call.advance_state(sc2, "t3")
  assert_eq(call.available_interactions(sc3), ["wrapUp"])
  let sc4 = call.advance_state(sc3, "wrapUp")
  assert_true(sc4.is_completed())
}

///|
test "[Q05-C1-Z3] Every group unequal-length branches, arbitrary interleaving & full join" {
  let act = @activity.Activity::new(
    "everyFlow",
    interactions=[mk_grp_inter("init"), mk_grp_inter("close")],
    groups=[
      @activity.ActivityGroup::every("signoffs", [
        @activity.Activity::new("b1", interactions=[mk_grp_inter("a1")]),
        @activity.Activity::new(
          "b2",
          interactions=[mk_grp_inter("b1_s"), mk_grp_inter("b2_s")],
          transfers=[
            @activity.Transfer::new("t_b", source="b1_s", target="b2_s"),
          ],
        ),
        @activity.Activity::new(
          "b3",
          interactions=[
            mk_grp_inter("c1"),
            mk_grp_inter("c2"),
            mk_grp_inter("c3"),
          ],
          transfers=[
            @activity.Transfer::new("t_c1", source="c1", target="c2"),
            @activity.Transfer::new("t_c2", source="c2", target="c3"),
          ],
        ),
      ]),
    ],
    transfers=[
      @activity.Transfer::new("t_in", source="init", target="signoffs"),
      @activity.Transfer::new("t_out", source="signoffs", target="close"),
    ],
  )
  let call = @activity.ActivityCall::compile(act)
  let s1 = call.advance_state(call.initial_state(), "init")
  assert_eq(call.available_interactions(s1), ["a1", "b1_s", "c1"])
  assert_state_json_roundtrip(call, s1)

  // Interleaving 1: a1 -> c1 -> b1_s -> c2 -> b2_s -> c3 -> close
  let s2 = call.advance_state(s1, "a1")
  assert_eq(call.available_interactions(s2), ["b1_s", "c1"])
  assert_false(call.is_interaction_available(s2, "close"))
  assert_true(advance_err(call, s2, "a1") is Some(_))
  assert_state_json_roundtrip(call, s2)

  let s3 = call.advance_state(s2, "c1")
  assert_eq(call.available_interactions(s3), ["b1_s", "c2"])
  let s4 = call.advance_state(s3, "b1_s")
  assert_eq(call.available_interactions(s4), ["b2_s", "c2"])
  let s5 = call.advance_state(s4, "c2")
  assert_eq(call.available_interactions(s5), ["b2_s", "c3"])
  let s6 = call.advance_state(s5, "b2_s")
  assert_eq(call.available_interactions(s6), ["c3"])
  assert_false(call.is_interaction_available(s6, "close"))
  assert_state_json_roundtrip(call, s6)

  let s7 = call.advance_state(s6, "c3")
  assert_eq(call.available_interactions(s7), ["close"])
  assert_state_json_roundtrip(call, s7)
  let s8 = call.advance_state(s7, "close")
  assert_true(s8.is_completed())

  // Interleaving 2: finish longest branch first (c1 -> c2 -> c3 -> b1_s -> b2_s -> a1 -> close)
  let mut cur = s1
  for step in ["c1", "c2", "c3", "b1_s", "b2_s"] {
    cur = call.advance_state(cur, step)
    assert_false(call.is_interaction_available(cur, "close"))
    assert_state_json_roundtrip(call, cur)
  }
  assert_eq(call.available_interactions(cur), ["a1"])
  cur = call.advance_state(cur, "a1")
  assert_eq(call.available_interactions(cur), ["close"])
  cur = call.advance_state(cur, "close")
  assert_true(cur.is_completed())
}

///|
test "[Q05-C1-Z3] Race group first-branch-to-finish wins even when siblings are partially advanced" {
  let act = @activity.Activity::new(
    "raceFlow",
    interactions=[mk_grp_inter("start"), mk_grp_inter("award")],
    groups=[
      @activity.ActivityGroup::race("contest", [
        @activity.Activity::new(
          "fast",
          interactions=[mk_grp_inter("f1"), mk_grp_inter("f2")],
          transfers=[@activity.Transfer::new("t_f", source="f1", target="f2")],
        ),
        @activity.Activity::new(
          "slow",
          interactions=[
            mk_grp_inter("s1"),
            mk_grp_inter("s2"),
            mk_grp_inter("s3"),
          ],
          transfers=[
            @activity.Transfer::new("t_s1", source="s1", target="s2"),
            @activity.Transfer::new("t_s2", source="s2", target="s3"),
          ],
        ),
        @activity.Activity::new("instant", interactions=[mk_grp_inter("inst")]),
      ]),
    ],
    transfers=[
      @activity.Transfer::new("t_in", source="start", target="contest"),
      @activity.Transfer::new("t_out", source="contest", target="award"),
    ],
  )
  let call = @activity.ActivityCall::compile(act)
  let r0 = call.advance_state(call.initial_state(), "start")
  assert_eq(call.available_interactions(r0), ["f1", "s1", "inst"])

  // Path A: slow advances twice, fast advances once, then fast finishes -> slow & instant invalidated immediately
  let r1 = call.advance_state(r0, "s1")
  assert_eq(call.available_interactions(r1), ["f1", "s2", "inst"])
  let r2 = call.advance_state(r1, "f1")
  assert_eq(call.available_interactions(r2), ["f2", "s2", "inst"])
  let r3 = call.advance_state(r2, "s2")
  assert_eq(call.available_interactions(r3), ["f2", "s3", "inst"])
  assert_state_json_roundtrip(call, r3)

  let r4 = call.advance_state(r3, "f2")
  assert_eq(call.available_interactions(r4), ["award"])
  assert_false(call.is_interaction_available(r4, "s3"))
  assert_false(call.is_interaction_available(r4, "inst"))
  assert_true(advance_err(call, r4, "s3") is Some(_))
  assert_true(call.advance_state(r4, "award").is_completed())

  // Path B: slow advances once, instant completes immediately -> Race completes
  let rb1 = call.advance_state(r0, "s1")
  let rb2 = call.advance_state(rb1, "inst")
  assert_eq(call.available_interactions(rb2), ["award"])
  assert_false(call.is_interaction_available(rb2, "s2"))
  assert_true(call.advance_state(rb2, "award").is_completed())
}

///|
async test "[Q05-C1-Z3] multi-level nested groups, group-as-root end-to-end & drift/corruption validation" {
  // 1. Nested Any containing (Every -> afterEvery) vs (Race) vs simple branch
  let nested_act = @activity.Activity::new(
    "nestedGroups",
    interactions=[mk_grp_inter("finish")],
    groups=[
      @activity.ActivityGroup::any("outerAny", [
        @activity.Activity::new(
          "everyBranch",
          interactions=[mk_grp_inter("afterEvery")],
          groups=[
            @activity.ActivityGroup::every("innerEvery", [
              @activity.Activity::new(
                "eb1",
                interactions=[mk_grp_inter("e1"), mk_grp_inter("e2")],
                transfers=[
                  @activity.Transfer::new("t_e", source="e1", target="e2"),
                ],
              ),
              @activity.Activity::new("eb2", interactions=[mk_grp_inter("e3")]),
            ]),
          ],
          transfers=[
            @activity.Transfer::new(
              "t_ev_after",
              source="innerEvery",
              target="afterEvery",
            ),
          ],
        ),
        @activity.Activity::new("raceBranch", groups=[
          @activity.ActivityGroup::race("innerRace", [
            @activity.Activity::new(
              "rb1",
              interactions=[mk_grp_inter("r1"), mk_grp_inter("r2")],
              transfers=[
                @activity.Transfer::new("t_r", source="r1", target="r2"),
              ],
            ),
            @activity.Activity::new("rb2", interactions=[mk_grp_inter("r3")]),
          ]),
        ]),
        @activity.Activity::new("quickBranch", interactions=[
          mk_grp_inter("quick"),
        ]),
      ]),
    ],
    transfers=[
      @activity.Transfer::new("t_fin", source="outerAny", target="finish"),
    ],
  )
  let call = @activity.ActivityCall::compile(nested_act)

  // Group-as-root: is_head_interaction must penetrate multi-level groups accurately
  for h in ["e1", "e3", "r1", "r3", "quick"] {
    assert_true(call.is_head_interaction(h))
  }
  for nh in ["e2", "afterEvery", "r2", "finish"] {
    assert_false(call.is_head_interaction(nh))
  }

  let s0 = call.initial_state()
  assert_eq(call.available_interactions(s0), ["e1", "e3", "r1", "r3", "quick"])
  assert_state_json_roundtrip(call, s0)

  // Internal progress inside innerEvery (e1 -> e2) keeps sibling branches of outerAny open until innerEvery completes
  let s1 = call.advance_state(s0, "e1")
  assert_eq(call.available_interactions(s1), ["e2", "e3", "r1", "r3", "quick"])
  let s2 = call.advance_state(s1, "e3")
  assert_eq(call.available_interactions(s2), ["e2", "r1", "r3", "quick"])
  assert_state_json_roundtrip(call, s2)

  // Completing e2 finishes innerEvery (head of everyBranch) -> advances to afterEvery AND prunes raceBranch & quickBranch!
  let s3 = call.advance_state(s2, "e2")
  assert_eq(call.available_interactions(s3), ["afterEvery"])
  assert_false(call.is_interaction_available(s3, "r1"))
  assert_false(call.is_interaction_available(s3, "quick"))
  assert_state_json_roundtrip(call, s3)

  let s4 = call.advance_state(s3, "afterEvery")
  assert_eq(call.available_interactions(s4), ["finish"])
  assert_true(call.advance_state(s4, "finish").is_completed())

  // Alternative from s0: completing r3 finishes innerRace (which is the single-node raceBranch) -> outerAny completes -> finish!
  let sr1 = call.advance_state(s0, "r3")
  assert_eq(call.available_interactions(sr1), ["finish"])
  assert_true(call.advance_state(sr1, "finish").is_completed())

  // 2. Nested Every containing Any and Race
  let every_nested = @activity.Activity::new("everyNested", groups=[
    @activity.ActivityGroup::every("topEvery", [
      @activity.Activity::new("bAny", groups=[
        @activity.ActivityGroup::any("subAny", [
          @activity.Activity::new(
            "sa1",
            interactions=[mk_grp_inter("a1"), mk_grp_inter("a2")],
            transfers=[@activity.Transfer::new("t_a", source="a1", target="a2")],
          ),
          @activity.Activity::new("sa2", interactions=[mk_grp_inter("a3")]),
        ]),
      ]),
      @activity.Activity::new("bRace", groups=[
        @activity.ActivityGroup::race("subRace", [
          @activity.Activity::new(
            "sr1",
            interactions=[mk_grp_inter("x1"), mk_grp_inter("x2")],
            transfers=[@activity.Transfer::new("t_x", source="x1", target="x2")],
          ),
          @activity.Activity::new("sr2", interactions=[mk_grp_inter("y1")]),
        ]),
      ]),
    ]),
  ])
  let en_call = @activity.ActivityCall::compile(every_nested)
  let mut es = en_call.initial_state()
  assert_eq(en_call.available_interactions(es), ["a1", "a3", "x1", "y1"])
  es = en_call.advance_state(es, "a1") // prunes a3, leaves a2 alongside x1, y1
  assert_eq(en_call.available_interactions(es), ["a2", "x1", "y1"])
  es = en_call.advance_state(es, "x1") // advances x1 -> x2, Race not done yet
  assert_eq(en_call.available_interactions(es), ["a2", "x2", "y1"])
  es = en_call.advance_state(es, "y1") // y1 wins subRace -> only a2 remains!
  assert_eq(en_call.available_interactions(es), ["a2"])
  es = en_call.advance_state(es, "a2") // completes subAny & topEvery!
  assert_true(es.is_completed())

  // 3. Group-as-root end-to-end via ActivityManager + Controller::dispatch on SQLite
  let mgr = @activity.ActivityManager::new([nested_act])
  let schema = mgr.build_schema()
  let db = @driver.SqliteDriver::open_memory()
  let ctrl = @runtime.Controller::new(schema, db)
  mgr.bind_controller(ctrl)
  ctrl.setup()

  // Head interaction `e3` (deep inside outerAny -> innerEvery) starts a new instance without activityId
  let d1 = mgr.dispatch(
    ctrl,
    "nestedGroups",
    "e3",
    @runtime.InteractionContext::new(user_id=Some("u1")),
  )
  let aid = match d1.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ => fail("expected activityId from group-as-root head dispatch")
  }
  assert_eq(
    d1.after_dispatch_context.get("stateVersion"),
    Some(Json::number(1.0)),
  )
  assert_eq(
    d1.after_dispatch_context.get("completed"),
    Some(Json::boolean(false)),
  )

  ignore(
    mgr.dispatch(
      ctrl,
      "nestedGroups",
      "e1",
      @runtime.InteractionContext::new(user_id=Some("u1")),
      activity_id=Some(aid),
    ),
  )
  ignore(
    mgr.dispatch(
      ctrl,
      "nestedGroups",
      "e2",
      @runtime.InteractionContext::new(user_id=Some("u1")),
      activity_id=Some(aid),
    ),
  )
  ignore(
    mgr.dispatch(
      ctrl,
      "nestedGroups",
      "afterEvery",
      @runtime.InteractionContext::new(user_id=Some("u1")),
      activity_id=Some(aid),
    ),
  )
  let d_final = mgr.dispatch(
    ctrl,
    "nestedGroups",
    "finish",
    @runtime.InteractionContext::new(user_id=Some("u1")),
    activity_id=Some(aid),
  )
  assert_eq(
    d_final.after_dispatch_context.get("completed"),
    Some(Json::boolean(true)),
  )
  assert_eq(
    d_final.after_dispatch_context.get("stateVersion"),
    Some(Json::number(5.0)),
  )
  @driver.DatabaseDriver::close(db)

  // 4. Group DefinitionDrift & CorruptedState validation
  // 4a. Any with 0 persisted children -> DefinitionDrift
  match
    validate_err(call, @activity.ActivityStateData::{
      root: {
        current: Some(
          @activity.NodeStateData::Group(node_name="outerAny", children=[]),
        ),
      },
    }) {
    Some(@activity.ActivityStateError::DefinitionDrift(..)) => ()
    _ => fail("expected DefinitionDrift for empty Any children")
  }
  // 4b. Every with wrong branch count -> DefinitionDrift
  match
    validate_err(en_call, @activity.ActivityStateData::{
      root: {
        current: Some(
          @activity.NodeStateData::Group(node_name="topEvery", children=[
            { current: None, },
          ]),
        ),
      },
    }) {
    Some(@activity.ActivityStateError::DefinitionDrift(..)) => ()
    _ => fail("expected DefinitionDrift for Every branch count mismatch")
  }
  // 4c. Node belonging to wrong sequence stuffed into root -> DefinitionDrift
  match
    validate_err(call, @activity.ActivityStateData::{
      root: {
        current: Some(@activity.NodeStateData::Interaction(node_name="e1")),
      },
    }) {
    Some(@activity.ActivityStateError::DefinitionDrift(..)) => ()
    _ => fail("expected DefinitionDrift for child node in root seq")
  }
  // 4d. Active Every group with ALL children None -> CorruptedState
  match
    validate_err(en_call, @activity.ActivityStateData::{
      root: {
        current: Some(
          @activity.NodeStateData::Group(node_name="topEvery", children=[
            { current: None, },
            { current: None, },
          ]),
        ),
      },
    }) {
    Some(@activity.ActivityStateError::CorruptedState(..)) => ()
    _ => fail("expected CorruptedState for all-None active Every group")
  }
  // 4e. Active Any group with a None child -> CorruptedState
  match
    validate_err(call, @activity.ActivityStateData::{
      root: {
        current: Some(
          @activity.NodeStateData::Group(node_name="outerAny", children=[
            { current: None, },
            {
              current: Some(
                @activity.NodeStateData::Interaction(node_name="quick"),
              ),
            },
          ]),
        ),
      },
    }) {
    Some(@activity.ActivityStateError::CorruptedState(..)) => ()
    _ => fail("expected CorruptedState for None child in active Any group")
  }
  // 4f. Active Any group with duplicate child branch -> CorruptedState
  match
    validate_err(call, @activity.ActivityStateData::{
      root: {
        current: Some(
          @activity.NodeStateData::Group(node_name="outerAny", children=[
            {
              current: Some(
                @activity.NodeStateData::Interaction(node_name="quick"),
              ),
            },
            {
              current: Some(
                @activity.NodeStateData::Interaction(node_name="quick"),
              ),
            },
          ]),
        ),
      },
    }) {
    Some(@activity.ActivityStateError::CorruptedState(..)) => ()
    _ => fail("expected CorruptedState for duplicate branch in Any group")
  }
}
