///|
/// Hardening PG 18.7 end-to-end regression tests for `M-03 / S3.1` (`D-01..D-04`):
///   1. `hardening_d01_nearest_strict_mode_a_fallback`: proves `Nearest` with `rel_filters`,
///      mismatched global HNSW metric, or runtime `optional_filters` executes `ReadQueryNearestExact`
///      (Mode A) and returns exact top-k without HNSW flooding, while unfiltered public Mode B
///      retains `ReadQueryNearestHnsw`;
///   2. `hardening_d02_multihop_left_join_3vl_witnesses`: proves 2-hop nullable `LEFT JOIN`
///      predicates (`Coalesce`, `Min`, `Max`, `VisibleOr`, bare boolean `JoinCol`, `Not(Coalesce)`,
///      `IfElse(Coalesce)`, `Or(root, Coalesce)`, and `RelCountCmp.rhs=Coalesce`) NEVER misjudge
///      absent-hop rows as `TRUE`;
///   3. `hardening_d03_keyset_cursor_strict_validation`: proves 100% of adversarial malformed /
///      overflow / forged `anchor_only` / `Nearest` / `GroupBy` / wrong-column / type-mismatch
///      cursors return `EngineError::InvalidCursor` at `sql_count == 0` (zero silent `0`, zero
///      infinite pagination loop, zero PG `22P02` `DriverFailure` leakage) while valid multi-type
///      pagination works end-to-end;
///   4. `hardening_d04_external_process_dispatch_started_reset`: proves `NonIdempotent`
///      deterministic failure (`uncertain_remote_outcome=false`) and `AtomicIdempotent` expired-lease
///      reclamation returning to `Pending` reset `dispatch_started_at_ms = NULL` (preventing false
///      `AwaitingReconciliation` on a subsequent pre-dispatch lease expiry), while
///      `AwaitingReconciliation` and `DeadLetter` preserve `dispatch_started_at_ms` for audit.

///|
priv enum D01EngDoc {
  Witness
}

///|
priv enum D01EngTag {
  Witness
}

///|
priv enum D02EngReg {
  Witness
}

///|
priv enum D02EngCust {
  Witness
}

///|
priv enum D02EngOrd {
  Witness
}

///|
priv enum D02EngItem {
  Witness
}

///|
priv enum D03EngRow {
  Witness
}

///|
priv enum D04EngJob {
  Witness
}

///|
fn d01_row_id(row : ReadOnlyArray[(String, @driver.SqlValue)]) -> String {
  for p in row {
    if p.0 == "id" {
      match p.1 {
        @driver.SqlValue::Text(s) => return s
        _ => ()
      }
    }
  }
  ""
}

///|
fn d01_collect_ids(res : @engine.QueryResult) -> Array[String] {
  let out : Array[String] = []
  for r in res.rows {
    out.push(d01_row_id(r))
  }
  out
}

