///|
enum C31User {
  Witness
}

///|
enum C31Doc {
  Witness
}

///|
enum C31OrDoc {
  Witness
}

///|
enum C31Item {
  Witness
}

///|
enum C31Reg {
  Witness
}

///|
enum C31Cust {
  Witness
}

///|
enum C31Ord {
  Witness
}

///|
async test "def_c31_02: 5,000-row PG 18.7 EXPLAIN 0 Seq Scan for PolicyMode::OnlyBy and disjunctive OR policies (Select, GroupBy, SeekCursor, Mode A NearestExact)" {
  @driver.with_isolated_pg_db("def_c31_02_onlyby_or_explain", async fn(pg) {
    let (auth_ob, _, (ob_ten, ob_grp, ob_sc, _ob_emb)) = @ontology.define_entity(
      C31Doc::Witness,
      "c31_onlyby_doc",
      fn(m) {
        let ten = m.fact_string("tenant_id")
        let grp = m.fact_string("grp")
        let sc = m.registered_int("score", nullable=false)
        let emb = m.registered_vector("emb", dims=8, nullable=false)
        (ten, grp, sc, emb)
      },
    )
    let (auth_or, _, (or_ten, or_tag, or_sc, _or_emb)) = @ontology.define_entity(
      C31OrDoc::Witness,
      "c31_or_doc",
      fn(m) {
        let ten = m.fact_string("tenant_id")
        let tag = m.registered_string("tag", nullable=false)
        let sc = m.registered_int("score", nullable=false)
        let emb = m.registered_vector("emb", dims=8, nullable=false)
        (ten, tag, sc, emb)
      },
    )

    let q_ob_sel = @ontology.QuerySpec::new(
      name="q_ob_sel",
      entity="c31_onlyby_doc",
      params=[
        {
          name: "tenant_id",
          value_type: @ontology.ColumnValueType::Text,
          required: true,
        },
      ],
      projections=[
        @ontology.project_field(ob_ten),
        @ontology.project_field(ob_sc),
      ],
      order_by=[("score", @ontology.SortDir::DescNullsLast)],
      limit=Some(10),
    )
    let q_ob_grp = @ontology.QuerySpec::new(
      name="q_ob_grp",
      entity="c31_onlyby_doc",
      params=[
        {
          name: "tenant_id",
          value_type: @ontology.ColumnValueType::Text,
          required: true,
        },
      ],
      group_by=["grp"],
      aggregates=[
        @ontology.QueryAggCol::new(
          output_name="cnt",
          op=@ontology.QueryAggOp::CountAll,
        ),
      ],
    )
    let q_ob_near = @ontology.QuerySpec::new(
      name="q_ob_near",
      entity="c31_onlyby_doc",
      params=[
        {
          name: "tenant_id",
          value_type: @ontology.ColumnValueType::Text,
          required: true,
        },
      ],
      projections=[@ontology.project_field(ob_ten)],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="emb",
          metric=@ontology.VectorMetric::Cosine,
          limit=5,
        ),
      ),
    )
    let q_or_sel = @ontology.QuerySpec::new(
      name="q_or_sel",
      entity="c31_or_doc",
      params=[
        {
          name: "tenant_id",
          value_type: @ontology.ColumnValueType::Text,
          required: true,
        },
      ],
      projections=[
        @ontology.project_field(or_ten),
        @ontology.project_field(or_tag),
      ],
    )
    let q_or_near = @ontology.QuerySpec::new(
      name="q_or_near",
      entity="c31_or_doc",
      params=[
        {
          name: "tenant_id",
          value_type: @ontology.ColumnValueType::Text,
          required: true,
        },
      ],
      projections=[
        @ontology.project_field(or_ten),
        @ontology.project_field(or_tag),
      ],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="emb",
          metric=@ontology.VectorMetric::Cosine,
          limit=5,
        ),
      ),
    )
    let _ = (ob_grp, or_sc)

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_def_c31_02",
        entities=[auth_ob.build_spec(), auth_or.build_spec()],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_ob",
            entity="c31_onlyby_doc",
            mode=@ontology.PolicyMode::OnlyBy(col="tenant_id"),
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
          @ontology.PolicySpec::new(
            name="pol_or_ten",
            entity="c31_or_doc",
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="c31_or_doc", col="tenant_id"),
                @ontology.Expr::Param("tenant_id"),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_or_pub",
            entity="c31_or_doc",
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="c31_or_doc", col="tag"),
                @ontology.Expr::LitString("public"),
              ),
            ),
          ),
        ],
        queries=[q_ob_sel, q_ob_grp, q_ob_near, q_or_sel, q_or_near],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)

    // Bulk load 5,000 rows into both tables (selective t_rare = 15 rows, public = 10 rows)
    let ids : Array[String] = []
    let tens : Array[String] = []
    let grps : Array[String] = []
    let tags : Array[String] = []
    let scores : Array[Int64?] = []
    let vecs : Array[String] = []
    for i = 0; i < 5000; i = i + 1 {
      ids.push("d_" + s23_pad5(i))
      tens.push(if i < 15 { "t_rare" } else { "t_bg_" + (i % 50).to_string() })
      grps.push("g_" + (i % 5).to_string())
      tags.push(if i >= 100 && i < 110 { "public" } else { "priv" })
      scores.push(Some((i * 17 % 1000).to_int64()))
      vecs.push("[1,0,0,0,0,0,0,0]")
    }
    s23_exec(
      pg,
      "INSERT INTO \"c31_onlyby_doc\" (\"id\", \"tenant_id\", \"grp\", \"score\", \"emb\") SELECT u.id, u.ten, u.g, u.sc, u.v::vector FROM UNNEST($1::text[], $2::text[], $3::text[], $4::bigint[], $5::text[]) AS u(id, ten, g, sc, v)",
      [
        @driver.SqlValue::Text(s23_encode_pg_text_arr(ids)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(tens)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(grps)),
        @driver.SqlValue::Text(s23_encode_pg_int_arr(scores)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(vecs)),
      ],
    )
    s23_exec(
      pg,
      "INSERT INTO \"c31_or_doc\" (\"id\", \"tenant_id\", \"tag\", \"score\", \"emb\") SELECT u.id, u.ten, u.tg, u.sc, u.v::vector FROM UNNEST($1::text[], $2::text[], $3::text[], $4::bigint[], $5::text[]) AS u(id, ten, tg, sc, v)",
      [
        @driver.SqlValue::Text(s23_encode_pg_text_arr(ids)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(tens)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(tags)),
        @driver.SqlValue::Text(s23_encode_pg_int_arr(scores)),
        @driver.SqlValue::Text(s23_encode_pg_text_arr(vecs)),
      ],
    )
    s23_exec(pg, "ANALYZE \"c31_onlyby_doc\"", [])
    s23_exec(pg, "ANALYZE \"c31_or_doc\"", [])

    let p_ten = Map([("tenant_id", @driver.SqlValue::Text("t_rare"))])
    let p_near = Map([
      ("tenant_id", @driver.SqlValue::Text("t_rare")),
      ("query_vec", @driver.SqlValue::Text("[1,0,0,0,0,0,0,0]")),
    ])

    // 1. OnlyBy ReadQuerySelect -> 0 Seq Scan
    let (op1, bp1) = eng.compile_query_sql(
      "q_ob_sel",
      input=@engine.QueryInput::new(params=p_ten),
    )
    let sql1 = match op1 {
      @sql_compiler.SqlPlanOp::ReadQuerySelect(sql~, ..) => sql
      _ => fail("expected ReadQuerySelect")
    }
    let exp1 = s23_explain_text(pg, sql1, bp1)
    assert_false(exp1.contains("Seq Scan"))

    // 2. OnlyBy ReadQuerySeekCursor -> 0 Seq Scan
    let cur_ob : @engine.KeysetCursor = {
      values: ReadOnlyArray::from_array([("score", @driver.SqlValue::Int(500L))]),
      anchor_id: "d_00005",
      anchor_only: false,
    }
    let (op1c, bp1c) = eng.compile_query_sql(
      "q_ob_sel",
      input=@engine.QueryInput::new(params=p_ten, cursor=Some(cur_ob)),
    )
    let sql1c = match op1c {
      @sql_compiler.SqlPlanOp::ReadQuerySeekCursor(sql~, ..) => sql
      _ => fail("expected ReadQuerySeekCursor")
    }
    let exp1c = s23_explain_text(pg, sql1c, bp1c)
    assert_false(exp1c.contains("Seq Scan"))

    // 3. OnlyBy ReadQueryGroupBy -> 0 Seq Scan
    let (op2, bp2) = eng.compile_query_sql(
      "q_ob_grp",
      input=@engine.QueryInput::new(params=p_ten),
    )
    let sql2 = match op2 {
      @sql_compiler.SqlPlanOp::ReadQueryGroupBy(sql~, ..) => sql
      _ => fail("expected ReadQueryGroupBy")
    }
    let exp2 = s23_explain_text(pg, sql2, bp2)
    assert_false(exp2.contains("Seq Scan"))

    // 4. OnlyBy Mode A ReadQueryNearestExact -> 0 Seq Scan
    let (op3, bp3) = eng.compile_query_sql(
      "q_ob_near",
      input=@engine.QueryInput::new(params=p_near),
    )
    let sql3 = match op3 {
      @sql_compiler.SqlPlanOp::ReadQueryNearestExact(sql~, ..) => sql
      _ => fail("expected ReadQueryNearestExact")
    }
    let exp3 = s23_explain_text(pg, sql3, bp3)
    assert_false(exp3.contains("Seq Scan"))

    // 5. Disjunctive OR ReadQuerySelect -> BitmapOr / Index Scan, 0 Seq Scan
    let (op4, bp4) = eng.compile_query_sql(
      "q_or_sel",
      input=@engine.QueryInput::new(params=p_ten),
    )
    let sql4 = match op4 {
      @sql_compiler.SqlPlanOp::ReadQuerySelect(sql~, ..) => sql
      _ => fail("expected ReadQuerySelect")
    }
    let exp4 = s23_explain_text(pg, sql4, bp4)
    assert_false(exp4.contains("Seq Scan"))
    let res4 = eng.query(
      "q_or_sel",
      input=@engine.QueryInput::new(params=p_ten),
    )
    assert_eq(res4.rows.length(), 25) // 15 t_rare + 10 public

    // 6. Disjunctive OR Mode A ReadQueryNearestExact -> BitmapOr / Index Scan, 0 Seq Scan
    let (op5, bp5) = eng.compile_query_sql(
      "q_or_near",
      input=@engine.QueryInput::new(params=p_near),
    )
    let sql5 = match op5 {
      @sql_compiler.SqlPlanOp::ReadQueryNearestExact(sql~, ..) => sql
      _ => fail("expected ReadQueryNearestExact")
    }
    let exp5 = s23_explain_text(pg, sql5, bp5)
    assert_false(exp5.contains("Seq Scan"))
    let res5 = eng.query(
      "q_or_near",
      input=@engine.QueryInput::new(params=p_near),
    )
    assert_eq(res5.rows.length(), 5)
  })
}

