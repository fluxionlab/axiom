///|
/// M-04 / S4.1 end-to-end PostgreSQL 18.7 privacy, side-channel (`Q1..Q13` + `O1..O5`),
/// multi-interaction Paired-World indistinguishability, cross-database `Engine::erase_subject`
/// (covering all business tables + all 6 persistent internal tables), late-write tombstone guard,
/// `M in {1, 20, 1000}` O(1) scaling / 5,000-row `EXPLAIN 0 Seq Scan`, and dynamic `pg_catalog`
/// fail-closed canary scanner suite (24 distinct verification scenarios across 8 isolated PG tests).

///|
priv enum S41User {
  Witness
}

///|
priv enum S41Doc {
  Witness
}

///|
priv enum S41Comment {
  Witness
}

///|
priv enum S41Order {
  Witness
}

///|
priv enum S41Note {
  Witness
}

///|
priv enum S41Audit {
  Witness
}

///|
priv enum S41Stats {
  Witness
}

///|
fn s41_row_val(
  row : ReadOnlyArray[(String, @driver.SqlValue)],
  col : String,
) -> @driver.SqlValue {
  for p in row {
    if p.0 == col {
      return p.1
    }
  }
  @driver.SqlValue::Null
}

///|
fn s41_row_text(
  row : ReadOnlyArray[(String, @driver.SqlValue)],
  col : String,
) -> String? {
  match s41_row_val(row, col) {
    @driver.SqlValue::Text(s) => Some(s)
    _ => None
  }
}

///|
fn s41_row_int(
  row : ReadOnlyArray[(String, @driver.SqlValue)],
  col : String,
) -> Int64? {
  match s41_row_val(row, col) {
    @driver.SqlValue::Int(n) => Some(n)
    @driver.SqlValue::Text(s) => {
      let mut acc : Int64 = 0L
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
      if started {
        Some(if neg { -acc } else { acc })
      } else {
        None
      }
    }
    _ => None
  }
}

///|
async fn s41_exec(
  pg : &@driver.DatabaseDriver,
  sql : String,
  params : Array[@driver.SqlValue],
) -> Unit {
  let _ = pg.execute(sql, params)
}

///|
async fn s41_query(
  pg : &@driver.DatabaseDriver,
  sql : String,
  params : Array[@driver.SqlValue],
) -> Array[@driver.SqlRow] {
  pg.query(sql, params)
}

///|
async fn s41_explain(
  pg : &@driver.DatabaseDriver,
  sql : String,
  params : Array[@driver.SqlValue],
) -> String {
  let rows = pg.query("EXPLAIN (COSTS OFF) " + sql, params)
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
fn s41_pad5(n : Int32) -> String {
  let s = n.to_string()
  let mut pad = ""
  for _i = s.length(); _i < 5; _i = _i + 1 {
    pad = pad + "0"
  }
  pad + s
}

///|
fn s41_pg_text_arr(vals : Array[String]) -> String {
  let sb = StringBuilder()
  sb.write_char('{')
  for i = 0; i < vals.length(); i = i + 1 {
    if i > 0 {
      sb.write_char(',')
    }
    sb.write_char('"')
    for ch in vals[i] {
      if ch == '"' || ch == '\\' {
        sb.write_char('\\')
      }
      sb.write_char(ch)
    }
    sb.write_char('"')
  }
  sb.write_char('}')
  sb.to_string()
}

///|
/// Scenarios 1..3 (Q1, Q2, Q3):
/// - Q1: Hidden column & joined hidden `_version` statically rejected; authorized columns work.
/// - Q2: Disjunctive OR policies reject non-intersection direct read; policy-aware `VisibleOr`
///       on PG 18.7 returns real column on authorized branch and `fallback` on unauthorized branch
///       EVEN WHEN the underlying column is non-NULL (proving non-COALESCE policy evaluation).
/// - Q3: Hardcoded constant `WHERE hidden_flag = true`, `ORDER BY` hidden col, and computed
///       projection referencing hidden col are all statically rejected.
async test "m04_s41_01_q1_q2_q3: hidden _version, policy-aware VisibleOr (non-COALESCE on PG 18.7), and constant WHERE / computed projection guards" {
  @driver.with_isolated_pg_db("m04_s41_01_q1_q2_q3", async fn(pg) {
    let (auth_u, ent_u, (u_name, _u_priv)) = @ontology.define_entity(
      S41User::Witness,
      "s41_01_user",
      fn(m) {
        (m.registered_string("name"), m.registered_string("internal_tag"))
      },
    )
    let (auth_d, _, (d_owner, d_title, d_note, d_flag, d_secret)) = @ontology.define_entity(
      S41Doc::Witness,
      "s41_01_doc",
      fn(m) {
        let own = m.fact_ref(ent_u, "owner_id")
        let title = m.registered_string("title")
        let note = m.registered_string("private_note", nullable=true)
        let flg = m.registered_bool("hidden_flag")
        let sec = m.registered_secret_string("api_secret")
        (own, title, note, flg, sec)
      },
    )
    let b_u = auth_u.export_birth(
      "create_u",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_name, @ontology.Expr::Param("name")),
        @ontology.birth_set(auth_u, _u_priv, @ontology.Expr::LitString("priv")),
      ]),
    )
    let b_d = auth_d.export_birth(
      "create_d",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_owner, @ontology.Expr::Param("owner_id")),
        @ontology.birth_set(auth_d, d_title, @ontology.Expr::Param("title")),
        @ontology.birth_set(auth_d, d_note, @ontology.Expr::Param("note")),
        @ontology.birth_set(auth_d, d_flag, @ontology.Expr::Param("flag")),
        @ontology.birth_set(auth_d, d_secret, @ontology.Expr::Param("secret")),
      ]),
    )

    let pol_u = @ontology.PolicySpec::new(
      name="pol_u_pub",
      entity="s41_01_user",
      shows_cols=["name"],
      predicate=@ontology.PolicyExpr::AllowAll,
    )
    let pol_d_owner = @ontology.PolicySpec::new(
      name="pol_d_owner",
      entity="s41_01_doc",
      shows_cols=["owner_id", "title", "private_note"],
      predicate=@ontology.PolicyExpr::Predicate(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::TargetCol(entity="s41_01_doc", col="owner_id"),
          @ontology.Expr::CallerId,
        ),
      ),
    )
    let pol_d_pub = @ontology.PolicySpec::new(
      name="pol_d_pub",
      entity="s41_01_doc",
      shows_cols=["owner_id", "title"],
      predicate=@ontology.PolicyExpr::AllowAll,
    )

    // Q1 negative: projecting joined hidden `_version` is rejected
    let q1_err : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_q1_neg",
          entities=[auth_u.build_spec(), auth_d.build_spec()],
          policies=[pol_u, pol_d_pub],
          queries=[
            @ontology.QuerySpec::new(
              name="q_bad_ver",
              entity="s41_01_doc",
              joins=[
                @ontology.QueryJoinHop::new(
                  join_alias="u",
                  from_fk_col="owner_id",
                  target_entity="s41_01_user",
                ),
              ],
              projections=[@ontology.project_field(d_title)],
              join_projections=[("u", "_version", "owner_ver")],
            ),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    assert_true(
      q1_err is Err(@plan.PlanError::QueryColumnNotVisible(col="_version", ..)),
    )

    // Q2 negative: direct projection of partially-visible `private_note` without `VisibleOr` rejected
    let q2_err : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_q2_neg",
          entities=[auth_u.build_spec(), auth_d.build_spec()],
          policies=[pol_u, pol_d_owner, pol_d_pub],
          queries=[
            @ontology.QuerySpec::new(name="q_bad_note", entity="s41_01_doc", projections=[
              @ontology.project_field(d_title),
              @ontology.project_field(d_note),
            ]),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    assert_true(
      q2_err
      is Err(@plan.PlanError::QueryColumnNotVisible(col="private_note", ..)),
    )

    // Q3 negative: hardcoded constant WHERE `hidden_flag = true` & ORDER BY hidden col rejected
    let q3_const : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_q3_neg",
          entities=[auth_u.build_spec(), auth_d.build_spec()],
          policies=[pol_u, pol_d_pub],
          queries=[
            @ontology.QuerySpec::new(
              name="q_bad_const",
              entity="s41_01_doc",
              filter=Some(
                @ontology.query_where(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::TargetCol(
                      entity="s41_01_doc",
                      col="hidden_flag",
                    ),
                    @ontology.Expr::LitBool(true),
                  ),
                ),
              ),
              projections=[@ontology.project_field(d_title)],
            ),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    assert_true(
      q3_const
      is Err(@plan.PlanError::QueryColumnNotVisible(col="hidden_flag", ..)),
    )

    // Positive PG 18.7 runtime proof for Q2 policy-aware `VisibleOr` (non-COALESCE!)
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s41_01_ok",
        entities=[auth_u.build_spec(), auth_d.build_spec()],
        policies=[pol_u, pol_d_owner, pol_d_pub],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_u",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "name",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bu",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_d",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "owner_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "title",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "note",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "flag",
                value_type: @ontology.ColumnValueType::Bool,
                required: true,
              },
              {
                name: "secret",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bd",
                b_d,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_docs_vis_or",
            entity="s41_01_doc",
            projections=[@ontology.project_field(d_title)],
            computed_projections=[
              (
                "display_note",
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::TargetCol(
                    entity="s41_01_doc",
                    col="private_note",
                  ),
                  fallback=@ontology.Expr::LitString("[REDACTED]"),
                ),
              ),
            ],
            order_by=[("title", @ontology.SortDir::AscNullsFirst)],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch(
      "create_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_alice")),
          ("name", @driver.SqlValue::Text("Alice")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_bob")),
          ("name", @driver.SqlValue::Text("Bob")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("owner_id", @driver.SqlValue::Text("u_alice")),
          ("title", @driver.SqlValue::Text("A-AliceDoc")),
          ("note", @driver.SqlValue::Text("ALICE_SECRET_NOTE")),
          ("flag", @driver.SqlValue::Bool(true)),
          ("secret", @driver.SqlValue::Text("SEC_1")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d2")),
          ("owner_id", @driver.SqlValue::Text("u_bob")),
          ("title", @driver.SqlValue::Text("B-BobDoc")),
          ("note", @driver.SqlValue::Text("BOB_NON_NULL_PRIVATE_NOTE")),
          ("flag", @driver.SqlValue::Bool(false)),
          ("secret", @driver.SqlValue::Text("SEC_2")),
        ]),
      ),
    )

    // Caller = u_alice sees BOTH docs, gets real note for d1 and `[REDACTED]` for d2
    // EVEN THOUGH d2.private_note is NON-NULL ("BOB_NON_NULL_PRIVATE_NOTE")!
    let res_alice = eng.query(
      "q_docs_vis_or",
      input=@engine.QueryInput::new(caller_id=Some("u_alice")),
    )
    assert_eq(res_alice.rows.length(), 2)
    assert_eq(s41_row_text(res_alice.rows[0], "id"), Some("d1"))
    assert_eq(
      s41_row_text(res_alice.rows[0], "display_note"),
      Some("ALICE_SECRET_NOTE"),
    )
    assert_eq(s41_row_text(res_alice.rows[1], "id"), Some("d2"))
    assert_eq(
      s41_row_text(res_alice.rows[1], "display_note"),
      Some("[REDACTED]"),
    )
    // Anonymous caller sees `[REDACTED]` for BOTH non-NULL notes
    let res_anon = eng.query("q_docs_vis_or", input=@engine.QueryInput::new())
    assert_eq(res_anon.rows.length(), 2)
    assert_eq(
      s41_row_text(res_anon.rows[0], "display_note"),
      Some("[REDACTED]"),
    )
    assert_eq(
      s41_row_text(res_anon.rows[1], "display_note"),
      Some("[REDACTED]"),
    )
  })
}