///|
async test "hardening_d01: Nearest rel_filters, mismatched global HNSW metric, and runtime optional_filters fall back to ReadQueryNearestExact on PG 18.7" {
  @driver.with_isolated_pg_db("hardening_d01_nearest", async fn(pg) {
    let (auth_doc, ent_doc, (d_title, d_cat, _d_emb)) = @ontology.define_entity(
      D01EngDoc::Witness,
      "d01_e_doc",
      fn(m) {
        let title = m.registered_string("title")
        let cat = m.registered_string("cat")
        let emb = m.registered_vector("emb", dims=4, nullable=true)
        (title, cat, emb)
      },
    )
    let (auth_tag, _ent_tag, (_t_doc, _t_lbl)) = @ontology.define_entity(
      D01EngTag::Witness,
      "d01_e_tag",
      fn(m) {
        let did = m.fact_ref(ent_doc, "doc_id")
        let lbl = m.registered_string("label")
        (did, lbl)
      },
    )
    let _ = d_cat

    let q_pub = @ontology.QuerySpec::new(
      name="q_pub_near",
      entity="d01_e_doc",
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
    let q_rel = @ontology.QuerySpec::new(
      name="q_rel_near",
      entity="d01_e_doc",
      rel_filters=[
        @ontology.QueryRelFilter::RelExists(
          target_entity="d01_e_tag",
          target_fk_col="doc_id",
          root_ref_col="id",
          predicate=Some(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="d01_e_tag", col="label"),
              @ontology.Expr::LitString("vip"),
            ),
          ),
        ),
      ],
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
    let q_l2_mismatch = @ontology.QuerySpec::new(
      name="q_l2_mismatch",
      entity="d01_e_doc",
      projections=[@ontology.project_field(d_title)],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="emb",
          metric=@ontology.VectorMetric::L2,
          limit=2,
          ann_k=2,
        ),
      ),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_d01_eng",
        entities=[
          auth_doc.build_spec(vector_indexes=[
            @ontology.VectorIndexDecl::new(
              name="idx_d01_e_doc_cos",
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
            ),
          ]),
          auth_tag.build_spec(),
        ],
        queries=[q_pub, q_rel, q_l2_mismatch],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    // Seed 5 rows: d1..d3 are closer to [1,0,0,0] in cat="noise" (non-vip),
    // d4..d5 are slightly further in cat="target" (vip), d6 has NULL emb in cat="target".
    eng.seed_rows(@kernel.Cap::mint(), "d01_e_doc", [
      [
        ("id", @driver.SqlValue::Text("d1")),
        ("title", @driver.SqlValue::Text("N1")),
        ("cat", @driver.SqlValue::Text("noise")),
        ("emb", @driver.SqlValue::Text("[1,0,0,0]")),
      ],
      [
        ("id", @driver.SqlValue::Text("d2")),
        ("title", @driver.SqlValue::Text("N2")),
        ("cat", @driver.SqlValue::Text("noise")),
        ("emb", @driver.SqlValue::Text("[0.99,0.1,0,0]")),
      ],
      [
        ("id", @driver.SqlValue::Text("d3")),
        ("title", @driver.SqlValue::Text("N3")),
        ("cat", @driver.SqlValue::Text("noise")),
        ("emb", @driver.SqlValue::Text("[0.98,0.2,0,0]")),
      ],
      [
        ("id", @driver.SqlValue::Text("d4")),
        ("title", @driver.SqlValue::Text("T1")),
        ("cat", @driver.SqlValue::Text("target")),
        ("emb", @driver.SqlValue::Text("[0.7,0.7,0,0]")),
      ],
      [
        ("id", @driver.SqlValue::Text("d5")),
        ("title", @driver.SqlValue::Text("T2")),
        ("cat", @driver.SqlValue::Text("target")),
        ("emb", @driver.SqlValue::Text("[0.5,0.86,0,0]")),
      ],
      [
        ("id", @driver.SqlValue::Text("d6")),
        ("title", @driver.SqlValue::Text("T_NULL")),
        ("cat", @driver.SqlValue::Text("target")),
        ("emb", @driver.SqlValue::Null),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "d01_e_tag", [
      [
        ("id", @driver.SqlValue::Text("t4")),
        ("doc_id", @driver.SqlValue::Text("d4")),
        ("label", @driver.SqlValue::Text("vip")),
      ],
      [
        ("id", @driver.SqlValue::Text("t5")),
        ("doc_id", @driver.SqlValue::Text("d5")),
        ("label", @driver.SqlValue::Text("vip")),
      ],
      [
        ("id", @driver.SqlValue::Text("t6")),
        ("doc_id", @driver.SqlValue::Text("d6")),
        ("label", @driver.SqlValue::Text("vip")),
      ],
    ])

    let qvec = @driver.SqlValue::Text("[1,0,0,0]")

    // 1. Unfiltered public Mode B -> ReadQueryNearestHnsw
    let r_pub = eng.query(
      "q_pub_near",
      input=@engine.QueryInput::new(params=Map([("query_vec", qvec)])),
    )
    assert_eq(r_pub.op_tag, @sql_compiler.PlanOpTag::ReadQueryNearestHnswTag)
    assert_eq(d01_collect_ids(r_pub), ["d1", "d2"])

    // 2. Runtime optional_filters on Mode B query -> MUST downgrade to ReadQueryNearestExact (Mode A),
    //    excluding NULL vector d6 and returning exact ["d4", "d5"]!
    let r_opt = eng.query(
      "q_pub_near",
      input=@engine.QueryInput::new(
        params=Map([("query_vec", qvec)]),
        optional_filters=Map([("cat", @driver.SqlValue::Text("target"))]),
      ),
    )
    assert_eq(r_opt.op_tag, @sql_compiler.PlanOpTag::ReadQueryNearestExactTag)
    assert_true(r_opt.compiled_sql.contains("t.\"emb\" IS NOT NULL"))
    assert_eq(d01_collect_ids(r_opt), ["d4", "d5"])

    // 3. RelExists query -> ReadQueryNearestExact (Mode A), exact ["d4", "d5"] (excludes NULL d6)
    let r_rel = eng.query(
      "q_rel_near",
      input=@engine.QueryInput::new(params=Map([("query_vec", qvec)])),
    )
    assert_eq(r_rel.op_tag, @sql_compiler.PlanOpTag::ReadQueryNearestExactTag)
    assert_eq(d01_collect_ids(r_rel), ["d4", "d5"])

    // 4. Mismatched global HNSW metric (Cosine index declared, L2 queried) -> ReadQueryNearestExact (Mode A)
    let r_l2 = eng.query(
      "q_l2_mismatch",
      input=@engine.QueryInput::new(params=Map([("query_vec", qvec)])),
    )
    assert_eq(r_l2.op_tag, @sql_compiler.PlanOpTag::ReadQueryNearestExactTag)
    assert_eq(d01_collect_ids(r_l2), ["d1", "d2"])
  })
}

///|
async test "hardening_d02: multi-hop nullable LEFT JOIN Coalesce/Min/Max/VisibleOr/bare JoinCol/Not/IfElse/RelCountCmp 3VL witness protection on PG 18.7" {
  @driver.with_isolated_pg_db("hardening_d02_3vl", async fn(pg) {
    let (auth_reg, ent_reg, (_r_flag, _r_pflag, _r_lim, _r_owner, _r_pub)) = @ontology.define_entity(
      D02EngReg::Witness,
      "d02_e_reg",
      fn(m) {
        let flag = m.registered_bool("flag", nullable=true)
        let pflag = m.registered_bool("priv_flag", nullable=true)
        let lim = m.registered_int("lim", nullable=true)
        let owner = m.registered_string("owner_id", nullable=true)
        let is_pub = m.registered_bool("is_pub", nullable=false)
        (flag, pflag, lim, owner, is_pub)
      },
    )
    let (auth_cust, ent_cust, _c_reg) = @ontology.define_entity(
      D02EngCust::Witness,
      "d02_e_cust",
      fn(m) { m.registered_ref(ent_reg, "reg_id", nullable=true) },
    )
    let (auth_ord, ent_ord, (o_cust, _o_tag)) = @ontology.define_entity(
      D02EngOrd::Witness,
      "d02_e_ord",
      fn(m) {
        let cust = m.registered_ref(ent_cust, "cust_id", nullable=true)
        let tag = m.registered_string("tag", nullable=false)
        (cust, tag)
      },
    )
    let (auth_item, _ent_item, _i_ord) = @ontology.define_entity(
      D02EngItem::Witness,
      "d02_e_item",
      fn(m) { m.fact_ref(ent_ord, "ord_id") },
    )

    let joins = [
      @ontology.QueryJoinHop::new(
        join_alias="c",
        from_fk_col="cust_id",
        target_entity="d02_e_cust",
      ),
      @ontology.QueryJoinHop::new(
        join_alias="r",
        from_alias="c",
        from_fk_col="reg_id",
        target_entity="d02_e_reg",
      ),
    ]

    let q_coalesce = @ontology.QuerySpec::new(
      name="q_coalesce",
      entity="d02_e_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Coalesce,
            @ontology.Expr::JoinCol(join_alias="r", col="flag"),
            @ontology.Expr::LitBool(true),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_cust)],
    )
    let q_or_root_coalesce = @ontology.QuerySpec::new(
      name="q_or_root_coalesce",
      entity="d02_e_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Or,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="d02_e_ord", col="tag"),
              @ontology.Expr::LitString("always"),
            ),
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Coalesce,
              @ontology.Expr::JoinCol(join_alias="r", col="flag"),
              @ontology.Expr::LitBool(true),
            ),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_cust)],
    )
    let q_min = @ontology.QuerySpec::new(
      name="q_min",
      entity="d02_e_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Min,
            @ontology.Expr::JoinCol(join_alias="r", col="flag"),
            @ontology.Expr::LitBool(true),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_cust)],
    )
    let q_max = @ontology.QuerySpec::new(
      name="q_max",
      entity="d02_e_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Max,
            @ontology.Expr::JoinCol(join_alias="r", col="flag"),
            @ontology.Expr::LitBool(true),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_cust)],
    )
    let q_vo = @ontology.QuerySpec::new(
      name="q_vo",
      entity="d02_e_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::VisibleOr(
            col_expr=@ontology.Expr::JoinCol(join_alias="r", col="priv_flag"),
            fallback=@ontology.Expr::LitBool(true),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_cust)],
    )
    let q_bare = @ontology.QuerySpec::new(
      name="q_bare",
      entity="d02_e_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::JoinCol(join_alias="r", col="flag"),
        ),
      ),
      projections=[@ontology.project_field(o_cust)],
    )
    let q_not_coalesce = @ontology.QuerySpec::new(
      name="q_not_coalesce",
      entity="d02_e_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::Unary(
            @ontology.UnaryOp::Not,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Coalesce,
              @ontology.Expr::JoinCol(join_alias="r", col="flag"),
              @ontology.Expr::LitBool(false),
            ),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_cust)],
    )
    let q_ifelse_coalesce = @ontology.QuerySpec::new(
      name="q_ifelse_coalesce",
      entity="d02_e_ord",
      joins~,
      filter=Some(
        @ontology.query_where(
          @ontology.Expr::IfElse(
            cond=@ontology.Expr::Binary(
              @ontology.BinaryOp::Coalesce,
              @ontology.Expr::JoinCol(join_alias="r", col="flag"),
              @ontology.Expr::LitBool(false),
            ),
            then_expr=@ontology.Expr::LitBool(false),
            else_expr=@ontology.Expr::LitBool(true),
          ),
        ),
      ),
      projections=[@ontology.project_field(o_cust)],
    )
    let q_rel_rhs = @ontology.QuerySpec::new(
      name="q_rel_rhs",
      entity="d02_e_ord",
      joins~,
      rel_filters=[
        @ontology.QueryRelFilter::RelCountCmp(
          target_entity="d02_e_item",
          target_fk_col="ord_id",
          root_ref_col="id",
          predicate=None,
          op=@ontology.BinaryOp::Eq,
          rhs=@ontology.Expr::Binary(
            @ontology.BinaryOp::Coalesce,
            @ontology.Expr::JoinCol(join_alias="r", col="lim"),
            @ontology.Expr::LitInt(0L),
          ),
        ),
      ],
      projections=[@ontology.project_field(o_cust)],
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_d02_eng",
        entities=[
          auth_reg.build_spec(),
          auth_cust.build_spec(),
          auth_ord.build_spec(),
          auth_item.build_spec(),
        ],
        policies=[
          // Public can see reg rows (is_pub = true) & `flag`, while only owner_id == caller_id sees `priv_flag` (non-owner falls back in VisibleOr)
          @ontology.PolicySpec::new(
            name="reg_pub",
            entity="d02_e_reg",
            shows_cols=["id", "flag", "lim", "owner_id", "is_pub"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="d02_e_reg", col="is_pub"),
                @ontology.Expr::LitBool(true),
              ),
            ),
          ),
          @ontology.PolicySpec::new(
            name="reg_owner",
            entity="d02_e_reg",
            shows_cols=["id", "flag", "priv_flag", "lim", "owner_id", "is_pub"],
            predicate=@ontology.PolicyExpr::Predicate(
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(entity="d02_e_reg", col="owner_id"),
                @ontology.Expr::CallerId,
              ),
            ),
          ),
        ],
        queries=[
          q_coalesce, q_or_root_coalesce, q_min, q_max, q_vo, q_bare, q_not_coalesce,
          q_ifelse_coalesce, q_rel_rhs,
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    eng.seed_rows(@kernel.Cap::mint(), "d02_e_reg", [
      [
        ("id", @driver.SqlValue::Text("r_null")),
        ("flag", @driver.SqlValue::Null),
        ("priv_flag", @driver.SqlValue::Null),
        ("lim", @driver.SqlValue::Null),
        ("owner_id", @driver.SqlValue::Text("alice")),
        ("is_pub", @driver.SqlValue::Bool(true)),
      ],
      [
        ("id", @driver.SqlValue::Text("r_false")),
        ("flag", @driver.SqlValue::Bool(false)),
        ("priv_flag", @driver.SqlValue::Bool(false)),
        ("lim", @driver.SqlValue::Int(1L)),
        ("owner_id", @driver.SqlValue::Text("alice")),
        ("is_pub", @driver.SqlValue::Bool(true)),
      ],
      [
        ("id", @driver.SqlValue::Text("r_true")),
        ("flag", @driver.SqlValue::Bool(true)),
        ("priv_flag", @driver.SqlValue::Bool(true)),
        ("lim", @driver.SqlValue::Int(0L)),
        ("owner_id", @driver.SqlValue::Text("bob")),
        ("is_pub", @driver.SqlValue::Bool(true)),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "d02_e_cust", [
      [
        ("id", @driver.SqlValue::Text("c_no_reg")),
        ("reg_id", @driver.SqlValue::Null),
      ],
      [
        ("id", @driver.SqlValue::Text("c_r_null")),
        ("reg_id", @driver.SqlValue::Text("r_null")),
      ],
      [
        ("id", @driver.SqlValue::Text("c_r_false")),
        ("reg_id", @driver.SqlValue::Text("r_false")),
      ],
      [
        ("id", @driver.SqlValue::Text("c_r_true")),
        ("reg_id", @driver.SqlValue::Text("r_true")),
      ],
    ])
    eng.seed_rows(@kernel.Cap::mint(), "d02_e_ord", [
      [
        ("id", @driver.SqlValue::Text("o1_no_cust")),
        ("cust_id", @driver.SqlValue::Null),
        ("tag", @driver.SqlValue::Text("norm")),
      ],
      [
        ("id", @driver.SqlValue::Text("o2_no_reg")),
        ("cust_id", @driver.SqlValue::Text("c_no_reg")),
        ("tag", @driver.SqlValue::Text("norm")),
      ],
      [
        ("id", @driver.SqlValue::Text("o3_always_no_cust")),
        ("cust_id", @driver.SqlValue::Null),
        ("tag", @driver.SqlValue::Text("always")),
      ],
      [
        ("id", @driver.SqlValue::Text("o4_r_null")),
        ("cust_id", @driver.SqlValue::Text("c_r_null")),
        ("tag", @driver.SqlValue::Text("norm")),
      ],
      [
        ("id", @driver.SqlValue::Text("o5_r_false")),
        ("cust_id", @driver.SqlValue::Text("c_r_false")),
        ("tag", @driver.SqlValue::Text("norm")),
      ],
      [
        ("id", @driver.SqlValue::Text("o6_r_true")),
        ("cust_id", @driver.SqlValue::Text("c_r_true")),
        ("tag", @driver.SqlValue::Text("norm")),
      ],
    ])
    // Note: no items seeded, so COUNT(*) == 0 for every order.

    let inp_alice = @engine.QueryInput::new(caller_id=Some("alice"))

    // 1. Coalesce(r.flag, true): MUST exclude absent-hop rows o1/o2/o3, include only present-hop o4 (NULL->true) & o6 (true)
    assert_eq(d01_collect_ids(eng.query("q_coalesce", input=inp_alice)), [
      "o4_r_null", "o6_r_true",
    ])
    // 2. Or(t.tag = 'always', Coalesce(r.flag, true)): root branch matches o3 even with NULL cust, while absent-hop o1/o2 stay excluded
    assert_eq(
      d01_collect_ids(eng.query("q_or_root_coalesce", input=inp_alice)),
      ["o3_always_no_cust", "o4_r_null", "o6_r_true"],
    )
    // 3. Min(r.flag, true) -> PG LEAST(NULL, TRUE) = TRUE! Witness MUST exclude absent-hop o1/o2/o3, leaving o4 (NULL->TRUE) & o6 (TRUE)
    assert_eq(d01_collect_ids(eng.query("q_min", input=inp_alice)), [
      "o4_r_null", "o6_r_true",
    ])
    // 4. Max(r.flag, true) -> PG GREATEST(NULL, TRUE) = TRUE! Witness MUST exclude absent-hop o1/o2/o3, leaving present-hop o4/o5/o6
    assert_eq(d01_collect_ids(eng.query("q_max", input=inp_alice)), [
      "o4_r_null", "o5_r_false", "o6_r_true",
    ])
    // 5. VisibleOr(r.flag, true) as caller "alice":
    //    - o1/o2/o3: absent hop -> MUST be excluded!
    //    - o4 (alice owns r_null, flag=NULL) -> NULL (excluded)
    //    - o5 (alice owns r_false, flag=false) -> FALSE (excluded)
    //    - o6 (bob owns r_true -> alice unauthorized for flag -> fallback TRUE, and r EXISTS!) -> INCLUDED
    assert_eq(d01_collect_ids(eng.query("q_vo", input=inp_alice)), ["o6_r_true"])
    // 6. Bare boolean JoinCol(r.flag) -> only o6_r_true
    assert_eq(d01_collect_ids(eng.query("q_bare", input=inp_alice)), [
      "o6_r_true",
    ])
    // 7. Not(Coalesce(r.flag, false)) -> witness excludes absent-hop o1/o2/o3; only o4 (false->NOT false=true) & o5 (false->true)
    assert_eq(d01_collect_ids(eng.query("q_not_coalesce", input=inp_alice)), [
      "o4_r_null", "o5_r_false",
    ])
    // 8. IfElse(Coalesce(r.flag, false), false, true) -> witness excludes absent-hop o1/o2/o3; only o4 & o5
    assert_eq(
      d01_collect_ids(eng.query("q_ifelse_coalesce", input=inp_alice)),
      ["o4_r_null", "o5_r_false"],
    )
    // 9. RelCountCmp(COUNT(*) = Coalesce(r.lim, 0)): all orders have 0 items;
    //    absent-hop o1/o2/o3 MUST NOT match COALESCE(NULL, 0)=0; only present-hop o4 (lim=NULL->0) & o6 (lim=0) match!
    assert_eq(d01_collect_ids(eng.query("q_rel_rhs", input=inp_alice)), [
      "o4_r_null", "o6_r_true",
    ])
  })
}

