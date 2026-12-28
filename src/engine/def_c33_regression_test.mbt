///|
/// Regression tests for `DEF-C33-01`, `DEF-C33-02`, and `DEF-C33-04` (M-03 / S3.1 rework):
/// - `DEF-C33-01`: `DelayFromSource` & `CalendarDayCutover` timers staying in `active_states`
///   or using default `active_states=[]` must NOT infinite-loop re-arm on `fire_due_timer`,
///   must NOT resurrect on subsequent unrelated updates or intra-active state transitions,
///   while explicit periodic `source_ts_col` advancement and `Derived` IVM source updates DO arm/re-arm.
/// - `DEF-C33-02`: Multi-branch `Mode C` flat updates taking an unrelated-column branch must NOT
///   spuriously increment `_timer_gen_<name>` across ALL 3 `TimerSchedule` modes.
/// - `DEF-C33-04`: `OutboxDecl.dedup_key_cols` must use strictly injective encoding separating
///   `("x|y", "z")` vs `("x", "y|z")` and `(NULL, "k")` vs `("<NULL>", "k")` while still deduplicating exact duplicates.

///|
enum C33TimerHost {
  Witness
}

///|
enum C33DerivedHost {
  Witness
}

///|
enum C33DerivedChild {
  Witness
}

///|
enum C33BranchHost {
  Witness
}

///|
enum C33DedupItem {
  Witness
}