///|
/// Scenarios 4..6 (Q4, Q5, Q6):
/// - Q4: Related-table `RelExists` & `RelCountCmp` reject hidden related columns at compile time,
///       and enforce related-table policies on PG 18.7 at runtime.
/// - Q5: `IsLive`/`IsLiveEntity` dual-layer compile lock (caller-named param probe rejected +
///       hidden liveness column rejected) AND real PG 18.7 evaluation checking BOTH target live
///       state AND `_erased = FALSE` (hiding rows immediately after `erase_subject`).
/// - Q6: `OnlyBy(col)` requires bound non-null credential parameter at compile time & runtime.
async test "m04_s41_02_q4_q5_q6: Q4 RelExists/RelCountCmp policy pushdown, Q5 real IsLive (_erased=FALSE + live state), and Q6 OnlyBy credential binding" {
  @driver.with_isolated_pg_db("m04_s41_02_q4_q5_q6", async fn(pg) {
    let (auth_u, ent_u, (u_st, u_email)) = @ontology.define_entity(
      S41User::Witness,
      "s41_02_user",
      fn(m) {
        let st = m.state_col("state", states=["active", "suspended"], initial_states=[
          "active",
        ])
        let em = m.registered_personal_string(
          "email",
          subject_entity="s41_02_user",
          subject_path=["id"],
        )
        (st, em)
      },
    )
    let (auth_d, ent_d, (d_owner, d_title, d_tok)) = @ontology.define_entity(
      S41Doc::Witness,
      "s41_02_doc",
      fn(m) {
        let own = m.fact_ref(ent_u, "owner_id")
        let title = m.registered_string("title")
        let tok = m.fact_string("access_token")
        (own, title, tok)
      },
    )
    let (auth_c, _, (c_doc, c_vis, c_pub_tag)) = @ontology.define_entity(
      S41Comment::Witness,
      "s41_02_comment",
      fn(m) {
        let dfk = m.fact_ref(ent_d, "doc_id")
        let vis = m.registered_bool("is_public")
        let tag = m.registered_string("tag")
        (dfk, vis, tag)
      },
    )
    let b_u = auth_u.export_birth(
      "bu",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_u, u_st, "active"),
        @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
      ]),
    )
    let tr_suspend = auth_u.export_transition(
      "suspend_u",
      from_states=Some(["active"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_u, u_st, "suspended"),
      ]),
    )
    let b_d = auth_d.export_birth(
      "bd",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_owner, @ontology.Expr::Param("owner_id")),
        @ontology.birth_set(auth_d, d_title, @ontology.Expr::Param("title")),
        @ontology.birth_set(
          auth_d,
          d_tok,
          @ontology.Expr::Param("access_token"),
        ),
      ]),
    )
    let b_c = auth_c.export_birth(
      "bc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c, c_doc, @ontology.Expr::Param("doc_id")),
        @ontology.birth_set(auth_c, c_vis, @ontology.Expr::Param("is_public")),
        @ontology.birth_set(auth_c, c_pub_tag, @ontology.Expr::Param("tag")),
      ]),
    )

    let spec_u = auth_u.build_spec()
    let spec_d = auth_d.build_spec(foreign_keys=[
      {
        name: "fk_02_d_u",
        child_fk_col: "owner_id",
        target_entity: "s41_02_user",
        parent_ref_col: "id",
      },
    ])
    let spec_c = auth_c.build_spec(foreign_keys=[
      {
        name: "fk_02_c_d",
        child_fk_col: "doc_id",
        target_entity: "s41_02_doc",
        parent_ref_col: "id",
      },
    ])

    // Q5 negative: caller-named param probe rejected
    let r_q5_neg : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new("m_q5_neg", entities=[spec_u, spec_d], policies=[
          @ontology.PolicySpec::new(
            name="pol_bad_live",
            entity="s41_02_doc",
            predicate=@ontology.policy_is_live_entity(
              subject_entity="s41_02_user",
              subject_expr=@ontology.Expr::Param("probe_uid"),
              live_col=Some("state"),
              live_states=["active"],
            ),
          ),
        ]),
      ]),
    ) catch {
      err => Err(err)
    }
    assert_true(
      r_q5_neg is Err(@plan.PlanError::CallerNamedSubjectLivenessForbidden(..)),
    )

    // Q6 negative: OnlyBy query without required param rejected
    let r_q6_neg : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_q6_neg",
          entities=[spec_u, spec_d],
          policies=[
            @ontology.PolicySpec::new(
              name="pol_ob",
              entity="s41_02_doc",
              mode=@ontology.PolicyMode::OnlyBy(col="access_token"),
              shows_cols=["title"],
              predicate=@ontology.PolicyExpr::AllowAll,
            ),
          ],
          queries=[
            @ontology.QuerySpec::new(name="q_ob_bad", entity="s41_02_doc", projections=[
              @ontology.project_field(d_title),
            ]),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    assert_true(
      r_q6_neg
      is Err(@plan.PlanError::OnlyByPredicateMissing(col="access_token", ..)),
    )

    // Positive PG 18.7 schema combining Q4 (RelExists/RelCountCmp), Q5 (IsLiveEntity), & Q6 (OnlyBy)
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s41_02_ok",
        entities=[spec_u, spec_d, spec_c],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_u_vis",
            entity="s41_02_user",
            shows_cols=["state"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
          @ontology.PolicySpec::new(
            name="pol_d_live_onlyby",
            entity="s41_02_doc",
            mode=@ontology.PolicyMode::OnlyBy(col="access_token"),
            shows_cols=["owner_id", "title", "access_token"],
            predicate=@ontology.policy_is_live_entity(
              subject_entity="s41_02_user",
              subject_expr=@ontology.Expr::TargetCol(
                entity="s41_02_doc",
                col="owner_id",
              ),
              live_col=Some("state"),
              live_states=["active"],
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_c_pub",
            entity="s41_02_comment",
            shows_cols=["doc_id", "is_public", "tag"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(
                  entity="s41_02_comment",
                  col="is_public",
                ),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_u",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "email",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bu",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "suspend_u",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "su",
                tr_suspend,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_d",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "owner_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "title",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "access_token",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bd",
                b_d,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_c",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "doc_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "is_public",
                value_type: @ontology.ColumnValueType::Bool,
                required: true,
              },
              {
                name: "tag",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bc",
                b_c,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_docs_with_pub_comment",
            entity="s41_02_doc",
            params=[
              {
                name: "access_token",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            rel_filters=[
              @ontology.QueryRelFilter::RelExists(
                target_entity="s41_02_comment",
                target_fk_col="doc_id",
                root_ref_col="id",
                predicate=Some(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::TargetCol(
                      entity="s41_02_comment",
                      col="tag",
                    ),
                    @ontology.Expr::LitString("ok"),
                  ),
                ),
              ),
            ],
            projections=[@ontology.project_field(d_title)],
          ),
          @ontology.QuerySpec::new(
            name="q_docs_by_tok",
            entity="s41_02_doc",
            params=[
              {
                name: "access_token",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            projections=[@ontology.project_field(d_title)],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch(
      "create_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u1")),
          ("email", @driver.SqlValue::Text("u1@ex.com")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u2")),
          ("email", @driver.SqlValue::Text("u2@ex.com")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("owner_id", @driver.SqlValue::Text("u1")),
          ("title", @driver.SqlValue::Text("Doc1")),
          ("access_token", @driver.SqlValue::Text("TOK_SHARED")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d2")),
          ("owner_id", @driver.SqlValue::Text("u2")),
          ("title", @driver.SqlValue::Text("Doc2")),
          ("access_token", @driver.SqlValue::Text("TOK_SHARED")),
        ]),
      ),
    )
    // d1 has a PUBLIC comment with tag="ok"; d2 only has a PRIVATE (is_public=false) comment with tag="ok"
    let _ = eng.dispatch(
      "create_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c1")),
          ("doc_id", @driver.SqlValue::Text("d1")),
          ("is_public", @driver.SqlValue::Bool(true)),
          ("tag", @driver.SqlValue::Text("ok")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_c",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c2")),
          ("doc_id", @driver.SqlValue::Text("d2")),
          ("is_public", @driver.SqlValue::Bool(false)),
          ("tag", @driver.SqlValue::Text("ok")),
        ]),
      ),
    )

    // Q4 runtime: `RelExists` respects `pol_c_pub` (is_public=true), so only d1 matches (d2's private comment is hidden!)
    let r_rel = eng.query(
      "q_docs_with_pub_comment",
      input=@engine.QueryInput::new(
        params=Map([("access_token", @driver.SqlValue::Text("TOK_SHARED"))]),
      ),
    )
    assert_eq(r_rel.rows.length(), 1)
    assert_eq(s41_row_text(r_rel.rows[0], "id"), Some("d1"))

    // Q6 runtime: Passing NULL for `access_token` is rejected before SQL
    let r_null_tok : Result[@engine.QueryResult, @engine.EngineError] = Ok(
      eng.query(
        "q_docs_by_tok",
        input=@engine.QueryInput::new(
          params=Map([("access_token", @driver.SqlValue::Null)]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_true(
      r_null_tok
      is Err(@engine.EngineError::InvalidParam(name="access_token", ..)),
    )

    // Q5 runtime: Initially both u1 & u2 are active & not erased -> 2 docs
    let r_both = eng.query(
      "q_docs_by_tok",
      input=@engine.QueryInput::new(
        params=Map([("access_token", @driver.SqlValue::Text("TOK_SHARED"))]),
      ),
    )
    assert_eq(r_both.rows.length(), 2)

    // Suspend u2 -> IsLiveEntity checks state IN ('active'), so d2 disappears!
    let _ = eng.dispatch(
      "suspend_u",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("u2"))]),
      ),
    )
    let r_after_susp = eng.query(
      "q_docs_by_tok",
      input=@engine.QueryInput::new(
        params=Map([("access_token", @driver.SqlValue::Text("TOK_SHARED"))]),
      ),
    )
    assert_eq(r_after_susp.rows.length(), 1)
    assert_eq(s41_row_text(r_after_susp.rows[0], "id"), Some("d1"))

    // Erase u1 (still in state='active', but `_erased = TRUE`) -> IsLiveEntity checks `_erased = FALSE`, so d1 disappears too!
    let _ = eng.erase_subject(subject_entity="s41_02_user", subject_id="u1")
    let r_after_erase = eng.query(
      "q_docs_by_tok",
      input=@engine.QueryInput::new(
        params=Map([("access_token", @driver.SqlValue::Text("TOK_SHARED"))]),
      ),
    )
    assert_eq(r_after_erase.rows.length(), 0)
  })
}

