///|
/// Phase 4 M-02 / S2.2 PostgreSQL 18.7 dual-target (`native` + `js`) regression suite
/// covering `R3-D-01`, `R3-D-02`, `R3-D-04`, and `R3-D-05`:
/// - `R3-D-01`: Branch-aware `LEFT JOIN` existence witness for `NotInParam`/`InParam` (incl. empty
///   array `[]`), `IsNull`/`IsNotNull`/`Coalesce`/`Min`/`Max` over `IfElse` and strict ops (`Add`),
///   multi-level nested `IfElse`, Kleene `And` in `IfElse` cond, and `Coalesce(root, joined)`;
/// - `R3-D-02`: `ReadQueryNearestHnsw` `Int64` `NearestAnnK` (`$N::bigint`) without Int32 overflow
///   under large `offset` (`2_147_483_647`) and large `limit` (`1_500_000_000`);
/// - `R3-D-04`: `OutboxDecl` `payload_json` & `dedup_key_cols` canonical PG hex (`"\\x..."`)
///   encoding for `SqlValue::Bytes` (eliminating MoonBit `"b\"...\""` debug strings);
/// - `R3-D-05`: `Q12` zero-SQL (`sql_count == 0`) Kleene 3VL pre-check rejecting `FilterNotAllowed`
///   for `caller_id = None` across BOTH `PolicyExpr::Not(Predicate(Eq(CallerId, "admin")))` and
///   `PolicyExpr::Predicate(Unary(Not, Eq(CallerId, "admin")))` plus compound Kleene `And`/`Or`.

///|
priv enum P4S22D01Reg {
  Witness
}

///|
priv enum P4S22D01Cust {
  Witness
}

///|
priv enum P4S22D01Ord {
  Witness
}

///|
priv enum P4S22D02Doc {
  Witness
}

///|
priv enum P4S22D04Item {
  Witness
}

///|
priv enum P4S22D05Doc {
  Witness
}

