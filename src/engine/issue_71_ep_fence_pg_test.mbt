///|
/// PostgreSQL 18.7 dual-target (`native` + `js`) regression tests for issue #71:
/// Physical delete + same-PK recreate of an `ExternalProcess` host MUST allocate
/// a strictly greater monotonic `attempt_fence` above historical `_ExternalProcessAttempt_`
/// rows instead of resetting `0 -> 1` and colliding on `op_idempotency_key`.
///
/// Covers:
/// (a) Settled attempt -> physical delete -> same-PK recreate: new attempt armed with fence=2,
///     distinct `op_idempotency_key`, zombie fence=1 settlement rejected (`StaleAttemptIgnored`),
///     legitimate fence=2 settlement applied.
/// (b) Pending & processing attempts -> physical delete (`host_deleted`) -> repeated same-PK
///     recreates (gen 1 -> gen 2 -> gen 3): fences advance 1 -> 2 -> 3 monotonically.
/// (c) Same-transaction physical delete + same-PK recreate: old attempt terminated as
///     `host_deleted` AND new attempt armed with fence=2 in the same transaction.
/// (d) Late-success compensation (`compensation_process_name`) across delete + same-PK recreate:
///     both primary and compensation fences advance monotonically with fresh idempotency keys.
/// (e) 5,000-row ANALYZEd `EXPLAIN (FORMAT JSON)` verification: `0 Seq Scan` and explicit
///     use of `idx__ExternalProcessAttempt__host_fence`.

///|
priv enum Issue71PgJob {
  Witness
}