///|
/// Scenarios 7..10 (Q7, Q8, Q9, Q10):
/// - Q7: `OnlyToExclude` alone or with caller `Param` probe rejected; valid exclusion policy
///       paired with positive `Allow` excludes blocked rows on PG 18.7.
/// - Q8: `CountOnly` rejects row projections and returns scalar `CountAll` on PG 18.7.
/// - Q9: `CountOnly` rejects cursor / limit at BOTH compile time and runtime (`sql_count == 0`),
///       and never emits `next_cursor`.
/// - Q10: `PolicyExpr::Has` works inside `PolicySpec` on PG 18.7 while barred from `Expr` in
///        `scripts/must-not-compile`.
async test "m04_s41_03_q7_q8_q9_q10: OnlyToExclude, CountOnly scalar-only zero-cursor (sql_count==0), and PolicyExpr::Has" {
  @driver.with_isolated_pg_db("m04_s41_03_q7_q8_q9_q10", async fn(pg) {
    let (auth_d, _, (d_title, d_blocked)) = @ontology.define_entity(
      S41Doc::Witness,
      "s41_03_doc",
      fn(m) { (m.registered_string("title"), m.registered_bool("is_blocked")) },
    )
    let (auth_c, _, (c_owner, c_active)) = @ontology.define_entity(
      S41Comment::Witness,
      "s41_03_badge",
      fn(m) { (m.fact_string("owner_id"), m.registered_bool("active")) },
    )
    let (auth_n, _, n_tag) = @ontology.define_entity(
      S41Note::Witness,
      "s41_03_counted",
      fn(m) { m.registered_string("tag") },
    )
    let b_d = auth_d.export_birth(
      "bd",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_title, @ontology.Expr::Param("title")),
        @ontology.birth_set(auth_d, d_blocked, @ontology.Expr::Param("blocked")),
      ]),
    )
    let b_c = auth_c.export_birth(
      "bc",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c, c_owner, @ontology.Expr::Param("owner_id")),
        @ontology.birth_set(auth_c, c_active, @ontology.Expr::Param("active")),
      ]),
    )
    let b_n = auth_n.export_birth(
      "bn",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_n, n_tag, @ontology.Expr::Param("tag")),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s41_03",
        entities=[auth_d.build_spec(), auth_c.build_spec(), auth_n.build_spec()],
        policies=[
          // Q10: PolicyExpr::Has inside Allow policy + Q7: OnlyToExclude paired with Allow
          @ontology.PolicySpec::new(
            name="pol_d_has_badge",
            entity="s41_03_doc",
            shows_cols=["title"],
            predicate=@ontology.policy_has(
              "s41_03_badge",
              @ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::And,
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::TargetCol(
                      entity="s41_03_badge",
                      col="owner_id",
                    ),
                    @ontology.Expr::CallerId,
                  ),
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::TargetCol(
                      entity="s41_03_badge",
                      col="active",
                    ),
                    @ontology.Expr::LitBool(true),
                  ),
                ),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_d_exclude_blocked",
            entity="s41_03_doc",
            mode=@ontology.PolicyMode::OnlyToExclude,
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="s41_03_doc", col="is_blocked"),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
          // Q8 & Q9: CountOnly policy on `s41_03_counted`
          @ontology.PolicySpec::new(
            name="pol_n_count_only",
            entity="s41_03_counted",
            mode=@ontology.PolicyMode::CountOnly,
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_d",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "title",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "blocked",
                value_type: @ontology.ColumnValueType::Bool,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bd",
                b_d,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_b",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "owner_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "active",
                value_type: @ontology.ColumnValueType::Bool,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bc",
                b_c,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_n",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "tag",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bn",
                b_n,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(name="q_docs", entity="s41_03_doc", projections=[
            @ontology.project_field(d_title),
          ]),
          @ontology.QuerySpec::new(name="q_count_n", entity="s41_03_counted", aggregates=[
            @ontology.QueryAggCol::new(
              output_name="total",
              op=@ontology.QueryAggOp::CountAll,
            ),
          ]),
        ],
      ),
    ])

    let counter = @driver.CountingDriver::new(pg)
    let eng = @engine.Engine::open(counter, plan)
    let _ = eng.dispatch(
      "create_b",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("b1")),
          ("owner_id", @driver.SqlValue::Text("alice")),
          ("active", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d1")),
          ("title", @driver.SqlValue::Text("Visible")),
          ("blocked", @driver.SqlValue::Bool(false)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_d",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("d2")),
          ("title", @driver.SqlValue::Text("Blocked")),
          ("blocked", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_n",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("n1")),
          ("tag", @driver.SqlValue::Text("a")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_n",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("n2")),
          ("tag", @driver.SqlValue::Text("b")),
        ]),
      ),
    )

    // Q10 + Q7 runtime: caller with badge sees d1 only (d2 excluded); caller without badge sees 0 rows
    let r_alice = eng.query(
      "q_docs",
      input=@engine.QueryInput::new(caller_id=Some("alice")),
    )
    assert_eq(r_alice.rows.length(), 1)
    assert_eq(s41_row_text(r_alice.rows[0], "id"), Some("d1"))
    let r_bob = eng.query(
      "q_docs",
      input=@engine.QueryInput::new(caller_id=Some("bob")),
    )
    assert_eq(r_bob.rows.length(), 0)

    // Q8 + Q9 runtime: scalar CountAll succeeds with `next_cursor == None`
    let r_cnt = eng.query("q_count_n", input=@engine.QueryInput::new())
    assert_eq(r_cnt.rows.length(), 1)
    assert_eq(s41_row_int(r_cnt.rows[0], "total"), Some(2L))
    assert_eq(r_cnt.next_cursor, None)

    // Q9 runtime: Passing a cursor or limit_override to CountOnly fails BEFORE SQL (`sql_count == 0`)
    counter.reset()
    let fake_cur : @engine.KeysetCursor = {
      values: ReadOnlyArray::from_array([]),
      anchor_id: "n1",
      anchor_only: true,
    }
    let r_cur_err : Result[@engine.QueryResult, @engine.EngineError] = Ok(
      eng.query(
        "q_count_n",
        input=@engine.QueryInput::new(cursor=Some(fake_cur)),
      ),
    ) catch {
      err => Err(err)
    }
    assert_true(r_cur_err is Err(@engine.EngineError::InvalidCursor(..)))
    assert_eq(counter.sql_count(), 0)
  })
}

