///|
/// PostgreSQL 18.7 dual-target (`native` + `js`) regression tests for GitHub issues #64, #65, #66:
/// - `#64`: `Expr::JsonObject` 3VL join witness & fail-closed `Expr::IfElse` `w_cond` guard
///   under absent and policy-hidden multi-hop joins (both `WHERE` and `computed_projections`).
/// - `#65`: `PolicyExpr::Not` Kleene 3VL fail-closed parity across read `WHERE`, `VisibleOr`,
///   nested `And`/`Or`/`Not`, Q12 pre-SQL check, write-side gate, and preserved `OnlyToExclude`.
/// - `#66`: `Expr::Unary(UnaryOp::Not, a)` strict parity with `Eq(a, LitBool(false))` across
///   branch-aware `IfElse` / `IfElse.cond`, `Coalesce` absorption, `JsonObject`, and Kleene `And`.

///|
priv enum PgI64Reg {
  Witness
}

///|
priv enum PgI64Cust {
  Witness
}

///|
priv enum PgI64Ord {
  Witness
}

///|
priv enum PgI65Doc {
  Witness
}

///|
priv enum PgI66Ref {
  Witness
}

///|
priv enum PgI66Item {
  Witness
}

///|
fn i64_65_66_ids(res : @engine.QueryResult) -> Array[String] {
  let out : Array[String] = []
  for row in res.rows {
    for kv in row {
      if kv.0 == "id" {
        match kv.1 {
          @driver.SqlValue::Text(s) => out.push(s)
          _ => ()
        }
      }
    }
  }
  out
}

///|
fn i64_65_66_row_val(
  row : ReadOnlyArray[(String, @driver.SqlValue)],
  col : String,
) -> @driver.SqlValue {
  for kv in row {
    if kv.0 == col {
      return kv.1
    }
  }
  @driver.SqlValue::Null
}

