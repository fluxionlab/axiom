///|
/// Phase 5 M-01 / S1.1 `R4-BLK-02` PostgreSQL 18.7 end-to-end dual-target (`native` + `js`)
/// regression tests for 3-`StateRole`-column entities (`order_state`, `review_state`, `kyc_state`):
/// - OutboxDecl on 1st, 2nd, 3rd `StateRole` columns + multi-`StateRole` `trigger_pred` rising edge
///   across Mode C direct, Mode C multi-layer cascade, and Mode D multi-column updates
/// - TimerDecl on 2nd (`review_state`, `DelayFromSource`) & 3rd (`kyc_state`, `DirectDueCol`) columns:
///   arming, staying inside active_states (no spurious `_timer_gen` bump), unrelated 1st-column edit
///   (no disarm/corruption), fence cancellation on exit, and due scan + fire
/// - ExternalProcessDecl on 2nd (`review_state`) & 3rd (`kyc_state`) columns:
///   arming, unrelated 1st-column edit isolation, normal settlement (`Succeeded`), and
///   `late_success_host_states` late-success compensation + idempotency

///|
priv enum P5B02PgOrder {
  Witness
}

///|
fn p5b02_pg_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
fn p5b02_pg_str(row : @driver.SqlRow, col : String) -> String {
  match row.get(col) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
}

///|
fn p5b02_pg_int_opt(row : @driver.SqlRow, col : String) -> Int64? {
  match row.get(col) {
    Some(@driver.SqlValue::Int(n)) => Some(n)
    _ => None
  }
}

///|
fn p5b02_pg_find(rows : Array[@driver.SqlRow], id : String) -> @driver.SqlRow {
  for r in rows {
    if p5b02_pg_str(r, "id") == id {
      return r
    }
  }
  abort("row '\{id}' not found")
}

