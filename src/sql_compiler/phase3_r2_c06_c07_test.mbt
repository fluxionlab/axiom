///|
/// Phase 3 M-02 / S2.2 SQL compiler regression suite for `R2-C-06` and `R2-C-07`:
/// - `R2-C-06`:
///   1. `computed_projections` referencing multi-hop `LEFT JOIN` columns (`IsNull`, `Not`,
///      `Coalesce`, multi-hop `VisibleOr`, `IfElse`) carry complete multi-hop 3VL existence
///      witnesses (`"c"."id" IS NOT NULL AND "r"."id" IS NOT NULL`), while explicit hop-absence
///      `IsNull(JoinCol("r", "id"))` stays explicit;
///   2. `filter` `Expr::IfElse` and `Unary(Not, Expr::IfElse(...))` attach 3VL existence witnesses
///      independently inside each branch (`cond` / `then_expr` / `else_expr`) rather than hoisting
///      an untaken branch's join witness to the outer predicate.
/// - `R2-C-07`:
///   `NearestExecutionMode::HnswApprox` (`ReadQueryNearestHnsw`, both unpartitioned and partitioned)
///   unconditionally appends `t."<vector_col>" IS NOT NULL`.

///|
priv enum P3ScC06Reg {
  Witness
}

///|
priv enum P3ScC06Cust {
  Witness
}

///|
priv enum P3ScC06Ord {
  Witness
}

///|
priv enum P3ScC07Doc {
  Witness
}

///|
priv enum P3ScC07PartDoc {
  Witness
}

