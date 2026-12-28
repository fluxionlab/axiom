///|
/// Regression test suite for `DEF-C37-01` and `DEF-C37-02` (`M-03 / S3.2`, `c=38`):
/// 1. `def_c37_01_a`: Default `(causal_root_entity=None, causal_root_col=None)` multi-timer host
///    strictly enforces 5-tuple total order (`T1@100 < T2@120` at `now=130` and same-ms `100 == 100`
///    `timer_name COLLATE "C"` tie-break).
/// 2. `def_c37_01_b`: Parent default `(None, None)` timer + Child explicit `(Some(parent), Some(fk))`
///    timer symmetric 5-tuple arbitration, PLUS `(None, Some(full_key_col))` multi-row 5-tuple symmetry
///    (covering all 6 `(causal_root_entity, causal_root_col)` combinations).
/// 3. `def_c37_02_a`: Dual-connection PG 18.7 `SERIALIZABLE` `40001` contention on `"_CausalRoot_"`
///    with deterministic `pg_locks` barrier for BOTH `mark_external_receipt_manual_review` AND
///    `dismiss_external_receipt` (proving `saw_40001 == true` automatic retry and zero crash).
/// 4. `def_c37_02_b`: Terminal-state immutability guards (`settled` cannot regress to
///    `failed_manual_review` or `dismissed`; `dismissed` cannot regress to `failed_manual_review`;
///    duplicate `dismiss` is idempotent) AND zero pre-tx TOCTOU redaction on `dismiss_external_receipt`.

///|
enum C37Parent {
  Witness
}

///|
enum C37Child {
  Witness
}

///|
enum C37FullKeyHost {
  Witness
}

