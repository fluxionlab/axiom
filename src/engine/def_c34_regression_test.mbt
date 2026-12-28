///|
/// Structural regression tests for `DEF-C34-01` (M-03 / S3.1 final structural closure):
/// 1. `def_c34_01_a_multilayer_cascade_active_states`:
///    - Multi-layer cascade `paused -> pending -> reminded` (`inactive -> active1 -> active2`, `C34_PROBE_1C`)
///      arms `DelayFromSource`, `CalendarDayCutover`, and `DirectDueCol` timers and increments `_timer_gen`.
///    - Staying inside `active_states` (`active1 -> active2`, single- or multi-layer) without schedule col change
///      never bumps `_timer_gen` while armed and never resurrects while disarmed.
///    - Re-entry via inactive state (`active1 -> inactive -> active2`) re-arms and increments `_timer_gen`
///      from both armed and disarmed states.
///    - Leaving `active_states` disarms with exact monotonic `_timer_gen`; `fire_due_timer` exiting `active_states`
///      has zero redundant second `_timer_gen` bump; `inactive -> inactive` never bumps `_timer_gen`.
/// 2. `def_c34_01_b_all_four_derived_ivm_unchanged_and_changed`:
///    - Covers ALL 4 `DerivedDef` IVM categories (`Extremum` [`C34_PROBE_1B`], `GroupAggregate` [Mode C],
///      `Lookup` [direct & reverse], `SameRowScalar` [own-entity & post-IVM host]):
///      unchanged derived values (`OLD IS NOT DISTINCT FROM NEW`) NEVER bump `_timer_gen` when armed
///      and NEVER resurrect when disarmed; real value changes accurately arm/re-arm/disarm.
/// 3. `def_c34_01_c_mode_c_ifelse_noop_and_mode_d_self_assign_all_schedules`:
///    - Covers ALL 3 `TimerSchedule` modes (`DirectDueCol`, `DelayFromSource`, `CalendarDayCutover` with `timezone_col`)
///      across `Mode C` single-branch `IfElse` (`C34_PROBE_2A`), same-value `Set`, `AddDelta(0)`,
///      `Mode C` multi-branch `Branch`, and `Mode D` self-assignment fold write-back.
/// 4. `def_c34_01_d_mode_d_group_agg_and_lookup_nullify`:
///    - Covers Mode D `GroupAggregate` (`IvmCountSumDelta`) zero-delta vs real-delta and `KeyedProjection`
///      `Lookup` reverse-nullify (`Some -> NULL` disarms & bumps gen; `NULL -> NULL` zero bump).

///|
enum C34CascadeHost {
  Witness
}

///|
enum C34DerivedHost {
  Witness
}

///|
enum C34DerivedChild {
  Witness
}

///|
enum C34LookupTarget {
  Witness
}

///|
enum C34WriteHost {
  Witness
}

///|
enum C34ModeDHost {
  Witness
}

///|
enum C34ModeDChild {
  Witness
}

///|
enum C34KpSrc {
  Witness
}

///|
enum C34KpProj {
  Witness
}

///|
enum C34KpHost {
  Witness
}

///|
async fn c34_read_row(
  pg : @driver.PostgresDriver,
  table : String,
  id : String,
  cols : Array[String],
) -> Map[String, @driver.SqlValue] {
  let drv : &@driver.DatabaseDriver = pg
  let buf = StringBuilder()
  buf.write_string("SELECT ")
  for i = 0; i < cols.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(", ")
    }
    buf.write_string("\"\{cols[i]}\"")
  }
  buf.write_string(" FROM \"\{table}\" WHERE \"id\" = $1::text")
  let rows = drv.query(buf.to_string(), [@driver.SqlValue::Text(id)])
  let out : Map[String, @driver.SqlValue] = Map([])
  if rows.length() > 0 {
    for i = 0; i < cols.length(); i = i + 1 {
      out[cols[i]] = rows[0].get_at(i).unwrap_or(@driver.SqlValue::Null)
    }
  }
  out
}

///|
fn c34_i64(m : Map[String, @driver.SqlValue], k : String) -> Int64? {
  match m.get(k) {
    Some(@driver.SqlValue::Int(n)) => Some(n)
    Some(@driver.SqlValue::Text(s)) => {
      let mut acc = 0L
      let mut neg = false
      let mut started = false
      for ch in s {
        if !started && ch == '-' {
          neg = true
          started = true
        } else if ch >= '0' && ch <= '9' {
          started = true
          acc = acc * 10L + (ch.to_int() - '0'.to_int()).to_int64()
        } else if started {
          break
        }
      }
      if !started {
        None
      } else if neg {
        Some(-acc)
      } else {
        Some(acc)
      }
    }
    _ => None
  }
}

///|
fn c34_str(m : Map[String, @driver.SqlValue], k : String) -> String? {
  match m.get(k) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
}

