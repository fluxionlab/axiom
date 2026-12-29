///|
/// Phase 4 M-01 / S1.2 PostgreSQL 18.7 dual-target (`native` + `js`) regression tests for
/// `R3-B-01` & ledger `L-01`:
/// 1. Pure-public schema (ZERO `Personal` columns) still synthesizes
///    `idx__ExternalProcessAttempt__host_entity_id` (`0 Seq Scan`).
/// 2. Physically deleting an `ExternalProcessDecl` host row (Mode C & Mode D) terminates
///    active `_ExternalProcessAttempt_` rows (`status = 'settled'`, `settled_outcome = 'host_deleted'`,
///    lease columns cleared) atomically in the same transaction.
/// 3. `settle_external_process` fallback on an orphan active attempt whose host no longer exists
///    terminates the orphan (`settled`/`host_deleted`) before returning `SettleOutcome::StaleAttemptIgnored`.

///|
priv enum P4B01Job {
  Witness
}

///|
fn p4b01_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
async test "r3_b01_pg: pure-public EP index + host delete terminates active attempts + settle orphan guard" {
  @driver.with_isolated_pg_db("p4b01_ep_del", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_j, _ent_j, (j_st, j_fence, j_payload)) = @ontology.define_entity(
      P4B01Job::Witness,
      "p4b01_job",
      fn(m) {
        let st = m.state_col("state", states=["queued", "done", "failed"], initial_states=[
          "queued",
        ])
        let f = m.registered_int("attempt_fence")
        let p = m.registered_string("payload")
        (st, f, p)
      },
    )

    let b_j = auth_j.export_birth(
      "b_j",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_j, j_st, "queued"),
        @ontology.birth_set(auth_j, j_fence, @ontology.Expr::LitInt(0L)),
        @ontology.birth_set(auth_j, j_payload, @ontology.Expr::Param("payload")),
      ]),
    )
    let tr_ok = auth_j.export_transition(
      "tr_ok",
      from_states=Some(["queued"]),
      body=@ontology.patch_stmt([@ontology.patch_state(auth_j, j_st, "done")]),
    )
    let tr_del_c = auth_j.export_transition(
      "tr_del_c",
      body=@ontology.delete_stmt(auth_j),
    )
    let tr_del_d = auth_j.export_transition(
      "tr_del_d",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::Param("do_del"),
          @ontology.Expr::LitBool(true),
        ),
        then_branch=@ontology.delete_stmt(auth_j),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_j,
            j_payload,
            @ontology.Expr::LitString("kept"),
          ),
        ]),
      ),
    )

    let match_id = @ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("id"),
      extra_filter=None,
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p4b01_mod",
        entities=[auth_j.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_job",
            params=[
              p4b01_param("id", @ontology.ColumnValueType::Text),
              p4b01_param("payload", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ac_j",
                b_j,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "on_job_ok",
            params=[p4b01_param("id", @ontology.ColumnValueType::Text)],
            actions=[@ontology.bind_action("au_ok", tr_ok, match_spec=match_id)],
          ),
          @ontology.InteractionDecl::new(
            "delete_job_c",
            params=[p4b01_param("id", @ontology.ColumnValueType::Text)],
            actions=[
              @ontology.bind_action("ad_c", tr_del_c, match_spec=match_id),
            ],
          ),
          @ontology.InteractionDecl::new(
            "delete_job_d",
            params=[
              p4b01_param("id", @ontology.ColumnValueType::Text),
              p4b01_param("do_del", @ontology.ColumnValueType::Bool),
            ],
            actions=[
              @ontology.bind_action("ad_d", tr_del_d, match_spec=match_id),
            ],
          ),
        ],
        external_processes=[
          @ontology.ExternalProcessDecl::new(
            name="run_job",
            host_entity="p4b01_job",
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
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)

    // 1. L-01: Pure-public schema (no Personal cols) MUST synthesize `idx__ExternalProcessAttempt__host_entity_id`
    let idx_rows = pg.query(
      "SELECT COUNT(*) FROM pg_indexes WHERE tablename = '_ExternalProcessAttempt_' AND indexname = 'idx__ExternalProcessAttempt__host_entity_id'",
      [],
    )
    assert_eq(idx_rows[0].get_at(0), Some(@driver.SqlValue::Int(1L)))

    // 2. Mode C delete of host with `pending` EP attempt terminates it in the same transaction
    let _ = eng.dispatch(
      "create_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("j_c")),
          ("payload", @driver.SqlValue::Text("p_c")),
        ]),
        now_ms=1000L,
      ),
    )
    let _ = eng.dispatch(
      "delete_job_c",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("j_c"))]),
        now_ms=2000L,
      ),
    )
    let att_c = pg.query(
      "SELECT \"status\", \"settled_outcome\", \"claim_lease_token\", \"lease_owner\" FROM \"_ExternalProcessAttempt_\" WHERE \"host_entity\" = 'p4b01_job' AND \"host_id\" = 'j_c'",
      [],
    )
    assert_eq(att_c.length(), 1)
    assert_eq(att_c[0].get_at(0), Some(@driver.SqlValue::Text("settled")))
    assert_eq(att_c[0].get_at(1), Some(@driver.SqlValue::Text("host_deleted")))
    assert_eq(att_c[0].get_at(2), Some(@driver.SqlValue::Null))
    assert_eq(att_c[0].get_at(3), Some(@driver.SqlValue::Null))

    // Claiming pending attempts MUST NOT pick up `j_c`
    let claimed_after_c = eng.claim_external_process_batch(
      process_names=["run_job"],
      limit=10,
      claim_lease_token="tok_c",
      lease_owner="w1",
      now_ms=3000L,
    )
    assert_eq(claimed_after_c.length(), 0)

    // 3. Mode D delete of host with `processing` (in-flight claimed) EP attempt terminates it too
    let _ = eng.dispatch(
      "create_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("j_d")),
          ("payload", @driver.SqlValue::Text("p_d")),
        ]),
        now_ms=3100L,
      ),
    )
    let claimed_d = eng.claim_external_process_batch(
      process_names=["run_job"],
      limit=10,
      claim_lease_token="tok_d",
      lease_owner="w1",
      now_ms=3200L,
    )
    assert_eq(claimed_d.length(), 1)
    let _ = eng.dispatch(
      "delete_job_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("j_d")),
          ("do_del", @driver.SqlValue::Bool(true)),
        ]),
        now_ms=3300L,
      ),
    )
    let att_d = pg.query(
      "SELECT \"status\", \"settled_outcome\", \"claim_lease_token\", \"lease_owner\" FROM \"_ExternalProcessAttempt_\" WHERE \"host_entity\" = 'p4b01_job' AND \"host_id\" = 'j_d'",
      [],
    )
    assert_eq(att_d.length(), 1)
    assert_eq(att_d[0].get_at(0), Some(@driver.SqlValue::Text("settled")))
    assert_eq(att_d[0].get_at(1), Some(@driver.SqlValue::Text("host_deleted")))
    assert_eq(att_d[0].get_at(2), Some(@driver.SqlValue::Null))
    assert_eq(att_d[0].get_at(3), Some(@driver.SqlValue::Null))

    // 4. `settle_external_process` defense-in-depth orphan guard
    let _ = eng.dispatch(
      "create_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("j_orphan")),
          ("payload", @driver.SqlValue::Text("p_o")),
        ]),
        now_ms=4000L,
      ),
    )
    let claimed_o = eng.claim_external_process_batch(
      process_names=["run_job"],
      limit=10,
      claim_lease_token="tok_o",
      lease_owner="w1",
      now_ms=4100L,
    )
    assert_eq(claimed_o.length(), 1)
    let _ = pg.execute("DELETE FROM \"p4b01_job\" WHERE \"id\" = 'j_orphan'", [])
    let settle_res = eng.settle_external_process(
      process_name="run_job",
      host_id="j_orphan",
      attempt_fence=claimed_o[0].attempt_fence,
      outcome=@engine.ExternalProcessSettlementKind::Succeeded,
      now_ms=4200L,
    )
    assert_eq(settle_res, @engine.SettleOutcome::StaleAttemptIgnored)
    let att_o = pg.query(
      "SELECT \"status\", \"settled_outcome\", \"claim_lease_token\" FROM \"_ExternalProcessAttempt_\" WHERE \"host_entity\" = 'p4b01_job' AND \"host_id\" = 'j_orphan'",
      [],
    )
    assert_eq(att_o.length(), 1)
    assert_eq(att_o[0].get_at(0), Some(@driver.SqlValue::Text("settled")))
    assert_eq(att_o[0].get_at(1), Some(@driver.SqlValue::Text("host_deleted")))
    assert_eq(att_o[0].get_at(2), Some(@driver.SqlValue::Null))

    // 5. 5,000-row `_ExternalProcessAttempt_` EXPLAIN check on pure-public schema (`L-01`, `0 Seq Scan`)
    let _ = pg.execute(
      "INSERT INTO \"_ExternalProcessAttempt_\" (\"id\", \"tx_id\", \"process_name\", \"host_entity\", \"host_id\", \"attempt_fence\", \"op_idempotency_key\", \"idempotency_contract\", \"payload_json\", \"status\", \"attempts\", \"max_attempts\", \"base_backoff_ms\", \"max_backoff_ms\", \"timeout_ms\", \"next_attempt_at_ms\", \"created_at_ms\", \"updated_at_ms\") SELECT 'ep_bulk_' || g, g, 'run_job', 'p4b01_job', 'h_' || g, 1, 'op_' || g, 'atomic_idempotent', '{}', 'pending', 0, 3, 500, 5000, 10000, 1000, 1000, 1000 FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute("ANALYZE \"_ExternalProcessAttempt_\"", [])
    let exp_rows = pg.query(
      "EXPLAIN (FORMAT JSON) UPDATE \"_ExternalProcessAttempt_\" SET \"status\" = 'settled', \"settled_outcome\" = 'host_deleted', \"claim_lease_token\" = NULL, \"lease_owner\" = NULL, \"lease_until_ms\" = NULL, \"updated_at_ms\" = $3::bigint WHERE \"host_entity\" = $1::text AND \"host_id\" = ANY($2::text[]) AND \"status\" IN ('pending', 'processing', 'awaiting_reconciliation')",
      [
        @driver.SqlValue::Text("p4b01_job"),
        @driver.SqlValue::Text("{h_42}"),
        @driver.SqlValue::Int(5000L),
      ],
    )
    let exp_txt = match exp_rows[0].get_at(0) {
      Some(@driver.SqlValue::Text(s)) => s
      _ => fail("expected EXPLAIN JSON text")
    }
    assert_false(exp_txt.contains("\"Node Type\": \"Seq Scan\""))
    assert_true(exp_txt.contains("idx__ExternalProcessAttempt__host_entity_id"))
  })
}
