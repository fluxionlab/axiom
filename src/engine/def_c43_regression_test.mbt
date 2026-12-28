///|
/// Regression suite for `DEF-C43-01` and `DEF-C43-02` (`M-04 / S4.1` final pinpoint closure):
/// - `DEF-C43-01`: `idx__Idempotency__subject_refs` declares `WITH (fastupdate = off)` so 5,000-row
///   multi-element populated `"subject_refs"` (without `VACUUM`, only `ANALYZE`), single-element,
///   and empty `'{}'` distributions all achieve `0 Seq Scan` in `EXPLAIN (COSTS OFF)` on PG 18.7.
/// - `DEF-C43-02`: `compute_entity_any_branch_visible_cols` aligns with `compute_entity_visible_cols`
///   on zero-policy public entities (returns `None` iff entity has zero `PolicySpec`s; keeps strict
///   Fail-Closed `Some(Map([]))` when `CountOnly` or `OnlyToExclude`-without-`Allow` is present),
///   enabling end-to-end `VisibleOr` on zero-policy public root tables and zero-policy public
///   `LEFT JOIN` targets (real value when matched, `fallback` when joined row is `NULL`) while
///   preserving Fail-Closed `VisibleOr` and `Secret`/`CountOnly`/`OnlyToExclude` rejections.

///|
priv enum C43User {
  Witness
}

///|
priv enum C43Deal {
  Witness
}

///|
priv enum C43PubRoot {
  Witness
}

///|
priv enum C43PubJoin {
  Witness
}

///|
priv enum C43CountOnly {
  Witness
}

///|
priv enum C43ExclOnly {
  Witness
}

///|
priv enum C43Guarded {
  Witness
}