///|
async test "def_c34_01_a_multilayer_cascade_active_states: inactive->active1->active2, active1->inactive->active2, active1->active2, exit & inactive->inactive" {
  @driver.with_isolated_pg_db("def_c34_01_a", max_connections=4, async fn(pg) {
    let (auth_h, ent_h, (h_st, h_src, h_due_d, h_due_c, h_due_dir, h_note)) = @ontology.define_entity(
      C34CascadeHost::Witness,
      "c34_casc_host",
      fn(m) {
        let st = m.state_col(
          "state",
          states=[
            "paused", "pending", "reminded", "escalated", "rearm_wait", "cancelled",
            "expired",
          ],
          initial_states=["paused", "pending"],
        )
        let src = m.registered_int("src_ts", nullable=true)
        let dd = m.registered_timestamp("due_delay", nullable=true)
        let dc = m.registered_timestamp("due_cal", nullable=true)
        let ddir = m.registered_timestamp("due_direct", nullable=true)
        let note = m.registered_string("note", nullable=true)
        (st, src, dd, dc, ddir, note)
      },
    )
    let _ = (h_due_d, h_due_c)

    let b_create = auth_h.export_birth(
      "create_casc",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_h, h_st, "paused"),
        @ontology.birth_set(auth_h, h_src, @ontology.Expr::Param("src_ts")),
        @ontology.birth_set(
          auth_h,
          h_due_dir,
          @ontology.Expr::Param("due_direct"),
        ),
      ]),
    )
    // Layer 0: paused -> pending (triggers r_auto_remind: pending -> reminded in Layer 1!)
    let t_activate = auth_h.export_transition(
      "activate",
      from_states=Some(["paused"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_h, h_st, "pending")]),
    )
    let t_auto_remind = auth_h.export_transition(
      "auto_remind",
      from_states=Some(["pending"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_h, h_st, "reminded"),
      ]),
    )
    // Intra-active transition: reminded -> escalated (stays inside active_states!)
    let t_escalate = auth_h.export_transition(
      "escalate",
      from_states=Some(["reminded"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_h, h_st, "escalated"),
      ]),
    )
    // Re-entry via inactive state: escalated -> rearm_wait (Layer 0) -> reminded (Layer 1)!
    let t_bounce_inactive = auth_h.export_transition(
      "bounce_inactive",
      from_states=Some(["escalated"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_h, h_st, "rearm_wait"),
      ]),
    )
    let t_reenter_active = auth_h.export_transition(
      "reenter_active",
      from_states=Some(["rearm_wait"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_h, h_st, "reminded"),
      ]),
    )
    // Fire target staying in active_states (updates note only)
    let t_fire_stay = auth_h.export_transition(
      "fire_stay",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_h, h_note, @ontology.Expr::LitString("fired")),
      ]),
    )
    // Fire target exiting active_states (reminded/escalated -> expired)
    let t_fire_exit = auth_h.export_transition(
      "fire_exit",
      body=@ontology.patch_stmt([@ontology.patch_state(auth_h, h_st, "expired")]),
    )
    // Explicit cancel (active or inactive -> cancelled)
    let t_cancel = auth_h.export_transition(
      "cancel",
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_h, h_st, "cancelled"),
      ]),
    )

    let active_sts = ["pending", "reminded", "escalated"]
    // 2026-06-01T10:00:00Z = 1780308000000L; next day 09:00 UTC = 1780390800000L
    let base_ts = 1780308000000L
    let expected_cal_due = 1780390800000L
    let expected_delay_due = base_ts + 5000L

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c34_a",
        entities=[auth_h.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "create",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("src_ts", @ontology.ColumnValueType::TimestampMs),
              s31_param(
                "due_direct",
                @ontology.ColumnValueType::TimestampMs,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_c",
                b_create,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "activate",
            params=[s31_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "act_act",
                t_activate,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "escalate",
            params=[s31_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "act_esc",
                t_escalate,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "bounce_reenter",
            params=[s31_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "act_bnc",
                t_bounce_inactive,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "cancel",
            params=[s31_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "act_cnl",
                t_cancel,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        cascade_rules=[
          @ontology.bind_transition_on_enter(
            "r_auto_remind",
            ent_h,
            cause_state="pending",
            t_auto_remind,
            match_spec=@ontology.MatchSpec::MatchSelf,
          ),
          @ontology.bind_transition_on_enter(
            "r_reenter_active",
            ent_h,
            cause_state="rearm_wait",
            t_reenter_active,
            match_spec=@ontology.MatchSpec::MatchSelf,
          ),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_delay",
            host=ent_h,
            due_at_col="due_delay",
            transition=t_fire_stay,
            active_states=active_sts,
            schedule=@ontology.TimerSchedule::DelayFromSource(
              source_ts_col="src_ts",
              delay_ms=5000L,
            ),
          ),
          @ontology.TimerDecl::on_transition(
            name="tm_cal",
            host=ent_h,
            due_at_col="due_cal",
            transition=t_fire_exit,
            active_states=active_sts,
            schedule=@ontology.TimerSchedule::CalendarDayCutover(
              source_ts_col="src_ts",
              fixed_timezone=Some("UTC"),
              timezone_col=None,
              day_offset=1L,
              cutover_minute=540L,
            ),
          ),
          @ontology.TimerDecl::on_transition(
            name="tm_direct",
            host=ent_h,
            due_at_col="due_direct",
            transition=t_fire_stay,
            active_states=active_sts,
            schedule=@ontology.TimerSchedule::DirectDueCol,
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)

    let cols = [
      "state", "due_delay", "_timer_gen_tm_delay", "due_cal", "_timer_gen_tm_cal",
      "due_direct", "_timer_gen_tm_direct",
    ]

    // 1. Create h1 in inactive state `paused`: all timers stay disarmed (gen == 0)
    let _ = eng.dispatch(
      "create",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h1")),
          ("src_ts", @driver.SqlValue::Int(base_ts)),
          ("due_direct", @driver.SqlValue::Null),
        ]),
        now_ms=1000L,
      ),
    )
    let r0 = c34_read_row(pg, "c34_casc_host", "h1", cols)
    assert_eq(c34_str(r0, "state"), Some("paused"))
    assert_eq(c34_i64(r0, "due_delay"), None)
    assert_eq(c34_i64(r0, "_timer_gen_tm_delay"), Some(0L))
    assert_eq(c34_i64(r0, "due_cal"), None)
    assert_eq(c34_i64(r0, "_timer_gen_tm_cal"), Some(0L))

    // 2. C34_PROBE_1C: Multi-layer cascade `paused -> pending -> reminded` MUST arm BOTH timers!
    let _ = eng.dispatch(
      "activate",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("h1"))]),
        now_ms=2000L,
      ),
    )
    let r1 = c34_read_row(pg, "c34_casc_host", "h1", cols)
    assert_eq(c34_str(r1, "state"), Some("reminded"))
    assert_eq(c34_i64(r1, "due_delay"), Some(expected_delay_due))
    assert_eq(c34_i64(r1, "_timer_gen_tm_delay"), Some(1L))
    assert_eq(c34_i64(r1, "due_cal"), Some(expected_cal_due))
    assert_eq(c34_i64(r1, "_timer_gen_tm_cal"), Some(1L))

    // 3. Intra-active transition `reminded -> escalated` while armed: ZERO `_timer_gen` bump!
    let _ = eng.dispatch(
      "escalate",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("h1"))]),
        now_ms=3000L,
      ),
    )
    let r2 = c34_read_row(pg, "c34_casc_host", "h1", cols)
    assert_eq(c34_str(r2, "state"), Some("escalated"))
    assert_eq(c34_i64(r2, "due_delay"), Some(expected_delay_due))
    assert_eq(c34_i64(r2, "_timer_gen_tm_delay"), Some(1L))
    assert_eq(c34_i64(r2, "due_cal"), Some(expected_cal_due))
    assert_eq(c34_i64(r2, "_timer_gen_tm_cal"), Some(1L))

    // 4. Re-entry via inactive state `escalated -> rearm_wait -> reminded` while armed: MUST re-arm & bump gen!
    let _ = eng.dispatch(
      "bounce_reenter",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("h1"))]),
        now_ms=4000L,
      ),
    )
    let r3 = c34_read_row(pg, "c34_casc_host", "h1", cols)
    assert_eq(c34_str(r3, "state"), Some("reminded"))
    assert_eq(c34_i64(r3, "due_delay"), Some(expected_delay_due))
    assert_eq(c34_i64(r3, "_timer_gen_tm_delay"), Some(2L))
    assert_eq(c34_i64(r3, "due_cal"), Some(expected_cal_due))
    assert_eq(c34_i64(r3, "_timer_gen_tm_cal"), Some(2L))

    // 5. Fire `tm_delay` (stays in `reminded`): disarms cleanly (`gen = 3`, `due_delay = None`)
    let f1 = eng.fire_due_timer(
      timer_name="tm_delay",
      host_id="h1",
      expected_gen=2L,
      now_ms=expected_delay_due + 100L,
    )
    assert_true(f1 is @engine.TimerFireOutcome::Fired(_))
    let r4 = c34_read_row(pg, "c34_casc_host", "h1", cols)
    assert_eq(c34_i64(r4, "due_delay"), None)
    assert_eq(c34_i64(r4, "_timer_gen_tm_delay"), Some(3L))
    assert_eq(c34_i64(r4, "_timer_gen_tm_cal"), Some(2L))

    // 6. Intra-active `reminded -> escalated` while `tm_delay` is DISARMED: ZERO resurrection!
    let _ = eng.dispatch(
      "escalate",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("h1"))]),
        now_ms=expected_delay_due + 200L,
      ),
    )
    let r5 = c34_read_row(pg, "c34_casc_host", "h1", cols)
    assert_eq(c34_str(r5, "state"), Some("escalated"))
    assert_eq(c34_i64(r5, "due_delay"), None)
    assert_eq(c34_i64(r5, "_timer_gen_tm_delay"), Some(3L))
    assert_eq(c34_i64(r5, "_timer_gen_tm_cal"), Some(2L))

    // 7. Re-entry via inactive `escalated -> rearm_wait -> reminded` while `tm_delay` is DISARMED:
    //    genuinely re-entered active_states -> MUST re-arm `tm_delay` (`gen = 4`) AND `tm_cal` (`gen = 3`)!
    let _ = eng.dispatch(
      "bounce_reenter",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("h1"))]),
        now_ms=expected_delay_due + 300L,
      ),
    )
    let r6 = c34_read_row(pg, "c34_casc_host", "h1", cols)
    assert_eq(c34_str(r6, "state"), Some("reminded"))
    assert_eq(c34_i64(r6, "due_delay"), Some(expected_delay_due))
    assert_eq(c34_i64(r6, "_timer_gen_tm_delay"), Some(4L))
    assert_eq(c34_i64(r6, "due_cal"), Some(expected_cal_due))
    assert_eq(c34_i64(r6, "_timer_gen_tm_cal"), Some(3L))

    // 8. Under strict 5-tuple order, earlier `tm_delay` fires first (`gen 4 -> 5`), then `tm_cal`
    //    whose target exits active_states (`reminded -> expired`) fires with EXACTLY ONE gen bump (`3 -> 4`)!
    let f1b = eng.fire_due_timer(
      timer_name="tm_delay",
      host_id="h1",
      expected_gen=4L,
      now_ms=expected_delay_due + 400L,
    )
    assert_true(f1b is @engine.TimerFireOutcome::Fired(_))
    let f2 = eng.fire_due_timer(
      timer_name="tm_cal",
      host_id="h1",
      expected_gen=3L,
      now_ms=expected_cal_due + 100L,
    )
    assert_true(f2 is @engine.TimerFireOutcome::Fired(_))
    let r7 = c34_read_row(pg, "c34_casc_host", "h1", cols)
    assert_eq(c34_str(r7, "state"), Some("expired"))
    assert_eq(c34_i64(r7, "due_cal"), None)
    assert_eq(c34_i64(r7, "_timer_gen_tm_cal"), Some(4L))
    assert_eq(c34_i64(r7, "due_delay"), None)
    assert_eq(c34_i64(r7, "_timer_gen_tm_delay"), Some(6L))

    // 9. Inactive -> inactive (`expired -> cancelled`) must NOT bump any `_timer_gen`!
    let _ = eng.dispatch(
      "cancel",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("h1"))]),
        now_ms=expected_cal_due + 200L,
      ),
    )
    let r8 = c34_read_row(pg, "c34_casc_host", "h1", cols)
    assert_eq(c34_str(r8, "state"), Some("cancelled"))
    assert_eq(c34_i64(r8, "_timer_gen_tm_cal"), Some(4L))
    assert_eq(c34_i64(r8, "_timer_gen_tm_delay"), Some(6L))
  })
}

