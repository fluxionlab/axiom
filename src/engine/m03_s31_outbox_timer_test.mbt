///|
/// M-03 / S3.1 Real PostgreSQL 18.7 (`native` + `js`) comprehensive verification suite:
/// 1. Transactional `"_Outbox_"` atomicity (commit visibility vs rollback/refusal zero-residue),
///    `trigger_on_enter_only` non-re-emission, dedup key idempotency, `@text` sorted-key JSON payload.
/// 2. Multi-topic `FOR UPDATE SKIP LOCKED` concurrent claiming (`@async.with_task_group`,
///    `max_connections <= 4`, zero duplicates, zero dropped messages, zero cross-entity global lock),
///    exponential backoff retry, dead-letter transition, owner fencing, and expired lease reclamation.
/// 3. `@calendar` TZif v2 natural day cutover accuracy (normal zone vs UTC, DST spring-forward gap
///    `America/New_York` 2026-03-08, DST fall-back fold `America/New_York` 2026-11-01, column-driven
///    `timezone_col` re-arming, and invalid runtime timezone fail-closed rollback).
/// 4. Per-timer column-fenced `"_timer_gen_<name>"` lifecycle & multi-timer host independence:
///    arming, unrelated-column stability, re-arming with stale-fence rejection (`StaleFenceSkipped`),
///    concurrent double-fire exact-once delivery, active-state exit disarming, and timer-triggered
///    downstream cascade + outbox atomicity.
/// 5. `O(1)` SQL / `bound_param_count` / `normalized_sql_templates` invariance across
///    `N, M in {1, 20, 1000}` for Outbox enqueue/claim/ack/fail/reclaim and Timer arm/rearm/scan/fire.
/// 6. 5,000-row analyzed PostgreSQL 18.7 `EXPLAIN (COSTS OFF)` `0 Seq Scan` verification for
///    Outbox single/multi-topic claim, lease reclaim, ack/fail, and Timer due scan / fence / rearm.

///|
enum S31Order {
  Witness
}

///|
enum S31Log {
  Witness
}

///|
enum S31BulkItem {
  Witness
}

///|
fn s31_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn s31_row_str(row : @driver.SqlRow, col : String) -> String {
  match row.get(col) {
    Some(@driver.SqlValue::Text(s)) => s
    Some(@driver.SqlValue::Int(n)) => n.to_string()
    Some(@driver.SqlValue::Bool(b)) => if b { "true" } else { "false" }
    Some(v) =>
      match v.as_decimal_unscaled() {
        Some((u, sc)) => {
          let raw = u.to_string()
          if sc <= 0 {
            raw
          } else {
            let neg = raw.has_prefix("-")
            let digits = if neg {
              raw.clamped_view(start=1).to_owned()
            } else {
              raw
            }
            let buf = StringBuilder()
            if neg {
              buf.write_char('-')
            }
            let s = sc.to_int()
            if digits.length() <= s {
              buf.write_string("0.")
              for _i = 0; _i < s - digits.length(); _i = _i + 1 {
                buf.write_char('0')
              }
              buf.write_string(digits)
            } else {
              let sp = digits.length() - s
              buf.write_string(digits.clamped_view(end=sp).to_owned())
              buf.write_char('.')
              buf.write_string(digits.clamped_view(start=sp).to_owned())
            }
            buf.to_string()
          }
        }
        None => ""
      }
    None => ""
  }
}

///|
fn s31_row_int_opt(row : @driver.SqlRow, col : String) -> Int64? {
  match row.get(col) {
    Some(@driver.SqlValue::Int(n)) => Some(n)
    Some(@driver.SqlValue::Null) | None => None
    _ => None
  }
}

///|
fn s31_find_row(rows : Array[@driver.SqlRow], id : String) -> @driver.SqlRow {
  for r in rows {
    if s31_row_str(r, "id") == id {
      return r
    }
  }
  abort("row '\{id}' not found")
}

///|
async fn s31_explain_text(
  pg : &@driver.DatabaseDriver,
  sql : String,
  params : Array[@driver.SqlValue],
) -> String {
  let rows = pg.query("EXPLAIN (COSTS OFF) \{sql}", params)
  let buf = StringBuilder()
  for r in rows {
    match r.get_at(0) {
      Some(@driver.SqlValue::Text(line)) => {
        buf.write_string(line)
        buf.write_char('\n')
      }
      _ => ()
    }
  }
  buf.to_string()
}