///|
fn c37_build_default_root_schema() -> @plan.CompiledPlan raise @plan.PlanError {
  let (auth_p, ent_p, (p_st, p_d1, p_d2)) = @ontology.define_entity(
    C37Parent::Witness,
    "c37_parent",
    fn(m) {
      let st = m.state_col("state", states=["open", "reminded", "expired"], initial_states=[
        "open",
      ])
      let d1 = m.registered_timestamp("d1_ms", nullable=true)
      let d2 = m.registered_timestamp("d2_ms", nullable=true)
      (st, d1, d2)
    },
  )
  let (auth_c, ent_c, (c_st, c_pid, c_due)) = @ontology.define_entity(
    C37Child::Witness,
    "c37_child",
    fn(m) {
      let st = m.state_col("state", states=["open", "closed"], initial_states=[
        "open",
      ])
      let pid = m.fact_string("parent_id")
      let due = m.registered_timestamp("c_due_ms", nullable=true)
      (st, pid, due)
    },
  )
  let (auth_f, ent_f, (f_st, f_rk, f_due)) = @ontology.define_entity(
    C37FullKeyHost::Witness,
    "c37_fullkey",
    fn(m) {
      let st = m.state_col("state", states=["open", "done"], initial_states=[
        "open",
      ])
      let rk = m.fact_string("root_key")
      let due = m.registered_timestamp("f_due_ms", nullable=true)
      (st, rk, due)
    },
  )
  let _ = (c_pid, f_rk)

  let b_p = auth_p.export_birth(
    "create_parent",
    body=@ontology.patch_stmt([
      @ontology.birth_state(auth_p, p_st, "open"),
      @ontology.birth_set(auth_p, p_d1, @ontology.Expr::Param("d1_ms")),
      @ontology.birth_set(auth_p, p_d2, @ontology.Expr::Param("d2_ms")),
    ]),
  )
  let b_c = auth_c.export_birth(
    "create_child",
    body=@ontology.patch_stmt([
      @ontology.birth_state(auth_c, c_st, "open"),
      @ontology.birth_set(auth_c, c_pid, @ontology.Expr::Param("parent_id")),
      @ontology.birth_set(auth_c, c_due, @ontology.Expr::Param("c_due_ms")),
    ]),
  )
  let b_f = auth_f.export_birth(
    "create_fullkey",
    body=@ontology.patch_stmt([
      @ontology.birth_state(auth_f, f_st, "open"),
      @ontology.birth_set(auth_f, f_rk, @ontology.Expr::Param("root_key")),
      @ontology.birth_set(auth_f, f_due, @ontology.Expr::Param("f_due_ms")),
    ]),
  )
  let tr_p_rem = auth_p.export_transition(
    "p_remind",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_p, p_st, "reminded")]),
  )
  let tr_p_exp = auth_p.export_transition(
    "p_expire",
    from_states=Some(["open", "reminded"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_p, p_st, "expired")]),
  )
  let tr_c_close = auth_c.export_transition(
    "c_close",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_c, c_st, "closed")]),
  )
  let tr_f_done = auth_f.export_transition(
    "f_done",
    from_states=Some(["open"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_f, f_st, "done")]),
  )

  let p_id = s32_param("id", @ontology.ColumnValueType::Text)
  @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_c37_def",
      entities=[auth_p.build_spec(), auth_c.build_spec(), auth_f.build_spec()],
      interactions=[
        @ontology.InteractionDecl::new(
          "create_parent",
          params=[
            p_id,
            s32_param(
              "d1_ms",
              @ontology.ColumnValueType::TimestampMs,
              required=false,
            ),
            s32_param(
              "d2_ms",
              @ontology.ColumnValueType::TimestampMs,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_bp",
              b_p,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "create_child",
          params=[
            p_id,
            s32_param("parent_id", @ontology.ColumnValueType::Text),
            s32_param(
              "c_due_ms",
              @ontology.ColumnValueType::TimestampMs,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_bc",
              b_c,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "create_fullkey",
          params=[
            p_id,
            s32_param("root_key", @ontology.ColumnValueType::Text),
            s32_param(
              "f_due_ms",
              @ontology.ColumnValueType::TimestampMs,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_bf",
              b_f,
              id_expr=@ontology.Expr::Param("id"),
            ),
          ],
        ),
      ],
      timers=[
        // BOTH parent timers intentionally use default `causal_root_entity=None, causal_root_col=None`!
        @ontology.TimerDecl::on_transition(
          name="t_a_rem",
          host=ent_p,
          due_at_col="d1_ms",
          transition=tr_p_rem,
          active_states=["open"],
          schedule=@ontology.TimerSchedule::DirectDueCol,
        ),
        @ontology.TimerDecl::on_transition(
          name="t_b_exp",
          host=ent_p,
          due_at_col="d2_ms",
          transition=tr_p_exp,
          active_states=["open", "reminded"],
          schedule=@ontology.TimerSchedule::DirectDueCol,
        ),
        // Child explicitly attaches to parent's default causal root `c37_parent:<parent_id>`
        @ontology.TimerDecl::on_transition(
          name="t_child_exp",
          host=ent_c,
          due_at_col="c_due_ms",
          transition=tr_c_close,
          active_states=["open"],
          schedule=@ontology.TimerSchedule::DirectDueCol,
          causal_root_entity=Some("c37_parent"),
          causal_root_col=Some("parent_id"),
        ),
        // Combination #6: `causal_root_entity=None, causal_root_col=Some("root_key")` (full causal_root_key string)
        @ontology.TimerDecl::on_transition(
          name="t_fk_done",
          host=ent_f,
          due_at_col="f_due_ms",
          transition=tr_f_done,
          active_states=["open"],
          schedule=@ontology.TimerSchedule::DirectDueCol,
          causal_root_col=Some("root_key"),
        ),
      ],
    ),
  ])
}