///|
async test "def_c31_03: OutcomeSpec::Projected under PolicyExpr::IsLive and PolicyMode::OnlyBy returns authorized rows" {
  @driver.with_isolated_pg_db("def_c31_03_outcome_islive", async fn(pg) {
    // 0. Live subject entity (`DEF-C40-04`: IsLive(CallerId) requires exactly 1 Personal subject entity)
    let (auth_u, _, u_email) = @ontology.define_entity(
      C31User::Witness,
      "c31_live_user",
      fn(m) {
        m.registered_personal_string(
          "email",
          subject_entity="c31_live_user",
          subject_path=["id"],
          nullable=true,
        )
      },
    )
    let b_u = auth_u.export_birth(
      "birth_live_u",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([
          @ontology.birth_set(auth_u, u_email, @ontology.Expr::Param("email")),
        ]),
      ),
    )
    // 1. PolicyExpr::IsLive(subject_expr=CallerId)
    let (auth_i, _, i_val) = @ontology.define_entity(
      C31Item::Witness,
      "c31_live_item",
      fn(m) { m.registered_int("val") },
    )
    let b_i = auth_i.export_birth(
      "birth_live",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([
          @ontology.birth_set(auth_i, i_val, @ontology.Expr::Param("val")),
        ]),
      ),
    )
    // 2. PolicyMode::OnlyBy(col="token")
    let (auth_ob, _, (ob_tok, ob_val)) = @ontology.define_entity(
      C31Doc::Witness,
      "c31_ob_item",
      fn(m) {
        let tok = m.fact_string("token")
        let v = m.registered_int("val")
        (tok, v)
      },
    )
    let b_ob = auth_ob.export_birth(
      "birth_ob",
      body=@ontology.TransitionStmt::Patch(
        ReadOnlyArray::from_array([
          @ontology.birth_set(auth_ob, ob_tok, @ontology.Expr::Param("token")),
          @ontology.birth_set(auth_ob, ob_val, @ontology.Expr::Param("val")),
        ]),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_def_c31_03",
        entities=[
          auth_u.build_spec(),
          auth_i.build_spec(),
          auth_ob.build_spec(),
        ],
        policies=[
          @ontology.PolicySpec::new(
            name="pol_live_caller",
            entity="c31_live_item",
            shows_cols=["val"],
            predicate=@ontology.PolicyExpr::IsLive(
              subject_expr=@ontology.Expr::CallerId,
              is_caller_param_derived=false,
            ),
          ),
          @ontology.PolicySpec::new(
            name="pol_onlyby_tok",
            entity="c31_ob_item",
            mode=@ontology.PolicyMode::OnlyBy(col="token"),
            shows_cols=["val"],
            predicate=@ontology.PolicyExpr::AllowAll,
          ),
        ],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_live_u",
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
                "a_bu",
                b_u,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "create_live",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "val",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_bl",
                b_i,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="c31_live_item",
              cols=ReadOnlyArray::from_array([@ontology.project_field(i_val)]),
            ),
          ),
          @ontology.InteractionDecl::new(
            "create_ob",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "token",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "val",
                value_type: @ontology.ColumnValueType::Int64,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "a_bo",
                b_ob,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
            outcome=@ontology.OutcomeSpec::Projected(
              entity="c31_ob_item",
              cols=ReadOnlyArray::from_array([@ontology.project_field(ob_val)]),
            ),
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)

    // Seed live subject "alice"
    let _ = eng.dispatch(
      "create_live_u",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("alice")),
          ("email", @driver.SqlValue::Text("alice@example.com")),
        ]),
      ),
    )

    // With caller_id=Some("alice"), IsLive(CallerId) evaluates TRUE -> returns 1 projected row
    let r_live = eng.dispatch(
      "create_live",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("l1")),
          ("val", @driver.SqlValue::Int(42L)),
        ]),
        caller_id=Some("alice"),
      ),
    )
    match r_live.outcome {
      @engine.DispatchOutcome::Projected(entity="c31_live_item", rows~) => {
        assert_eq(rows.length(), 1)
        assert_eq(s23_row_text(rows[0], "id"), Some("l1"))
        assert_eq(s23_row_val(rows[0], "val"), @driver.SqlValue::Int(42L))
      }
      _ => fail("expected Projected outcome for IsLive")
    }

    // With caller_id=None, IsLive(CallerId) evaluates FALSE -> returns 0 projected rows
    let r_anon = eng.dispatch(
      "create_live",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("l2")),
          ("val", @driver.SqlValue::Int(99L)),
        ]),
        caller_id=None,
      ),
    )
    match r_anon.outcome {
      @engine.DispatchOutcome::Projected(entity="c31_live_item", rows~) =>
        assert_eq(rows.length(), 0)
      _ => fail("expected empty Projected outcome for anonymous IsLive")
    }

    // PolicyMode::OnlyBy(col="token") returns the matching row
    let r_ob = eng.dispatch(
      "create_ob",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("ob1")),
          ("token", @driver.SqlValue::Text("tok_secret_1")),
          ("val", @driver.SqlValue::Int(77L)),
        ]),
      ),
    )
    match r_ob.outcome {
      @engine.DispatchOutcome::Projected(entity="c31_ob_item", rows~) => {
        assert_eq(rows.length(), 1)
        assert_eq(s23_row_val(rows[0], "val"), @driver.SqlValue::Int(77L))
      }
      _ => fail("expected Projected outcome for OnlyBy")
    }
  })
}

