///|
fn mk_conc_inter(name : String) -> @core.Interaction {
  @core.Interaction::new(
    name~,
    action=@core.Action::new(name, kind=@core.ActionKind::Custom(name)),
  )
}

///|
/// Derived `ComputationHandle` counting `RaceClaim` rows per `RaceTracker`
/// so we verify losing concurrent transactions roll back downstream derived updates.
priv struct RaceClaimCountHandle {
  handle_id : String
}

///|
impl @runtime.ComputationHandle for RaceClaimCountHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for RaceClaimCountHandle with fn target(_self) {
  @runtime.ComputationTarget::Property(
    entity="RaceTracker",
    property="claim_count",
  )
}

///|
impl @runtime.ComputationHandle for RaceClaimCountHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for RaceClaimCountHandle with fn data_dep_sources(
  _self,
) {
  ["RaceClaim"]
}

///|
impl @runtime.ComputationHandle for RaceClaimCountHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for RaceClaimCountHandle with fn plan_incremental(
  _self,
  _event,
) {
  @runtime.IncrementalPlan::FullRecompute("recount race claims")
}

///|
impl @runtime.ComputationHandle for RaceClaimCountHandle with fn resolve_target_ids(
  _self,
  ctx,
  event,
) {
  let rec_opt = match event.record {
    Some(r) => Some(r)
    None => event.old_record
  }
  match rec_opt {
    Some(rec) =>
      match rec.get("activity_ref") {
        Some(@driver.SqlValue::Text(aid)) => {
          let trackers = ctx.find_records(
            "RaceTracker",
            match_exp=@storage.MatchExp::Eq(
              "activity_ref",
              @driver.SqlValue::Text(aid),
            ),
          )
          let out : Array[String] = []
          for t in trackers {
            match t.id() {
              Some(tid) => out.push(tid)
              None => ()
            }
          }
          out
        }
        _ => []
      }
    None => []
  }
}

///|
impl @runtime.ComputationHandle for RaceClaimCountHandle with fn compute_full(
  _self,
  ctx,
  host_id,
) {
  let tid = match host_id {
    Some(id) => id
    None => return @runtime.ComputationOutput::Value(@driver.SqlValue::Int(0L))
  }
  let tracker = match
    ctx.find_one(
      "RaceTracker",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
    ) {
    Some(t) => t
    None => return @runtime.ComputationOutput::Value(@driver.SqlValue::Int(0L))
  }
  let aid = match tracker.get("activity_ref") {
    Some(@driver.SqlValue::Text(a)) => a
    _ => return @runtime.ComputationOutput::Value(@driver.SqlValue::Int(0L))
  }
  let claims = ctx.find_records(
    "RaceClaim",
    match_exp=@storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid)),
  )
  @runtime.ComputationOutput::Value(
    @driver.SqlValue::Int(claims.length().to_int64()),
  )
}

///|
impl @runtime.ComputationHandle for RaceClaimCountHandle with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _host_id,
  _last_value,
) {
  @runtime.ComputationOutput::FullRecomputeFallback("full count")
}

///|
impl @runtime.ComputationHandle for RaceClaimCountHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
fn build_race_activities() -> (@activity.Activity, @activity.Activity) {
  // 1. Same-step race: start -> claim
  let same_step_act = @activity.Activity::new(
    "sameStepRace",
    interactions=[mk_conc_inter("start"), mk_conc_inter("claim")],
    transfers=[@activity.Transfer::new("t_sc", source="start", target="claim")],
  )
  // 2. Mutually exclusive Any branch race: start -> Any(approve, reject)
  let any_race_act = @activity.Activity::new(
    "anyBranchRace",
    interactions=[mk_conc_inter("start")],
    groups=[
      @activity.ActivityGroup::any("decision", [
        @activity.Activity::new("appBranch", interactions=[
          mk_conc_inter("approve"),
        ]),
        @activity.Activity::new("rejBranch", interactions=[
          mk_conc_inter("reject"),
        ]),
      ]),
    ],
    transfers=[
      @activity.Transfer::new("t_sd", source="start", target="decision"),
    ],
  )
  (same_step_act, any_race_act)
}

