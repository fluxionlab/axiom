///|
/// PG 18.7 end-to-end regression test for GitHub issue #67:
/// Self-referential `subject_path` on `subject_entity` (`i67_pg_user.referrer_id -> i67_pg_user.id`):
/// 1. Erasing referrer `u1` anonymizes `u1.email` AND referred user `u2.referrer_note` while
///    preserving `u2.email` and `u2._erased = FALSE`;
/// 2. Internal tables (`_Change_`, `_Outbox_`, `_Idempotency_`) for `u2` are scrubbed with 0
///    dynamic `pg_catalog` canary hits across the entire public schema;
/// 3. Post-erasure `FOR SHARE` tombstone guard rejects creating a new `u3` with `referrer_id = u1`
///    AND rejects updating `u2` (whose `referrer_id = u1`) with `Refused(code="SUBJECT_ERASED")`,
///    while allowing new users with `referrer_id = NULL` or non-erased `referrer_id = u2`.

///|
priv enum I67PgUser {
  Witness
}

///|
fn i67_pg_param(
  name : String,
  ty : @ontology.ColumnValueType,
  nullable~ : Bool = false,
) -> @ontology.ParamDecl {
  { name, value_type: ty, required: !nullable, }
}

///|
async test "issue_67_pg_self_ref_erasure_and_post_erasure_guard: scrubs internal tables for referred users and rejects post-erasure writes with SUBJECT_ERASED" {
  @driver.with_isolated_pg_db("issue_67_self_ref", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_u, _ent_u, (u_em, u_ref, u_rnote, u_tag)) = @ontology.define_entity(
      I67PgUser::Witness,
      "i67_pg_user",
      fn(m) {
        let em = m.registered_personal_string(
          "email",
          subject_entity="i67_pg_user",
          subject_path=["id"],
          nullable=false,
        )
        let rf = m.fact_string("referrer_id", nullable=true)
        let rn = m.registered_personal_string(
          "referrer_note",
          subject_entity="i67_pg_user",
          subject_path=["referrer_id"],
          nullable=true,
        )
        let tg = m.registered_string("tag")
        (em, rf, rn, tg)
      },
    )

    let b_u = auth_u.export_birth(
      "b_i67_u",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_em, @ontology.Expr::Param("email")),
        @ontology.birth_set(auth_u, u_ref, @ontology.Expr::Param("referrer_id")),
        @ontology.birth_set(
          auth_u,
          u_rnote,
          @ontology.Expr::Param("referrer_note"),
        ),
        @ontology.birth_set(auth_u, u_tag, @ontology.Expr::Param("tag")),
      ]),
    )
    let tr_upd_tag = auth_u.export_transition(
      "tr_i67_upd_tag",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_u, u_tag, @ontology.Expr::Param("tag")),
      ]),
    )

    let act_create = @ontology.bind_birth_action(
      "act_i67_create",
      b_u,
      id_expr=@ontology.Expr::Param("uid"),
    )
    let act_upd_tag = @ontology.bind_action(
      "act_i67_upd_tag",
      tr_upd_tag,
      match_spec=@ontology.MatchSpec::MatchByColEq(
        target_col="id",
        scalar=@ontology.ScalarRef::ParamScalar("uid"),
        extra_filter=None,
      ),
    )

    let ob_u = @ontology.OutboxDecl::new(
      name="ob_i67_user_born",
      topic="i67.user.born",
      source_entity="i67_pg_user",
      trigger_on_born=true,
      payload_cols=[@ontology.project_field(u_tag)],
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_i67_pg",
        entities=[
          auth_u.build_spec(foreign_keys=[
            {
              name: "fk_i67_pg_referrer",
              child_fk_col: "referrer_id",
              target_entity: "i67_pg_user",
              parent_ref_col: "id",
            },
          ]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_user",
            params=[
              i67_pg_param("uid", @ontology.ColumnValueType::Text),
              i67_pg_param("email", @ontology.ColumnValueType::Text),
              i67_pg_param(
                "referrer_id",
                @ontology.ColumnValueType::Text,
                nullable=true,
              ),
              i67_pg_param(
                "referrer_note",
                @ontology.ColumnValueType::Text,
                nullable=true,
              ),
              i67_pg_param("tag", @ontology.ColumnValueType::Text),
            ],
            actions=[act_create],
            outcome=@ontology.OutcomeSpec::CreatedIds(entity="i67_pg_user"),
          ),
          @ontology.InteractionDecl::new(
            "update_user_tag",
            params=[
              i67_pg_param("uid", @ontology.ColumnValueType::Text),
              i67_pg_param("tag", @ontology.ColumnValueType::Text),
            ],
            actions=[act_upd_tag],
          ),
        ],
        outboxes=[ob_u],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan, max_retries=12)

    let canary_u1_email = "CANARY_I67_U1_EMAIL_918273@ex.test"
    let canary_u1_ref_note = "CANARY_I67_U1_REF_NOTE_445566"
    let u2_email_keep = "u2_keep_safe@ex.test"

    // 1) Create referrer u1 (no referrer)
    let _ = eng.dispatch(
      "create_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("uid", @driver.SqlValue::Text("u1")),
          ("email", @driver.SqlValue::Text(canary_u1_email)),
          ("referrer_id", @driver.SqlValue::Null),
          ("referrer_note", @driver.SqlValue::Null),
          ("tag", @driver.SqlValue::Text("root_u1")),
        ]),
        idempotency_key=Some("idem_create_u1"),
      ),
    )

    // 2) Create referred user u2 with referrer_id = u1 and referrer_note containing u1's PII canary
    let _ = eng.dispatch(
      "create_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("uid", @driver.SqlValue::Text("u2")),
          ("email", @driver.SqlValue::Text(u2_email_keep)),
          ("referrer_id", @driver.SqlValue::Text("u1")),
          ("referrer_note", @driver.SqlValue::Text(canary_u1_ref_note)),
          ("tag", @driver.SqlValue::Text("ref_by_u1")),
        ]),
        idempotency_key=Some("idem_create_u2"),
      ),
    )

    // Pre-erasure sanity: canary is present in business table & _Change_; _Idempotency_ for u2 tracks u1
    assert_true(
      eng.scan_canary_across_public_schema(canary_u1_ref_note).total_hits >= 2,
    )
    let idem_pre = pg.query(
      "SELECT \"subject_refs\" FROM \"_Idempotency_\" WHERE \"idempotency_key\" = 'idem_create_u2'",
      [],
    )
    assert_eq(idem_pre.length(), 1)

    // 3) Erase referrer u1
    let res = eng.erase_subject(
      subject_entity="i67_pg_user",
      subject_id="u1",
      now_ms=1000L,
    )
    assert_true(res.subject_found)

    // 4) Verify business table state: u1 erased, u2.referrer_note erased, u2.email & u2._erased intact
    let u1_rows = pg.query(
      "SELECT \"email\", \"_erased\" FROM \"i67_pg_user\" WHERE \"id\" = 'u1'",
      [],
    )
    assert_eq(u1_rows.length(), 1)
    assert_eq(u1_rows[0].get_at(0), Some(@driver.SqlValue::Text("[ERASED]")))
    assert_eq(u1_rows[0].get_at(1), Some(@driver.SqlValue::Bool(true)))

    let u2_rows = pg.query(
      "SELECT \"email\", \"referrer_note\", \"_erased\" FROM \"i67_pg_user\" WHERE \"id\" = 'u2'",
      [],
    )
    assert_eq(u2_rows.length(), 1)
    assert_eq(u2_rows[0].get_at(0), Some(@driver.SqlValue::Text(u2_email_keep)))
    assert_eq(u2_rows[0].get_at(1), Some(@driver.SqlValue::Null))
    assert_eq(u2_rows[0].get_at(2), Some(@driver.SqlValue::Bool(false)))

    // 5) Dynamic pg_catalog canary scan: 0 hits for BOTH u1's email AND u2's referrer_note across ALL tables!
    let scan_email = eng.scan_canary_across_public_schema(canary_u1_email)
    assert_eq(
      scan_email.total_hits,
      0,
      msg="issue #67: u1 email canary leaked in public schema",
    )
    let scan_rnote = eng.scan_canary_across_public_schema(canary_u1_ref_note)
    assert_eq(
      scan_rnote.total_hits,
      0,
      msg="issue #67: u2 referrer_note canary leaked in internal tables (_Change_)",
    )

    // 6) Verify _Outbox_ and _Idempotency_ rows for u2 were scrubbed!
    let ob_u2 = pg.query(
      "SELECT \"payload_json\" FROM \"_Outbox_\" WHERE \"source_entity\" = 'i67_pg_user' AND \"source_row_id\" = 'u2'",
      [],
    )
    assert_eq(ob_u2.length(), 1)
    assert_eq(
      ob_u2[0].get_at(0),
      Some(@driver.SqlValue::Text("{}")),
      msg="issue #67: _Outbox_ row for referred user u2 must be scrubbed",
    )

    let idem_u2 = pg.query(
      "SELECT \"outcome_json\" FROM \"_Idempotency_\" WHERE \"idempotency_key\" = 'idem_create_u2'",
      [],
    )
    assert_eq(idem_u2.length(), 1)
    assert_eq(
      idem_u2[0].get_at(0),
      Some(@driver.SqlValue::Text("{}")),
      msg="issue #67: _Idempotency_ row for referred user u2 must be scrubbed",
    )

    // 7) Post-erasure FOR SHARE guard: creating u3 with referrer_id = u1 MUST be rejected with SUBJECT_ERASED!
    let canary_late_u3 = "CANARY_I67_LATE_U3_778899"
    let mut got_late_create_erased = false
    try {
      let _ = eng.dispatch(
        "create_user",
        input=@engine.DispatchInput::new(
          params=Map([
            ("uid", @driver.SqlValue::Text("u3")),
            ("email", @driver.SqlValue::Text("u3@ex.test")),
            ("referrer_id", @driver.SqlValue::Text("u1")),
            ("referrer_note", @driver.SqlValue::Text(canary_late_u3)),
            ("tag", @driver.SqlValue::Text("late_u3")),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="SUBJECT_ERASED") =>
        got_late_create_erased = true
      err =>
        fail(
          "issue #67: expected SUBJECT_ERASED on late create_user with tombstoned referrer_id=u1, got: \{err}",
        )
    }
    assert_true(
      got_late_create_erased,
      msg="issue #67: post-erasure create_user with referrer_id=u1 MUST raise SUBJECT_ERASED",
    )
    assert_eq(
      eng.scan_canary_across_public_schema(canary_late_u3).total_hits,
      0,
    )

    // 8) Post-erasure FOR SHARE guard: updating u2 (whose referrer_id = u1) MUST be rejected with SUBJECT_ERASED!
    let mut got_late_upd_erased = false
    try {
      let _ = eng.dispatch(
        "update_user_tag",
        input=@engine.DispatchInput::new(
          params=Map([
            ("uid", @driver.SqlValue::Text("u2")),
            ("tag", @driver.SqlValue::Text("mutated_after_erase")),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="SUBJECT_ERASED") =>
        got_late_upd_erased = true
      err =>
        fail(
          "issue #67: expected SUBJECT_ERASED on late update of u2 (referrer_id=u1), got: \{err}",
        )
    }
    assert_true(
      got_late_upd_erased,
      msg="issue #67: post-erasure update of referred user u2 MUST raise SUBJECT_ERASED",
    )

    // 9) Positive control: creating u4 (referrer_id = NULL) and u5 (referrer_id = u2, non-erased) MUST succeed!
    let _ = eng.dispatch(
      "create_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("uid", @driver.SqlValue::Text("u4")),
          ("email", @driver.SqlValue::Text("u4@ex.test")),
          ("referrer_id", @driver.SqlValue::Null),
          ("referrer_note", @driver.SqlValue::Null),
          ("tag", @driver.SqlValue::Text("ok_u4")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("uid", @driver.SqlValue::Text("u5")),
          ("email", @driver.SqlValue::Text("u5@ex.test")),
          ("referrer_id", @driver.SqlValue::Text("u2")),
          ("referrer_note", @driver.SqlValue::Text("referred by live u2")),
          ("tag", @driver.SqlValue::Text("ok_u5")),
        ]),
      ),
    )

    // 10) Verify EXPLAIN (COSTS OFF) on all compiled erasure SQL ops has 0 Seq Scan with enable_seqscan=off
    let erase_ops = eng.compile_erase_subject_sql("i67_pg_user")
    assert_true(erase_ops.length() >= 4)
    let _ = pg.execute("SET enable_seqscan = off", [])
    for op in erase_ops {
      let sql = match op {
        @sql_compiler.SqlPlanOp::SubjectTombstoneLock(sql~, ..) => sql
        @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
        _ => continue
      }
      let exp_rows = pg.query("EXPLAIN (COSTS OFF) \{sql}", [
        @driver.SqlValue::Text("u1"),
      ])
      for er in exp_rows {
        match er.get_at(0) {
          Some(@driver.SqlValue::Text(line)) =>
            assert_false(
              line.contains("Seq Scan"),
              msg="issue #67: unexpected Seq Scan in erasure SQL plan: \{line} | sql=\{sql}",
            )
          _ => ()
        }
      }
    }
    let _ = pg.execute("SET enable_seqscan = on", [])
  })
}