///|
async test "hardening_d03: KeysetCursor strict token decode & query-plan/type/mode validation returns InvalidCursor at sql_count == 0" {
  // --- Part A: Strict token decoding (pure, zero DB) ---
  let bad_tokens : Array[String] = [
    // Non-numeric / trailing garbage / whitespace / sign-only / plus-sign integers
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"score\",\"val\":{\"t\":\"int\",\"v\":\"abc\"}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"score\",\"val\":{\"t\":\"int\",\"v\":\"\"}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"score\",\"val\":{\"t\":\"int\",\"v\":\"-\"}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"score\",\"val\":{\"t\":\"int\",\"v\":\"123abc\"}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"score\",\"val\":{\"t\":\"int\",\"v\":\" 42\"}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"score\",\"val\":{\"t\":\"int\",\"v\":\"+42\"}}]}",
    // Signed 64-bit integer overflow & underflow
     "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"score\",\"val\":{\"t\":\"int\",\"v\":\"9223372036854775808\"}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"score\",\"val\":{\"t\":\"int\",\"v\":\"-9223372036854775809\"}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"score\",\"val\":{\"t\":\"int\",\"v\":\"999999999999999999999999\"}}]}",
    // Malformed decimal unscaled or scale (non-digits, fractional, negative, huge)
     "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"price\",\"val\":{\"t\":\"dec\",\"u\":\"12abc\",\"s\":2}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"price\",\"val\":{\"t\":\"dec\",\"u\":\"\",\"s\":2}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"price\",\"val\":{\"t\":\"dec\",\"u\":\"-\",\"s\":2}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"price\",\"val\":{\"t\":\"dec\",\"u\":\"12.34\",\"s\":2}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"price\",\"val\":{\"t\":\"dec\",\"u\":\"1234\",\"s\":-1}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"price\",\"val\":{\"t\":\"dec\",\"u\":\"1234\",\"s\":1.5}}]}",
    "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"price\",\"val\":{\"t\":\"dec\",\"u\":\"1234\",\"s\":100000}}]}",
  ]
  for tok in bad_tokens {
    let r : Result[@engine.KeysetCursor, @engine.EngineError] = Ok(
      @engine.KeysetCursor::decode_token(tok),
    ) catch {
      err => Err(err)
    }
    match r {
      Err(@engine.EngineError::InvalidCursor(..)) => ()
      Ok(_) => fail("expected InvalidCursor for malformed token \{tok}, got Ok")
      Err(@engine.EngineError::DriverFailure(message~)) =>
        fail(
          "expected InvalidCursor for malformed token \{tok}, got DriverFailure: \{message}",
        )
      Err(_) =>
        fail(
          "expected InvalidCursor for malformed token \{tok}, got unexpected error",
        )
    }
  }

  // Valid Int64 boundary tokens (MAX & MIN) and valid Decimal token MUST succeed
  let tok_max = "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"score\",\"val\":{\"t\":\"int\",\"v\":\"9223372036854775807\"}}]}"
  let dec_max = @engine.KeysetCursor::decode_token(tok_max)
  assert_eq(dec_max.values[0].1, @driver.SqlValue::Int(9223372036854775807L))
  let tok_min = "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"score\",\"val\":{\"t\":\"int\",\"v\":\"-9223372036854775808\"}}]}"
  let dec_min = @engine.KeysetCursor::decode_token(tok_min)
  assert_eq(dec_min.values[0].1, @driver.SqlValue::Int(-9223372036854775808L))
  let tok_dec = "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"price\",\"val\":{\"t\":\"dec\",\"u\":\"-12345\",\"s\":2}}]}"
  let dec_d = @engine.KeysetCursor::decode_token(tok_dec)
  assert_eq(
    dec_d.values[0].1,
    @driver.SqlValue::decimal_from_unscaled(
      @bigint.BigInt::from_int(-12345),
      scale=2,
    ),
  )

  // --- Part B: Query-level strict cursor validation on PG 18.7 ---
  @driver.with_isolated_pg_db("hardening_d03_cursor", async fn(pg) {
    let (
      auth_row,
      _,
      (r_score, r_price, r_label, r_flag, r_ts, r_email, r_meta, _r_emb),
    ) = @ontology.define_entity(D03EngRow::Witness, "d03_e_row", fn(m) {
      let score = m.registered_int("score", nullable=false)
      let price = m.registered_decimal(
        "price",
        precision=10,
        scale=2,
        nullable=true,
      )
      let label = m.registered_string("label", nullable=false)
      let flag = m.registered_bool("flag", nullable=false)
      let ts = m.registered_timestamp("ts", nullable=false)
      let email = m.registered_personal_string(
        "email",
        subject_entity="d03_e_row",
        subject_path=["id"],
        nullable=true,
      )
      let meta = m.registered_json("meta", nullable=true)
      let emb = m.registered_vector("emb", dims=4, nullable=false)
      (score, price, label, flag, ts, email, meta, emb)
    })
    let _ = (r_price, r_label, r_flag, r_ts, r_email, r_meta)

    let q_ord = @ontology.QuerySpec::new(
      name="q_ord",
      entity="d03_e_row",
      projections=[@ontology.project_field(r_score)],
      order_by=[
        ("score", @ontology.SortDir::DescNullsLast),
        ("price", @ontology.SortDir::AscNullsFirst),
        ("label", @ontology.SortDir::AscNullsFirst),
        ("flag", @ontology.SortDir::AscNullsFirst),
        ("ts", @ontology.SortDir::AscNullsFirst),
      ],
      limit=Some(2),
    )
    let q_pii = @ontology.QuerySpec::new(
      name="q_pii",
      entity="d03_e_row",
      projections=[@ontology.project_field(r_score)],
      order_by=[("email", @ontology.SortDir::AscNullsFirst)],
      limit=Some(2),
    )
    let q_near = @ontology.QuerySpec::new(
      name="q_near",
      entity="d03_e_row",
      projections=[@ontology.project_field(r_score)],
      nearest=Some(
        @ontology.NearestSpec::new(
          vector_col="emb",
          metric=@ontology.VectorMetric::Cosine,
          limit=2,
          ann_k=4,
        ),
      ),
    )
    let q_grp = @ontology.QuerySpec::new(
      name="q_grp",
      entity="d03_e_row",
      group_by=["label"],
      aggregates=[
        @ontology.QueryAggCol::new(
          output_name="cnt",
          op=@ontology.QueryAggOp::CountAll,
        ),
      ],
    )
    let q_json_ord = @ontology.QuerySpec::new(
      name="q_json_ord",
      entity="d03_e_row",
      projections=[@ontology.project_field(r_score)],
      order_by=[("meta", @ontology.SortDir::AscNullsFirst)],
      limit=Some(2),
    )

    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_d03_eng",
        entities=[auth_row.build_spec()],
        queries=[q_ord, q_pii, q_near, q_grp, q_json_ord],
      ),
    ])

    let cnt = @driver.CountingDriver::new(pg)
    let eng = @engine.Engine::open(cnt, plan)
    let d100 = @driver.SqlValue::decimal_from_unscaled(
      @bigint.BigInt::from_int(10000),
      scale=2,
    )
    let d200 = @driver.SqlValue::decimal_from_unscaled(
      @bigint.BigInt::from_int(20000),
      scale=2,
    )
    eng.seed_rows(@kernel.Cap::mint(), "d03_e_row", [
      [
        ("id", @driver.SqlValue::Text("r1")),
        ("score", @driver.SqlValue::Int(100L)),
        ("price", d100),
        ("label", @driver.SqlValue::Text("a")),
        ("flag", @driver.SqlValue::Bool(false)),
        ("ts", @driver.SqlValue::Int(1000L)),
        ("email", @driver.SqlValue::Text("a@x")),
        ("meta", @driver.SqlValue::Text("{\"k\":1}")),
        ("emb", @driver.SqlValue::Text("[1,0,0,0]")),
      ],
      [
        ("id", @driver.SqlValue::Text("r2")),
        ("score", @driver.SqlValue::Int(100L)),
        ("price", d200),
        ("label", @driver.SqlValue::Text("b")),
        ("flag", @driver.SqlValue::Bool(true)),
        ("ts", @driver.SqlValue::Int(2000L)),
        ("email", @driver.SqlValue::Text("b@x")),
        ("meta", @driver.SqlValue::Text("{\"k\":2}")),
        ("emb", @driver.SqlValue::Text("[0,1,0,0]")),
      ],
      [
        ("id", @driver.SqlValue::Text("r3")),
        ("score", @driver.SqlValue::Int(50L)),
        ("price", @driver.SqlValue::Null),
        ("label", @driver.SqlValue::Text("c")),
        ("flag", @driver.SqlValue::Bool(false)),
        ("ts", @driver.SqlValue::Int(3000L)),
        ("email", @driver.SqlValue::Text("c@x")),
        ("meta", @driver.SqlValue::Null),
        ("emb", @driver.SqlValue::Text("[0,0,1,0]")),
      ],
    ])

    async fn expect_invalid_cursor(
      qname : String,
      inp : @engine.QueryInput,
      label : String,
    ) -> Unit {
      cnt.reset()
      let res : Result[@engine.QueryResult, @engine.EngineError] = Ok(
        eng.query(qname, input=inp),
      ) catch {
        err => Err(err)
      }
      match res {
        Err(@engine.EngineError::InvalidCursor(..)) => ()
        Ok(_) => fail("D-03 [\{label}]: expected InvalidCursor, got Ok")
        Err(@engine.EngineError::DriverFailure(message~)) =>
          fail(
            "D-03 [\{label}]: expected InvalidCursor, got DriverFailure: \{message}",
          )
        Err(_) =>
          fail("D-03 [\{label}]: expected InvalidCursor, got unexpected error")
      }
      assert_eq(cnt.sql_count(), 0)
    }

    // 1. Forged `anchor_only: true` on non-Personal query `q_ord`
    expect_invalid_cursor(
      "q_ord",
      @engine.QueryInput::new(
        cursor=Some({
          values: ReadOnlyArray::from_array([]),
          anchor_id: "r1",
          anchor_only: true,
        }),
      ),
      "forged_anchor_only_on_normal_query",
    )

    // 2. Forged `anchor_only: false` on Personal query `q_pii`
    expect_invalid_cursor(
      "q_pii",
      @engine.QueryInput::new(
        cursor=Some({
          values: ReadOnlyArray::from_array([
            ("email", @driver.SqlValue::Text("a@x")),
          ]),
          anchor_id: "r1",
          anchor_only: false,
        }),
      ),
      "forged_non_anchor_only_on_pii_query",
    )

    // 3. Forged `anchor_only: false` when `optional_order_by` selects Personal col `email`
    expect_invalid_cursor(
      "q_ord",
      @engine.QueryInput::new(
        optional_order_by=[("email", @ontology.SortDir::AscNullsFirst)],
        cursor=Some({
          values: ReadOnlyArray::from_array([
            ("email", @driver.SqlValue::Text("a@x")),
          ]),
          anchor_id: "r1",
          anchor_only: false,
        }),
      ),
      "forged_non_anchor_only_on_pii_override",
    )

    // 4. Invalid `values` shapes on `anchor_only: true` query `q_pii`
    expect_invalid_cursor(
      "q_pii",
      @engine.QueryInput::new(
        cursor=Some({
          values: ReadOnlyArray::from_array([
            ("wrong", @driver.SqlValue::Bool(false)),
          ]),
          anchor_id: "r1",
          anchor_only: true,
        }),
      ),
      "bad_col_in_anchor_only",
    )
    expect_invalid_cursor(
      "q_pii",
      @engine.QueryInput::new(
        cursor=Some({
          values: ReadOnlyArray::from_array([
            ("_erased", @driver.SqlValue::Text("false")),
          ]),
          anchor_id: "r1",
          anchor_only: true,
        }),
      ),
      "non_bool_erased_in_anchor_only",
    )

    // 5. Cursor on `Nearest` query -> InvalidCursor at sql_count == 0
    expect_invalid_cursor(
      "q_near",
      @engine.QueryInput::new(
        params=Map([("query_vec", @driver.SqlValue::Text("[1,0,0,0]"))]),
        cursor=Some({
          values: ReadOnlyArray::from_array([]),
          anchor_id: "r1",
          anchor_only: false,
        }),
      ),
      "cursor_on_nearest",
    )

    // 6. Cursor on `GroupBy` query -> InvalidCursor at sql_count == 0
    expect_invalid_cursor(
      "q_grp",
      @engine.QueryInput::new(
        cursor=Some({
          values: ReadOnlyArray::from_array([]),
          anchor_id: "r1",
          anchor_only: false,
        }),
      ),
      "cursor_on_groupby",
    )

    // 7. Swapped / wrong column name in `q_ord`
    expect_invalid_cursor(
      "q_ord",
      @engine.QueryInput::new(
        cursor=Some({
          values: ReadOnlyArray::from_array([
            ("price", d100),
            ("score", @driver.SqlValue::Int(100L)),
            ("label", @driver.SqlValue::Text("a")),
            ("flag", @driver.SqlValue::Bool(false)),
            ("ts", @driver.SqlValue::Int(1000L)),
          ]),
          anchor_id: "r1",
          anchor_only: false,
        }),
      ),
      "swapped_col_order",
    )

    // 8. Type mismatches across every column type (must NEVER leak PG 22P02 DriverFailure!)
    // Text in Int64 slot
    expect_invalid_cursor(
      "q_ord",
      @engine.QueryInput::new(
        cursor=Some({
          values: ReadOnlyArray::from_array([
            ("score", @driver.SqlValue::Text("not_an_int")),
            ("price", d100),
            ("label", @driver.SqlValue::Text("a")),
            ("flag", @driver.SqlValue::Bool(false)),
            ("ts", @driver.SqlValue::Int(1000L)),
          ]),
          anchor_id: "r1",
          anchor_only: false,
        }),
      ),
      "text_in_int_slot",
    )
    // Text in Decimal slot
    expect_invalid_cursor(
      "q_ord",
      @engine.QueryInput::new(
        cursor=Some({
          values: ReadOnlyArray::from_array([
            ("score", @driver.SqlValue::Int(100L)),
            ("price", @driver.SqlValue::Text("not_a_dec")),
            ("label", @driver.SqlValue::Text("a")),
            ("flag", @driver.SqlValue::Bool(false)),
            ("ts", @driver.SqlValue::Int(1000L)),
          ]),
          anchor_id: "r1",
          anchor_only: false,
        }),
      ),
      "text_in_decimal_slot",
    )
    // Int in Text slot
    expect_invalid_cursor(
      "q_ord",
      @engine.QueryInput::new(
        cursor=Some({
          values: ReadOnlyArray::from_array([
            ("score", @driver.SqlValue::Int(100L)),
            ("price", d100),
            ("label", @driver.SqlValue::Int(42L)),
            ("flag", @driver.SqlValue::Bool(false)),
            ("ts", @driver.SqlValue::Int(1000L)),
          ]),
          anchor_id: "r1",
          anchor_only: false,
        }),
      ),
      "int_in_text_slot",
    )
    // Text in Bool slot
    expect_invalid_cursor(
      "q_ord",
      @engine.QueryInput::new(
        cursor=Some({
          values: ReadOnlyArray::from_array([
            ("score", @driver.SqlValue::Int(100L)),
            ("price", d100),
            ("label", @driver.SqlValue::Text("a")),
            ("flag", @driver.SqlValue::Text("not_a_bool")),
            ("ts", @driver.SqlValue::Int(1000L)),
          ]),
          anchor_id: "r1",
          anchor_only: false,
        }),
      ),
      "text_in_bool_slot",
    )
    // Text in TimestampMs slot
    expect_invalid_cursor(
      "q_ord",
      @engine.QueryInput::new(
        cursor=Some({
          values: ReadOnlyArray::from_array([
            ("score", @driver.SqlValue::Int(100L)),
            ("price", d100),
            ("label", @driver.SqlValue::Text("a")),
            ("flag", @driver.SqlValue::Bool(false)),
            ("ts", @driver.SqlValue::Text("not_a_ts")),
          ]),
          anchor_id: "r1",
          anchor_only: false,
        }),
      ),
      "text_in_ts_slot",
    )
    // Null in NOT NULL `score` slot
    expect_invalid_cursor(
      "q_ord",
      @engine.QueryInput::new(
        cursor=Some({
          values: ReadOnlyArray::from_array([
            ("score", @driver.SqlValue::Null),
            ("price", d100),
            ("label", @driver.SqlValue::Text("a")),
            ("flag", @driver.SqlValue::Bool(false)),
            ("ts", @driver.SqlValue::Int(1000L)),
          ]),
          anchor_id: "r1",
          anchor_only: false,
        }),
      ),
      "null_in_not_null_slot",
    )
    // Invalid JSON text in Json sort slot
    expect_invalid_cursor(
      "q_json_ord",
      @engine.QueryInput::new(
        cursor=Some({
          values: ReadOnlyArray::from_array([
            ("meta", @driver.SqlValue::Text("{invalid_json")),
          ]),
          anchor_id: "r1",
          anchor_only: false,
        }),
      ),
      "invalid_json_in_json_slot",
    )
    // NUL byte in anchor_id or text sort slot (must NOT leak PG 22021 DriverFailure!)
    expect_invalid_cursor(
      "q_ord",
      @engine.QueryInput::new(
        cursor=Some({
          values: ReadOnlyArray::from_array([
            ("score", @driver.SqlValue::Int(100L)),
            ("price", d100),
            ("label", @driver.SqlValue::Text("a")),
            ("flag", @driver.SqlValue::Bool(false)),
            ("ts", @driver.SqlValue::Int(1000L)),
          ]),
          anchor_id: "r1\u0000bad",
          anchor_only: false,
        }),
      ),
      "nul_byte_in_anchor_id",
    )
    expect_invalid_cursor(
      "q_ord",
      @engine.QueryInput::new(
        cursor=Some({
          values: ReadOnlyArray::from_array([
            ("score", @driver.SqlValue::Int(100L)),
            ("price", d100),
            ("label", @driver.SqlValue::Text("a\u0000bad")),
            ("flag", @driver.SqlValue::Bool(false)),
            ("ts", @driver.SqlValue::Int(1000L)),
          ]),
          anchor_id: "r1",
          anchor_only: false,
        }),
      ),
      "nul_byte_in_text_slot",
    )

    // 9. Positive full multi-page walk on `q_ord` + `q_pii` (encode -> decode -> query)
    let p1 = eng.query("q_ord")
    assert_eq(d01_collect_ids(p1), ["r1", "r2"])
    let c1 = @engine.KeysetCursor::decode_token(
      p1.next_cursor.unwrap().encode_token(),
    )
    let p2 = eng.query("q_ord", input=@engine.QueryInput::new(cursor=Some(c1)))
    assert_eq(d01_collect_ids(p2), ["r3"])
    assert_eq(p2.next_cursor, None)

    let pp1 = eng.query("q_pii")
    assert_eq(d01_collect_ids(pp1), ["r1", "r2"])
    let pc1 = @engine.KeysetCursor::decode_token(
      pp1.next_cursor.unwrap().encode_token(),
    )
    assert_true(pc1.anchor_only)
    let pp2 = eng.query(
      "q_pii",
      input=@engine.QueryInput::new(cursor=Some(pc1)),
    )
    assert_eq(d01_collect_ids(pp2), ["r3"])
  })
}