///|
fn build_race_controller(
  driver : &@driver.DatabaseDriver,
  barrier_arrived : Ref[Int32],
  action_attempts : Ref[Int32],
  conn_tag : String,
) -> (@activity.ActivityManager, @runtime.Controller) raise {
  let (same_step_act, any_race_act) = build_race_activities()
  let manager = @activity.ActivityManager::new([same_step_act, any_race_act])
  let tracker_e = @core.Entity::new("RaceTracker", properties=[
    @core.Property::string("activity_ref"),
    @core.Property::int(
      "claim_count",
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "race_claim_count",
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
  let claim_e = @core.Entity::new("RaceClaim", properties=[
    @core.Property::string("activity_ref"),
    @core.Property::string("actor"),
    @core.Property::string("branch"),
  ])
  let schema = manager.build_schema(entities=[tracker_e, claim_e])
  let ctrl = @runtime.Controller::new(schema, driver)
  ctrl.register_computation(RaceClaimCountHandle::{
    handle_id: "comp:race_claim_count:" + conn_tag,
  })

  // Start actions create the RaceTracker host record
  manager.register_step_action("sameStepRace", "start", async fn(
    wctx,
    _ictx,
    aid,
  ) {
    ignore(
      wctx.create_fact(
        "RaceTracker",
        Map([("activity_ref", @driver.SqlValue::Text(aid))]),
      ),
    )
  })
  manager.register_step_action("anyBranchRace", "start", async fn(
    wctx,
    _ictx,
    aid,
  ) {
    ignore(
      wctx.create_fact(
        "RaceTracker",
        Map([("activity_ref", @driver.SqlValue::Text(aid))]),
      ),
    )
  })

  // Competing step action factory: writes RaceClaim then synchronizes at the
  // two-connection barrier BEFORE ActivityManager executes atomic_compare_and_set.
  let register_competing = fn(act_name : String, step_name : String) -> Unit {
    manager.register_step_action(act_name, step_name, async fn(
      wctx,
      ictx,
      aid,
    ) {
      action_attempts.val = action_attempts.val + 1
      let actor = ictx.user_id.unwrap_or(conn_tag)
      ignore(
        wctx.create_fact(
          "RaceClaim",
          Map([
            ("activity_ref", @driver.SqlValue::Text(aid)),
            ("actor", @driver.SqlValue::Text(actor)),
            ("branch", @driver.SqlValue::Text(step_name)),
          ]),
        ),
      )
      // Synchronize both connections so both read stateVersion=1 and wrote RaceClaim
      // before either reaches atomic_compare_and_set on _Activity_.stateVersion.
      if barrier_arrived.val < 2 {
        barrier_arrived.val = barrier_arrived.val + 1
        let mut spins = 0
        while barrier_arrived.val < 2 && spins < 400 {
          @async.sleep(1)
          spins = spins + 1
        }
      }
    })
  }
  register_competing("sameStepRace", "claim")
  register_competing("anyBranchRace", "approve")
  register_competing("anyBranchRace", "reject")

  manager.bind_controller(ctrl)
  (manager, ctrl)
}

///|
async fn run_pg_two_conn_race_suite(
  suite_tag : String,
  isolation : @driver.IsolationLevel,
  max_retries : Int32,
) -> Unit {
  @driver.with_isolated_pg_db(suite_tag, max_connections=4, async fn(pg1) {
    let pg2 = @driver.PostgresDriver::open(pg1.url(), max_connections=4)
    errdefer @async.protect_from_cancel(async fn() -> Unit noraise {
      @driver.DatabaseDriver::close(pg2) catch {
        _ => ()
      }
    })

    let barrier_arrived : Ref[Int32] = Ref(0)
    let action_attempts : Ref[Int32] = Ref(0)

    let (mgr1, ctrl1) = build_race_controller(
      pg1, barrier_arrived, action_attempts, "conn1",
    )
    let (mgr2, ctrl2) = build_race_controller(
      pg2, barrier_arrived, action_attempts, "conn2",
    )
    ctrl1.setup()

    let dispatch_opts = @runtime.DispatchOptions::new(
      isolation~,
      max_retries~,
      retry_backoff_ms=[2, 5, 10, 20, 40],
    )

    // 6 rounds total: rounds 1..3 race same step (`claim`),
    // rounds 4..6 race mutually exclusive `Any` branches (`approve` vs `reject`).
    let total_rounds = 6
    for round = 1; round <= total_rounds; round = round + 1 {
      let is_same_step = round <= 3
      let act_name = if is_same_step { "sameStepRace" } else { "anyBranchRace" }
      let step_a = if is_same_step { "claim" } else { "approve" }
      let step_b = if is_same_step { "claim" } else { "reject" }

      // Create fresh activity instance on conn1 (stateVersion = 1)
      let start_res = mgr1.dispatch(
        ctrl1,
        act_name,
        "start",
        @runtime.InteractionContext::new(
          user_id=Some("starter_" + round.to_string()),
        ),
      )
      let aid = match start_res.after_dispatch_context.get("activityId") {
        Some(String(s)) => s
        _ => fail("expected activityId in round " + round.to_string())
      }

      barrier_arrived.val = 0
      action_attempts.val = 0

      let winners : Array[String] = []
      let loser_errors : Array[@activity.ActivityStateError] = []
      let unexpected_errors : Array[String] = []

      @async.with_timeout(15000, async fn() {
        @async.with_task_group(fn(group) {
          group.spawn_bg(async fn() {
            let res_opt : Ref[@runtime.DispatchResult?] = Ref(None)
            try {
              res_opt.val = Some(
                mgr1.dispatch(
                  ctrl1,
                  act_name,
                  step_a,
                  @runtime.InteractionContext::new(
                    user_id=Some("conn1_r" + round.to_string()),
                  ),
                  activity_id=Some(aid),
                  options=dispatch_opts,
                ),
              )
            } catch {
              err =>
                match @activity.classify_runtime_error(err) {
                  Some(se) => loser_errors.push(se)
                  None =>
                    unexpected_errors.push(
                      "conn1 unclassified: " + rt_err_text(err),
                    )
                }
            }
            match res_opt.val {
              Some(res) => {
                assert_eq(
                  res.after_dispatch_context.get("stateVersion"),
                  Some(Json::number(2.0)),
                )
                assert_eq(
                  res.after_dispatch_context.get("completed"),
                  Some(Json::boolean(true)),
                )
                winners.push("conn1:" + step_a)
              }
              None => ()
            }
          })
          group.spawn_bg(async fn() {
            let res_opt : Ref[@runtime.DispatchResult?] = Ref(None)
            try {
              res_opt.val = Some(
                mgr2.dispatch(
                  ctrl2,
                  act_name,
                  step_b,
                  @runtime.InteractionContext::new(
                    user_id=Some("conn2_r" + round.to_string()),
                  ),
                  activity_id=Some(aid),
                  options=dispatch_opts,
                ),
              )
            } catch {
              err =>
                match @activity.classify_runtime_error(err) {
                  Some(se) => loser_errors.push(se)
                  None =>
                    unexpected_errors.push(
                      "conn2 unclassified: " + rt_err_text(err),
                    )
                }
            }
            match res_opt.val {
              Some(res) => {
                assert_eq(
                  res.after_dispatch_context.get("stateVersion"),
                  Some(Json::number(2.0)),
                )
                assert_eq(
                  res.after_dispatch_context.get("completed"),
                  Some(Json::boolean(true)),
                )
                winners.push("conn2:" + step_b)
              }
              None => ()
            }
          })
        })
      })

      if !unexpected_errors.is_empty() {
        fail(
          "round " +
          round.to_string() +
          " unexpected errors: " +
          unexpected_errors.join("; "),
        )
      }
      // Prove genuine simultaneous overlap occurred in this round
      assert_eq(barrier_arrived.val, 2)
      // Strictly 1 winner and 1 typed loser
      assert_eq(winners.length(), 1)
      assert_eq(loser_errors.length(), 1)
      match loser_errors[0] {
        @activity.ActivityStateError::ConcurrentModification(
          activity=ea,
          activity_id=ei,
          ..
        ) if ea == act_name && ei == aid => ()
        @activity.ActivityStateError::InteractionNotAvailable(
          activity=ea,
          activity_id=ei,
          ..
        ) if ea == act_name && ei == aid => ()
        other =>
          fail(
            "round " +
            round.to_string() +
            " expected ConcurrentModification or InteractionNotAvailable, got: " +
            act_err_text(other),
          )
      }
      // Under READ COMMITTED with barrier, loser MUST hit ConcurrentModification via atomic_compare_and_set.
      // Under SERIALIZABLE with barrier & retry, PG raises 40001 on concurrent update, Controller rolls back
      // & retries, and loser converges cleanly to InteractionNotAvailable at admission.
      if isolation == @driver.IsolationLevel::ReadCommitted {
        match loser_errors[0] {
          @activity.ActivityStateError::ConcurrentModification(..) => ()
          other =>
            fail(
              "READ COMMITTED round " +
              round.to_string() +
              " expected ConcurrentModification from CAS, got: " +
              act_err_text(other),
            )
        }
      } else {
        match loser_errors[0] {
          @activity.ActivityStateError::InteractionNotAvailable(..) => ()
          other =>
            fail(
              "SERIALIZABLE round " +
              round.to_string() +
              " expected InteractionNotAvailable after 40001 retry convergence, got: " +
              act_err_text(other),
            )
        }
      }

      // Verify persisted state on BOTH independent connections, exact stateVersion (+1),
      // and FULL rollback of loser writes & derived counts
      let (final_st1, final_ver1) = mgr1.get_state(ctrl1, act_name, aid)
      let (final_st2, final_ver2) = mgr2.get_state(ctrl2, act_name, aid)
      assert_true(final_st1.is_completed())
      assert_eq(final_ver1, 2L)
      assert_eq(final_st2, final_st1)
      assert_eq(final_ver2, 2L)

      let claims = ctrl1.find_records(
        "RaceClaim",
        match_exp=@storage.MatchExp::Eq(
          "activity_ref",
          @driver.SqlValue::Text(aid),
        ),
      )
      assert_eq(claims.length(), 1)

      let evs = @activity.find_activity_events(ctrl1, aid)
      assert_eq(evs.length(), 2)
      let unbound = ctrl1.find_records(
        @core.interaction_event_entity_name,
        match_exp=@storage.MatchExp::IsNull("activity"),
      )
      assert_eq(unbound.length(), 0)

      let tracker = ctrl1
        .find_one(
          "RaceTracker",
          @storage.MatchExp::Eq("activity_ref", @driver.SqlValue::Text(aid)),
        )
        .unwrap()
      assert_eq(tracker.get("claim_count"), Some(@driver.SqlValue::Int(1L)))
    }

    assert_eq(pg1.active_tx_count(), 0)
    assert_eq(pg2.active_tx_count(), 0)
    @driver.DatabaseDriver::close(pg2)
  })
}

///|
async test "[Q05-C2-Z5] real PostgreSQL two-connection concurrent race under READ COMMITTED (6 rounds)" {
  run_pg_two_conn_race_suite(
    "act_c2_z5_rc",
    @driver.IsolationLevel::ReadCommitted,
    0,
  )
}

///|
async test "[Q05-C2-Z5] real PostgreSQL two-connection concurrent race under SERIALIZABLE with retry convergence (6 rounds)" {
  run_pg_two_conn_race_suite(
    "act_c2_z5_ser",
    @driver.IsolationLevel::Serializable,
    5,
  )
}