///|
async test "def_c33_01: DelayFromSource & CalendarDayCutover staying in active_states (and empty active_states=[]) do not self-rearm or resurrect, while explicit periodic re-arm and Derived IVM source arm cleanly" {
  @driver.with_isolated_pg_db("def_c33_01", max_connections=4, async fn(pg) {
    // Part A: Host with 3 timers:
    //   1. `delay_all`: DelayFromSource, default active_states=[] (fires & sets reminded=true without changing src)
    //   2. `cal_stay`: CalendarDayCutover, active_states=["pending", "reminded"] (fires pending -> reminded, stays in active_states!)
    //   3. `periodic_t`: DelayFromSource, active_states=["pending", "reminded"] (fires & explicitly advances periodic_ts += 5000 -> MUST re-arm!)
    let (
      auth_h,
      ent_h,
      (
        h_st,
        h_reminded,
        h_note,
        h_src,
        h_per_src,
        h_due_delay,
        h_due_cal,
        h_due_per,
      ),
    ) = @ontology.define_entity(C33TimerHost::Witness, "c33_tm_stay", fn(m) {
      let st = m.state_col("state", states=["pending", "reminded", "closed"], initial_states=[
        "pending",
      ])
      let rem = m.registered_bool("reminded")
      let note = m.registered_string("note", nullable=true)
      let src = m.registered_timestamp("src_ts_ms", nullable=true)
      let psrc = m.registered_timestamp("per_ts_ms", nullable=true)
      let d1 = m.registered_timestamp("due_delay_ms", nullable=true)
      let d2 = m.registered_timestamp("due_cal_ms", nullable=true)
      let d3 = m.registered_timestamp("due_per_ms", nullable=true)
      (st, rem, note, src, psrc, d1, d2, d3)
    })
    let _ = (h_due_delay, h_due_cal, h_due_per)

    let b_create = auth_h.export_birth(
      "create_stay",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_h, h_st, "pending"),
        @ontology.birth_set(auth_h, h_reminded, @ontology.Expr::LitBool(false)),
        @ontology.birth_set(auth_h, h_src, @ontology.Expr::Param("src_ts_ms")),
        @ontology.birth_set(
          auth_h,
          h_per_src,
          @ontology.Expr::Param("per_ts_ms"),
        ),
      ]),
    )
    let t_mark_rem = auth_h.export_transition(
      "mark_rem",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_h, h_reminded, @ontology.Expr::LitBool(true)),
      ]),
    )
    let t_move_rem = auth_h.export_transition(
      "move_to_reminded",
      from_states=Some(["pending"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_h, h_st, "reminded"),
      ]),
    )
    let t_periodic = auth_h.export_transition(
      "tick_periodic",
      from_states=Some(["pending", "reminded"]),
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_h,
          h_per_src,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::TargetCol(entity="c33_tm_stay", col="per_ts_ms"),
            @ontology.Expr::LitInt(5000L),
          ),
        ),
      ]),
    )
    let t_edit_note = auth_h.export_transition(
      "edit_note",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_h, h_note, @ontology.Expr::Param("note")),
      ]),
    )
    let t_bump_src = auth_h.export_transition(
      "bump_src",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_h, h_src, @ontology.Expr::Param("src_ts_ms")),
      ]),
    )

    // Part B: Derived `source_ts_col` (Extremum `Latest` from child) -> IVM update arms timer from NULL!
    let (auth_dh, ent_dh, (dh_st, dh_latest_ts, dh_due)) = @ontology.define_entity(
      C33DerivedHost::Witness,
      "c33_der_host",
      fn(m) {
        let st = m.state_col("state", states=["active", "done"], initial_states=[
          "active",
        ])
        let lts = m.derived_int("latest_ts_ms", nullable=true)
        let due = m.registered_timestamp("der_due_ms", nullable=true)
        (st, lts, due)
      },
    )
    let (auth_dc, _ent_dc, (dc_hid, dc_ts)) = @ontology.define_entity(
      C33DerivedChild::Witness,
      "c33_der_child",
      fn(m) {
        let hid = m.fact_ref(ent_dh, "host_id")
        let ts = m.fact_int("ev_ts_ms")
        (hid, ts)
      },
    )
    let _ = dh_due
    let dh_spec = auth_dh.build_spec(derived=[
      auth_dh.define_derived(
        dh_latest_ts,
        @ontology.DerivedDef::Extremum(
          source_entity="c33_der_child",
          group_by_fks=ReadOnlyArray::from_array([
            @ontology.FkPair::new("host_id"),
          ]),
          kind=@ontology.ExtremumKind::Latest,
          order_col="ev_ts_ms",
          value_col="ev_ts_ms",
          filter=None,
        ),
      ),
    ])
    let b_dh = auth_dh.export_birth(
      "born_dh",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_dh, dh_st, "active"),
      ]),
    )
    let t_dh_done = auth_dh.export_transition(
      "finish_dh",
      from_states=Some(["active"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_dh, dh_st, "done")]),
    )
    let b_dc = auth_dc.export_birth(
      "born_dc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_dc, dc_hid, @ontology.Expr::Param("host_id")),
        @ontology.birth_set(auth_dc, dc_ts, @ontology.Expr::Param("ev_ts_ms")),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_def_c33_01",
        entities=[auth_h.build_spec(), dh_spec, auth_dc.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_stay",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("src_ts_ms", @ontology.ColumnValueType::TimestampMs),
              s31_param("per_ts_ms", @ontology.ColumnValueType::TimestampMs),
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
            "edit_note",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("note", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "act_n",
                t_edit_note,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "bump_src",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("src_ts_ms", @ontology.ColumnValueType::TimestampMs),
            ],
            actions=[
              @ontology.bind_action(
                "act_b",
                t_bump_src,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_dh",
            params=[s31_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_birth_action(
                "act_dh",
                b_dh,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_dc",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("host_id", @ontology.ColumnValueType::Text),
              s31_param("ev_ts_ms", @ontology.ColumnValueType::Int64),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_dc",
                b_dc,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        timers=[
          @ontology.TimerDecl::on_transition(
            name="delay_all",
            host=ent_h,
            due_at_col="due_delay_ms",
            transition=t_mark_rem,
            active_states=[],
            schedule=@ontology.TimerSchedule::DelayFromSource(
              source_ts_col="src_ts_ms",
              delay_ms=1000L,
            ),
          ),
          @ontology.TimerDecl::on_transition(
            name="cal_stay",
            host=ent_h,
            due_at_col="due_cal_ms",
            transition=t_move_rem,
            active_states=["pending", "reminded"],
            schedule=@ontology.TimerSchedule::CalendarDayCutover(
              source_ts_col="src_ts_ms",
              fixed_timezone=Some("UTC"),
              timezone_col=None,
              day_offset=1L,
              cutover_minute=0L,
            ),
          ),
          @ontology.TimerDecl::on_transition(
            name="periodic_t",
            host=ent_h,
            due_at_col="due_per_ms",
            transition=t_periodic,
            active_states=["pending", "reminded"],
            schedule=@ontology.TimerSchedule::DelayFromSource(
              source_ts_col="per_ts_ms",
              delay_ms=5000L,
            ),
          ),
          @ontology.TimerDecl::on_transition(
            name="der_timer",
            host=ent_dh,
            due_at_col="der_due_ms",
            transition=t_dh_done,
            active_states=["active"],
            schedule=@ontology.TimerSchedule::DelayFromSource(
              source_ts_col="latest_ts_ms",
              delay_ms=2000L,
            ),
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let day0 = @calendar.epoch_day_from_civil(2026, 7, 1).unwrap()
    let day1 = @calendar.epoch_day_from_civil(2026, 7, 2).unwrap()
    let src0 = day0 * 86400_000L + 10_000L
    let per0 = day1 * 86400_000L + 1_000L

    let _ = eng.dispatch(
      "create_stay",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("t1")),
          ("src_ts_ms", @driver.SqlValue::Int(src0)),
          ("per_ts_ms", @driver.SqlValue::Int(per0)),
        ]),
        now_ms=src0,
      ),
    )

    // 1. Fire `delay_all` (active_states=[]): must NOT self-rearm (`scan_due_timers == 0`, `due_delay_ms == None`)!
    let due_d1 = eng.scan_due_timers(
      timer_name="delay_all",
      now_ms=src0 + 1000L,
    )
    assert_eq(due_d1.length(), 1)
    match
      eng.fire_due_timer(
        timer_name="delay_all",
        host_id="t1",
        expected_gen=due_d1[0].timer_gen,
        now_ms=src0 + 1000L,
      ) {
      @engine.TimerFireOutcome::Fired(_) => ()
      _ => fail("expected delay_all to fire")
    }
    assert_eq(
      eng.scan_due_timers(timer_name="delay_all", now_ms=src0 + 50000L).length(),
      0,
    )
    let r_after_d1 = s31_find_row(eng.read_table("c33_tm_stay"), "t1")
    assert_eq(s31_row_str(r_after_d1, "reminded"), "true")
    assert_eq(s31_row_int_opt(r_after_d1, "due_delay_ms"), None)

    // 2. Unrelated update (`edit_note`) must NOT resurrect `delay_all`!
    let _ = eng.dispatch(
      "edit_note",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("t1")),
          ("note", @driver.SqlValue::Text("hello")),
        ]),
        now_ms=src0 + 2000L,
      ),
    )
    assert_eq(
      eng.scan_due_timers(timer_name="delay_all", now_ms=src0 + 50000L).length(),
      0,
    )
    assert_eq(
      s31_row_int_opt(
        s31_find_row(eng.read_table("c33_tm_stay"), "t1"),
        "due_delay_ms",
      ),
      None,
    )

    // 3. Fire `cal_stay` (`pending -> reminded`, STILL inside active_states=["pending","reminded"]!):
    //    must NOT self-rearm `cal_stay` AND must NOT resurrect `delay_all`!
    let due_cal = eng.scan_due_timers(
      timer_name="cal_stay",
      now_ms=day1 * 86400_000L,
    )
    assert_eq(due_cal.length(), 1)
    match
      eng.fire_due_timer(
        timer_name="cal_stay",
        host_id="t1",
        expected_gen=due_cal[0].timer_gen,
        now_ms=day1 * 86400_000L,
      ) {
      @engine.TimerFireOutcome::Fired(_) => ()
      _ => fail("expected cal_stay to fire")
    }
    assert_eq(
      eng
      .scan_due_timers(timer_name="cal_stay", now_ms=day1 * 86400_000L + 99999L)
      .length(),
      0,
    )
    assert_eq(
      eng
      .scan_due_timers(
        timer_name="delay_all",
        now_ms=day1 * 86400_000L + 99999L,
      )
      .length(),
      0,
    )

    // Unrelated update after `cal_stay` fired must NOT resurrect `cal_stay` either!
    let _ = eng.dispatch(
      "edit_note",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("t1")),
          ("note", @driver.SqlValue::Text("world")),
        ]),
        now_ms=day1 * 86400_000L + 100L,
      ),
    )
    assert_eq(
      eng
      .scan_due_timers(timer_name="cal_stay", now_ms=day1 * 86400_000L + 99999L)
      .length(),
      0,
    )

    // 4. Explicit `periodic_t` firing advances `per_ts_ms += 5000` -> MUST re-arm at `per0 + 10000` with bumped gen!
    let due_p1 = eng.scan_due_timers(
      timer_name="periodic_t",
      now_ms=per0 + 5000L,
    )
    assert_eq(due_p1.length(), 1)
    match
      eng.fire_due_timer(
        timer_name="periodic_t",
        host_id="t1",
        expected_gen=due_p1[0].timer_gen,
        now_ms=per0 + 5000L,
      ) {
      @engine.TimerFireOutcome::Fired(_) => ()
      _ => fail("expected periodic_t to fire")
    }
    let r_per = s31_find_row(eng.read_table("c33_tm_stay"), "t1")
    assert_eq(s31_row_int_opt(r_per, "due_per_ms"), Some(per0 + 10000L))
    assert_true(
      s31_row_int_opt(r_per, "_timer_gen_periodic_t").unwrap_or(0L) >
      due_p1[0].timer_gen,
    )

    // 5. Explicit `bump_src` on disarmed `delay_all` & `cal_stay` DOES re-arm them cleanly!
    let src2 = day1 * 86400_000L + 5000L
    let _ = eng.dispatch(
      "bump_src",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("t1")),
          ("src_ts_ms", @driver.SqlValue::Int(src2)),
        ]),
        now_ms=src2,
      ),
    )
    let r_rearmed = s31_find_row(eng.read_table("c33_tm_stay"), "t1")
    assert_eq(s31_row_int_opt(r_rearmed, "due_delay_ms"), Some(src2 + 1000L))
    assert_true(s31_row_int_opt(r_rearmed, "due_cal_ms") is Some(_))

    // 6. Derived `source_ts_col` (`Extremum`) updated by IVM child birth arms timer from NULL!
    let _ = eng.dispatch(
      "create_dh",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("dh1"))]),
        now_ms=1000L,
      ),
    )
    assert_eq(
      s31_row_int_opt(
        s31_find_row(eng.read_table("c33_der_host"), "dh1"),
        "der_due_ms",
      ),
      None,
    )
    let _ = eng.dispatch(
      "create_dc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("dc1")),
          ("host_id", @driver.SqlValue::Text("dh1")),
          ("ev_ts_ms", @driver.SqlValue::Int(50000L)),
        ]),
        now_ms=2000L,
      ),
    )
    let r_dh = s31_find_row(eng.read_table("c33_der_host"), "dh1")
    assert_eq(s31_row_int_opt(r_dh, "latest_ts_ms"), Some(50000L))
    assert_eq(s31_row_int_opt(r_dh, "der_due_ms"), Some(52000L))
    assert_eq(s31_row_int_opt(r_dh, "_timer_gen_der_timer"), Some(1L))
  })
}