///|
fn s31_build_order_schema() -> @plan.CompiledPlan raise @plan.PlanError {
  let (
    auth_o,
    ent_o,
    (
      o_st,
      o_amt,
      o_cust,
      o_note,
      o_tz,
      o_created,
      o_appt,
      o_remind_due,
      o_expire_due,
    ),
  ) = @ontology.define_entity(S31Order::Witness, "s31_ord", fn(m) {
    let st = m.state_col(
      "state",
      states=[
        "draft", "pending", "paid", "hold", "reminded", "expired", "cancelled",
      ],
      initial_states=["draft", "pending", "paid"],
    )
    let amt = m.registered_decimal("amount", precision=12, scale=2)
    let cust = m.fact_string("customer_id")
    let note = m.registered_string("note", nullable=true)
    let tz = m.registered_string("tz", nullable=true)
    let created = m.registered_timestamp("created_at_ms", nullable=true)
    let appt = m.registered_timestamp("appt_at_ms", nullable=true)
    let rdue = m.registered_timestamp("remind_due_ms", nullable=true)
    let edue = m.registered_timestamp("expire_due_ms", nullable=true)
    (st, amt, cust, note, tz, created, appt, rdue, edue)
  })
  let (auth_log, _ent_log, (l_oid, l_kind)) = @ontology.define_entity(
    S31Log::Witness,
    "s31_log",
    fn(m) {
      let oid = m.fact_string("order_id")
      let kind = m.fact_string("kind")
      (oid, kind)
    },
  )

  let b_order = auth_o.export_birth(
    "create_order",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Gt,
        @ontology.Expr::Param("amount"),
        @ontology.Expr::LitDecimal(unscaled="0", scale=2),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.birth_state(auth_o, o_st, "pending"),
        @ontology.birth_set(auth_o, o_amt, @ontology.Expr::Param("amount")),
        @ontology.birth_set(
          auth_o,
          o_cust,
          @ontology.Expr::Param("customer_id"),
        ),
        @ontology.birth_set(auth_o, o_note, @ontology.Expr::Param("note")),
        @ontology.birth_set(auth_o, o_tz, @ontology.Expr::Param("tz")),
        @ontology.birth_set(
          auth_o,
          o_created,
          @ontology.Expr::Param("created_at_ms"),
        ),
        @ontology.birth_set(auth_o, o_appt, @ontology.Expr::Param("appt_at_ms")),
      ]),
      else_branch=@ontology.TransitionStmt::Refuse(
        code="NON_POSITIVE_AMOUNT",
        branch_ordinal=1,
      ),
    ),
  )

  let t_pay = auth_o.export_transition(
    "pay_order",
    from_states=Some(["pending", "hold"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "paid")]),
  )
  let t_hold = auth_o.export_transition(
    "hold_order",
    from_states=Some(["paid"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "hold")]),
  )
  let t_cancel = auth_o.export_transition(
    "cancel_order",
    from_states=Some(["pending", "reminded", "hold"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "cancelled")]),
  )
  let t_upd_note = auth_o.export_transition(
    "update_note",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_o, o_note, @ontology.Expr::Param("note")),
    ]),
  )
  let t_reschedule = auth_o.export_transition(
    "reschedule_appt",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_o, o_appt, @ontology.Expr::Param("appt_at_ms")),
    ]),
  )
  let t_change_tz = auth_o.export_transition(
    "change_tz",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_o, o_tz, @ontology.Expr::Param("tz")),
    ]),
  )
  let t_remind = auth_o.export_transition(
    "mark_reminded",
    from_states=Some(["pending"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "reminded")]),
  )
  let t_expire = auth_o.export_transition(
    "mark_expired",
    from_states=Some(["pending", "reminded"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_o, o_st, "expired")]),
  )
  let b_log = auth_log.export_birth(
    "record_expired_log",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_log, l_oid, @ontology.Expr::CausePk),
      @ontology.birth_set(
        auth_log,
        l_kind,
        @ontology.Expr::LitString("order_expired"),
      ),
    ]),
  )

  let _ = (o_remind_due, o_expire_due)

  // Gate on `paid` state: amount must be <= 10000.00 (lets us test post-layer Gate refusal rollback!)
  let g_paid_cap = auth_o.define_gate(
    "paid_amount_cap",
    entered_state="paid",
    predicate=@ontology.Expr::Binary(
      @ontology.BinaryOp::Lte,
      @ontology.Expr::TargetCol(entity="s31_ord", col="amount"),
      @ontology.Expr::LitDecimal(unscaled="1000000", scale=2),
    ),
    refusal_code="PAID_AMOUNT_EXCEEDS_CAP",
    decl_ordinal=1,
  )

  let spec_o = auth_o.build_spec(gates=[g_paid_cap])
  let spec_log = auth_log.build_spec()

  @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s31_orders",
      entities=[spec_o, spec_log],
      cascade_rules=[
        @ontology.bind_birth_on_enter(
          "r_log_on_expired",
          ent_o,
          cause_state="expired",
          b_log,
          id_expr=@ontology.Expr::CausePk,
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "create_order",
          params=[
            s31_param("id", @ontology.ColumnValueType::Text),
            s31_param(
              "amount",
              @ontology.ColumnValueType::Decimal(precision=12, scale=2),
            ),
            s31_param("customer_id", @ontology.ColumnValueType::Text),
            s31_param("note", @ontology.ColumnValueType::Text, required=false),
            s31_param("tz", @ontology.ColumnValueType::Text, required=false),
            s31_param(
              "created_at_ms",
              @ontology.ColumnValueType::TimestampMs,
              required=false,
            ),
            s31_param(
              "appt_at_ms",
              @ontology.ColumnValueType::TimestampMs,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_create",
              b_order,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "pay_order",
          params=[s31_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "act_pay",
              t_pay,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "hold_order",
          params=[s31_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "act_hold",
              t_hold,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "cancel_order",
          params=[s31_param("id", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "act_cancel",
              t_cancel,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "update_note",
          params=[
            s31_param("id", @ontology.ColumnValueType::Text),
            s31_param("note", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "act_note",
              t_upd_note,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "reschedule_appt",
          params=[
            s31_param("id", @ontology.ColumnValueType::Text),
            s31_param("appt_at_ms", @ontology.ColumnValueType::TimestampMs),
          ],
          actions=[
            @ontology.bind_action(
              "act_resched",
              t_reschedule,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "change_tz",
          params=[
            s31_param("id", @ontology.ColumnValueType::Text),
            s31_param("tz", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "act_tz",
              t_change_tz,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("id"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
      outboxes=[
        @ontology.OutboxDecl::new(
          name="ob_created",
          topic="orders.created",
          source_entity="s31_ord",
          trigger_on_born=true,
          payload_cols=[
            @ontology.project_field(o_amt),
            @ontology.project_field(o_cust),
            @ontology.project_field(o_note),
          ],
          subject_id_col=Some("customer_id"),
          max_attempts=3,
          base_backoff_ms=500L,
          max_backoff_ms=1200L,
        ),
        @ontology.OutboxDecl::new(
          name="ob_paid_enter_only",
          topic="billing.paid",
          source_entity="s31_ord",
          trigger_state=Some("paid"),
          trigger_on_enter_only=true,
          payload_cols=[
            @ontology.project_field(o_amt),
            @ontology.project_field(o_cust),
          ],
          subject_id_col=Some("customer_id"),
          max_attempts=3,
          base_backoff_ms=500L,
          max_backoff_ms=1200L,
        ),
        @ontology.OutboxDecl::new(
          name="ob_paid_dedup",
          topic="billing.paid_once",
          source_entity="s31_ord",
          trigger_state=Some("paid"),
          trigger_on_enter_only=true,
          payload_cols=[@ontology.project_field(o_amt)],
          dedup_key_cols=["id"],
          max_attempts=3,
          base_backoff_ms=500L,
          max_backoff_ms=1200L,
        ),
        @ontology.OutboxDecl::new(
          name="ob_paid_every_upd",
          topic="billing.paid_all",
          source_entity="s31_ord",
          trigger_state=Some("paid"),
          trigger_on_enter_only=false,
          payload_cols=[@ontology.project_field(o_note)],
          max_attempts=3,
          base_backoff_ms=500L,
          max_backoff_ms=1200L,
        ),
        @ontology.OutboxDecl::new(
          name="ob_expired_notify",
          topic="orders.expired",
          source_entity="s31_ord",
          trigger_state=Some("expired"),
          trigger_on_enter_only=true,
          payload_cols=[@ontology.project_field(o_cust)],
          subject_id_col=Some("customer_id"),
        ),
      ],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="remind_day",
          host=ent_o,
          due_at_col="remind_due_ms",
          transition=t_remind,
          active_states=["pending"],
          schedule=@ontology.TimerSchedule::CalendarDayCutover(
            source_ts_col="appt_at_ms",
            fixed_timezone=Some("UTC"),
            timezone_col=Some("tz"),
            day_offset=1L,
            cutover_minute=0L,
          ),
        ),
        @ontology.TimerDecl::on_transition(
          name="pay_expire",
          host=ent_o,
          due_at_col="expire_due_ms",
          transition=t_expire,
          active_states=["pending", "reminded"],
          schedule=@ontology.TimerSchedule::DelayFromSource(
            source_ts_col="created_at_ms",
            delay_ms=60000L,
          ),
        ),
      ],
    ),
  ])
}

///|
async test "m03_s31_01: transactional _Outbox_ atomicity, rollback zero-residue, trigger_on_enter_only, dedup_key, and @text sorted JSON" {
  @driver.with_isolated_pg_db("m03_s31_01", max_connections=4, async fn(pg) {
    let plan = s31_build_order_schema()
    let eng = @engine.Engine::open(pg, plan)

    // 1. Refused birth (amount <= 0) rolls back -> ZERO rows in s31_ord AND ZERO rows in _Outbox_
    let r_bad : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "create_order",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("o_bad")),
            (
              "amount",
              @driver.SqlValue::decimal_from_unscaled(
                @bigint.BigInt::from_int(0),
                scale=2,
              ),
            ),
            ("customer_id", @driver.SqlValue::Text("c_bad")),
          ]),
          now_ms=1000L,
        ),
      ),
    ) catch {
      err => Err(err)
    }
    match r_bad {
      Err(@engine.EngineError::Refused(code="NON_POSITIVE_AMOUNT")) => ()
      _ => fail("expected NON_POSITIVE_AMOUNT refusal")
    }
    assert_eq(eng.read_table("s31_ord").length(), 0)
    assert_eq(eng.read_outbox_rows().length(), 0)

    // 2. Valid birth commits -> immediately visible in _Outbox_ with exact tx_id, subject_id, and sorted-key JSON!
    let res1 = eng.dispatch(
      "create_order",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o1")),
          (
            "amount",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(25050),
              scale=2,
            ),
          ),
          ("customer_id", @driver.SqlValue::Text("cust_1")),
          ("note", @driver.SqlValue::Text("initial")),
        ]),
        now_ms=2000L,
      ),
    )
    let created_obs = eng.read_outbox_rows(topic=Some("orders.created"))
    assert_eq(created_obs.length(), 1)
    assert_eq(created_obs[0].tx_id, res1.tx_id)
    assert_eq(created_obs[0].source_entity, "s31_ord")
    assert_eq(created_obs[0].source_row_id, "o1")
    assert_eq(created_obs[0].event_kind, "born")
    assert_eq(created_obs[0].subject_id, Some("cust_1"))
    assert_eq(created_obs[0].status, @engine.OutboxStatus::Pending)
    // Verify canonical sorted-key JSON produced by `@text.json_text(@text.json_with_sorted_keys(...))`
    // (MoonBit String::compare is shortlex: id < note < amount < customer_id)
    assert_eq(
      created_obs[0].payload_json,
      "{\"id\":\"o1\",\"note\":\"initial\",\"amount\":\"250.50\",\"customer_id\":\"cust_1\"}",
    )
    match @text.parse_json_strict(created_obs[0].payload_json) {
      @json.Json::Object(m) => {
        assert_eq(m.get("id"), Some(@json.Json::string("o1")))
        assert_eq(m.get("amount"), Some(@json.Json::string("250.50")))
        assert_eq(m.get("customer_id"), Some(@json.Json::string("cust_1")))
        assert_eq(m.get("note"), Some(@json.Json::string("initial")))
      }
      _ => fail("expected JSON object from parse_json_strict")
    }

    // 3. Layer-end Gate refusal rollback: create high-amount order (> 10000.00), then pay_order -> refused by gate -> 0 billing.paid outbox!
    let _ = eng.dispatch(
      "create_order",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_big")),
          (
            "amount",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(5000000),
              scale=2,
            ),
          ),
          ("customer_id", @driver.SqlValue::Text("cust_big")),
        ]),
        now_ms=2100L,
      ),
    )
    let r_gate : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "pay_order",
        input=@engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text("o_big"))]),
          now_ms=2200L,
        ),
      ),
    ) catch {
      err => Err(err)
    }
    match r_gate {
      Err(@engine.EngineError::Refused(code="PAID_AMOUNT_EXCEEDS_CAP")) => ()
      _ => fail("expected PAID_AMOUNT_EXCEEDS_CAP gate refusal")
    }
    assert_eq(eng.read_outbox_rows(topic=Some("billing.paid")).length(), 0)

    // 4. Enter `paid` -> emits billing.paid (1), billing.paid_once (1), billing.paid_all (1)
    let _ = eng.dispatch(
      "pay_order",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("o1"))]),
        now_ms=3000L,
      ),
    )
    assert_eq(eng.read_outbox_rows(topic=Some("billing.paid")).length(), 1)
    assert_eq(eng.read_outbox_rows(topic=Some("billing.paid_once")).length(), 1)
    assert_eq(eng.read_outbox_rows(topic=Some("billing.paid_all")).length(), 1)

    // 5. Unrelated column update (`note`) while staying in `paid`:
    //    - `trigger_on_enter_only = true` (`billing.paid`, `billing.paid_once`) MUST NOT re-emit!
    //    - `trigger_on_enter_only = false` (`billing.paid_all`) DOES emit!
    let _ = eng.dispatch(
      "update_note",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o1")),
          ("note", @driver.SqlValue::Text("amended")),
        ]),
        now_ms=3500L,
      ),
    )
    assert_eq(eng.read_outbox_rows(topic=Some("billing.paid")).length(), 1)
    assert_eq(eng.read_outbox_rows(topic=Some("billing.paid_once")).length(), 1)
    assert_eq(eng.read_outbox_rows(topic=Some("billing.paid_all")).length(), 2)

    // 6. Re-enter `paid` (`paid -> hold -> paid`):
    //    - `billing.paid` (no dedup key) emits 2nd message
    //    - `billing.paid_once` (`dedup_key_cols=["id"]`) deduplicates via partial unique index -> stays 1!
    let _ = eng.dispatch(
      "hold_order",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("o1"))]),
        now_ms=4000L,
      ),
    )
    let _ = eng.dispatch(
      "pay_order",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("o1"))]),
        now_ms=4500L,
      ),
    )
    assert_eq(eng.read_outbox_rows(topic=Some("billing.paid")).length(), 2)
    assert_eq(eng.read_outbox_rows(topic=Some("billing.paid_once")).length(), 1)
  })
}