///|
async test "hardening_d03_def_c11_01: KeysetCursor PG boundary validation for Json escaped NUL, Vector float4 range, and Decimal digit/scale bounds" {
  // Build a 132,000-digit decimal string (exceeds PG numeric 131,072-digit limit -> PG 22003)
  let huge_buf = StringBuilder()
  for _i = 0; _i < 132000; _i = _i + 1 {
    huge_buf.write_char('9')
  }
  let huge_dec_str = huge_buf.to_string()
  let over_1000_buf = StringBuilder()
  for _i = 0; _i < 1001; _i = _i + 1 {
    over_1000_buf.write_char('9')
  }
  let over_1000_dec_str = over_1000_buf.to_string()

  let failures : Array[String] = []
  // 1. decode_token MUST reject overlong Decimal unscaled strings (both 132,000 and 1,001 digits)
  for dec_s in [huge_dec_str, over_1000_dec_str] {
    let tok = "{\"anchor_id\":\"a\",\"anchor_only\":false,\"values\":[{\"c\":\"price\",\"val\":{\"t\":\"dec\",\"u\":\"\{dec_s}\",\"s\":0}}]}"
    let dec_r : Result[@engine.KeysetCursor, @engine.EngineError] = Ok(
      @engine.KeysetCursor::decode_token(tok),
    ) catch {
      err => Err(err)
    }
    match dec_r {
      Err(@engine.EngineError::InvalidCursor(..)) => ()
      Ok(_) =>
        failures.push(
          "decode_token(\{dec_s.length()}-digit dec): expected InvalidCursor, got Ok",
        )
      Err(_) =>
        failures.push(
          "decode_token(\{dec_s.length()}-digit dec): expected InvalidCursor, got unexpected error",
        )
    }
  }

  @driver.with_isolated_pg_db("hardening_def_c11_01", async fn(pg) {
    let (auth_row, _, (r_price, r_meta, _r_emb)) = @ontology.define_entity(
      D03EngRow::Witness,
      "d03_c11_row",
      fn(m) {
        let price = m.registered_decimal(
          "price",
          precision=18,
          scale=2,
          nullable=true,
        )
        let meta = m.registered_json("meta", nullable=true)
        let emb = m.registered_vector("emb", dims=4, nullable=false)
        (price, meta, emb)
      },
    )
    let _ = r_meta
    let q_json = @ontology.QuerySpec::new(
      name="q_json",
      entity="d03_c11_row",
      projections=[@ontology.project_field(r_price)],
      order_by=[("meta", @ontology.SortDir::AscNullsFirst)],
      limit=Some(2),
    )
    let q_vec = @ontology.QuerySpec::new(
      name="q_vec",
      entity="d03_c11_row",
      projections=[@ontology.project_field(r_price)],
      order_by=[("emb", @ontology.SortDir::AscNullsFirst)],
      limit=Some(2),
    )
    let q_dec = @ontology.QuerySpec::new(
      name="q_dec",
      entity="d03_c11_row",
      projections=[@ontology.project_field(r_price)],
      order_by=[("price", @ontology.SortDir::AscNullsFirst)],
      limit=Some(2),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_def_c11_01",
        entities=[auth_row.build_spec()],
        queries=[q_json, q_vec, q_dec],
      ),
    ])
    let cnt = @driver.CountingDriver::new(pg)
    let eng = @engine.Engine::open(cnt, plan)
    let d100 = @driver.SqlValue::decimal_from_unscaled(
      @bigint.BigInt::from_int(10000),
      scale=2,
    )
    eng.seed_rows(@kernel.Cap::mint(), "d03_c11_row", [
      [
        ("id", @driver.SqlValue::Text("r1")),
        ("price", d100),
        ("meta", @driver.SqlValue::Text("{\"k\":1}")),
        ("emb", @driver.SqlValue::Text("[1,0,0,0]")),
      ],
    ])

    async fn expect_invalid(
      qname : String,
      cur : @engine.KeysetCursor,
      label : String,
    ) -> Unit {
      cnt.reset()
      let res : Result[@engine.QueryResult, @engine.EngineError] = Ok(
        eng.query(qname, input=@engine.QueryInput::new(cursor=Some(cur))),
      ) catch {
        err => Err(err)
      }
      match res {
        Err(@engine.EngineError::InvalidCursor(..)) =>
          if cnt.sql_count() != 0 {
            failures.push(
              "[\{label}]: InvalidCursor had sql_count=\{cnt.sql_count()} (expected 0)",
            )
          }
        Ok(_) => failures.push("[\{label}]: expected InvalidCursor, got Ok")
        Err(@engine.EngineError::DriverFailure(message~)) =>
          failures.push(
            "[\{label}]: expected InvalidCursor, got DriverFailure: \{message}",
          )
        Err(_) =>
          failures.push(
            "[\{label}]: expected InvalidCursor, got unexpected error",
          )
      }
    }

    // 2. Json escaped \u0000 in value, key, deeply nested array/object, & overflowing JSON number
    let bad_jsons : Array[(String, String)] = [
      ("json_escaped_nul_val", "{\"a\":\"\\u0000\"}"),
      ("json_escaped_nul_key", "{\"\\u0000\":1}"),
      ("json_escaped_nul_nested", "{\"x\":[{\"y\":\"ok\\u0000z\"}]}"),
      ("json_escaped_nul_nested_key", "{\"x\":[{\"k\\u0000\":true}]}"),
      ("json_overflow_num", "{\"n\":1e131072}"),
    ]
    for pair in bad_jsons {
      let (lbl, jtxt) = pair
      let tok = @engine.KeysetCursor::{
        values: ReadOnlyArray::from_array([
          ("meta", @driver.SqlValue::Text(jtxt)),
        ]),
        anchor_id: "r1",
        anchor_only: false,
      }.encode_token()
      let dec = @engine.KeysetCursor::decode_token(tok)
      expect_invalid("q_json", dec, lbl)
    }

    // 3. Vector(4) float4 overflow (> 3.4028234663852886e+38)
    let bad_vecs : Array[(String, String)] = [
      ("vec_f4_pos_overflow", "[3.5e38,0,0,0]"),
      ("vec_f4_neg_overflow", "[-3.5e38,0,0,0]"),
      ("vec_f4_huge_overflow", "[1e100,0,0,0]"),
    ]
    for pair in bad_vecs {
      let (lbl, vtxt) = pair
      let tok = @engine.KeysetCursor::{
        values: ReadOnlyArray::from_array([
          ("emb", @driver.SqlValue::Text(vtxt)),
        ]),
        anchor_id: "r1",
        anchor_only: false,
      }.encode_token()
      let dec = @engine.KeysetCursor::decode_token(tok)
      expect_invalid("q_vec", dec, lbl)
    }
    // Positive Vector(4) check: valid float4 boundaries [3.4e38, 1e-38, 0, -1.5] MUST succeed!
    let ok_vec_cur : @engine.KeysetCursor = {
      values: ReadOnlyArray::from_array([
        ("emb", @driver.SqlValue::Text("[3.4e38,1e-38,0,-1.5]")),
      ]),
      anchor_id: "r1",
      anchor_only: false,
    }
    let _ = eng.query(
      "q_vec",
      input=@engine.QueryInput::new(cursor=Some(ok_vec_cur)),
    )

    // 4. Directly constructed KeysetCursor with overlong Decimal or out-of-range scale
    fn d03_pow10_minus1(n : Int32) -> @bigint.BigInt {
      let mut res = @bigint.BigInt::from_int(1)
      let mut base = @bigint.BigInt::from_int(10)
      let mut exp = n
      while exp > 0 {
        if exp % 2 == 1 {
          res = res * base
        }
        exp = exp / 2
        if exp > 0 {
          base = base * base
        }
      }
      res - @bigint.BigInt::from_int(1)
    }
    let huge_bi = d03_pow10_minus1(132000)
    let over_1000_bi = d03_pow10_minus1(1001)
    let bad_decs : Array[(String, @driver.SqlValue)] = [
      (
        "dec_direct_132k_digits",
        @driver.SqlValue::decimal_from_unscaled(huge_bi, scale=0),
      ),
      (
        "dec_direct_1001_digits",
        @driver.SqlValue::decimal_from_unscaled(over_1000_bi, scale=0),
      ),
      (
        "dec_direct_scale_20k",
        @driver.SqlValue::decimal_from_unscaled(
          @bigint.BigInt::from_int(123),
          scale=20000,
        ),
      ),
      (
        "dec_direct_huge_scale",
        @driver.SqlValue::decimal_from_unscaled(
          @bigint.BigInt::from_int(123),
          scale=101,
        ),
      ),
    ]
    for pair in bad_decs {
      let (lbl, dval) = pair
      expect_invalid(
        "q_dec",
        {
          values: ReadOnlyArray::from_array([("price", dval)]),
          anchor_id: "r1",
          anchor_only: false,
        },
        lbl,
      )
    }
    // Positive Decimal check: valid 18-digit Decimal(18, 2) MUST succeed!
    let ok_dec_cur : @engine.KeysetCursor = {
      values: ReadOnlyArray::from_array([
        (
          "price",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int64(999999999999999999L),
            scale=2,
          ),
        ),
      ]),
      anchor_id: "r1",
      anchor_only: false,
    }
    let _ = eng.query(
      "q_dec",
      input=@engine.QueryInput::new(cursor=Some(ok_dec_cur)),
    )
    if failures.length() > 0 {
      let msg = StringBuilder()
      msg.write_string("DEF-C11-01 failures (\{failures.length()}):\n")
      for f in failures {
        msg.write_string("  - ")
        msg.write_string(f)
        msg.write_char('\n')
      }
      fail(msg.to_string())
    }
  })
}