///|
async test "def_c33_02: multi-branch update taking non-schedule branch must NOT spuriously bump _timer_gen on DirectDueCol, DelayFromSource, or CalendarDayCutover" {
  @driver.with_isolated_pg_db("def_c33_02", max_connections=4, async fn(pg) {
    // Put `DelayFromSource` + `CalendarDayCutover` on `c33_br_host` (NO `DirectDueCol` on this host,
    // so multi-branch Mode C does NOT accidentally fall back via DirectDueCol!)
    let (
      auth_b,
      ent_b,
      (b_st, b_mode, b_note, b_src, b_tz, b_due_del, b_due_cal),
    ) = @ontology.define_entity(C33BranchHost::Witness, "c33_br_host", fn(m) {
      let st = m.state_col("state", states=["active", "expired"], initial_states=[
        "active",
      ])
      let mode = m.registered_string("mode")
      let note = m.registered_string("note", nullable=true)
      let src = m.registered_timestamp("src_ts_ms", nullable=true)
      let tz = m.registered_string("tz", nullable=true)
      let d_del = m.registered_timestamp("due_del_ms", nullable=true)
      let d_cal = m.registered_timestamp("due_cal_ms", nullable=true)
      (st, mode, note, src, tz, d_del, d_cal)
    })

    let b_create = auth_b.export_birth(
      "create_bh",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_b, b_st, "active"),
        @ontology.birth_set(auth_b, b_mode, @ontology.Expr::Param("mode")),
        @ontology.birth_set(auth_b, b_src, @ontology.Expr::Param("src_ts_ms")),
        @ontology.birth_set(auth_b, b_tz, @ontology.Expr::Param("tz")),
      ]),
    )
    let _ = (b_due_del, b_due_cal)

    // Multi-branch transition: if mode == "resched" updates schedule cols; else ONLY updates `note`!
    let t_multi = auth_b.export_transition(
      "multi_upd",
      from_states=Some(["active"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::TargetCol(entity="c33_br_host", col="mode"),
          @ontology.Expr::LitString("resched"),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_b,
            b_src,
            @ontology.Expr::Param("new_src_ms"),
          ),
          @ontology.patch_set(auth_b, b_tz, @ontology.Expr::Param("new_tz")),
        ]),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth_b, b_note, @ontology.Expr::Param("note")),
        ]),
      ),
    )
    let t_exp = auth_b.export_transition(
      "exp_bh",
      from_states=Some(["active"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_b, b_st, "expired")]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_def_c33_02",
        entities=[auth_b.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_bh",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("mode", @ontology.ColumnValueType::Text),
              s31_param("src_ts_ms", @ontology.ColumnValueType::TimestampMs),
              s31_param("tz", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_cbh",
                b_create,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "multi_upd",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("new_src_ms", @ontology.ColumnValueType::TimestampMs),
              s31_param("new_tz", @ontology.ColumnValueType::Text),
              s31_param("note", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "act_mu",
                t_multi,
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
            name="bh_del",
            host=ent_b,
            due_at_col="due_del_ms",
            transition=t_exp,
            active_states=["active"],
            schedule=@ontology.TimerSchedule::DelayFromSource(
              source_ts_col="src_ts_ms",
              delay_ms=5000L,
            ),
          ),
          @ontology.TimerDecl::on_transition(
            name="bh_cal",
            host=ent_b,
            due_at_col="due_cal_ms",
            transition=t_exp,
            active_states=["active"],
            schedule=@ontology.TimerSchedule::CalendarDayCutover(
              source_ts_col="src_ts_ms",
              fixed_timezone=Some("UTC"),
              timezone_col=Some("tz"),
              day_offset=1L,
              cutover_minute=0L,
            ),
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let day0 = @calendar.epoch_day_from_civil(2026, 8, 1).unwrap()
    let ts0 = day0 * 86400_000L + 1000L

    // Row 1 (`mode = "note_only"`): hits else_branch (only touches `note`)
    let _ = eng.dispatch(
      "create_bh",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("b_note")),
          ("mode", @driver.SqlValue::Text("note_only")),
          ("src_ts_ms", @driver.SqlValue::Int(ts0)),
          ("tz", @driver.SqlValue::Text("UTC")),
        ]),
        now_ms=ts0,
      ),
    )
    // Row 2 (`mode = "resched"`): hits then_branch (updates schedule cols)
    let _ = eng.dispatch(
      "create_bh",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("b_resched")),
          ("mode", @driver.SqlValue::Text("resched")),
          ("src_ts_ms", @driver.SqlValue::Int(ts0)),
          ("tz", @driver.SqlValue::Text("UTC")),
        ]),
        now_ms=ts0,
      ),
    )

    // Execute `multi_upd` on `b_note` (takes else_branch): BOTH DelayFromSource & CalendarDayCutover gens MUST remain 1!
    let _ = eng.dispatch(
      "multi_upd",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("b_note")),
          ("new_src_ms", @driver.SqlValue::Int(ts0 + 99999L)),
          ("new_tz", @driver.SqlValue::Text("Asia/Tokyo")),
          ("note", @driver.SqlValue::Text("just_a_note")),
        ]),
        now_ms=ts0 + 500L,
      ),
    )
    let rn = s31_find_row(eng.read_table("c33_br_host"), "b_note")
    assert_eq(s31_row_str(rn, "note"), "just_a_note")
    assert_eq(s31_row_int_opt(rn, "_timer_gen_bh_del"), Some(1L))
    assert_eq(s31_row_int_opt(rn, "_timer_gen_bh_cal"), Some(1L))

    // In-flight worker holding original `expected_gen = 1` for `bh_del` MUST succeed (`Fired`)!
    match
      eng.fire_due_timer(
        timer_name="bh_del",
        host_id="b_note",
        expected_gen=1L,
        now_ms=ts0 + 5000L,
      ) {
      @engine.TimerFireOutcome::Fired(_) => ()
      _ => fail("DEF-C33-02: expected bh_del to fire with original gen=1")
    }

    // Execute `multi_upd` on `b_resched` (takes then_branch): BOTH timer gens MUST bump to 2!
    let _ = eng.dispatch(
      "multi_upd",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("b_resched")),
          ("new_src_ms", @driver.SqlValue::Int(ts0 + 20000L)),
          ("new_tz", @driver.SqlValue::Text("Asia/Tokyo")),
          ("note", @driver.SqlValue::Text("unused")),
        ]),
        now_ms=ts0 + 500L,
      ),
    )
    let rr = s31_find_row(eng.read_table("c33_br_host"), "b_resched")
    assert_eq(s31_row_int_opt(rr, "_timer_gen_bh_del"), Some(2L))
    assert_eq(s31_row_int_opt(rr, "_timer_gen_bh_cal"), Some(2L))
  })
}