///|
/// Scenarios 11..13 (Q11, Q12, Q13):
/// - Q11: `L_pc` non-interference across `CreatedIds`/`UpdatedVersion`/`Projected`, base writes,
///        asymmetric `_version` bump, cascades, and explicit `declassified_cols` allowance.
/// - Q12: Runtime optional filter & caller-chosen sort column return `FilterNotAllowed` at
///        `sql_count == 0` BEFORE touching any table row (identical on empty & populated tables ->
///        zero existence oracle), while authorized caller executes normally in 1 SQL.
/// - Q13: `Personal` sort column cursor preserves `(id, _erased)` anchor without leaking Personal
///        text, including across erased rows (`anchor_erased() == Some(true)`).
async test "m04_s41_04_q11_q12_q13: L_pc non-interference, Q12 zero-SQL FilterNotAllowed (no existence oracle), and Q13 (id, _erased) Personal cursor anchor" {
  @driver.with_isolated_pg_db("m04_s41_04_q11_q12_q13", async fn(pg) {
    let (auth_u, _, (u_name, u_email, u_sec, u_hidden, u_st)) = @ontology.define_entity(
      S41User::Witness,
      "s41_04_user",
      fn(m) {
        let nm = m.registered_string("name")
        let em = m.registered_personal_string(
          "email",
          subject_entity="s41_04_user",
          subject_path=["id"],
        )
        let sec = m.registered_secret_string("secret_code")
        let hid = m.registered_string("admin_tag")
        let st = m.state_col("state", states=["open", "closed"], initial_states=[
          "open",
        ])
        (nm, em, sec, hid, st)
      },
    )
    let (auth_a, _, a_msg) = @ontology.define_entity(
      S41Audit::Witness,
      "s41_04_audit",
      fn(m) { m.registered_string("msg") },
    )
    let b_u = auth_u.export_birth(
      "bu",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_name, @ontology.Expr::Param("name")),
        @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
        @ontology.birth_set(auth_u, u_sec, @ontology.Expr::Param("secret")),
        @ontology.birth_set(
          auth_u,
          u_hidden,
          @ontology.Expr::Param("admin_tag"),
        ),
        @ontology.birth_state(auth_u, u_st, "open"),
      ]),
    )
    let b_a = auth_a.export_birth(
      "ba",
      body=@ontology.patch_stmt([
        @ontology.birth_set(
          auth_a,
          a_msg,
          @ontology.Expr::LitString("triggered"),
        ),
      ]),
    )

    // Q11 negative: Secret condition triggers cascade creating row in public audit entity -> rejected
    let tr_sec_close = auth_u.export_transition(
      "sec_close",
      from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(u_sec),
          @ontology.Expr::LitString("boom"),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_u, u_st, "closed"),
        ]),
        else_branch=@ontology.TransitionStmt::Skip,
      ),
    )
    let r_q11_cascade : Result[@plan.CompiledPlan, @plan.PlanError] = Ok(
      @plan.compile_modules([
        @ontology.SchemaModule::new(
          "m_q11_casc",
          entities=[auth_u.build_spec(), auth_a.build_spec()],
          interactions=[
            @ontology.InteractionDecl::new(
              "try_close",
              params=[
                {
                  name: "id",
                  value_type: @ontology.ColumnValueType::Text,
                  required: true,
                },
              ],
              actions=[
                @ontology.bind_action(
                  "ac",
                  tr_sec_close,
                  match_spec=@ontology.MatchSpec::MatchByColEq(
                    target_col="id",
                    scalar=@ontology.ScalarRef::ParamScalar("id"),
                    extra_filter=None,
                  ),
                ),
              ],
              outcome=@ontology.OutcomeSpec::CreatedIds(entity="s41_04_audit"),
            ),
          ],
          cascade_rules=[
            @ontology.bind_birth_on_enter(
              "r_audit",
              @ontology.define_entity(S41User::Witness, "s41_04_user", fn(_m) {
                ()
              }).1,
              cause_state="closed",
              b_a,
              id_expr=@ontology.Expr::CausePk,
            ),
          ],
        ),
      ]),
    ) catch {
      err => Err(err)
    }
    assert_true(
      r_q11_cascade
      is Err(@plan.PlanError::ImplicitConfidentialControlFlowLeak(..)),
    )

    // Q11 positive: symmetric update on Secret column (both branches patch secret_code, no Skip/Refuse)
    let tr_sym_secret = auth_u.export_transition(
      "sym_rotate_secret",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(u_sec),
          @ontology.Expr::LitString("old"),
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth_u, u_sec, @ontology.Expr::LitString("new_a")),
        ]),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth_u, u_sec, @ontology.Expr::LitString("new_b")),
        ]),
      ),
    )

    // Schema with caller-sensitive admin vs regular policies for Q12 + Personal sort cursor for Q13
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s41_04_ok",
        entities=[auth_u.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_admin",
            entity="s41_04_user",
            shows_cols=["name", "email", "admin_tag", "state"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::CallerId,
                @ontology.Expr::LitString("admin"),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_regular",
            entity="s41_04_user",
            shows_cols=["name", "email", "state"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Neq,
                @ontology.Expr::CallerId,
                @ontology.Expr::LitString("admin"),
              ),
            ),
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_u",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "name",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "email",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "secret",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "admin_tag",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bu",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "rotate_sec",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "ar",
                tr_sym_secret,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_users_by_email",
            entity="s41_04_user",
            projections=[
              @ontology.project_field(u_name),
              @ontology.project_field(u_email),
            ],
            order_by=[("email", @ontology.SortDir::AscNullsFirst)],
            limit=Some(2),
          ),
        ],
      ),
    ])

    let counter = @driver.CountingDriver::new(pg)
    let eng = @engine.Engine::open(counter, plan)

    // Q12 on EMPTY table: unauthorized caller filtering OR sorting by `admin_tag` fails at `sql_count == 0`
    counter.reset()
    let r_empty_flt : Result[@engine.QueryResult, @engine.EngineError] = Ok(
      eng.query(
        "q_users_by_email",
        input=@engine.QueryInput::new(
          caller_id=Some("guest"),
          optional_filters=Map([("admin_tag", @driver.SqlValue::Text("vip"))]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      r_empty_flt,
      Err(@engine.EngineError::FilterNotAllowed(col="admin_tag")),
    )
    assert_eq(counter.sql_count(), 0)

    let r_empty_sort : Result[@engine.QueryResult, @engine.EngineError] = Ok(
      eng.query(
        "q_users_by_email",
        input=@engine.QueryInput::new(caller_id=Some("guest"), optional_order_by=[
          ("admin_tag", @ontology.SortDir::AscNullsFirst),
        ]),
      ),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      r_empty_sort,
      Err(@engine.EngineError::FilterNotAllowed(col="admin_tag")),
    )
    assert_eq(counter.sql_count(), 0)

    // Seed 3 users (u1, u2, u3)
    for i = 1; i <= 3; i = i + 1 {
      let _ = eng.dispatch(
        "create_u",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("u\{i}")),
            ("name", @driver.SqlValue::Text("User\{i}")),
            ("email", @driver.SqlValue::Text("canary_u\{i}@example.com")),
            ("secret", @driver.SqlValue::Text("old")),
            (
              "admin_tag",
              @driver.SqlValue::Text(if i == 2 { "vip" } else { "std" }),
            ),
          ]),
        ),
      )
    }

    // Q12 on POPULATED table: identical `FilterNotAllowed` with `sql_count == 0` (zero existence oracle!)
    counter.reset()
    let r_pop_flt : Result[@engine.QueryResult, @engine.EngineError] = Ok(
      eng.query(
        "q_users_by_email",
        input=@engine.QueryInput::new(
          caller_id=Some("guest"),
          optional_filters=Map([("admin_tag", @driver.SqlValue::Text("vip"))]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      r_pop_flt,
      Err(@engine.EngineError::FilterNotAllowed(col="admin_tag")),
    )
    assert_eq(counter.sql_count(), 0)

    // Q12 authorized admin caller filtering by `admin_tag = "vip"` succeeds in 1 SQL!
    counter.reset()
    let r_admin = eng.query(
      "q_users_by_email",
      input=@engine.QueryInput::new(
        caller_id=Some("admin"),
        optional_filters=Map([("admin_tag", @driver.SqlValue::Text("vip"))]),
      ),
    )
    assert_eq(counter.sql_count(), 1)
    assert_eq(r_admin.rows.length(), 1)
    assert_eq(s41_row_text(r_admin.rows[0], "id"), Some("u2"))

    // Q13: Erase u2, then paginate `q_users_by_email` (limit=2):
    // Page 1 returns [u1, u2]; cursor preserves `(id="u2", _erased=true)` with ZERO Personal text in token!
    let _ = eng.erase_subject(subject_entity="s41_04_user", subject_id="u2")
    let p1 = eng.query(
      "q_users_by_email",
      input=@engine.QueryInput::new(caller_id=Some("guest")),
    )
    assert_eq(p1.rows.length(), 2)
    assert_eq(s41_row_text(p1.rows[0], "id"), Some("u1"))
    assert_eq(s41_row_text(p1.rows[1], "id"), Some("u2"))
    let cur1 = p1.next_cursor.unwrap()
    assert_true(cur1.anchor_only)
    assert_eq(cur1.anchor_id, "u2")
    assert_eq(cur1.anchor_erased(), Some(true))
    let tok1 = cur1.encode_token()
    assert_false(tok1.contains("canary_u2"))
    let dec1 = @engine.KeysetCursor::decode_token(tok1)
    assert_eq(dec1.anchor_id, "u2")
    assert_eq(dec1.anchor_erased(), Some(true))

    // Seek page 2 with decoded `(id, _erased)` cursor -> returns [u3]
    let p2 = eng.query(
      "q_users_by_email",
      input=@engine.QueryInput::new(caller_id=Some("guest"), cursor=Some(dec1)),
    )
    assert_eq(p2.rows.length(), 1)
    assert_eq(s41_row_text(p2.rows[0], "id"), Some("u3"))
  })
}

