///|
/// Regression tests for GitHub issues #64, #65, #66 (`sql_compiler/query_sql.mbt`):
/// - `#64`: `Expr::JsonObject` wraps branch-aware 3VL join witness via `wrap_join_witness_3vl`;
///   `Expr::IfElse` guards `w_cond` fail-closed (`IS NOT TRUE THEN NULL`) ahead of `WHEN (cs)`.
/// - `#65`: `PolicyExpr::Not` compiles to Kleene 3VL `(NOT ({si}))` (no `COALESCE(..., FALSE)`)
///   in both entity read policies and `VisibleOr`, while preserving `PolicyMode::OnlyToExclude`.
/// - `#66`: `Expr::Unary(UnaryOp::Not, a)` delegates directly to `compile_query_expr_3vl_sql(a)`
///   without hoisting unconditional join witnesses over `IfElse.cond` or `Coalesce`.

///|
priv enum I64Reg {
  Witness
}

///|
priv enum I64Cust {
  Witness
}

///|
priv enum I64Ord {
  Witness
}

///|
priv enum I65Doc {
  Witness
}

///|
priv enum I66Ref {
  Witness
}

///|
priv enum I66Item {
  Witness
}

///|
test "issue_64_sql: Expr::JsonObject wraps branch-aware 3VL join witness and IfElse guards w_cond ahead of cond" {
  let (auth_reg, ent_reg, (_r_tag, _r_pub)) = @ontology.define_entity(
    I64Reg::Witness,
    "i64_sc_reg",
    fn(m) {
      let tag = m.registered_string("secret_tag", nullable=true)
      let is_pub = m.registered_bool("is_pub", nullable=false)
      (tag, is_pub)
    },
  )
  let (auth_cust, ent_cust, _c_reg) = @ontology.define_entity(
    I64Cust::Witness,
    "i64_sc_cust",
    fn(m) { m.registered_ref(ent_reg, "reg_id", nullable=true) },
  )
  let (auth_ord, _, (o_kind, _o_local)) = @ontology.define_entity(
    I64Ord::Witness,
    "i64_sc_ord",
    fn(m) {
      let _cust = m.registered_ref(ent_cust, "cust_id", nullable=true)
      let kind = m.registered_string("kind", nullable=false)
      let local_tag = m.registered_string("local_tag", nullable=true)
      (kind, local_tag)
    },
  )

  let joins = [
    @ontology.QueryJoinHop::new(
      join_alias="c",
      from_fk_col="cust_id",
      target_entity="i64_sc_cust",
    ),
    @ontology.QueryJoinHop::new(
      join_alias="r",
      from_alias="c",
      from_fk_col="reg_id",
      target_entity="i64_sc_reg",
    ),
  ]

  let obj_join = @ontology.expr_json_object([
    ("t", @ontology.Expr::JoinCol(join_alias="r", col="secret_tag")),
  ])
  let obj_branch = @ontology.expr_json_object([
    (
      "v",
      @ontology.Expr::IfElse(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::TargetCol(entity="i64_sc_ord", col="kind"),
          @ontology.Expr::LitString("local"),
        ),
        then_expr=@ontology.Expr::LitString("loc"),
        else_expr=@ontology.Expr::JoinCol(join_alias="r", col="secret_tag"),
      ),
    ),
  ])
  let obj_local_only = @ontology.expr_json_object([
    ("k", @ontology.Expr::TargetCol(entity="i64_sc_ord", col="kind")),
  ])

  let q_json_eq = @ontology.QuerySpec::new(
    name="q_i64_json_eq",
    entity="i64_sc_ord",
    joins~,
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          obj_join,
          @ontology.expr_json_object([("t", @ontology.Expr::LitNull)]),
        ),
      ),
    ),
    projections=[@ontology.project_field(o_kind)],
  )
  let q_ifelse_wcond = @ontology.QuerySpec::new(
    name="q_i64_ifelse_wcond",
    entity="i64_sc_ord",
    joins~,
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::IfElse(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            obj_join,
            @ontology.expr_json_object([("t", @ontology.Expr::LitNull)]),
          ),
          then_expr=@ontology.Expr::LitBool(true),
          else_expr=@ontology.Expr::LitBool(true),
        ),
      ),
    ),
    projections=[@ontology.project_field(o_kind)],
  )
  let q_proj = @ontology.QuerySpec::new(
    name="q_i64_proj",
    entity="i64_sc_ord",
    joins~,
    projections=[@ontology.project_field(o_kind)],
    computed_projections=[
      ("c_join_obj", obj_join),
      ("c_branch_obj", obj_branch),
      ("c_local_obj", obj_local_only),
    ],
  )

  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_i64_sc",
      entities=[
        auth_reg.build_spec(),
        auth_cust.build_spec(),
        auth_ord.build_spec(),
      ],
      queries=[q_json_eq, q_ifelse_wcond, q_proj],
    ),
  ])

  let witness = "\"c\".\"id\" IS NOT NULL AND \"r\".\"id\" IS NOT NULL"

  // 1. JsonObject over JoinCol MUST be wrapped by wrap_join_witness_3vl (`CASE WHEN (witness) THEN (jsonb_build_object(...)) ELSE NULL END`)
  let c_eq = @sql_compiler.compile_read_query(
    plan,
    q_json_eq,
    plan.compiled_query("q_i64_json_eq").unwrap(),
  )
  assert_true(
    c_eq.sql.contains("(CASE WHEN (\{witness}) THEN (jsonb_build_object("),
  )

  // 2. IfElse MUST guard `w_cond` BEFORE `WHEN (cs)` and MUST NOT emit the leaky `WHEN ((NOT (cs)) OR (w_cond))`
  let c_if = @sql_compiler.compile_read_query(
    plan,
    q_ifelse_wcond,
    plan.compiled_query("q_i64_ifelse_wcond").unwrap(),
  )
  assert_false(c_if.sql.contains("WHEN ((NOT ("))
  assert_true(
    c_if.sql.contains("CASE WHEN ((\{witness}) IS NOT TRUE) THEN NULL WHEN ("),
  )

  // 3. computed_projections: join JsonObject wraps witness, branch JsonObject wraps branch-aware witness,
  //    local-only JsonObject has ZERO witness wrapper overhead.
  let c_proj = @sql_compiler.compile_read_query(
    plan,
    q_proj,
    plan.compiled_query("q_i64_proj").unwrap(),
  )
  assert_true(
    c_proj.sql.contains("(CASE WHEN (\{witness}) THEN (jsonb_build_object("),
  )
  assert_true(
    c_proj.sql.contains(
      "THEN (TRUE) ELSE (\{witness}) END)) THEN (jsonb_build_object(",
    ),
  )
  assert_true(
    c_proj.sql.contains(
      "(jsonb_build_object('k'::text, (t.\"kind\"))) AS \"c_local_obj\"",
    ),
  )
}