///|
async test "def_c33_04: Outbox dedup_key_cols strictly injective across '|' delimiters and NULL vs '<NULL>' while deduplicating exact duplicates" {
  @driver.with_isolated_pg_db("def_c33_04", max_connections=4, async fn(pg) {
    let (auth_d, _ent_d, (d_a, d_b)) = @ontology.define_entity(
      C33DedupItem::Witness,
      "c33_dedup",
      fn(m) {
        let a = m.fact_string("a", nullable=true)
        let b = m.fact_string("b", nullable=true)
        (a, b)
      },
    )
    let b_item = auth_d.export_birth(
      "born_item",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_a, @ontology.Expr::Param("a")),
        @ontology.birth_set(auth_d, d_b, @ontology.Expr::Param("b")),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_def_c33_04",
        entities=[auth_d.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "add_item",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("a", @ontology.ColumnValueType::Text, required=false),
              s31_param("b", @ontology.ColumnValueType::Text, required=false),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_add",
                b_item,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        outboxes=[
          @ontology.OutboxDecl::new(
            name="ob_dedup_ab",
            topic="dedup.ab",
            source_entity="c33_dedup",
            trigger_on_born=true,
            payload_cols=[
              @ontology.project_field(d_a),
              @ontology.project_field(d_b),
            ],
            dedup_key_cols=["a", "b"],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)

    // 4 distinct tuples that previously collided under raw `|` + `<NULL>` concatenation:
    let tuples : Array[(String, @driver.SqlValue, @driver.SqlValue)] = [
      ("i1", @driver.SqlValue::Text("x|y"), @driver.SqlValue::Text("z")),
      ("i2", @driver.SqlValue::Text("x"), @driver.SqlValue::Text("y|z")),
      ("i3", @driver.SqlValue::Null, @driver.SqlValue::Text("k")),
      ("i4", @driver.SqlValue::Text("<NULL>"), @driver.SqlValue::Text("k")),
    ]
    for tup in tuples {
      let _ = eng.dispatch(
        "add_item",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(tup.0)),
            ("a", tup.1),
            ("b", tup.2),
          ]),
          now_ms=1000L,
        ),
      )
    }
    let rows4 = eng.read_outbox_rows(topic=Some("dedup.ab"))
    assert_eq(rows4.length(), 4)

    // True duplicate ("x|y", "z") on a different row id MUST be deduplicated -> stays 4!
    let _ = eng.dispatch(
      "add_item",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("i5_dup")),
          ("a", @driver.SqlValue::Text("x|y")),
          ("b", @driver.SqlValue::Text("z")),
        ]),
        now_ms=2000L,
      ),
    )
    let rows_after_dup = eng.read_outbox_rows(topic=Some("dedup.ab"))
    assert_eq(rows_after_dup.length(), 4)
  })
}