///|
async test "m03_s31_02: PG FOR UPDATE SKIP LOCKED 4-worker concurrent multi-topic claiming, exponential backoff, dead-letter, and lease reclaim" {
  @driver.with_isolated_pg_db("m03_s31_02", max_connections=4, async fn(pg) {
    let plan = s31_build_order_schema()
    let eng = @engine.Engine::open(pg, plan)

    // Enqueue 20 orders -> 20 in `orders.created` + pay 20 -> 20 in `billing.paid` (40 total across 2 topics!)
    for i = 0; i < 20; i = i + 1 {
      let oid = "conc_\{i}"
      let _ = eng.dispatch(
        "create_order",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(oid)),
            (
              "amount",
              @driver.SqlValue::decimal_from_unscaled(
                @bigint.BigInt::from_int(10000),
                scale=2,
              ),
            ),
            ("customer_id", @driver.SqlValue::Text("cust_\{i}")),
          ]),
          now_ms=1000L + i.to_int64(),
        ),
      )
      let _ = eng.dispatch(
        "pay_order",
        input=@engine.DispatchInput::new(
          params=Map([("id", @driver.SqlValue::Text(oid))]),
          now_ms=2000L + i.to_int64(),
        ),
      )
    }

    // Spawn 4 concurrent workers claiming from BOTH topics simultaneously (`max_connections = 4`)
    let claimed_by_worker : Array[Array[String]] = [[], [], [], []]
    @async.with_task_group(fn(group) {
      for w = 0; w < 4; w = w + 1 {
        let wid = w
        group.spawn_bg(async fn() {
          let owner = "worker_\{wid}"
          for _round = 0; _round < 30; _round = _round + 1 {
            let batch = eng.claim_outbox_batch(
              topics=["orders.created", "billing.paid"],
              limit=3,
              lease_owner=owner,
              now_ms=5000L,
              lease_duration_ms=10000L,
            )
            if batch.length() == 0 {
              break
            }
            let ack_ids : Array[String] = []
            for m in batch {
              claimed_by_worker[wid].push(m.id)
              ack_ids.push(m.id)
            }
            let acked = eng.ack_outbox(
              ids=ack_ids,
              lease_owner=owner,
              now_ms=5100L,
            )
            assert_eq(acked, ack_ids.length())
          }
        })
      }
    })

    // Verify 0 duplicates and 0 dropped messages across all 40 messages!
    let seen_ids : Map[String, Bool] = Map([])
    let mut total_claimed = 0
    for wid = 0; wid < 4; wid = wid + 1 {
      for mid in claimed_by_worker[wid] {
        assert_false(seen_ids.contains(mid))
        seen_ids[mid] = true
        total_claimed = total_claimed + 1
      }
    }
    assert_eq(total_claimed, 40)

    // Verify zero pending messages remain on either topic
    assert_eq(
      eng
      .claim_outbox_batch(
        topics=["orders.created", "billing.paid"],
        limit=10,
        lease_owner="check_w",
        now_ms=6000L,
      )
      .length(),
      0,
    )

    // Part 2: Exponential backoff & dead-lettering (`max_attempts=3, base=500, max=1200`)
    let _ = eng.dispatch(
      "create_order",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_retry")),
          (
            "amount",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(5000),
              scale=2,
            ),
          ),
          ("customer_id", @driver.SqlValue::Text("c_retry")),
        ]),
        now_ms=10000L,
      ),
    )

    // Attempt 1: claim at t=10000, wrong owner cannot ack/fail, right owner fails -> backoff +500 => 10500
    let b1 = eng.claim_outbox_batch(
      topics=["orders.created"],
      limit=5,
      lease_owner="w_a",
      now_ms=10000L,
      lease_duration_ms=2000L,
    )
    assert_eq(b1.length(), 1)
    assert_eq(b1[0].attempts, 1)
    let mid = b1[0].id
    assert_eq(
      eng.ack_outbox(ids=[mid], lease_owner="wrong_owner", now_ms=10010L),
      0,
    )
    assert_eq(
      eng
      .fail_outbox(
        failures=[(mid, "e")],
        lease_owner="wrong_owner",
        now_ms=10010L,
      )
      .length(),
      0,
    )
    let f1 = eng.fail_outbox(
      failures=[(mid, "transient_1")],
      lease_owner="w_a",
      now_ms=10000L,
    )
    assert_eq(f1.length(), 1)
    assert_eq(f1[0].status, @engine.OutboxStatus::Pending)
    assert_eq(f1[0].next_attempt_at_ms, 10500L)

    // Not claimable at 10499, claimable at 10500
    assert_eq(
      eng
      .claim_outbox_batch(
        topics=["orders.created"],
        limit=5,
        lease_owner="w_b",
        now_ms=10499L,
      )
      .length(),
      0,
    )
    let b2 = eng.claim_outbox_batch(
      topics=["orders.created"],
      limit=5,
      lease_owner="w_b",
      now_ms=10500L,
    )
    assert_eq(b2.length(), 1)
    assert_eq(b2[0].attempts, 2)
    // Attempt 2 fail: backoff = 500 * 2^1 = 1000 -> next = 11500
    let f2 = eng.fail_outbox(
      failures=[(mid, "transient_2")],
      lease_owner="w_b",
      now_ms=10500L,
    )
    assert_eq(f2[0].status, @engine.OutboxStatus::Pending)
    assert_eq(f2[0].next_attempt_at_ms, 11500L)

    // Attempt 3: claim at 11500, fail -> attempts == max_attempts (3) => DeadLetter!
    assert_eq(
      eng
      .claim_outbox_batch(
        topics=["orders.created"],
        limit=5,
        lease_owner="w_c",
        now_ms=11499L,
      )
      .length(),
      0,
    )
    let b3 = eng.claim_outbox_batch(
      topics=["orders.created"],
      limit=5,
      lease_owner="w_c",
      now_ms=11500L,
    )
    assert_eq(b3.length(), 1)
    assert_eq(b3[0].attempts, 3)
    let f3 = eng.fail_outbox(
      failures=[(mid, "permanent_err")],
      lease_owner="w_c",
      now_ms=11500L,
    )
    assert_eq(f3[0].status, @engine.OutboxStatus::DeadLetter)
    // Never claimable again even far in the future
    assert_eq(
      eng
      .claim_outbox_batch(
        topics=["orders.created"],
        limit=5,
        lease_owner="w_d",
        now_ms=99999999L,
      )
      .length(),
      0,
    )

    // Part 3: Expired lease reclamation (`reclaim_expired_outbox_leases` & `reclaim_expired=true`)
    let _ = eng.dispatch(
      "create_order",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_lease")),
          (
            "amount",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(7700),
              scale=2,
            ),
          ),
          ("customer_id", @driver.SqlValue::Text("c_lease")),
        ]),
        now_ms=20000L,
      ),
    )
    let lc1 = eng.claim_outbox_batch(
      topics=["orders.created"],
      limit=5,
      lease_owner="crashed_w",
      now_ms=20000L,
      lease_duration_ms=3000L,
    )
    assert_eq(lc1.length(), 1)
    assert_eq(lc1[0].lease_until_ms, Some(23000L))
    // Before lease expiry (22999): reclaim returns 0
    assert_eq(eng.reclaim_expired_outbox_leases(now_ms=22999L), 0)
    // At expiry (23000): reclaim returns 1 and another worker immediately claims & acks it
    let lc2 = eng.claim_outbox_batch(
      topics=["orders.created"],
      limit=5,
      lease_owner="recovery_w",
      now_ms=23000L,
      reclaim_expired=true,
    )
    assert_eq(lc2.length(), 1)
    assert_eq(lc2[0].id, lc1[0].id)
    assert_eq(lc2[0].attempts, 2)
    assert_eq(lc2[0].lease_owner, Some("recovery_w"))
    // Stale crashed worker cannot ack recovery_w's lease
    assert_eq(
      eng.ack_outbox(ids=[lc1[0].id], lease_owner="crashed_w", now_ms=23010L),
      0,
    )
    assert_eq(
      eng.ack_outbox(ids=[lc1[0].id], lease_owner="recovery_w", now_ms=23010L),
      1,
    )
  })
}