///|
test "issue_65_sql: PolicyExpr::Not emits Kleene 3VL (NOT (...)) without COALESCE(..., FALSE) while preserving OnlyToExclude" {
  let (auth_doc, _, (d_title, _d_blk, _d_note, _d_excl)) = @ontology.define_entity(
    I65Doc::Witness,
    "i65_sc_doc",
    fn(m) {
      let title = m.registered_string("title", nullable=false)
      let blk = m.registered_string("blocked_caller", nullable=true)
      let note = m.registered_string("secret_note", nullable=true)
      let excl = m.registered_bool("is_excluded", nullable=true)
      (title, blk, note, excl)
    },
  )

  let q_not_top = @ontology.QuerySpec::new(
    name="q_i65_vo",
    entity="i65_sc_doc",
    projections=[@ontology.project_field(d_title)],
    computed_projections=[
      (
        "safe_note",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::TargetCol(
            entity="i65_sc_doc",
            col="secret_note",
          ),
          fallback=@ontology.Expr::LitString("MASKED"),
        ),
      ),
    ],
  )

  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_i65_sc",
      entities=[auth_doc.build_spec()],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_not_blocked",
          entity="i65_sc_doc",
          shows_cols=["id", "title", "secret_note"],
          predicate=@ontology.PolicyExpr::Not(
            @ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(
                  entity="i65_sc_doc",
                  col="blocked_caller",
                ),
                @ontology.Expr::CallerId,
              ),
            ),
          ),
        ),
        @ontology.PolicySpec::new(
          name="pol_excl",
          entity="i65_sc_doc",
          mode=@ontology.PolicyMode::OnlyToExclude,
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="i65_sc_doc", col="is_excluded"),
              @ontology.Expr::LitBool(true),
            ),
          ),
        ),
      ],
      queries=[q_not_top],
    ),
  ])

  let c_q = @sql_compiler.compile_read_query(
    plan,
    q_not_top,
    plan.compiled_query("q_i65_vo").unwrap(),
  )
  // PolicyExpr::Not MUST compile as Kleene `(NOT (((t."blocked_caller") = ($1::text))))`,
  // NEVER `(NOT COALESCE(..., FALSE))`!
  assert_true(c_q.sql.contains("(NOT (((t.\"blocked_caller\") = ($1::text))))"))
  assert_false(
    c_q.sql.contains("NOT COALESCE((((t.\"blocked_caller\") = ($1::text)))"),
  )
  // OnlyToExclude MUST keep complementary `(NOT COALESCE(..., FALSE))`
  assert_true(
    c_q.sql.contains("(NOT COALESCE((((t.\"is_excluded\") = (TRUE))), FALSE))"),
  )
  // VisibleOr condition MUST use Kleene `((NOT (...))) IS TRUE` (fail-closed on NULL)
  assert_true(
    c_q.sql.contains(
      "CASE WHEN (((NOT (((t.\"blocked_caller\") = ($1::text)))) AND (NOT COALESCE((((t.\"is_excluded\") = (TRUE))), FALSE)))) IS TRUE THEN (t.\"secret_note\") ELSE ('MASKED') END",
    ),
  )
}

