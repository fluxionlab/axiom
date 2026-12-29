///|
/// Phase 3 M-04 / S4.1 PostgreSQL 18.7 end-to-end dual-target (`native` + `js`) test suite
/// for `F-03` (`D-07.1` + `L-05`) and `F-04` (`D-07.2`):
/// - `F-03`:
///   1. Read-side `InParam` / `NotInParam` (`TextArray` & `IntArray`, non-empty, empty `[]`,
///      `NULL` column 3VL truth table, multi-hop `LEFT JOIN` 3VL witness protection),
///      `StartsWith` (immune to `%`/`_`/`\` wildcard injection + `NULL` safety), and
///      `QueryInput.offset` SQL pushdown across `ReadQuerySelect`, `ReadQueryGroupBy`,
///      `ReadQueryNearestExact` (Mode A), and `ReadQueryNearestHnsw` (Mode B with `_ann` expansion).
///   2. Pre-SQL rejections (`InvalidParam`): `offset < 0`, `offset` + `cursor` mutual exclusion,
///      `offset` on `CountOnly` query (`Q9`), NUL byte & lone UTF-16 surrogate in `TextArray`,
///      `ArrayParam` variant mismatch, missing required array param, scalar shadowing array param.
///   3. Write-side Mode C vs Mode D 3VL parity (`L-05` #2: `NULL = ANY('{}') -> FALSE`,
///      `NULL <> ALL('{}') -> TRUE`, `NULL = ANY(non_empty) -> NULL`, `NULL <> ALL(non_empty) -> NULL`,
///      `StartsWith` `%`/`_`/`\`), `caller_guards` with `InParam`, and `L-05` #1 `O3`
///      `IdempotencyPayloadMismatch` when `array_params` differ under the same `idempotency_key`.
/// - `F-04`:
///   4. Multi-subject `SecretPersonal` + `is_blob_ref` atomic PG 18 `RETURNING OLD` blob recovery:
///      deduplicated lexically sorted `erased_blob_refs` (filtering `NULL`/`""`/`"[ERASED]"`/`"[ERASED:*"`),
///      idempotent second erasure returning `[]`, untouched second subject, `_Change_` zero plaintext
///      for `SecretPersonal` columns, `optional_filters`/`optional_order_by` `FilterNotAllowed`,
///      and dynamic `pg_catalog` canary scan `total_hits == 0`.

///|
priv enum PgF03Parent {
  Witness
}

///|
priv enum PgF03Item {
  Witness
}

///|
priv enum PgF03SecretBox {
  Witness
}

///|
priv enum PgF03WriteRow {
  Witness
}

///|
priv enum PgF04User {
  Witness
}

///|
priv enum PgF04Cred {
  Witness
}

///|
priv enum PgF04Attach {
  Witness
}

///|
fn p3s41_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn p3s41_col(
  row : ReadOnlyArray[(String, @driver.SqlValue)],
  col : String,
) -> @driver.SqlValue? {
  for kv in row {
    if kv.0 == col {
      return Some(kv.1)
    }
  }
  None
}

///|
fn p3s41_row_texts(res : @engine.QueryResult, col : String) -> Array[String] {
  let out : Array[String] = []
  for r in res.rows {
    match p3s41_col(r, col) {
      Some(@driver.SqlValue::Text(s)) => out.push(s)
      Some(@driver.SqlValue::Null) => out.push("<NULL>")
      _ => out.push("<OTHER>")
    }
  }
  out
}