///|
test "phase3_r2_c06 sql_compiler: computed_projections multi-hop 3VL witnesses and per-branch IfElse/Not(IfElse) witnesses" {
  let (auth_reg, ent_reg, (_r_tier, _r_priv, _r_owner, _r_pub)) = @ontology.define_entity(
    P3ScC06Reg::Witness,
    "p3_sc_c06_reg",
    fn(m) {
      let tier = m.registered_string("tier", nullable=true)
      let priv_note = m.registered_string("priv_note", nullable=true)
      let owner = m.registered_string("owner_id", nullable=true)
      let is_pub = m.registered_bool("is_pub", nullable=false)
      (tier, priv_note, owner, is_pub)
    },
  )
  let (auth_cust, ent_cust, _c_reg) = @ontology.define_entity(
    P3ScC06Cust::Witness,
    "p3_sc_c06_cust",
    fn(m) { m.registered_ref(ent_reg, "reg_id", nullable=true) },
  )
  let (auth_ord, _, (o_cust, o_kind, _o_local)) = @ontology.define_entity(
    P3ScC06Ord::Witness,
    "p3_sc_c06_ord",
    fn(m) {
      let cust = m.registered_ref(ent_cust, "cust_id", nullable=true)
      let kind = m.registered_string("kind", nullable=false)
      let local_tag = m.registered_string("local_tag", nullable=true)
      (cust, kind, local_tag)
    },
  )

  let joins = [
    @ontology.QueryJoinHop::new(
      join_alias="c",
      from_fk_col="cust_id",
      target_entity="p3_sc_c06_cust",
    ),
    @ontology.QueryJoinHop::new(
      join_alias="r",
      from_alias="c",
      from_fk_col="reg_id",
      target_entity="p3_sc_c06_reg",
    ),
  ]

  let q_proj = @ontology.QuerySpec::new(
    name="q_proj_3vl",
    entity="p3_sc_c06_ord",
    joins~,
    projections=[
      @ontology.project_field(o_cust),
      @ontology.project_field(o_kind),
    ],
    computed_projections=[
      (
        "tier_is_null",
        @ontology.Expr::Unary(
          @ontology.UnaryOp::IsNull,
          @ontology.Expr::JoinCol(join_alias="r", col="tier"),
        ),
      ),
      (
        "tier_not_notnull",
        @ontology.Expr::Unary(
          @ontology.UnaryOp::Not,
          @ontology.Expr::Unary(
            @ontology.UnaryOp::IsNotNull,
            @ontology.Expr::JoinCol(join_alias="r", col="tier"),
          ),
        ),
      ),
      (
        "hop_absent",
        @ontology.Expr::Unary(
          @ontology.UnaryOp::IsNull,
          @ontology.Expr::JoinCol(join_alias="r", col="id"),
        ),
      ),
      (
        "safe_priv",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::JoinCol(join_alias="r", col="priv_note"),
          fallback=@ontology.Expr::LitString("MASKED"),
        ),
      ),
    ],
  )

  let q_if_filter = @ontology.QuerySpec::new(
    name="q_if_branch_filter",
    entity="p3_sc_c06_ord",
    joins~,
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::IfElse(
          cond=@ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="p3_sc_c06_ord", col="kind"),
            @ontology.Expr::LitString("local"),
          ),
          then_expr=@ontology.Expr::LitBool(true),
          else_expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::JoinCol(join_alias="r", col="tier"),
            @ontology.Expr::LitString("gold"),
          ),
        ),
      ),
    ),
    projections=[@ontology.project_field(o_kind)],
  )

  let q_not_if_filter = @ontology.QuerySpec::new(
    name="q_not_if_branch_filter",
    entity="p3_sc_c06_ord",
    joins~,
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Unary(
          @ontology.UnaryOp::Not,
          @ontology.Expr::IfElse(
            cond=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="p3_sc_c06_ord", col="kind"),
              @ontology.Expr::LitString("local"),
            ),
            then_expr=@ontology.Expr::LitBool(false),
            else_expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::JoinCol(join_alias="r", col="tier"),
              @ontology.Expr::LitString("gold"),
            ),
          ),
        ),
      ),
    ),
    projections=[@ontology.project_field(o_kind)],
  )

  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_p3_sc_c06",
      entities=[
        auth_reg.build_spec(),
        auth_cust.build_spec(),
        auth_ord.build_spec(),
      ],
      policies=[
        @ontology.PolicySpec::new(
          name="reg_pub",
          entity="p3_sc_c06_reg",
          shows_cols=["id", "tier", "owner_id", "is_pub"],
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="p3_sc_c06_reg", col="is_pub"),
              @ontology.Expr::LitBool(true),
            ),
          ),
        ),
        @ontology.PolicySpec::new(
          name="reg_owner",
          entity="p3_sc_c06_reg",
          shows_cols=["id", "tier", "priv_note", "owner_id", "is_pub"],
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="p3_sc_c06_reg", col="owner_id"),
              @ontology.Expr::CallerId,
            ),
          ),
        ),
      ],
      queries=[q_proj, q_if_filter, q_not_if_filter],
    ),
  ])

  let witness = "\"c\".\"id\" IS NOT NULL AND \"r\".\"id\" IS NOT NULL"

  // 1. computed_projections MUST embed the multi-hop 3VL witness for IsNull/Not/VisibleOr
  let c_proj = @sql_compiler.compile_read_query(
    plan,
    q_proj,
    plan.compiled_query("q_proj_3vl").unwrap(),
  )
  assert_true(c_proj.sql.contains(witness))
  assert_true(c_proj.sql.contains("ELSE NULL END)) AS \"tier_is_null\""))
  assert_true(c_proj.sql.contains("AS \"tier_not_notnull\""))
  assert_true(
    c_proj.sql.contains("((\"r\".\"id\") IS NULL)) AS \"hop_absent\""),
  )
  assert_true(
    c_proj.sql.contains(
      "(\"c\".\"id\" IS NOT NULL) AND (\"r\".\"id\" IS NOT NULL)",
    ),
  )

  // 2. IfElse filter MUST NOT hoist `r` witness outside `CASE WHEN (t."kind" = 'local')`
  let c_if = @sql_compiler.compile_read_query(
    plan,
    q_if_filter,
    plan.compiled_query("q_if_branch_filter").unwrap(),
  )
  assert_false(c_if.sql.contains("(\{witness}) AND (CASE WHEN"))
  assert_false(c_if.sql.contains("CASE WHEN (\{witness}) THEN ((CASE WHEN"))
  assert_true(
    c_if.sql.contains("WHERE (CASE WHEN (((t.\"kind\") = ('local')))"),
  )
  assert_true(c_if.sql.contains(witness))

  // 3. Not(IfElse(...)) filter MUST NOT hoist `r` witness outside `NOT (CASE WHEN ...)`
  let c_not_if = @sql_compiler.compile_read_query(
    plan,
    q_not_if_filter,
    plan.compiled_query("q_not_if_branch_filter").unwrap(),
  )
  assert_false(c_not_if.sql.contains("(\{witness}) AND (NOT"))
  assert_false(c_not_if.sql.contains("CASE WHEN (\{witness}) THEN ((NOT"))
  assert_true(
    c_not_if.sql.contains("WHERE (NOT ((CASE WHEN (((t.\"kind\") = ('local')))"),
  )
  assert_true(c_not_if.sql.contains(witness))
}

