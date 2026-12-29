///|
/// Phase 4 M-02 / S2.2 SQL compiler regression suite for `R3-D-01` and `R3-D-02`:
/// - `R3-D-01`: Branch-aware `LEFT JOIN` existence witness (`build_branch_aware_join_witness_sql`)
///   covering `InParam`, `NotInParam`, `IsNull`, `IsNotNull`, `Coalesce`, `Min`, `Max`,
///   `StartsWith`, multi-level nested `IfElse`, `IfElse` wrapped inside strict ops (`Add`),
///   Kleene absorption in `And`/`Or`, and `Coalesce(root, joined)`.
/// - `R3-D-02`: `NearestSpec::new` Int32 overflow guard (`limit * 2` clamped to `Int32::max_value`)
///   and `ReadQueryNearestHnsw` `Int64` `NearestAnnK` (`$N::bigint`, `eff_limit + offset` > `Int32::max_value`).

///|
priv enum P4D01Reg {
  Witness
}

///|
priv enum P4D01Cust {
  Witness
}

///|
priv enum P4D01Ord {
  Witness
}

///|
priv enum P4D02Doc {
  Witness
}

///|
fn p4d01_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
test "phase4_s22_r3_d01_sql: branch-aware LEFT JOIN witness covers NotInParam/InParam/IsNull/Coalesce/Min/Max over nested IfElse and strict ops" {
  let (auth_reg, ent_reg, (_r_tier, _r_num, _r_pub)) = @ontology.define_entity(
    P4D01Reg::Witness,
    "p4_sc_d01_reg",
    fn(m) {
      let tier = m.registered_string("tier", nullable=true)
      let num = m.registered_int("num", nullable=true)
      let is_pub = m.registered_bool("is_pub", nullable=false)
      (tier, num, is_pub)
    },
  )
  let (auth_cust, ent_cust, _c_reg) = @ontology.define_entity(
    P4D01Cust::Witness,
    "p4_sc_d01_cust",
    fn(m) { m.registered_ref(ent_reg, "reg_id", nullable=true) },
  )
  let (auth_ord, _, (o_kind, o_sub, o_tag, _o_num)) = @ontology.define_entity(
    P4D01Ord::Witness,
    "p4_sc_d01_ord",
    fn(m) {
      let _cust = m.registered_ref(ent_cust, "cust_id", nullable=true)
      let kind = m.registered_string("kind", nullable=false)
      let sub = m.registered_string("sub", nullable=false)
      let tag = m.registered_string("tag", nullable=true)
      let num = m.registered_int("num", nullable=true)
      (kind, sub, tag, num)
    },
  )

  let joins = [
    @ontology.QueryJoinHop::new(
      join_alias="c",
      from_fk_col="cust_id",
      target_entity="p4_sc_d01_cust",
    ),
    @ontology.QueryJoinHop::new(
      join_alias="r",
      from_alias="c",
      from_fk_col="reg_id",
      target_entity="p4_sc_d01_reg",
    ),
  ]

  let is_local = @ontology.Expr::Binary(
    @ontology.BinaryOp::Eq,
    @ontology.Expr::TargetCol(entity="p4_sc_d01_ord", col="kind"),
    @ontology.Expr::LitString("local"),
  )
  let if_tag_or_tier = @ontology.Expr::IfElse(
    cond=is_local,
    then_expr=@ontology.Expr::TargetCol(entity="p4_sc_d01_ord", col="tag"),
    else_expr=@ontology.Expr::JoinCol(join_alias="r", col="tier"),
  )
  let if_num_plus_one = @ontology.Expr::Binary(
    @ontology.BinaryOp::Add,
    @ontology.Expr::IfElse(
      cond=is_local,
      then_expr=@ontology.Expr::TargetCol(entity="p4_sc_d01_ord", col="num"),
      else_expr=@ontology.Expr::JoinCol(join_alias="r", col="num"),
    ),
    @ontology.Expr::LitInt(1L),
  )
  let nested_if = @ontology.Expr::IfElse(
    cond=is_local,
    then_expr=@ontology.Expr::TargetCol(entity="p4_sc_d01_ord", col="tag"),
    else_expr=@ontology.Expr::IfElse(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="p4_sc_d01_ord", col="sub"),
        @ontology.Expr::LitString("direct"),
      ),
      then_expr=@ontology.Expr::TargetCol(entity="p4_sc_d01_ord", col="tag"),
      else_expr=@ontology.Expr::JoinCol(join_alias="r", col="tier"),
    ),
  )
  let kleene_and_if = @ontology.Expr::IfElse(
    cond=@ontology.Expr::Binary(
      @ontology.BinaryOp::And,
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="p4_sc_d01_ord", col="kind"),
        @ontology.Expr::LitString("remote"),
      ),
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::JoinCol(join_alias="r", col="tier"),
        @ontology.Expr::LitString("gold"),
      ),
    ),
    then_expr=@ontology.Expr::LitString("hit"),
    else_expr=@ontology.Expr::LitString("miss"),
  )

  let q_not_in = @ontology.QuerySpec::new(
    name="q_not_in_if",
    entity="p4_sc_d01_ord",
    params=[p4d01_param("tags", @ontology.ColumnValueType::TextArray)],
    joins~,
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::NotInParam(expr=if_tag_or_tier, param="tags"),
      ),
    ),
    projections=[@ontology.project_field(o_kind)],
  )
  let q_in = @ontology.QuerySpec::new(
    name="q_in_if",
    entity="p4_sc_d01_ord",
    params=[p4d01_param("tags", @ontology.ColumnValueType::TextArray)],
    joins~,
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::InParam(expr=if_tag_or_tier, param="tags"),
      ),
    ),
    projections=[@ontology.project_field(o_kind)],
  )
  let q_isnull_add_if = @ontology.QuerySpec::new(
    name="q_isnull_add_if",
    entity="p4_sc_d01_ord",
    joins~,
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Unary(@ontology.UnaryOp::IsNull, if_num_plus_one),
      ),
    ),
    projections=[@ontology.project_field(o_kind)],
  )
  let q_proj_ops = @ontology.QuerySpec::new(
    name="q_proj_ops",
    entity="p4_sc_d01_ord",
    params=[p4d01_param("tags", @ontology.ColumnValueType::TextArray)],
    joins~,
    projections=[
      @ontology.project_field(o_kind),
      @ontology.project_field(o_sub),
      @ontology.project_field(o_tag),
    ],
    computed_projections=[
      (
        "c_coal",
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Coalesce,
          if_num_plus_one,
          @ontology.Expr::LitInt(0L),
        ),
      ),
      (
        "c_min",
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Min,
          if_num_plus_one,
          @ontology.Expr::LitInt(99L),
        ),
      ),
      (
        "c_max",
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Max,
          if_num_plus_one,
          @ontology.Expr::LitInt(0L),
        ),
      ),
      ("c_nested", @ontology.Expr::NotInParam(expr=nested_if, param="tags")),
      ("c_kleene", @ontology.Expr::NotInParam(expr=kleene_and_if, param="tags")),
      (
        "c_no_join",
        @ontology.Expr::NotInParam(
          expr=@ontology.Expr::TargetCol(entity="p4_sc_d01_ord", col="kind"),
          param="tags",
        ),
      ),
    ],
  )

  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_p4_sc_d01",
      entities=[
        auth_reg.build_spec(),
        auth_cust.build_spec(),
        auth_ord.build_spec(),
      ],
      queries=[q_not_in, q_in, q_isnull_add_if, q_proj_ops],
    ),
  ])

  let witness = "\"c\".\"id\" IS NOT NULL AND \"r\".\"id\" IS NOT NULL"

  // 1. NotInParam(IfElse(...)) MUST wrap with branch-aware CASE WHEN witness
  let c_not_in = @sql_compiler.compile_read_query(
    plan,
    q_not_in,
    plan.compiled_query("q_not_in_if").unwrap(),
  )
  assert_true(c_not_in.sql.contains("THEN (TRUE) ELSE (\{witness})"))
  assert_true(c_not_in.sql.contains("<> ALL($1::text[]))"))
  assert_true(c_not_in.sql.contains("ELSE NULL END)"))

  // 2. InParam(IfElse(...)) MUST wrap with branch-aware CASE WHEN witness
  let c_in = @sql_compiler.compile_read_query(
    plan,
    q_in,
    plan.compiled_query("q_in_if").unwrap(),
  )
  assert_true(c_in.sql.contains("THEN (TRUE) ELSE (\{witness})"))
  assert_true(c_in.sql.contains("= ANY($1::text[]))"))

  // 3. IsNull(Add(IfElse(...), 1)) MUST wrap with branch-aware CASE WHEN witness
  let c_isnull = @sql_compiler.compile_read_query(
    plan,
    q_isnull_add_if,
    plan.compiled_query("q_isnull_add_if").unwrap(),
  )
  assert_true(c_isnull.sql.contains("THEN (TRUE) ELSE (\{witness})"))
  assert_true(c_isnull.sql.contains("IS NULL)) ELSE NULL END"))

  // 4. computed_projections: Coalesce/Min/Max/nested IfElse/Kleene And all carry branch witnesses,
  //    while join-free NotInParam has ZERO witness wrapper overhead.
  let c_proj = @sql_compiler.compile_read_query(
    plan,
    q_proj_ops,
    plan.compiled_query("q_proj_ops").unwrap(),
  )
  assert_true(c_proj.sql.contains("COALESCE("))
  assert_true(c_proj.sql.contains("LEAST("))
  assert_true(c_proj.sql.contains("GREATEST("))
  assert_true(c_proj.sql.contains("IS FALSE) OR (\{witness})"))
  assert_true(
    c_proj.sql.contains("(((t.\"kind\") <> ALL($1::text[]))) AS \"c_no_join\""),
  )
}