///|
async test "def_c34_01_b_all_four_derived_ivm_unchanged_and_changed: Extremum, GroupAggregate, Lookup, and SameRowScalar preserve gen on no-op and arm/rearm on real change" {
  @driver.with_isolated_pg_db("def_c34_01_b", max_connections=4, async fn(pg) {
    // Target entity for `Lookup`
    let (auth_t, ent_t, (t_ts, t_note)) = @ontology.define_entity(
      C34LookupTarget::Witness,
      "c34_lk_target",
      fn(m) {
        let ts = m.registered_int("ref_ts", nullable=true)
        let note = m.registered_string("note", nullable=true)
        (ts, note)
      },
    )
    // Host entity carrying ALL 4 `DerivedDef` kinds as timer `source_ts_col`:
    // - `latest_ts`: Extremum::Latest from `c34_der_child` (`C34_PROBE_1B`)
    // - `sum_a_ts`: GroupAggregate::Sum (filtered kind == "a") alongside companion `child_cnt` (Count all)
    // - `lk_ts`: Lookup(tgt_id -> c34_lk_target.ref_ts)
    // - `own_scalar_ts`: SameRowScalar(base_a + base_b)
    // - `post_scalar_ts`: SameRowScalar(latest_ts + 500) [post-IVM host SameRowScalar!]
    let (
      auth_h,
      ent_h,
      (
        h_st,
        h_tgt,
        h_ba,
        h_bb,
        h_latest,
        h_sum_a,
        h_cnt,
        h_lk,
        h_own_sc,
        h_post_sc,
        h_due_ext,
        h_due_sum,
        h_due_lk,
        h_due_own,
        h_due_post,
      ),
    ) = @ontology.define_entity(C34DerivedHost::Witness, "c34_der_host", fn(m) {
      let st = m.state_col("state", states=["active", "done"], initial_states=[
        "active",
      ])
      let tgt = m.registered_ref(ent_t, "tgt_id", nullable=true)
      let ba = m.registered_int("base_a", nullable=true)
      let bb = m.registered_int("base_b", nullable=true)
      let latest = m.derived_int("latest_ts", nullable=true)
      let sum_a = m.derived_int("sum_a_ts", nullable=true)
      let cnt = m.derived_int("child_cnt")
      let lk = m.derived_int("lk_ts", nullable=true)
      let own_sc = m.derived_int("own_scalar_ts", nullable=true)
      let post_sc = m.derived_int("post_scalar_ts", nullable=true)
      let d_ext = m.registered_timestamp("due_ext", nullable=true)
      let d_sum = m.registered_timestamp("due_sum", nullable=true)
      let d_lk = m.registered_timestamp("due_lk", nullable=true)
      let d_own = m.registered_timestamp("due_own", nullable=true)
      let d_post = m.registered_timestamp("due_post", nullable=true)
      (
        st, tgt, ba, bb, latest, sum_a, cnt, lk, own_sc, post_sc, d_ext, d_sum, d_lk,
        d_own, d_post,
      )
    })
    let _ = (h_due_ext, h_due_sum, h_due_lk, h_due_own, h_due_post)
    let (auth_c, _ent_c, (c_hid, c_kind, c_ts)) = @ontology.define_entity(
      C34DerivedChild::Witness,
      "c34_der_child",
      fn(m) {
        let hid = m.fact_ref(ent_h, "host_id")
        let kind = m.fact_string("kind")
        let ts = m.fact_int("ev_ts")
        (hid, kind, ts)
      },
    )

    let h_spec = auth_h.build_spec(derived=[
      auth_h.define_derived(
        h_latest,
        @ontology.DerivedDef::Extremum(
          source_entity="c34_der_child",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("host_id"),
          ]),
          kind=@ontology.ExtremumKind::Latest,
          order_col="ev_ts",
          value_col="ev_ts",
          filter=None,
        ),
      ),
      auth_h.define_derived(
        h_sum_a,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="c34_der_child",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("host_id"),
          ]),
          agg=@ontology.AggOp::Sum(
            @ontology.Expr::TargetCol(entity="c34_der_child", col="ev_ts"),
          ),
          filter=Some(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="c34_der_child", col="kind"),
              @ontology.Expr::LitString("a"),
            ),
          ),
        ),
      ),
      auth_h.define_derived(
        h_cnt,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="c34_der_child",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("host_id"),
          ]),
          agg=@ontology.AggOp::Count,
          filter=None,
        ),
      ),
      auth_h.define_derived(
        h_lk,
        @ontology.DerivedDef::Lookup(
          pointer_fk=@ontology.FkPair::new("tgt_id"),
          target_entity="c34_lk_target",
          target_col="ref_ts",
        ),
      ),
      auth_h.define_derived(
        h_own_sc,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::TargetCol(entity="c34_der_host", col="base_a"),
            @ontology.Expr::TargetCol(entity="c34_der_host", col="base_b"),
          ),
        ),
      ),
      auth_h.define_derived(
        h_post_sc,
        @ontology.DerivedDef::SameRowScalar(
          expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::TargetCol(entity="c34_der_host", col="latest_ts"),
            @ontology.Expr::LitInt(500L),
          ),
        ),
      ),
    ])

    let b_t = auth_t.export_birth(
      "born_t",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_t, t_ts, @ontology.Expr::Param("ref_ts")),
        @ontology.birth_set(auth_t, t_note, @ontology.Expr::LitString("init")),
      ]),
    )
    let u_t = auth_t.export_transition(
      "upd_t",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_t, t_ts, @ontology.Expr::Param("ref_ts")),
        @ontology.patch_set(auth_t, t_note, @ontology.Expr::Param("note")),
      ]),
    )
    let b_h = auth_h.export_birth(
      "born_h",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_h, h_st, "active"),
        @ontology.birth_set(auth_h, h_tgt, @ontology.Expr::Param("tgt_id")),
        @ontology.birth_set(auth_h, h_ba, @ontology.Expr::Param("base_a")),
        @ontology.birth_set(auth_h, h_bb, @ontology.Expr::Param("base_b")),
      ]),
    )
    let u_h_ptr = auth_h.export_transition(
      "switch_ptr",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_h, h_tgt, @ontology.Expr::Param("tgt_id")),
      ]),
    )
    let u_h_bases = auth_h.export_transition(
      "set_bases",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_h, h_ba, @ontology.Expr::Param("base_a")),
        @ontology.patch_set(auth_h, h_bb, @ontology.Expr::Param("base_b")),
      ]),
    )
    let t_h_noop_fire = auth_h.export_transition(
      "noop_fire",
      body=@ontology.patch_stmt([]),
    )
    let b_c = auth_c.export_birth(
      "born_c",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c, c_hid, @ontology.Expr::Param("host_id")),
        @ontology.birth_set(auth_c, c_kind, @ontology.Expr::Param("kind")),
        @ontology.birth_set(auth_c, c_ts, @ontology.Expr::Param("ev_ts")),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c34_b",
        entities=[auth_t.build_spec(), h_spec, auth_c.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_t",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param(
                "ref_ts",
                @ontology.ColumnValueType::Int64,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_ct",
                b_t,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "upd_t",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param(
                "ref_ts",
                @ontology.ColumnValueType::Int64,
                required=false,
              ),
              s31_param("note", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "act_ut",
                u_t,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_h",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param(
                "tgt_id",
                @ontology.ColumnValueType::Text,
                required=false,
              ),
              s31_param(
                "base_a",
                @ontology.ColumnValueType::Int64,
                required=false,
              ),
              s31_param(
                "base_b",
                @ontology.ColumnValueType::Int64,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_ch",
                b_h,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "switch_ptr",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param(
                "tgt_id",
                @ontology.ColumnValueType::Text,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_action(
                "act_sp",
                u_h_ptr,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "set_bases",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param(
                "base_a",
                @ontology.ColumnValueType::Int64,
                required=false,
              ),
              s31_param(
                "base_b",
                @ontology.ColumnValueType::Int64,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_action(
                "act_sb",
                u_h_bases,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_child",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("host_id", @ontology.ColumnValueType::Text),
              s31_param("kind", @ontology.ColumnValueType::Text),
              s31_param("ev_ts", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_ac",
                b_c,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_ext",
            host=ent_h,
            due_at_col="due_ext",
            transition=t_h_noop_fire,
            active_states=["active"],
            schedule=@ontology.TimerSchedule::DelayFromSource(
              source_ts_col="latest_ts",
              delay_ms=2000L,
            ),
          ),
          @ontology.TimerDecl::on_transition(
            name="tm_sum",
            host=ent_h,
            due_at_col="due_sum",
            transition=t_h_noop_fire,
            active_states=["active"],
            schedule=@ontology.TimerSchedule::DelayFromSource(
              source_ts_col="sum_a_ts",
              delay_ms=1000L,
            ),
          ),
          @ontology.TimerDecl::on_transition(
            name="tm_lk",
            host=ent_h,
            due_at_col="due_lk",
            transition=t_h_noop_fire,
            active_states=["active"],
            schedule=@ontology.TimerSchedule::DelayFromSource(
              source_ts_col="lk_ts",
              delay_ms=1000L,
            ),
          ),
          @ontology.TimerDecl::on_transition(
            name="tm_own",
            host=ent_h,
            due_at_col="due_own",
            transition=t_h_noop_fire,
            active_states=["active"],
            schedule=@ontology.TimerSchedule::DelayFromSource(
              source_ts_col="own_scalar_ts",
              delay_ms=1000L,
            ),
          ),
          @ontology.TimerDecl::on_transition(
            name="tm_post",
            host=ent_h,
            due_at_col="due_post",
            transition=t_h_noop_fire,
            active_states=["active"],
            schedule=@ontology.TimerSchedule::DelayFromSource(
              source_ts_col="post_scalar_ts",
              delay_ms=1000L,
            ),
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)

    let cols = [
      "latest_ts", "due_ext", "_timer_gen_tm_ext", "sum_a_ts", "child_cnt", "due_sum",
      "_timer_gen_tm_sum", "lk_ts", "due_lk", "_timer_gen_tm_lk", "own_scalar_ts",
      "due_own", "_timer_gen_tm_own", "post_scalar_ts", "due_post", "_timer_gen_tm_post",
    ]

    // Seed Lookup targets: t1(40000), t2(40000 same!), t3(80000)
    for pair in [("t1", 40000L), ("t2", 40000L), ("t3", 80000L)] {
      let _ = eng.dispatch(
        "create_t",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(pair.0)),
            ("ref_ts", @driver.SqlValue::Int(pair.1)),
          ]),
          now_ms=100L,
        ),
      )
    }

    // Create host h1 pointing to t1, base_a=10000, base_b=20000 -> own_scalar=30000, lk_ts=40000, sum_a=0
    let _ = eng.dispatch(
      "create_h",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h1")),
          ("tgt_id", @driver.SqlValue::Text("t1")),
          ("base_a", @driver.SqlValue::Int(10000L)),
          ("base_b", @driver.SqlValue::Int(20000L)),
        ]),
        now_ms=200L,
      ),
    )
    let r0 = c34_read_row(pg, "c34_der_host", "h1", cols)
    assert_eq(c34_i64(r0, "due_lk"), Some(41000L))
    assert_eq(c34_i64(r0, "_timer_gen_tm_lk"), Some(1L))
    assert_eq(c34_i64(r0, "due_own"), Some(31000L))
    assert_eq(c34_i64(r0, "_timer_gen_tm_own"), Some(1L))
    assert_eq(c34_i64(r0, "due_sum"), Some(1000L))
    assert_eq(c34_i64(r0, "_timer_gen_tm_sum"), Some(1L))
    assert_eq(c34_i64(r0, "due_ext"), None)
    assert_eq(c34_i64(r0, "_timer_gen_tm_ext"), Some(0L))
    assert_eq(c34_i64(r0, "due_post"), None)
    assert_eq(c34_i64(r0, "_timer_gen_tm_post"), Some(0L))

    // --- B1 & B2 & B4(post): Extremum + GroupAggregate + post-IVM SameRowScalar ---
    // Child c1 (kind="a", ev_ts=50000): arms tm_ext (52000, gen=1), tm_post (51500, gen=1), re-arms tm_sum (51000, gen=2)
    let _ = eng.dispatch(
      "add_child",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c1")),
          ("host_id", @driver.SqlValue::Text("h1")),
          ("kind", @driver.SqlValue::Text("a")),
          ("ev_ts", @driver.SqlValue::Int(50000L)),
        ]),
        now_ms=300L,
      ),
    )
    let r1 = c34_read_row(pg, "c34_der_host", "h1", cols)
    assert_eq(c34_i64(r1, "due_ext"), Some(52000L))
    assert_eq(c34_i64(r1, "_timer_gen_tm_ext"), Some(1L))
    assert_eq(c34_i64(r1, "due_post"), Some(51500L))
    assert_eq(c34_i64(r1, "_timer_gen_tm_post"), Some(1L))
    assert_eq(c34_i64(r1, "due_sum"), Some(51000L))
    assert_eq(c34_i64(r1, "_timer_gen_tm_sum"), Some(2L))

    // Non-record-breaking AND filtered-out child c2 (kind="b", ev_ts=30000 < 50000):
    // `child_cnt` bumps 1->2 (host IS updated by ivm_u!), `IvmExtremumRefresh` runs, post `SameRowScalar` runs,
    // BUT `latest_ts`, `sum_a_ts`, `post_scalar_ts`, `lk_ts`, `own_scalar_ts` are ALL UNCHANGED!
    // ZERO `_timer_gen` increments allowed on ANY of the 5 timers!
    let _ = eng.dispatch(
      "add_child",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c2")),
          ("host_id", @driver.SqlValue::Text("h1")),
          ("kind", @driver.SqlValue::Text("b")),
          ("ev_ts", @driver.SqlValue::Int(30000L)),
        ]),
        now_ms=400L,
      ),
    )
    let r2 = c34_read_row(pg, "c34_der_host", "h1", cols)
    assert_eq(c34_i64(r2, "child_cnt"), Some(2L))
    assert_eq(c34_i64(r2, "_timer_gen_tm_ext"), Some(1L))
    assert_eq(c34_i64(r2, "_timer_gen_tm_post"), Some(1L))
    assert_eq(c34_i64(r2, "_timer_gen_tm_sum"), Some(2L))
    assert_eq(c34_i64(r2, "_timer_gen_tm_lk"), Some(1L))
    assert_eq(c34_i64(r2, "_timer_gen_tm_own"), Some(1L))

    // Zero-delta matching child c3 (kind="a", ev_ts=0): `sum_a_ts` stays 50000 -> ZERO bump!
    let _ = eng.dispatch(
      "add_child",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c3")),
          ("host_id", @driver.SqlValue::Text("h1")),
          ("kind", @driver.SqlValue::Text("a")),
          ("ev_ts", @driver.SqlValue::Int(0L)),
        ]),
        now_ms=450L,
      ),
    )
    let r2b = c34_read_row(pg, "c34_der_host", "h1", cols)
    assert_eq(c34_i64(r2b, "child_cnt"), Some(3L))
    assert_eq(c34_i64(r2b, "_timer_gen_tm_sum"), Some(2L))
    assert_eq(c34_i64(r2b, "_timer_gen_tm_ext"), Some(1L))
    assert_eq(c34_i64(r2b, "_timer_gen_tm_post"), Some(1L))

    // --- B3: Lookup direct (same-value target switch) & reverse (same-value target edit) ---
    let _ = eng.dispatch(
      "switch_ptr",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h1")),
          ("tgt_id", @driver.SqlValue::Text("t2")),
        ]),
        now_ms=500L,
      ),
    )
    let r3 = c34_read_row(pg, "c34_der_host", "h1", cols)
    assert_eq(c34_i64(r3, "lk_ts"), Some(40000L))
    assert_eq(c34_i64(r3, "_timer_gen_tm_lk"), Some(1L))

    let _ = eng.dispatch(
      "upd_t",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("t2")),
          ("ref_ts", @driver.SqlValue::Int(40000L)),
          ("note", @driver.SqlValue::Text("edited_same_ts")),
        ]),
        now_ms=600L,
      ),
    )
    let r4 = c34_read_row(pg, "c34_der_host", "h1", cols)
    assert_eq(c34_i64(r4, "_timer_gen_tm_lk"), Some(1L))

    // --- B4(own): SameRowScalar compensating edit (10000+20000 == 15000+15000 == 30000) ---
    let _ = eng.dispatch(
      "set_bases",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h1")),
          ("base_a", @driver.SqlValue::Int(15000L)),
          ("base_b", @driver.SqlValue::Int(15000L)),
        ]),
        now_ms=700L,
      ),
    )
    let r5 = c34_read_row(pg, "c34_der_host", "h1", cols)
    assert_eq(c34_i64(r5, "own_scalar_ts"), Some(30000L))
    assert_eq(c34_i64(r5, "_timer_gen_tm_own"), Some(1L))

    // --- Fire ALL 5 timers in strict 5-tuple due order (`tm_own@31000 < tm_lk@41000 < tm_sum@51000 < tm_post@51500 < tm_ext@52000`) ---
    assert_true(
      eng.fire_due_timer(
        timer_name="tm_own",
        host_id="h1",
        expected_gen=1L,
        now_ms=90000L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="tm_lk",
        host_id="h1",
        expected_gen=1L,
        now_ms=90000L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="tm_sum",
        host_id="h1",
        expected_gen=2L,
        now_ms=90000L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="tm_post",
        host_id="h1",
        expected_gen=1L,
        now_ms=90000L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="tm_ext",
        host_id="h1",
        expected_gen=1L,
        now_ms=90000L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )

    // Repeat ALL 4 no-op IVM operations while DISARMED: ZERO resurrection allowed!
    let _ = eng.dispatch(
      "add_child",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c4")),
          ("host_id", @driver.SqlValue::Text("h1")),
          ("kind", @driver.SqlValue::Text("b")),
          ("ev_ts", @driver.SqlValue::Int(20000L)),
        ]),
        now_ms=91000L,
      ),
    )
    let _ = eng.dispatch(
      "switch_ptr",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h1")),
          ("tgt_id", @driver.SqlValue::Text("t1")),
        ]),
        now_ms=91100L,
      ),
    )
    let _ = eng.dispatch(
      "upd_t",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("t1")),
          ("ref_ts", @driver.SqlValue::Int(40000L)),
          ("note", @driver.SqlValue::Text("still_40000")),
        ]),
        now_ms=91200L,
      ),
    )
    let _ = eng.dispatch(
      "set_bases",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h1")),
          ("base_a", @driver.SqlValue::Int(12000L)),
          ("base_b", @driver.SqlValue::Int(18000L)),
        ]),
        now_ms=91300L,
      ),
    )
    let r_dis = c34_read_row(pg, "c34_der_host", "h1", cols)
    assert_eq(c34_i64(r_dis, "due_ext"), None)
    assert_eq(c34_i64(r_dis, "_timer_gen_tm_ext"), Some(2L))
    assert_eq(c34_i64(r_dis, "due_post"), None)
    assert_eq(c34_i64(r_dis, "_timer_gen_tm_post"), Some(2L))
    assert_eq(c34_i64(r_dis, "due_sum"), None)
    assert_eq(c34_i64(r_dis, "_timer_gen_tm_sum"), Some(3L))
    assert_eq(c34_i64(r_dis, "due_lk"), None)
    assert_eq(c34_i64(r_dis, "_timer_gen_tm_lk"), Some(2L))
    assert_eq(c34_i64(r_dis, "due_own"), None)
    assert_eq(c34_i64(r_dis, "_timer_gen_tm_own"), Some(2L))

    // --- Now apply REAL changes across all 4 IVM kinds -> ALL 5 timers MUST re-arm! ---
    // Record-breaking matching child c5 (kind="a", ev_ts=60000) -> latest=60000, post=60500, sum_a=110000
    let _ = eng.dispatch(
      "add_child",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c5")),
          ("host_id", @driver.SqlValue::Text("h1")),
          ("kind", @driver.SqlValue::Text("a")),
          ("ev_ts", @driver.SqlValue::Int(60000L)),
        ]),
        now_ms=92000L,
      ),
    )
    // Reverse Lookup real change: t1.ref_ts 40000 -> 70000
    let _ = eng.dispatch(
      "upd_t",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("t1")),
          ("ref_ts", @driver.SqlValue::Int(70000L)),
          ("note", @driver.SqlValue::Text("bumped")),
        ]),
        now_ms=92100L,
      ),
    )
    // Direct Lookup real change: switch t1 -> t3 (80000)
    let _ = eng.dispatch(
      "switch_ptr",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h1")),
          ("tgt_id", @driver.SqlValue::Text("t3")),
        ]),
        now_ms=92200L,
      ),
    )
    // Own SameRowScalar real change: 12000+18000=30000 -> 20000+25000=45000
    let _ = eng.dispatch(
      "set_bases",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h1")),
          ("base_a", @driver.SqlValue::Int(20000L)),
          ("base_b", @driver.SqlValue::Int(25000L)),
        ]),
        now_ms=92300L,
      ),
    )
    let r_re = c34_read_row(pg, "c34_der_host", "h1", cols)
    assert_eq(c34_i64(r_re, "due_ext"), Some(62000L))
    assert_eq(c34_i64(r_re, "_timer_gen_tm_ext"), Some(3L))
    assert_eq(c34_i64(r_re, "due_post"), Some(61500L))
    assert_eq(c34_i64(r_re, "_timer_gen_tm_post"), Some(3L))
    assert_eq(c34_i64(r_re, "due_sum"), Some(111000L))
    assert_eq(c34_i64(r_re, "_timer_gen_tm_sum"), Some(4L))
    assert_eq(c34_i64(r_re, "due_lk"), Some(81000L))
    assert_eq(c34_i64(r_re, "_timer_gen_tm_lk"), Some(4L))
    assert_eq(c34_i64(r_re, "due_own"), Some(46000L))
    assert_eq(c34_i64(r_re, "_timer_gen_tm_own"), Some(3L))
  })
}