///|
async test "phase3_f03_pg: read-side InParam, NotInParam, StartsWith, 3VL JOIN witness, OFFSET pushdown, and pre-SQL rejections" {
  @driver.with_isolated_pg_db("p3_f03_read", async fn(pg) {
    let (auth_p, ent_p, (p_code, p_owner)) = @ontology.define_entity(
      PgF03Parent::Witness,
      "f03r_parent",
      fn(m) {
        (m.registered_string("pcode", nullable=true), m.fact_string("owner"))
      },
    )
    let (auth_i, _, (i_pid, i_code, i_score, i_grp, i_vec, i_is_esc)) = @ontology.define_entity(
      PgF03Item::Witness,
      "f03r_item",
      fn(m) {
        let pid = m.fact_ref(ent_p, "parent_id", nullable=true)
        let cd = m.registered_string("code", nullable=true)
        let sc = m.registered_int("score", nullable=true)
        let gr = m.registered_string("grp", nullable=true)
        let vc = m.registered_vector("emb", dims=3)
        let esc = m.derived_bool("is_esc_pref", nullable=true)
        (pid, cd, sc, gr, vc, esc)
      },
    )
    let (auth_co, _, co_val) = @ontology.define_entity(
      PgF03SecretBox::Witness,
      "f03r_co",
      fn(m) { m.fact_string("val") },
    )

    let spec_p = auth_p.build_spec()
    let spec_i = auth_i.build_spec(
      derived=[
        auth_i.define_derived(
          i_is_esc,
          @ontology.DerivedDef::SameRowScalar(
            expr=@ontology.Expr::StartsWith(
              expr=@ontology.field_expr(i_code),
              prefix=@ontology.Expr::LitString("a%b_c\\"),
            ),
          ),
        ),
      ],
      vector_indexes=[
        @ontology.VectorIndexDecl::new(
          name="idx_f03r_hnsw",
          vector_col="emb",
          metric=@ontology.VectorMetric::L2,
        ),
      ],
    )
    let spec_co = auth_co.build_spec()

    // Policy on parent: caller only sees own parents (for 3VL LEFT JOIN witness test)
    let pol_p = @ontology.PolicySpec::new(
      name="p_owner_pol",
      entity="f03r_parent",
      mode=@ontology.PolicyMode::Allow,
      predicate=@ontology.PolicyExpr::Predicate(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(p_owner),
          @ontology.Expr::CallerId,
        ),
      ),
    )
    let pol_co = @ontology.PolicySpec::new(
      name="co_pol",
      entity="f03r_co",
      mode=@ontology.PolicyMode::CountOnly,
      predicate=@ontology.PolicyExpr::AllowAll,
    )

    let tr_born_p = auth_p.export_birth(
      "born_p",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_p, p_code, @ontology.Expr::Param("pcode")),
        @ontology.birth_set(auth_p, p_owner, @ontology.Expr::Param("owner")),
      ]),
    )
    let tr_born_i = auth_i.export_birth(
      "born_i",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_i, i_pid, @ontology.Expr::Param("parent_id")),
        @ontology.birth_set(auth_i, i_code, @ontology.Expr::Param("code")),
        @ontology.birth_set(auth_i, i_score, @ontology.Expr::Param("score")),
        @ontology.birth_set(auth_i, i_grp, @ontology.Expr::Param("grp")),
        @ontology.birth_set(auth_i, i_vec, @ontology.Expr::Param("emb")),
      ]),
    )
    let tr_born_co = auth_co.export_birth(
      "born_co",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_co, co_val, @ontology.Expr::Param("val")),
      ]),
    )

    let inter_p = @ontology.InteractionDecl::new(
      "create_p",
      params=[
        p3s41_param("id", @ontology.ColumnValueType::Text),
        p3s41_param("pcode", @ontology.ColumnValueType::Text, required=false),
        p3s41_param("owner", @ontology.ColumnValueType::Text),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_p",
          tr_born_p,
          id_expr=@ontology.Expr::Param("id"),
          binding_ordinal=0,
        ),
      ],
    )
    let inter_i = @ontology.InteractionDecl::new(
      "create_i",
      params=[
        p3s41_param("id", @ontology.ColumnValueType::Text),
        p3s41_param(
          "parent_id",
          @ontology.ColumnValueType::Text,
          required=false,
        ),
        p3s41_param("code", @ontology.ColumnValueType::Text, required=false),
        p3s41_param("score", @ontology.ColumnValueType::Int64, required=false),
        p3s41_param("grp", @ontology.ColumnValueType::Text, required=false),
        p3s41_param(
          "emb",
          @ontology.ColumnValueType::Vector(dims=3),
          required=false,
        ),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_i",
          tr_born_i,
          id_expr=@ontology.Expr::Param("id"),
          binding_ordinal=0,
        ),
      ],
    )
    let inter_co = @ontology.InteractionDecl::new(
      "create_co",
      params=[
        p3s41_param("id", @ontology.ColumnValueType::Text),
        p3s41_param("val", @ontology.ColumnValueType::Text),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_co",
          tr_born_co,
          id_expr=@ontology.Expr::Param("id"),
          binding_ordinal=0,
        ),
      ],
    )

    // Queries covering every F-03 feature
    let q_in_text = @ontology.QuerySpec::new(
      name="q_in_text",
      entity="f03r_item",
      projections=[@ontology.project_field(i_code)],
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::InParam(
            expr=@ontology.field_expr(i_code),
            param="codes",
          ),
        ),
      ),
      params=[p3s41_param("codes", @ontology.ColumnValueType::TextArray)],
    )
    let q_notin_text = @ontology.QuerySpec::new(
      name="q_notin_text",
      entity="f03r_item",
      projections=[@ontology.project_field(i_code)],
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::NotInParam(
            expr=@ontology.field_expr(i_code),
            param="codes",
          ),
        ),
      ),
      params=[p3s41_param("codes", @ontology.ColumnValueType::TextArray)],
    )
    let q_in_int = @ontology.QuerySpec::new(
      name="q_in_int",
      entity="f03r_item",
      projections=[@ontology.project_field(i_code)],
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::InParam(
            expr=@ontology.field_expr(i_score),
            param="scores",
          ),
        ),
      ),
      params=[p3s41_param("scores", @ontology.ColumnValueType::IntArray)],
    )
    let q_notin_int = @ontology.QuerySpec::new(
      name="q_notin_int",
      entity="f03r_item",
      projections=[@ontology.project_field(i_code)],
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::NotInParam(
            expr=@ontology.field_expr(i_score),
            param="scores",
          ),
        ),
      ),
      params=[p3s41_param("scores", @ontology.ColumnValueType::IntArray)],
    )
    let q_join_notin = @ontology.QuerySpec::new(
      name="q_join_notin",
      entity="f03r_item",
      joins=[
        {
          from_alias: "t",
          from_fk_col: "parent_id",
          target_entity: "f03r_parent",
          target_ref_col: "id",
          join_alias: "jp",
        },
      ],
      projections=[@ontology.project_field(i_code)],
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::NotInParam(
            expr=@ontology.Expr::JoinCol(join_alias="jp", col="pcode"),
            param="banned_pcodes",
          ),
        ),
      ),
      params=[
        p3s41_param("banned_pcodes", @ontology.ColumnValueType::TextArray),
      ],
    )
    let q_sw = @ontology.QuerySpec::new(
      name="q_sw",
      entity="f03r_item",
      projections=[
        @ontology.project_field(i_code),
        @ontology.project_field(i_is_esc),
      ],
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::StartsWith(
            expr=@ontology.field_expr(i_code),
            prefix=@ontology.Expr::Param("pfx"),
          ),
        ),
      ),
      params=[
        p3s41_param("pfx", @ontology.ColumnValueType::Text, required=false),
      ],
    )
    let q_page = @ontology.QuerySpec::new(
      name="q_page",
      entity="f03r_item",
      projections=[@ontology.project_field(i_code)],
      order_by=[("score", @ontology.SortDir::AscNullsFirst)],
      limit=Some(2),
    )
    let q_grp = @ontology.QuerySpec::new(
      name="q_grp",
      entity="f03r_item",
      group_by=["grp"],
      aggregates=[{ output_name: "cnt", op: @ontology.QueryAggOp::CountAll, }],
      limit=Some(2),
    )
    let q_near_exact = @ontology.QuerySpec::new(
      name="q_near_exact",
      entity="f03r_item",
      projections=[@ontology.project_field(i_code)],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="emb",
          param_name="qvec",
          metric=@ontology.VectorMetric::L2,
          limit=2,
          ann_k=2,
          force_exact=true,
        ),
      ),
      params=[p3s41_param("qvec", @ontology.ColumnValueType::Text)],
    )
    let q_near_hnsw = @ontology.QuerySpec::new(
      name="q_near_hnsw",
      entity="f03r_item",
      projections=[@ontology.project_field(i_code)],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="emb",
          param_name="qvec",
          metric=@ontology.VectorMetric::L2,
          limit=2,
          ann_k=2,
        ),
      ),
      params=[p3s41_param("qvec", @ontology.ColumnValueType::Text)],
    )
    let q_co = @ontology.QuerySpec::new(name="q_co", entity="f03r_co", aggregates=[
      { output_name: "cnt", op: @ontology.QueryAggOp::CountAll, },
    ])

    let plan = @plan.compile_modules([
      {
        name: "f03_read_mod",
        entities: ReadOnlyArray::from_array([spec_p, spec_i, spec_co]),
        cascade_rules: ReadOnlyArray::from_array([]),
        interactions: ReadOnlyArray::from_array([inter_p, inter_i, inter_co]),
        policies: ReadOnlyArray::from_array([pol_p, pol_co]),
        queries: ReadOnlyArray::from_array([
          q_in_text, q_notin_text, q_in_int, q_notin_int, q_join_notin, q_sw, q_page,
          q_grp, q_near_exact, q_near_hnsw, q_co,
        ]),
        outboxes: ReadOnlyArray::from_array([]),
        timers: ReadOnlyArray::from_array([]),
        external_processes: ReadOnlyArray::from_array([]),
      },
    ])
    let eng = @engine.Engine::open(pg, plan)

    // Seed parents: p1 owned by alice, p2 owned by bob
    let _ = eng.dispatch(
      "create_p",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("p1")),
          ("pcode", @driver.SqlValue::Text("P_ALICE")),
          ("owner", @driver.SqlValue::Text("alice")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_p",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("p2")),
          ("pcode", @driver.SqlValue::Text("P_BOB")),
          ("owner", @driver.SqlValue::Text("bob")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_co",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("co1")),
          ("val", @driver.SqlValue::Text("hidden")),
        ]),
      ),
    )

    // Seed 5 items:
    // i1: code="a%b_c\\1", score=10, grp="g1", vec=[1,0,0], parent=p1 (alice)
    // i2: code="axbyc2",   score=20, grp="g2", vec=[2,0,0], parent=p2 (bob)
    // i3: code="a%b_c\\3", score=30, grp="g3", vec=[3,0,0], parent=NULL
    // i4: code="beta_4",   score=40, grp="g1", vec=[4,0,0], parent=p1 (alice)
    // i5: code=NULL,       score=NULL, grp="g4", vec=[5,0,0], parent=p1 (alice)
    let items : Array[
      (
        String,
        @driver.SqlValue,
        @driver.SqlValue,
        @driver.SqlValue,
        String,
        String,
      ),
    ] = [
      (
        "i1",
        @driver.SqlValue::Text("p1"),
        @driver.SqlValue::Text("a%b_c\\1"),
        @driver.SqlValue::Int(10L),
        "g1",
        "[1,0,0]",
      ),
      (
        "i2",
        @driver.SqlValue::Text("p2"),
        @driver.SqlValue::Text("axbyc2"),
        @driver.SqlValue::Int(20L),
        "g2",
        "[2,0,0]",
      ),
      (
        "i3",
        @driver.SqlValue::Null,
        @driver.SqlValue::Text("a%b_c\\3"),
        @driver.SqlValue::Int(30L),
        "g3",
        "[3,0,0]",
      ),
      (
        "i4",
        @driver.SqlValue::Text("p1"),
        @driver.SqlValue::Text("beta_4"),
        @driver.SqlValue::Int(40L),
        "g1",
        "[4,0,0]",
      ),
      (
        "i5",
        @driver.SqlValue::Text("p1"),
        @driver.SqlValue::Null,
        @driver.SqlValue::Null,
        "g4",
        "[5,0,0]",
      ),
    ]
    for it in items {
      let _ = eng.dispatch(
        "create_i",
        input=@engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text(it.0)),
            ("parent_id", it.1),
            ("code", it.2),
            ("score", it.3),
            ("grp", @driver.SqlValue::Text(it.4)),
            ("emb", @driver.SqlValue::Text(it.5)),
          ]),
        ),
      )
    }

    // 1) InParam (TextArray): non-empty & empty []
    let r_in1 = eng.query(
      "q_in_text",
      input=@engine.QueryInput::new(
        array_params=Map([
          ("codes", @engine.ArrayParam::text(["a%b_c\\1", "beta_4"])),
        ]),
      ),
    )
    assert_eq(p3s41_row_texts(r_in1, "code"), ["a%b_c\\1", "beta_4"])

    let r_in_empty = eng.query(
      "q_in_text",
      input=@engine.QueryInput::new(
        array_params=Map([("codes", @engine.ArrayParam::text([]))]),
      ),
    )
    assert_eq(r_in_empty.rows.length(), 0)

    // 2) NotInParam (TextArray): non-empty excludes NULL row (NULL <> ALL(arr) = NULL),
    //    empty [] includes ALL rows including NULL row (NULL <> ALL('{}') = TRUE)!
    let r_notin1 = eng.query(
      "q_notin_text",
      input=@engine.QueryInput::new(
        array_params=Map([
          ("codes", @engine.ArrayParam::text(["a%b_c\\1", "beta_4"])),
        ]),
      ),
    )
    assert_eq(p3s41_row_texts(r_notin1, "code"), ["axbyc2", "a%b_c\\3"])

    let r_notin_empty = eng.query(
      "q_notin_text",
      input=@engine.QueryInput::new(
        array_params=Map([("codes", @engine.ArrayParam::text([]))]),
      ),
    )
    assert_eq(r_notin_empty.rows.length(), 5)

    // 3) InParam & NotInParam (IntArray)
    let r_in_int = eng.query(
      "q_in_int",
      input=@engine.QueryInput::new(
        array_params=Map([("scores", @engine.ArrayParam::int([10L, 40L]))]),
      ),
    )
    assert_eq(p3s41_row_texts(r_in_int, "code"), ["a%b_c\\1", "beta_4"])

    let r_notin_int_empty = eng.query(
      "q_notin_int",
      input=@engine.QueryInput::new(
        array_params=Map([("scores", @engine.ArrayParam::int([]))]),
      ),
    )
    assert_eq(r_notin_int_empty.rows.length(), 5)

    let r_notin_int = eng.query(
      "q_notin_int",
      input=@engine.QueryInput::new(
        array_params=Map([("scores", @engine.ArrayParam::int([10L, 30L]))]),
      ),
    )
    assert_eq(p3s41_row_texts(r_notin_int, "code"), ["axbyc2", "beta_4"])

    // 4) Multi-hop LEFT JOIN 3VL witness on NotInParam(JoinCol, empty_arr):
    //    For caller="alice", ONLY rows with accessible parent p1 (i1, i4, i5) pass!
    //    i2 (bob's parent, policy-hidden -> NULL join) and i3 (parent_id=NULL -> NULL join)
    //    MUST NOT leak as TRUE under empty array `<> ALL('{}')`!
    let r_join = eng.query(
      "q_join_notin",
      input=@engine.QueryInput::new(
        caller_id=Some("alice"),
        array_params=Map([("banned_pcodes", @engine.ArrayParam::text([]))]),
      ),
    )
    assert_eq(p3s41_row_texts(r_join, "code"), ["a%b_c\\1", "beta_4", "<NULL>"])

    // 5) StartsWith: literal `%`, `_`, `\` immunity (no LIKE wildcard injection!) + NULL prefix
    let r_sw = eng.query(
      "q_sw",
      input=@engine.QueryInput::new(
        params=Map([("pfx", @driver.SqlValue::Text("a%b_c\\"))]),
      ),
    )
    assert_eq(p3s41_row_texts(r_sw, "code"), ["a%b_c\\1", "a%b_c\\3"])
    assert_eq(
      p3s41_col(r_sw.rows[0], "is_esc_pref"),
      Some(@driver.SqlValue::Bool(true)),
    )
    let r_sw_null = eng.query(
      "q_sw",
      input=@engine.QueryInput::new(
        params=Map([("pfx", @driver.SqlValue::Null)]),
      ),
    )
    assert_eq(r_sw_null.rows.length(), 0)

    // 6) QueryInput.offset SQL pushdown across all 4 query shapes:
    // 6a. ReadQuerySelect (order by score ASC NULLS FIRST: i5(NULL), i1(10), i2(20), i3(30), i4(40))
    let r_p1 = eng.query(
      "q_page",
      input=@engine.QueryInput::new(offset=Some(2)),
    )
    assert_true(r_p1.compiled_sql.contains("OFFSET $"))
    assert_eq(p3s41_row_texts(r_p1, "code"), ["axbyc2", "a%b_c\\3"])

    // 6b. ReadQueryGroupBy (groups g1, g2, g3, g4 -> offset 2 limit 2 returns g3, g4)
    let r_g = eng.query("q_grp", input=@engine.QueryInput::new(offset=Some(2)))
    assert_true(r_g.compiled_sql.contains("OFFSET $"))
    assert_eq(p3s41_row_texts(r_g, "grp"), ["g3", "g4"])

    // 6c. ReadQueryNearestExact (Mode A) with offset=2 (closest to [1,0,0]: i1, i2, i3, i4, i5 -> returns i3, i4)
    let r_ne = eng.query(
      "q_near_exact",
      input=@engine.QueryInput::new(
        params=Map([("qvec", @driver.SqlValue::Text("[1,0,0]"))]),
        offset=Some(2),
      ),
    )
    assert_true(r_ne.compiled_sql.contains("OFFSET $"))
    assert_eq(p3s41_row_texts(r_ne, "code"), ["a%b_c\\3", "beta_4"])

    // 6d. ReadQueryNearestHnsw (Mode B) with offset=2, limit=2, declared ann_k=2 -> expands ann_k to 4 -> returns i3, i4!
    let r_nh = eng.query(
      "q_near_hnsw",
      input=@engine.QueryInput::new(
        params=Map([("qvec", @driver.SqlValue::Text("[1,0,0]"))]),
        offset=Some(2),
      ),
    )
    assert_true(r_nh.compiled_sql.contains("OFFSET $"))
    assert_eq(p3s41_row_texts(r_nh, "code"), ["a%b_c\\3", "beta_4"])

    // 7) Pre-SQL rejections: negative offset, offset+cursor, offset on CountOnly, NUL/surrogate/mismatch
    let mut rejected_neg = false
    try {
      let _ = eng.query(
        "q_page",
        input=@engine.QueryInput::new(offset=Some(-1)),
      )
    } catch {
      @engine.EngineError::InvalidParam(name="offset", ..) =>
        rejected_neg = true
      _ => ()
    }
    assert_true(rejected_neg)

    let page0 = eng.query("q_page", input=@engine.QueryInput::new())
    assert_true(page0.next_cursor is Some(_))
    let mut rejected_cur_off = false
    try {
      let _ = eng.query(
        "q_page",
        input=@engine.QueryInput::new(cursor=page0.next_cursor, offset=Some(1)),
      )
    } catch {
      @engine.EngineError::InvalidParam(name="offset", ..) =>
        rejected_cur_off = true
      _ => ()
    }
    assert_true(rejected_cur_off)

    let mut rejected_co_off = false
    try {
      let _ = eng.query("q_co", input=@engine.QueryInput::new(offset=Some(0)))
    } catch {
      @engine.EngineError::InvalidParam(name="offset", ..) =>
        rejected_co_off = true
      _ => ()
    }
    assert_true(rejected_co_off)

    let mut rejected_nul = false
    try {
      let _ = eng.query(
        "q_in_text",
        input=@engine.QueryInput::new(
          array_params=Map([
            ("codes", @engine.ArrayParam::text(["ok", "bad\u{0000}elem"])),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::InvalidParam(name="codes", ..) => rejected_nul = true
      _ => ()
    }
    assert_true(rejected_nul)

    let lone_high = String::from_array([Int32::unsafe_to_char(0xD800)])
    let mut rejected_surr = false
    try {
      let _ = eng.query(
        "q_in_text",
        input=@engine.QueryInput::new(
          array_params=Map([("codes", @engine.ArrayParam::text([lone_high]))]),
        ),
      )
    } catch {
      @engine.EngineError::InvalidParam(name="codes", ..) =>
        rejected_surr = true
      _ => ()
    }
    assert_true(rejected_surr)

    let mut rejected_mismatch = false
    try {
      let _ = eng.query(
        "q_in_text",
        input=@engine.QueryInput::new(
          array_params=Map([("codes", @engine.ArrayParam::int([1L]))]),
        ),
      )
    } catch {
      @engine.EngineError::InvalidParam(name="codes", ..) =>
        rejected_mismatch = true
      _ => ()
    }
    assert_true(rejected_mismatch)

    let mut rejected_missing = false
    try {
      let _ = eng.query("q_in_text", input=@engine.QueryInput::new())
    } catch {
      @engine.EngineError::InvalidParam(name="codes", ..) =>
        rejected_missing = true
      _ => ()
    }
    assert_true(rejected_missing)

    let mut rejected_scalar_shadow = false
    try {
      let _ = eng.query(
        "q_in_text",
        input=@engine.QueryInput::new(
          params=Map([("codes", @driver.SqlValue::Text("a"))]),
          array_params=Map([("codes", @engine.ArrayParam::text(["a"]))]),
        ),
      )
    } catch {
      @engine.EngineError::InvalidParam(name="codes", ..) =>
        rejected_scalar_shadow = true
      _ => ()
    }
    assert_true(rejected_scalar_shadow)
  })
}

///|
async test "phase3_f03_pg_l05: Mode C vs Mode D 3VL empty-array/NULL parity and O3 array_params idempotency mismatch" {
  @driver.with_isolated_pg_db("p3_f03_write", async fn(pg) {
    // Two identical-schema entities: `f03w_c` (Mode C flat set pushdown) and `f03w_d` (Mode D fold via two ordered actions)
    let (auth_c, _, (c_grp, c_code, c_score, c_res_in, c_res_notin, c_res_sw)) = @ontology.define_entity(
      PgF03WriteRow::Witness,
      "f03w_c",
      fn(m) {
        let gr = m.fact_string("grp")
        let cd = m.registered_string("code", nullable=true)
        let sc = m.registered_int("score", nullable=true)
        let r1 = m.registered_bool("res_in", nullable=true)
        let r2 = m.registered_bool("res_notin", nullable=true)
        let r3 = m.registered_bool("res_sw", nullable=true)
        (gr, cd, sc, r1, r2, r3)
      },
    )
    let (
      auth_d,
      _,
      (d_grp, d_code, d_score, d_res_in, d_res_notin, d_res_sw, d_bump),
    ) = @ontology.define_entity(PgF03WriteRow::Witness, "f03w_d", fn(m) {
      let gr = m.fact_string("grp")
      let cd = m.registered_string("code", nullable=true)
      let sc = m.registered_int("score", nullable=true)
      let r1 = m.registered_bool("res_in", nullable=true)
      let r2 = m.registered_bool("res_notin", nullable=true)
      let r3 = m.registered_bool("res_sw", nullable=true)
      let bp = m.registered_int("bump")
      (gr, cd, sc, r1, r2, r3, bp)
    })
    let spec_c = auth_c.build_spec()
    let spec_d = auth_d.build_spec()

    let tr_seed_c = auth_c.export_birth(
      "seed_c",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c, c_grp, @ontology.Expr::LitString("all")),
        @ontology.birth_set(auth_c, c_code, @ontology.Expr::Param("code")),
        @ontology.birth_set(auth_c, c_score, @ontology.Expr::Param("score")),
      ]),
    )
    let tr_seed_d = auth_d.export_birth(
      "seed_d",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_d, d_grp, @ontology.Expr::LitString("all")),
        @ontology.birth_set(auth_d, d_code, @ontology.Expr::Param("code")),
        @ontology.birth_set(auth_d, d_score, @ontology.Expr::Param("score")),
        @ontology.birth_set(auth_d, d_bump, @ontology.Expr::LitInt(0L)),
      ]),
    )

    let tr_eval_c = auth_c.export_transition(
      "eval_c",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_c,
          c_res_in,
          @ontology.Expr::InParam(
            expr=@ontology.field_expr(c_code),
            param="t_arr",
          ),
        ),
        @ontology.patch_set(
          auth_c,
          c_res_notin,
          @ontology.Expr::NotInParam(
            expr=@ontology.field_expr(c_score),
            param="i_arr",
          ),
        ),
        @ontology.patch_set(
          auth_c,
          c_res_sw,
          @ontology.Expr::StartsWith(
            expr=@ontology.field_expr(c_code),
            prefix=@ontology.Expr::Param("pfx"),
          ),
        ),
      ]),
    )
    let tr_eval_d1 = auth_d.export_transition(
      "eval_d1",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_d,
          d_res_in,
          @ontology.Expr::InParam(
            expr=@ontology.field_expr(d_code),
            param="t_arr",
          ),
        ),
        @ontology.patch_set(
          auth_d,
          d_res_notin,
          @ontology.Expr::NotInParam(
            expr=@ontology.field_expr(d_score),
            param="i_arr",
          ),
        ),
        @ontology.patch_set(
          auth_d,
          d_res_sw,
          @ontology.Expr::StartsWith(
            expr=@ontology.field_expr(d_code),
            prefix=@ontology.Expr::Param("pfx"),
          ),
        ),
        @ontology.patch_set(auth_d, d_bump, @ontology.Expr::LitInt(1L)),
      ]),
    )
    // Second ordered action touching d_bump forces `f03w_d` onto Mode D fold path!
    let tr_eval_d2 = auth_d.export_transition(
      "eval_d2",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_d,
          d_bump,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.field_expr(d_bump),
            @ontology.Expr::LitInt(10L),
          ),
        ),
      ]),
    )

    let match_all_grp = @ontology.MatchSpec::MatchByColEq(
      target_col="grp",
      scalar=@ontology.ScalarRef::ConstScalar("all"),
      extra_filter=None,
    )

    let inter_seed = @ontology.InteractionDecl::new(
      "seed_both",
      params=[
        p3s41_param("id", @ontology.ColumnValueType::Text),
        p3s41_param("code", @ontology.ColumnValueType::Text, required=false),
        p3s41_param("score", @ontology.ColumnValueType::Int64, required=false),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_seed_c",
          tr_seed_c,
          id_expr=@ontology.Expr::Param("id"),
          binding_ordinal=0,
        ),
        @ontology.bind_birth_action(
          "a_seed_d",
          tr_seed_d,
          id_expr=@ontology.Expr::Param("id"),
          binding_ordinal=1,
        ),
      ],
    )
    let inter_eval = @ontology.InteractionDecl::new(
      "eval_both",
      params=[
        p3s41_param("t_arr", @ontology.ColumnValueType::TextArray),
        p3s41_param("i_arr", @ontology.ColumnValueType::IntArray),
        p3s41_param("pfx", @ontology.ColumnValueType::Text, required=false),
        p3s41_param("allowed_callers", @ontology.ColumnValueType::TextArray),
      ],
      caller_guards=[
        (
          "CALLER_NOT_IN_ALLOWLIST",
          @ontology.PolicyExpr::Predicate(
            @ontology.Expr::InParam(
              expr=@ontology.Expr::CallerId,
              param="allowed_callers",
            ),
          ),
        ),
      ],
      actions=[
        @ontology.bind_action(
          "a_eval_c",
          tr_eval_c,
          match_spec=match_all_grp,
          binding_ordinal=0,
        ),
        @ontology.bind_action(
          "a_eval_d1",
          tr_eval_d1,
          match_spec=match_all_grp,
          order=Some(@ontology.OrderSpec::ConstOrder(1L)),
          binding_ordinal=1,
        ),
        @ontology.bind_action(
          "a_eval_d2",
          tr_eval_d2,
          match_spec=match_all_grp,
          order=Some(@ontology.OrderSpec::ConstOrder(2L)),
          binding_ordinal=2,
        ),
      ],
    )

    let q_c = @ontology.QuerySpec::new(name="q_c", entity="f03w_c", projections=[
      @ontology.project_field(c_res_in),
      @ontology.project_field(c_res_notin),
      @ontology.project_field(c_res_sw),
    ])
    let q_d = @ontology.QuerySpec::new(name="q_d", entity="f03w_d", projections=[
      @ontology.project_field(d_res_in),
      @ontology.project_field(d_res_notin),
      @ontology.project_field(d_res_sw),
    ])

    let plan = @plan.compile_modules([
      {
        name: "f03_write_mod",
        entities: ReadOnlyArray::from_array([spec_c, spec_d]),
        cascade_rules: ReadOnlyArray::from_array([]),
        interactions: ReadOnlyArray::from_array([inter_seed, inter_eval]),
        policies: ReadOnlyArray::from_array([]),
        queries: ReadOnlyArray::from_array([q_c, q_d]),
        outboxes: ReadOnlyArray::from_array([]),
        timers: ReadOnlyArray::from_array([]),
        external_processes: ReadOnlyArray::from_array([]),
      },
    ])
    // Confirm f03w_c is Mode C (set) and f03w_d is Mode D (fold)
    let eval_plan = plan.interaction("eval_both").unwrap()
    assert_true(eval_plan.layers[0].set_entities.contains("f03w_c"))
    assert_true(eval_plan.layers[0].fold_entities.contains("f03w_d"))

    let eng = @engine.Engine::open(pg, plan)

    // Seed r1 (matching), r2 (non-matching), r3 (NULLs)
    let _ = eng.dispatch(
      "seed_both",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("r1")),
          ("code", @driver.SqlValue::Text("x%y_1")),
          ("score", @driver.SqlValue::Int(10L)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "seed_both",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("r2")),
          ("code", @driver.SqlValue::Text("xzy_2")),
          ("score", @driver.SqlValue::Int(20L)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "seed_both",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("r3")),
          ("code", @driver.SqlValue::Null),
          ("score", @driver.SqlValue::Null),
        ]),
      ),
    )

    // Caller guard rejection via InParam
    let mut refused_caller = false
    try {
      let _ = eng.dispatch(
        "eval_both",
        input=@engine.DispatchInput::new(
          caller_id=Some("mallory"),
          params=Map([("pfx", @driver.SqlValue::Text("x%y"))]),
          array_params=Map([
            ("t_arr", @engine.ArrayParam::text([])),
            ("i_arr", @engine.ArrayParam::int([])),
            ("allowed_callers", @engine.ArrayParam::text(["alice", "bob"])),
          ]),
        ),
      )
    } catch {
      @engine.EngineError::Refused(code="CALLER_NOT_IN_ALLOWLIST") =>
        refused_caller = true
      _ => ()
    }
    assert_true(refused_caller)

    // Case A (L-05 #2): Empty arrays -> NULL = ANY('{}') = FALSE, NULL <> ALL('{}') = TRUE!
    let _ = eng.dispatch(
      "eval_both",
      input=@engine.DispatchInput::new(
        caller_id=Some("alice"),
        params=Map([("pfx", @driver.SqlValue::Text("x%y"))]),
        array_params=Map([
          ("t_arr", @engine.ArrayParam::text([])),
          ("i_arr", @engine.ArrayParam::int([])),
          ("allowed_callers", @engine.ArrayParam::text(["alice"])),
        ]),
        idempotency_key=Some("idem-f03-empty"),
      ),
    )
    let rc_empty = eng.query("q_c")
    let rd_empty = eng.query("q_d")
    // Exact Mode C == Mode D parity across all 3 rows (including NULL row r3!)
    assert_eq(rc_empty.rows, rd_empty.rows)
    // Verify r3 (index 2): res_in = FALSE, res_notin = TRUE, res_sw = NULL
    assert_eq(
      p3s41_col(rc_empty.rows[2], "res_in"),
      Some(@driver.SqlValue::Bool(false)),
    )
    assert_eq(
      p3s41_col(rc_empty.rows[2], "res_notin"),
      Some(@driver.SqlValue::Bool(true)),
    )
    assert_eq(
      p3s41_col(rc_empty.rows[2], "res_sw"),
      Some(@driver.SqlValue::Null),
    )
    // Verify r1 vs r2 StartsWith `%` immunity
    assert_eq(
      p3s41_col(rc_empty.rows[0], "res_sw"),
      Some(@driver.SqlValue::Bool(true)),
    )
    assert_eq(
      p3s41_col(rc_empty.rows[1], "res_sw"),
      Some(@driver.SqlValue::Bool(false)),
    )

    // Case B (L-05 #1): Idempotent replay with SAME array_params succeeds; DIFFERENT array_params raises O3 IdempotencyPayloadMismatch!
    let _ = eng.dispatch(
      "eval_both",
      input=@engine.DispatchInput::new(
        caller_id=Some("alice"),
        params=Map([("pfx", @driver.SqlValue::Text("x%y"))]),
        array_params=Map([
          ("t_arr", @engine.ArrayParam::text([])),
          ("i_arr", @engine.ArrayParam::int([])),
          ("allowed_callers", @engine.ArrayParam::text(["alice"])),
        ]),
        idempotency_key=Some("idem-f03-empty"),
      ),
    )
    let mut o3_mismatch = false
    try {
      let _ = eng.dispatch(
        "eval_both",
        input=@engine.DispatchInput::new(
          caller_id=Some("alice"),
          params=Map([("pfx", @driver.SqlValue::Text("x%y"))]),
          array_params=Map([
            ("t_arr", @engine.ArrayParam::text(["x%y_1"])),
            ("i_arr", @engine.ArrayParam::int([])),
            ("allowed_callers", @engine.ArrayParam::text(["alice"])),
          ]),
          idempotency_key=Some("idem-f03-empty"),
        ),
      )
    } catch {
      @engine.EngineError::IdempotencyPayloadMismatch(key="idem-f03-empty") =>
        o3_mismatch = true
      _ => ()
    }
    assert_true(o3_mismatch)

    // Case C: Non-empty arrays -> NULL = ANY(arr) = NULL, NULL <> ALL(arr) = NULL (Mode C == Mode D!)
    let _ = eng.dispatch(
      "eval_both",
      input=@engine.DispatchInput::new(
        caller_id=Some("alice"),
        params=Map([("pfx", @driver.SqlValue::Null)]),
        array_params=Map([
          ("t_arr", @engine.ArrayParam::text(["x%y_1"])),
          ("i_arr", @engine.ArrayParam::int([10L])),
          ("allowed_callers", @engine.ArrayParam::text(["alice"])),
        ]),
      ),
    )
    let rc_nonempty = eng.query("q_c")
    let rd_nonempty = eng.query("q_d")
    assert_eq(rc_nonempty.rows, rd_nonempty.rows)
    // r1: res_in=true, res_notin=false
    assert_eq(
      p3s41_col(rc_nonempty.rows[0], "res_in"),
      Some(@driver.SqlValue::Bool(true)),
    )
    assert_eq(
      p3s41_col(rc_nonempty.rows[0], "res_notin"),
      Some(@driver.SqlValue::Bool(false)),
    )
    // r2: res_in=false, res_notin=true
    assert_eq(
      p3s41_col(rc_nonempty.rows[1], "res_in"),
      Some(@driver.SqlValue::Bool(false)),
    )
    assert_eq(
      p3s41_col(rc_nonempty.rows[1], "res_notin"),
      Some(@driver.SqlValue::Bool(true)),
    )
    // r3 (NULLs): res_in=NULL, res_notin=NULL, res_sw=NULL
    assert_eq(
      p3s41_col(rc_nonempty.rows[2], "res_in"),
      Some(@driver.SqlValue::Null),
    )
    assert_eq(
      p3s41_col(rc_nonempty.rows[2], "res_notin"),
      Some(@driver.SqlValue::Null),
    )
    assert_eq(
      p3s41_col(rc_nonempty.rows[2], "res_sw"),
      Some(@driver.SqlValue::Null),
    )
  })
}