///|
fn i71_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
async test "issue_71_pg: physical delete and same-PK recreate monotonically bumps EP fence and arms fresh attempt" {
  @driver.with_isolated_pg_db("issue71_ep_fence", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_j, _ent_j, (j_st, j_payload, j_comp_note)) = @ontology.define_entity(
      Issue71PgJob::Witness,
      "i71_job",
      fn(m) {
        let st = m.state_col(
          "state",
          states=["queued", "done", "cancelled", "compensated"],
          initial_states=["queued"],
        )
        let payload = m.registered_string("payload")
        let comp_note = m.registered_string("comp_note", nullable=true)
        (st, payload, comp_note)
      },
    )

    let b_job = auth_j.export_birth(
      "b_job",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_j, j_st, "queued"),
        @ontology.birth_set(auth_j, j_payload, @ontology.Expr::Param("payload")),
      ]),
    )
    let tr_ok = auth_j.export_transition(
      "tr_ok",
      from_states=Some(["queued"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_j, j_st, "done")]),
    )
    let tr_cancel = auth_j.export_transition(
      "tr_cancel",
      from_states=Some(["queued"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_j, j_st, "cancelled"),
      ]),
    )
    let tr_late_comp = auth_j.export_transition(
      "tr_late_comp",
      from_states=Some(["cancelled"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_j, j_st, "compensated"),
        @ontology.patch_set(
          auth_j,
          j_comp_note,
          @ontology.Expr::LitString("refund_armed"),
        ),
      ]),
    )
    let tr_del = auth_j.export_transition(
      "tr_del",
      body=@ontology.delete_stmt(auth_j),
    )

    let match_id = @ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("id"),
      extra_filter=None,
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "i71_mod",
        entities=[auth_j.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_job",
            params=[
              i71_param("id", @ontology.ColumnValueType::Text),
              i71_param("payload", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ac_create",
                b_job,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "on_job_ok",
            params=[i71_param("id", @ontology.ColumnValueType::Text)],
            actions=[@ontology.bind_action("au_ok", tr_ok, match_spec=match_id)],
          ),
          @ontology.InteractionDecl::new(
            "cancel_job",
            params=[i71_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("au_cancel", tr_cancel, match_spec=match_id),
            ],
          ),
          @ontology.InteractionDecl::new(
            "on_job_late_comp",
            params=[i71_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action(
                "au_late_comp",
                tr_late_comp,
                match_spec=match_id,
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "delete_job",
            params=[i71_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("ad_del", tr_del, match_spec=match_id),
            ],
          ),
          @ontology.InteractionDecl::new(
            "replace_job_same_tx",
            params=[
              i71_param("id", @ontology.ColumnValueType::Text),
              i71_param("payload", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_action(
                "ad_rep_del",
                tr_del,
                match_spec=match_id,
                order=Some(@ontology.OrderSpec::ConstOrder(1)),
              ),
              @ontology.bind_birth_action(
                "ac_rep_birth",
                b_job,
                id_expr=@ontology.Expr::Param("id"),
                order=Some(@ontology.OrderSpec::ConstOrder(2)),
              ),
            ],
          ),
        ],
        external_processes=[
          @ontology.ExternalProcessDecl::new(
            name="ep71_run",
            host_entity="i71_job",
            trigger_on_born=true,
            trigger_state=Some("queued"),
            input_cols=[@ontology.project_field(j_payload)],
            idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
            timeout_ms=10000L,
            max_attempts=3,
            base_backoff_ms=500L,
            max_backoff_ms=5000L,
            on_success_interaction=Some("on_job_ok"),
            host_id_param="id",
            active_states=["queued"],
            late_success_host_states=["cancelled"],
            compensation_kind=Some("auto_refund"),
            compensation_process_name=Some("ep71_refund"),
            on_late_success_interaction=Some("on_job_late_comp"),
          ),
          @ontology.ExternalProcessDecl::new(
            name="ep71_refund",
            host_entity="i71_job",
            input_cols=[@ontology.project_field(j_payload)],
            idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
            timeout_ms=10000L,
            max_attempts=3,
            base_backoff_ms=500L,
            max_backoff_ms=5000L,
            host_id_param="id",
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)

    // =========================================================================
    // Scenario (a): Settled attempt -> physical delete -> same-PK recreate
    // =========================================================================
    let _ = eng.dispatch(
      "create_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h1")),
          ("payload", @driver.SqlValue::Text("gen1")),
        ]),
        now_ms=1000L,
      ),
    )
    let claimed_h1_g1 = eng.claim_external_process_batch(
      process_names=["ep71_run"],
      limit=10,
      claim_lease_token="tok_h1_g1",
      lease_owner="w1",
      now_ms=1100L,
    )
    assert_eq(claimed_h1_g1.length(), 1)
    assert_eq(claimed_h1_g1[0].host_id, "h1")
    assert_eq(claimed_h1_g1[0].attempt_fence, 1L)
    assert_eq(
      claimed_h1_g1[0].op_idempotency_key,
      @engine.compute_external_process_op_key("ep71_run", "h1", 1L),
    )

    let settle_h1_g1 = eng.settle_external_process(
      process_name="ep71_run",
      host_id="h1",
      attempt_fence=1L,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      now_ms=1200L,
    )
    match settle_h1_g1 {
      @engine.SettleOutcome::Applied(..) => ()
      _ => fail("expected gen1 settlement to apply")
    }

    // Physical delete `h1`
    let _ = eng.dispatch(
      "delete_job",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("h1"))]),
        now_ms=1300L,
      ),
    )

    // Recreate `h1` with the exact same PK
    let _ = eng.dispatch(
      "create_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h1")),
          ("payload", @driver.SqlValue::Text("gen2")),
        ]),
        now_ms=1400L,
      ),
    )

    // Host fence column MUST be 2 (strictly greater than historical max fence 1)
    let h1_host = pg.query(
      "SELECT \"state\", \"_ep_fence_ep71_run\" FROM \"i71_job\" WHERE \"id\" = 'h1'",
      [],
    )
    assert_eq(h1_host.length(), 1)
    assert_eq(h1_host[0].get_at(0), Some(@driver.SqlValue::Text("queued")))
    assert_eq(h1_host[0].get_at(1), Some(@driver.SqlValue::Int(2L)))

    // Newly armed attempt MUST NOT be dropped; claimable with attempt_fence == 2L
    let claimed_h1_g2 = eng.claim_external_process_batch(
      process_names=["ep71_run"],
      limit=10,
      claim_lease_token="tok_h1_g2",
      lease_owner="w1",
      now_ms=1500L,
    )
    assert_eq(claimed_h1_g2.length(), 1)
    assert_eq(claimed_h1_g2[0].host_id, "h1")
    assert_eq(claimed_h1_g2[0].attempt_fence, 2L)
    assert_eq(
      claimed_h1_g2[0].op_idempotency_key,
      @engine.compute_external_process_op_key("ep71_run", "h1", 2L),
    )
    assert_true(
      claimed_h1_g2[0].op_idempotency_key != claimed_h1_g1[0].op_idempotency_key,
    )
    assert_true(claimed_h1_g2[0].payload_json.contains("gen2"))

    // Stale zombie settlement with old fence=1 MUST be rejected and NOT mutate recreated `h1`
    let stale_h1 = eng.settle_external_process(
      process_name="ep71_run",
      host_id="h1",
      attempt_fence=1L,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      now_ms=1550L,
    )
    assert_eq(stale_h1, @engine.SettleOutcome::StaleAttemptIgnored)
    let h1_after_stale = pg.query(
      "SELECT \"state\" FROM \"i71_job\" WHERE \"id\" = 'h1'",
      [],
    )
    assert_eq(
      h1_after_stale[0].get_at(0),
      Some(@driver.SqlValue::Text("queued")),
    )

    // Legitimate settlement with fence=2 succeeds and transitions `h1` to `done`
    let settle_h1_g2 = eng.settle_external_process(
      process_name="ep71_run",
      host_id="h1",
      attempt_fence=2L,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      now_ms=1600L,
    )
    match settle_h1_g2 {
      @engine.SettleOutcome::Applied(..) => ()
      _ => fail("expected gen2 settlement to apply")
    }
    let h1_done = pg.query(
      "SELECT \"state\" FROM \"i71_job\" WHERE \"id\" = 'h1'",
      [],
    )
    assert_eq(h1_done[0].get_at(0), Some(@driver.SqlValue::Text("done")))

    // =========================================================================
    // Scenario (b): Pending/processing -> physical delete (`host_deleted`) ->
    //               repeated same-PK recreate (fence 1 -> 2 -> 3)
    // =========================================================================
    let _ = eng.dispatch(
      "create_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h2")),
          ("payload", @driver.SqlValue::Text("h2_g1")),
        ]),
        now_ms=2000L,
      ),
    )
    // Delete while attempt #1 is still `pending`
    let _ = eng.dispatch(
      "delete_job",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("h2"))]),
        now_ms=2100L,
      ),
    )
    // Recreate `h2` (gen 2)
    let _ = eng.dispatch(
      "create_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h2")),
          ("payload", @driver.SqlValue::Text("h2_g2")),
        ]),
        now_ms=2200L,
      ),
    )
    let claimed_h2_g2 = eng.claim_external_process_batch(
      process_names=["ep71_run"],
      limit=10,
      claim_lease_token="tok_h2_g2",
      lease_owner="w1",
      now_ms=2300L,
    )
    assert_eq(claimed_h2_g2.length(), 1)
    assert_eq(claimed_h2_g2[0].host_id, "h2")
    assert_eq(claimed_h2_g2[0].attempt_fence, 2L)

    // Delete while attempt #2 is `processing` (`host_deleted`), then recreate `h2` (gen 3)
    let _ = eng.dispatch(
      "delete_job",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("h2"))]),
        now_ms=2400L,
      ),
    )
    let _ = eng.dispatch(
      "create_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h2")),
          ("payload", @driver.SqlValue::Text("h2_g3")),
        ]),
        now_ms=2500L,
      ),
    )
    let claimed_h2_g3 = eng.claim_external_process_batch(
      process_names=["ep71_run"],
      limit=10,
      claim_lease_token="tok_h2_g3",
      lease_owner="w1",
      now_ms=2600L,
    )
    assert_eq(claimed_h2_g3.length(), 1)
    assert_eq(claimed_h2_g3[0].host_id, "h2")
    assert_eq(claimed_h2_g3[0].attempt_fence, 3L)

    // Both old fences (1 and 2) MUST be rejected on gen 3
    assert_eq(
      eng.settle_external_process(
        process_name="ep71_run",
        host_id="h2",
        attempt_fence=1L,
        outcome=@engine.ExternalProcessSettlementKind::Succeeded,
        now_ms=2650L,
      ),
      @engine.SettleOutcome::StaleAttemptIgnored,
    )
    assert_eq(
      eng.settle_external_process(
        process_name="ep71_run",
        host_id="h2",
        attempt_fence=2L,
        outcome=@engine.ExternalProcessSettlementKind::Succeeded,
        now_ms=2660L,
      ),
      @engine.SettleOutcome::StaleAttemptIgnored,
    )

    // Inspect all 3 historical rows for `h2`
    let h2_atts = pg.query(
      "SELECT \"attempt_fence\", \"status\", \"settled_outcome\" FROM \"_ExternalProcessAttempt_\" WHERE \"process_name\" = 'ep71_run' AND \"host_entity\" = 'i71_job' AND \"host_id\" = 'h2' ORDER BY \"attempt_fence\" ASC",
      [],
    )
    assert_eq(h2_atts.length(), 3)
    assert_eq(h2_atts[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
    assert_eq(h2_atts[0].get_at(1), Some(@driver.SqlValue::Text("settled")))
    assert_eq(
      h2_atts[0].get_at(2),
      Some(@driver.SqlValue::Text("host_deleted")),
    )
    assert_eq(h2_atts[1].get_at(0), Some(@driver.SqlValue::Int(2L)))
    assert_eq(h2_atts[1].get_at(1), Some(@driver.SqlValue::Text("settled")))
    assert_eq(
      h2_atts[1].get_at(2),
      Some(@driver.SqlValue::Text("host_deleted")),
    )
    assert_eq(h2_atts[2].get_at(0), Some(@driver.SqlValue::Int(3L)))
    assert_eq(h2_atts[2].get_at(1), Some(@driver.SqlValue::Text("processing")))

    // =========================================================================
    // Scenario (c): Same-transaction physical delete + same-PK recreate
    // =========================================================================
    let _ = eng.dispatch(
      "create_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h3")),
          ("payload", @driver.SqlValue::Text("h3_g1")),
        ]),
        now_ms=3000L,
      ),
    )
    let _ = eng.dispatch(
      "replace_job_same_tx",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h3")),
          ("payload", @driver.SqlValue::Text("h3_g2")),
        ]),
        now_ms=3100L,
      ),
    )
    let h3_atts = pg.query(
      "SELECT \"attempt_fence\", \"status\", \"settled_outcome\" FROM \"_ExternalProcessAttempt_\" WHERE \"process_name\" = 'ep71_run' AND \"host_entity\" = 'i71_job' AND \"host_id\" = 'h3' ORDER BY \"attempt_fence\" ASC",
      [],
    )
    assert_eq(h3_atts.length(), 2)
    assert_eq(h3_atts[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
    assert_eq(h3_atts[0].get_at(1), Some(@driver.SqlValue::Text("settled")))
    assert_eq(
      h3_atts[0].get_at(2),
      Some(@driver.SqlValue::Text("host_deleted")),
    )
    assert_eq(h3_atts[1].get_at(0), Some(@driver.SqlValue::Int(2L)))
    assert_eq(h3_atts[1].get_at(1), Some(@driver.SqlValue::Text("pending")))
    let claimed_h3_g2 = eng.claim_external_process_batch(
      process_names=["ep71_run"],
      limit=10,
      claim_lease_token="tok_h3_g2",
      lease_owner="w1",
      now_ms=3200L,
    )
    assert_eq(claimed_h3_g2.length(), 1)
    assert_eq(claimed_h3_g2[0].host_id, "h3")
    assert_eq(claimed_h3_g2[0].attempt_fence, 2L)

    // =========================================================================
    // Scenario (d): Late-success compensation across physical delete + recreate
    // =========================================================================
    let _ = eng.dispatch(
      "create_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h4")),
          ("payload", @driver.SqlValue::Text("h4_g1")),
        ]),
        now_ms=4000L,
      ),
    )
    let _ = eng.dispatch(
      "cancel_job",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("h4"))]),
        now_ms=4100L,
      ),
    )
    let comp_g1 = eng.settle_external_process(
      process_name="ep71_run",
      host_id="h4",
      attempt_fence=1L,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      now_ms=4200L,
    )
    let comp_key_g1 = match comp_g1 {
      @engine.SettleOutcome::Applied(
        compensation_attempt_id=Some(_),
        compensation_idempotency_key=Some(k),
        ..
      ) => k
      _ => fail("expected gen1 late-success compensation attempt")
    }
    let _ = eng.dispatch(
      "delete_job",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("h4"))]),
        now_ms=4300L,
      ),
    )
    let _ = eng.dispatch(
      "create_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("h4")),
          ("payload", @driver.SqlValue::Text("h4_g2")),
        ]),
        now_ms=4400L,
      ),
    )
    let _ = eng.dispatch(
      "cancel_job",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("h4"))]),
        now_ms=4500L,
      ),
    )
    let comp_g2 = eng.settle_external_process(
      process_name="ep71_run",
      host_id="h4",
      attempt_fence=2L,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      now_ms=4600L,
    )
    let comp_key_g2 = match comp_g2 {
      @engine.SettleOutcome::Applied(
        compensation_attempt_id=Some(_),
        compensation_idempotency_key=Some(k),
        ..
      ) => k
      _ => fail("expected gen2 late-success compensation attempt")
    }
    assert_true(comp_key_g2 != comp_key_g1)
    let h4_comp_atts = pg.query(
      "SELECT \"attempt_fence\", \"matched_attempt_fence\", \"status\" FROM \"_ExternalProcessAttempt_\" WHERE \"process_name\" = 'ep71_refund' AND \"host_entity\" = 'i71_job' AND \"host_id\" = 'h4' ORDER BY \"attempt_fence\" ASC",
      [],
    )
    assert_eq(h4_comp_atts.length(), 2)
    assert_eq(h4_comp_atts[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
    assert_eq(h4_comp_atts[0].get_at(1), Some(@driver.SqlValue::Int(1L)))
    assert_eq(h4_comp_atts[1].get_at(0), Some(@driver.SqlValue::Int(2L)))
    assert_eq(h4_comp_atts[1].get_at(1), Some(@driver.SqlValue::Int(2L)))
    assert_eq(
      h4_comp_atts[1].get_at(2),
      Some(@driver.SqlValue::Text("pending")),
    )

    // =========================================================================
    // Scenario (e): 5,000-row ANALYZEd EXPLAIN check -> 0 Seq Scan + host_fence index
    // =========================================================================
    let _ = pg.execute(
      "INSERT INTO \"i71_job\" (\"id\", \"state\", \"payload\") SELECT 'bg_' || lpad(g::text, 5, '0'), 'queued', 'p' FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute(
      "INSERT INTO \"_ExternalProcessAttempt_\" (\"id\", \"tx_id\", \"process_name\", \"host_entity\", \"host_id\", \"attempt_fence\", \"op_idempotency_key\", \"idempotency_contract\", \"payload_json\", \"status\", \"attempts\", \"max_attempts\", \"base_backoff_ms\", \"max_backoff_ms\", \"timeout_ms\", \"next_attempt_at_ms\", \"created_at_ms\", \"updated_at_ms\") SELECT 'bg_ep_' || lpad(g::text, 5, '0'), g, 'ep71_run', 'i71_job', 'bg_' || lpad(g::text, 5, '0'), 1, 'bg_ok_' || lpad(g::text, 5, '0'), 'atomic_idempotent', '{}', 'settled', 1, 3, 500, 5000, 10000, 1000, 1000, 1000 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute("ANALYZE \"i71_job\"", [])
    let _ = pg.execute("ANALYZE \"_ExternalProcessAttempt_\"", [])

    let ep_run = plan.external_processes()[0]
    let bump_sql = match
      @sql_compiler.compile_external_process_bump_fence_batch_op(ep_run) {
      @sql_compiler.SqlPlanOp::ExternalProcessBumpFenceBatch(sql~, ..) => sql
      _ => fail("expected ExternalProcessBumpFenceBatch")
    }
    let exp_single = pg.query("EXPLAIN (FORMAT JSON) \{bump_sql}", [
      @driver.SqlValue::Text("{\"bg_00042\"}"),
    ])
    let exp_single_txt = match exp_single[0].get_at(0) {
      Some(@driver.SqlValue::Text(s)) => s
      _ => fail("expected EXPLAIN JSON text")
    }
    assert_false(exp_single_txt.contains("\"Node Type\": \"Seq Scan\""))
    assert_true(
      exp_single_txt.contains("idx__ExternalProcessAttempt__host_fence"),
    )

    let exp_batch = pg.query("EXPLAIN (FORMAT JSON) \{bump_sql}", [
      @driver.SqlValue::Text("{\"bg_00042\",\"bg_00043\",\"bg_00044\"}"),
    ])
    let exp_batch_txt = match exp_batch[0].get_at(0) {
      Some(@driver.SqlValue::Text(s)) => s
      _ => fail("expected EXPLAIN JSON text")
    }
    assert_false(exp_batch_txt.contains("\"Node Type\": \"Seq Scan\""))
    assert_true(
      exp_batch_txt.contains("idx__ExternalProcessAttempt__host_fence"),
    )
  })
}