///|
async test "def_c37_01_a: default (None, None) multi-timer host enforces 5-tuple order (T1@100 < T2@120 and same-ms tie-break)" {
  @driver.with_isolated_pg_db("def_c37_01_a", max_connections=4, async fn(pg) {
    let eng = @engine.Engine::open(pg, c37_build_default_root_schema())

    // 1. T1@100 < T2@120 on default-root host p1 at now=130 -> T2 MUST defer to T1!
    let _ = eng.dispatch(
      "create_parent",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("p1")),
          ("d1_ms", @driver.SqlValue::Int(100L)),
          ("d2_ms", @driver.SqlValue::Int(120L)),
        ]),
        now_ms=50L,
      ),
    )
    match
      eng.fire_due_timer(
        timer_name="t_b_exp",
        host_id="p1",
        expected_gen=1L,
        now_ms=130L,
      ) {
      @engine.TimerFireOutcome::DeferredByCausalOrder(reason~) =>
        assert_true(reason.contains("t_a_rem@100"))
      _ =>
        fail(
          "DEF-C37-01(1a): default timer t_b_exp@120 must defer to earlier default timer t_a_rem@100",
        )
    }
    assert_true(
      eng.fire_due_timer(
        timer_name="t_a_rem",
        host_id="p1",
        expected_gen=1L,
        now_ms=130L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_exp",
        host_id="p1",
        expected_gen=1L,
        now_ms=130L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )

    // 2. Same-ms 100 == 100 tie-break on default-root host p2 -> t_b_exp MUST defer to t_a_rem!
    let _ = eng.dispatch(
      "create_parent",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("p2")),
          ("d1_ms", @driver.SqlValue::Int(100L)),
          ("d2_ms", @driver.SqlValue::Int(100L)),
        ]),
        now_ms=50L,
      ),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_exp",
        host_id="p2",
        expected_gen=1L,
        now_ms=100L,
      )
      is @engine.TimerFireOutcome::DeferredByCausalOrder(..),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="t_a_rem",
        host_id="p2",
        expected_gen=1L,
        now_ms=100L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
  })
}

///|
async test "def_c37_01_b: parent default (None, None) + child explicit (Some, Some) cross-entity & (None, Some(full_key)) symmetry" {
  @driver.with_isolated_pg_db("def_c37_01_b", max_connections=4, async fn(pg) {
    let eng = @engine.Engine::open(pg, c37_build_default_root_schema())

    // 1. Parent default timer `t_b_exp@120` vs Child explicit timer `t_child_exp@100` on root `c37_parent:p_cross`
    let _ = eng.dispatch(
      "create_parent",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("p_cross")),
          ("d2_ms", @driver.SqlValue::Int(120L)),
        ]),
        now_ms=50L,
      ),
    )
    let _ = eng.dispatch(
      "create_child",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("ch_1")),
          ("parent_id", @driver.SqlValue::Text("p_cross")),
          ("c_due_ms", @driver.SqlValue::Int(100L)),
        ]),
        now_ms=50L,
      ),
    )
    match
      eng.fire_due_timer(
        timer_name="t_b_exp",
        host_id="p_cross",
        expected_gen=1L,
        now_ms=130L,
      ) {
      @engine.TimerFireOutcome::DeferredByCausalOrder(reason~) =>
        assert_true(reason.contains("c37_child:ch_1:t_child_exp@100"))
      _ =>
        fail(
          "DEF-C37-01(1b): parent default t_b_exp@120 must defer to earlier child t_child_exp@100",
        )
    }
    assert_true(
      eng.fire_due_timer(
        timer_name="t_child_exp",
        host_id="ch_1",
        expected_gen=1L,
        now_ms=130L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_exp",
        host_id="p_cross",
        expected_gen=1L,
        now_ms=130L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )

    // 2. Combination #6 (`causal_root_entity=None, causal_root_col=Some("root_key")`) with custom key (no colon):
    //    row `fk_b@100` MUST defer to `fk_a@100` by `host_id COLLATE "C" ASC`!
    let _ = eng.dispatch(
      "create_fullkey",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("fk_a")),
          ("root_key", @driver.SqlValue::Text("custom_root_alpha")),
          ("f_due_ms", @driver.SqlValue::Int(100L)),
        ]),
        now_ms=50L,
      ),
    )
    let _ = eng.dispatch(
      "create_fullkey",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("fk_b")),
          ("root_key", @driver.SqlValue::Text("custom_root_alpha")),
          ("f_due_ms", @driver.SqlValue::Int(100L)),
        ]),
        now_ms=50L,
      ),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="t_fk_done",
        host_id="fk_b",
        expected_gen=1L,
        now_ms=100L,
      )
      is @engine.TimerFireOutcome::DeferredByCausalOrder(..),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="t_fk_done",
        host_id="fk_a",
        expected_gen=1L,
        now_ms=100L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
    assert_true(
      eng.fire_due_timer(
        timer_name="t_fk_done",
        host_id="fk_b",
        expected_gen=1L,
        now_ms=100L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )
  })
}

