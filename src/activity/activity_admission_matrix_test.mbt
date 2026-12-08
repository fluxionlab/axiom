///|
fn rt_err_text(err : @runtime.RuntimeError) -> String {
  let e : Error = err
  e.to_string()
}

///|
fn act_err_text(err : @activity.ActivityStateError) -> String {
  @activity.encode_activity_state_error(err)
}

///|
fn mk_adm_inter(
  name : String,
  conditions~ : @core.Conditions? = None,
) -> @core.Interaction {
  @core.Interaction::new(
    name~,
    action=@core.Action::new(name, kind=@core.ActionKind::Custom(name)),
    conditions~,
  )
}

///|
async fn expect_dispatch_state_error_both_entries(
  manager : @activity.ActivityManager,
  ctrl : @runtime.Controller,
  activity_name : String,
  interaction_name : String,
  ctx : @runtime.InteractionContext,
  activity_id~ : String? = None,
) -> (@activity.ActivityStateError, @activity.ActivityStateError) {
  // Entry 1: direct Controller::dispatch
  let direct_ctx = match activity_id {
    Some(aid) => @activity.with_activity_id(ctx, aid)
    None => ctx
  }
  let direct_err : Ref[@runtime.RuntimeError?] = Ref(None)
  ignore(
    ctrl.dispatch(
      @activity.scoped_interaction_name(activity_name, interaction_name),
      direct_ctx,
    ),
  ) catch {
    err => direct_err.val = Some(err)
  }
  let classified_direct = match direct_err.val {
    Some(e) =>
      match @activity.classify_runtime_error(e) {
        Some(se) => se
        None =>
          fail(
            "expected classified ActivityStateError from Controller::dispatch, got: " +
            rt_err_text(e),
          )
      }
    None =>
      fail(
        "expected Controller::dispatch to fail for " +
        activity_name +
        ":" +
        interaction_name,
      )
  }

  // Entry 2: ActivityManager::dispatch
  let mgr_err : Ref[@runtime.RuntimeError?] = Ref(None)
  ignore(
    manager.dispatch(ctrl, activity_name, interaction_name, ctx, activity_id~),
  ) catch {
    err => mgr_err.val = Some(err)
  }
  let classified_mgr = match mgr_err.val {
    Some(e) =>
      match @activity.classify_runtime_error(e) {
        Some(se) => se
        None =>
          fail(
            "expected classified ActivityStateError from ActivityManager::dispatch, got: " +
            rt_err_text(e),
          )
      }
    None =>
      fail(
        "expected ActivityManager::dispatch to fail for " +
        activity_name +
        ":" +
        interaction_name,
      )
  }
  (classified_direct, classified_mgr)
}

///|
async fn sql_update_activity_state(
  driver : &@driver.DatabaseDriver,
  is_postgres : Bool,
  activity_id : String,
  raw_state : String,
) -> Unit {
  if is_postgres {
    ignore(
      driver.execute(
        "UPDATE \"_Activity_\" SET \"state\" = $1::jsonb WHERE \"id\" = $2",
        [@driver.SqlValue::Text(raw_state), @driver.SqlValue::Text(activity_id)],
      ),
    )
  } else {
    ignore(
      driver.execute(
        "UPDATE \"_Activity_\" SET \"state\" = ?1 WHERE \"id\" = ?2",
        [@driver.SqlValue::Text(raw_state), @driver.SqlValue::Text(activity_id)],
      ),
    )
  }
}

///|
async fn sql_set_activity_state_null(
  driver : &@driver.DatabaseDriver,
  is_postgres : Bool,
  activity_id : String,
) -> Unit {
  let sql = if is_postgres {
    "UPDATE \"_Activity_\" SET \"state\" = NULL WHERE \"id\" = $1"
  } else {
    "UPDATE \"_Activity_\" SET \"state\" = NULL WHERE \"id\" = ?1"
  }
  ignore(driver.execute(sql, [@driver.SqlValue::Text(activity_id)]))
}

///|
async fn assert_zero_side_effects(
  ctrl : @runtime.Controller,
  expected_audit_count : Int32,
  expected_event_count : Int32,
  activity_id : String,
  expected_state_json : String,
  expected_version : Int64,
) -> Unit {
  assert_eq(ctrl.find_records("AdmAudit").length(), expected_audit_count)
  assert_eq(
    ctrl.find_records(@core.interaction_event_entity_name).length(),
    expected_event_count,
  )
  let rec = ctrl
    .find_one(
      @activity.activity_entity_name,
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(activity_id)),
    )
    .unwrap()
  assert_eq(
    rec.get("stateVersion"),
    Some(@driver.SqlValue::Int(expected_version)),
  )
  match rec.get("state") {
    Some(@driver.SqlValue::Text(raw)) => {
      let parsed_actual = @activity.ActivityStateData::parse_json_string(raw)
      let parsed_expected = @activity.ActivityStateData::parse_json_string(
        expected_state_json,
      )
      assert_eq(parsed_actual, parsed_expected)
    }
    _ => fail("expected persisted state text")
  }
}