///|
async test "issue_64_pg: JsonObject 3VL join witness and fail-closed IfElse w_cond prevent hidden-hop leaks on PG 18.7" {
  @driver.with_isolated_pg_db("issue_64_pg", max_connections=4, async fn(pg) {
    let (auth_reg, ent_reg, (_r_tag, _r_pub)) = @ontology.define_entity(
      PgI64Reg::Witness,
      "i64_reg",
      fn(m) {
        let tag = m.registered_string("secret_tag", nullable=true)
        let is_pub = m.registered_bool("is_pub", nullable=false)
        (tag, is_pub)
      },
    )
    let (auth_cust, ent_cust, _c_reg) = @ontology.define_entity(
      PgI64Cust::Witness,
      "i64_cust",
      fn(m) { m.registered_ref(ent_reg, "reg_id", nullable=true) },
    )
    let (auth_ord, _ent_ord, (o_kind, _o_cust)) = @ontology.define_entity(
      PgI64Ord::Witness,
      "i64_ord",
      fn(m) {
        let cust = m.registered_ref(ent_cust, "cust_id", nullable=true)
        let kind = m.registered_string("kind", nullable=false)
        (kind, cust)
      },
    )

    let joins = [
      @ontology.QueryJoinHop::new(
        join_alias="c",
        from_fk_col="cust_id",
        target_entity="i64_cust",
      ),
      @ontology.QueryJoinHop::new(
        join_alias="r",
        from_alias="c",
        from_fk_col="reg_id",
        target_entity="i64_reg",
      ),
    ]

    let obj_join = @ontology.expr_json_object([
      ("t", @ontology.Expr::JoinCol(join_alias="r", col="secret_tag")),
    ])
    let obj_null = @ontology.expr_json_object([("t", @ontology.Expr::LitNull)])
    let obj_vip = @ontology.expr_json_object([
      ("t", @ontology.Expr::LitString("vip")),
    ])

    let q_eq_null_obj = @ontology.QuerySpec::new(
      name="q_eq_null_obj",
      entity="i64_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Binary(@ontology.BinaryOp::Eq, obj_join, obj_null),
        ),
      ),
      projections=[@ontology.project_field(o_kind)],
    )
    let q_neq_vip_obj = @ontology.QuerySpec::new(
      name="q_neq_vip_obj",
      entity="i64_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Binary(@ontology.BinaryOp::Neq, obj_join, obj_vip),
        ),
      ),
      projections=[@ontology.project_field(o_kind)],
    )
    // Both then_expr and else_expr are TRUE: ONLY fail-closed `w_cond` returns NULL for hidden/absent hops!
    let q_ifelse_both_true = @ontology.QuerySpec::new(
      name="q_ifelse_both_true",
      entity="i64_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::IfElse(
            cond=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              obj_join,
              obj_null,
            ),
            then_expr=@ontology.Expr::LitBool(true),
            else_expr=@ontology.Expr::LitBool(true),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_kind)],
    )
    // Genuine NULL on a VISIBLE joined row MUST still take else_expr (`o_rem_vis_null`)
    let q_ifelse_vis_null = @ontology.QuerySpec::new(
      name="q_ifelse_vis_null",
      entity="i64_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::IfElse(
            cond=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::JoinCol(join_alias="r", col="secret_tag"),
              @ontology.Expr::LitString("vip"),
            ),
            then_expr=@ontology.Expr::LitBool(false),
            else_expr=@ontology.Expr::LitBool(true),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_kind)],
    )
    let q_proj = @ontology.QuerySpec::new(
      name="q_proj",
      entity="i64_ord",
      joins~,
      projections=[@ontology.project_field(o_kind)],
      computed_projections=[
        ("c_obj", obj_join),
        (
          "c_branch_obj",
          @ontology.expr_json_object([
            (
              "v",
              @ontology.Expr::IfElse(
                cond=@ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(entity="i64_ord", col="kind"),
                  @ontology.Expr::LitString("local"),
                ),
                then_expr=@ontology.Expr::LitString("loc"),
                else_expr=@ontology.Expr::JoinCol(
                  join_alias="r",
                  col="secret_tag",
                ),
              ),
            ),
          ]),
        ),
        (
          "c_vo_obj",
          @ontology.expr_json_object([
            (
              "v",
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::JoinCol(
                  join_alias="r",
                  col="secret_tag",
                ),
                fallback=@ontology.Expr::LitNull,
              ),
            ),
          ]),
        ),
      ],
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_i64_pg",
        entities=[
          auth_reg.build_spec(),
          auth_cust.build_spec(),
          auth_ord.build_spec(),
        ],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_reg_pub",
            entity="i64_reg",
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="i64_reg", col="is_pub"),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
        ],
        queries=[
          q_eq_null_obj, q_neq_vip_obj, q_ifelse_both_true, q_ifelse_vis_null, q_proj,
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    eng.seed_rows(@kernel.Cap::mint(), "i64_reg", [
      [
        ("id", @driver.SqlValue::Text("r_hid")),
        ("secret_tag", @driver.SqlValue::Text("top_secret")),
        ("is_pub", @driver.SqlValue::Bool(false)),
      ],
      [
        ("id", @driver.SqlValue::Text("r_vis_null")),
        ("secret_tag", @driver.SqlValue::Null),
        ("is_pub", @driver.SqlValue::Bool(true)),
      ],
      [
        ("id", @driver.SqlValue::Text("r_vis_vip")),
        ("secret_tag", @driver.SqlValue::Text("vip")),
        ("is_pub", @driver.SqlValue::Bool(true)),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "i64_cust", [
      [
        ("id", @driver.SqlValue::Text("c_hid")),
        ("reg_id", @driver.SqlValue::Text("r_hid")),
      ],
      [
        ("id", @driver.SqlValue::Text("c_vis_null")),
        ("reg_id", @driver.SqlValue::Text("r_vis_null")),
      ],
      [
        ("id", @driver.SqlValue::Text("c_vis_vip")),
        ("reg_id", @driver.SqlValue::Text("r_vis_vip")),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "i64_ord", [
      [
        ("id", @driver.SqlValue::Text("o1_local_no_c")),
        ("cust_id", @driver.SqlValue::Null),
        ("kind", @driver.SqlValue::Text("local")),
      ],
      [
        ("id", @driver.SqlValue::Text("o2_rem_no_c")),
        ("cust_id", @driver.SqlValue::Null),
        ("kind", @driver.SqlValue::Text("remote")),
      ],
      [
        ("id", @driver.SqlValue::Text("o3_rem_hid")),
        ("cust_id", @driver.SqlValue::Text("c_hid")),
        ("kind", @driver.SqlValue::Text("remote")),
      ],
      [
        ("id", @driver.SqlValue::Text("o4_rem_vis_null")),
        ("cust_id", @driver.SqlValue::Text("c_vis_null")),
        ("kind", @driver.SqlValue::Text("remote")),
      ],
      [
        ("id", @driver.SqlValue::Text("o5_rem_vis_vip")),
        ("cust_id", @driver.SqlValue::Text("c_vis_vip")),
        ("kind", @driver.SqlValue::Text("remote")),
      ],
    ])

    // 1. Eq(JsonObject([("t", r.secret_tag)]), {"t": null}) MUST match ONLY visible NULL row
    assert_eq(i64_65_66_ids(eng.query("q_eq_null_obj")), ["o4_rem_vis_null"])

    // 2. Neq(JsonObject([("t", r.secret_tag)]), {"t": "vip"}) MUST match ONLY visible non-vip row
    assert_eq(i64_65_66_ids(eng.query("q_neq_vip_obj")), ["o4_rem_vis_null"])

    // 3. IfElse(Eq(JsonObject(...), {"t": null}), true, true): hidden/absent hops fail-closed to NULL!
    assert_eq(i64_65_66_ids(eng.query("q_ifelse_both_true")), [
      "o4_rem_vis_null", "o5_rem_vis_vip",
    ])

    // 4. IfElse(r.secret_tag = 'vip', false, true): visible NULL row takes else_expr = true!
    assert_eq(i64_65_66_ids(eng.query("q_ifelse_vis_null")), ["o4_rem_vis_null"])

    // 5. computed_projections: direct JsonObject returns NULL for absent/hidden hops,
    //    branch-aware IfElse inside JsonObject keeps local rows, VisibleOr fallback emits {"v": null}.
    let rp = eng.query("q_proj")
    assert_eq(rp.rows.length(), 5)
    for row in rp.rows {
      let rid = match i64_65_66_row_val(row, "id") {
        @driver.SqlValue::Text(s) => s
        _ => ""
      }
      if rid == "o1_local_no_c" {
        assert_eq(i64_65_66_row_val(row, "c_obj"), @driver.SqlValue::Null)
        match i64_65_66_row_val(row, "c_branch_obj") {
          @driver.SqlValue::Text(s) =>
            assert_eq(
              @text.json_text(
                @text.json_with_sorted_keys(@text.parse_json_strict(s)),
              ),
              "{\"v\":\"loc\"}",
            )
          _ => fail("expected c_branch_obj json for local row")
        }
        match i64_65_66_row_val(row, "c_vo_obj") {
          @driver.SqlValue::Text(s) =>
            assert_eq(
              @text.json_text(
                @text.json_with_sorted_keys(@text.parse_json_strict(s)),
              ),
              "{\"v\":null}",
            )
          _ => fail("expected c_vo_obj json for local row")
        }
      } else if rid == "o2_rem_no_c" || rid == "o3_rem_hid" {
        assert_eq(i64_65_66_row_val(row, "c_obj"), @driver.SqlValue::Null)
        assert_eq(
          i64_65_66_row_val(row, "c_branch_obj"),
          @driver.SqlValue::Null,
        )
        match i64_65_66_row_val(row, "c_vo_obj") {
          @driver.SqlValue::Text(s) =>
            assert_eq(
              @text.json_text(
                @text.json_with_sorted_keys(@text.parse_json_strict(s)),
              ),
              "{\"v\":null}",
            )
          _ => fail("expected c_vo_obj json for hidden/absent row")
        }
      } else if rid == "o4_rem_vis_null" {
        match i64_65_66_row_val(row, "c_obj") {
          @driver.SqlValue::Text(s) =>
            assert_eq(
              @text.json_text(
                @text.json_with_sorted_keys(@text.parse_json_strict(s)),
              ),
              "{\"t\":null}",
            )
          _ => fail("expected c_obj json for visible null row")
        }
      } else if rid == "o5_rem_vis_vip" {
        match i64_65_66_row_val(row, "c_obj") {
          @driver.SqlValue::Text(s) =>
            assert_eq(
              @text.json_text(
                @text.json_with_sorted_keys(@text.parse_json_strict(s)),
              ),
              "{\"t\":\"vip\"}",
            )
          _ => fail("expected c_obj json for visible vip row")
        }
      }
    }
  })
}

///|
async test "issue_65_pg: PolicyExpr::Not Kleene 3VL fail-closed parity across read WHERE, VisibleOr, Q12, write gate, and OnlyToExclude on PG 18.7" {
  @driver.with_isolated_pg_db("issue_65_pg", max_connections=4, async fn(pg) {
    // 1. Top-level PolicyExpr::Not(Predicate(Eq(blocked_caller, CallerId)))
    let (auth_top, _, (top_title, _top_blk)) = @ontology.define_entity(
      PgI65Doc::Witness,
      "i65_doc_top",
      fn(m) {
        let title = m.registered_string("title", nullable=false)
        let blk = m.registered_string("blocked_caller", nullable=true)
        (title, blk)
      },
    )
    // 2. VisibleOr governed by shows_cols policy using PolicyExpr::Not(...)
    let (auth_vo, _, (vo_title, _vo_blk, _vo_secret)) = @ontology.define_entity(
      PgI65Doc::Witness,
      "i65_doc_vo",
      fn(m) {
        let title = m.registered_string("title", nullable=false)
        let blk = m.registered_string("blocked_caller", nullable=true)
        let secret = m.registered_string("secret_note", nullable=true)
        (title, blk, secret)
      },
    )
    // 3. Compound PolicyExpr::Or(Not(...), is_pub=true) + OnlyToExclude (preserved!)
    let (auth_cmp, _, (cmp_title, _cmp_blk, _cmp_pub, _cmp_excl)) = @ontology.define_entity(
      PgI65Doc::Witness,
      "i65_doc_cmp",
      fn(m) {
        let title = m.registered_string("title", nullable=false)
        let blk = m.registered_string("blocked_caller", nullable=true)
        let pub_col = m.registered_bool("is_pub", nullable=false)
        let excl = m.registered_bool("is_excluded", nullable=true)
        (title, blk, pub_col, excl)
      },
    )
    // 4. Parity across read SQL, Q12 pre-SQL check, and write-side gate
    let (auth_par, _, (par_title, par_note, par_cnt)) = @ontology.define_entity(
      PgI65Doc::Witness,
      "i65_doc_par",
      fn(m) {
        let title = m.registered_string("title", nullable=false)
        let note = m.registered_string("note", nullable=false)
        let cnt = m.registered_int("cnt", nullable=false)
        (title, note, cnt)
      },
    )
    let _ = par_note
    let t_inc = auth_par.export_transition(
      "inc_par",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_par,
          par_cnt,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::TargetCol(entity="i65_doc_par", col="cnt"),
            @ontology.Expr::LitInt(1L),
          ),
        ),
      ]),
    )

    let not_admin : @ontology.PolicyExpr = @ontology.PolicyExpr::Not(
      @ontology.PolicyExpr::Predicate(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::CallerId,
          @ontology.Expr::LitString("admin"),
        ),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_i65_pg",
        entities=[
          auth_top.build_spec(),
          auth_vo.build_spec(),
          auth_cmp.build_spec(),
          auth_par.build_spec(),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "touch_par",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            caller_guards=[("ERR_NOT_ADMIN", not_admin)],
            actions=[
              @ontology.bind_action(
                "inc_par",
                t_inc,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_top_not_blk",
            entity="i65_doc_top",
            predicate=@ontology.PolicyExpr::Not(
              @ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(
                    entity="i65_doc_top",
                    col="blocked_caller",
                  ),
                  @ontology.Expr::CallerId,
                ),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_vo_pub",
            entity="i65_doc_vo",
            shows_cols=["id", "title"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
          @ontology.PolicySpec::new(
            name="pol_vo_not_blk",
            entity="i65_doc_vo",
            shows_cols=["id", "title", "secret_note"],
            predicate=@ontology.PolicyExpr::Not(
              @ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(
                    entity="i65_doc_vo",
                    col="blocked_caller",
                  ),
                  @ontology.Expr::CallerId,
                ),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_cmp_or",
            entity="i65_doc_cmp",
            predicate=@ontology.PolicyExpr::Or(
              @ontology.PolicyExpr::Not(
                @ontology.PolicyExpr::Predicate(
                  @ontology.Expr::Binary(
                    @ontology.BinaryOp::Eq,
                    @ontology.Expr::TargetCol(
                      entity="i65_doc_cmp",
                      col="blocked_caller",
                    ),
                    @ontology.Expr::CallerId,
                  ),
                ),
              ),
              @ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(entity="i65_doc_cmp", col="is_pub"),
                  @ontology.Expr::LitBool(true),
                ),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_cmp_excl",
            entity="i65_doc_cmp",
            mode=@ontology.PolicyMode::OnlyToExclude,
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(
                  entity="i65_doc_cmp",
                  col="is_excluded",
                ),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_par_not_admin",
            entity="i65_doc_par",
            shows_cols=["id", "title", "note", "cnt"],
            predicate=not_admin,
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(name="q_top", entity="i65_doc_top", projections=[
            @ontology.project_field(top_title),
          ]),
          @ontology.QuerySpec::new(
            name="q_vo",
            entity="i65_doc_vo",
            projections=[@ontology.project_field(vo_title)],
            computed_projections=[
              (
                "safe_secret",
                @ontology.Expr::VisibleOr(
                  col_expr=@ontology.Expr::TargetCol(
                    entity="i65_doc_vo",
                    col="secret_note",
                  ),
                  fallback=@ontology.Expr::LitString("MASKED"),
                ),
              ),
            ],
          ),
          @ontology.QuerySpec::new(name="q_cmp", entity="i65_doc_cmp", projections=[
            @ontology.project_field(cmp_title),
          ]),
          @ontology.QuerySpec::new(name="q_par", entity="i65_doc_par", projections=[
            @ontology.project_field(par_title),
          ]),
        ],
      ),
    ])

    let counter = @driver.CountingDriver::new(pg)
    let eng = @engine.Engine::open(counter, plan)

    eng.seed_rows(@kernel.Cap::mint(), "i65_doc_top", [
      [
        ("id", @driver.SqlValue::Text("d1_alice_blk")),
        ("title", @driver.SqlValue::Text("t1")),
        ("blocked_caller", @driver.SqlValue::Text("alice")),
      ],
      [
        ("id", @driver.SqlValue::Text("d2_bob_blk")),
        ("title", @driver.SqlValue::Text("t2")),
        ("blocked_caller", @driver.SqlValue::Text("bob")),
      ],
      [
        ("id", @driver.SqlValue::Text("d3_null_blk")),
        ("title", @driver.SqlValue::Text("t3")),
        ("blocked_caller", @driver.SqlValue::Null),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "i65_doc_vo", [
      [
        ("id", @driver.SqlValue::Text("v1_alice_blk")),
        ("title", @driver.SqlValue::Text("v1")),
        ("blocked_caller", @driver.SqlValue::Text("alice")),
        ("secret_note", @driver.SqlValue::Text("S_ALICE")),
      ],
      [
        ("id", @driver.SqlValue::Text("v2_bob_blk")),
        ("title", @driver.SqlValue::Text("v2")),
        ("blocked_caller", @driver.SqlValue::Text("bob")),
        ("secret_note", @driver.SqlValue::Text("S_BOB")),
      ],
      [
        ("id", @driver.SqlValue::Text("v3_null_blk")),
        ("title", @driver.SqlValue::Text("v3")),
        ("blocked_caller", @driver.SqlValue::Null),
        ("secret_note", @driver.SqlValue::Text("S_NULL")),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "i65_doc_cmp", [
      [
        ("id", @driver.SqlValue::Text("c1_pub_null_excl")),
        ("title", @driver.SqlValue::Text("c1")),
        ("blocked_caller", @driver.SqlValue::Null),
        ("is_pub", @driver.SqlValue::Bool(true)),
        ("is_excluded", @driver.SqlValue::Null),
      ],
      [
        ("id", @driver.SqlValue::Text("c2_pub_excl_true")),
        ("title", @driver.SqlValue::Text("c2")),
        ("blocked_caller", @driver.SqlValue::Text("bob")),
        ("is_pub", @driver.SqlValue::Bool(true)),
        ("is_excluded", @driver.SqlValue::Bool(true)),
      ],
      [
        ("id", @driver.SqlValue::Text("c3_priv_null_blk")),
        ("title", @driver.SqlValue::Text("c3")),
        ("blocked_caller", @driver.SqlValue::Null),
        ("is_pub", @driver.SqlValue::Bool(false)),
        ("is_excluded", @driver.SqlValue::Bool(false)),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "i65_doc_par", [
      [
        ("id", @driver.SqlValue::Text("p1")),
        ("title", @driver.SqlValue::Text("tp1")),
        ("note", @driver.SqlValue::Text("np1")),
        ("cnt", @driver.SqlValue::Int(0L)),
      ],
    ])

    // 1. Top-level PolicyExpr::Not: fail-closed for caller_id=None AND for blocked_caller IS NULL
    assert_eq(
      i64_65_66_ids(
        eng.query("q_top", input=@engine.QueryInput::new(caller_id=None)),
      ),
      [],
    )
    assert_eq(
      i64_65_66_ids(
        eng.query(
          "q_top",
          input=@engine.QueryInput::new(caller_id=Some("alice")),
        ),
      ),
      ["d2_bob_blk"],
    )
    assert_eq(
      i64_65_66_ids(
        eng.query("q_top", input=@engine.QueryInput::new(caller_id=Some("bob"))),
      ),
      ["d1_alice_blk"],
    )

    // 2. VisibleOr governed by PolicyExpr::Not: fail-closed on caller_id=None AND blocked_caller=NULL
    let rvo_anon = eng.query(
      "q_vo",
      input=@engine.QueryInput::new(caller_id=None),
    )
    assert_eq(rvo_anon.rows.length(), 3)
    for row in rvo_anon.rows {
      assert_eq(
        i64_65_66_row_val(row, "safe_secret"),
        @driver.SqlValue::Text("MASKED"),
      )
    }
    let rvo_alice = eng.query(
      "q_vo",
      input=@engine.QueryInput::new(caller_id=Some("alice")),
    )
    assert_eq(rvo_alice.rows.length(), 3)
    for row in rvo_alice.rows {
      let rid = match i64_65_66_row_val(row, "id") {
        @driver.SqlValue::Text(s) => s
        _ => ""
      }
      if rid == "v2_bob_blk" {
        assert_eq(
          i64_65_66_row_val(row, "safe_secret"),
          @driver.SqlValue::Text("S_BOB"),
        )
      } else {
        // v1_alice_blk (blocked) AND v3_null_blk (UNKNOWN -> fail-closed!) MUST be MASKED
        assert_eq(
          i64_65_66_row_val(row, "safe_secret"),
          @driver.SqlValue::Text("MASKED"),
        )
      }
    }

    // 3. Compound Or(Not(...), is_pub=true) + OnlyToExclude:
    //    - c1_pub_null_excl: (NULL OR TRUE) = TRUE AND OnlyToExclude(is_excluded=NULL -> NOT excluded) => VISIBLE!
    //    - c2_pub_excl_true: excluded by OnlyToExclude => HIDDEN!
    //    - c3_priv_null_blk: (NULL OR FALSE) = NULL => HIDDEN!
    assert_eq(
      i64_65_66_ids(
        eng.query("q_cmp", input=@engine.QueryInput::new(caller_id=None)),
      ),
      ["c1_pub_null_excl"],
    )
    assert_eq(
      i64_65_66_ids(
        eng.query(
          "q_cmp",
          input=@engine.QueryInput::new(caller_id=Some("alice")),
        ),
      ),
      ["c1_pub_null_excl"],
    )

    // 4. 3-way parity: read SQL == Q12 pre-SQL == write-side gate across {None, Some("admin"), Some("alice")}
    // 4a. caller_id = None -> ALL THREE fail closed!
    assert_eq(
      i64_65_66_ids(
        eng.query("q_par", input=@engine.QueryInput::new(caller_id=None)),
      ),
      [],
    )
    counter.reset()
    let q12_none : Result[@engine.QueryResult, @engine.EngineError] = Ok(
      eng.query(
        "q_par",
        input=@engine.QueryInput::new(
          caller_id=None,
          optional_filters=Map([("note", @driver.SqlValue::Text("np1"))]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_eq(q12_none, Err(@engine.EngineError::FilterNotAllowed(col="note")))
    assert_eq(counter.sql_count(), 0)
    let gate_none : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "touch_par",
        input=@engine.DispatchInput::new(
          caller_id=None,
          params=Map([("id", @driver.SqlValue::Text("p1"))]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    match gate_none {
      Err(@engine.EngineError::Refused(code="ERR_NOT_ADMIN")) => ()
      _ => fail("expected Refused(ERR_NOT_ADMIN) for caller_id=None")
    }

    // 4b. caller_id = Some("admin") -> ALL THREE deny!
    assert_eq(
      i64_65_66_ids(
        eng.query(
          "q_par",
          input=@engine.QueryInput::new(caller_id=Some("admin")),
        ),
      ),
      [],
    )
    let gate_admin : Result[@engine.DispatchResult, @engine.EngineError] = Ok(
      eng.dispatch(
        "touch_par",
        input=@engine.DispatchInput::new(
          caller_id=Some("admin"),
          params=Map([("id", @driver.SqlValue::Text("p1"))]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    match gate_admin {
      Err(@engine.EngineError::Refused(code="ERR_NOT_ADMIN")) => ()
      _ => fail("expected Refused(ERR_NOT_ADMIN) for admin")
    }

    // 4c. caller_id = Some("alice") -> ALL THREE allow!
    assert_eq(
      i64_65_66_ids(
        eng.query(
          "q_par",
          input=@engine.QueryInput::new(caller_id=Some("alice")),
        ),
      ),
      ["p1"],
    )
    let gate_alice = eng.dispatch(
      "touch_par",
      input=@engine.DispatchInput::new(
        caller_id=Some("alice"),
        params=Map([("id", @driver.SqlValue::Text("p1"))]),
      ),
    )
    assert_eq(gate_alice.outcome, @engine.DispatchOutcome::Unit)
  })
}

///|
async test "issue_66_pg: UnaryOp::Not matches Eq(..., false) for IfElse.cond, Coalesce absorption, JsonObject, and Kleene And on PG 18.7" {
  @driver.with_isolated_pg_db("issue_66_pg", max_connections=4, async fn(pg) {
    let (auth_ref, ent_ref, (_r_tag, _r_flag, _r_pub)) = @ontology.define_entity(
      PgI66Ref::Witness,
      "i66_ref",
      fn(m) {
        let tag = m.registered_string("tag", nullable=true)
        let rflag = m.registered_bool("remote_flag", nullable=true)
        let is_pub = m.registered_bool("is_pub", nullable=false)
        (tag, rflag, is_pub)
      },
    )
    let (auth_item, _ent_item, (i_kind, _i_lflag)) = @ontology.define_entity(
      PgI66Item::Witness,
      "i66_item",
      fn(m) {
        let _ref = m.registered_ref(ent_ref, "ref_id", nullable=true)
        let kind = m.registered_string("kind", nullable=false)
        let lflag = m.registered_bool("local_flag", nullable=true)
        (kind, lflag)
      },
    )

    let joins = [
      @ontology.QueryJoinHop::new(
        join_alias="r",
        from_fk_col="ref_id",
        target_entity="i66_ref",
      ),
    ]

    let e1_if_branch = @ontology.Expr::IfElse(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="i66_item", col="kind"),
        @ontology.Expr::LitString("local"),
      ),
      then_expr=@ontology.Expr::LitBool(false),
      else_expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::JoinCol(join_alias="r", col="tag"),
        @ontology.Expr::LitString("vip"),
      ),
    )
    let e2_if_cond_and = @ontology.Expr::IfElse(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::And,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::TargetCol(entity="i66_item", col="kind"),
          @ontology.Expr::LitString("remote"),
        ),
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::JoinCol(join_alias="r", col="tag"),
          @ontology.Expr::LitString("vip"),
        ),
      ),
      then_expr=@ontology.Expr::LitBool(true),
      else_expr=@ontology.Expr::LitBool(false),
    )
    let e3_coalesce = @ontology.Expr::Binary(
      @ontology.BinaryOp::Coalesce,
      @ontology.Expr::TargetCol(entity="i66_item", col="local_flag"),
      @ontology.Expr::JoinCol(join_alias="r", col="remote_flag"),
    )
    let e4_json_eq = @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.expr_json_object([
        ("t", @ontology.Expr::JoinCol(join_alias="r", col="tag")),
      ]),
      @ontology.expr_json_object([("t", @ontology.Expr::LitString("vip"))]),
    )
    let e5_kleene_and = @ontology.Expr::Binary(
      @ontology.BinaryOp::And,
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="i66_item", col="kind"),
        @ontology.Expr::LitString("remote"),
      ),
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::JoinCol(join_alias="r", col="tag"),
        @ontology.Expr::LitString("vip"),
      ),
    )

    fn make_pair(
      prefix : String,
      expr : @ontology.Expr,
    ) -> Array[@ontology.QuerySpec] {
      [
        @ontology.QuerySpec::new(
          name="\{prefix}_not",
          entity="i66_item",
          joins~,
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::Unary(@ontology.UnaryOp::Not, expr),
            ),
          ),
          projections=[@ontology.project_field(i_kind)],
        ),
        @ontology.QuerySpec::new(
          name="\{prefix}_eq_false",
          entity="i66_item",
          joins~,
          filter=Some(
            @ontology.query_where(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                expr,
                @ontology.Expr::LitBool(false),
              ),
            ),
          ),
          projections=[@ontology.project_field(i_kind)],
        ),
      ]
    }

    let queries : Array[@ontology.QuerySpec] = []
    for
      pair in [
        ("e1", e1_if_branch),
        ("e2", e2_if_cond_and),
        ("e3", e3_coalesce),
        ("e4", e4_json_eq),
        ("e5", e5_kleene_and),
      ] {
      for q in make_pair(pair.0, pair.1) {
        queries.push(q)
      }
    }

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_i66_pg",
        entities=[auth_ref.build_spec(), auth_item.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_i66_ref_pub",
            entity="i66_ref",
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="i66_ref", col="is_pub"),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
        ],
        queries~,
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    eng.seed_rows(@kernel.Cap::mint(), "i66_ref", [
      [
        ("id", @driver.SqlValue::Text("r_hid")),
        ("tag", @driver.SqlValue::Text("vip")),
        ("remote_flag", @driver.SqlValue::Bool(true)),
        ("is_pub", @driver.SqlValue::Bool(false)),
      ],
      [
        ("id", @driver.SqlValue::Text("r_vis_vip")),
        ("tag", @driver.SqlValue::Text("vip")),
        ("remote_flag", @driver.SqlValue::Bool(true)),
        ("is_pub", @driver.SqlValue::Bool(true)),
      ],
      [
        ("id", @driver.SqlValue::Text("r_vis_std")),
        ("tag", @driver.SqlValue::Text("std")),
        ("remote_flag", @driver.SqlValue::Bool(false)),
        ("is_pub", @driver.SqlValue::Bool(true)),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "i66_item", [
      [
        ("id", @driver.SqlValue::Text("i1_local_no_ref_f")),
        ("ref_id", @driver.SqlValue::Null),
        ("kind", @driver.SqlValue::Text("local")),
        ("local_flag", @driver.SqlValue::Bool(false)),
      ],
      [
        ("id", @driver.SqlValue::Text("i2_local_hid_ref_f")),
        ("ref_id", @driver.SqlValue::Text("r_hid")),
        ("kind", @driver.SqlValue::Text("local")),
        ("local_flag", @driver.SqlValue::Bool(false)),
      ],
      [
        ("id", @driver.SqlValue::Text("i3_local_no_ref_t")),
        ("ref_id", @driver.SqlValue::Null),
        ("kind", @driver.SqlValue::Text("local")),
        ("local_flag", @driver.SqlValue::Bool(true)),
      ],
      [
        ("id", @driver.SqlValue::Text("i4_rem_no_ref_null")),
        ("ref_id", @driver.SqlValue::Null),
        ("kind", @driver.SqlValue::Text("remote")),
        ("local_flag", @driver.SqlValue::Null),
      ],
      [
        ("id", @driver.SqlValue::Text("i5_rem_hid_ref_null")),
        ("ref_id", @driver.SqlValue::Text("r_hid")),
        ("kind", @driver.SqlValue::Text("remote")),
        ("local_flag", @driver.SqlValue::Null),
      ],
      [
        ("id", @driver.SqlValue::Text("i6_rem_vis_vip_t")),
        ("ref_id", @driver.SqlValue::Text("r_vis_vip")),
        ("kind", @driver.SqlValue::Text("remote")),
        ("local_flag", @driver.SqlValue::Null),
      ],
      [
        ("id", @driver.SqlValue::Text("i7_rem_vis_std_f")),
        ("ref_id", @driver.SqlValue::Text("r_vis_std")),
        ("kind", @driver.SqlValue::Text("remote")),
        ("local_flag", @driver.SqlValue::Null),
      ],
    ])

    // Every `Not(e)` MUST return the EXACT same row set as `Eq(e, LitBool(false))`!
    let expected_if = [
      "i1_local_no_ref_f", "i2_local_hid_ref_f", "i3_local_no_ref_t", "i7_rem_vis_std_f",
    ]
    assert_eq(i64_65_66_ids(eng.query("e1_eq_false")), expected_if)
    assert_eq(i64_65_66_ids(eng.query("e1_not")), expected_if)

    assert_eq(i64_65_66_ids(eng.query("e2_eq_false")), expected_if)
    assert_eq(i64_65_66_ids(eng.query("e2_not")), expected_if)

    let expected_coal = [
      "i1_local_no_ref_f", "i2_local_hid_ref_f", "i7_rem_vis_std_f",
    ]
    assert_eq(i64_65_66_ids(eng.query("e3_eq_false")), expected_coal)
    assert_eq(i64_65_66_ids(eng.query("e3_not")), expected_coal)

    // JsonObject 3VL + Not: hidden/absent hops stay UNKNOWN -> excluded!
    assert_eq(i64_65_66_ids(eng.query("e4_eq_false")), ["i7_rem_vis_std_f"])
    assert_eq(i64_65_66_ids(eng.query("e4_not")), ["i7_rem_vis_std_f"])

    // Kleene And absorption inside Not matches Eq(..., false)
    assert_eq(i64_65_66_ids(eng.query("e5_eq_false")), expected_if)
    assert_eq(i64_65_66_ids(eng.query("e5_not")), expected_if)
  })
}