///|
async test "m03_s31_03: @calendar TZif v2 natural day cutovers (Asia/Tokyo vs UTC, America/New_York DST spring-forward gap & fall-back fold, column-driven tz re-arm, fail-closed invalid tz)" {
  // 1. Direct unit verification of DST spring-forward gap & fall-back fold via compute_timer_due_at_ms
  //    2026-03-08 02:30 America/New_York is in the spring-forward gap (02:00 EST -> 03:00 EDT = 07:00:00Z).
  //    2026-03-07 18:00:00Z = epoch_day(2026-03-07) in America/New_York -> +1 day = 2026-03-08.
  let day_2026_03_07 = @calendar.epoch_day_from_civil(2026, 3, 7).unwrap()
  let ts_2026_03_07_18z = day_2026_03_07 * 86400_000L + 18L * 3600_000L
  let day_2026_03_08 = @calendar.epoch_day_from_civil(2026, 3, 8).unwrap()
  let expected_spring_gap_utc = day_2026_03_08 * 86400_000L + 7L * 3600_000L // 2026-03-08T07:00:00Z (03:00 EDT)
  let spring_due = @engine.compute_timer_due_at_ms(
    @ontology.TimerSchedule::CalendarDayCutover(
      source_ts_col="appt_at_ms",
      fixed_timezone=Some("America/New_York"),
      timezone_col=None,
      day_offset=1L,
      cutover_minute=150L, // 02:30 nonexistent local time
    ),
    source_ts_ms=Some(ts_2026_03_07_18z),
  )
  assert_eq(spring_due, Some(expected_spring_gap_utc))

  //    2026-11-01 01:30 America/New_York occurs TWICE (01:30 EDT = 05:30Z, 01:30 EST = 06:30Z);
  //    @calendar returns the earlier occurrence (05:30:00Z).
  let day_2026_10_31 = @calendar.epoch_day_from_civil(2026, 10, 31).unwrap()
  let ts_2026_10_31_18z = day_2026_10_31 * 86400_000L + 18L * 3600_000L
  let day_2026_11_01 = @calendar.epoch_day_from_civil(2026, 11, 1).unwrap()
  let expected_fall_fold_utc = day_2026_11_01 * 86400_000L +
    5L * 3600_000L +
    30L * 60_000L // 2026-11-01T05:30:00Z
  let fall_due = @engine.compute_timer_due_at_ms(
    @ontology.TimerSchedule::CalendarDayCutover(
      source_ts_col="appt_at_ms",
      fixed_timezone=Some("America/New_York"),
      timezone_col=None,
      day_offset=1L,
      cutover_minute=90L, // 01:30 repeated local time
    ),
    source_ts_ms=Some(ts_2026_10_31_18z),
  )
  assert_eq(fall_due, Some(expected_fall_fold_utc))

  // 2. Real PostgreSQL 18.7 end-to-end test: Asia/Tokyo vs UTC natural day cutover + timezone_col change re-arm + fail-closed invalid tz
  @driver.with_isolated_pg_db("m03_s31_03", max_connections=4, async fn(pg) {
    let plan = s31_build_order_schema()
    let eng = @engine.Engine::open(pg, plan)

    // 2026-03-08 23:30:00Z:
    // - In UTC: civil date is 2026-03-08 -> +1 day 00:00 UTC = 2026-03-09T00:00:00Z
    // - In Asia/Tokyo (UTC+9): civil date is ALREADY 2026-03-09 (08:30 JST) -> +1 day 00:00 JST = 2026-03-10T00:00:00+09:00 = 2026-03-09T15:00:00Z!
    let appt_ts = day_2026_03_08 * 86400_000L + 23L * 3600_000L + 30L * 60_000L
    let day_2026_03_09 = @calendar.epoch_day_from_civil(2026, 3, 9).unwrap()
    let expected_utc_cutover = day_2026_03_09 * 86400_000L
    let expected_tokyo_cutover = day_2026_03_09 * 86400_000L + 15L * 3600_000L

    let _ = eng.dispatch(
      "create_order",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_tz")),
          (
            "amount",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(1000),
              scale=2,
            ),
          ),
          ("customer_id", @driver.SqlValue::Text("c_tz")),
          ("tz", @driver.SqlValue::Text("UTC")),
          ("appt_at_ms", @driver.SqlValue::Int(appt_ts)),
        ]),
        now_ms=appt_ts,
      ),
    )
    let r1 = s31_find_row(eng.read_table("s31_ord"), "o_tz")
    assert_eq(s31_row_int_opt(r1, "remind_due_ms"), Some(expected_utc_cutover))
    assert_eq(s31_row_int_opt(r1, "_timer_gen_remind_day"), Some(1L))

    // Update `timezone_col` from "UTC" -> "Asia/Tokyo": automatically re-arms with +15h cutover & bumps _timer_gen to 2!
    let _ = eng.dispatch(
      "change_tz",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_tz")),
          ("tz", @driver.SqlValue::Text("Asia/Tokyo")),
        ]),
        now_ms=appt_ts + 1000L,
      ),
    )
    let r2 = s31_find_row(eng.read_table("s31_ord"), "o_tz")
    assert_eq(
      s31_row_int_opt(r2, "remind_due_ms"),
      Some(expected_tokyo_cutover),
    )
    assert_eq(s31_row_int_opt(r2, "_timer_gen_remind_day"), Some(2L))

    // Fail-closed invalid runtime timezone rolls back entire transaction (keeps Asia/Tokyo & gen=2!)
    let r_bad_tz : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "change_tz",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("o_tz")),
            ("tz", @driver.SqlValue::Text("Not/A_Zone")),
          ]),
          now_ms=appt_ts + 2000L,
        ),
      ),
    ) catch {
      err => Err(err)
    }
    match r_bad_tz {
      Err(@engine.EngineError::InvalidParam(name="tz", ..)) => ()
      _ => fail("expected InvalidParam on invalid runtime timezone")
    }
    let r3 = s31_find_row(eng.read_table("s31_ord"), "o_tz")
    assert_eq(s31_row_str(r3, "tz"), "Asia/Tokyo")
    assert_eq(s31_row_int_opt(r3, "_timer_gen_remind_day"), Some(2L))
  })
}