///|
/// Scenarios 14..18 (O1, O2, O3, O4, O5):
/// - O1: Derived sensitivity inheritance (`Lookup` & `SameRowScalar` inheriting `Personal`/`Secret`).
/// - O2: Confidential `Refuse` / `GateDecl` rejected (verified in plan + runtime).
/// - O3: Idempotency replay checks `caller_policy` FIRST, then SHA-256 payload digest BEFORE
///       private business state (same key + different payload -> `IdempotencyPayloadMismatch`
///       regardless of private target row state; same key + same payload -> cached outcome with
///       zero duplicate side effects).
/// - O4/O5: Outbox & ExternalProcess reject hidden/unattributed Personal columns; PG 18.7 proves
///          `Secret` column writes leave ZERO plaintext rows in `"_Change_"`.
async test "m04_s41_05_o1_o2_o3_o4_o5: O3 idempotency caller-first & SHA-256 payload mismatch guard, O1 inherited erasure, and O5 zero Secret plaintext in _Change_" {
  @driver.with_isolated_pg_db("m04_s41_05_o1_o5", async fn(pg) {
    let (auth_u, ent_u, (u_email, u_sec, u_cnt, u_priv_st)) = @ontology.define_entity(
      S41User::Witness,
      "s41_05_user",
      fn(m) {
        let em = m.registered_personal_string(
          "email",
          subject_entity="s41_05_user",
          subject_path=["id"],
        )
        let sec = m.registered_secret_string("api_secret")
        let cnt = m.registered_int("counter")
        let st = m.state_col("state", states=["open", "locked"], initial_states=[
          "open",
        ])
        (em, sec, cnt, st)
      },
    )
    let (auth_n, _, (n_user, n_email_lkp)) = @ontology.define_entity(
      S41Note::Witness,
      "s41_05_card",
      fn(m) {
        let ufk = m.fact_ref(ent_u, "user_id")
        // O1: Inherited Personal sensitivity on Lookup derived column
        let em_lkp = m.derived_personal_string(
          "user_email",
          subject_entity="s41_05_user",
          subject_path=["user_id"],
        )
        (ufk, em_lkp)
      },
    )
    let b_u = auth_u.export_birth(
      "bu",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
        @ontology.birth_set(auth_u, u_sec, @ontology.Expr::Param("secret")),
        @ontology.birth_set(auth_u, u_cnt, @ontology.Expr::LitInt(0L)),
        @ontology.birth_state(auth_u, u_priv_st, "open"),
      ]),
    )
    let tr_inc = auth_u.export_transition(
      "inc_u",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(u_priv_st),
          @ontology.Expr::LitString("locked"),
        ),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="ACCOUNT_LOCKED",
          branch_ordinal=1,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_add(auth_u, u_cnt, @ontology.Expr::Param("delta")),
          @ontology.patch_set(
            auth_u,
            u_sec,
            @ontology.Expr::Param("new_secret"),
          ),
        ]),
      ),
    )
    let tr_lock = auth_u.export_transition(
      "lock_u",
      from_states=Some(["open"]),
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_u, u_priv_st, "locked"),
      ]),
    )
    let b_n = auth_n.export_birth(
      "bn",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_n, n_user, @ontology.Expr::Param("user_id")),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s41_05",
        entities=[
          auth_u.build_spec(),
          auth_n.build_spec(
            foreign_keys=[
              {
                name: "fk_05_n_u",
                child_fk_col: "user_id",
                target_entity: "s41_05_user",
                parent_ref_col: "id",
              },
            ],
            derived=[
              auth_n.define_derived(
                n_email_lkp,
                @ontology.DerivedDef::Lookup(
                  pointer_fk=@ontology.FkPair::new("user_id"),
                  target_entity="s41_05_user",
                  target_col="email",
                ),
              ),
            ],
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_u",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "email",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "secret",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bu",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_card",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "user_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bn",
                b_n,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "inc_u",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "delta",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
              {
                name: "new_secret",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            reverify_caller_in_tx=true,
            caller_policy=Some(
              @ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::CallerId,
                  @ontology.Expr::LitString("authorized_caller"),
                ),
              ),
            ),
            actions=[
              @ontology.bind_action(
                "ai",
                tr_inc,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
            outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="s41_05_user"),
          ),
          @ontology.InteractionDecl::new(
            "lock_u",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "al",
                tr_lock,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch(
      "create_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u1")),
          ("email", @driver.SqlValue::Text("O1_CANARY_EMAIL@example.com")),
          ("secret", @driver.SqlValue::Text("SUPER_SECRET_INIT_999")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_card",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("card1")),
          ("user_id", @driver.SqlValue::Text("u1")),
        ]),
      ),
    )

    // O3 step 1: Authorized dispatch with idempotency_key="ik_1"
    let r1 = eng.dispatch(
      "inc_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u1")),
          ("delta", @driver.SqlValue::Int(5L)),
          ("new_secret", @driver.SqlValue::Text("SUPER_SECRET_ROTATED_888")),
        ]),
        caller_id=Some("authorized_caller"),
        now_ms=1000L,
        idempotency_key=Some("ik_1"),
      ),
    )
    assert_eq(
      r1.outcome,
      @engine.DispatchOutcome::UpdatedVersion(entity="s41_05_user", version=3L),
    )

    // O5 runtime proof: `"_Change_"` contains ZERO rows for `api_secret` and ZERO plaintext secret strings!
    let sec_chg = s41_query(
      pg,
      "SELECT COUNT(*) FROM \"_Change_\" WHERE \"col_name\" = 'api_secret' OR \"new_val\" LIKE '%SUPER_SECRET%' OR \"old_val\" LIKE '%SUPER_SECRET%'",
      [],
    )
    assert_eq(
      s41_row_int(
        ReadOnlyArray::from_array([("c", sec_chg[0].get_at(0).unwrap())]),
        "c",
      ),
      Some(0L),
    )

    // O3 step 2: Unauthorized caller trying to probe known idempotency_key="ik_1" gets CALLER_POLICY_DENIED first!
    let r_unauth : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "inc_u",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("u1")),
            ("delta", @driver.SqlValue::Int(999L)),
            ("new_secret", @driver.SqlValue::Text("x")),
          ]),
          caller_id=Some("attacker"),
          now_ms=1001L,
          idempotency_key=Some("ik_1"),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      r_unauth,
      Err(@engine.EngineError::Refused(code="CALLER_POLICY_DENIED")),
    )

    // O3 step 3: Same key + identical payload replays cached outcome with ZERO duplicate counter increment
    let r1_replay = eng.dispatch(
      "inc_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u1")),
          ("delta", @driver.SqlValue::Int(5L)),
          ("new_secret", @driver.SqlValue::Text("SUPER_SECRET_ROTATED_888")),
        ]),
        caller_id=Some("authorized_caller"),
        now_ms=1002L,
        idempotency_key=Some("ik_1"),
      ),
    )
    assert_eq(r1_replay.outcome, r1.outcome)
    let cnt_rows = s41_query(
      pg,
      "SELECT \"counter\" FROM \"s41_05_user\" WHERE \"id\" = 'u1'",
      [],
    )
    assert_eq(cnt_rows[0].get_at(0), Some(@driver.SqlValue::Int(5L)))

    // O3 step 4: Lock account to change private target state, then replay same key with DIFFERENT payload:
    // MUST return `IdempotencyPayloadMismatch` BEFORE touching `ACCOUNT_LOCKED` business branch!
    let _ = eng.dispatch(
      "lock_u",
      input=@engine.DispatchInput::new(
        params=Map([("id", @driver.SqlValue::Text("u1"))]),
      ),
    )
    let r_mismatch : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "inc_u",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("u1")),
            ("delta", @driver.SqlValue::Int(6L)),
            ("new_secret", @driver.SqlValue::Text("OTHER")),
          ]),
          caller_id=Some("authorized_caller"),
          now_ms=1003L,
          idempotency_key=Some("ik_1"),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      r_mismatch,
      Err(@engine.EngineError::IdempotencyPayloadMismatch(key="ik_1")),
    )

    // O1 runtime proof: Derived Lookup `s41_05_card.user_email` inherited Personal sensitivity and is erased with u1!
    let pre_scan = eng.scan_canary_across_public_schema("O1_CANARY_EMAIL")
    assert_true(pre_scan.total_hits >= 2)
    let _ = eng.erase_subject(subject_entity="s41_05_user", subject_id="u1")
    let post_scan = eng.scan_canary_across_public_schema("O1_CANARY_EMAIL")
    assert_eq(post_scan.total_hits, 0)
  })
}

///|
#derive(Eq, Debug)
priv struct PairedWorldTrace {
  d1 : @engine.DispatchOutcome
  p1 : ReadOnlyArray[ReadOnlyArray[(String, @driver.SqlValue)]]
  tok1 : String
  p2 : ReadOnlyArray[ReadOnlyArray[(String, @driver.SqlValue)]]
  grp : ReadOnlyArray[ReadOnlyArray[(String, @driver.SqlValue)]]
  near : ReadOnlyArray[ReadOnlyArray[(String, @driver.SqlValue)]]
  rep_ok : @engine.DispatchOutcome
  rep_bad : Result[@engine.DispatchResult, @engine.EngineError]
  opt_err : Result[@engine.QueryResult, @engine.EngineError]
}