///|
async test "def_c34_01_c_mode_c_ifelse_noop_and_mode_d_self_assign_all_schedules: Mode C IfElse/AddDelta(0)/Branch and Mode D self-assign preserve gen across all 3 TimerSchedule modes" {
  @driver.with_isolated_pg_db("def_c34_01_c", max_connections=4, async fn(pg) {
    let (
      auth_h,
      ent_h,
      (h_st, h_src, h_tz, h_due_dir, h_due_del, h_due_cal, h_note),
    ) = @ontology.define_entity(C34WriteHost::Witness, "c34_write_host", fn(m) {
      let st = m.state_col("state", states=["active", "closed"], initial_states=[
        "active",
      ])
      let src = m.registered_int("src_ts", nullable=true)
      let tz = m.registered_string("tz", nullable=true)
      let d_dir = m.registered_timestamp("due_dir", nullable=true)
      let d_del = m.registered_timestamp("due_del", nullable=true)
      let d_cal = m.registered_timestamp("due_cal", nullable=true)
      let note = m.registered_string("note", nullable=true)
      (st, src, tz, d_dir, d_del, d_cal, note)
    })
    let _ = (h_due_del, h_due_cal)

    let b_create = auth_h.export_birth(
      "create_w",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_h, h_st, "active"),
        @ontology.birth_set(auth_h, h_src, @ontology.Expr::Param("src_ts")),
        @ontology.birth_set(auth_h, h_tz, @ontology.Expr::Param("tz")),
        @ontology.birth_set(auth_h, h_due_dir, @ontology.Expr::Param("due_dir")),
      ]),
    )

    // C34_PROBE_2A: Mode C single-branch `IfElse` touching ALL 3 schedule trigger cols (`src_ts`, `tz`, `due_dir`)
    let t_ifelse = auth_h.export_transition(
      "ifelse_upd",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_h,
          h_src,
          @ontology.Expr::IfElse(
            cond=@ontology.Expr::Param("bump_src"),
            then_expr=@ontology.Expr::Param("new_src"),
            else_expr=@ontology.Expr::TargetCol(
              entity="c34_write_host",
              col="src_ts",
            ),
          ),
        ),
        @ontology.patch_set(
          auth_h,
          h_tz,
          @ontology.Expr::IfElse(
            cond=@ontology.Expr::Param("bump_tz"),
            then_expr=@ontology.Expr::Param("new_tz"),
            else_expr=@ontology.Expr::TargetCol(
              entity="c34_write_host",
              col="tz",
            ),
          ),
        ),
        @ontology.patch_set(
          auth_h,
          h_due_dir,
          @ontology.Expr::IfElse(
            cond=@ontology.Expr::Param("bump_dir"),
            then_expr=@ontology.Expr::Param("new_dir"),
            else_expr=@ontology.Expr::TargetCol(
              entity="c34_write_host",
              col="due_dir",
            ),
          ),
        ),
        @ontology.patch_set(auth_h, h_note, @ontology.Expr::Param("note")),
      ]),
    )

    // Mode C `AddDelta(0)` on `src_ts`
    let t_add_delta = auth_h.export_transition(
      "add_delta_src",
      body=@ontology.patch_stmt([
        @ontology.patch_add(auth_h, h_src, @ontology.Expr::Param("delta")),
      ]),
    )

    // Mode C multi-branch `Branch` across ALL 3 schedules
    let t_branch = auth_h.export_transition(
      "branch_upd",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::TargetCol(entity="c34_write_host", col="id"),
          @ontology.Expr::Param("target_id"),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth_h, h_src, @ontology.Expr::Param("new_src")),
          @ontology.patch_set(auth_h, h_tz, @ontology.Expr::Param("new_tz")),
          @ontology.patch_set(
            auth_h,
            h_due_dir,
            @ontology.Expr::Param("new_dir"),
          ),
        ]),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_h,
            h_note,
            @ontology.Expr::LitString("untouched_branch"),
          ),
        ]),
      ),
    )

    // Mode D forced via `TransitionStmt::Refuse` on un-taken branch -> tests Mode D `u.1` self-assignment!
    let t_mode_d_self = auth_h.export_transition(
      "mode_d_self",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Param("fail_flag"),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="NEVER",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth_h, h_src, @ontology.Expr::Param("new_src")),
          @ontology.patch_set(auth_h, h_tz, @ontology.Expr::Param("new_tz")),
          @ontology.patch_set(
            auth_h,
            h_due_dir,
            @ontology.Expr::Param("new_dir"),
          ),
          @ontology.patch_set(auth_h, h_note, @ontology.Expr::Param("note")),
        ]),
      ),
    )

    let t_fire_noop = auth_h.export_transition(
      "fire_noop",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_h, h_note, @ontology.Expr::LitString("fired")),
      ]),
    )

    let base_ts = 1780308000000L // 2026-06-01T10:00:00Z
    let base_dir = base_ts + 3000L

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c34_c",
        entities=[auth_h.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "create",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("src_ts", @ontology.ColumnValueType::TimestampMs),
              s31_param("tz", @ontology.ColumnValueType::Text),
              s31_param("due_dir", @ontology.ColumnValueType::TimestampMs),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_c",
                b_create,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "ifelse_upd",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("bump_src", @ontology.ColumnValueType::Bool),
              s31_param("new_src", @ontology.ColumnValueType::TimestampMs),
              s31_param("bump_tz", @ontology.ColumnValueType::Bool),
              s31_param("new_tz", @ontology.ColumnValueType::Text),
              s31_param("bump_dir", @ontology.ColumnValueType::Bool),
              s31_param("new_dir", @ontology.ColumnValueType::TimestampMs),
              s31_param("note", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "act_ie",
                t_ifelse,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "add_delta_src",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("delta", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_action(
                "act_ad",
                t_add_delta,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "branch_upd",
            params=[
              s31_param("target_id", @ontology.ColumnValueType::Text),
              s31_param("new_src", @ontology.ColumnValueType::TimestampMs),
              s31_param("new_tz", @ontology.ColumnValueType::Text),
              s31_param("new_dir", @ontology.ColumnValueType::TimestampMs),
            ],
            actions=[
              @ontology.bind_action(
                "act_br",
                t_branch,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="state",
                  scalar=@ontology.ScalarRef::ConstScalar("active"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mode_d_self",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("fail_flag", @ontology.ColumnValueType::Bool),
              s31_param("new_src", @ontology.ColumnValueType::TimestampMs),
              s31_param("new_tz", @ontology.ColumnValueType::Text),
              s31_param(
                "new_dir",
                @ontology.ColumnValueType::TimestampMs,
                required=false,
              ),
              s31_param("note", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "act_md",
                t_mode_d_self,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_dir",
            host=ent_h,
            due_at_col="due_dir",
            transition=t_fire_noop,
            active_states=["active"],
            schedule=@ontology.TimerSchedule::DirectDueCol,
          ),
          @ontology.TimerDecl::on_transition(
            name="tm_del",
            host=ent_h,
            due_at_col="due_del",
            transition=t_fire_noop,
            active_states=["active"],
            schedule=@ontology.TimerSchedule::DelayFromSource(
              source_ts_col="src_ts",
              delay_ms=5000L,
            ),
          ),
          @ontology.TimerDecl::on_transition(
            name="tm_cal",
            host=ent_h,
            due_at_col="due_cal",
            transition=t_fire_noop,
            active_states=["active"],
            schedule=@ontology.TimerSchedule::CalendarDayCutover(
              source_ts_col="src_ts",
              fixed_timezone=None,
              timezone_col=Some("tz"),
              day_offset=1L,
              cutover_minute=540L,
            ),
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)

    let cols = [
      "due_dir", "_timer_gen_tm_dir", "due_del", "_timer_gen_tm_del", "due_cal",
      "_timer_gen_tm_cal",
    ]

    for hid in ["w1", "w2"] {
      let _ = eng.dispatch(
        "create",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(hid)),
            ("src_ts", @driver.SqlValue::Int(base_ts)),
            ("tz", @driver.SqlValue::Text("UTC")),
            ("due_dir", @driver.SqlValue::Int(base_dir)),
          ]),
          now_ms=100L,
        ),
      )
    }

    // 1. C34_PROBE_2A: Mode C single-branch `IfElse` with ALL bump_* = false -> ZERO gen bump on ALL 3 timers!
    let _ = eng.dispatch(
      "ifelse_upd",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("w1")),
          ("bump_src", @driver.SqlValue::Bool(false)),
          ("new_src", @driver.SqlValue::Int(base_ts + 99999L)),
          ("bump_tz", @driver.SqlValue::Bool(false)),
          ("new_tz", @driver.SqlValue::Text("Asia/Tokyo")),
          ("bump_dir", @driver.SqlValue::Bool(false)),
          ("new_dir", @driver.SqlValue::Int(base_dir + 99999L)),
          ("note", @driver.SqlValue::Text("ifelse_noop")),
        ]),
        now_ms=200L,
      ),
    )
    let r1 = c34_read_row(pg, "c34_write_host", "w1", cols)
    assert_eq(c34_i64(r1, "_timer_gen_tm_dir"), Some(1L))
    assert_eq(c34_i64(r1, "_timer_gen_tm_del"), Some(1L))
    assert_eq(c34_i64(r1, "_timer_gen_tm_cal"), Some(1L))

    // 2. Mode C `AddDelta(0)` on `src_ts` -> ZERO gen bump!
    let _ = eng.dispatch(
      "add_delta_src",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("w1")),
          ("delta", @driver.SqlValue::Int(0L)),
        ]),
        now_ms=250L,
      ),
    )
    let r2 = c34_read_row(pg, "c34_write_host", "w1", cols)
    assert_eq(c34_i64(r2, "_timer_gen_tm_del"), Some(1L))
    assert_eq(c34_i64(r2, "_timer_gen_tm_cal"), Some(1L))

    // 3. Mode D self-assignment (same values for src_ts, tz, due_dir) -> ZERO gen bump!
    let _ = eng.dispatch(
      "mode_d_self",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("w1")),
          ("fail_flag", @driver.SqlValue::Bool(false)),
          ("new_src", @driver.SqlValue::Int(base_ts)),
          ("new_tz", @driver.SqlValue::Text("UTC")),
          ("new_dir", @driver.SqlValue::Int(base_dir)),
          ("note", @driver.SqlValue::Text("mode_d_same")),
        ]),
        now_ms=300L,
      ),
    )
    let r3 = c34_read_row(pg, "c34_write_host", "w1", cols)
    assert_eq(c34_i64(r3, "_timer_gen_tm_dir"), Some(1L))
    assert_eq(c34_i64(r3, "_timer_gen_tm_del"), Some(1L))
    assert_eq(c34_i64(r3, "_timer_gen_tm_cal"), Some(1L))

    // 4. Mode C multi-branch `Branch`: bumps w2, leaves w1 on else_branch -> w2 bumps to gen=2, w1 STAYS gen=1!
    let _ = eng.dispatch(
      "branch_upd",
      input=@engine.DispatchInput::new(
        params=Map([
          ("target_id", @driver.SqlValue::Text("w2")),
          ("new_src", @driver.SqlValue::Int(base_ts + 10000L)),
          ("new_tz", @driver.SqlValue::Text("Asia/Tokyo")),
          ("new_dir", @driver.SqlValue::Int(base_dir + 10000L)),
        ]),
        now_ms=350L,
      ),
    )
    let r4_w1 = c34_read_row(pg, "c34_write_host", "w1", cols)
    let r4_w2 = c34_read_row(pg, "c34_write_host", "w2", cols)
    assert_eq(c34_i64(r4_w1, "_timer_gen_tm_dir"), Some(1L))
    assert_eq(c34_i64(r4_w1, "_timer_gen_tm_del"), Some(1L))
    assert_eq(c34_i64(r4_w1, "_timer_gen_tm_cal"), Some(1L))
    assert_eq(c34_i64(r4_w2, "_timer_gen_tm_dir"), Some(2L))
    assert_eq(c34_i64(r4_w2, "_timer_gen_tm_del"), Some(2L))
    assert_eq(c34_i64(r4_w2, "_timer_gen_tm_cal"), Some(2L))

    // 5. Fire ALL 3 timers on w1 in strict 5-tuple due order (`tm_dir < tm_del < tm_cal`) using original expected_gen=1L -> ALL 3 succeed (`Fired`) and disarm (`gen=2`)!
    assert_true(
      eng.fire_due_timer(
        timer_name="tm_dir",
        host_id="w1",
        expected_gen=1L,
        now_ms=1780500000000L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="tm_del",
        host_id="w1",
        expected_gen=1L,
        now_ms=1780500000000L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="tm_cal",
        host_id="w1",
        expected_gen=1L,
        now_ms=1780500000000L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )

    // 6. Repeat Mode C `IfElse` no-op, `AddDelta(0)`, and Mode D self-assign while DISARMED -> ZERO resurrection!
    let _ = eng.dispatch(
      "ifelse_upd",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("w1")),
          ("bump_src", @driver.SqlValue::Bool(false)),
          ("new_src", @driver.SqlValue::Int(base_ts + 99999L)),
          ("bump_tz", @driver.SqlValue::Bool(false)),
          ("new_tz", @driver.SqlValue::Text("Asia/Tokyo")),
          ("bump_dir", @driver.SqlValue::Bool(false)),
          ("new_dir", @driver.SqlValue::Int(base_dir + 99999L)),
          ("note", @driver.SqlValue::Text("ifelse_noop_disarmed")),
        ]),
        now_ms=1780500001000L,
      ),
    )
    let _ = eng.dispatch(
      "add_delta_src",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("w1")),
          ("delta", @driver.SqlValue::Int(0L)),
        ]),
        now_ms=1780500002000L,
      ),
    )
    let _ = eng.dispatch(
      "mode_d_self",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("w1")),
          ("fail_flag", @driver.SqlValue::Bool(false)),
          ("new_src", @driver.SqlValue::Int(base_ts)),
          ("new_tz", @driver.SqlValue::Text("UTC")),
          ("new_dir", @driver.SqlValue::Null),
          ("note", @driver.SqlValue::Text("mode_d_same_disarmed")),
        ]),
        now_ms=1780500003000L,
      ),
    )
    let r6 = c34_read_row(pg, "c34_write_host", "w1", cols)
    assert_eq(c34_i64(r6, "due_dir"), None)
    assert_eq(c34_i64(r6, "_timer_gen_tm_dir"), Some(2L))
    assert_eq(c34_i64(r6, "due_del"), None)
    assert_eq(c34_i64(r6, "_timer_gen_tm_del"), Some(2L))
    assert_eq(c34_i64(r6, "due_cal"), None)
    assert_eq(c34_i64(r6, "_timer_gen_tm_cal"), Some(2L))

    // 7. Genuine `IfElse` tz change (`UTC -> Asia/Tokyo`) re-arms ONLY `tm_cal` (NOT `tm_del`, NOT `tm_dir`)!
    let _ = eng.dispatch(
      "ifelse_upd",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("w1")),
          ("bump_src", @driver.SqlValue::Bool(false)),
          ("new_src", @driver.SqlValue::Int(base_ts)),
          ("bump_tz", @driver.SqlValue::Bool(true)),
          ("new_tz", @driver.SqlValue::Text("Asia/Tokyo")),
          ("bump_dir", @driver.SqlValue::Bool(false)),
          ("new_dir", @driver.SqlValue::Int(base_dir)),
          ("note", @driver.SqlValue::Text("tz_changed")),
        ]),
        now_ms=1780500004000L,
      ),
    )
    let r7 = c34_read_row(pg, "c34_write_host", "w1", cols)
    assert_eq(c34_i64(r7, "due_dir"), None)
    assert_eq(c34_i64(r7, "_timer_gen_tm_dir"), Some(2L))
    assert_eq(c34_i64(r7, "due_del"), None)
    assert_eq(c34_i64(r7, "_timer_gen_tm_del"), Some(2L))
    // Asia/Tokyo (UTC+9): 2026-06-01T10:00:00Z = 2026-06-01 19:00 JST -> +1 day 09:00 JST = 2026-06-02T00:00:00Z = 1780358400000L
    assert_eq(c34_i64(r7, "due_cal"), Some(1780358400000L))
    assert_eq(c34_i64(r7, "_timer_gen_tm_cal"), Some(3L))
  })
}