///|
async test "phase5_r4_blk_02_pg: 3-StateRole entity Outbox, Timer, ExternalProcess, and multi-StateRole trigger_pred across Mode C and Mode D" {
  @driver.with_isolated_pg_db("p5_r4_blk_02", async fn(pg) {
    let (
      auth_o,
      ent_o,
      (
        c_ord,
        c_rev,
        c_kyc,
        c_note,
        c_rev_src_ts,
        _c_rev_due,
        c_kyc_due,
        c_late_flag,
      ),
    ) = @ontology.define_entity(P5B02PgOrder::Witness, "p5b02pg_ord", fn(m) {
      let ord = m.state_col(
        "order_state",
        states=["ord_draft", "ord_active", "ord_closed"],
        initial_states=["ord_draft"],
      )
      let rev = m.state_col(
        "review_state",
        states=[
          "rev_idle", "rev_pending", "rev_escalated", "rev_dispatched", "rev_timed_out",
          "rev_approved", "rev_rejected",
        ],
        initial_states=["rev_idle"],
      )
      let kyc = m.state_col(
        "kyc_state",
        states=[
          "kyc_idle", "kyc_waiting", "kyc_dispatched", "kyc_expired", "kyc_verified",
        ],
        initial_states=["kyc_idle"],
      )
      let note = m.registered_string("note")
      let rev_src_ts = m.registered_timestamp("rev_src_ts", nullable=true)
      let rev_due = m.registered_timestamp("rev_due_ms", nullable=true)
      let kyc_due = m.registered_timestamp("kyc_due_ms", nullable=true)
      let late_flag = m.registered_bool("late_comp_ran")
      (ord, rev, kyc, note, rev_src_ts, rev_due, kyc_due, late_flag)
    })
    let spec_o = auth_o.build_spec()

    // Birth sets all 3 StateRole columns -> automatically Mode D
    let b_ord = auth_o.export_birth(
      "b_ord",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_o, c_ord, "ord_draft"),
        @ontology.birth_state(auth_o, c_rev, "rev_idle"),
        @ontology.birth_state(auth_o, c_kyc, "kyc_idle"),
        @ontology.birth_set(auth_o, c_note, @ontology.Expr::Param("note")),
        @ontology.birth_set(auth_o, c_late_flag, @ontology.Expr::LitBool(false)),
      ]),
    )
    // Mode C direct transitions on 1st (`order_state`), 2nd (`review_state`), and 3rd (`kyc_state`)
    let t_ord_activate = auth_o.export_transition(
      "t_ord_activate",
      from_states=Some(["ord_draft"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_o, c_ord, "ord_active"),
      ]),
    )
    let t_ord_close = auth_o.export_transition(
      "t_ord_close",
      from_states=Some(["ord_active"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_o, c_ord, "ord_closed"),
      ]),
    )
    let t_edit_note = auth_o.export_transition(
      "t_edit_note",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_o, c_note, @ontology.Expr::Param("note")),
      ]),
    )
    let t_resched_rev = auth_o.export_transition(
      "t_resched_rev",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_o,
          c_rev_src_ts,
          @ontology.Expr::Param("src_ts"),
        ),
      ]),
    )
    let t_rev_start = auth_o.export_transition(
      "t_rev_start",
      from_states=Some(["rev_idle"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_o, c_rev, "rev_pending"),
        @ontology.patch_set(
          auth_o,
          c_rev_src_ts,
          @ontology.Expr::Param("src_ts"),
        ),
      ]),
    )
    let t_rev_escalate = auth_o.export_transition(
      "t_rev_escalate",
      from_states=Some(["rev_pending"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_o, c_rev, "rev_escalated"),
      ]),
    )
    let t_rev_dispatch = auth_o.export_transition(
      "t_rev_dispatch",
      from_states=Some(["rev_escalated", "rev_pending"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_o, c_rev, "rev_dispatched"),
      ]),
    )
    let t_rev_timeout = auth_o.export_transition(
      "t_rev_timeout",
      from_states=Some(["rev_pending", "rev_escalated", "rev_dispatched"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_o, c_rev, "rev_timed_out"),
      ]),
    )
    let t_rev_approve = auth_o.export_transition(
      "t_rev_approve",
      from_states=Some(["rev_dispatched", "rev_timed_out"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_o, c_rev, "rev_approved"),
      ]),
    )
    let t_rev_late_comp = auth_o.export_transition(
      "t_rev_late_comp",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_o, c_late_flag, @ontology.Expr::LitBool(true)),
      ]),
    )
    let t_kyc_wait = auth_o.export_transition(
      "t_kyc_wait",
      from_states=Some(["kyc_idle"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_o, c_kyc, "kyc_waiting"),
        @ontology.patch_set(auth_o, c_kyc_due, @ontology.Expr::Param("due_ms")),
      ]),
    )
    let t_kyc_expire = auth_o.export_transition(
      "t_kyc_expire",
      from_states=Some(["kyc_waiting"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_o, c_kyc, "kyc_expired"),
      ]),
    )
    let t_kyc_dispatch = auth_o.export_transition(
      "t_kyc_dispatch",
      from_states=Some(["kyc_waiting", "kyc_expired"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_o, c_kyc, "kyc_dispatched"),
      ]),
    )
    let t_kyc_verify = auth_o.export_transition(
      "t_kyc_verify",
      from_states=Some(["kyc_dispatched"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_o, c_kyc, "kyc_verified"),
      ]),
    )
    // Multi-layer Mode C cascade: entering `rev_approved` (2nd col) cascades to `kyc_dispatched` (3rd col)
    let rule_rev_to_kyc = @ontology.bind_transition_on_enter(
      "r_rev_to_kyc",
      ent_o,
      cause_state="rev_approved",
      t_kyc_dispatch,
      match_spec=@ontology.MatchSpec::MatchSelf,
    )
    // Mode D simultaneous multi-column update: sets BOTH `order_state = "ord_active"` AND `review_state = "rev_approved"`
    let t_mode_d_both = auth_o.export_transition(
      "t_mode_d_both",
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_o, c_ord, "ord_active"),
        @ontology.patch_state(auth_o, c_rev, "rev_approved"),
      ]),
    )

    let match_id = @ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("id"),
      extra_filter=None,
    )
    let match_host = @ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("host_id"),
      extra_filter=None,
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p5b02pg_mod",
        entities=[spec_o],
        cascade_rules=[rule_rev_to_kyc],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_ord",
            params=[
              p5b02_pg_param("id", @ontology.ColumnValueType::Text),
              p5b02_pg_param("note", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_create",
                b_ord,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "ord_activate",
            params=[p5b02_pg_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("a_oa", t_ord_activate, match_spec=match_id),
            ],
          ),
          @ontology.InteractionDecl::new(
            "ord_close",
            params=[p5b02_pg_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("a_oc", t_ord_close, match_spec=match_id),
            ],
          ),
          @ontology.InteractionDecl::new(
            "edit_note",
            params=[
              p5b02_pg_param("id", @ontology.ColumnValueType::Text),
              p5b02_pg_param("note", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action("a_en", t_edit_note, match_spec=match_id),
            ],
          ),
          @ontology.InteractionDecl::new(
            "resched_rev",
            params=[
              p5b02_pg_param("id", @ontology.ColumnValueType::Text),
              p5b02_pg_param("src_ts", @ontology.ColumnValueType::TimestampMs),
            ],
            actions=[
              @ontology.bind_action("a_rr", t_resched_rev, match_spec=match_id),
            ],
          ),
          @ontology.InteractionDecl::new(
            "rev_start",
            params=[
              p5b02_pg_param("id", @ontology.ColumnValueType::Text),
              p5b02_pg_param("src_ts", @ontology.ColumnValueType::TimestampMs),
            ],
            actions=[
              @ontology.bind_action("a_rs", t_rev_start, match_spec=match_id),
            ],
          ),
          @ontology.InteractionDecl::new(
            "rev_escalate",
            params=[p5b02_pg_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("a_re", t_rev_escalate, match_spec=match_id),
            ],
          ),
          @ontology.InteractionDecl::new(
            "rev_dispatch",
            params=[p5b02_pg_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("a_rd", t_rev_dispatch, match_spec=match_id),
            ],
          ),
          @ontology.InteractionDecl::new(
            "rev_timeout_manual",
            params=[p5b02_pg_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("a_rtm", t_rev_timeout, match_spec=match_id),
            ],
          ),
          @ontology.InteractionDecl::new(
            "rev_approve_cb",
            params=[p5b02_pg_param("host_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "a_ra",
                t_rev_approve,
                match_spec=match_host,
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "rev_late_comp_cb",
            params=[p5b02_pg_param("host_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "a_rlc",
                t_rev_late_comp,
                match_spec=match_host,
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "kyc_wait",
            params=[
              p5b02_pg_param("id", @ontology.ColumnValueType::Text),
              p5b02_pg_param("due_ms", @ontology.ColumnValueType::TimestampMs),
            ],
            actions=[
              @ontology.bind_action("a_kw", t_kyc_wait, match_spec=match_id),
            ],
          ),
          @ontology.InteractionDecl::new(
            "kyc_dispatch",
            params=[p5b02_pg_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("a_kd", t_kyc_dispatch, match_spec=match_id),
            ],
          ),
          @ontology.InteractionDecl::new(
            "kyc_verify_cb",
            params=[p5b02_pg_param("host_id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("a_kv", t_kyc_verify, match_spec=match_host),
            ],
          ),
          @ontology.InteractionDecl::new(
            "mode_d_activate_and_approve",
            params=[p5b02_pg_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("a_mdb", t_mode_d_both, match_spec=match_id),
            ],
          ),
        ],
        outboxes=[
          // Outbox on 1st StateRole (`order_state`)
          @ontology.OutboxDecl::new(
            name="ob_ord_active",
            topic="t_ord_active",
            source_entity="p5b02pg_ord",
            trigger_state=Some("ord_active"),
            trigger_on_enter_only=true,
            payload_cols=[@ontology.project_field(c_note)],
          ),
          // Outbox on 2nd StateRole (`review_state`)
          @ontology.OutboxDecl::new(
            name="ob_rev_pending",
            topic="t_rev_pending",
            source_entity="p5b02pg_ord",
            trigger_state=Some("rev_pending"),
            trigger_on_enter_only=true,
            payload_cols=[@ontology.project_field(c_note)],
          ),
          // Outbox on 3rd StateRole (`kyc_state`)
          @ontology.OutboxDecl::new(
            name="ob_kyc_dispatched",
            topic="t_kyc_dispatched",
            source_entity="p5b02pg_ord",
            trigger_state=Some("kyc_dispatched"),
            trigger_on_enter_only=true,
            payload_cols=[@ontology.project_field(c_note)],
          ),
          // Multi-StateRole trigger_pred rising edge (`order_state == "ord_active" && review_state == "rev_approved"`)
          @ontology.OutboxDecl::new(
            name="ob_both_ready",
            topic="t_both_ready",
            source_entity="p5b02pg_ord",
            trigger_on_enter_only=true,
            trigger_pred=Some(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::And,
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(c_ord),
                  @ontology.Expr::LitString("ord_active"),
                ),
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(c_rev),
                  @ontology.Expr::LitString("rev_approved"),
                ),
              ),
            ),
            payload_cols=[@ontology.project_field(c_note)],
          ),
        ],
        timers=[
          // Timer on 2nd StateRole (`review_state`, DelayFromSource + 60s)
          @ontology.TimerDecl::on_transition(
            name="tm_review",
            host=ent_o,
            due_at_col="rev_due_ms",
            transition=t_rev_timeout,
            active_states=["rev_pending", "rev_escalated"],
            schedule=@ontology.TimerSchedule::DelayFromSource(
              source_ts_col="rev_src_ts",
              delay_ms=60000L,
            ),
          ),
          // Timer on 3rd StateRole (`kyc_state`, DirectDueCol)
          @ontology.TimerDecl::on_transition(
            name="tm_kyc",
            host=ent_o,
            due_at_col="kyc_due_ms",
            transition=t_kyc_expire,
            active_states=["kyc_waiting"],
            schedule=@ontology.TimerSchedule::DirectDueCol,
          ),
        ],
        external_processes=[
          // EP on 2nd StateRole (`review_state`) with late_success_host_states
          @ontology.ExternalProcessDecl::new(
            name="ep_review",
            host_entity="p5b02pg_ord",
            trigger_state=Some("rev_dispatched"),
            trigger_on_enter_only=true,
            active_states=["rev_dispatched"],
            late_success_host_states=["rev_timed_out"],
            compensation_kind=Some("refund_review"),
            input_cols=[@ontology.project_field(c_note)],
            on_success_interaction=Some("rev_approve_cb"),
            on_late_success_interaction=Some("rev_late_comp_cb"),
            host_id_param="host_id",
          ),
          // EP on 3rd StateRole (`kyc_state`)
          @ontology.ExternalProcessDecl::new(
            name="ep_kyc",
            host_entity="p5b02pg_ord",
            trigger_state=Some("kyc_dispatched"),
            trigger_on_enter_only=true,
            active_states=["kyc_dispatched"],
            input_cols=[@ontology.project_field(c_note)],
            on_success_interaction=Some("kyc_verify_cb"),
            host_id_param="host_id",
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)

    // === Row o1: Mode C 2nd-col Timer + Outbox + EP normal settle -> cascade to 3rd-col EP + Outbox ===
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o1")),
          ("note", @driver.SqlValue::Text("n1")),
        ]),
        now_ms=1000L,
      ),
    )

    // Enter 2nd-col `review_state = "rev_pending"` (Mode C): arms `tm_review` (due = 70000) & emits `ob_rev_pending`
    let _ = eng.dispatch(
      "rev_start",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o1")),
          ("src_ts", @driver.SqlValue::Int(10000L)),
        ]),
        now_ms=10000L,
      ),
    )
    assert_eq(eng.read_outbox_rows(topic=Some("t_rev_pending")).length(), 1)
    let due_rev_1 = eng.scan_due_timers(timer_name="tm_review", now_ms=70000L)
    assert_eq(due_rev_1.length(), 1)
    assert_eq(due_rev_1[0].host_id, "o1")
    assert_eq(due_rev_1[0].due_at_ms, 70000L)
    let gen_after_arm = due_rev_1[0].timer_gen

    // Stay inside `tm_review.active_states` (`rev_pending -> rev_escalated`): MUST NOT bump `_timer_gen`
    let _ = eng.dispatch(
      "rev_escalate",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("o1"))]),
        now_ms=15000L,
      ),
    )
    let due_rev_2 = eng.scan_due_timers(timer_name="tm_review", now_ms=70000L)
    assert_eq(due_rev_2.length(), 1)
    assert_eq(due_rev_2[0].timer_gen, gen_after_arm)

    // Unrelated 1st-col transition (`ord_draft -> ord_active`) & note edit: MUST NOT disarm `tm_review` or re-emit `ob_rev_pending`
    let _ = eng.dispatch(
      "ord_activate",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("o1"))]),
        now_ms=16000L,
      ),
    )
    let _ = eng.dispatch(
      "edit_note",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o1")),
          ("note", @driver.SqlValue::Text("n1-edited")),
        ]),
        now_ms=17000L,
      ),
    )
    assert_eq(eng.read_outbox_rows(topic=Some("t_ord_active")).length(), 1)
    assert_eq(eng.read_outbox_rows(topic=Some("t_rev_pending")).length(), 1)
    let due_rev_3 = eng.scan_due_timers(timer_name="tm_review", now_ms=70000L)
    assert_eq(due_rev_3.length(), 1)
    assert_eq(due_rev_3[0].timer_gen, gen_after_arm)

    // Mode C reschedule of 2nd-col timer WITHOUT writing any StateRole column (`state_col_name = None`):
    // MUST re-arm `rev_due_ms = 80000L` and bump `_timer_gen`!
    let _ = eng.dispatch(
      "resched_rev",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o1")),
          ("src_ts", @driver.SqlValue::Int(20000L)),
        ]),
        now_ms=17500L,
      ),
    )
    assert_eq(
      eng.scan_due_timers(timer_name="tm_review", now_ms=75000L).length(),
      0,
    )
    let due_rev_4 = eng.scan_due_timers(timer_name="tm_review", now_ms=80000L)
    assert_eq(due_rev_4.length(), 1)
    assert_eq(due_rev_4[0].due_at_ms, 80000L)
    assert_true(due_rev_4[0].timer_gen > gen_after_arm)
    let gen_after_resched = due_rev_4[0].timer_gen

    // Enter 3rd-col `kyc_state = "kyc_waiting"` (Mode C): arms `tm_kyc` (due = 50000)
    let _ = eng.dispatch(
      "kyc_wait",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o1")),
          ("due_ms", @driver.SqlValue::Int(50000L)),
        ]),
        now_ms=18000L,
      ),
    )
    let due_kyc_1 = eng.scan_due_timers(timer_name="tm_kyc", now_ms=50000L)
    assert_eq(due_kyc_1.length(), 1)
    assert_eq(due_kyc_1[0].host_id, "o1")

    // Fire 3rd-col timer `tm_kyc` -> transitions `kyc_waiting -> kyc_expired`
    let fire_kyc = eng.fire_due_timer(
      timer_name="tm_kyc",
      host_id="o1",
      expected_gen=due_kyc_1[0].timer_gen,
      now_ms=50000L,
    )
    assert_true(fire_kyc is @engine.TimerFireOutcome::Fired(_))
    assert_eq(
      p5b02_pg_str(
        p5b02_pg_find(eng.read_table("p5b02pg_ord"), "o1"),
        "kyc_state",
      ),
      "kyc_expired",
    )

    // Leave `tm_review.active_states` into `rev_dispatched`:
    // 1) Disarms `tm_review` (bumps fence -> stale fire returns Fenced/Stale!)
    // 2) Arms 2nd-col `ep_review`!
    let _ = eng.dispatch(
      "rev_dispatch",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("o1"))]),
        now_ms=20000L,
      ),
    )
    assert_eq(
      eng.scan_due_timers(timer_name="tm_review", now_ms=999999L).length(),
      0,
    )
    let stale_fire = eng.fire_due_timer(
      timer_name="tm_review",
      host_id="o1",
      expected_gen=gen_after_resched,
      now_ms=80000L,
    )
    assert_true(!(stale_fire is @engine.TimerFireOutcome::Fired(_)))
    let rev_atts = eng.read_external_process_attempts(
      process_name=Some("ep_review"),
    )
    assert_eq(rev_atts.length(), 1)
    assert_eq(rev_atts[0].host_id, "o1")

    // Settle 2nd-col `ep_review` with Succeeded:
    // - `ExternalProcessSettleLockCheck` reads `review_state == "rev_dispatched"` (NOT `order_state`!)
    // - Dispatches `rev_approve_cb` (`review_state -> "rev_approved"`)
    // - Multi-StateRole `ob_both_ready` (`order_state == "ord_active" && review_state == "rev_approved"`) fires rising edge (1)!
    // - Cascade `r_rev_to_kyc` transitions 3rd-col `kyc_state -> "kyc_dispatched"` -> emits `ob_kyc_dispatched` (1) & arms 3rd-col `ep_kyc` (1)!
    let settle_rev = eng.settle_external_process(
      process_name="ep_review",
      host_id="o1",
      attempt_fence=rev_atts[0].attempt_fence,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      now_ms=25000L,
    )
    assert_true(settle_rev is @engine.SettleOutcome::Applied(..))
    let o1_after = p5b02_pg_find(eng.read_table("p5b02pg_ord"), "o1")
    assert_eq(p5b02_pg_str(o1_after, "review_state"), "rev_approved")
    assert_eq(p5b02_pg_str(o1_after, "kyc_state"), "kyc_dispatched")
    assert_eq(eng.read_outbox_rows(topic=Some("t_both_ready")).length(), 1)
    assert_eq(eng.read_outbox_rows(topic=Some("t_kyc_dispatched")).length(), 1)

    // Unrelated edit_note must NOT re-emit `ob_both_ready`!
    let _ = eng.dispatch(
      "edit_note",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o1")),
          ("note", @driver.SqlValue::Text("n1-still-ready")),
        ]),
        now_ms=26000L,
      ),
    )
    assert_eq(eng.read_outbox_rows(topic=Some("t_both_ready")).length(), 1)

    // Settle 3rd-col `ep_kyc` with Succeeded -> reads `kyc_state == "kyc_dispatched"` -> transitions `kyc_verified`!
    let kyc_atts = eng.read_external_process_attempts(
      process_name=Some("ep_kyc"),
    )
    assert_eq(kyc_atts.length(), 1)
    let settle_kyc = eng.settle_external_process(
      process_name="ep_kyc",
      host_id="o1",
      attempt_fence=kyc_atts[0].attempt_fence,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      now_ms=27000L,
    )
    assert_true(settle_kyc is @engine.SettleOutcome::Applied(..))
    assert_eq(
      p5b02_pg_str(
        p5b02_pg_find(eng.read_table("p5b02pg_ord"), "o1"),
        "kyc_state",
      ),
      "kyc_verified",
    )

    // === Row o2: 2nd-col EP late-success compensation when `review_state == "rev_timed_out"` ===
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o2")),
          ("note", @driver.SqlValue::Text("n2")),
        ]),
        now_ms=30000L,
      ),
    )
    let _ = eng.dispatch(
      "rev_start",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o2")),
          ("src_ts", @driver.SqlValue::Int(30000L)),
        ]),
        now_ms=30000L,
      ),
    )
    let _ = eng.dispatch(
      "rev_dispatch",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("o2"))]),
        now_ms=31000L,
      ),
    )
    let mut o2_fence = -1L
    for
      att in eng.read_external_process_attempts(process_name=Some("ep_review")) {
      if att.host_id == "o2" {
        o2_fence = att.attempt_fence
      }
    }
    assert_true(o2_fence > 0L)
    // Timeout moves 2nd-col `review_state -> "rev_timed_out"` (while 1st-col `order_state` is still `"ord_draft"`)
    let _ = eng.dispatch(
      "rev_timeout_manual",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("o2"))]),
        now_ms=32000L,
      ),
    )
    // Late Succeeded arrives -> MUST read `review_state == "rev_timed_out"`, trigger compensation + `on_late_success_interaction`!
    let settle_late = eng.settle_external_process(
      process_name="ep_review",
      host_id="o2",
      attempt_fence=o2_fence,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      now_ms=33000L,
    )
    match settle_late {
      @engine.SettleOutcome::Applied(compensation_attempt_id=Some(_), ..) => ()
      _ => fail("expected late-success compensation Applied")
    }
    let o2_row = p5b02_pg_find(eng.read_table("p5b02pg_ord"), "o2")
    assert_eq(o2_row.get("late_comp_ran"), Some(@driver.SqlValue::Bool(true)))
    // Duplicate settle returns AlreadySettled
    let settle_dup = eng.settle_external_process(
      process_name="ep_review",
      host_id="o2",
      attempt_fence=o2_fence,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      now_ms=34000L,
    )
    assert_true(settle_dup is @engine.SettleOutcome::AlreadySettled)

    // === Row o3: Mode D simultaneous multi-column update triggers BOTH 1st-col, multi-StateRole trigger_pred, and 3rd-col cascade ===
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o3")),
          ("note", @driver.SqlValue::Text("n3")),
        ]),
        now_ms=40000L,
      ),
    )
    let _ = eng.dispatch(
      "mode_d_activate_and_approve",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("o3"))]),
        now_ms=41000L,
      ),
    )
    // `ob_ord_active` now has 2 (o1, o3), `ob_both_ready` now has 2 (o1, o3)
    assert_eq(eng.read_outbox_rows(topic=Some("t_ord_active")).length(), 2)
    assert_eq(eng.read_outbox_rows(topic=Some("t_both_ready")).length(), 2)
    // Close o3 (`order_state -> ord_closed`) then verify no extra `ob_both_ready`
    let _ = eng.dispatch(
      "ord_close",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("o3"))]),
        now_ms=42000L,
      ),
    )
    assert_eq(eng.read_outbox_rows(topic=Some("t_both_ready")).length(), 2)
    // Also verify 2nd-col timer `tm_review` can actually fire on timeout (row o4)
    let _ = eng.dispatch(
      "create_ord",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o4")),
          ("note", @driver.SqlValue::Text("n4")),
        ]),
        now_ms=50000L,
      ),
    )
    let _ = eng.dispatch(
      "rev_start",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o4")),
          ("src_ts", @driver.SqlValue::Int(50000L)),
        ]),
        now_ms=50000L,
      ),
    )
    let due_o4 = eng.scan_due_timers(timer_name="tm_review", now_ms=110000L)
    assert_eq(due_o4.length(), 1)
    assert_eq(due_o4[0].host_id, "o4")
    let fire_o4 = eng.fire_due_timer(
      timer_name="tm_review",
      host_id="o4",
      expected_gen=due_o4[0].timer_gen,
      now_ms=110000L,
    )
    assert_true(fire_o4 is @engine.TimerFireOutcome::Fired(_))
    let o4_row = p5b02_pg_find(eng.read_table("p5b02pg_ord"), "o4")
    assert_eq(p5b02_pg_str(o4_row, "review_state"), "rev_timed_out")
    assert_eq(p5b02_pg_int_opt(o4_row, "rev_due_ms"), None)
  })
}