///|
async test "m03_s31_04: multi-timer host independence, source_ts re-arm, stale fence skip, concurrent double-fire, disarm on state exit, and cascade+outbox firing" {
  @driver.with_isolated_pg_db("m03_s31_04", max_connections=4, async fn(pg) {
    let plan = s31_build_order_schema()
    let eng = @engine.Engine::open(pg, plan)

    let day0 = @calendar.epoch_day_from_civil(2026, 6, 1).unwrap()
    let day1 = @calendar.epoch_day_from_civil(2026, 6, 2).unwrap()
    let day2 = @calendar.epoch_day_from_civil(2026, 6, 3).unwrap()
    let created0 = day0 * 86400_000L + 10_000L
    let appt0 = day0 * 86400_000L + 12L * 3600_000L
    let appt1 = day1 * 86400_000L + 12L * 3600_000L

    // 1. Birth arms BOTH timers independently (`remind_day` -> day1 00:00Z gen=1; `pay_expire` -> created0 + 60000 gen=1)
    let _ = eng.dispatch(
      "create_order",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_mt")),
          (
            "amount",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(3000),
              scale=2,
            ),
          ),
          ("customer_id", @driver.SqlValue::Text("cust_mt")),
          ("tz", @driver.SqlValue::Text("UTC")),
          ("created_at_ms", @driver.SqlValue::Int(created0)),
          ("appt_at_ms", @driver.SqlValue::Int(appt0)),
        ]),
        now_ms=created0,
      ),
    )
    let row0 = s31_find_row(eng.read_table("s31_ord"), "o_mt")
    assert_eq(s31_row_int_opt(row0, "remind_due_ms"), Some(day1 * 86400_000L))
    assert_eq(s31_row_int_opt(row0, "_timer_gen_remind_day"), Some(1L))
    assert_eq(s31_row_int_opt(row0, "expire_due_ms"), Some(created0 + 60000L))
    assert_eq(s31_row_int_opt(row0, "_timer_gen_pay_expire"), Some(1L))

    // 2. Unrelated column update (`note`) leaves BOTH timers untouched (gen stays 1, 1)
    let _ = eng.dispatch(
      "update_note",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_mt")),
          ("note", @driver.SqlValue::Text("unrelated_edit")),
        ]),
        now_ms=created0 + 5000L,
      ),
    )
    let row1 = s31_find_row(eng.read_table("s31_ord"), "o_mt")
    assert_eq(s31_row_int_opt(row1, "_timer_gen_remind_day"), Some(1L))
    assert_eq(s31_row_int_opt(row1, "_timer_gen_pay_expire"), Some(1L))

    // 3. Reschedule `appt_at_ms` -> ONLY `remind_day` re-arms (due = day2 00:00Z, gen=2); `pay_expire` stays gen=1!
    let _ = eng.dispatch(
      "reschedule_appt",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_mt")),
          ("appt_at_ms", @driver.SqlValue::Int(appt1)),
        ]),
        now_ms=created0 + 6000L,
      ),
    )
    let row2 = s31_find_row(eng.read_table("s31_ord"), "o_mt")
    assert_eq(s31_row_int_opt(row2, "remind_due_ms"), Some(day2 * 86400_000L))
    assert_eq(s31_row_int_opt(row2, "_timer_gen_remind_day"), Some(2L))
    assert_eq(s31_row_int_opt(row2, "expire_due_ms"), Some(created0 + 60000L))
    assert_eq(s31_row_int_opt(row2, "_timer_gen_pay_expire"), Some(1L))

    // 4. Stale fence (gen=1) MUST be idempotently skipped (`StaleFenceSkipped`), even at day2!
    let stale_out = eng.fire_due_timer(
      timer_name="remind_day",
      host_id="o_mt",
      expected_gen=1L,
      now_ms=day2 * 86400_000L,
    )
    assert_eq(stale_out, @engine.TimerFireOutcome::StaleFenceSkipped)
    assert_eq(
      s31_row_str(s31_find_row(eng.read_table("s31_ord"), "o_mt"), "state"),
      "pending",
    )

    // 5. Premature firing (before new due time) with fresh gen=2 is also skipped!
    let early_out = eng.fire_due_timer(
      timer_name="remind_day",
      host_id="o_mt",
      expected_gen=2L,
      now_ms=day2 * 86400_000L - 1L,
    )
    assert_eq(early_out, @engine.TimerFireOutcome::StaleFenceSkipped)

    // 6. Scan & concurrent double-fire of `pay_expire` (gen=1) at due time -> EXACTLY 1 Fired + 1 StaleFenceSkipped,
    //    AND firing atomically cascades to `s31_log` + enqueues `orders.expired` outbox + disarms `remind_day`!
    let due_list = eng.scan_due_timers(
      timer_name="pay_expire",
      now_ms=created0 + 60000L,
    )
    assert_eq(due_list.length(), 1)
    assert_eq(due_list[0].host_id, "o_mt")
    assert_eq(due_list[0].timer_gen, 1L)

    let outcomes : Array[@engine.TimerFireOutcome?] = [None, None]
    @async.with_task_group(fn(group) {
      for idx = 0; idx < 2; idx = idx + 1 {
        let slot = idx
        group.spawn_bg(async fn() {
          outcomes[slot] = Some(
            eng.fire_due_timer(
              timer_name="pay_expire",
              host_id="o_mt",
              expected_gen=1L,
              now_ms=created0 + 60000L,
            ),
          )
        })
      }
    })
    let mut fired_cnt = 0
    let mut skipped_cnt = 0
    for o in outcomes {
      match o {
        Some(@engine.TimerFireOutcome::Fired(_)) => fired_cnt = fired_cnt + 1
        Some(@engine.TimerFireOutcome::StaleFenceSkipped) =>
          skipped_cnt = skipped_cnt + 1
        Some(@engine.TimerFireOutcome::DeferredByCausalOrder(reason~)) =>
          fail("unexpected DeferredByCausalOrder: \{reason}")
        None => fail("missing outcome")
      }
    }
    assert_eq(fired_cnt, 1)
    assert_eq(skipped_cnt, 1)

    // Verify atomic state transition, cascade birth in `s31_log`, outbox emission, and BOTH timers disarmed!
    let row3 = s31_find_row(eng.read_table("s31_ord"), "o_mt")
    assert_eq(s31_row_str(row3, "state"), "expired")
    assert_eq(s31_row_int_opt(row3, "expire_due_ms"), None)
    assert_eq(s31_row_int_opt(row3, "remind_due_ms"), None)
    assert_eq(s31_row_int_opt(row3, "_timer_gen_pay_expire"), Some(2L))
    assert_eq(s31_row_int_opt(row3, "_timer_gen_remind_day"), Some(3L))
    assert_eq(eng.read_table("s31_log").length(), 1)
    let exp_obs = eng.read_outbox_rows(topic=Some("orders.expired"))
    assert_eq(exp_obs.length(), 1)
    assert_eq(exp_obs[0].source_row_id, "o_mt")

    // 7. Leaving active_states via `cancel_order` disarms both timers and invalidates old gens
    let _ = eng.dispatch(
      "create_order",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_can")),
          (
            "amount",
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(2000),
              scale=2,
            ),
          ),
          ("customer_id", @driver.SqlValue::Text("cust_can")),
          ("created_at_ms", @driver.SqlValue::Int(created0)),
          ("appt_at_ms", @driver.SqlValue::Int(appt0)),
        ]),
        now_ms=created0,
      ),
    )
    let _ = eng.dispatch(
      "cancel_order",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("o_can"))]),
        now_ms=created0 + 100L,
      ),
    )
    let rcan = s31_find_row(eng.read_table("s31_ord"), "o_can")
    assert_eq(s31_row_int_opt(rcan, "expire_due_ms"), None)
    assert_eq(s31_row_int_opt(rcan, "remind_due_ms"), None)
    assert_eq(s31_row_int_opt(rcan, "_timer_gen_pay_expire"), Some(2L))
    assert_eq(
      eng.fire_due_timer(
        timer_name="pay_expire",
        host_id="o_can",
        expected_gen=1L,
        now_ms=created0 + 999999L,
      ),
      @engine.TimerFireOutcome::StaleFenceSkipped,
    )
  })
}

