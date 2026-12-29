///|
/// Phase 4 M-01 / S1.2 PostgreSQL 18.7 dual-target (`native` + `js`) regression tests for
/// `R3-A-01` (leaf PII/media physical delete + in-statement `_Change_` personal-column scrub
/// with `0 Seq Scan` + `L-03` pure-PII entity & `O3` idempotency replay + `deleted_blob_refs`).

///|
priv enum P4A01User {
  Witness
}

///|
priv enum P4A01Media {
  Witness
}

///|
priv enum P4A01PurePiiAuth {
  Witness
}

///|
fn p4a01_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
async test "r3_a01_pg_leaf_pii_delete_scrubs_change_and_pure_pii_canary_zero" {
  @driver.with_isolated_pg_db("p4a01_leaf_pii_del", async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let (auth_u, ent_u, u_email) = @ontology.define_entity(
      P4A01User::Witness,
      "p4a01_user",
      fn(m) {
        m.fact_personal_string("email", subject_entity="p4a01_user", subject_path=[
          "id",
        ])
      },
    )
    // Leaf media entity with Public status, Personal caption, Personal blob_ref uri, and Secret token
    let (auth_m, _ent_m, (m_uid, m_status, m_caption, m_uri, m_sec)) = @ontology.define_entity(
      P4A01Media::Witness,
      "p4a01_media",
      fn(m) {
        let uid = m.fact_ref(ent_u, "user_id")
        let st = m.registered_string("status")
        let cap = m.registered_personal_string(
          "caption",
          subject_entity="p4a01_user",
          subject_path=["user_id"],
        )
        let uri = m.registered_personal_string(
          "uri",
          subject_entity="p4a01_user",
          subject_path=["user_id"],
          is_blob_ref=true,
          nullable=true,
        )
        let sec = m.registered_secret_string("sec_tok")
        (uid, st, cap, uri, sec)
      },
    )
    // Pure-PII leaf entity (`L-03`: every non-FK column is Personal/SecretPersonal)
    let (auth_a, _ent_a, (a_uid, a_ident, a_token)) = @ontology.define_entity(
      P4A01PurePiiAuth::Witness,
      "p4a01_auth",
      fn(m) {
        let uid = m.fact_ref(ent_u, "user_id")
        let ident = m.registered_personal_string(
          "provider_ident",
          subject_entity="p4a01_user",
          subject_path=["user_id"],
        )
        let tok = m.registered_secret_personal_string(
          "refresh_tok",
          subject_entity="p4a01_user",
          subject_path=["user_id"],
        )
        (uid, ident, tok)
      },
    )

    let b_u = auth_u.export_birth(
      "b_u",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
      ]),
    )
    let b_m = auth_m.export_birth(
      "b_m",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_m, m_uid, @ontology.Expr::Param("user_id")),
        @ontology.birth_set(
          auth_m,
          m_status,
          @ontology.Expr::LitString("active"),
        ),
        @ontology.birth_set(auth_m, m_caption, @ontology.Expr::Param("caption")),
        @ontology.birth_set(auth_m, m_uri, @ontology.Expr::Param("uri")),
        @ontology.birth_set(auth_m, m_sec, @ontology.Expr::Param("sec_tok")),
      ]),
    )
    let u_m = auth_m.export_transition(
      "u_m",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_m, m_caption, @ontology.Expr::Param("caption")),
        @ontology.patch_set(auth_m, m_uri, @ontology.Expr::Param("uri")),
      ]),
    )
    let del_m = auth_m.export_transition(
      "del_m",
      body=@ontology.delete_stmt(auth_m),
    )
    let del_m_mode_d = auth_m.export_transition(
      "del_m_mode_d",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::Param("do_del"),
          @ontology.Expr::LitBool(true),
        ),
        then_branch=@ontology.delete_stmt(auth_m),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_m,
            m_status,
            @ontology.Expr::LitString("kept"),
          ),
        ]),
      ),
    )

    let b_a = auth_a.export_birth(
      "b_a",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_uid, @ontology.Expr::Param("user_id")),
        @ontology.birth_set(auth_a, a_ident, @ontology.Expr::Param("ident")),
        @ontology.birth_set(auth_a, a_token, @ontology.Expr::Param("tok")),
      ]),
    )
    let del_a = auth_a.export_transition(
      "del_a",
      body=@ontology.delete_stmt(auth_a),
    )

    let match_id = @ontology.MatchSpec::MatchByColEq(
      target_col="id",
      scalar=@ontology.ScalarRef::ParamScalar("id"),
      extra_filter=None,
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "p4a01_mod",
        entities=[
          auth_u.build_spec(record_changes=true),
          auth_m.build_spec(record_changes=true),
          auth_a.build_spec(record_changes=true),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_u",
            params=[
              p4a01_param("id", @ontology.ColumnValueType::Text),
              p4a01_param("email", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ac_u",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_m",
            params=[
              p4a01_param("id", @ontology.ColumnValueType::Text),
              p4a01_param("user_id", @ontology.ColumnValueType::Text),
              p4a01_param("caption", @ontology.ColumnValueType::Text),
              p4a01_param("uri", @ontology.ColumnValueType::Text),
              p4a01_param("sec_tok", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ac_m",
                b_m,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "update_m",
            params=[
              p4a01_param("id", @ontology.ColumnValueType::Text),
              p4a01_param("caption", @ontology.ColumnValueType::Text),
              p4a01_param("uri", @ontology.ColumnValueType::Text),
            ],
            actions=[@ontology.bind_action("au_m", u_m, match_spec=match_id)],
          ),
          @ontology.InteractionDecl::new(
            "delete_m_mode_c",
            params=[p4a01_param("id", @ontology.ColumnValueType::Text)],
            actions=[@ontology.bind_action("ad_mc", del_m, match_spec=match_id)],
          ),
          @ontology.InteractionDecl::new(
            "delete_m_mode_d",
            params=[
              p4a01_param("id", @ontology.ColumnValueType::Text),
              p4a01_param("do_del", @ontology.ColumnValueType::Bool),
            ],
            actions=[
              @ontology.bind_action("ad_md", del_m_mode_d, match_spec=match_id),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_a",
            params=[
              p4a01_param("id", @ontology.ColumnValueType::Text),
              p4a01_param("user_id", @ontology.ColumnValueType::Text),
              p4a01_param("ident", @ontology.ColumnValueType::Text),
              p4a01_param("tok", @ontology.ColumnValueType::Text),
            ],
            actions=[
              @ontology.bind_birth_action(
                "ac_a",
                b_a,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "delete_a",
            params=[p4a01_param("id", @ontology.ColumnValueType::Text)],
            actions=[@ontology.bind_action("ad_a", del_a, match_spec=match_id)],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let canary = "CANARY_R3_A01_LEAF_PII_9981"
    let _ = eng.dispatch(
      "create_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u1")),
          ("email", @driver.SqlValue::Text("\{canary}@example.com")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_m",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("m_c")),
          ("user_id", @driver.SqlValue::Text("u1")),
          ("caption", @driver.SqlValue::Text("cap1-\{canary}")),
          ("uri", @driver.SqlValue::Text("s3://bucket/mc1-\{canary}.png")),
          ("sec_tok", @driver.SqlValue::Text("sec-\{canary}")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "update_m",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("m_c")),
          ("caption", @driver.SqlValue::Text("cap2-\{canary}")),
          ("uri", @driver.SqlValue::Text("s3://bucket/mc2-\{canary}.png")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_m",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("m_d")),
          ("user_id", @driver.SqlValue::Text("u1")),
          ("caption", @driver.SqlValue::Text("capd-\{canary}")),
          ("uri", @driver.SqlValue::Text("s3://bucket/md-\{canary}.png")),
          ("sec_tok", @driver.SqlValue::Text("secd-\{canary}")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_a",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a1")),
          ("user_id", @driver.SqlValue::Text("u1")),
          ("ident", @driver.SqlValue::Text("oauth-\{canary}")),
          ("tok", @driver.SqlValue::Text("rtok-\{canary}")),
        ]),
      ),
    )

    // Delete leaf rows via Mode C and Mode D BEFORE `erase_subject`, verifying atomic `deleted_blob_refs`
    let del_mc_res = eng.dispatch(
      "delete_m_mode_c",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("m_c"))]),
        caller_id=Some("admin_ops"),
        idempotency_key=Some("ik_del_mc"),
      ),
    )
    assert_eq(
      del_mc_res.deleted_blob_refs,
      ReadOnlyArray::from_array(["s3://bucket/mc2-\{canary}.png"]),
    )
    // O3 idempotent replay BEFORE erasure MUST return exact `deleted_blob_refs`
    let replay_mc_res = eng.dispatch(
      "delete_m_mode_c",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("m_c"))]),
        caller_id=Some("admin_ops"),
        idempotency_key=Some("ik_del_mc"),
      ),
    )
    assert_eq(
      replay_mc_res.deleted_blob_refs,
      ReadOnlyArray::from_array(["s3://bucket/mc2-\{canary}.png"]),
    )

    let del_md_res = eng.dispatch(
      "delete_m_mode_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("m_d")),
          ("do_del", @driver.SqlValue::Bool(true)),
        ]),
        caller_id=Some("admin_ops"),
        idempotency_key=Some("ik_del_md"),
      ),
    )
    assert_eq(
      del_md_res.deleted_blob_refs,
      ReadOnlyArray::from_array(["s3://bucket/md-\{canary}.png"]),
    )
    // O3 idempotent replay of Mode D delete BEFORE erasure MUST also return exact `deleted_blob_refs`
    let replay_md_res = eng.dispatch(
      "delete_m_mode_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("m_d")),
          ("do_del", @driver.SqlValue::Bool(true)),
        ]),
        caller_id=Some("admin_ops"),
        idempotency_key=Some("ik_del_md"),
      ),
    )
    assert_eq(
      replay_md_res.deleted_blob_refs,
      ReadOnlyArray::from_array(["s3://bucket/md-\{canary}.png"]),
    )

    let del_a_res = eng.dispatch(
      "delete_a",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("a1"))]),
      ),
    )
    assert_eq(del_a_res.deleted_blob_refs.length(), 0)

    // Public `status` delete audit in `_Change_` must be preserved (`old_val = 'active', new_val IS NULL`)
    let pub_chg = pg.query(
      "SELECT COUNT(*) FROM \"_Change_\" WHERE \"entity\" = 'p4a01_media' AND \"row_id\" = 'm_c' AND \"col_name\" = 'status' AND \"old_val\" = 'active' AND \"new_val\" IS NULL",
      [],
    )
    assert_eq(pub_chg[0].get_at(0), Some(@driver.SqlValue::Int(1L)))

    // Now erase the subject `u1`
    let erase_res = eng.erase_subject(
      subject_entity="p4a01_user",
      subject_id="u1",
      now_ms=2000L,
    )
    assert_true(erase_res.subject_found)

    // Full `pg_catalog` dynamic canary scan MUST find ZERO hits across ALL tables (including `_Change_` and `_Idempotency_`)!
    let post = eng.scan_canary_across_public_schema(canary)
    assert_eq(post.total_hits, 0)

    // O3 idempotent replay AFTER `erase_subject` returns empty `deleted_blob_refs` (erased `{}`)
    let replay_after_erase = eng.dispatch(
      "delete_m_mode_c",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("m_c"))]),
        caller_id=Some("admin_ops"),
        idempotency_key=Some("ik_del_mc"),
      ),
    )
    assert_eq(replay_after_erase.deleted_blob_refs.length(), 0)

    // 5,000-row `_Change_` EXPLAIN (FORMAT JSON) check verifying `SetDeleteWithChange`
    // with `scrub_chg_ids` + `scrub_chg` uses `idx__Change__entity_row` (`0 Seq Scan`)!
    let _ = pg.execute(
      "INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"old_val\", \"new_val\") SELECT g, 0, 'p4a01_media', 'bulk_' || g, 'caption', NULL, 'val_' || g FROM generate_series(1, 5000) AS g",
      [],
    )
    let _ = pg.execute("ANALYZE \"_Change_\"", [])
    let spec_m = plan.entity("p4a01_media").unwrap()
    let del_op_m = @sql_compiler.compile_set_delete_with_change_op(
      spec_m, "t.\"id\" = $3::text",
    )
    let del_sql_m = match del_op_m {
      @sql_compiler.SqlPlanOp::SetDeleteWithChange(sql~, ..) => sql
      _ => fail("expected SetDeleteWithChange")
    }
    let exp_rows = pg.query("EXPLAIN (FORMAT JSON) \{del_sql_m}", [
      @driver.SqlValue::Int(9999L),
      @driver.SqlValue::Int(0L),
      @driver.SqlValue::Text("bulk_42"),
    ])
    let exp_txt = match exp_rows[0].get_at(0) {
      Some(@driver.SqlValue::Text(s)) => s
      _ => fail("expected EXPLAIN JSON text")
    }
    assert_false(exp_txt.contains("\"Node Type\": \"Seq Scan\""))
    assert_true(exp_txt.contains("idx__Change__entity_row"))
  })
}