///|
async test "def_c37_02_a: mark_external_receipt_manual_review and dismiss_external_receipt retry PG 18.7 SERIALIZABLE 40001 cleanly" {
  @driver.with_isolated_pg_db("def_c37_02_a", max_connections=4, async fn(pg) {
    let drv : &@driver.DatabaseDriver = pg
    let (wrapped, obs) = S32WrappedDriver::new(drv)
    let eng = @engine.Engine::open(wrapped, c37_build_default_root_schema())

    let r1 = eng.ingest_external_receipt(
      port_name="pgw",
      correlation_key="c37_40001",
      causal_root_key="c37_parent:p_40001",
      received_at_ms=100L,
      payload_json="{\"pii\":\"secret_email@example.com\",\"ok\":1}",
      unattributed_personal_fields=["pii"],
    )
    let anchor_sql = match
      @sql_compiler.compile_causal_root_anchor_upsert_op() {
      @sql_compiler.SqlPlanOp::CausalRootAnchorUpsert(sql~) => sql
      _ => ""
    }

    // 1. Concurrent 40001 contention on `mark_external_receipt_manual_review`
    let tx_hold1 = drv.begin_transaction(@driver.IsolationLevel::Serializable)
    let _ = tx_hold1.execute(anchor_sql, [
      @driver.SqlValue::Text("c37_parent:p_40001"),
    ])
    obs.saw_40001 = false
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        eng.mark_external_receipt_manual_review(
          receipt_id=r1.id,
          reason="manual_check",
          now_ms=150L,
        )
      })
      group.spawn_bg(async fn() {
        let mut waiting = false
        for _i = 0; _i < 200; _i = _i + 1 {
          let w = drv.query(
            "SELECT count(*) FROM pg_locks l JOIN pg_stat_activity a ON a.pid = l.pid WHERE a.datname = current_database() AND l.granted = false",
            [],
          )
          let cnt = match w[0].get_at(0) {
            Some(@driver.SqlValue::Int(n)) => n
            _ => 0L
          }
          if cnt >= 1L {
            waiting = true
            break
          }
          @async.sleep(5)
        }
        assert_true(waiting)
        drv.commit(tx_hold1)
      })
    })
    assert_true(obs.saw_40001)
    let rows_after_mr = eng.read_external_receipts(
      causal_root_key=Some("c37_parent:p_40001"),
    )
    assert_eq(
      rows_after_mr[0].status,
      @engine.ReceiptStatus::FailedManualReview,
    )

    // 2. Concurrent 40001 contention + in-tx payload update (TOCTOU test) on `dismiss_external_receipt`!
    let tx_hold2 = drv.begin_transaction(@driver.IsolationLevel::Serializable)
    let _ = tx_hold2.execute(anchor_sql, [
      @driver.SqlValue::Text("c37_parent:p_40001"),
    ])
    obs.saw_40001 = false
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        eng.dismiss_external_receipt(receipt_id=r1.id, now_ms=200L)
      })
      group.spawn_bg(async fn() {
        let mut waiting = false
        for _i = 0; _i < 200; _i = _i + 1 {
          let w = drv.query(
            "SELECT count(*) FROM pg_locks l JOIN pg_stat_activity a ON a.pid = l.pid WHERE a.datname = current_database() AND l.granted = false",
            [],
          )
          let cnt = match w[0].get_at(0) {
            Some(@driver.SqlValue::Int(n)) => n
            _ => 0L
          }
          if cnt >= 1L {
            waiting = true
            break
          }
          @async.sleep(5)
        }
        assert_true(waiting)
        // Concurrently add another unattributed PII field BEFORE tx_hold2 commits:
        // proves `dismiss_external_receipt` reads fresh payload inside tx (zero pre-tx TOCTOU)!
        let _ = tx_hold2.execute(
          "UPDATE \"_ExternalReceipt_\" SET \"payload_json\" = '{\"keep\":true,\"phone\":\"+81-999-0000\",\"pii\":\"secret_email@example.com\"}', \"unattributed_personal_fields\" = '[\"pii\",\"phone\"]' WHERE \"id\" = $1::text",
          [@driver.SqlValue::Text(r1.id)],
        )
        drv.commit(tx_hold2)
      })
    })
    assert_true(obs.saw_40001)
    let rows_after_dism = eng.read_external_receipts(
      causal_root_key=Some("c37_parent:p_40001"),
    )
    assert_eq(rows_after_dism[0].status, @engine.ReceiptStatus::Dismissed)
    assert_false(rows_after_dism[0].payload_json.contains("secret_email"))
    assert_false(rows_after_dism[0].payload_json.contains("+81-999-0000"))
    assert_true(rows_after_dism[0].payload_json.contains("\"keep\":true"))
  })
}