///|
test "issue_66_sql: UnaryOp::Not delegates to branch-aware IfElse.cond and Coalesce absorption without unconditional join witness" {
  let (auth_ref, ent_ref, (_r_tag, _r_flag)) = @ontology.define_entity(
    I66Ref::Witness,
    "i66_sc_ref",
    fn(m) {
      let tag = m.registered_string("tag", nullable=true)
      let flag = m.registered_bool("remote_flag", nullable=true)
      (tag, flag)
    },
  )
  let (auth_item, _, (i_kind, _i_lflag)) = @ontology.define_entity(
    I66Item::Witness,
    "i66_sc_item",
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
      target_entity="i66_sc_ref",
    ),
  ]

  let q_not_if_cond = @ontology.QuerySpec::new(
    name="q_i66_not_if_cond",
    entity="i66_sc_item",
    joins~,
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Unary(
          @ontology.UnaryOp::Not,
          @ontology.Expr::IfElse(
            cond=@ontology.Expr::Binary(
              @ontology.BinaryOp::And,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="i66_sc_item", col="kind"),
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
          ),
        ),
      ),
    ),
    projections=[@ontology.project_field(i_kind)],
  )

  let q_not_coalesce = @ontology.QuerySpec::new(
    name="q_i66_not_coalesce",
    entity="i66_sc_item",
    joins~,
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Unary(
          @ontology.UnaryOp::Not,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Coalesce,
            @ontology.Expr::TargetCol(entity="i66_sc_item", col="local_flag"),
            @ontology.Expr::JoinCol(join_alias="r", col="remote_flag"),
          ),
        ),
      ),
    ),
    projections=[@ontology.project_field(i_kind)],
  )

  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_i66_sc",
      entities=[auth_ref.build_spec(), auth_item.build_spec()],
      queries=[q_not_if_cond, q_not_coalesce],
    ),
  ])

  let c_if = @sql_compiler.compile_read_query(
    plan,
    q_not_if_cond,
    plan.compiled_query("q_i66_not_if_cond").unwrap(),
  )
  // MUST NOT hoist `"r"."id" IS NOT NULL` around `(NOT (...))`
  assert_false(
    c_if.sql.contains("CASE WHEN (\"r\".\"id\" IS NOT NULL) THEN ((NOT ("),
  )
  assert_true(c_if.sql.contains("WHERE (NOT ((CASE WHEN ("))

  let c_coal = @sql_compiler.compile_read_query(
    plan,
    q_not_coalesce,
    plan.compiled_query("q_i66_not_coalesce").unwrap(),
  )
  assert_false(
    c_coal.sql.contains("CASE WHEN (\"r\".\"id\" IS NOT NULL) THEN ((NOT ("),
  )
  assert_true(
    c_coal.sql.contains(
      "WHERE (NOT ((CASE WHEN ((CASE WHEN ((t.\"local_flag\") IS NOT NULL) THEN TRUE ELSE (\"r\".\"id\" IS NOT NULL) END)) THEN (COALESCE(",
    ),
  )
}