///|
async test "hardening_d04: ExternalProcess fail (uncertain=false) and reclaim reset dispatch_started_at_ms on Pending while preserving on AwaitingReconciliation and DeadLetter" {
  @driver.with_isolated_pg_db("hardening_d04_ep_reset", async fn(pg) {
    let (auth_job, _, (j_st, j_note)) = @ontology.define_entity(
      D04EngJob::Witness,
      "d04_job",
      fn(m) {
        let st = m.state_col("state", states=["queued", "done", "failed"], initial_states=[
          "queued",
        ])
        let note = m.registered_string("note")
        (st, note)
      },
    )
    let b_job = auth_job.export_birth(
      "born_job",
      body=@ontology.patch_stmt([
        @ontology.birth_state(auth_job, j_st, "queued"),
        @ontology.birth_set(auth_job, j_note, @ontology.Expr::Param("note")),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_d04_eng",
        entities=[auth_job.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_job",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "note",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "act_born_job",
                b_job,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
        ],
        external_processes=[
          @ontology.ExternalProcessDecl::new(
            name="ni_wire",
            host_entity="d04_job",
            trigger_on_born=true,
            input_cols=[@ontology.project_field(j_note)],
            idempotency_contract=@ontology.AdapterIdempotencyContract::NonIdempotent,
            max_attempts=4,
            base_backoff_ms=0L,
            max_backoff_ms=0L,
          ),
          @ontology.ExternalProcessDecl::new(
            name="ai_charge",
            host_entity="d04_job",
            trigger_on_born=true,
            input_cols=[@ontology.project_field(j_note)],
            idempotency_contract=@ontology.AdapterIdempotencyContract::AtomicIdempotent,
            max_attempts=2,
            base_backoff_ms=0L,
            max_backoff_ms=0L,
          ),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch(
      "create_job",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("j1")),
          ("note", @driver.SqlValue::Text("pay")),
        ]),
        now_ms=1000L,
      ),
    )

    // --- 1. NonIdempotent: mark_dispatch_started -> fail(uncertain=false) -> Pending MUST clear dispatch_started_at_ms ---
    let ni_c1 = eng.claim_external_process_batch(
      process_names=["ni_wire"],
      limit=1,
      claim_lease_token="ni_tok_1",
      lease_owner="w1",
      now_ms=1100L,
      lease_duration_ms=500L,
    )
    assert_eq(ni_c1.length(), 1)
    assert_eq(
      eng.mark_external_process_dispatch_started(
        ids=[ni_c1[0].id],
        lease_owner="w1",
        now_ms=1200L,
      ),
      1,
    )
    // Deterministic pre-remote failure (uncertain_remote_outcome = false) -> returns to Pending
    let ni_f1 = eng.fail_external_process(
      failures=[(ni_c1[0].id, "local_dns_failure", false)],
      lease_owner="w1",
      now_ms=1300L,
    )
    assert_eq(ni_f1.length(), 1)
    assert_eq(ni_f1[0].status, @engine.ExternalProcessAttemptStatus::Pending)
    // Inspect DB row: dispatch_started_at_ms MUST be cleared to None!
    let ni_rows_after_f1 = eng.read_external_process_attempts(
      process_name=Some("ni_wire"),
    )
    assert_eq(ni_rows_after_f1.length(), 1)
    assert_eq(ni_rows_after_f1[0].dispatch_started_at_ms, None)

    // Re-claim on w2, crash BEFORE calling mark_external_process_dispatch_started -> lease expiry
    // MUST return to Pending (NOT falsely enter AwaitingReconciliation due to stale dispatch_started_at_ms!)
    let ni_c2 = eng.claim_external_process_batch(
      process_names=["ni_wire"],
      limit=1,
      claim_lease_token="ni_tok_2",
      lease_owner="w2",
      now_ms=1400L,
      lease_duration_ms=500L,
    )
    assert_eq(ni_c2.length(), 1)
    assert_eq(ni_c2[0].dispatch_started_at_ms, None)
    let ni_rec2 = eng.reclaim_expired_external_process_leases(
      now_ms=2500L,
      limit=10,
    )
    let mut saw_ni_pending = false
    for r in ni_rec2 {
      if r.id == ni_c2[0].id {
        assert_eq(r.status, @engine.ExternalProcessAttemptStatus::Pending)
        saw_ni_pending = true
      }
    }
    assert_true(saw_ni_pending)

    // Verify AwaitingReconciliation STILL preserves dispatch_started_at_ms for audit!
    let ni_c3 = eng.claim_external_process_batch(
      process_names=["ni_wire"],
      limit=1,
      claim_lease_token="ni_tok_3",
      lease_owner="w3",
      now_ms=2600L,
      lease_duration_ms=500L,
    )
    assert_eq(ni_c3.length(), 1)
    assert_eq(
      eng.mark_external_process_dispatch_started(
        ids=[ni_c3[0].id],
        lease_owner="w3",
        now_ms=2700L,
      ),
      1,
    )
    let ni_f3 = eng.fail_external_process(
      failures=[(ni_c3[0].id, "remote_timeout", true)],
      lease_owner="w3",
      now_ms=2800L,
    )
    assert_eq(
      ni_f3[0].status,
      @engine.ExternalProcessAttemptStatus::AwaitingReconciliation,
    )
    let ni_rows_after_f3 = eng.read_external_process_attempts(
      process_name=Some("ni_wire"),
    )
    assert_eq(ni_rows_after_f3[0].dispatch_started_at_ms, Some(2700L))

    // --- 2. AtomicIdempotent: mark_dispatch_started -> lease expiry -> Pending clears dispatch_started_at_ms;
    //        subsequent lease expiry hitting max_attempts -> DeadLetter preserves dispatch_started_at_ms ---
    let ai_c1 = eng.claim_external_process_batch(
      process_names=["ai_charge"],
      limit=1,
      claim_lease_token="ai_tok_1",
      lease_owner="aw1",
      now_ms=3000L,
      lease_duration_ms=500L,
    )
    assert_eq(ai_c1.length(), 1)
    assert_eq(
      eng.mark_external_process_dispatch_started(
        ids=[ai_c1[0].id],
        lease_owner="aw1",
        now_ms=3100L,
      ),
      1,
    )
    let ai_rec1 = eng.reclaim_expired_external_process_leases(
      now_ms=4000L,
      limit=10,
    )
    let mut saw_ai_pending = false
    for r in ai_rec1 {
      if r.id == ai_c1[0].id {
        assert_eq(r.status, @engine.ExternalProcessAttemptStatus::Pending)
        saw_ai_pending = true
      }
    }
    assert_true(saw_ai_pending)
    let ai_rows_after_rec1 = eng.read_external_process_attempts(
      process_name=Some("ai_charge"),
    )
    assert_eq(ai_rows_after_rec1[0].dispatch_started_at_ms, None)

    // Attempt 2 (== max_attempts = 2): mark dispatch started -> lease expires -> DeadLetter preserves 4200L!
    let ai_c2 = eng.claim_external_process_batch(
      process_names=["ai_charge"],
      limit=1,
      claim_lease_token="ai_tok_2",
      lease_owner="aw2",
      now_ms=4100L,
      lease_duration_ms=500L,
    )
    assert_eq(ai_c2.length(), 1)
    assert_eq(
      eng.mark_external_process_dispatch_started(
        ids=[ai_c2[0].id],
        lease_owner="aw2",
        now_ms=4200L,
      ),
      1,
    )
    let ai_rec2 = eng.reclaim_expired_external_process_leases(
      now_ms=5000L,
      limit=10,
    )
    let mut saw_ai_dead = false
    for r in ai_rec2 {
      if r.id == ai_c2[0].id {
        assert_eq(r.status, @engine.ExternalProcessAttemptStatus::DeadLetter)
        saw_ai_dead = true
      }
    }
    assert_true(saw_ai_dead)
    let ai_rows_after_rec2 = eng.read_external_process_attempts(
      process_name=Some("ai_charge"),
    )
    assert_eq(ai_rows_after_rec2[0].dispatch_started_at_ms, Some(4200L))
  })
}