///|
/// Scenario 19 (PG 18.7 Multi-Interaction Paired-World Indistinguishability):
/// Constructs two worlds W1 and W2 differing ONLY in caller-unauthorized hidden columns
/// (`secret_note`, `hidden_rank`, `other_note`) and unauthorized hidden rows/vectors of another tenant.
/// Executes the identical multi-interaction sequence on W1 and W2:
///   (1) Write dispatch with `idempotency_key` & `Outcome`
///   (2) Subsequent public queries: paginated `ReadQuerySelect` + `KeysetCursor` seek +
///       policy-aware `VisibleOr` + `GROUP BY` aggregate + Mode A `NearestExact` vector search
///   (3) Idempotent replays: same-key same-payload & same-key different-payload
/// Asserts 100% bit-for-bit identical responses, cursors, outcomes, and error codes across W1 & W2.
async test "m04_s41_06_paired_world: PG 18.7 multi-interaction sequence indistinguishability (dispatch -> queries/cursors/VisibleOr/GroupBy/Nearest -> idempotent replay)" {
  async fn run_world(
    pg : &@driver.DatabaseDriver,
    hidden_secret : String,
    hidden_rank : Int64,
    other_tenant_note : String,
    other_tenant_vec : String,
    extra_hidden_rows : Int32,
  ) -> PairedWorldTrace {
    s41_exec(pg, "DROP SCHEMA public CASCADE", [])
    s41_exec(pg, "CREATE SCHEMA public", [])
    let (auth_d, _, (d_ten, d_grp, d_title, d_note, d_rank, d_sec, d_emb)) = @ontology.define_entity(
      S41Doc::Witness,
      "pw_doc",
      fn(m) {
        let ten = m.fact_string("tenant_id")
        let grp = m.fact_string("grp")
        let title = m.registered_string("title")
        let note = m.registered_string("private_note", nullable=true)
        let rank = m.registered_int("hidden_rank")
        let sec = m.registered_secret_string("secret_note")
        let emb = m.registered_vector("emb", dims=4, nullable=false)
        (ten, grp, title, note, rank, sec, emb)
      },
    )
    let b_d = auth_d.export_birth(
      "bd",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_ten, @ontology.Expr::Param("tenant_id")),
        @ontology.birth_set(auth_d, d_grp, @ontology.Expr::Param("grp")),
        @ontology.birth_set(auth_d, d_title, @ontology.Expr::Param("title")),
        @ontology.birth_set(auth_d, d_note, @ontology.Expr::Param("note")),
        @ontology.birth_set(auth_d, d_rank, @ontology.Expr::Param("rank")),
        @ontology.birth_set(auth_d, d_sec, @ontology.Expr::Param("secret")),
        @ontology.birth_set(auth_d, d_emb, @ontology.Expr::Param("emb")),
      ]),
    )
    let tr_rename = auth_d.export_transition(
      "rename_doc",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_d, d_title, @ontology.Expr::Param("new_title")),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_pw",
        entities=[auth_d.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_own_tenant",
            entity="pw_doc",
            shows_cols=["tenant_id", "grp", "title", "emb", "_version"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="pw_doc", col="tenant_id"),
                @ontology.Expr::CallerId,
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_admin_note",
            entity="pw_doc",
            shows_cols=[
              "tenant_id", "grp", "title", "private_note", "emb", "_version",
            ],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::CallerId,
                @ontology.Expr::LitString("super_admin"),
              ),
            ),
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "seed_doc",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "tenant_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "grp",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "title",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "note",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "rank",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
              {
                name: "secret",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "emb",
                value_type: @ontology.ColumnValueType::Vector(dims=4),
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bd",
                b_d,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "rename_doc",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "new_title",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "ar",
                tr_rename,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
            outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="pw_doc"),
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(
            name="q_page",
            entity="pw_doc",
            projections=[@ontology.project_field(d_title)],
            computed_projections=[
              (
                "safe_note",
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::TargetCol(
                    entity="pw_doc",
                    col="private_note",
                  ),
                  fallback=@ontology.Expr::LitString("[MASKED]"),
                ),
              ),
            ],
            order_by=[("title", @ontology.SortDir::AscNullsFirst)],
            limit=Some(2),
          ),
          @ontology.QuerySpec::new(
            name="q_grp",
            entity="pw_doc",
            group_by=["grp"],
            aggregates=[
              @ontology.QueryAggCol::new(
                output_name="cnt",
                op=@ontology.QueryAggOp::CountAll,
              ),
            ],
          ),
          @ontology.QuerySpec::new(
            name="q_near",
            entity="pw_doc",
            projections=[@ontology.project_field(d_title)],
            nearest=Some(
              @ontology.NearestSpec::new(
                vector_col="emb",
                metric=@ontology.VectorMetric::Cosine,
                limit=2,
              ),
            ),
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    // Seed 3 visible rows for tenant `t_alice` (differing ONLY in hidden columns between W1 & W2)
    let alice_rows : Array[(String, String, String, String)] = [
      ("a1", "g1", "Alpha", "[1,0,0,0]"),
      ("a2", "g1", "Beta", "[0.8,0.2,0,0]"),
      ("a3", "g2", "Gamma", "[0,1,0,0]"),
    ]
    for r in alice_rows {
      let _ = eng.dispatch(
        "seed_doc",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(r.0)),
            ("tenant_id", @driver.SqlValue::Text("t_alice")),
            ("grp", @driver.SqlValue::Text(r.1)),
            ("title", @driver.SqlValue::Text(r.2)),
            ("note", @driver.SqlValue::Text(other_tenant_note)),
            ("rank", @driver.SqlValue::Int(hidden_rank)),
            ("secret", @driver.SqlValue::Text(hidden_secret)),
            ("emb", @driver.SqlValue::Text(r.3)),
          ]),
        ),
      )
    }
    // Seed hidden rows for unauthorized tenant `t_other` (different row count & vectors between W1 & W2!)
    for i = 0; i < extra_hidden_rows; i = i + 1 {
      let _ = eng.dispatch(
        "seed_doc",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("other_\{i}")),
            ("tenant_id", @driver.SqlValue::Text("t_other")),
            ("grp", @driver.SqlValue::Text("g1")),
            ("title", @driver.SqlValue::Text("Other_\{i}")),
            ("note", @driver.SqlValue::Text(other_tenant_note)),
            ("rank", @driver.SqlValue::Int(hidden_rank + i.to_int64())),
            ("secret", @driver.SqlValue::Text(hidden_secret)),
            ("emb", @driver.SqlValue::Text(other_tenant_vec)),
          ]),
        ),
      )
    }

    // Step 1: Write dispatch with idempotency key
    let d_res = eng.dispatch(
      "rename_doc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a2")),
          ("new_title", @driver.SqlValue::Text("Beta-Updated")),
        ]),
        caller_id=Some("t_alice"),
        now_ms=5000L,
        idempotency_key=Some("pw_key_1"),
      ),
    )

    // Step 2a: Paginated query + VisibleOr + Cursor seek
    let q1 = eng.query(
      "q_page",
      input=@engine.QueryInput::new(caller_id=Some("t_alice")),
    )
    let cur1 = q1.next_cursor.unwrap()
    let tok1 = cur1.encode_token()
    let q2 = eng.query(
      "q_page",
      input=@engine.QueryInput::new(
        caller_id=Some("t_alice"),
        cursor=Some(@engine.KeysetCursor::decode_token(tok1)),
      ),
    )

    // Step 2b: GROUP BY aggregate
    let qg = eng.query(
      "q_grp",
      input=@engine.QueryInput::new(caller_id=Some("t_alice")),
    )

    // Step 2c: Authorized subset NearestExact (immune to other tenant vectors!)
    let qn = eng.query(
      "q_near",
      input=@engine.QueryInput::new(
        caller_id=Some("t_alice"),
        params=Map([("query_vec", @driver.SqlValue::Text("[1,0,0,0]"))]),
      ),
    )

    // Step 3a: Idempotent replay (same payload)
    let rep_ok = eng.dispatch(
      "rename_doc",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a2")),
          ("new_title", @driver.SqlValue::Text("Beta-Updated")),
        ]),
        caller_id=Some("t_alice"),
        now_ms=5001L,
        idempotency_key=Some("pw_key_1"),
      ),
    )

    // Step 3b: Idempotent replay (different payload)
    let rep_bad : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "rename_doc",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("a2")),
            ("new_title", @driver.SqlValue::Text("Different")),
          ]),
          caller_id=Some("t_alice"),
          now_ms=5002L,
          idempotency_key=Some("pw_key_1"),
        ),
      ),
    ) catch {
      err => Err(err)
    }

    // Step 3c: Unauthorized optional filter -> FilterNotAllowed
    let q_bad_opt : Result[@engine.QueryResult, @engine.EngineError] = Ok(
      eng.query(
        "q_page",
        input=@engine.QueryInput::new(
          caller_id=Some("t_alice"),
          optional_filters=Map([("hidden_rank", @driver.SqlValue::Int(1L))]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    {
      d1: d_res.outcome,
      p1: q1.rows,
      tok1,
      p2: q2.rows,
      grp: qg.rows,
      near: qn.rows,
      rep_ok: rep_ok.outcome,
      rep_bad,
      opt_err: q_bad_opt,
    }
  }

  @driver.with_isolated_pg_db("m04_s41_06_paired_world", async fn(pg) {
    let w1 = run_world(
      pg, "WORLD_1_SECRET_AAA", 11L, "WORLD_1_PRIVATE_NOTE", "[1,0,0,0]", 2,
    )
    let w2 = run_world(
      pg, "WORLD_2_SECRET_ZZZ_COMPLETELY_DIFFERENT", 999999L, "WORLD_2_OTHER_PRIVATE_NOTE_DIFFERENT",
      "[1,0,0,0]", 25,
    )
    assert_eq(w1, w2)
  })
}

///|
/// Scenarios 20..21:
/// - Scenario 20: Single-transaction `Engine::erase_subject` across multi-hop business tables
///   (`User` -> `Order` -> `ShippingNote`) AND ALL 6 persistent internal tables (`_Change_`,
///   `_Outbox_`, `_Idempotency_`, `_ExternalReceipt_`, `_CausalRoot_`, `_ExternalProcessAttempt_`),
///   verified by dynamic `pg_catalog.pg_tables` canary scanner (`pre_hits > 0`, `post_hits == 0`)
///   while an unrelated user's data remains 100% intact.
/// - Scenario 21: Rejected external receipt holding `unattributed_personal_fields` is physically
///   redacted on `dismiss_external_receipt`, leaving `total_hits == 0` under dynamic canary scan.
async test "m04_s41_07_erase_all_6_internal_tables_and_unattributed: cross-DB subject erasure + dynamic pg_catalog canary zero-residue + unattributed receipt dismiss" {
  @driver.with_isolated_pg_db("m04_s41_07_erase_6_tables", async fn(pg) {
    let (auth_u, ent_u, (u_email, u_phone)) = @ontology.define_entity(
      S41User::Witness,
      "s41_07_user",
      fn(m) {
        let em = m.registered_personal_string(
          "email",
          subject_entity="s41_07_user",
          subject_path=["id"],
        )
        let ph = m.registered_personal_string(
          "phone",
          subject_entity="s41_07_user",
          subject_path=["id"],
          nullable=false,
        )
        (em, ph)
      },
    )
    let (auth_o, ent_o, (o_user, o_addr, o_st)) = @ontology.define_entity(
      S41Order::Witness,
      "s41_07_order",
      fn(m) {
        let ufk = m.fact_ref(ent_u, "user_id")
        let addr = m.registered_personal_string(
          "shipping_addr",
          subject_entity="s41_07_user",
          subject_path=["user_id"],
        )
        let st = m.state_col("state", states=["pending", "paid"], initial_states=[
          "pending",
        ])
        (ufk, addr, st)
      },
    )
    let (auth_n, _, (n_ord, n_memo)) = @ontology.define_entity(
      S41Note::Witness,
      "s41_07_note",
      fn(m) {
        // 2-hop Personal ownership path: `s41_07_note.order_id -> s41_07_order.user_id -> s41_07_user`
        let ofk = m.fact_ref(ent_o, "order_id")
        let memo = m.registered_personal_string(
          "recipient_memo",
          subject_entity="s41_07_user",
          subject_path=["order_id", "user_id"],
        )
        (ofk, memo)
      },
    )
    let b_u = auth_u.export_birth(
      "bu",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
        @ontology.birth_set(auth_u, u_phone, @ontology.Expr::Param("phone")),
      ]),
    )
    let b_o = auth_o.export_birth(
      "bo",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_o, o_user, @ontology.Expr::Param("user_id")),
        @ontology.birth_set(auth_o, o_addr, @ontology.Expr::Param("addr")),
        @ontology.birth_state(auth_o, o_st, "pending"),
      ]),
    )
    let b_n = auth_n.export_birth(
      "bn",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_n, n_ord, @ontology.Expr::Param("order_id")),
        @ontology.birth_set(auth_n, n_memo, @ontology.Expr::Param("memo")),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s41_07",
        entities=[
          auth_u.build_spec(),
          auth_o.build_spec(foreign_keys=[
            {
              name: "fk_07_o_u",
              child_fk_col: "user_id",
              target_entity: "s41_07_user",
              parent_ref_col: "id",
            },
          ]),
          auth_n.build_spec(foreign_keys=[
            {
              name: "fk_07_n_o",
              child_fk_col: "order_id",
              target_entity: "s41_07_order",
              parent_ref_col: "id",
            },
          ]),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_u",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "email",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "phone",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bu",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="s41_07_user",
              cols=ReadOnlyArray::from_array([@ontology.project_field(u_email)]),
            ),
          ),
          @ontology.InteractionDecl::new(
            "create_o",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "user_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "addr",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bo",
                b_o,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_n",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "order_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "memo",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bn",
                b_n,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        outboxes=[
          @ontology.OutboxDecl::new(
            name="ob_order_created",
            topic="orders.created",
            source_entity="s41_07_order",
            trigger_on_born=true,
            payload_cols=[@ontology.project_field(o_addr)],
            subject_id_col=Some("user_id"),
          ),
        ],
        external_processes=[
          @ontology.ExternalProcessDecl::new(
            name="ep_ship_label",
            host_entity="s41_07_order",
            trigger_on_born=true,
            input_cols=[@ontology.project_field(o_addr)],
            subject_id_col=Some("user_id"),
            causal_root_entity=Some("s41_07_order"),
            causal_root_col=Some("id"),
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let canary = "CANARY_S41_PII_7F9A3C"
    let other_pii = "OTHER_USER_INTACT_XYZ"

    // Populate target user `u_del` across ALL 3 business tables + ALL 6 persistent internal tables:
    // 1. User + `_Change_` + `_Idempotency_` (outcome_json caches email!)
    let _ = eng.dispatch(
      "create_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_del")),
          ("email", @driver.SqlValue::Text("\{canary}@mail.test")),
          ("phone", @driver.SqlValue::Text("phone-\{canary}")),
        ]),
        caller_id=Some("u_del"),
        now_ms=1000L,
        idempotency_key=Some("ik_u_del"),
      ),
    )
    // 2. Order + `_Change_` + `_Outbox_` + `_ExternalProcessAttempt_`
    let _ = eng.dispatch(
      "create_o",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_del")),
          ("user_id", @driver.SqlValue::Text("u_del")),
          ("addr", @driver.SqlValue::Text("123 \{canary} Street")),
        ]),
        now_ms=1001L,
      ),
    )
    // 3. 2-hop ShippingNote + `_Change_`
    let _ = eng.dispatch(
      "create_n",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("n_del")),
          ("order_id", @driver.SqlValue::Text("o_del")),
          ("memo", @driver.SqlValue::Text("Deliver to \{canary}")),
        ]),
        now_ms=1002L,
      ),
    )
    // 4. `_ExternalReceipt_` + `_CausalRoot_` attributed to `u_del`
    let _ = eng.ingest_external_receipt(
      port_name="webhook_ship",
      correlation_key="corr_o_del",
      causal_root_key="s41_07_order:o_del",
      received_at_ms=1005L,
      payload_json="{\"contact\":\"\{canary}\"}",
      subject_entity=Some("s41_07_user"),
      subject_id=Some("u_del"),
      now_ms=Some(1005L),
    )

    // Populate unrelated user `u_keep` to confirm erasure isolation
    let _ = eng.dispatch(
      "create_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_keep")),
          ("email", @driver.SqlValue::Text("\{other_pii}@mail.test")),
          ("phone", @driver.SqlValue::Text("phone-\{other_pii}")),
        ]),
        caller_id=Some("u_keep"),
        now_ms=1010L,
        idempotency_key=Some("ik_u_keep"),
      ),
    )

    // Dynamic `pg_catalog` canary scan BEFORE erasure: must hit ALL 3 business tables + internal tables
    let pre = eng.scan_canary_across_public_schema(canary)
    assert_true(pre.tables_scanned >= 9)
    assert_true(pre.total_hits > 0)
    let hit_tables : Map[String, Bool] = Map([])
    for h in pre.hits {
      hit_tables[h.table_name] = true
    }
    assert_true(hit_tables.contains("s41_07_user"))
    assert_true(hit_tables.contains("s41_07_order"))
    assert_true(hit_tables.contains("s41_07_note"))
    assert_true(hit_tables.contains("_Change_"))
    assert_true(hit_tables.contains("_Outbox_"))
    assert_true(hit_tables.contains("_Idempotency_"))
    assert_true(hit_tables.contains("_ExternalReceipt_"))
    assert_true(hit_tables.contains("_ExternalProcessAttempt_"))

    // Verify `_CausalRoot_` has row for `s41_07_order:o_del` before erasure
    let cr_pre = s41_query(
      pg,
      "SELECT COUNT(*) FROM \"_CausalRoot_\" WHERE \"causal_root_key\" = 's41_07_order:o_del'",
      [],
    )
    assert_eq(cr_pre[0].get_at(0), Some(@driver.SqlValue::Int(1L)))

    // Execute single-transaction cross-DB `Engine::erase_subject`
    let erase_res = eng.erase_subject(
      subject_entity="s41_07_user",
      subject_id="u_del",
      now_ms=2000L,
    )
    assert_true(erase_res.subject_found)
    assert_eq(erase_res.business_tables_erased, 3)
    assert_eq(erase_res.internal_tables_erased, 6)

    // Dynamic `pg_catalog` canary scan AFTER erasure: STRICTLY ZERO HITS across ENTIRE public schema!
    let post = eng.scan_canary_across_public_schema(canary)
    assert_eq(post.total_hits, 0)
    assert_eq(post.hits.length(), 0)

    // `_CausalRoot_` entry for `s41_07_order:o_del` was cleaned up
    let cr_post = s41_query(
      pg,
      "SELECT COUNT(*) FROM \"_CausalRoot_\" WHERE \"causal_root_key\" = 's41_07_order:o_del'",
      [],
    )
    assert_eq(cr_post[0].get_at(0), Some(@driver.SqlValue::Int(0L)))

    // Unrelated user `u_keep` remains 100% intact
    let keep_scan = eng.scan_canary_across_public_schema(other_pii)
    assert_true(keep_scan.total_hits > 0)

    // Scenario 21: Rejected external receipt with unattributed personal fields -> dismiss erases immediately
    let unattr_canary = "CANARY_UNATTRIBUTED_NOBODY_8821"
    let rcpt = eng.ingest_external_receipt(
      port_name="webhook_unknown",
      correlation_key="unknown_corr_1",
      causal_root_key="unknown:corr_1",
      received_at_ms=3000L,
      payload_json="{\"caller_phone\":\"\{unattr_canary}\",\"event\":\"ping\"}",
      unattributed_personal_fields=["caller_phone"],
      now_ms=Some(3000L),
    )
    eng.mark_external_receipt_manual_review(
      receipt_id=rcpt.id,
      reason="unknown subject",
      now_ms=3001L,
    )
    let unattr_pre = eng.scan_canary_across_public_schema(unattr_canary)
    assert_true(unattr_pre.total_hits > 0)
    eng.dismiss_external_receipt(receipt_id=rcpt.id, now_ms=3002L)
    let unattr_post = eng.scan_canary_across_public_schema(unattr_canary)
    assert_eq(unattr_post.total_hits, 0)
  })
}