///|
fn build_admission_matrix_activities() -> (
  @activity.Activity,
  @activity.Activity,
  @activity.Activity,
  @activity.Activity,
) {
  // Activity 1: flowA — start -> Any(anyA1->anyA2, anyB1) -> Every(ev1, ev2) -> Race(rc1, rc2) -> finish
  // Includes role predicate guard on anyA1 and cross-step userRef guard on finish
  let start_a = mk_adm_inter("startA")
  let any_a1 = mk_adm_inter(
    "anyA1",
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "require_reviewer_role",
          predicate=Some(
            @core.BoolExp::atom(
              "payload.role",
              @core.MatchOp::Eq(Json::string("reviewer")),
            ),
          ),
        ),
      ),
    ),
  )
  let any_a2 = mk_adm_inter("anyA2")
  let any_b1 = mk_adm_inter("anyB1")
  let ev1 = mk_adm_inter("ev1")
  let ev2 = mk_adm_inter("ev2")
  let rc1 = mk_adm_inter("rc1")
  let rc2 = mk_adm_inter("rc2")
  let finish_a = mk_adm_inter(
    "finishA",
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "must_match_starter_user_ref",
          handler_name=Some("must_match_starter_user_ref"),
        ),
      ),
    ),
  )

  let flow_a = @activity.Activity::new(
    "flowA",
    interactions=[start_a, finish_a],
    groups=[
      @activity.ActivityGroup::any("anyGrp", [
        @activity.Activity::new("anyBranch1", interactions=[any_a1, any_a2], transfers=[
          @activity.Transfer::new("t_a1_a2", source="anyA1", target="anyA2"),
        ]),
        @activity.Activity::new("anyBranch2", interactions=[any_b1]),
      ]),
      @activity.ActivityGroup::every("everyGrp", [
        @activity.Activity::new("evBranch1", interactions=[ev1]),
        @activity.Activity::new("evBranch2", interactions=[ev2]),
      ]),
      @activity.ActivityGroup::race("raceGrp", [
        @activity.Activity::new("rcBranch1", interactions=[rc1]),
        @activity.Activity::new("rcBranch2", interactions=[rc2]),
      ]),
    ],
    transfers=[
      @activity.Transfer::new("t_s_any", source="startA", target="anyGrp"),
      @activity.Transfer::new("t_any_ev", source="anyGrp", target="everyGrp"),
      @activity.Transfer::new("t_ev_rc", source="everyGrp", target="raceGrp"),
      @activity.Transfer::new("t_rc_fin", source="raceGrp", target="finishA"),
    ],
  )

  // Activity 2: flowB — separate workflow for cross-activity activityId mismatch tests
  let flow_b = @activity.Activity::new(
    "flowB",
    interactions=[mk_adm_inter("bStart"), mk_adm_inter("bEnd")],
    transfers=[@activity.Transfer::new("t_b", source="bStart", target="bEnd")],
  )

  // Activity 3: parFlow — pStart -> ParallelSplit(pSplit) -> (pLeft, pRight) -> ParallelJoin(pJoin) -> pDone
  let par_flow = @activity.Activity::new(
    "parFlow",
    interactions=[
      mk_adm_inter("pStart"),
      mk_adm_inter("pLeft"),
      mk_adm_inter("pRight"),
      mk_adm_inter("pDone"),
    ],
    gateways=[
      @activity.Gateway::parallel_split("pSplit"),
      @activity.Gateway::parallel_join("pJoin"),
    ],
    transfers=[
      @activity.Transfer::new("tp0", source="pStart", target="pSplit"),
      @activity.Transfer::new("tp1", source="pSplit", target="pLeft"),
      @activity.Transfer::new("tp2", source="pSplit", target="pRight"),
      @activity.Transfer::new("tp3", source="pLeft", target="pJoin"),
      @activity.Transfer::new("tp4", source="pRight", target="pJoin"),
      @activity.Transfer::new("tp5", source="pJoin", target="pDone"),
    ],
  )

  // Activity 4: strictGwFlow — gStart -> ExclusiveSplit(gSplit, no default!) -> (gHigh, gLow) -> gJoin
  let strict_gw_flow = @activity.Activity::new(
    "strictGwFlow",
    interactions=[
      mk_adm_inter("gStart"),
      mk_adm_inter("gHigh"),
      mk_adm_inter("gLow"),
    ],
    gateways=[
      @activity.Gateway::exclusive_split("gSplit"),
      @activity.Gateway::exclusive_join("gJoin"),
    ],
    transfers=[
      @activity.Transfer::new("tg0", source="gStart", target="gSplit"),
      @activity.Transfer::conditional(
        "tg_high",
        source="gSplit",
        target="gHigh",
        predicate=@core.BoolExp::atom(
          "payload.tier",
          @core.MatchOp::Eq(Json::string("high")),
        ),
      ),
      @activity.Transfer::conditional(
        "tg_low",
        source="gSplit",
        target="gLow",
        predicate=@core.BoolExp::atom(
          "payload.tier",
          @core.MatchOp::Eq(Json::string("low")),
        ),
      ),
      @activity.Transfer::new("tg_hj", source="gHigh", target="gJoin"),
      @activity.Transfer::new("tg_lj", source="gLow", target="gJoin"),
    ],
  )

  (flow_a, flow_b, par_flow, strict_gw_flow)
}