///|
fn p4s22_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn p4s22_ids(res : @engine.QueryResult) -> Array[String] {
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
fn p4s22_row_val(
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
async test "phase4_s22_r3_d01_pg: branch-aware 3VL LEFT JOIN witness blocks empty-array NotInParam and nested IsNull/Coalesce/Min/Max leaks on PG 18.7" {
  @driver.with_isolated_pg_db("p4_s22_d01", max_connections=4, async fn(pg) {
    let (auth_reg, ent_reg, (_r_tier, _r_num, _r_pub)) = @ontology.define_entity(
      P4S22D01Reg::Witness,
      "p4_d01_reg",
      fn(m) {
        let tier = m.registered_string("tier", nullable=true)
        let num = m.registered_int("num", nullable=true)
        let is_pub = m.registered_bool("is_pub", nullable=false)
        (tier, num, is_pub)
      },
    )
    let (auth_cust, ent_cust, _c_reg) = @ontology.define_entity(
      P4S22D01Cust::Witness,
      "p4_d01_cust",
      fn(m) { m.registered_ref(ent_reg, "reg_id", nullable=true) },
    )
    let (auth_ord, _ent_ord, (o_kind, o_sub, o_tag, _o_num)) = @ontology.define_entity(
      P4S22D01Ord::Witness,
      "p4_d01_ord",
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
        target_entity="p4_d01_cust",
      ),
      @ontology.QueryJoinHop::new(
        join_alias="r",
        from_alias="c",
        from_fk_col="reg_id",
        target_entity="p4_d01_reg",
      ),
    ]

    let is_local = @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::TargetCol(entity="p4_d01_ord", col="kind"),
      @ontology.Expr::LitString("local"),
    )
    let if_tag_or_tier = @ontology.Expr::IfElse(
      cond=is_local,
      then_expr=@ontology.Expr::TargetCol(entity="p4_d01_ord", col="tag"),
      else_expr=@ontology.Expr::JoinCol(join_alias="r", col="tier"),
    )
    let if_num_plus_one = @ontology.Expr::Binary(
      @ontology.BinaryOp::Add,
      @ontology.Expr::IfElse(
        cond=is_local,
        then_expr=@ontology.Expr::TargetCol(entity="p4_d01_ord", col="num"),
        else_expr=@ontology.Expr::JoinCol(join_alias="r", col="num"),
      ),
      @ontology.Expr::LitInt(1L),
    )
    let nested_if = @ontology.Expr::IfElse(
      cond=is_local,
      then_expr=@ontology.Expr::TargetCol(entity="p4_d01_ord", col="tag"),
      else_expr=@ontology.Expr::IfElse(
        cond=@ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::TargetCol(entity="p4_d01_ord", col="sub"),
          @ontology.Expr::LitString("direct"),
        ),
        then_expr=@ontology.Expr::TargetCol(entity="p4_d01_ord", col="tag"),
        else_expr=@ontology.Expr::JoinCol(join_alias="r", col="tier"),
      ),
    )
    let kleene_and_if = @ontology.Expr::IfElse(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::And,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::TargetCol(entity="p4_d01_ord", col="kind"),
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
      name="q_not_in",
      entity="p4_d01_ord",
      params=[p4s22_param("tags", @ontology.ColumnValueType::TextArray)],
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::NotInParam(expr=if_tag_or_tier, param="tags"),
        ),
      ),
      projections=[@ontology.project_field(o_kind)],
    )
    let q_not_in_via_not = @ontology.QuerySpec::new(
      name="q_not_in_via_not",
      entity="p4_d01_ord",
      params=[p4s22_param("tags", @ontology.ColumnValueType::TextArray)],
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Unary(
            @ontology.UnaryOp::Not,
            @ontology.Expr::InParam(expr=if_tag_or_tier, param="tags"),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_kind)],
    )
    let q_isnull_add_if = @ontology.QuerySpec::new(
      name="q_isnull_add_if",
      entity="p4_d01_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Unary(@ontology.UnaryOp::IsNull, if_num_plus_one),
        ),
      ),
      projections=[@ontology.project_field(o_kind)],
    )
    let q_isnotnull_add_if = @ontology.QuerySpec::new(
      name="q_isnotnull_add_if",
      entity="p4_d01_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Unary(@ontology.UnaryOp::IsNotNull, if_num_plus_one),
        ),
      ),
      projections=[@ontology.project_field(o_kind)],
    )
    let q_nested_not_in = @ontology.QuerySpec::new(
      name="q_nested_not_in",
      entity="p4_d01_ord",
      params=[p4s22_param("tags", @ontology.ColumnValueType::TextArray)],
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::NotInParam(expr=nested_if, param="tags"),
        ),
      ),
      projections=[@ontology.project_field(o_sub)],
    )
    let q_kleene_and = @ontology.QuerySpec::new(
      name="q_kleene_and",
      entity="p4_d01_ord",
      params=[p4s22_param("tags", @ontology.ColumnValueType::TextArray)],
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::NotInParam(expr=kleene_and_if, param="tags"),
        ),
      ),
      projections=[@ontology.project_field(o_kind)],
    )
    let q_coal_root_join = @ontology.QuerySpec::new(
      name="q_coal_root_join",
      entity="p4_d01_ord",
      params=[p4s22_param("tags", @ontology.ColumnValueType::TextArray)],
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::NotInParam(
            expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Coalesce,
              @ontology.Expr::TargetCol(entity="p4_d01_ord", col="tag"),
              @ontology.Expr::JoinCol(join_alias="r", col="tier"),
            ),
            param="tags",
          ),
        ),
      ),
      projections=[@ontology.project_field(o_tag)],
    )
    let q_proj = @ontology.QuerySpec::new(
      name="q_proj",
      entity="p4_d01_ord",
      params=[p4s22_param("tags", @ontology.ColumnValueType::TextArray)],
      joins~,
      projections=[@ontology.project_field(o_kind)],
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
        (
          "c_not_in",
          @ontology.Expr::NotInParam(expr=if_tag_or_tier, param="tags"),
        ),
      ],
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p4_d01",
        entities=[
          auth_reg.build_spec(),
          auth_cust.build_spec(),
          auth_ord.build_spec(),
        ],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_reg_pub",
            entity="p4_d01_reg",
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="p4_d01_reg", col="is_pub"),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
        ],
        queries=[
          q_not_in, q_not_in_via_not, q_isnull_add_if, q_isnotnull_add_if, q_nested_not_in,
          q_kleene_and, q_coal_root_join, q_proj,
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    eng.seed_rows(@kernel.Cap::mint(), "p4_d01_reg", [
      [
        ("id", @driver.SqlValue::Text("r_vis")),
        ("tier", @driver.SqlValue::Text("gold")),
        ("num", @driver.SqlValue::Int(10L)),
        ("is_pub", @driver.SqlValue::Bool(true)),
      ],
      [
        ("id", @driver.SqlValue::Text("r_vis_null")),
        ("tier", @driver.SqlValue::Null),
        ("num", @driver.SqlValue::Null),
        ("is_pub", @driver.SqlValue::Bool(true)),
      ],
      [
        ("id", @driver.SqlValue::Text("r_hidden")),
        ("tier", @driver.SqlValue::Text("secret_tier")),
        ("num", @driver.SqlValue::Int(77L)),
        ("is_pub", @driver.SqlValue::Bool(false)),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "p4_d01_cust", [
      [
        ("id", @driver.SqlValue::Text("c_vis")),
        ("reg_id", @driver.SqlValue::Text("r_vis")),
      ],
      [
        ("id", @driver.SqlValue::Text("c_vis_null")),
        ("reg_id", @driver.SqlValue::Text("r_vis_null")),
      ],
      [
        ("id", @driver.SqlValue::Text("c_hidden")),
        ("reg_id", @driver.SqlValue::Text("r_hidden")),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "p4_d01_ord", [
      // o1: local, no cust, tag='loc', num=NULL -> local branch does NOT touch r
      [
        ("id", @driver.SqlValue::Text("o1_local")),
        ("cust_id", @driver.SqlValue::Null),
        ("kind", @driver.SqlValue::Text("local")),
        ("sub", @driver.SqlValue::Text("joined")),
        ("tag", @driver.SqlValue::Text("loc")),
        ("num", @driver.SqlValue::Null),
      ],
      // o2: remote, cust=NULL (absent hop!), sub='joined', tag=NULL -> MUST NOT leak!
      [
        ("id", @driver.SqlValue::Text("o2_rem_absent")),
        ("cust_id", @driver.SqlValue::Null),
        ("kind", @driver.SqlValue::Text("remote")),
        ("sub", @driver.SqlValue::Text("joined")),
        ("tag", @driver.SqlValue::Null),
        ("num", @driver.SqlValue::Int(1L)),
      ],
      // o3: remote, r_hidden (policy-hidden hop!), sub='joined', tag=NULL -> MUST NOT leak!
      [
        ("id", @driver.SqlValue::Text("o3_rem_hidden")),
        ("cust_id", @driver.SqlValue::Text("c_hidden")),
        ("kind", @driver.SqlValue::Text("remote")),
        ("sub", @driver.SqlValue::Text("joined")),
        ("tag", @driver.SqlValue::Null),
        ("num", @driver.SqlValue::Int(2L)),
      ],
      // o4: remote, sub='direct', r_hidden (nested IfElse takes inner then-branch!), tag='dir'
      [
        ("id", @driver.SqlValue::Text("o4_rem_direct")),
        ("cust_id", @driver.SqlValue::Text("c_hidden")),
        ("kind", @driver.SqlValue::Text("remote")),
        ("sub", @driver.SqlValue::Text("direct")),
        ("tag", @driver.SqlValue::Text("dir")),
        ("num", @driver.SqlValue::Int(3L)),
      ],
      // o5: remote, r_vis (visible, tier='gold', num=10)
      [
        ("id", @driver.SqlValue::Text("o5_rem_vis")),
        ("cust_id", @driver.SqlValue::Text("c_vis")),
        ("kind", @driver.SqlValue::Text("remote")),
        ("sub", @driver.SqlValue::Text("joined")),
        ("tag", @driver.SqlValue::Null),
        ("num", @driver.SqlValue::Int(4L)),
      ],
      // o6: remote, r_vis_null (visible, tier=NULL, num=NULL)
      [
        ("id", @driver.SqlValue::Text("o6_rem_vis_null")),
        ("cust_id", @driver.SqlValue::Text("c_vis_null")),
        ("kind", @driver.SqlValue::Text("remote")),
        ("sub", @driver.SqlValue::Text("joined")),
        ("tag", @driver.SqlValue::Null),
        ("num", @driver.SqlValue::Int(5L)),
      ],
    ])

    let empty_tags = Map([
      ("tags", @engine.ArrayParam::TextArray(ReadOnlyArray::from_array([]))),
    ])

    // 1. NotInParam(IfElse(...), []): o2_rem_absent, o3_rem_hidden, o4_rem_direct MUST be excluded!
    let r_ni = eng.query(
      "q_not_in",
      input=@engine.QueryInput::new(array_params=empty_tags),
    )
    assert_eq(p4s22_ids(r_ni), ["o1_local", "o5_rem_vis", "o6_rem_vis_null"])

    // 2. Not(InParam(IfElse(...), [])): identical — absent/hidden hops stay UNKNOWN -> excluded!
    let r_ni_not = eng.query(
      "q_not_in_via_not",
      input=@engine.QueryInput::new(array_params=empty_tags),
    )
    assert_eq(p4s22_ids(r_ni_not), ["o1_local", "o5_rem_vis", "o6_rem_vis_null"])

    // 3. IsNull(Add(IfElse(...), 1)): o1_local (num=NULL) & o6_rem_vis_null (r.num=NULL) match;
    //    o2/o3/o4 (absent/hidden r) MUST NOT leak!
    let r_isn = eng.query("q_isnull_add_if")
    assert_eq(p4s22_ids(r_isn), ["o1_local", "o6_rem_vis_null"])

    // 4. IsNotNull(Add(IfElse(...), 1)): only o5_rem_vis (r.num=10 -> 11) matches
    let r_isnn = eng.query("q_isnotnull_add_if")
    assert_eq(p4s22_ids(r_isnn), ["o5_rem_vis"])

    // 5. Multi-level nested IfElse: o4_rem_direct takes inner then-branch (tag='dir'), so o4 MATCHES
    //    while o2_rem_absent and o3_rem_hidden remain excluded!
    let r_nest = eng.query(
      "q_nested_not_in",
      input=@engine.QueryInput::new(array_params=empty_tags),
    )
    assert_eq(p4s22_ids(r_nest), [
      "o1_local", "o4_rem_direct", "o5_rem_vis", "o6_rem_vis_null",
    ])

    // 6. Kleene And in IfElse cond: o1_local has kind='local' -> (kind='remote') IS FALSE absorbs r -> matches!
    //    o2/o3/o4 have kind='remote' and hidden/absent r -> excluded!
    let r_kl = eng.query(
      "q_kleene_and",
      input=@engine.QueryInput::new(array_params=empty_tags),
    )
    assert_eq(p4s22_ids(r_kl), ["o1_local", "o5_rem_vis", "o6_rem_vis_null"])

    // 7. Coalesce(t.tag, r.tier) inside NotInParam(..., []):
    //    o1_local (tag='loc') & o4_rem_direct (tag='dir') match without needing r;
    //    o2_rem_absent & o3_rem_hidden (tag=NULL, r absent/hidden) MUST NOT leak!
    let r_coal_j = eng.query(
      "q_coal_root_join",
      input=@engine.QueryInput::new(array_params=empty_tags),
    )
    assert_eq(p4s22_ids(r_coal_j), [
      "o1_local", "o4_rem_direct", "o5_rem_vis", "o6_rem_vis_null",
    ])

    // 8. computed_projections: Coalesce/Min/Max/NotInParam MUST return NULL for hidden/absent hops (o2/o3/o4)
    let r_p = eng.query(
      "q_proj",
      input=@engine.QueryInput::new(array_params=empty_tags),
    )
    assert_eq(r_p.rows.length(), 6)
    for row in r_p.rows {
      let id = match p4s22_row_val(row, "id") {
        @driver.SqlValue::Text(s) => s
        _ => ""
      }
      if id == "o2_rem_absent" || id == "o3_rem_hidden" || id == "o4_rem_direct" {
        assert_eq(p4s22_row_val(row, "c_coal"), @driver.SqlValue::Null)
        assert_eq(p4s22_row_val(row, "c_min"), @driver.SqlValue::Null)
        assert_eq(p4s22_row_val(row, "c_max"), @driver.SqlValue::Null)
        assert_eq(p4s22_row_val(row, "c_not_in"), @driver.SqlValue::Null)
      } else if id == "o1_local" || id == "o6_rem_vis_null" {
        assert_eq(p4s22_row_val(row, "c_coal"), @driver.SqlValue::Int(0L))
        assert_eq(p4s22_row_val(row, "c_min"), @driver.SqlValue::Int(99L))
        assert_eq(p4s22_row_val(row, "c_max"), @driver.SqlValue::Int(0L))
        assert_eq(p4s22_row_val(row, "c_not_in"), @driver.SqlValue::Bool(true))
      } else if id == "o5_rem_vis" {
        assert_eq(p4s22_row_val(row, "c_coal"), @driver.SqlValue::Int(11L))
        assert_eq(p4s22_row_val(row, "c_min"), @driver.SqlValue::Int(11L))
        assert_eq(p4s22_row_val(row, "c_max"), @driver.SqlValue::Int(11L))
        assert_eq(p4s22_row_val(row, "c_not_in"), @driver.SqlValue::Bool(true))
      }
    }
  })
}

///|
async test "phase4_s22_r3_d02_pg: ReadQueryNearestHnsw uses Int64 ann_k without Int32 overflow on PG 18.7" {
  @driver.with_isolated_pg_db("p4_s22_d02", max_connections=4, async fn(pg) {
    let (auth_doc, _ent_doc, (d_title, _d_emb)) = @ontology.define_entity(
      P4S22D02Doc::Witness,
      "p4_d02_doc",
      fn(m) {
        let title = m.registered_string("title")
        let emb = m.registered_vector("emb", dims=3, nullable=true)
        (title, emb)
      },
    )

    let q_hnsw = @ontology.QuerySpec::new(
      name="q_hnsw",
      entity="p4_d02_doc",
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
    let q_hnsw_big_limit = @ontology.QuerySpec::new(
      name="q_hnsw_big_limit",
      entity="p4_d02_doc",
      projections=[@ontology.project_field(d_title)],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="emb",
          metric=@ontology.VectorMetric::Cosine,
          limit=1_500_000_000,
        ),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p4_d02",
        entities=[
          auth_doc.build_spec(vector_indexes=[
            @ontology.VectorIndexDecl::new(
              name="idx_p4_d02_emb",
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
            ),
          ]),
        ],
        queries=[q_hnsw, q_hnsw_big_limit],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    eng.seed_rows(@kernel.Cap::mint(), "p4_d02_doc", [
      [
        ("id", @driver.SqlValue::Text("d1")),
        ("title", @driver.SqlValue::Text("t1")),
        ("emb", @driver.SqlValue::Text("[1,0,0]")),
      ],
      [
        ("id", @driver.SqlValue::Text("d2")),
        ("title", @driver.SqlValue::Text("t2")),
        ("emb", @driver.SqlValue::Text("[0.9,0.1,0]")),
      ],
      [
        ("id", @driver.SqlValue::Text("d3")),
        ("title", @driver.SqlValue::Text("t3")),
        ("emb", @driver.SqlValue::Text("[0.5,0.5,0]")),
      ],
      [
        ("id", @driver.SqlValue::Text("d4")),
        ("title", @driver.SqlValue::Text("t4")),
        ("emb", @driver.SqlValue::Text("[0,1,0]")),
      ],
    ])

    // 1. Large offset causing Int32 overflow: limit=2 + offset=2_147_483_647 = 2_147_483_649L
    let big_off_input = @engine.QueryInput::new(
      params=Map([("query_vec", @driver.SqlValue::Text("[1,0,0]"))]),
      offset=Some(2_147_483_647),
    )
    let (op_big, bound_big) = eng.compile_query_sql(
      "q_hnsw",
      input=big_off_input,
    )
    assert_eq(op_big.op_tag(), @sql_compiler.PlanOpTag::ReadQueryNearestHnswTag)
    assert_true(bound_big.contains(@driver.SqlValue::Int(2_147_483_649L)))
    let r_big_off = eng.query("q_hnsw", input=big_off_input)
    assert_eq(r_big_off.rows.length(), 0)

    // 2. Large limit_override + large offset: 1_500_000_000 + 1_000_000_000 = 2_500_000_000L
    let big_both_input = @engine.QueryInput::new(
      params=Map([("query_vec", @driver.SqlValue::Text("[1,0,0]"))]),
      limit_override=Some(1_500_000_000),
      offset=Some(1_000_000_000),
    )
    let (_op_both, bound_both) = eng.compile_query_sql(
      "q_hnsw",
      input=big_both_input,
    )
    assert_true(bound_both.contains(@driver.SqlValue::Int(2_500_000_000L)))
    let r_big_both = eng.query("q_hnsw", input=big_both_input)
    assert_eq(r_big_both.rows.length(), 0)

    // 3. NearestSpec::new(limit=1_500_000_000) without overflow executes cleanly and returns all 4 docs
    let r_big_lim = eng.query(
      "q_hnsw_big_limit",
      input=@engine.QueryInput::new(
        params=Map([("query_vec", @driver.SqlValue::Text("[1,0,0]"))]),
      ),
    )
    assert_eq(p4s22_ids(r_big_lim), ["d1", "d2", "d3", "d4"])

    // 4. Normal HNSW offset pagination remains exact (offset=2, limit=2 -> d3, d4)
    let r_page = eng.query(
      "q_hnsw",
      input=@engine.QueryInput::new(
        params=Map([("query_vec", @driver.SqlValue::Text("[1,0,0]"))]),
        offset=Some(2),
      ),
    )
    assert_eq(p4s22_ids(r_page), ["d3", "d4"])
  })
}

///|
async test "phase4_s22_r3_d04_pg: Outbox payload_json and dedup_key_cols encode SqlValue::Bytes as canonical PG hex on PG 18.7" {
  @driver.with_isolated_pg_db("p4_s22_d04", max_connections=4, async fn(pg) {
    let (auth_i, _ent_i, i_raw) = @ontology.define_entity(
      P4S22D04Item::Witness,
      "p4_d04_item",
      fn(m) { m.fact_bytes("raw", nullable=true) },
    )
    let b_item = auth_i.export_birth(
      "born_item",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_i, i_raw, @ontology.Expr::Param("raw")),
      ]),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p4_d04",
        entities=[auth_i.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "add_item",
            params=[
              p4s22_param("id", @ontology.ColumnValueType::Text),
              p4s22_param(
                "raw",
                @ontology.ColumnValueType::Bytes,
                required=false,
              ),
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_add",
                b_item,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        outboxes=[
          @ontology.OutboxDecl::new(
            name="ob_bytes",
            topic="bytes.events",
            source_entity="p4_d04_item",
            trigger_on_born=true,
            payload_cols=[@ontology.project_field(i_raw)],
            dedup_key_cols=["raw"],
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let bs_a : Bytes = b"\x00\xde\xad\xbe\xef"
    let bs_empty : Bytes = b""
    let bs_b : Bytes = b"\x01\x02"

    let _ = eng.dispatch(
      "add_item",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("i1")),
          ("raw", @driver.SqlValue::Bytes(bs_a)),
        ]),
        now_ms=1000L,
      ),
    )
    let _ = eng.dispatch(
      "add_item",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("i2")),
          ("raw", @driver.SqlValue::Bytes(bs_empty)),
        ]),
        now_ms=1001L,
      ),
    )
    let _ = eng.dispatch(
      "add_item",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("i3")),
          ("raw", @driver.SqlValue::Bytes(bs_b)),
        ]),
        now_ms=1002L,
      ),
    )
    // Duplicate bytes on a different row id MUST deduplicate cleanly
    let _ = eng.dispatch(
      "add_item",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("i4_dup")),
          ("raw", @driver.SqlValue::Bytes(bs_a)),
        ]),
        now_ms=1003L,
      ),
    )

    let ob_rows = eng.read_outbox_rows(topic=Some("bytes.events"))
    assert_eq(ob_rows.length(), 3)

    let expected_dedup_a = @digest.sha256_hex(
      "[\"ob_bytes\",[\"y\",\"\\\\x00deadbeef\"]]",
    )
    let expected_dedup_empty = @digest.sha256_hex(
      "[\"ob_bytes\",[\"y\",\"\\\\x\"]]",
    )
    let expected_dedup_b = @digest.sha256_hex(
      "[\"ob_bytes\",[\"y\",\"\\\\x0102\"]]",
    )

    for r in ob_rows {
      // Must NEVER contain MoonBit debug literal `b"..."`
      assert_false(r.payload_json.contains("b\\\""))
      if r.source_row_id == "i1" {
        assert_eq(r.payload_json, "{\"id\":\"i1\",\"raw\":\"\\\\x00deadbeef\"}")
        assert_eq(r.dedup_key, Some(expected_dedup_a))
      } else if r.source_row_id == "i2" {
        assert_eq(r.payload_json, "{\"id\":\"i2\",\"raw\":\"\\\\x\"}")
        assert_eq(r.dedup_key, Some(expected_dedup_empty))
      } else if r.source_row_id == "i3" {
        assert_eq(r.payload_json, "{\"id\":\"i3\",\"raw\":\"\\\\x0102\"}")
        assert_eq(r.dedup_key, Some(expected_dedup_b))
      } else {
        fail("unexpected outbox source_row_id: \{r.source_row_id}")
      }
    }
  })
}