///|
fn d03_c12_surrogate_str(code_unit : Int32) -> String {
  let sb = StringBuilder()
  sb.write_char(code_unit.unsafe_to_char())
  sb.to_string()
}

///|
fn d03_c12_repeat_char(ch : Char, count : Int32) -> String {
  let sb = StringBuilder()
  for _i = 0; _i < count; _i = _i + 1 {
    sb.write_char(ch)
  }
  sb.to_string()
}

///|
async test "hardening_d03_def_c12_01: KeysetCursor PG 18 numeric_in raw JSON lexeme bounds and UTF-16 lone surrogate rejection across all string channels" {
  let failures : Array[String] = []
  let lone_hi = d03_c12_surrogate_str(0xD800)
  let lone_lo = d03_c12_surrogate_str(0xDC00)
  let zeros_16384 = d03_c12_repeat_char('0', 16384)
  let zeros_140000 = d03_c12_repeat_char('0', 140000)
  let zeros_150000 = d03_c12_repeat_char('0', 150000)

  @driver.with_isolated_pg_db("hardening_def_c12_01", async fn(pg) {
    let (auth_row, _, (r_label, r_meta, _r_emb, _r_email)) = @ontology.define_entity(
      D03EngRow::Witness,
      "d03_c12_row",
      fn(m) {
        let label = m.registered_string("label", nullable=false)
        let meta = m.registered_json("meta", nullable=true)
        let emb = m.registered_vector("emb", dims=4, nullable=false)
        let email = m.registered_personal_string(
          "email",
          subject_entity="d03_c12_row",
          subject_path=["id"],
          nullable=true,
        )
        (label, meta, emb, email)
      },
    )
    let _ = r_meta
    let q_json = @ontology.QuerySpec::new(
      name="q_json",
      entity="d03_c12_row",
      projections=[@ontology.project_field(r_label)],
      order_by=[("meta", @ontology.SortDir::AscNullsFirst)],
      limit=Some(2),
    )
    let q_text = @ontology.QuerySpec::new(
      name="q_text",
      entity="d03_c12_row",
      projections=[@ontology.project_field(r_label)],
      order_by=[("label", @ontology.SortDir::AscNullsFirst)],
      limit=Some(2),
    )
    let q_vec = @ontology.QuerySpec::new(
      name="q_vec",
      entity="d03_c12_row",
      projections=[@ontology.project_field(r_label)],
      order_by=[("emb", @ontology.SortDir::AscNullsFirst)],
      limit=Some(2),
    )
    let q_pii = @ontology.QuerySpec::new(
      name="q_pii",
      entity="d03_c12_row",
      projections=[@ontology.project_field(r_label)],
      order_by=[("email", @ontology.SortDir::AscNullsFirst)],
      limit=Some(2),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_def_c12_01",
        entities=[auth_row.build_spec()],
        queries=[q_json, q_text, q_vec, q_pii],
      ),
    ])
    let cnt = @driver.CountingDriver::new(pg)
    let eng = @engine.Engine::open(cnt, plan)
    eng.seed_rows(@kernel.Cap::mint(), "d03_c12_row", [
      [
        ("id", @driver.SqlValue::Text("r1")),
        ("label", @driver.SqlValue::Text("alpha")),
        ("meta", @driver.SqlValue::Text("{\"k\":1}")),
        ("emb", @driver.SqlValue::Text("[1,0,0,0]")),
        ("email", @driver.SqlValue::Text("a@x")),
      ],
    ])

    async fn expect_invalid(
      qname : String,
      cur : @engine.KeysetCursor,
      label : String,
    ) -> Unit {
      cnt.reset()
      let res : Result[@engine.QueryResult, @engine.EngineError] = Ok(
        eng.query(qname, input=@engine.QueryInput::new(cursor=Some(cur))),
      ) catch {
        err => Err(err)
      }
      match res {
        Err(@engine.EngineError::InvalidCursor(..)) =>
          if cnt.sql_count() != 0 {
            failures.push(
              "[\{label}]: InvalidCursor had sql_count=\{cnt.sql_count()} (expected 0)",
            )
          }
        Ok(_) => failures.push("[\{label}]: expected InvalidCursor, got Ok")
        Err(@engine.EngineError::DriverFailure(message~)) =>
          failures.push(
            "[\{label}]: expected InvalidCursor, got DriverFailure (sql=\{cnt.sql_count()}): \{message}",
          )
        Err(_) =>
          failures.push(
            "[\{label}]: expected InvalidCursor, got unexpected error",
          )
      }
    }

    async fn expect_valid(
      qname : String,
      cur : @engine.KeysetCursor,
      label : String,
    ) -> Unit {
      cnt.reset()
      let res : Result[@engine.QueryResult, @engine.EngineError] = Ok(
        eng.query(qname, input=@engine.QueryInput::new(cursor=Some(cur))),
      ) catch {
        err => Err(err)
      }
      match res {
        Ok(_) =>
          if cnt.sql_count() != 1 {
            failures.push(
              "[\{label}]: expected Ok with sql_count=1, got sql_count=\{cnt.sql_count()}",
            )
          }
        Err(@engine.EngineError::InvalidCursor(reason~)) =>
          failures.push("[\{label}]: expected Ok, got InvalidCursor: \{reason}")
        Err(@engine.EngineError::DriverFailure(message~)) =>
          failures.push(
            "[\{label}]: expected Ok, got DriverFailure: \{message}",
          )
        Err(_) => failures.push("[\{label}]: expected Ok, got unexpected error")
      }
    }

    // 1. Negative Json raw numeric lexeme bounds & escaped lone surrogates (both decode_token & direct cursor)
    let bad_jsons : Array[(String, String)] = [
      ("json_1e_neg16384", "{\"n\":1e-16384}"),
      ("json_1e_neg20000", "{\"n\":1e-20000}"),
      ("json_neg_1e_neg20000", "{\"n\":-1e-20000}"),
      ("json_1p0_e_neg16383", "{\"n\":1.0e-16383}"),
      ("json_0e_neg16384", "{\"n\":0e-16384}"),
      ("json_0e_neg999999", "{\"n\":0e-999999}"),
      ("json_0e_1073741824", "{\"n\":0e1073741824}"),
      ("json_0e_2147483648", "{\"n\":0e2147483648}"),
      ("json_16385_frac_digits", "{\"n\":0.\{zeros_16384}1}"),
      ("json_16384_frac_zeros", "{\"n\":0.\{zeros_16384}}"),
      ("json_10e131071", "{\"n\":10e131071}"),
      ("json_1_150000z_e_neg16383", "{\"n\":1\{zeros_150000}e-16383}"),
      ("json_nested_bad_num", "{\"arr\":[1,{\"x\":1e-16384}]}"),
      ("json_root_bad_num", "1e-16384"),
      ("json_escaped_lone_hi_val", "{\"a\":\"\\uD800\"}"),
      ("json_escaped_lone_lo_val", "{\"a\":\"\\uDC00\"}"),
      ("json_escaped_lone_hi_key", "{\"\\uD800\":1}"),
      ("json_escaped_reversed_pair", "{\"a\":\"\\uDC00\\uD800\"}"),
      ("json_escaped_nested_key", "{\"x\":[{\"k\\uD800\":true}]}"),
    ]
    for pair in bad_jsons {
      let (lbl, jtxt) = pair
      let direct_cur : @engine.KeysetCursor = {
        values: ReadOnlyArray::from_array([
          ("meta", @driver.SqlValue::Text(jtxt)),
        ]),
        anchor_id: "r1",
        anchor_only: false,
      }
      let tok = direct_cur.encode_token()
      let dec_res : Result[@engine.KeysetCursor, @engine.EngineError] = Ok(
        @engine.KeysetCursor::decode_token(tok),
      ) catch {
        err => Err(err)
      }
      match dec_res {
        Ok(dec_cur) => expect_invalid("q_json", dec_cur, "\{lbl}_decoded")
        Err(@engine.EngineError::InvalidCursor(..)) => ()
        Err(_) =>
          failures.push(
            "[\{lbl}_decode_token]: unexpected error during decode_token",
          )
      }
      expect_invalid("q_json", direct_cur, "\{lbl}_direct")
    }

    // 2. Direct & decoded raw unpaired UTF-16 surrogates across Text, anchor_id, Json, Vector
    let raw_surrogate_cases : Array[(String, String, @engine.KeysetCursor)] = [
      (
        "text_lone_hi_direct",
        "q_text",
        {
          values: ReadOnlyArray::from_array([
            ("label", @driver.SqlValue::Text("a\{lone_hi}b")),
          ]),
          anchor_id: "r1",
          anchor_only: false,
        },
      ),
      (
        "text_lone_lo_direct",
        "q_text",
        {
          values: ReadOnlyArray::from_array([
            ("label", @driver.SqlValue::Text("a\{lone_lo}b")),
          ]),
          anchor_id: "r1",
          anchor_only: false,
        },
      ),
      (
        "anchor_id_lone_hi_direct",
        "q_text",
        {
          values: ReadOnlyArray::from_array([
            ("label", @driver.SqlValue::Text("alpha")),
          ]),
          anchor_id: "r1\{lone_hi}",
          anchor_only: false,
        },
      ),
      (
        "anchor_id_lone_hi_anchor_only",
        "q_pii",
        {
          values: ReadOnlyArray::from_array([]),
          anchor_id: "r1\{lone_hi}",
          anchor_only: true,
        },
      ),
      (
        "json_raw_lone_hi_direct",
        "q_json",
        {
          values: ReadOnlyArray::from_array([
            ("meta", @driver.SqlValue::Text("{\"a\":\"\{lone_hi}\"}")),
          ]),
          anchor_id: "r1",
          anchor_only: false,
        },
      ),
      (
        "vector_raw_lone_hi_direct",
        "q_vec",
        {
          values: ReadOnlyArray::from_array([
            ("emb", @driver.SqlValue::Text("[1,0,0,0]\{lone_hi}")),
          ]),
          anchor_id: "r1",
          anchor_only: false,
        },
      ),
    ]
    for entry in raw_surrogate_cases {
      let (lbl, qname, cur) = entry
      expect_invalid(qname, cur, lbl)
      let tok = cur.encode_token()
      let dec_res : Result[@engine.KeysetCursor, @engine.EngineError] = Ok(
        @engine.KeysetCursor::decode_token(tok),
      ) catch {
        err => Err(err)
      }
      match dec_res {
        Ok(dec_cur) => expect_invalid(qname, dec_cur, "\{lbl}_decoded")
        Err(@engine.EngineError::InvalidCursor(..)) => ()
        Err(_) =>
          failures.push("[\{lbl}_decode_token]: unexpected decode error")
      }
    }

    // 3. Positive controls: exact PG 18 numeric_in boundaries & valid UTF-16 surrogate pairs (emoji)
    let good_jsons : Array[(String, String)] = [
      ("ok_json_1e308", "{\"n\":1e308}"),
      ("ok_json_1e_neg500", "{\"n\":1e-500}"),
      ("ok_json_1e131071", "{\"n\":1e131071}"),
      ("ok_json_9p999e131071", "{\"n\":9.999e131071}"),
      ("ok_json_1e_neg16383", "{\"n\":1e-16383}"),
      ("ok_json_1p0_e_neg16382", "{\"n\":1.0e-16382}"),
      ("ok_json_0e_neg16383", "{\"n\":0e-16383}"),
      ("ok_json_0e_1073741823", "{\"n\":0e1073741823}"),
      ("ok_json_0", "{\"n\":0}"),
      ("ok_json_neg_1p5", "{\"n\":-1.5}"),
      ("ok_json_1_140000z_e_neg16383", "{\"n\":1\{zeros_140000}e-16383}"),
      (
        "ok_json_bad_num_inside_escaped_string", "{\"s\":\"1e-20000 \\\" 0e2147483648 \\\\\\\" 10e131071\",\"n\":42}",
      ),
      ("ok_json_escaped_emoji", "{\"a\":\"\\uD83D\\uDE00\"}"),
      ("ok_json_raw_emoji", "{\"a\":\"😀\"}"),
    ]
    for pair in good_jsons {
      let (lbl, jtxt) = pair
      let cur : @engine.KeysetCursor = {
        values: ReadOnlyArray::from_array([
          ("meta", @driver.SqlValue::Text(jtxt)),
        ]),
        anchor_id: "r1",
        anchor_only: false,
      }
      let dec = @engine.KeysetCursor::decode_token(cur.encode_token())
      expect_valid("q_json", dec, lbl)
    }
    expect_valid(
      "q_text",
      {
        values: ReadOnlyArray::from_array([
          ("label", @driver.SqlValue::Text("a😀z")),
        ]),
        anchor_id: "r1😀",
        anchor_only: false,
      },
      "ok_text_and_anchor_emoji",
    )

    if failures.length() > 0 {
      let msg = StringBuilder()
      msg.write_string("DEF-C12-01 failures (\{failures.length()}):\n")
      for f in failures {
        msg.write_string("  - ")
        msg.write_string(f)
        msg.write_char('\n')
      }
      fail(msg.to_string())
    }
  })
}