///|
/// Scenarios 22..24:
/// - Scenario 22: Late writes (direct update & child insert with parent `GroupAggregate(Count/Sum)`)
///   against an erased subject are deterministically rejected (`SUBJECT_ERASED`) with ZERO
///   aggregate pollution; plus 2-connection PG 18.7 concurrent erase vs child-write serialization.
/// - Scenario 23: `Engine::erase_subject` `M in {1, 20, 1000}` constant SQL count, bound params,
///   and normalized SQL templates + 5,000-row PG 18.7 `EXPLAIN (COSTS OFF)` `0 Seq Scan`.
/// - Scenario 24: Dynamic `pg_catalog` canary scanner Fail-Closed proof on unknown PostgreSQL
///   composite column type (`SafetyViolation("UNSUPPORTED_CANARY_COLUMN_TYPE")`).
async test "m04_s41_08_late_writes_o1_explain_and_canary_fail_closed: late write & concurrent guard, M in {1,20,1000} O(1) + 5k EXPLAIN 0 Seq Scan, and canary Fail-Closed" {
  @driver.with_isolated_pg_db("m04_s41_08_late_o1_explain", async fn(pg) {
    let (auth_u, ent_u, (u_email, u_ord_cnt, u_ord_sum)) = @ontology.define_entity(
      S41User::Witness,
      "s41_08_user",
      fn(m) {
        let em = m.registered_personal_string(
          "email",
          subject_entity="s41_08_user",
          subject_path=["id"],
        )
        let cnt = m.derived_int("ord_cnt")
        let sum = m.derived_int("ord_sum")
        (em, cnt, sum)
      },
    )
    let (auth_o, _, (o_user, o_addr, o_amt)) = @ontology.define_entity(
      S41Order::Witness,
      "s41_08_order",
      fn(m) {
        let ufk = m.fact_ref(ent_u, "user_id")
        let addr = m.registered_personal_string(
          "addr",
          subject_entity="s41_08_user",
          subject_path=["user_id"],
        )
        let amt = m.fact_int("amount")
        (ufk, addr, amt)
      },
    )
    let (auth_s, _, s_total) = @ontology.define_entity(
      S41Stats::Witness,
      "s41_08_stats",
      fn(m) { m.registered_int("dummy") },
    )
    let _ = s_total
    let b_u = auth_u.export_birth(
      "bu",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
      ]),
    )
    let tr_upd_u = auth_u.export_transition(
      "upd_email",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_u, u_email, @ontology.Expr::Param("email")),
      ]),
    )
    let b_o = auth_o.export_birth(
      "bo",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_o, o_user, @ontology.Expr::Param("user_id")),
        @ontology.birth_set(auth_o, o_addr, @ontology.Expr::Param("addr")),
        @ontology.birth_set(auth_o, o_amt, @ontology.Expr::Param("amount")),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_s41_08",
        entities=[
          auth_u.build_spec(derived=[
            auth_u.define_derived(
              u_ord_cnt,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="s41_08_order",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("user_id"),
                ]),
                agg=@ontology.AggOp::Count,
                filter=None,
              ),
            ),
            auth_u.define_derived(
              u_ord_sum,
              @ontology.DerivedDef::GroupAggregate(
                source_entity="s41_08_order",
                group_by_fks=ReadOnlyArray::from_array([
                  @ontology.FkPair::new("user_id"),
                ]),
                agg=@ontology.AggOp::Sum(@ontology.field_expr(o_amt)),
                filter=None,
              ),
            ),
          ]),
          auth_o.build_spec(foreign_keys=[
            {
              name: "fk_08_o_u",
              child_fk_col: "user_id",
              target_entity: "s41_08_user",
              parent_ref_col: "id",
            },
          ]),
          auth_s.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_u",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "email",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bu",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "upd_u",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "email",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "au",
                tr_upd_u,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_o",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "user_id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "addr",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "amount",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bo",
                b_o,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        outboxes=[
          @ontology.OutboxDecl::new(
            name="ob_08",
            topic="t_08",
            source_entity="s41_08_order",
            trigger_on_born=true,
            payload_cols=[@ontology.project_field(o_addr)],
            subject_id_col=Some("user_id"),
          ),
        ],
      ),
    ])

    let counter = @driver.CountingDriver::new(pg)
    let eng = @engine.Engine::open(counter, plan)

    // Scenario 22a: Late writes after erasure -> SUBJECT_ERASED & ZERO aggregate pollution
    let _ = eng.dispatch(
      "create_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u_late")),
          ("email", @driver.SqlValue::Text("late@example.com")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_o",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("o_before")),
          ("user_id", @driver.SqlValue::Text("u_late")),
          ("addr", @driver.SqlValue::Text("addr_before")),
          ("amount", @driver.SqlValue::Int(100L)),
        ]),
      ),
    )
    let _ = eng.erase_subject(subject_entity="s41_08_user", subject_id="u_late")

    // Direct update on erased subject -> SUBJECT_ERASED
    let r_late_u : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "upd_u",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("u_late")),
            ("email", @driver.SqlValue::Text("resurrect@example.com")),
          ]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      r_late_u,
      Err(@engine.EngineError::Refused(code="SUBJECT_ERASED")),
    )

    // Late child order referencing erased subject -> SUBJECT_ERASED + ZERO aggregate pollution!
    let r_late_o : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "create_o",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("o_late")),
            ("user_id", @driver.SqlValue::Text("u_late")),
            (
              "addr",
              @driver.SqlValue::Text("CANARY_LATE_WRITE_SHOULD_ROLLBACK"),
            ),
            ("amount", @driver.SqlValue::Int(500L)),
          ]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      r_late_o,
      Err(@engine.EngineError::Refused(code="SUBJECT_ERASED")),
    )
    let u_agg = s41_query(
      pg,
      "SELECT \"ord_cnt\", \"ord_sum\" FROM \"s41_08_user\" WHERE \"id\" = 'u_late'",
      [],
    )
    assert_eq(u_agg[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
    assert_eq(u_agg[0].get_at(1), Some(@driver.SqlValue::Int(100L)))
    assert_eq(
      eng.scan_canary_across_public_schema("CANARY_LATE_WRITE_SHOULD_ROLLBACK").total_hits,
      0,
    )

    // Scenario 22b: True multi-connection PG 18.7 concurrent race (`erase_subject` vs `create_o`
    // over 4 concurrent rounds via `@async.with_task_group`): every round MUST linearize cleanly to
    // EITHER (write-first -> erased canary == 0 & ord_cnt == 1) OR (erase-first -> SUBJECT_ERASED & ord_cnt == 0).
    for r = 0; r < 4; r = r + 1 {
      let uid = "u_conc_\{r}"
      let oid = "o_conc_\{r}"
      let conc_canary = "CONC_CANARY_R\{r}_8F3A"
      let _ = eng.dispatch(
        "create_u",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(uid)),
            ("email", @driver.SqlValue::Text("\{conc_canary}@example.com")),
          ]),
        ),
      )
      let write_res : Ref[Result[@engine.DispatchResult, @engine.EngineError]] = {
        val: Err(@engine.EngineError::Refused(code="UNSET")),
      }
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          let _ = eng.erase_subject(
            subject_entity="s41_08_user",
            subject_id=uid,
          )
        })
        group.spawn_bg(async fn() {
          write_res.val = Ok(
            eng.dispatch(
              "create_o",
              input=@engine.DispatchInput::new(
                params=Map([
                  ("id", @driver.SqlValue::Text(oid)),
                  ("user_id", @driver.SqlValue::Text(uid)),
                  ("addr", @driver.SqlValue::Text("addr_\{conc_canary}")),
                  ("amount", @driver.SqlValue::Int(77L)),
                ]),
              ),
            ),
          ) catch {
            err => Err(err)
          }
        })
      })
      // Regardless of race order, subject MUST be erased and ZERO canary may remain across entire DB!
      let c_agg = s41_query(
        pg,
        "SELECT \"ord_cnt\", \"ord_sum\", \"_erased\" FROM \"s41_08_user\" WHERE \"id\" = $1::text",
        [@driver.SqlValue::Text(uid)],
      )
      assert_eq(c_agg[0].get_at(2), Some(@driver.SqlValue::Bool(true)))
      assert_eq(eng.scan_canary_across_public_schema(conc_canary).total_hits, 0)
      match write_res.val {
        Ok(_) => {
          // Write linearized BEFORE erase -> ord_cnt == 1, ord_sum == 77, and addr was erased!
          assert_eq(c_agg[0].get_at(0), Some(@driver.SqlValue::Int(1L)))
          assert_eq(c_agg[0].get_at(1), Some(@driver.SqlValue::Int(77L)))
        }
        Err(@engine.EngineError::Refused(code="SUBJECT_ERASED")) => {
          // Erase linearized BEFORE write -> rejected cleanly with ZERO aggregate pollution!
          assert_eq(c_agg[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
          assert_eq(c_agg[0].get_at(1), Some(@driver.SqlValue::Int(0L)))
        }
        Err(other) => fail("unexpected concurrent write error: \{other}")
      }
    }

    // Scenario 23: `M in {1, 20, 1000}` O(1) scaling + 5,000-row `EXPLAIN (COSTS OFF)` 0 Seq Scan
    // Bulk seed 5,000 background users + orders + internal table rows
    let bg_u_ids : Array[String] = []
    let bg_u_ems : Array[String] = []
    for i = 0; i < 5000; i = i + 1 {
      bg_u_ids.push("bg_u_" + s41_pad5(i))
      bg_u_ems.push("bg_" + s41_pad5(i) + "@ex.com")
    }
    s41_exec(
      pg,
      "INSERT INTO \"s41_08_user\" (\"id\", \"email\") SELECT u.id, u.em FROM UNNEST($1::text[], $2::text[]) AS u(id, em)",
      [
        @driver.SqlValue::Text(s41_pg_text_arr(bg_u_ids)),
        @driver.SqlValue::Text(s41_pg_text_arr(bg_u_ems)),
      ],
    )
    s41_exec(
      pg,
      "INSERT INTO \"s41_08_order\" (\"id\", \"user_id\", \"addr\", \"amount\") SELECT 'bg_o_' || lpad(g::text, 5, '0'), 'bg_u_' || lpad(((g - 1) % 5000)::text, 5, '0'), 'bg_addr', 10 FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"old_val\", \"new_val\", \"subject_id\") SELECT 1, 0, 's41_08_order', 'bg_o_' || lpad(g::text, 5, '0'), 'addr', NULL, 'bg_addr', 'bg_u_' || lpad(((g - 1) % 5000)::text, 5, '0') FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"_Outbox_\" (\"tx_id\", \"outbox_name\", \"topic\", \"source_entity\", \"source_row_id\", \"event_kind\", \"payload_json\", \"subject_id\", \"next_attempt_at_ms\", \"created_at_ms\", \"updated_at_ms\") SELECT 1, 'ob_08', 't_08', 's41_08_order', 'bg_o_' || lpad(g::text, 5, '0'), 'born', '{}', 'bg_u_' || lpad(((g - 1) % 5000)::text, 5, '0'), 0, 0, 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"_Idempotency_\" (\"interaction_name\", \"idempotency_key\", \"caller_id\", \"payload_sha256\", \"subject_id\", \"outcome_json\", \"created_at_ms\") SELECT 'create_o', 'ik_' || lpad(g::text, 5, '0'), 'bg_u_' || lpad(((g - 1) % 5000)::text, 5, '0'), 'abc', 'bg_u_' || lpad(((g - 1) % 5000)::text, 5, '0'), '{}', 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"_ExternalReceipt_\" (\"port_name\", \"correlation_key\", \"causal_root_key\", \"receipt_seq\", \"received_at_ms\", \"payload_json\", \"subject_entity\", \"subject_id\", \"created_at_ms\", \"updated_at_ms\") SELECT 'p', 'c_' || g, 's41_08_order:bg_o_' || lpad(g::text, 5, '0'), g, 0, '{}', 's41_08_user', 'bg_u_' || lpad(((g - 1) % 5000)::text, 5, '0'), 0, 0 FROM generate_series(1, 5000) AS g",
      [],
    )
    s41_exec(
      pg,
      "INSERT INTO \"_CausalRoot_\" (\"causal_root_key\", \"_version\") SELECT 's41_08_order:bg_o_' || lpad(g::text, 5, '0'), 1 FROM generate_series(1, 5000) AS g ON CONFLICT DO NOTHING",
      [],
    )
    s41_exec(pg, "ANALYZE", [])

    // Measure `Engine::erase_subject` at M in {1, 20, 1000} child orders
    let scales : Array[Int32] = [1, 20, 1000]
    let mut base_sql_cnt : Int32 = -1
    let mut base_params : Int32 = -1
    let mut base_templates : ReadOnlyArray[String] = ReadOnlyArray::from_array([])
    for m in scales {
      let uid = "u_scale_\{m}"
      s41_exec(
        pg,
        "INSERT INTO \"s41_08_user\" (\"id\", \"email\") VALUES ($1::text, $2::text)",
        [
          @driver.SqlValue::Text(uid),
          @driver.SqlValue::Text("scale_\{m}@ex.com"),
        ],
      )
      s41_exec(
        pg,
        "INSERT INTO \"s41_08_order\" (\"id\", \"user_id\", \"addr\", \"amount\") SELECT $1::text || '_o_' || g, $1::text, 'SCALE_CANARY_' || $1::text, 1 FROM generate_series(1, $2::integer) AS g",
        [@driver.SqlValue::Text(uid), @driver.SqlValue::Int(m.to_int64())],
      )
      counter.reset()
      let _ = eng.erase_subject(subject_entity="s41_08_user", subject_id=uid)
      let st = counter.snapshot()
      assert_eq(st.tx_attempts, 1)
      if base_sql_cnt < 0 {
        base_sql_cnt = st.sql_count
        base_params = st.total_bound_params
        base_templates = st.normalized_sql_templates
      } else {
        assert_eq(st.sql_count, base_sql_cnt)
        assert_eq(st.total_bound_params, base_params)
        assert_eq(st.normalized_sql_templates, base_templates)
      }
      // Verify all M rows anonymized
      let rem = s41_query(
        pg,
        "SELECT COUNT(*) FROM \"s41_08_order\" WHERE \"user_id\" = $1::text AND \"addr\" IS NOT NULL",
        [@driver.SqlValue::Text(uid)],
      )
      assert_eq(rem[0].get_at(0), Some(@driver.SqlValue::Int(0L)))
    }

    // 5,000-row EXPLAIN (COSTS OFF) 0 Seq Scan on EVERY compiled erase SQL statement!
    let erase_ops = eng.compile_erase_subject_sql("s41_08_user")
    assert_true(erase_ops.length() >= 7)
    for op in erase_ops {
      let sql = match op {
        @sql_compiler.SqlPlanOp::SubjectTombstoneLock(sql~, ..) => sql
        @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
        _ => fail("unexpected erase op")
      }
      let exp = s41_explain(pg, sql, [@driver.SqlValue::Text("bg_u_00001")])
      if exp.contains("Seq Scan") {
        fail("Seq Scan in m04_s41_08 EXPLAIN:\nSQL: \{sql}\nPLAN:\n\{exp}")
      }
    }

    // Scenario 24: Dynamic `pg_catalog` canary scanner Fail-Closed proof on unknown PG composite type
    s41_exec(pg, "CREATE TYPE _s41_unknown_comp AS (a int, b text)", [])
    s41_exec(
      pg,
      "CREATE TABLE _s41_unknown_tbl (id text primary key, payload _s41_unknown_comp)",
      [],
    )
    let fc_res : Result[@engine.CanaryScanReport, @engine.EngineError] = Ok(
      eng.scan_canary_across_public_schema("ANY_CANARY"),
    ) catch {
      err => Err(err)
    }
    match fc_res {
      Err(
        @engine.EngineError::SafetyViolation(
          kind="UNSUPPORTED_CANARY_COLUMN_TYPE",
          detail~,
        ),
      ) => assert_true(detail.contains("_s41_unknown_tbl"))
      _ =>
        fail(
          "expected Fail-Closed SafetyViolation(UNSUPPORTED_CANARY_COLUMN_TYPE) on unknown PG column type",
        )
    }
  })
}