///|
async test "phase4_s22_r3_d05_pg: Q12 pre-SQL Kleene 3VL rejects caller_id=None for Not(Eq(CallerId, 'admin')) with sql_count == 0 on PG 18.7" {
  @driver.with_isolated_pg_db("p4_s22_d05", max_connections=4, async fn(pg) {
    // Entity A: PolicyExpr::Not(Predicate(Eq(CallerId, "admin")))
    let (auth_a, _ent_a, (a_pub, _a_note)) = @ontology.define_entity(
      P4S22D05Doc::Witness,
      "p4_d05_doc_a",
      fn(m) {
        let pub_col = m.registered_string("pub_col")
        let note = m.registered_string("note")
        (pub_col, note)
      },
    )
    // Entity B: PolicyExpr::Predicate(Unary(Not, Eq(CallerId, "admin")))
    let (auth_b, _ent_b, (b_pub, _b_note)) = @ontology.define_entity(
      P4S22D05Doc::Witness,
      "p4_d05_doc_b",
      fn(m) {
        let pub_col = m.registered_string("pub_col")
        let note = m.registered_string("note")
        (pub_col, note)
      },
    )
    // Entity C: Kleene 3VL compound:
    //   - pol_c1: Predicate(And(Neq(CallerId, "admin"), true)) -> NULL AND true = NULL -> rejected for None
    //   - pol_c2 (on Entity D): Predicate(Unary(Not, And(Eq(CallerId, "admin"), false))) -> NOT(NULL AND false) = TRUE -> allowed for None
    //   - pol_c3 (on Entity E): Predicate(Or(Eq(CallerId, "admin"), true)) -> NULL OR true = TRUE -> allowed for None
    let (auth_c, _ent_c, (c_pub, _c_note)) = @ontology.define_entity(
      P4S22D05Doc::Witness,
      "p4_d05_doc_c",
      fn(m) {
        let pub_col = m.registered_string("pub_col")
        let note = m.registered_string("note")
        (pub_col, note)
      },
    )
    let (auth_d, _ent_d, (d_pub, _d_note)) = @ontology.define_entity(
      P4S22D05Doc::Witness,
      "p4_d05_doc_d",
      fn(m) {
        let pub_col = m.registered_string("pub_col")
        let note = m.registered_string("note")
        (pub_col, note)
      },
    )
    let (auth_e, _ent_e, (e_pub, _e_note)) = @ontology.define_entity(
      P4S22D05Doc::Witness,
      "p4_d05_doc_e",
      fn(m) {
        let pub_col = m.registered_string("pub_col")
        let note = m.registered_string("note")
        (pub_col, note)
      },
    )
    let (auth_f, _ent_f, (f_pub, _f_note)) = @ontology.define_entity(
      P4S22D05Doc::Witness,
      "p4_d05_doc_f",
      fn(m) {
        let pub_col = m.registered_string("pub_col")
        let note = m.registered_string("note")
        (pub_col, note)
      },
    )

    let eq_admin = @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::CallerId,
      @ontology.Expr::LitString("admin"),
    )
    let neq_admin = @ontology.Expr::Binary(
      @ontology.BinaryOp::Neq,
      @ontology.Expr::CallerId,
      @ontology.Expr::LitString("admin"),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_p4_d05",
        entities=[
          auth_a.build_spec(),
          auth_b.build_spec(),
          auth_c.build_spec(),
          auth_d.build_spec(),
          auth_e.build_spec(),
          auth_f.build_spec(),
        ],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_a_not_eq",
            entity="p4_d05_doc_a",
            shows_cols=["id", "pub_col", "note"],
            predicate=@ontology.PolicyExpr::Not(
              @ontology.PolicyExpr::Predicate(eq_admin),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_b_unary_not_eq",
            entity="p4_d05_doc_b",
            shows_cols=["id", "pub_col", "note"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Unary(@ontology.UnaryOp::Not, eq_admin),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_c_and_neq_true",
            entity="p4_d05_doc_c",
            shows_cols=["id", "pub_col", "note"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::And,
                neq_admin,
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_d_not_and_false",
            entity="p4_d05_doc_d",
            shows_cols=["id", "pub_col", "note"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Unary(
                @ontology.UnaryOp::Not,
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::And,
                  eq_admin,
                  @ontology.Expr::LitBool(false),
                ),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_e_or_true",
            entity="p4_d05_doc_e",
            shows_cols=["id", "pub_col", "note"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Or,
                eq_admin,
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_f_and_row",
            entity="p4_d05_doc_f",
            shows_cols=["id", "pub_col", "note"],
            predicate=@ontology.PolicyExpr::And(
              @ontology.PolicyExpr::Predicate(eq_admin),
              @ontology.PolicyExpr::Predicate(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(
                    entity="p4_d05_doc_f",
                    col="pub_col",
                  ),
                  @ontology.Expr::LitString("p1"),
                ),
              ),
            ),
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(name="q_a", entity="p4_d05_doc_a", projections=[
            @ontology.project_field(a_pub),
          ]),
          @ontology.QuerySpec::new(name="q_b", entity="p4_d05_doc_b", projections=[
            @ontology.project_field(b_pub),
          ]),
          @ontology.QuerySpec::new(name="q_c", entity="p4_d05_doc_c", projections=[
            @ontology.project_field(c_pub),
          ]),
          @ontology.QuerySpec::new(name="q_d", entity="p4_d05_doc_d", projections=[
            @ontology.project_field(d_pub),
          ]),
          @ontology.QuerySpec::new(name="q_e", entity="p4_d05_doc_e", projections=[
            @ontology.project_field(e_pub),
          ]),
          @ontology.QuerySpec::new(name="q_f", entity="p4_d05_doc_f", projections=[
            @ontology.project_field(f_pub),
          ]),
        ],
      ),
    ])

    let counter = @driver.CountingDriver::new(pg)
    let eng = @engine.Engine::open(counter, plan)
    for
      ent_name in [
        "p4_d05_doc_a", "p4_d05_doc_b", "p4_d05_doc_c", "p4_d05_doc_d", "p4_d05_doc_e",
        "p4_d05_doc_f",
      ] {
      eng.seed_rows(@kernel.Cap::mint(), ent_name, [
        [
          ("id", @driver.SqlValue::Text("row1")),
          ("pub_col", @driver.SqlValue::Text("p1")),
          ("note", @driver.SqlValue::Text("n1")),
        ],
      ])
    }

    // 1. Form A (`PolicyExpr::Not(Predicate(Eq(CallerId, "admin")))`):
    //    caller_id = None MUST reject FilterNotAllowed with sql_count == 0 (both filter & order_by)!
    counter.reset()
    let ra_none_flt : Result[@engine.QueryResult, @engine.EngineError] = Ok(
      eng.query(
        "q_a",
        input=@engine.QueryInput::new(
          caller_id=None,
          optional_filters=Map([("note", @driver.SqlValue::Text("n1"))]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      ra_none_flt,
      Err(@engine.EngineError::FilterNotAllowed(col="note")),
    )
    assert_eq(counter.sql_count(), 0)

    let ra_none_ord : Result[@engine.QueryResult, @engine.EngineError] = Ok(
      eng.query(
        "q_a",
        input=@engine.QueryInput::new(caller_id=None, optional_order_by=[
          ("note", @ontology.SortDir::AscNullsFirst),
        ]),
      ),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      ra_none_ord,
      Err(@engine.EngineError::FilterNotAllowed(col="note")),
    )
    assert_eq(counter.sql_count(), 0)

    //    caller_id = Some("admin") -> FilterNotAllowed with sql_count == 0
    let ra_admin : Result[@engine.QueryResult, @engine.EngineError] = Ok(
      eng.query(
        "q_a",
        input=@engine.QueryInput::new(
          caller_id=Some("admin"),
          optional_filters=Map([("note", @driver.SqlValue::Text("n1"))]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_eq(ra_admin, Err(@engine.EngineError::FilterNotAllowed(col="note")))
    assert_eq(counter.sql_count(), 0)

    //    caller_id = Some("alice") -> allowed (`sql_count == 1`), returns row1
    let ra_alice = eng.query(
      "q_a",
      input=@engine.QueryInput::new(
        caller_id=Some("alice"),
        optional_filters=Map([("note", @driver.SqlValue::Text("n1"))]),
      ),
    )
    assert_eq(counter.sql_count(), 1)
    assert_eq(p4s22_ids(ra_alice), ["row1"])

    // 2. Form B (`PolicyExpr::Predicate(Unary(Not, Eq(CallerId, "admin")))`):
    counter.reset()
    let rb_none_flt : Result[@engine.QueryResult, @engine.EngineError] = Ok(
      eng.query(
        "q_b",
        input=@engine.QueryInput::new(
          caller_id=None,
          optional_filters=Map([("note", @driver.SqlValue::Text("n1"))]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_eq(
      rb_none_flt,
      Err(@engine.EngineError::FilterNotAllowed(col="note")),
    )
    assert_eq(counter.sql_count(), 0)

    let rb_admin : Result[@engine.QueryResult, @engine.EngineError] = Ok(
      eng.query(
        "q_b",
        input=@engine.QueryInput::new(
          caller_id=Some("admin"),
          optional_filters=Map([("note", @driver.SqlValue::Text("n1"))]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_eq(rb_admin, Err(@engine.EngineError::FilterNotAllowed(col="note")))
    assert_eq(counter.sql_count(), 0)

    let rb_alice = eng.query(
      "q_b",
      input=@engine.QueryInput::new(
        caller_id=Some("alice"),
        optional_filters=Map([("note", @driver.SqlValue::Text("n1"))]),
      ),
    )
    assert_eq(counter.sql_count(), 1)
    assert_eq(p4s22_ids(rb_alice), ["row1"])

    // 3. Compound Kleene 3VL cases:
    //    C: And(Neq(CallerId, "admin"), true) with caller_id=None -> NULL AND true = NULL -> FilterNotAllowed at sql_count == 0
    counter.reset()
    let rc_none : Result[@engine.QueryResult, @engine.EngineError] = Ok(
      eng.query(
        "q_c",
        input=@engine.QueryInput::new(
          caller_id=None,
          optional_filters=Map([("note", @driver.SqlValue::Text("n1"))]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_eq(rc_none, Err(@engine.EngineError::FilterNotAllowed(col="note")))
    assert_eq(counter.sql_count(), 0)

    //    D: Not(And(Eq(CallerId, "admin"), false)) with caller_id=None -> NOT(NULL AND false) = TRUE -> allowed!
    counter.reset()
    let rd_none = eng.query(
      "q_d",
      input=@engine.QueryInput::new(
        caller_id=None,
        optional_filters=Map([("note", @driver.SqlValue::Text("n1"))]),
      ),
    )
    assert_eq(counter.sql_count(), 1)
    assert_eq(p4s22_ids(rd_none), ["row1"])

    //    E: Or(Eq(CallerId, "admin"), true) with caller_id=None -> NULL OR true = TRUE -> allowed!
    counter.reset()
    let re_none = eng.query(
      "q_e",
      input=@engine.QueryInput::new(
        caller_id=None,
        optional_filters=Map([("note", @driver.SqlValue::Text("n1"))]),
      ),
    )
    assert_eq(counter.sql_count(), 1)
    assert_eq(p4s22_ids(re_none), ["row1"])

    //    F: And(Eq(CallerId, "admin"), TargetCol("pub_col") == "p1") with caller_id=None -> TriNotTrue -> FilterNotAllowed at sql_count == 0!
    counter.reset()
    let rf_none : Result[@engine.QueryResult, @engine.EngineError] = Ok(
      eng.query(
        "q_f",
        input=@engine.QueryInput::new(
          caller_id=None,
          optional_filters=Map([("note", @driver.SqlValue::Text("n1"))]),
        ),
      ),
    ) catch {
      err => Err(err)
    }
    assert_eq(rf_none, Err(@engine.EngineError::FilterNotAllowed(col="note")))
    assert_eq(counter.sql_count(), 0)

    let rf_admin = eng.query(
      "q_f",
      input=@engine.QueryInput::new(
        caller_id=Some("admin"),
        optional_filters=Map([("note", @driver.SqlValue::Text("n1"))]),
      ),
    )
    assert_eq(counter.sql_count(), 1)
    assert_eq(p4s22_ids(rf_admin), ["row1"])
  })
}