///|
async test "def_c34_01_d_mode_d_group_agg_and_lookup_nullify: Mode D GroupAggregate & KeyedProjection Lookup reverse-nullify exact OLD IS DISTINCT FROM NEW" {
  @driver.with_isolated_pg_db("def_c34_01_d", max_connections=4, async fn(pg) {
    // Part 1: Mode D `GroupAggregate` (Sum + Count) forced Mode D via Refuse branch.
    let (auth_h, ent_h, (h_st, h_sum, h_cnt, h_due)) = @ontology.define_entity(
      C34ModeDHost::Witness,
      "c34_md_host",
      fn(m) {
        let st = m.state_col("state", states=["active", "done"], initial_states=[
          "active",
        ])
        let s = m.derived_int("sum_ts", nullable=true)
        let cnt = m.derived_int("cnt")
        let due = m.registered_timestamp("due_ms", nullable=true)
        (st, s, cnt, due)
      },
    )
    let (auth_c, _ent_c, (c_hid, c_val, c_tag)) = @ontology.define_entity(
      C34ModeDChild::Witness,
      "c34_md_child",
      fn(m) {
        let hid = m.fact_ref(ent_h, "host_id")
        let val = m.registered_int("val")
        let tag = m.registered_string("tag")
        (hid, val, tag)
      },
    )
    let h_spec = auth_h.build_spec(derived=[
      auth_h.define_derived(
        h_sum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="c34_md_child",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("host_id"),
          ]),
          agg=@ontology.AggOp::Sum(
            @ontology.Expr::TargetCol(entity="c34_md_child", col="val"),
          ),
          filter=Some(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="c34_md_child", col="tag"),
              @ontology.Expr::LitString("keep"),
            ),
          ),
        ),
      ),
      auth_h.define_derived(
        h_cnt,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="c34_md_child",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("host_id"),
          ]),
          agg=@ontology.AggOp::Count,
          filter=None,
        ),
      ),
    ])

    // Part 2: `KeyedProjection` + `Lookup` reverse-nullify (`Some -> NULL` disarms & bumps gen; `NULL -> NULL` no-op!)
    let (auth_ks, _ent_ks, (ks_st, ks_k, ks_ts)) = @ontology.define_entity(
      C34KpSrc::Witness,
      "c34_kp_src",
      fn(m) {
        let st = m.state_col("state", states=["open", "closed"], initial_states=[
          "open",
        ])
        let k = m.fact_string("k")
        let ts = m.registered_int("ts", nullable=true)
        (st, k, ts)
      },
    )
    let (auth_kp, _ent_kp, (kp_k, kp_ts)) = @ontology.define_entity(
      C34KpProj::Witness,
      "c34_kp_proj",
      fn(m) {
        let k = m.fact_string("k")
        let ts = m.derived_int("proj_ts", nullable=true)
        (k, ts)
      },
    )
    let kp_spec = auth_kp.build_spec(
      uniques=[
        @ontology.UniqueConstraint::UniqueCols(
          name="uq_c34_kp_k",
          cols=ReadOnlyArray::from_array(["k"]),
        ),
      ],
      derived=[
        auth_kp.define_derived(
          kp_ts,
          @ontology.DerivedDef::KeyedProjection(
            source_entity="c34_kp_src",
            key_cols=ReadOnlyArray::from_array(["k"]),
            value_expr=@ontology.Expr::TargetCol(entity="c34_kp_src", col="ts"),
            reducer=None,
            filter=Some(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="c34_kp_src", col="state"),
                @ontology.Expr::LitString("open"),
              ),
            ),
            extra_sources=ReadOnlyArray::from_array([]),
          ),
        ),
      ],
    )
    let (auth_kh, ent_kh, (kh_st, kh_k, kh_lk, kh_due)) = @ontology.define_entity(
      C34KpHost::Witness,
      "c34_kp_host",
      fn(m) {
        let st = m.state_col("state", states=["active", "done"], initial_states=[
          "active",
        ])
        let k = m.registered_string("k", nullable=true)
        let lk = m.derived_int("lk_proj_ts", nullable=true)
        let due = m.registered_timestamp("due_ms", nullable=true)
        (st, k, lk, due)
      },
    )
    let kh_spec = auth_kh.build_spec(derived=[
      auth_kh.define_derived(
        kh_lk,
        @ontology.DerivedDef::Lookup(
          pointer_fk=@ontology.FkPair::new("k", parent_ref_col="k"),
          target_entity="c34_kp_proj",
          target_col="proj_ts",
        ),
      ),
    ])
    let _ = (kp_k, h_due, kh_due)

    let b_h = auth_h.export_birth(
      "born_h",
      body=@ontology.patch_stmt([@ontology.birth_state(auth_h, h_st, "active")]),
    )
    let t_h_noop = auth_h.export_transition(
      "h_noop",
      body=@ontology.patch_stmt([]),
    )
    let b_c = auth_c.export_birth(
      "born_c",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Param("fail_flag"),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="NEVER",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.birth_set(auth_c, c_hid, @ontology.Expr::Param("host_id")),
          @ontology.birth_set(auth_c, c_val, @ontology.Expr::Param("val")),
          @ontology.birth_set(auth_c, c_tag, @ontology.Expr::Param("tag")),
        ]),
      ),
    )
    // Forced Mode D update on child (via Refuse branch): can write val=same or val=new!
    let u_c_md = auth_c.export_transition(
      "upd_c_md",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Param("fail_flag"),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="NEVER",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth_c, c_val, @ontology.Expr::Param("val")),
          @ontology.patch_set(auth_c, c_tag, @ontology.Expr::Param("tag")),
        ]),
      ),
    )
    let b_ks = auth_ks.export_birth(
      "born_ks",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_ks, ks_st, "open"),
        @ontology.birth_set(auth_ks, ks_k, @ontology.Expr::Param("k")),
        @ontology.birth_set(auth_ks, ks_ts, @ontology.Expr::Param("ts")),
      ]),
    )
    let t_ks_close = auth_ks.export_transition(
      "close_ks",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_ks, ks_st, "closed"),
      ]),
    )
    let b_kh = auth_kh.export_birth(
      "born_kh",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_kh, kh_st, "active"),
        @ontology.birth_set(auth_kh, kh_k, @ontology.Expr::Param("k")),
      ]),
    )
    let t_kh_noop = auth_kh.export_transition(
      "kh_noop",
      body=@ontology.patch_stmt([]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c34_d",
        entities=[
          h_spec,
          auth_c.build_spec(),
          auth_ks.build_spec(uniques=[
            @ontology.UniqueConstraint::UniqueCols(
              name="uq_c34_ks_k",
              cols=ReadOnlyArray::from_array(["k"]),
            ),
          ]),
          kp_spec,
          kh_spec,
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_h",
            params=[s31_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "act_ch",
                b_h,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_c",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("fail_flag", @ontology.ColumnValueType::Bool),
              s31_param("host_id", @ontology.ColumnValueType::Text),
              s31_param("val", @ontology.ColumnValueType::Int64),
              s31_param("tag", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_cc",
                b_c,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "upd_c_md",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("fail_flag", @ontology.ColumnValueType::Bool),
              s31_param("val", @ontology.ColumnValueType::Int64),
              s31_param("tag", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "act_uc",
                u_c_md,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_ks",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("k", @ontology.ColumnValueType::Text),
              s31_param("ts", @ontology.ColumnValueType::Int64, required=false),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_cks",
                b_ks,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "close_ks",
            params=[s31_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "act_clks",
                t_ks_close,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_kh",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("k", @ontology.ColumnValueType::Text, required=false),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_ckh",
                b_kh,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="tm_md_sum",
            host=ent_h,
            due_at_col="due_ms",
            transition=t_h_noop,
            active_states=["active"],
            schedule=@ontology.TimerSchedule::DelayFromSource(
              source_ts_col="sum_ts",
              delay_ms=1000L,
            ),
          ),
          @ontology.TimerDecl::on_transition(
            name="tm_kp_lk",
            host=ent_kh,
            due_at_col="due_ms",
            transition=t_kh_noop,
            active_states=["active"],
            schedule=@ontology.TimerSchedule::DelayFromSource(
              source_ts_col="lk_proj_ts",
              delay_ms=1000L,
            ),
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)

    // --- Part 1: Mode D GroupAggregate zero-delta vs real-delta ---
    let _ = eng.dispatch(
      "create_h",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("h1"))]),
        now_ms=100L,
      ),
    )
    let _ = eng.dispatch(
      "create_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c1")),
          ("fail_flag", @driver.SqlValue::Bool(false)),
          ("host_id", @driver.SqlValue::Text("h1")),
          ("val", @driver.SqlValue::Int(20000L)),
          ("tag", @driver.SqlValue::Text("keep")),
        ]),
        now_ms=200L,
      ),
    )
    let h_cols = ["sum_ts", "cnt", "due_ms", "_timer_gen_tm_md_sum"]
    let hr0 = c34_read_row(pg, "c34_md_host", "h1", h_cols)
    assert_eq(c34_i64(hr0, "due_ms"), Some(21000L))
    assert_eq(c34_i64(hr0, "_timer_gen_tm_md_sum"), Some(2L))

    // Mode D insert filtered-out child c2 (tag="skip", val=99999): `cnt` bumps 1->2 (so h1 IS touched
    // in Mode D IVM!), while `sum_ts` stays 20000 -> ZERO gen bump!
    let _ = eng.dispatch(
      "create_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c2")),
          ("fail_flag", @driver.SqlValue::Bool(false)),
          ("host_id", @driver.SqlValue::Text("h1")),
          ("val", @driver.SqlValue::Int(99999L)),
          ("tag", @driver.SqlValue::Text("skip")),
        ]),
        now_ms=250L,
      ),
    )
    let hr0b = c34_read_row(pg, "c34_md_host", "h1", h_cols)
    assert_eq(c34_i64(hr0b, "cnt"), Some(2L))
    assert_eq(c34_i64(hr0b, "sum_ts"), Some(20000L))
    assert_eq(c34_i64(hr0b, "_timer_gen_tm_md_sum"), Some(2L))

    // Mode D update child with SAME val=20000 -> sum_ts unchanged -> ZERO gen bump!
    let _ = eng.dispatch(
      "upd_c_md",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c1")),
          ("fail_flag", @driver.SqlValue::Bool(false)),
          ("val", @driver.SqlValue::Int(20000L)),
          ("tag", @driver.SqlValue::Text("keep")),
        ]),
        now_ms=300L,
      ),
    )
    let hr1 = c34_read_row(pg, "c34_md_host", "h1", h_cols)
    assert_eq(c34_i64(hr1, "_timer_gen_tm_md_sum"), Some(2L))

    // Fire timer -> disarms (gen=3), then Mode D filtered-out insert c3 -> ZERO resurrection!
    assert_true(
      eng.fire_due_timer(
        timer_name="tm_md_sum",
        host_id="h1",
        expected_gen=2L,
        now_ms=30000L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    let _ = eng.dispatch(
      "create_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c3")),
          ("fail_flag", @driver.SqlValue::Bool(false)),
          ("host_id", @driver.SqlValue::Text("h1")),
          ("val", @driver.SqlValue::Int(88888L)),
          ("tag", @driver.SqlValue::Text("skip")),
        ]),
        now_ms=30100L,
      ),
    )
    let hr2 = c34_read_row(pg, "c34_md_host", "h1", h_cols)
    assert_eq(c34_i64(hr2, "cnt"), Some(3L))
    assert_eq(c34_i64(hr2, "due_ms"), None)
    assert_eq(c34_i64(hr2, "_timer_gen_tm_md_sum"), Some(3L))

    // Mode D real change val: 20000 -> 35000 -> re-arms (due=36000, gen=4)!
    let _ = eng.dispatch(
      "upd_c_md",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c1")),
          ("fail_flag", @driver.SqlValue::Bool(false)),
          ("val", @driver.SqlValue::Int(35000L)),
          ("tag", @driver.SqlValue::Text("keep")),
        ]),
        now_ms=30200L,
      ),
    )
    let hr3 = c34_read_row(pg, "c34_md_host", "h1", h_cols)
    assert_eq(c34_i64(hr3, "due_ms"), Some(36000L))
    assert_eq(c34_i64(hr3, "_timer_gen_tm_md_sum"), Some(4L))

    // --- Part 2: KeyedProjection Lookup reverse-nullify (Some->NULL disarms; NULL->NULL no-op!) ---
    let kh_cols = ["lk_proj_ts", "due_ms", "_timer_gen_tm_kp_lk"]
    // Source s1(k="k1", ts=50000) & Source s2(k="k2", ts=NULL)
    let _ = eng.dispatch(
      "create_ks",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("s1")),
          ("k", @driver.SqlValue::Text("k1")),
          ("ts", @driver.SqlValue::Int(50000L)),
        ]),
        now_ms=100L,
      ),
    )
    let _ = eng.dispatch(
      "create_ks",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("s2")),
          ("k", @driver.SqlValue::Text("k2")),
          ("ts", @driver.SqlValue::Null),
        ]),
        now_ms=100L,
      ),
    )
    let _ = eng.dispatch(
      "create_kh",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("kh1")),
          ("k", @driver.SqlValue::Text("k1")),
        ]),
        now_ms=200L,
      ),
    )
    let _ = eng.dispatch(
      "create_kh",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("kh2")),
          ("k", @driver.SqlValue::Text("k2")),
        ]),
        now_ms=200L,
      ),
    )
    let kr1_0 = c34_read_row(pg, "c34_kp_host", "kh1", kh_cols)
    let kr2_0 = c34_read_row(pg, "c34_kp_host", "kh2", kh_cols)
    assert_eq(c34_i64(kr1_0, "due_ms"), Some(51000L))
    assert_eq(c34_i64(kr1_0, "_timer_gen_tm_kp_lk"), Some(1L))
    assert_eq(c34_i64(kr2_0, "due_ms"), None)
    assert_eq(c34_i64(kr2_0, "_timer_gen_tm_kp_lk"), Some(0L))

    // Close s1 -> KP row k1 deleted -> reverse-nullify sets kh1.lk_proj_ts: 50000 -> NULL -> disarms & bumps gen=2!
    let _ = eng.dispatch(
      "close_ks",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("s1"))]),
        now_ms=300L,
      ),
    )
    let kr1_1 = c34_read_row(pg, "c34_kp_host", "kh1", kh_cols)
    assert_eq(c34_i64(kr1_1, "lk_proj_ts"), None)
    assert_eq(c34_i64(kr1_1, "due_ms"), None)
    assert_eq(c34_i64(kr1_1, "_timer_gen_tm_kp_lk"), Some(2L))

    // Close s2 -> KP row k2 deleted -> reverse-nullify sets kh2.lk_proj_ts: NULL -> NULL -> ZERO gen bump (stays 0)!
    let _ = eng.dispatch(
      "close_ks",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("s2"))]),
        now_ms=400L,
      ),
    )
    let kr2_1 = c34_read_row(pg, "c34_kp_host", "kh2", kh_cols)
    assert_eq(c34_i64(kr2_1, "lk_proj_ts"), None)
    assert_eq(c34_i64(kr2_1, "due_ms"), None)
    assert_eq(c34_i64(kr2_1, "_timer_gen_tm_kp_lk"), Some(0L))
  })
}