///|
async fn run_c2_z2_admission_matrix(
  driver : &@driver.DatabaseDriver,
  is_postgres : Bool,
) -> Unit {
  let (flow_a, flow_b, par_flow, strict_gw_flow) = build_admission_matrix_activities()
  let manager = @activity.ActivityManager::new([
    flow_a, flow_b, par_flow, strict_gw_flow,
  ])
  let audit_entity = @core.Entity::new("AdmAudit", properties=[
    @core.Property::string("step"),
    @core.Property::string("activity_ref"),
  ])
  let schema = manager.build_schema(entities=[audit_entity])
  let ctrl = @runtime.Controller::new(schema, driver)

  // Register a business write action on EVERY interaction so any leaked write is immediately caught
  let all_acts = [flow_a, flow_b, par_flow, strict_gw_flow]
  for act in all_acts {
    let aname = act.name
    for inter in act.all_interactions() {
      let iname = inter.name
      manager.register_step_action(aname, iname, async fn(wctx, _ictx, aid) {
        ignore(
          wctx.create_fact(
            "AdmAudit",
            Map([
              ("step", @driver.SqlValue::Text(aname + ":" + iname)),
              ("activity_ref", @driver.SqlValue::Text(aid)),
            ]),
          ),
        )
      })
    }
  }
  manager.bind_controller(ctrl)

  // Cross-step userRef guard: only the original startA user may invoke finishA
  ctrl.register_condition("must_match_starter_user_ref", async fn(check_ctx) {
    let aid = match @activity.extract_activity_id(check_ctx.interaction_ctx) {
      Some(id) => id
      None => return false
    }
    let starts = @activity.find_activity_events_in_condition(
      check_ctx,
      aid,
      interaction_name=Some("flowA:startA"),
    )
    if starts.length() != 1 {
      return false
    }
    match (starts[0].get("user_id"), check_ctx.interaction_ctx.user_id) {
      (Some(@driver.SqlValue::Text(starter)), Some(caller)) => starter == caller
      _ => false
    }
  })
  ctrl.setup()

  // =========================================================================
  // 1. MissingActivityId (non-head without activityId, or empty string)
  // =========================================================================
  let (e1_d, e1_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "flowA",
    "anyA1",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("role", @driver.SqlValue::Text("reviewer"))]),
    ),
  )
  assert_eq(
    e1_d,
    @activity.ActivityStateError::MissingActivityId(
      activity="flowA",
      interaction="anyA1",
    ),
  )
  assert_eq(e1_m, e1_d)
  // Empty activityId in metadata and payload must also be treated as absent -> MissingActivityId
  let (e1b_d, e1b_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "flowA",
    "finishA",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("activityId", @driver.SqlValue::Text(""))]),
      metadata=Map([("activityId", @driver.SqlValue::Text(""))]),
    ),
  )
  assert_eq(
    e1b_d,
    @activity.ActivityStateError::MissingActivityId(
      activity="flowA",
      interaction="finishA",
    ),
  )
  assert_eq(e1b_m, e1b_d)
  assert_eq(ctrl.find_records("AdmAudit").length(), 0)
  assert_eq(ctrl.find_records(@core.interaction_event_entity_name).length(), 0)
  assert_eq(ctrl.find_records(@activity.activity_entity_name).length(), 0)

  // =========================================================================
  // 2. ActivityNotFound (unknown activityId on head and non-head)
  // =========================================================================
  let (e2_d, e2_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "flowA",
    "anyA1",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("role", @driver.SqlValue::Text("reviewer"))]),
    ),
    activity_id=Some("missing-act-999"),
  )
  assert_eq(
    e2_d,
    @activity.ActivityStateError::ActivityNotFound(
      activity="flowA",
      activity_id="missing-act-999",
    ),
  )
  assert_eq(e2_m, e2_d)
  let (e2h_d, e2h_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "flowA",
    "startA",
    @runtime.InteractionContext::new(user_id=Some("u1")),
    activity_id=Some("missing-head-888"),
  )
  assert_eq(
    e2h_d,
    @activity.ActivityStateError::ActivityNotFound(
      activity="flowA",
      activity_id="missing-head-888",
    ),
  )
  assert_eq(e2h_m, e2h_d)
  assert_eq(ctrl.find_records("AdmAudit").length(), 0)
  assert_eq(ctrl.find_records(@core.interaction_event_entity_name).length(), 0)

  // Also verify UnknownActivity via both entry points
  let (e_unk_d, e_unk_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "nonexistentFlow",
    "stepX",
    @runtime.InteractionContext::new(user_id=Some("u1")),
  )
  assert_eq(
    e_unk_d,
    @activity.ActivityStateError::UnknownActivity("nonexistentFlow"),
  )
  assert_eq(e_unk_m, e_unk_d)

  // =========================================================================
  // 3. Start flowA instance (aid_a) & test ActivityInstanceMismatch (flowA -> flowB)
  // =========================================================================
  let r_start = manager.dispatch(
    ctrl,
    "flowA",
    "startA",
    @runtime.InteractionContext::new(user_id=Some("alice")),
  )
  let aid_a = match r_start.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ => fail("expected activityId for flowA")
  }
  let (st_after_start, ver_after_start) = manager.get_state(
    ctrl, "flowA", aid_a,
  )
  assert_eq(ver_after_start, 1L)
  let state_json_v1 = st_after_start.to_canonical_json_string()

  // Pass flowA's aid_a to flowB's head and non-head steps -> ActivityInstanceMismatch
  let (e3a_d, e3a_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "flowB",
    "bStart",
    @runtime.InteractionContext::new(user_id=Some("alice")),
    activity_id=Some(aid_a),
  )
  assert_eq(
    e3a_d,
    @activity.ActivityStateError::ActivityInstanceMismatch(
      expected_activity="flowB",
      actual_activity="flowA",
      activity_id=aid_a,
    ),
  )
  assert_eq(e3a_m, e3a_d)
  let (e3b_d, e3b_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "flowB",
    "bEnd",
    @runtime.InteractionContext::new(user_id=Some("alice")),
    activity_id=Some(aid_a),
  )
  assert_eq(e3b_d, e3a_d)
  assert_eq(e3b_m, e3a_d)
  assert_zero_side_effects(ctrl, 1, 1, aid_a, state_json_v1, 1L)

  // =========================================================================
  // 4. Role & Cross-step AdmissionDenied + InteractionNotAvailable matrix
  // =========================================================================
  // 4a. Unactivated future step `ev1` and `finishA` while at `anyGrp` -> InteractionNotAvailable
  let (e_unact_d, e_unact_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "flowA",
    "ev1",
    @runtime.InteractionContext::new(user_id=Some("alice")),
    activity_id=Some(aid_a),
  )
  assert_eq(
    e_unact_d,
    @activity.ActivityStateError::InteractionNotAvailable(
      activity="flowA",
      activity_id=aid_a,
      interaction="ev1",
    ),
  )
  assert_eq(e_unact_m, e_unact_d)
  assert_zero_side_effects(ctrl, 1, 1, aid_a, state_json_v1, 1L)

  // 4b. Wrong role on `anyA1` (`guest` instead of `reviewer`) -> AdmissionDenied + zero writes
  let (e_role_d, e_role_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "flowA",
    "anyA1",
    @runtime.InteractionContext::new(
      user_id=Some("bob"),
      payload=Map([("role", @driver.SqlValue::Text("guest"))]),
    ),
    activity_id=Some(aid_a),
  )
  match (e_role_d, e_role_m) {
    (
      @activity.ActivityStateError::AdmissionDenied(
        activity="flowA",
        interaction="anyA1",
        ..
      ),
      @activity.ActivityStateError::AdmissionDenied(
        activity="flowA",
        interaction="anyA1",
        ..
      ),
    ) => ()
    _ => fail("expected AdmissionDenied for wrong role on anyA1")
  }
  assert_zero_side_effects(ctrl, 1, 1, aid_a, state_json_v1, 1L)

  // 4c. Advance `anyA1` with valid role -> prunes `anyB1` immediately!
  ignore(
    manager.dispatch(
      ctrl,
      "flowA",
      "anyA1",
      @runtime.InteractionContext::new(
        user_id=Some("bob"),
        payload=Map([("role", @driver.SqlValue::Text("reviewer"))]),
      ),
      activity_id=Some(aid_a),
    ),
  )
  let (st_v2, _) = manager.get_state(ctrl, "flowA", aid_a)
  let state_json_v2 = st_v2.to_canonical_json_string()

  // Pruned `Any` sibling `anyB1` -> InteractionNotAvailable
  let (e_pruned_d, e_pruned_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "flowA",
    "anyB1",
    @runtime.InteractionContext::new(user_id=Some("bob")),
    activity_id=Some(aid_a),
  )
  assert_eq(
    e_pruned_d,
    @activity.ActivityStateError::InteractionNotAvailable(
      activity="flowA",
      activity_id=aid_a,
      interaction="anyB1",
    ),
  )
  assert_eq(e_pruned_m, e_pruned_d)
  assert_zero_side_effects(ctrl, 2, 2, aid_a, state_json_v2, 2L)

  // Advance `anyA2` -> enters `everyGrp` (ev1, ev2)
  ignore(
    manager.dispatch(
      ctrl,
      "flowA",
      "anyA2",
      @runtime.InteractionContext::new(user_id=Some("bob")),
      activity_id=Some(aid_a),
    ),
  )
  // Complete `ev1`, then repeat `ev1` -> InteractionNotAvailable!
  ignore(
    manager.dispatch(
      ctrl,
      "flowA",
      "ev1",
      @runtime.InteractionContext::new(user_id=Some("bob")),
      activity_id=Some(aid_a),
    ),
  )
  let (st_v4, _) = manager.get_state(ctrl, "flowA", aid_a)
  let state_json_v4 = st_v4.to_canonical_json_string()
  let (e_ev_dup_d, e_ev_dup_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "flowA",
    "ev1",
    @runtime.InteractionContext::new(user_id=Some("bob")),
    activity_id=Some(aid_a),
  )
  assert_eq(
    e_ev_dup_d,
    @activity.ActivityStateError::InteractionNotAvailable(
      activity="flowA",
      activity_id=aid_a,
      interaction="ev1",
    ),
  )
  assert_eq(e_ev_dup_m, e_ev_dup_d)
  assert_zero_side_effects(ctrl, 4, 4, aid_a, state_json_v4, 4L)

  // Complete `ev2` -> enters `raceGrp` (rc1, rc2)
  ignore(
    manager.dispatch(
      ctrl,
      "flowA",
      "ev2",
      @runtime.InteractionContext::new(user_id=Some("bob")),
      activity_id=Some(aid_a),
    ),
  )
  // Complete `rc1` -> `raceGrp` finishes immediately, `rc2` is lost!
  ignore(
    manager.dispatch(
      ctrl,
      "flowA",
      "rc1",
      @runtime.InteractionContext::new(user_id=Some("bob")),
      activity_id=Some(aid_a),
    ),
  )
  let (st_v6, _) = manager.get_state(ctrl, "flowA", aid_a)
  let state_json_v6 = st_v6.to_canonical_json_string()
  let (e_rc_lost_d, e_rc_lost_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "flowA",
    "rc2",
    @runtime.InteractionContext::new(user_id=Some("bob")),
    activity_id=Some(aid_a),
  )
  assert_eq(
    e_rc_lost_d,
    @activity.ActivityStateError::InteractionNotAvailable(
      activity="flowA",
      activity_id=aid_a,
      interaction="rc2",
    ),
  )
  assert_eq(e_rc_lost_m, e_rc_lost_d)
  assert_zero_side_effects(ctrl, 6, 6, aid_a, state_json_v6, 6L)

  // Cross-step userRef mismatch on `finishA`: `bob` != original starter `alice` -> AdmissionDenied!
  let (e_uref_d, e_uref_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "flowA",
    "finishA",
    @runtime.InteractionContext::new(user_id=Some("bob")),
    activity_id=Some(aid_a),
  )
  match (e_uref_d, e_uref_m) {
    (
      @activity.ActivityStateError::AdmissionDenied(
        activity="flowA",
        interaction="finishA",
        ..
      ),
      @activity.ActivityStateError::AdmissionDenied(
        activity="flowA",
        interaction="finishA",
        ..
      ),
    ) => ()
    _ => fail("expected AdmissionDenied for cross-step userRef mismatch")
  }
  assert_zero_side_effects(ctrl, 6, 6, aid_a, state_json_v6, 6L)

  // Valid starter `alice` completes `finishA` -> workflow completed (stateVersion = 7)
  let r_fin = manager.dispatch(
    ctrl,
    "flowA",
    "finishA",
    @runtime.InteractionContext::new(user_id=Some("alice")),
    activity_id=Some(aid_a),
  )
  assert_eq(
    r_fin.after_dispatch_context.get("completed"),
    Some(Json::boolean(true)),
  )
  let (st_done, ver_done) = manager.get_state(ctrl, "flowA", aid_a)
  assert_true(st_done.is_completed())
  assert_eq(ver_done, 7L)

  // Calling ANY step (head or tail) on completed activity -> InteractionNotAvailable
  let (e_comp1_d, e_comp1_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "flowA",
    "finishA",
    @runtime.InteractionContext::new(user_id=Some("alice")),
    activity_id=Some(aid_a),
  )
  assert_eq(
    e_comp1_d,
    @activity.ActivityStateError::InteractionNotAvailable(
      activity="flowA",
      activity_id=aid_a,
      interaction="finishA",
    ),
  )
  assert_eq(e_comp1_m, e_comp1_d)
  let (e_comp2_d, e_comp2_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "flowA",
    "startA",
    @runtime.InteractionContext::new(user_id=Some("alice")),
    activity_id=Some(aid_a),
  )
  assert_eq(
    e_comp2_d,
    @activity.ActivityStateError::InteractionNotAvailable(
      activity="flowA",
      activity_id=aid_a,
      interaction="startA",
    ),
  )
  assert_eq(e_comp2_m, e_comp2_d)
  assert_zero_side_effects(ctrl, 7, 7, aid_a, "{\"current\":null}", 7L)

  // =========================================================================
  // 5. Parallel branch completed-repeat & premature post-join rejection
  // =========================================================================
  let r_ps = manager.dispatch(
    ctrl,
    "parFlow",
    "pStart",
    @runtime.InteractionContext::new(user_id=Some("u1")),
  )
  let aid_p = match r_ps.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ => fail("expected activityId for parFlow")
  }
  // Complete pLeft -> repeat pLeft (unavailable) and premature pDone (unavailable)
  ignore(
    manager.dispatch(
      ctrl,
      "parFlow",
      "pLeft",
      @runtime.InteractionContext::new(user_id=Some("u1")),
      activity_id=Some(aid_p),
    ),
  )
  let (st_p2, _) = manager.get_state(ctrl, "parFlow", aid_p)
  let state_p2_json = st_p2.to_canonical_json_string()
  let (e_pl_d, e_pl_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "parFlow",
    "pLeft",
    @runtime.InteractionContext::new(user_id=Some("u1")),
    activity_id=Some(aid_p),
  )
  assert_eq(
    e_pl_d,
    @activity.ActivityStateError::InteractionNotAvailable(
      activity="parFlow",
      activity_id=aid_p,
      interaction="pLeft",
    ),
  )
  assert_eq(e_pl_m, e_pl_d)
  let (e_pd_d, e_pd_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "parFlow",
    "pDone",
    @runtime.InteractionContext::new(user_id=Some("u1")),
    activity_id=Some(aid_p),
  )
  assert_eq(
    e_pd_d,
    @activity.ActivityStateError::InteractionNotAvailable(
      activity="parFlow",
      activity_id=aid_p,
      interaction="pDone",
    ),
  )
  assert_eq(e_pd_m, e_pd_d)
  assert_zero_side_effects(ctrl, 9, 9, aid_p, state_p2_json, 2L)

  // =========================================================================
  // 6. DefinitionDrift matrix (persisted state vs compiled ActivityCall)
  // =========================================================================
  let drift_cases : Array[(String, String, String, String)] = [
    (
      "nonexistent node", "flowA", "anyA1", "{\"current\":{\"kind\":\"interaction\",\"node\":\"ghostNode\"}}",
    ),
    (
      "node type changed (group stored as interaction)", "flowA", "anyA1", "{\"current\":{\"kind\":\"interaction\",\"node\":\"anyGrp\"}}",
    ),
    (
      "node type changed (interaction stored as group)", "flowA", "anyA1", "{\"current\":{\"kind\":\"group\",\"node\":\"startA\",\"children\":[{\"current\":{\"kind\":\"interaction\",\"node\":\"anyA1\"}}]}}",
    ),
    (
      "sequence ownership changed (branch node at root)", "flowA", "anyA1", "{\"current\":{\"kind\":\"interaction\",\"node\":\"anyA1\"}}",
    ),
    (
      "Every group branch count drifted (1 vs 2)", "flowA", "ev1", "{\"current\":{\"kind\":\"group\",\"node\":\"everyGrp\",\"children\":[{\"current\":{\"kind\":\"interaction\",\"node\":\"ev1\"}}]}}",
    ),
    (
      "Race group branch count drifted (3 vs 2)", "flowA", "rc1", "{\"current\":{\"kind\":\"group\",\"node\":\"raceGrp\",\"children\":[{\"current\":{\"kind\":\"interaction\",\"node\":\"rc1\"}},{\"current\":{\"kind\":\"interaction\",\"node\":\"rc2\"}},{\"current\":{\"kind\":\"interaction\",\"node\":\"rc2\"}}]}}",
    ),
    (
      "Any group branch count drifted (0 children)", "flowA", "anyA1", "{\"current\":{\"kind\":\"group\",\"node\":\"anyGrp\",\"children\":[]}}",
    ),
    (
      "Parallel paired join_name drifted", "parFlow", "pRight", "{\"current\":{\"kind\":\"parallel\",\"split\":\"pSplit\",\"join\":\"wrongJoin\",\"branches\":[{\"current\":null},{\"current\":{\"kind\":\"interaction\",\"node\":\"pRight\"}}]}}",
    ),
    (
      "Parallel branch count drifted (1 vs 2)", "parFlow", "pRight", "{\"current\":{\"kind\":\"parallel\",\"split\":\"pSplit\",\"join\":\"pJoin\",\"branches\":[{\"current\":{\"kind\":\"interaction\",\"node\":\"pLeft\"}}]}}",
    ),
  ]

  let audits_before_drift = ctrl.find_records("AdmAudit").length()
  let events_before_drift = ctrl
    .find_records(@core.interaction_event_entity_name)
    .length()
  for dc in drift_cases {
    let (label, target_act, target_inter, drifted_json) = dc
    let target_aid = if target_act == "flowA" { aid_a } else { aid_p }
    sql_update_activity_state(driver, is_postgres, target_aid, drifted_json)
    let (ed, em) = expect_dispatch_state_error_both_entries(
      manager,
      ctrl,
      target_act,
      target_inter,
      @runtime.InteractionContext::new(
        user_id=Some("u1"),
        payload=Map([("role", @driver.SqlValue::Text("reviewer"))]),
      ),
      activity_id=Some(target_aid),
    )
    match (ed, em) {
      (
        @activity.ActivityStateError::DefinitionDrift(
          activity=a1,
          activity_id=i1,
          ..
        ),
        @activity.ActivityStateError::DefinitionDrift(
          activity=a2,
          activity_id=i2,
          ..
        ),
      ) if a1 == target_act &&
        a2 == target_act &&
        i1 == target_aid &&
        i2 == target_aid => ()
      _ =>
        fail(
          "expected DefinitionDrift for case '" +
          label +
          "', got direct=" +
          act_err_text(ed) +
          ", mgr=" +
          act_err_text(em),
        )
    }
    assert_eq(ctrl.find_records("AdmAudit").length(), audits_before_drift)
    assert_eq(
      ctrl.find_records(@core.interaction_event_entity_name).length(),
      events_before_drift,
    )
  }

  // =========================================================================
  // 7. CorruptedState matrix (missing fields, unknown kind, all-None active,
  //    Any/Race None child, duplicate Any branch, null state, invalid JSON, non-int version)
  // =========================================================================
  // Direct invalid JSON syntax check (platform-independent)
  let mut saw_bad_json = false
  ignore(
    @activity.ActivityStateData::parse_json_string(
      "{not-valid-json",
      activity="flowA",
      activity_id=aid_a,
    ) catch {
      @activity.ActivityStateError::CorruptedState(..) => {
        saw_bad_json = true
        { root: { current: None, }, }
      }
      _ => { root: { current: None, }, }
    },
  )
  assert_true(saw_bad_json)

  let corrupt_cases : Array[(String, String, String, String)] = [
    ("missing required 'current' field", "flowA", "anyA1", "{}"),
    ("non-object root state", "flowA", "anyA1", "[1,2,3]"),
    (
      "missing required 'kind' field", "flowA", "anyA1", "{\"current\":{\"node\":\"startA\"}}",
    ),
    (
      "unknown kind", "flowA", "anyA1", "{\"current\":{\"kind\":\"teleport\",\"node\":\"startA\"}}",
    ),
    (
      "interaction missing 'node' field", "flowA", "anyA1", "{\"current\":{\"kind\":\"interaction\"}}",
    ),
    (
      "group missing 'children' field", "flowA", "anyA1", "{\"current\":{\"kind\":\"group\",\"node\":\"anyGrp\"}}",
    ),
    (
      "parallel missing 'branches' field", "parFlow", "pRight", "{\"current\":{\"kind\":\"parallel\",\"split\":\"pSplit\",\"join\":\"pJoin\"}}",
    ),
    (
      "active Every group with all children None", "flowA", "ev1", "{\"current\":{\"kind\":\"group\",\"node\":\"everyGrp\",\"children\":[{\"current\":null},{\"current\":null}]}}",
    ),
    (
      "active Parallel block with all branches None", "parFlow", "pRight", "{\"current\":{\"kind\":\"parallel\",\"split\":\"pSplit\",\"join\":\"pJoin\",\"branches\":[{\"current\":null},{\"current\":null}]}}",
    ),
    (
      "active Any group containing None child", "flowA", "anyA1", "{\"current\":{\"kind\":\"group\",\"node\":\"anyGrp\",\"children\":[{\"current\":{\"kind\":\"interaction\",\"node\":\"anyA1\"}},{\"current\":null}]}}",
    ),
    (
      "active Any group containing duplicate branch", "flowA", "anyA1", "{\"current\":{\"kind\":\"group\",\"node\":\"anyGrp\",\"children\":[{\"current\":{\"kind\":\"interaction\",\"node\":\"anyA1\"}},{\"current\":{\"kind\":\"interaction\",\"node\":\"anyA2\"}}]}}",
    ),
    (
      "active Race group containing None child", "flowA", "rc1", "{\"current\":{\"kind\":\"group\",\"node\":\"raceGrp\",\"children\":[{\"current\":{\"kind\":\"interaction\",\"node\":\"rc1\"}},{\"current\":null}]}}",
    ),
  ]

  for cc in corrupt_cases {
    let (label, target_act, target_inter, bad_json) = cc
    let target_aid = if target_act == "flowA" { aid_a } else { aid_p }
    sql_update_activity_state(driver, is_postgres, target_aid, bad_json)
    let (ed, em) = expect_dispatch_state_error_both_entries(
      manager,
      ctrl,
      target_act,
      target_inter,
      @runtime.InteractionContext::new(
        user_id=Some("u1"),
        payload=Map([("role", @driver.SqlValue::Text("reviewer"))]),
      ),
      activity_id=Some(target_aid),
    )
    match (ed, em) {
      (
        @activity.ActivityStateError::CorruptedState(
          activity=a1,
          activity_id=i1,
          ..
        ),
        @activity.ActivityStateError::CorruptedState(
          activity=a2,
          activity_id=i2,
          ..
        ),
      ) if a1 == target_act &&
        a2 == target_act &&
        i1 == target_aid &&
        i2 == target_aid => ()
      _ =>
        fail(
          "expected CorruptedState for case '" +
          label +
          "', got direct=" +
          act_err_text(ed) +
          ", mgr=" +
          act_err_text(em),
        )
    }
    assert_eq(ctrl.find_records("AdmAudit").length(), audits_before_drift)
    assert_eq(
      ctrl.find_records(@core.interaction_event_entity_name).length(),
      events_before_drift,
    )
  }

  // NULL state column -> CorruptedState on both SQLite and PG
  sql_set_activity_state_null(driver, is_postgres, aid_a)
  let (e_null_d, e_null_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "flowA",
    "anyA1",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("role", @driver.SqlValue::Text("reviewer"))]),
    ),
    activity_id=Some(aid_a),
  )
  match (e_null_d, e_null_m) {
    (
      @activity.ActivityStateError::CorruptedState(activity="flowA", ..),
      @activity.ActivityStateError::CorruptedState(activity="flowA", ..),
    ) => ()
    _ => fail("expected CorruptedState for NULL state column")
  }

  // SQLite-only dynamic-typing corruption tests (invalid JSON string + non-integer stateVersion)
  if !is_postgres {
    ignore(
      driver.execute(
        "UPDATE \"_Activity_\" SET \"state\" = '{broken_json' WHERE \"id\" = ?1",
        [@driver.SqlValue::Text(aid_a)],
      ),
    )
    let (e_bj_d, e_bj_m) = expect_dispatch_state_error_both_entries(
      manager,
      ctrl,
      "flowA",
      "anyA1",
      @runtime.InteractionContext::new(
        user_id=Some("u1"),
        payload=Map([("role", @driver.SqlValue::Text("reviewer"))]),
      ),
      activity_id=Some(aid_a),
    )
    match (e_bj_d, e_bj_m) {
      (
        @activity.ActivityStateError::CorruptedState(activity="flowA", ..),
        @activity.ActivityStateError::CorruptedState(activity="flowA", ..),
      ) => ()
      _ => fail("expected CorruptedState for invalid JSON text in SQLite")
    }

    // Restore valid state JSON, then corrupt stateVersion to non-integer string and float
    sql_update_activity_state(driver, false, aid_a, state_json_v1)
    ignore(
      driver.execute(
        "UPDATE \"_Activity_\" SET \"stateVersion\" = 'not_an_int' WHERE \"id\" = ?1",
        [@driver.SqlValue::Text(aid_a)],
      ),
    )
    let (e_ver_d, e_ver_m) = expect_dispatch_state_error_both_entries(
      manager,
      ctrl,
      "flowA",
      "anyA1",
      @runtime.InteractionContext::new(
        user_id=Some("u1"),
        payload=Map([("role", @driver.SqlValue::Text("reviewer"))]),
      ),
      activity_id=Some(aid_a),
    )
    match (e_ver_d, e_ver_m) {
      (
        @activity.ActivityStateError::CorruptedState(activity="flowA", ..),
        @activity.ActivityStateError::CorruptedState(activity="flowA", ..),
      ) => ()
      _ => fail("expected CorruptedState for text stateVersion")
    }

    ignore(
      driver.execute(
        "UPDATE \"_Activity_\" SET \"stateVersion\" = 1.5 WHERE \"id\" = ?1",
        [@driver.SqlValue::Text(aid_a)],
      ),
    )
    let (e_verf_d, e_verf_m) = expect_dispatch_state_error_both_entries(
      manager,
      ctrl,
      "flowA",
      "anyA1",
      @runtime.InteractionContext::new(
        user_id=Some("u1"),
        payload=Map([("role", @driver.SqlValue::Text("reviewer"))]),
      ),
      activity_id=Some(aid_a),
    )
    match (e_verf_d, e_verf_m) {
      (
        @activity.ActivityStateError::CorruptedState(activity="flowA", ..),
        @activity.ActivityStateError::CorruptedState(activity="flowA", ..),
      ) => ()
      _ => fail("expected CorruptedState for float stateVersion")
    }
  }

  // =========================================================================
  // 8. NoMatchingGatewayBranch atomic rollback (step action writes rolled back!)
  // =========================================================================
  let audits_before_gw = ctrl.find_records("AdmAudit").length()
  let events_before_gw = ctrl
    .find_records(@core.interaction_event_entity_name)
    .length()
  let acts_before_gw = ctrl
    .find_records(@activity.activity_entity_name)
    .length()

  let (e_gw_d, e_gw_m) = expect_dispatch_state_error_both_entries(
    manager,
    ctrl,
    "strictGwFlow",
    "gStart",
    @runtime.InteractionContext::new(
      user_id=Some("u1"),
      payload=Map([("tier", @driver.SqlValue::Text("unknown_tier"))]),
    ),
  )
  match (e_gw_d, e_gw_m) {
    (
      @activity.ActivityStateError::NoMatchingGatewayBranch(
        activity="strictGwFlow",
        gateway="gSplit",
        ..
      ),
      @activity.ActivityStateError::NoMatchingGatewayBranch(
        activity="strictGwFlow",
        gateway="gSplit",
        ..
      ),
    ) => ()
    _ =>
      fail(
        "expected NoMatchingGatewayBranch, got direct=" +
        act_err_text(e_gw_d) +
        ", mgr=" +
        act_err_text(e_gw_m),
      )
  }
  // Confirm complete rollback: AdmAudit, _InteractionEvent_, and _Activity_ all unchanged
  assert_eq(ctrl.find_records("AdmAudit").length(), audits_before_gw)
  assert_eq(
    ctrl.find_records(@core.interaction_event_entity_name).length(),
    events_before_gw,
  )
  assert_eq(
    ctrl.find_records(@activity.activity_entity_name).length(),
    acts_before_gw,
  )

  // =========================================================================
  // 9. Cross-version ActivityManager upgrade DefinitionDrift check
  // =========================================================================
  // Create a live flowB instance paused at `bEnd`, then compile a drifted v2 of flowB
  // with the same uuid where `bEnd` was renamed to `bEndV2` -> must raise DefinitionDrift!
  let r_b = manager.dispatch(
    ctrl,
    "flowB",
    "bStart",
    @runtime.InteractionContext::new(user_id=Some("u_mig")),
  )
  let aid_b = match r_b.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ => fail("expected aid_b")
  }
  let flow_b_v2 = @activity.Activity::new(
    "flowB",
    uuid=Some("activity:flowB"),
    interactions=[mk_adm_inter("bStart"), mk_adm_inter("bEndV2")],
    transfers=[
      @activity.Transfer::new("t_b_v2", source="bStart", target="bEndV2"),
    ],
  )
  let mgr_v2 = @activity.ActivityManager::new([flow_b_v2])
  let schema_v2 = mgr_v2.build_schema(entities=[audit_entity])
  let ctrl_v2 = @runtime.Controller::new(schema_v2, driver)
  mgr_v2.bind_controller(ctrl_v2)

  let events_before_v2 = ctrl
    .find_records(@core.interaction_event_entity_name)
    .length()
  let (e_v2_d, e_v2_m) = expect_dispatch_state_error_both_entries(
    mgr_v2,
    ctrl_v2,
    "flowB",
    "bEndV2",
    @runtime.InteractionContext::new(user_id=Some("u_mig")),
    activity_id=Some(aid_b),
  )
  match (e_v2_d, e_v2_m) {
    (
      @activity.ActivityStateError::DefinitionDrift(
        activity="flowB",
        activity_id=i1,
        ..
      ),
      @activity.ActivityStateError::DefinitionDrift(
        activity="flowB",
        activity_id=i2,
        ..
      ),
    ) if i1 == aid_b && i2 == aid_b => ()
    _ =>
      fail(
        "expected DefinitionDrift after v2 workflow schema upgrade, got direct=" +
        act_err_text(e_v2_d) +
        ", mgr=" +
        act_err_text(e_v2_m),
      )
  }
  assert_eq(
    ctrl.find_records(@core.interaction_event_entity_name).length(),
    events_before_v2,
  )
}

///|
async test "[Q05-C2-Z2] admission rejection & atomic rollback full matrix on SQLite" {
  let db = @driver.SqliteDriver::open_memory()
  run_c2_z2_admission_matrix(db, false)
  @driver.DatabaseDriver::close(db)
}

///|
async test "[Q05-C2-Z2] admission rejection & atomic rollback full matrix on isolated PostgreSQL" {
  @driver.with_isolated_pg_db("act_c2_z2", max_connections=4, async fn(pg) {
    run_c2_z2_admission_matrix(pg, true)
  })
}