///|
fn s31_build_bulk_schema() -> @plan.CompiledPlan raise @plan.PlanError {
  let (auth_b, ent_b, (b_st, b_grp, b_ts, b_due)) = @ontology.define_entity(
    S31BulkItem::Witness,
    "s31_bulk",
    fn(m) {
      let st = m.state_col("state", states=["active", "expired"], initial_states=[
        "active",
      ])
      let grp = m.fact_string("grp")
      let ts = m.registered_timestamp("src_ts_ms", nullable=true)
      let due = m.registered_timestamp("due_at_ms", nullable=true)
      (st, grp, ts, due)
    },
  )
  let _ = b_due
  let b_birth = auth_b.export_birth(
    "bulk_born",
    body=@ontology.patch_stmt([
      @ontology.birth_state(auth_b, b_st, "active"),
      @ontology.birth_set(auth_b, b_grp, @ontology.Expr::ArgField("grp")),
      @ontology.birth_set(auth_b, b_ts, @ontology.Expr::ArgField("src_ts_ms")),
    ]),
  )
  let t_rearm = auth_b.export_transition(
    "bulk_rearm_grp",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_b, b_ts, @ontology.Expr::Param("new_ts_ms")),
    ]),
  )
  let t_exp = auth_b.export_transition(
    "bulk_expire",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_b, b_st, "expired")]),
  )
  @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s31_bulk",
      entities=[auth_b.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new("bulk_create", actions=[
          @ontology.bind_birth_action(
            "act_bulk_born",
            b_birth,
            id_expr=@ontology.Expr::ArgField("id"),
            is_batch=true,
          ),
        ]),
        @ontology.InteractionDecl::new(
          "bulk_rearm",
          params=[
            s31_param("grp", @ontology.ColumnValueType::Text),
            s31_param("new_ts_ms", @ontology.ColumnValueType::TimestampMs),
          ],
          actions=[
            @ontology.bind_action(
              "act_bulk_rearm",
              t_rearm,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="grp",
                scalar=@ontology.ScalarRef::ParamScalar("grp"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
      outboxes=[
        @ontology.OutboxDecl::new(
          name="ob_bulk",
          topic="bulk.events",
          source_entity="s31_bulk",
          trigger_on_born=true,
          payload_cols=[@ontology.project_field(b_grp)],
          max_attempts=3,
          base_backoff_ms=100L,
          max_backoff_ms=1000L,
        ),
      ],
      timers=[
        @ontology.TimerDecl::on_transition(
          name="bulk_exp",
          host=ent_b,
          due_at_col="due_at_ms",
          transition=t_exp,
          active_states=["active"],
          schedule=@ontology.TimerSchedule::DelayFromSource(
            source_ts_col="src_ts_ms",
            delay_ms=10000L,
          ),
        ),
      ],
    ),
  ])
}

///|
async test "m03_s31_05: O(1) tx_attempts, sql_count, bound_param_count & normalized_sql_templates across N, M in {1, 20, 1000} for Outbox & Timer ops" {
  @driver.with_isolated_pg_db("m03_s31_05", max_connections=4, async fn(pg) {
    let drv : &@driver.DatabaseDriver = pg
    let counting = @driver.CountingDriver::new(drv)
    let plan = s31_build_bulk_schema()
    let eng = @engine.Engine::open(counting, plan)

    let sizes : Array[Int32] = [1, 20, 1000]
    let born_snaps : Array[@driver.SqlCountSnapshot] = []
    let rearm_snaps : Array[@driver.SqlCountSnapshot] = []
    let claim_snaps : Array[@driver.SqlCountSnapshot] = []
    let fail_snaps : Array[@driver.SqlCountSnapshot] = []
    let reclaim_snaps : Array[@driver.SqlCountSnapshot] = []
    let ack_snaps : Array[@driver.SqlCountSnapshot] = []
    let scan_snaps : Array[@driver.SqlCountSnapshot] = []
    let fire_snaps : Array[@driver.SqlCountSnapshot] = []

    for m in sizes {
      // Truncate cleanly between scale runs inside the single isolated PG database
      let _ = drv.execute(
        "TRUNCATE TABLE \"s31_bulk\", \"_Outbox_\", \"_Change_\"",
        [],
      )

      // 1. Batch birth (M rows) -> OutboxEnqueueBatch + TimerRearmBatch in 1 tx
      let items : Array[Map[String, @driver.SqlValue]] = []
      for i = 0; i < m; i = i + 1 {
        items.push(
          Map([
            ("id", @driver.SqlValue::Text("b_\{m}_\{i}")),
            ("grp", @driver.SqlValue::Text("g_\{m}")),
            ("src_ts_ms", @driver.SqlValue::Int(10000L + i.to_int64())),
          ]),
        )
      }
      counting.reset()
      let _ = eng.dispatch(
        "bulk_create",
        input=@engine.DispatchInput::new(
          batch_items=Map([("act_bulk_born", items)]),
          now_ms=10000L,
        ),
      )
      born_snaps.push(counting.snapshot())

      // 2. Batch set update (M rows) -> TimerRearmBatch in 1 tx
      counting.reset()
      let _ = eng.dispatch(
        "bulk_rearm",
        input=@engine.DispatchInput::new(
          params=Map([
            ("grp", @driver.SqlValue::Text("g_\{m}")),
            ("new_ts_ms", @driver.SqlValue::Int(20000L)),
          ]),
          now_ms=15000L,
        ),
      )
      rearm_snaps.push(counting.snapshot())

      // 3. Outbox claim (M rows)
      counting.reset()
      let claimed = eng.claim_outbox_batch(
        topics=["bulk.events"],
        limit=m,
        lease_owner="w_o1",
        now_ms=16000L,
        lease_duration_ms=1000L,
      )
      assert_eq(claimed.length(), m)
      claim_snaps.push(counting.snapshot())

      // 4. Outbox fail (M rows)
      let fail_pairs : Array[(String, String)] = []
      for msg in claimed {
        fail_pairs.push((msg.id, "retry_err"))
      }
      counting.reset()
      let f_res = eng.fail_outbox(
        failures=fail_pairs,
        lease_owner="w_o1",
        now_ms=16000L,
      )
      assert_eq(f_res.length(), m)
      fail_snaps.push(counting.snapshot())

      // Re-claim (M rows) so we can measure expired lease reclaim (M rows)
      let claimed2 = eng.claim_outbox_batch(
        topics=["bulk.events"],
        limit=m,
        lease_owner="w_o2",
        now_ms=17000L,
        lease_duration_ms=500L,
      )
      assert_eq(claimed2.length(), m)

      // 5. Outbox reclaim expired leases (M rows)
      counting.reset()
      let rec_cnt = eng.reclaim_expired_outbox_leases(now_ms=18000L, limit=m)
      assert_eq(rec_cnt, m)
      reclaim_snaps.push(counting.snapshot())

      // Claim again and measure Outbox ack (M rows)
      let claimed3 = eng.claim_outbox_batch(
        topics=["bulk.events"],
        limit=m,
        lease_owner="w_o3",
        now_ms=18500L,
      )
      assert_eq(claimed3.length(), m)
      let ack_ids : Array[String] = []
      for msg in claimed3 {
        ack_ids.push(msg.id)
      }
      counting.reset()
      let ack_cnt = eng.ack_outbox(
        ids=ack_ids,
        lease_owner="w_o3",
        now_ms=18600L,
      )
      assert_eq(ack_cnt, m)
      ack_snaps.push(counting.snapshot())

      // 7. Timer due scan on table with N = m rows (tx_attempts == 0, sql_count == 1)
      counting.reset()
      let due = eng.scan_due_timers(
        timer_name="bulk_exp",
        now_ms=35000L,
        limit=m,
      )
      assert_eq(due.length(), m)
      scan_snaps.push(counting.snapshot())

      // 8. Timer fire_due_timer on table with N = m rows (1 tx, constant SQL & params)
      counting.reset()
      let fired = eng.fire_due_timer(
        timer_name="bulk_exp",
        host_id=due[0].host_id,
        expected_gen=due[0].timer_gen,
        now_ms=35000L,
      )
      match fired {
        @engine.TimerFireOutcome::Fired(_) => ()
        _ => fail("expected TimerFireOutcome::Fired")
      }
      fire_snaps.push(counting.snapshot())
    }

    fn assert_constant_o1(
      label : String,
      snaps : Array[@driver.SqlCountSnapshot],
      expected_tx : Int32,
    ) -> Unit raise {
      assert_eq(snaps.length(), 3)
      let s1 = snaps[0]
      let s20 = snaps[1]
      let s1000 = snaps[2]
      assert_eq(s1.tx_attempts, expected_tx)
      assert_eq(s20.tx_attempts, expected_tx)
      assert_eq(s1000.tx_attempts, expected_tx)
      if s1.sql_count != s20.sql_count || s20.sql_count != s1000.sql_count {
        fail(
          "\{label}: sql_count not O(1): 1=\{s1.sql_count}, 20=\{s20.sql_count}, 1000=\{s1000.sql_count}",
        )
      }
      if s1.total_bound_params != s20.total_bound_params ||
        s20.total_bound_params != s1000.total_bound_params {
        fail(
          "\{label}: total_bound_params not O(1): 1=\{s1.total_bound_params}, 20=\{s20.total_bound_params}, 1000=\{s1000.total_bound_params}",
        )
      }
      if s1.normalized_sql_templates != s20.normalized_sql_templates ||
        s20.normalized_sql_templates != s1000.normalized_sql_templates {
        fail("\{label}: normalized_sql_templates drifted across M={1,20,1000}")
      }
    }

    assert_constant_o1("bulk_born_outbox_timer", born_snaps, 1)
    assert_constant_o1("bulk_rearm_timer", rearm_snaps, 1)
    assert_constant_o1("outbox_claim_batch", claim_snaps, 1)
    assert_constant_o1("outbox_fail_batch", fail_snaps, 1)
    assert_constant_o1("outbox_reclaim_expired", reclaim_snaps, 1)
    assert_constant_o1("outbox_ack_batch", ack_snaps, 1)
    assert_constant_o1("timer_scan_due", scan_snaps, 0)
    assert_constant_o1("timer_fire_due", fire_snaps, 1)
    // Verify exact single-statement counts on core async ops
    assert_eq(claim_snaps[2].sql_count, 1)
    assert_eq(claim_snaps[2].total_bound_params, 5)
    assert_eq(ack_snaps[2].sql_count, 1)
    assert_eq(ack_snaps[2].total_bound_params, 3)
    assert_eq(fail_snaps[2].sql_count, 1)
    assert_eq(fail_snaps[2].total_bound_params, 4)
    assert_eq(reclaim_snaps[2].sql_count, 1)
    assert_eq(reclaim_snaps[2].total_bound_params, 2)
    assert_eq(scan_snaps[2].sql_count, 1)
    assert_eq(scan_snaps[2].total_bound_params, 2)
  })
}

///|
async test "m03_s31_06: 5,000-row analyzed PostgreSQL 18.7 EXPLAIN (COSTS OFF) 0 Seq Scan on Outbox claim (single & multi-topic), lease reclaim, ack/fail, and Timer scan/fence/rearm" {
  @driver.with_isolated_pg_db("m03_s31_06", max_connections=4, async fn(pg) {
    let drv : &@driver.DatabaseDriver = pg
    let plan = s31_build_order_schema()
    let eng = @engine.Engine::open(pg, plan)

    // Seed 5,000 rows in `"_Outbox_"` (mixed statuses & topics) and 5,000 rows in `"s31_ord"`
    // (mixed armed future/due timestamps and disarmed NULLs) using single PG `generate_series` inserts
    let _ = drv.execute(
      (
        #|INSERT INTO "_Outbox_" (
        #|  "tx_id", "outbox_name", "topic", "source_entity", "source_row_id",
        #|  "event_kind", "payload_json", "status", "attempts", "max_attempts",
        #|  "base_backoff_ms", "max_backoff_ms", "next_attempt_at_ms",
        #|  "lease_owner", "lease_until_ms", "created_at_ms", "updated_at_ms"
        #|)
        #|SELECT
        #|  g, 'ob_bulk',
        #|  CASE WHEN g % 5 = 0 THEN 'orders.created' WHEN g % 5 = 1 THEN 'billing.paid' ELSE 'topic_' || (g % 5) END,
        #|  's31_ord', 'ord_' || g, 'born', '{}',
        #|  CASE WHEN g <= 2500 THEN 'acked' WHEN g <= 4500 THEN 'pending' WHEN g <= 4900 THEN 'processing' ELSE 'dead_letter' END,
        #|  CASE WHEN g <= 4500 THEN 0 ELSE 1 END,
        #|  5, 500, 5000,
        #|  100000 + g * 10,
        #|  CASE WHEN g > 4500 AND g <= 4900 THEN 'w_busy' ELSE NULL END,
        #|  CASE WHEN g > 4500 AND g <= 4900 THEN 100000 + g * 10 ELSE NULL END,
        #|  100000, 100000
        #|FROM generate_series(1, 5000) AS g
      ),
      [],
    )
    let _ = drv.execute(
      (
        #|INSERT INTO "s31_ord" (
        #|  "id", "state", "amount", "customer_id", "remind_due_ms", "expire_due_ms",
        #|  "_timer_gen_remind_day", "_timer_gen_pay_expire"
        #|)
        #|SELECT
        #|  'ord_' || lpad(g::text, 5, '0'),
        #|  CASE WHEN g <= 2500 THEN 'paid' ELSE 'pending' END,
        #|  100.00,
        #|  'cust_' || g,
        #|  CASE WHEN g <= 2500 THEN NULL ELSE 500000 + g * 100 END,
        #|  CASE WHEN g <= 2500 THEN NULL ELSE 600000 + g * 100 END,
        #|  1, 1
        #|FROM generate_series(1, 5000) AS g
      ),
      [],
    )
    let _ = drv.execute("ANALYZE \"_Outbox_\"", [])
    let _ = drv.execute("ANALYZE \"s31_ord\"", [])

    // 1. OutboxClaimBatch (single topic) -> 0 Seq Scan, hits `idx__Outbox__pending_claim`
    let claim_sql = match @sql_compiler.compile_outbox_claim_batch_op() {
      @sql_compiler.SqlPlanOp::OutboxClaimBatch(sql~) => sql
      _ => ""
    }
    let exp_claim_1 = s31_explain_text(pg, claim_sql, [
      @driver.SqlValue::Text("{\"orders.created\"}"),
      @driver.SqlValue::Int(130000L),
      @driver.SqlValue::Int(10L),
      @driver.SqlValue::Text("w1"),
      @driver.SqlValue::Int(160000L),
    ])
    assert_false(exp_claim_1.contains("Seq Scan"))
    assert_true(exp_claim_1.contains("idx__Outbox__pending_claim"))

    // 2. OutboxClaimBatch (multi-topic) -> 0 Seq Scan, hits `idx__Outbox__pending_claim`
    let exp_claim_multi = s31_explain_text(pg, claim_sql, [
      @driver.SqlValue::Text("{\"orders.created\",\"billing.paid\"}"),
      @driver.SqlValue::Int(130000L),
      @driver.SqlValue::Int(10L),
      @driver.SqlValue::Text("w1"),
      @driver.SqlValue::Int(160000L),
    ])
    assert_false(exp_claim_multi.contains("Seq Scan"))
    assert_true(exp_claim_multi.contains("idx__Outbox__pending_claim"))

    // 3. OutboxReclaimExpiredLeases -> 0 Seq Scan, hits `idx__Outbox__processing_lease`
    let reclaim_sql = match
      @sql_compiler.compile_outbox_reclaim_expired_leases_op() {
      @sql_compiler.SqlPlanOp::OutboxReclaimExpiredLeases(sql~) => sql
      _ => ""
    }
    let exp_reclaim = s31_explain_text(pg, reclaim_sql, [
      @driver.SqlValue::Int(146000L),
      @driver.SqlValue::Int(20L),
    ])
    assert_false(exp_reclaim.contains("Seq Scan"))
    assert_true(exp_reclaim.contains("idx__Outbox__processing_lease"))

    // 4. OutboxAckBatch & OutboxFailBatch -> 0 Seq Scan, hit `_Outbox__pkey`
    let ack_sql = match @sql_compiler.compile_outbox_ack_batch_op() {
      @sql_compiler.SqlPlanOp::OutboxAckBatch(sql~) => sql
      _ => ""
    }
    let exp_ack = s31_explain_text(pg, ack_sql, [
      @driver.SqlValue::Text("{\"ob_00000000000000004600\"}"),
      @driver.SqlValue::Text("w_busy"),
      @driver.SqlValue::Int(150000L),
    ])
    assert_false(exp_ack.contains("Seq Scan"))

    let fail_sql = match @sql_compiler.compile_outbox_fail_batch_op() {
      @sql_compiler.SqlPlanOp::OutboxFailBatch(sql~) => sql
      _ => ""
    }
    let exp_fail = s31_explain_text(pg, fail_sql, [
      @driver.SqlValue::Text("{\"ob_00000000000000004600\"}"),
      @driver.SqlValue::Text("{\"err\"}"),
      @driver.SqlValue::Text("w_busy"),
      @driver.SqlValue::Int(150000L),
    ])
    assert_false(exp_fail.contains("Seq Scan"))

    // 5. TimerScanDue for BOTH host timers -> 0 Seq Scan, hit their respective partial composite indexes!
    for tm in eng.plan().timers() {
      let scan_sql = match @sql_compiler.compile_timer_scan_due_op(tm) {
        @sql_compiler.SqlPlanOp::TimerScanDue(sql~, ..) => sql
        _ => ""
      }
      let exp_scan = s31_explain_text(pg, scan_sql, [
        @driver.SqlValue::Int(800000L),
        @driver.SqlValue::Int(25L),
      ])
      assert_false(exp_scan.contains("Seq Scan"))
      assert_true(exp_scan.contains("idx_s31_ord_timer_\{tm.name}_due"))

      // 6. TimerFenceLockCheck & TimerRearmBatch -> 0 Seq Scan (PK Index Scan)
      let fence_sql = match
        @sql_compiler.compile_timer_fence_lock_check_op(tm) {
        @sql_compiler.SqlPlanOp::TimerFenceLockCheck(sql~, ..) => sql
        _ => ""
      }
      let exp_fence = s31_explain_text(pg, fence_sql, [
        @driver.SqlValue::Text("ord_03000"),
        @driver.SqlValue::Int(1L),
        @driver.SqlValue::Int(999999L),
      ])
      assert_false(exp_fence.contains("Seq Scan"))

      let rearm_sql = match @sql_compiler.compile_timer_rearm_batch_op(tm) {
        @sql_compiler.SqlPlanOp::TimerRearmBatch(sql~, ..) => sql
        _ => ""
      }
      let exp_rearm = s31_explain_text(pg, rearm_sql, [
        @driver.SqlValue::Text("{\"ord_03000\",\"ord_03001\"}"),
        @driver.SqlValue::Text("{900000,900100}"),
      ])
      assert_false(exp_rearm.contains("Seq Scan"))
    }
  })
}

///|
enum S31DirectHost {
  Witness
}

///|
async test "m03_s31_07: DirectDueCol timer with target_interaction binding + non-blocking cross-topic SKIP LOCKED under active open tx" {
  @driver.with_isolated_pg_db("m03_s31_07", max_connections=4, async fn(pg) {
    let drv : &@driver.DatabaseDriver = pg
    let (auth_h, _ent_h, (h_st, h_note, h_due)) = @ontology.define_entity(
      S31DirectHost::Witness,
      "s31_direct",
      fn(m) {
        let st = m.state_col("state", states=["open", "timed_out"], initial_states=[
          "open",
        ])
        let note = m.registered_string("note", nullable=true)
        let due = m.registered_timestamp("deadline_ms", nullable=true)
        (st, note, due)
      },
    )
    let b_open = auth_h.export_birth(
      "open_host",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_h, h_st, "open"),
        @ontology.birth_set(auth_h, h_note, @ontology.Expr::Param("note")),
        @ontology.birth_set(auth_h, h_due, @ontology.Expr::Param("deadline_ms")),
      ]),
    )
    let t_edit_note = auth_h.export_transition(
      "edit_note",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_h, h_note, @ontology.Expr::Param("note")),
      ]),
    )
    let t_extend = auth_h.export_transition(
      "extend_deadline",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_h, h_due, @ontology.Expr::Param("deadline_ms")),
      ]),
    )
    let t_timeout = auth_h.export_transition(
      "do_timeout",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_h, h_st, "timed_out"),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s31_direct",
        entities=[auth_h.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "open_host",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("note", @ontology.ColumnValueType::Text, required=false),
              s31_param(
                "deadline_ms",
                @ontology.ColumnValueType::TimestampMs,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_open",
                b_open,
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
                "act_note",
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
            "extend_deadline",
            params=[
              s31_param("id", @ontology.ColumnValueType::Text),
              s31_param("deadline_ms", @ontology.ColumnValueType::TimestampMs),
            ],
            actions=[
              @ontology.bind_action(
                "act_ext",
                t_extend,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "timeout_inter",
            params=[s31_param("host_pk", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "do_timeout",
                t_timeout,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("host_pk"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        outboxes=[
          @ontology.OutboxDecl::new(
            name="ob_open",
            topic="direct.open",
            source_entity="s31_direct",
            trigger_on_born=true,
            payload_cols=[@ontology.project_field(h_note)],
          ),
          @ontology.OutboxDecl::new(
            name="ob_timeout",
            topic="direct.timeout",
            source_entity="s31_direct",
            trigger_state=Some("timed_out"),
            payload_cols=[@ontology.project_field(h_note)],
          ),
        ],
        timers=[
          @ontology.TimerDecl::new(
            name="direct_deadline",
            host_entity="s31_direct",
            due_at_col="deadline_ms",
            active_states=["open"],
            schedule=@ontology.TimerSchedule::DirectDueCol,
            target_transition_name="do_timeout",
            target_interaction=Some("timeout_inter"),
            host_id_param="host_pk",
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)

    // 1. Birth arms DirectDueCol timer (gen=1)
    let _ = eng.dispatch(
      "open_host",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("note", @driver.SqlValue::Text("n0")),
          ("deadline_ms", @driver.SqlValue::Int(5000L)),
        ]),
        now_ms=1000L,
      ),
    )
    let r0 = s31_find_row(eng.read_table("s31_direct"), "d1")
    assert_eq(s31_row_int_opt(r0, "deadline_ms"), Some(5000L))
    assert_eq(s31_row_int_opt(r0, "_timer_gen_direct_deadline"), Some(1L))

    // 2. Unrelated note edit does NOT bump _timer_gen
    let _ = eng.dispatch(
      "edit_note",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("note", @driver.SqlValue::Text("n1")),
        ]),
        now_ms=2000L,
      ),
    )
    assert_eq(
      s31_row_int_opt(
        s31_find_row(eng.read_table("s31_direct"), "d1"),
        "_timer_gen_direct_deadline",
      ),
      Some(1L),
    )

    // 3. Extending deadline_ms re-arms and bumps _timer_gen -> 2
    let _ = eng.dispatch(
      "extend_deadline",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("deadline_ms", @driver.SqlValue::Int(9000L)),
        ]),
        now_ms=3000L,
      ),
    )
    let r2 = s31_find_row(eng.read_table("s31_direct"), "d1")
    assert_eq(s31_row_int_opt(r2, "deadline_ms"), Some(9000L))
    assert_eq(s31_row_int_opt(r2, "_timer_gen_direct_deadline"), Some(2L))

    // 4. Stale gen=1 skipped; fresh gen=2 fires `timeout_inter`!
    assert_eq(
      eng.fire_due_timer(
        timer_name="direct_deadline",
        host_id="d1",
        expected_gen=1L,
        now_ms=9500L,
      ),
      @engine.TimerFireOutcome::StaleFenceSkipped,
    )
    match
      eng.fire_due_timer(
        timer_name="direct_deadline",
        host_id="d1",
        expected_gen=2L,
        now_ms=9500L,
      ) {
      @engine.TimerFireOutcome::Fired(_) => ()
      @engine.TimerFireOutcome::StaleFenceSkipped =>
        fail("expected DirectDueCol timer to fire with gen=2")
      @engine.TimerFireOutcome::DeferredByCausalOrder(reason~) =>
        fail("unexpected DeferredByCausalOrder: \{reason}")
    }
    let r3 = s31_find_row(eng.read_table("s31_direct"), "d1")
    assert_eq(s31_row_str(r3, "state"), "timed_out")
    assert_eq(s31_row_int_opt(r3, "deadline_ms"), None)

    // 5. Prove zero cross-topic global serial lock: hold an uncommitted row lock on `direct.open`
    //    while another connection immediately claims `direct.timeout` without blocking!
    let tx_hold = drv.begin_transaction(@driver.IsolationLevel::ReadCommitted)
    let _ = tx_hold.query(
      "SELECT \"id\" FROM \"_Outbox_\" WHERE \"topic\" = 'direct.open' FOR UPDATE",
      [],
    )
    let other_topic_batch = eng.claim_outbox_batch(
      topics=["direct.timeout"],
      limit=5,
      lease_owner="w_nonblock",
      now_ms=10000L,
    )
    assert_eq(other_topic_batch.length(), 1)
    assert_eq(other_topic_batch[0].topic, "direct.timeout")
    drv.rollback(tx_hold)
  })
}