///|
async test "def_c37_02_b: settled and dismissed receipts enforce strict terminal-state immutability guards" {
  @driver.with_isolated_pg_db("def_c37_02_b", max_connections=4, async fn(pg) {
    let eng = @engine.Engine::open(pg, c37_build_default_root_schema())

    // 1. Settled receipt MUST reject BOTH `mark_external_receipt_manual_review` AND `dismiss_external_receipt`
    let _ = eng.dispatch(
      "create_parent",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("p_term")),
          ("d2_ms", @driver.SqlValue::Int(200L)),
        ]),
        now_ms=50L,
      ),
    )
    let r_set = eng.ingest_external_receipt(
      port_name="pgw",
      correlation_key="p_term",
      causal_root_key="c37_parent:p_term",
      received_at_ms=100L,
      payload_json="{\"ok\":1}",
    )
    assert_true(
      eng.settle_external_receipt(receipt_id=r_set.id, now_ms=100L)
      is @engine.ReceiptSettleOutcome::Settled(..),
    )

    let mr_res : Result[Unit, @engine.EngineError] = try {
      eng.mark_external_receipt_manual_review(
        receipt_id=r_set.id,
        reason="late_attempt",
        now_ms=150L,
      )
      Ok(())
    } catch {
      err => Err(err)
    }
    assert_eq(
      mr_res,
      Err(@engine.EngineError::Refused(code="RECEIPT_ALREADY_SETTLED")),
    )

    let dism_res : Result[Unit, @engine.EngineError] = try {
      eng.dismiss_external_receipt(receipt_id=r_set.id, now_ms=160L)
      Ok(())
    } catch {
      err => Err(err)
    }
    assert_eq(
      dism_res,
      Err(@engine.EngineError::Refused(code="RECEIPT_ALREADY_SETTLED")),
    )

    // Status remains `Settled` and does NOT re-block `t_b_exp@200`!
    let r_chk = eng.read_external_receipts(
      causal_root_key=Some("c37_parent:p_term"),
    )
    assert_eq(r_chk[0].status, @engine.ReceiptStatus::Settled)
    assert_true(
      eng.fire_due_timer(
        timer_name="t_b_exp",
        host_id="p_term",
        expected_gen=1L,
        now_ms=250L,
      )
      is @engine.TimerFireOutcome::Fired(_),
    )

    // 2. Dismissed receipt MUST reject `mark_external_receipt_manual_review`, and repeated `dismiss` is idempotent!
    let r_d = eng.ingest_external_receipt(
      port_name="pgw",
      correlation_key="p_dism",
      causal_root_key="c37_parent:p_dism",
      received_at_ms=100L,
      payload_json="{\"keep\":42,\"pii\":\"dropme\"}",
      unattributed_personal_fields=["pii"],
      initial_manual_review_reason=Some("bad"),
    )
    eng.dismiss_external_receipt(receipt_id=r_d.id, now_ms=120L)
    let mr_after_dism : Result[Unit, @engine.EngineError] = try {
      eng.mark_external_receipt_manual_review(
        receipt_id=r_d.id,
        reason="reopen_attempt",
        now_ms=130L,
      )
      Ok(())
    } catch {
      err => Err(err)
    }
    assert_eq(
      mr_after_dism,
      Err(@engine.EngineError::Refused(code="RECEIPT_ALREADY_DISMISSED")),
    )
    // Repeated dismiss succeeds idempotently without disturbing payload
    eng.dismiss_external_receipt(receipt_id=r_d.id, now_ms=140L)
    let r_d_chk = eng.read_external_receipts(
      causal_root_key=Some("c37_parent:p_dism"),
    )
    assert_eq(r_d_chk[0].status, @engine.ReceiptStatus::Dismissed)
    assert_true(r_d_chk[0].payload_json.contains("\"keep\":42"))
    assert_false(r_d_chk[0].payload_json.contains("dropme"))
  })
}