///|
test "phase3_r2_c07 sql_compiler: Nearest Mode B HnswApprox unconditionally appends vector IS NOT NULL" {
  let (auth_doc, _, (d_title, _d_emb)) = @ontology.define_entity(
    P3ScC07Doc::Witness,
    "p3_sc_c07_doc",
    fn(m) {
      let title = m.registered_string("title")
      let emb = m.registered_vector("emb", dims=4, nullable=true)
      (title, emb)
    },
  )
  let (auth_pdoc, _, (pd_title, _pd_cat, _pd_emb)) = @ontology.define_entity(
    P3ScC07PartDoc::Witness,
    "p3_sc_c07_pdoc",
    fn(m) {
      let title = m.registered_string("title")
      let cat = m.registered_string("cat")
      let emb = m.registered_vector("emb", dims=4, nullable=true)
      (title, cat, emb)
    },
  )

  let q_unpart = @ontology.QuerySpec::new(
    name="q_hnsw_unpart",
    entity="p3_sc_c07_doc",
    projections=[@ontology.project_field(d_title)],
    nearest=Some(
      @ontology.NearestSpec::new(
        vector_col="emb",
        metric=@ontology.VectorMetric::Cosine,
        limit=5,
        ann_k=20,
      ),
    ),
  )
  let q_part = @ontology.QuerySpec::new(
    name="q_hnsw_part",
    entity="p3_sc_c07_pdoc",
    projections=[@ontology.project_field(pd_title)],
    nearest=Some(
      @ontology.NearestSpec::new(
        vector_col="emb",
        metric=@ontology.VectorMetric::Cosine,
        limit=5,
        ann_k=20,
        partition_literal=Some(("cat", "news")),
      ),
    ),
  )

  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_p3_sc_c07",
      entities=[
        auth_doc.build_spec(vector_indexes=[
          @ontology.VectorIndexDecl::new(
            name="idx_p3_c07_unpart",
            vector_col="emb",
            metric=@ontology.VectorMetric::Cosine,
          ),
        ]),
        auth_pdoc.build_spec(vector_indexes=[
          @ontology.VectorIndexDecl::new(
            name="idx_p3_c07_part",
            vector_col="emb",
            metric=@ontology.VectorMetric::Cosine,
            partition_pred=Some(("cat", "news")),
          ),
        ]),
      ],
      queries=[q_unpart, q_part],
    ),
  ])

  let c_unpart = @sql_compiler.compile_read_query(
    plan,
    q_unpart,
    plan.compiled_query("q_hnsw_unpart").unwrap(),
  )
  assert_eq(
    c_unpart.op.op_tag(),
    @sql_compiler.PlanOpTag::ReadQueryNearestHnswTag,
  )
  assert_true(c_unpart.sql.contains("t.\"emb\" IS NOT NULL"))

  let c_part = @sql_compiler.compile_read_query(
    plan,
    q_part,
    plan.compiled_query("q_hnsw_part").unwrap(),
  )
  assert_eq(
    c_part.op.op_tag(),
    @sql_compiler.PlanOpTag::ReadQueryNearestHnswTag,
  )
  assert_true(c_part.sql.contains("t.\"emb\" IS NOT NULL"))
  assert_true(c_part.sql.contains("t.\"cat\" = 'news'"))
}