///|
async test "def_c31_04: multi-hop LEFT JOIN 3VL IsNull(JoinCol(col != id)) & IfElse witness protection (consistent with NOT(IsNotNull), preserving JoinCol(id) IS NULL), and Nearest limit_override <= 0 raises InvalidParam" {
  @driver.with_isolated_pg_db("def_c31_04_3vl_and_limit", async fn(pg) {
    let (auth_reg, ent_reg, r_tier) = @ontology.define_entity(
      C31Reg::Witness,
      "c31_reg",
      fn(m) { m.registered_string("tier", nullable=true) },
    )
    let (auth_cust, ent_cust, _c_reg) = @ontology.define_entity(
      C31Cust::Witness,
      "c31_cust",
      fn(m) { m.registered_ref(ent_reg, "reg_id", nullable=true) },
    )
    let (auth_ord, _, (o_cust, _o_emb)) = @ontology.define_entity(
      C31Ord::Witness,
      "c31_ord",
      fn(m) {
        let cust = m.registered_ref(ent_cust, "cust_id", nullable=true)
        let emb = m.registered_vector("emb", dims=8, nullable=false)
        (cust, emb)
      },
    )
    let _ = r_tier

    let joins = [
      @ontology.QueryJoinHop::new(
        join_alias="c",
        from_fk_col="cust_id",
        target_entity="c31_cust",
      ),
      @ontology.QueryJoinHop::new(
        join_alias="r",
        from_alias="c",
        from_fk_col="reg_id",
        target_entity="c31_reg",
      ),
    ]

    let q_isnull_attr = @ontology.QuerySpec::new(
      name="q_isnull_attr",
      entity="c31_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Unary(
            @ontology.UnaryOp::IsNull,
            @ontology.Expr::JoinCol(join_alias="r", col="tier"),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_cust)],
    )
    let q_not_isnotnull = @ontology.QuerySpec::new(
      name="q_not_isnotnull",
      entity="c31_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Unary(
            @ontology.UnaryOp::Not,
            @ontology.Expr::Unary(
              @ontology.UnaryOp::IsNotNull,
              @ontology.Expr::JoinCol(join_alias="r", col="tier"),
            ),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_cust)],
    )
    let q_isnull_id_explicit = @ontology.QuerySpec::new(
      name="q_isnull_id_explicit",
      entity="c31_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Unary(
            @ontology.UnaryOp::IsNull,
            @ontology.Expr::JoinCol(join_alias="r", col="id"),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_cust)],
    )
    let q_ifelse_join = @ontology.QuerySpec::new(
      name="q_ifelse_join",
      entity="c31_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::IfElse(
            cond=@ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::JoinCol(join_alias="r", col="tier"),
              @ontology.Expr::LitString("gold"),
            ),
            then_expr=@ontology.Expr::LitBool(false),
            else_expr=@ontology.Expr::LitBool(true),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_cust)],
    )
    let q_near = @ontology.QuerySpec::new(
      name="q_near_lim",
      entity="c31_ord",
      projections=[@ontology.project_field(o_cust)],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="emb",
          metric=@ontology.VectorMetric::Cosine,
          limit=5,
        ),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_def_c31_04",
        entities=[
          auth_reg.build_spec(),
          auth_cust.build_spec(),
          auth_ord.build_spec(),
        ],
        queries=[
          q_isnull_attr, q_not_isnotnull, q_isnull_id_explicit, q_ifelse_join, q_near,
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let vec0 = @driver.SqlValue::Text("[1,0,0,0,0,0,0,0]")
    eng.seed_rows(@kernel.Cap::mint(), "c31_reg", [
      [
        ("id", @driver.SqlValue::Text("r_null")),
        ("tier", @driver.SqlValue::Null),
      ],
      [
        ("id", @driver.SqlValue::Text("r_gold")),
        ("tier", @driver.SqlValue::Text("gold")),
      ],
      [
        ("id", @driver.SqlValue::Text("r_silver")),
        ("tier", @driver.SqlValue::Text("silver")),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "c31_cust", [
      [
        ("id", @driver.SqlValue::Text("c_null")),
        ("reg_id", @driver.SqlValue::Text("r_null")),
      ],
      [
        ("id", @driver.SqlValue::Text("c_gold")),
        ("reg_id", @driver.SqlValue::Text("r_gold")),
      ],
      [
        ("id", @driver.SqlValue::Text("c_silver")),
        ("reg_id", @driver.SqlValue::Text("r_silver")),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "c31_ord", [
      // o1: valid 2-hop path to r_null (r exists, r.tier IS NULL)
      [
        ("id", @driver.SqlValue::Text("o1")),
        ("cust_id", @driver.SqlValue::Text("c_null")),
        ("emb", vec0),
      ],
      // o2: missing 1st hop (cust_id IS NULL -> absent path!)
      [
        ("id", @driver.SqlValue::Text("o2")),
        ("cust_id", @driver.SqlValue::Null),
        ("emb", vec0),
      ],
      // o3: valid 2-hop path to r_gold
      [
        ("id", @driver.SqlValue::Text("o3")),
        ("cust_id", @driver.SqlValue::Text("c_gold")),
        ("emb", vec0),
      ],
      // o4: valid 2-hop path to r_silver
      [
        ("id", @driver.SqlValue::Text("o4")),
        ("cust_id", @driver.SqlValue::Text("c_silver")),
        ("emb", vec0),
      ],
    ])

    // 1. `r.tier IS NULL` MUST match ONLY o1 (present hop with NULL tier), identical to `NOT (r.tier IS NOT NULL)`!
    let res_isnull = eng.query("q_isnull_attr")
    let res_not_inn = eng.query("q_not_isnotnull")
    let ids_isnull : Array[String] = []
    for row in res_isnull.rows {
      ids_isnull.push(s23_row_text(row, "id").unwrap())
    }
    let ids_not_inn : Array[String] = []
    for row in res_not_inn.rows {
      ids_not_inn.push(s23_row_text(row, "id").unwrap())
    }
    assert_eq(ids_isnull, ["o1"])
    assert_eq(ids_isnull, ids_not_inn)

    // 2. Explicit `r.id IS NULL` STILL works for explicitly querying absent join hops (returns o2)!
    let res_id_null = eng.query("q_isnull_id_explicit")
    let ids_id_null : Array[String] = []
    for row in res_id_null.rows {
      ids_id_null.push(s23_row_text(row, "id").unwrap())
    }
    assert_eq(ids_id_null, ["o2"])

    // 3. `IfElse(r.tier = 'gold', false, true)` MUST NOT match absent hop o2! Matches o1 & o4 only!
    let res_ifelse = eng.query("q_ifelse_join")
    let ids_ifelse : Array[String] = []
    for row in res_ifelse.rows {
      ids_ifelse.push(s23_row_text(row, "id").unwrap())
    }
    assert_eq(ids_ifelse, ["o1", "o4"])

    // 4. Nearest `limit_override <= 0` MUST raise `EngineError::InvalidParam`!
    for bad_lim in [0, -3] {
      let lim_res : Result[@engine.QueryResult, @engine.EngineError] = Ok(
        eng.query(
          "q_near_lim",
          input=@engine.QueryInput::new(
            params=Map([("query_vec", vec0)]),
            limit_override=Some(bad_lim),
          ),
        ),
      ) catch {
        err => Err(err)
      }
      match lim_res {
        Err(@engine.EngineError::InvalidParam(name="limit", ..)) => ()
        _ =>
          fail(
            "expected InvalidParam(name=limit) for Nearest limit_override=\{bad_lim}",
          )
      }
    }
  })
}