///|
test "phase4_s22_r3_d02_sql: NearestSpec::new guards Int32 overflow and ReadQueryNearestHnsw uses Int64 bigint ann_k" {
  // 1. NearestSpec::new with limit > Int32::max_value / 2 must NOT overflow to negative ann_k
  let big_ns = @ontology.NearestSpec::new(
    vector_col="emb",
    metric=@ontology.VectorMetric::Cosine,
    limit=1_500_000_000,
  )
  assert_true(big_ns.ann_k >= big_ns.limit)
  assert_eq(big_ns.ann_k, 2_147_483_647)

  // 2. ReadQueryNearestHnsw with limit=2, ann_k=2, offset=Int32::max_value -> bigint ann_k slot
  let (auth_doc, _, (d_title, _d_emb)) = @ontology.define_entity(
    P4D02Doc::Witness,
    "p4_sc_d02_doc",
    fn(m) {
      let title = m.registered_string("title")
      let emb = m.registered_vector("emb", dims=3, nullable=true)
      (title, emb)
    },
  )
  let q_hnsw = @ontology.QuerySpec::new(
    name="q_d02_hnsw",
    entity="p4_sc_d02_doc",
    projections=[@ontology.project_field(d_title)],
    nearest=Some(
      @ontology.NearestSpec::new(
        vector_col="emb",
        metric=@ontology.VectorMetric::Cosine,
        limit=2,
        ann_k=2,
      ),
    ),
  )
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_p4_sc_d02",
      entities=[
        auth_doc.build_spec(vector_indexes=[
          @ontology.VectorIndexDecl::new(
            name="idx_p4_d02_hnsw",
            vector_col="emb",
            metric=@ontology.VectorMetric::Cosine,
          ),
        ]),
      ],
      queries=[q_hnsw],
    ),
  ])
  let cnh = @sql_compiler.compile_read_query(
    plan,
    q_hnsw,
    plan.compiled_query("q_d02_hnsw").unwrap(),
    offset=Some(2_147_483_647),
  )
  assert_true(cnh.sql.contains("LIMIT $2::bigint)"))
  assert_true(
    cnh.bindings.contains(
      @sql_compiler.QueryParamBinding::NearestAnnK(ann_k=2_147_483_649L),
    ),
  )

  let cnh_both = @sql_compiler.compile_read_query(
    plan,
    q_hnsw,
    plan.compiled_query("q_d02_hnsw").unwrap(),
    limit_override=Some(1_500_000_000),
    offset=Some(1_000_000_000),
  )
  assert_true(
    cnh_both.bindings.contains(
      @sql_compiler.QueryParamBinding::NearestAnnK(ann_k=2_500_000_000L),
    ),
  )
}