///|
async test "phase3_f04_pg: multi-subject SecretPersonal + is_blob_ref RETURNING OLD atomic recovery, _Change_ hygiene, and canary=0" {
  @driver.with_isolated_pg_db("p3_f04_pg", async fn(pg) {
    let (auth_u, ent_u, u_email) = @ontology.define_entity(
      PgF04User::Witness,
      "f04pg_user",
      fn(m) {
        m.registered_personal_string(
          "email",
          subject_entity="f04pg_user",
          subject_path=["id"],
          nullable=false,
        )
      },
    )
    let (
      auth_c,
      _,
      (c_u, c_api_key, c_cert_blob, c_avatar_blob, c_derived_key, c_label),
    ) = @ontology.define_entity(PgF04Cred::Witness, "f04pg_cred", fn(m) {
      let uf = m.fact_ref(ent_u, "user_id")
      let key = m.registered_secret_personal_string(
        "api_key",
        subject_entity="f04pg_user",
        subject_path=["user_id"],
        nullable=false,
      )
      let cert = m.registered_secret_personal_string(
        "cert_blob",
        subject_entity="f04pg_user",
        subject_path=["user_id"],
        nullable=false,
        is_blob_ref=true,
      )
      let av = m.registered_personal_string(
        "avatar_blob",
        subject_entity="f04pg_user",
        subject_path=["user_id"],
        nullable=true,
        is_blob_ref=true,
      )
      let dkey = m.derived_secret_personal_string(
        "derived_key",
        subject_entity="f04pg_user",
        subject_path=["user_id"],
      )
      let lbl = m.registered_string("label", nullable=true)
      (uf, key, cert, av, dkey, lbl)
    })
    let (auth_a, _, (a_u, a_file_blob)) = @ontology.define_entity(
      PgF04Attach::Witness,
      "f04pg_attach",
      fn(m) {
        let uf = m.fact_ref(ent_u, "user_id")
        let fb = m.registered_personal_string(
          "file_blob",
          subject_entity="f04pg_user",
          subject_path=["user_id"],
          nullable=true,
          is_blob_ref=true,
        )
        (uf, fb)
      },
    )

    let spec_u = auth_u.build_spec(record_changes=true)
    let spec_c = auth_c.build_spec(
      record_changes=true,
      uniques=[
        @ontology.UniqueConstraint::UniqueCols(
          name="uq_f04pg_cert_blob",
          cols=ReadOnlyArray::from_array(["cert_blob"]),
        ),
      ],
      derived=[
        auth_c.define_derived(
          c_derived_key,
          @ontology.DerivedDef::SameRowScalar(
            expr=@ontology.field_expr(c_api_key),
          ),
        ),
      ],
    )
    let spec_a = auth_a.build_spec(record_changes=true)

    let tr_u = auth_u.export_birth(
      "born_u",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
      ]),
    )
    let tr_c = auth_c.export_birth(
      "born_c",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_c, c_u, @ontology.Expr::Param("user_id")),
        @ontology.birth_set(auth_c, c_api_key, @ontology.Expr::Param("api_key")),
        @ontology.birth_set(
          auth_c,
          c_cert_blob,
          @ontology.Expr::Param("cert_blob"),
        ),
        @ontology.birth_set(
          auth_c,
          c_avatar_blob,
          @ontology.Expr::Param("avatar_blob"),
        ),
        @ontology.birth_set(auth_c, c_label, @ontology.Expr::Param("label")),
      ]),
    )
    let tr_a = auth_a.export_birth(
      "born_a",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_a, a_u, @ontology.Expr::Param("user_id")),
        @ontology.birth_set(
          auth_a,
          a_file_blob,
          @ontology.Expr::Param("file_blob"),
        ),
      ]),
    )

    let inter_u = @ontology.InteractionDecl::new(
      "create_user",
      params=[
        p3s41_param("id", @ontology.ColumnValueType::Text),
        p3s41_param("email", @ontology.ColumnValueType::Text),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_u",
          tr_u,
          id_expr=@ontology.Expr::Param("id"),
          binding_ordinal=0,
        ),
      ],
    )
    let inter_c = @ontology.InteractionDecl::new(
      "create_cred",
      params=[
        p3s41_param("id", @ontology.ColumnValueType::Text),
        p3s41_param("user_id", @ontology.ColumnValueType::Text),
        p3s41_param("api_key", @ontology.ColumnValueType::Text),
        p3s41_param("cert_blob", @ontology.ColumnValueType::Text),
        p3s41_param(
          "avatar_blob",
          @ontology.ColumnValueType::Text,
          required=false,
        ),
        p3s41_param("label", @ontology.ColumnValueType::Text, required=false),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_c",
          tr_c,
          id_expr=@ontology.Expr::Param("id"),
          binding_ordinal=0,
        ),
      ],
    )
    let inter_a = @ontology.InteractionDecl::new(
      "create_attach",
      params=[
        p3s41_param("id", @ontology.ColumnValueType::Text),
        p3s41_param("user_id", @ontology.ColumnValueType::Text),
        p3s41_param(
          "file_blob",
          @ontology.ColumnValueType::Text,
          required=false,
        ),
      ],
      actions=[
        @ontology.bind_birth_action(
          "a_a",
          tr_a,
          id_expr=@ontology.Expr::Param("id"),
          binding_ordinal=0,
        ),
      ],
    )

    let q_creds = @ontology.QuerySpec::new(
      name="q_creds",
      entity="f04pg_cred",
      projections=[@ontology.project_field(c_label)],
    )

    let plan = @plan.compile_modules([
      {
        name: "f04_pg_mod",
        entities: ReadOnlyArray::from_array([spec_u, spec_c, spec_a]),
        cascade_rules: ReadOnlyArray::from_array([]),
        interactions: ReadOnlyArray::from_array([inter_u, inter_c, inter_a]),
        policies: ReadOnlyArray::from_array([]),
        queries: ReadOnlyArray::from_array([q_creds]),
        outboxes: ReadOnlyArray::from_array([]),
        timers: ReadOnlyArray::from_array([]),
        external_processes: ReadOnlyArray::from_array([]),
      },
    ])
    let eng = @engine.Engine::open(pg, plan)

    // Seed two subjects u1 and u2
    let u1_email = "canary_u1_email_991@example.test"
    let u1_key = "canary_u1_secret_api_key_771"
    let u1_cert1 = "s3://blobs/u1/cert_z.pem"
    let u1_cert2 = "s3://blobs/u1/cert_a.pem"
    let u1_av = "s3://blobs/u1/avatar.png"
    let u1_file = "s3://blobs/u1/doc.pdf"

    let u2_email = "canary_u2_email_882@example.test"
    let u2_key = "canary_u2_secret_api_key_662"
    let u2_cert = "s3://blobs/u2/cert.pem"
    let u2_av = "s3://blobs/u2/avatar.png"

    let _ = eng.dispatch(
      "create_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u1")),
          ("email", @driver.SqlValue::Text(u1_email)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_user",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("u2")),
          ("email", @driver.SqlValue::Text(u2_email)),
        ]),
      ),
    )

    // u1 credentials: two rows (one with avatar, one with NULL avatar) + attachment duplicating u1_av & adding u1_file + empty ""
    let _ = eng.dispatch(
      "create_cred",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c1")),
          ("user_id", @driver.SqlValue::Text("u1")),
          ("api_key", @driver.SqlValue::Text(u1_key)),
          ("cert_blob", @driver.SqlValue::Text(u1_cert1)),
          ("avatar_blob", @driver.SqlValue::Text(u1_av)),
          ("label", @driver.SqlValue::Text("u1_primary")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_cred",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c2")),
          ("user_id", @driver.SqlValue::Text("u1")),
          ("api_key", @driver.SqlValue::Text(u1_key)),
          ("cert_blob", @driver.SqlValue::Text(u1_cert2)),
          ("avatar_blob", @driver.SqlValue::Null),
          ("label", @driver.SqlValue::Text("u1_secondary")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_attach",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a1")),
          ("user_id", @driver.SqlValue::Text("u1")),
          ("file_blob", @driver.SqlValue::Text(u1_av)), // duplicate of c1.avatar_blob -> must deduplicate!
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_attach",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a2")),
          ("user_id", @driver.SqlValue::Text("u1")),
          ("file_blob", @driver.SqlValue::Text(u1_file)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_attach",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("a3")),
          ("user_id", @driver.SqlValue::Text("u1")),
          ("file_blob", @driver.SqlValue::Text("")), // empty string -> must be filtered out!
        ]),
      ),
    )

    // u2 credential (must remain untouched after u1 erasure)
    let _ = eng.dispatch(
      "create_cred",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("c3")),
          ("user_id", @driver.SqlValue::Text("u2")),
          ("api_key", @driver.SqlValue::Text(u2_key)),
          ("cert_blob", @driver.SqlValue::Text(u2_cert)),
          ("avatar_blob", @driver.SqlValue::Text(u2_av)),
          ("label", @driver.SqlValue::Text("u2_primary")),
        ]),
      ),
    )

    // 1) Runtime optional_filters & optional_order_by MUST reject SecretPersonal columns (sql_count == 0)
    let mut flt_denied = false
    try {
      let _ = eng.query(
        "q_creds",
        input=@engine.QueryInput::new(
          optional_filters=Map([("api_key", @driver.SqlValue::Text(u1_key))]),
        ),
      )
    } catch {
      @engine.EngineError::FilterNotAllowed(col="api_key") => flt_denied = true
      _ => ()
    }
    assert_true(flt_denied)

    let mut ord_denied = false
    try {
      let _ = eng.query(
        "q_creds",
        input=@engine.QueryInput::new(optional_order_by=[
          ("cert_blob", @ontology.SortDir::AscNullsFirst),
        ]),
      )
    } catch {
      @engine.EngineError::FilterNotAllowed(col="cert_blob") =>
        ord_denied = true
      _ => ()
    }
    assert_true(ord_denied)

    // 2) Verify `_Change_` NEVER logged SecretPersonal columns (`api_key`, `cert_blob`) even BEFORE erasure!
    let chg_secret_rows = @driver.DatabaseDriver::query(
      pg,
      "SELECT count(*) FROM \"_Change_\" WHERE \"col_name\" IN ('api_key', 'cert_blob') OR \"new_val\" LIKE '%canary_u1_secret%' OR \"new_val\" LIKE '%cert_z.pem%'",
      [],
    )
    assert_eq(chg_secret_rows[0].get_at(0), Some(@driver.SqlValue::Int(0L)))

    // 3) First erasure of u1: returns EXACT deduplicated lexically sorted blob refs!
    let res1 = eng.erase_subject(subject_entity="f04pg_user", subject_id="u1")
    assert_true(res1.subject_found)
    assert_eq(
      res1.erased_blob_refs,
      ReadOnlyArray::from_array([u1_av, u1_cert2, u1_cert1, u1_file]),
    )

    // 4) Dynamic pg_catalog canary scan across ENTIRE public schema: ZERO hits for every u1 canary!
    for canary in [u1_email, u1_key, u1_cert1, u1_cert2, u1_av, u1_file] {
      let report = eng.scan_canary_across_public_schema(canary)
      assert_true(report.tables_scanned >= 5)
      assert_eq(report.total_hits, 0)
    }

    // 5) Verify u2's data & SecretPersonal credentials & blob refs are completely untouched!
    let u2_check = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"api_key\", \"cert_blob\", \"avatar_blob\", \"derived_key\" FROM \"f04pg_cred\" WHERE \"id\" = 'c3'",
      [],
    )
    assert_eq(u2_check.length(), 1)
    assert_eq(u2_check[0].get_at(0), Some(@driver.SqlValue::Text(u2_key)))
    assert_eq(u2_check[0].get_at(1), Some(@driver.SqlValue::Text(u2_cert)))
    assert_eq(u2_check[0].get_at(2), Some(@driver.SqlValue::Text(u2_av)))
    assert_eq(u2_check[0].get_at(3), Some(@driver.SqlValue::Text(u2_key)))

    // 6) Second idempotent erasure of u1: returns EMPTY `erased_blob_refs` (sentinels filtered!)
    let res2 = eng.erase_subject(subject_entity="f04pg_user", subject_id="u1")
    assert_true(res2.subject_found)
    assert_eq(res2.erased_blob_refs.length(), 0)

    // 7) Erase u2: returns exact u2 blob refs & zero canary hits!
    let res3 = eng.erase_subject(subject_entity="f04pg_user", subject_id="u2")
    assert_true(res3.subject_found)
    assert_eq(
      res3.erased_blob_refs,
      ReadOnlyArray::from_array([u2_av, u2_cert]),
    )
    for canary in [u2_email, u2_key, u2_cert, u2_av] {
      let report = eng.scan_canary_across_public_schema(canary)
      assert_eq(report.total_hits, 0)
    }
  })
}