///|
/// `DEF-C43-01`:
/// Populates 5,000 rows in `"_Idempotency_"` with multi-element `"subject_refs"`
/// (`ARRAY['c43_u:bg_u_...', 'c43_u:other_...']::text[]`), runs `ANALYZE` WITHOUT `VACUUM`,
/// and verifies every `eng.compile_erase_subject_sql("c43_u")` statement has `0 Seq Scan`
/// in `EXPLAIN (COSTS OFF)` on PG 18.7. Also verifies single-element and empty `'{}'`
/// distributions have `0 Seq Scan` and DDL contains `WITH (fastupdate = off)`.
async test "def_c43_01: _Idempotency_ GIN WITH (fastupdate = off) achieves 0 Seq Scan on 5k multi-element (no VACUUM), single-element, and empty subject_refs" {
  @driver.with_isolated_pg_db("def_c43_01_gin_fastupdate", async fn(pg) {
    let (auth_u, ent_u, _) = @ontology.define_entity(
      C43User::Witness,
      "c43_u",
      fn(m) {
        let em = m.registered_personal_string("email", subject_entity="c43_u", subject_path=[
          "id",
        ])
        let tag = m.registered_string("tag")
        (em, tag)
      },
    )
    let (auth_deal, _, _) = @ontology.define_entity(
      C43Deal::Witness,
      "c43_deal",
      fn(m) {
        let bid = m.fact_ref(ent_u, "buyer_id")
        let sid = m.fact_ref(ent_u, "seller_id")
        let bc = m.registered_personal_string(
          "buyer_contact",
          subject_entity="c43_u",
          subject_path=["buyer_id"],
        )
        let sc = m.registered_personal_string(
          "seller_contact",
          subject_entity="c43_u",
          subject_path=["seller_id"],
        )
        (bid, sid, bc, sc)
      },
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new("m_c43_01", entities=[
        auth_u.build_spec(),
        auth_deal.build_spec(record_changes=false),
      ]),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let erase_ops = eng.compile_erase_subject_sql("c43_u")

    // Populate 5,000 background rows across business + internal tables
    s41_exec(
      pg,
      "INSERT INTO \"c43_u\" (\"id\", \"email\", \"tag\") SELECT 'bg_u_' || lpad(g::text, 5, '0'), 'e_' || g::text, 't' FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"c43_deal\" (\"id\", \"buyer_id\", \"seller_id\", \"buyer_contact\", \"seller_contact\") SELECT 'bg_d_' || lpad(g::text, 5, '0'), 'bg_u_' || lpad(g::text, 5, '0'), 'bg_u_' || lpad(((g % 5000) + 1)::text, 5, '0'), 'bc', 'sc' FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"new_val\", \"subject_id\") SELECT g, 0, 'c43_u', 'bg_u_' || lpad(g::text, 5, '0'), 'email', 'v', 'bg_u_' || lpad(g::text, 5, '0') FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"_CausalRoot_\" (\"causal_root_key\") SELECT 'c43_deal:bg_d_' || lpad(g::text, 5, '0') FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"_ExternalReceipt_\" (\"port_name\", \"correlation_key\", \"causal_root_key\", \"receipt_seq\", \"received_at_ms\", \"payload_json\", \"subject_entity\", \"subject_id\", \"created_at_ms\", \"updated_at_ms\") SELECT 'p1', 'ck_' || g::text, 'c43_deal:bg_d_' || lpad(g::text, 5, '0'), g, 0, '{}', 'c43_u', 'bg_u_' || lpad(g::text, 5, '0'), 0, 0 FROM generate_series(1, 5000) AS g",
      [],
    )

    // Distribution 1 (primary DEF-C43-01 reproducer): 5,000 rows with 2-element subject_refs,
    // NO VACUUM — only ANALYZE. With fastupdate=on (default), PG pending list forces Seq Scan.
    s41_exec(
      pg,
      "INSERT INTO \"_Idempotency_\" (\"interaction_name\", \"idempotency_key\", \"caller_id\", \"payload_sha256\", \"subject_id\", \"subject_refs\", \"outcome_json\", \"created_at_ms\") SELECT 'create_deal', 'ik_multi_' || lpad(g::text, 5, '0'), 'admin_' || g::text, 'sha', 'bg_u_' || lpad(g::text, 5, '0'), ARRAY['c43_u:bg_u_' || lpad(g::text, 5, '0'), 'c43_u:other_' || lpad(g::text, 5, '0')]::text[], '{}', 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(pg, "ANALYZE", [])
    for op in erase_ops {
      let sql = match op {
        @sql_compiler.SqlPlanOp::SubjectTombstoneLock(sql~, ..)
        | @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
        _ => ""
      }
      if sql.length() > 0 {
        let exp = s41_explain(pg, sql, [@driver.SqlValue::Text("bg_u_00001")])
        if exp.contains("Seq Scan") {
          fail(
            "DEF-C43-01 (multi-element 5k no-VACUUM): Seq Scan detected in EXPLAIN for:\n\{sql}\nPlan:\n\{exp}",
          )
        }
      }
    }

    // Distribution 2: 5,000 rows with 1-element subject_refs, NO VACUUM — only ANALYZE
    s41_exec(pg, "TRUNCATE \"_Idempotency_\"", [])
    s41_exec(
      pg,
      "INSERT INTO \"_Idempotency_\" (\"interaction_name\", \"idempotency_key\", \"caller_id\", \"payload_sha256\", \"subject_id\", \"subject_refs\", \"outcome_json\", \"created_at_ms\") SELECT 'create_deal', 'ik_single_' || lpad(g::text, 5, '0'), 'admin_' || g::text, 'sha', 'bg_u_' || lpad(g::text, 5, '0'), ARRAY['c43_u:bg_u_' || lpad(g::text, 5, '0')]::text[], '{}', 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(pg, "ANALYZE \"_Idempotency_\"", [])
    for op in erase_ops {
      let sql = match op {
        @sql_compiler.SqlPlanOp::SubjectTombstoneLock(sql~, ..)
        | @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
        _ => ""
      }
      if sql.length() > 0 {
        let exp = s41_explain(pg, sql, [@driver.SqlValue::Text("bg_u_00001")])
        if exp.contains("Seq Scan") {
          fail(
            "DEF-C43-01 (single-element 5k no-VACUUM): Seq Scan detected in EXPLAIN for:\n\{sql}\nPlan:\n\{exp}",
          )
        }
      }
    }

    // Distribution 3: 5,000 rows with empty '{}' subject_refs, NO VACUUM — only ANALYZE
    s41_exec(pg, "TRUNCATE \"_Idempotency_\"", [])
    s41_exec(
      pg,
      "INSERT INTO \"_Idempotency_\" (\"interaction_name\", \"idempotency_key\", \"caller_id\", \"payload_sha256\", \"subject_id\", \"subject_refs\", \"outcome_json\", \"created_at_ms\") SELECT 'create_deal', 'ik_empty_' || lpad(g::text, 5, '0'), 'admin_' || g::text, 'sha', 'bg_u_' || lpad(g::text, 5, '0'), '{}'::text[], '{}', 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(pg, "ANALYZE \"_Idempotency_\"", [])
    for op in erase_ops {
      let sql = match op {
        @sql_compiler.SqlPlanOp::SubjectTombstoneLock(sql~, ..)
        | @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
        _ => ""
      }
      if sql.length() > 0 {
        let exp = s41_explain(pg, sql, [@driver.SqlValue::Text("bg_u_00001")])
        if exp.contains("Seq Scan") {
          fail(
            "DEF-C43-01 (empty '{}' 5k no-VACUUM): Seq Scan detected in EXPLAIN for:\n\{sql}\nPlan:\n\{exp}",
          )
        }
      }
    }

    // DDL invariant: idx__Idempotency__subject_refs uses WITH (fastupdate = off)
    let mut found_gin_fastupdate_off = false
    for stmt in @sql_compiler.compile_all_ddl(plan) {
      if stmt.contains("idx__Idempotency__subject_refs") {
        assert_true(stmt.contains("USING GIN (\"subject_refs\")"))
        assert_true(stmt.contains("WITH (fastupdate = off)"))
        assert_true(stmt.contains("WHERE cardinality(\"subject_refs\") > 0"))
        found_gin_fastupdate_off = true
      }
    }
    assert_true(found_gin_fastupdate_off)
  })
}

///|
/// `DEF-C43-02`:
/// End-to-end verification on PG 18.7 (`native` + `js`) that:
/// 1. Zero-policy public root entity `VisibleOr(TargetCol(...), fallback)` compiles and returns
///    the real column value (and `_version`);
/// 2. Zero-policy public `LEFT JOIN` target `VisibleOr(JoinCol(...), fallback)` compiles and
///    returns the real column value when joined row exists, and `fallback` when joined row is `NULL`;
/// 3. Negative zero-regression guards: `Secret` on zero-policy root/join, `CountOnly` root/join,
///    `OnlyToExclude`-only entity, unauthorized guarded branch `VisibleOr`, and missing policy-map
///    key in `compile_expr_sql(VisibleOr)` all remain strictly rejected / Fail-Closed.
async test "def_c43_02: zero-policy public root & LEFT JOIN VisibleOr E2E on PG 18.7 with Fail-Closed/Secret/CountOnly/OnlyToExclude zero-regression" {
  @driver.with_isolated_pg_db("def_c43_02_public_visible_or", async fn(pg) {
    let (auth_pj, ent_pj, (pj_name, _pj_sec)) = @ontology.define_entity(
      C43PubJoin::Witness,
      "c43_pub_join",
      fn(m) {
        let nm = m.registered_string("name")
        let sc = m.registered_secret_string("secret_note")
        (nm, sc)
      },
    )
    let (auth_pr, _, (pr_title, _pr_sec, _pr_partner)) = @ontology.define_entity(
      C43PubRoot::Witness,
      "c43_pub_root",
      fn(m) {
        let tt = m.registered_string("title")
        let sc = m.registered_secret_string("secret_tok")
        let pid = m.fact_ref(ent_pj, "partner_id", nullable=true)
        (tt, sc, pid)
      },
    )
    let (auth_co, ent_co, _) = @ontology.define_entity(
      C43CountOnly::Witness,
      "c43_count_only",
      fn(m) { m.registered_int("v") },
    )
    let (auth_ex, _, _) = @ontology.define_entity(
      C43ExclOnly::Witness,
      "c43_excl_only",
      fn(m) {
        let fl = m.registered_bool("excluded")
        let lb = m.registered_string("label")
        (fl, lb)
      },
    )
    let (auth_gd, _, (gd_owner, gd_pub, gd_priv, _gd_co)) = @ontology.define_entity(
      C43Guarded::Witness,
      "c43_guarded",
      fn(m) {
        let ow = m.fact_string("owner_id")
        let pb = m.registered_string("pub_col")
        let pv = m.registered_string("hidden_col")
        let cid = m.fact_ref(ent_co, "co_id", nullable=true)
        (ow, pb, pv, cid)
      },
    )

    let pj_spec = auth_pj.build_spec()
    let pr_spec = auth_pr.build_spec()
    let co_spec = auth_co.build_spec()
    let ex_spec = auth_ex.build_spec()
    let gd_spec = auth_gd.build_spec()

    // 1. Primary positive E2E: zero-policy public root + zero-policy public LEFT JOIN VisibleOr
    //    (alongside guarded entity VisibleOr to verify policy-restricted Fail-Closed in same plan)
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_c43_02_pos",
        entities=[pj_spec, pr_spec, co_spec, gd_spec],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_gd_pub",
            entity="c43_guarded",
            mode=@ontology.PolicyMode::Allow,
            shows_cols=["pub_col"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
          @ontology.PolicySpec::new(
            name="pol_gd_owner",
            entity="c43_guarded",
            mode=@ontology.PolicyMode::Allow,
            shows_cols=["pub_col", "hidden_col"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="c43_guarded", col="owner_id"),
                @ontology.Expr::CallerId,
              ),
            ),
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_pub_vo",
            entity="c43_pub_root",
            joins=[
              @ontology.QueryJoinHop::new(
                join_alias="jp",
                from_fk_col="partner_id",
                target_entity="c43_pub_join",
              ),
            ],
            projections=[@ontology.project_field(pr_title)],
            computed_projections=[
              (
                "root_vo",
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::TargetCol(
                    entity="c43_pub_root",
                    col="title",
                  ),
                  fallback=@ontology.Expr::LitString("ROOT_FB"),
                ),
              ),
              (
                "join_vo",
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::JoinCol(join_alias="jp", col="name"),
                  fallback=@ontology.Expr::LitString("JOIN_FB"),
                ),
              ),
              (
                "root_ver_vo",
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::TargetCol(
                    entity="c43_pub_root",
                    col="_version",
                  ),
                  fallback=@ontology.Expr::LitInt(-1L),
                ),
              ),
              (
                "join_ver_vo",
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::JoinCol(
                    join_alias="jp",
                    col="_version",
                  ),
                  fallback=@ontology.Expr::LitInt(-1L),
                ),
              ),
            ],
          ),
          @ontology.QuerySpec::new(
            name="q_gd_vo",
            entity="c43_guarded",
            projections=[@ontology.project_field(gd_pub)],
            computed_projections=[
              (
                "hidden_vo",
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::TargetCol(
                    entity="c43_guarded",
                    col="hidden_col",
                  ),
                  fallback=@ontology.Expr::LitString("MASKED"),
                ),
              ),
            ],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    s41_exec(
      pg,
      "INSERT INTO \"c43_pub_join\" (\"id\", \"name\", \"secret_note\") VALUES ('jp1', 'AlphaPartner', 'top_sec_join')",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"c43_pub_root\" (\"id\", \"title\", \"secret_tok\", \"partner_id\") VALUES ('r1', 'RootMatched', 'top_sec_r1', 'jp1'), ('r2', 'RootNullJoin', 'top_sec_r2', NULL)",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"c43_guarded\" (\"id\", \"owner_id\", \"pub_col\", \"hidden_col\", \"co_id\") VALUES ('g1', 'alice', 'PublicInfo', 'AliceSecretCol', NULL)",
      [],
    )

    // Execute zero-policy public root + LEFT JOIN VisibleOr query
    let res_pub = eng.query(
      "q_pub_vo",
      input=@engine.QueryInput::new(caller_id=Some("anon")),
    )
    assert_eq(res_pub.rows.length(), 2)
    let mut saw_r1 = false
    let mut saw_r2 = false
    for row in res_pub.rows {
      match s41_row_text(row, "id") {
        Some("r1") => {
          saw_r1 = true
          assert_eq(s41_row_text(row, "root_vo"), Some("RootMatched"))
          assert_eq(s41_row_text(row, "join_vo"), Some("AlphaPartner"))
          assert_eq(s41_row_int(row, "root_ver_vo"), Some(1L))
          assert_eq(s41_row_int(row, "join_ver_vo"), Some(1L))
        }
        Some("r2") => {
          saw_r2 = true
          assert_eq(s41_row_text(row, "root_vo"), Some("RootNullJoin"))
          assert_eq(s41_row_text(row, "join_vo"), Some("JOIN_FB"))
          assert_eq(s41_row_int(row, "root_ver_vo"), Some(1L))
          assert_eq(s41_row_int(row, "join_ver_vo"), Some(-1L))
        }
        Some(other) => fail("unexpected row id: \{other}")
        None => fail("unexpected missing row id")
      }
    }
    assert_true(saw_r1 && saw_r2)

    // Guarded entity Fail-Closed check: unauthorized caller gets fallback, owner gets real value
    let res_gd_eve = eng.query(
      "q_gd_vo",
      input=@engine.QueryInput::new(caller_id=Some("eve")),
    )
    assert_eq(res_gd_eve.rows.length(), 1)
    assert_eq(s41_row_text(res_gd_eve.rows[0], "hidden_vo"), Some("MASKED"))

    let res_gd_alice = eng.query(
      "q_gd_vo",
      input=@engine.QueryInput::new(caller_id=Some("alice")),
    )
    assert_eq(res_gd_alice.rows.length(), 1)
    assert_eq(
      s41_row_text(res_gd_alice.rows[0], "hidden_vo"),
      Some("AliceSecretCol"),
    )

    // Missing policy key in compile_expr_sql(VisibleOr) stays Fail-Closed
    let unauth_sql = @sql_compiler.compile_expr_sql(
      @ontology.Expr::VisibleOr(
        col_expr=@ontology.Expr::JoinCol(join_alias="jp", col="name"),
        fallback=@ontology.Expr::LitString("JOIN_FB"),
      ),
    )
    assert_false(unauth_sql.contains("\"name\""))
    assert_true(unauth_sql.contains("'JOIN_FB'"))

    // 2. Negative zero-regression checks: Secret on zero-policy root & join rejected
    let r_sec_root : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_c43_02_sec_root",
          entities=[pj_spec, pr_spec],
          queries=[
            @ontology.QuerySpec::new(
              name="q_sec_root",
              entity="c43_pub_root",
              projections=[@ontology.project_field(pr_title)],
              computed_projections=[
                (
                  "leak",
                  @ontology.Expr::VisibleOr(
                    col_expr=@ontology.Expr::TargetCol(
                      entity="c43_pub_root",
                      col="secret_tok",
                    ),
                    fallback=@ontology.Expr::LitString("FB"),
                  ),
                ),
              ],
            ),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    assert_true(
      r_sec_root is Err(@plan.PlanError::SecretColumnProjectionForbidden(..)),
    )

    let r_sec_join : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_c43_02_sec_join",
          entities=[pj_spec, pr_spec],
          queries=[
            @ontology.QuerySpec::new(
              name="q_sec_join",
              entity="c43_pub_root",
              joins=[
                @ontology.QueryJoinHop::new(
                  join_alias="jp",
                  from_fk_col="partner_id",
                  target_entity="c43_pub_join",
                ),
              ],
              projections=[@ontology.project_field(pr_title)],
              computed_projections=[
                (
                  "leak",
                  @ontology.Expr::VisibleOr(
                    col_expr=@ontology.Expr::JoinCol(
                      join_alias="jp",
                      col="secret_note",
                    ),
                    fallback=@ontology.Expr::LitString("FB"),
                  ),
                ),
              ],
            ),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    assert_true(
      r_sec_join is Err(@plan.PlanError::SecretColumnProjectionForbidden(..)),
    )

    // 3. Negative zero-regression: CountOnly root & join rejected
    let r_co_root : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_c43_02_co_root",
          entities=[co_spec],
          policies=[
            @ontology.PolicySpec::new(
              name="pol_co",
              entity="c43_count_only",
              mode=@ontology.PolicyMode::CountOnly,
              shows_cols=[],
              predicate=@ontology.PolicyExpr::AllowAll,
            ),
          ],
          queries=[
            @ontology.QuerySpec::new(
              name="q_co_root",
              entity="c43_count_only",
              computed_projections=[
                (
                  "leak",
                  @ontology.Expr::VisibleOr(
                    col_expr=@ontology.Expr::TargetCol(
                      entity="c43_count_only",
                      col="v",
                    ),
                    fallback=@ontology.Expr::LitInt(0L),
                  ),
                ),
              ],
            ),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    assert_true(r_co_root is Err(@plan.PlanError::CountOnlyViolation(..)))

    let r_co_join : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_c43_02_co_join",
          entities=[co_spec, gd_spec],
          policies=[
            @ontology.PolicySpec::new(
              name="pol_co",
              entity="c43_count_only",
              mode=@ontology.PolicyMode::CountOnly,
              shows_cols=[],
              predicate=@ontology.PolicyExpr::AllowAll,
            ),
          ],
          queries=[
            @ontology.QuerySpec::new(
              name="q_co_join",
              entity="c43_guarded",
              joins=[
                @ontology.QueryJoinHop::new(
                  join_alias="jco",
                  from_fk_col="co_id",
                  target_entity="c43_count_only",
                ),
              ],
              projections=[@ontology.project_field(gd_pub)],
              computed_projections=[
                (
                  "leak",
                  @ontology.Expr::VisibleOr(
                    col_expr=@ontology.Expr::JoinCol(join_alias="jco", col="v"),
                    fallback=@ontology.Expr::LitInt(0L),
                  ),
                ),
              ],
            ),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    assert_true(r_co_join is Err(@plan.PlanError::CountOnlyViolation(..)))

    // 4. Negative zero-regression: OnlyToExclude without Allow/OnlyBy rejected
    let r_excl_only : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_c43_02_excl_only",
          entities=[ex_spec],
          policies=[
            @ontology.PolicySpec::new(
              name="pol_ex",
              entity="c43_excl_only",
              mode=@ontology.PolicyMode::OnlyToExclude,
              shows_cols=[],
              predicate=@ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(
                    entity="c43_excl_only",
                    col="excluded",
                  ),
                  @ontology.Expr::LitBool(true),
                ),
              ),
            ),
          ],
          queries=[
            @ontology.QuerySpec::new(name="q_ex_vo", entity="c43_excl_only", computed_projections=[
              (
                "vo_lb",
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::TargetCol(
                    entity="c43_excl_only",
                    col="label",
                  ),
                  fallback=@ontology.Expr::LitString("FB"),
                ),
              ),
            ]),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    assert_true(
      r_excl_only is Err(@plan.PlanError::OnlyToExcludeCannotGrantAccess(..)),
    )

    let _ = (pj_name, gd_owner, gd_priv)
  })
}
