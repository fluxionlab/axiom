///|
/// Hardening SQL compiler regression tests for `M-03 / S3.1` (`D-01`, `D-02`, `D-04`):
/// 1. `D-01`: Mode B `HnswApprox` read query with runtime non-empty `optional_eq_filters`
///    dynamically downgrades to `SqlPlanOp::ReadQueryNearestExact` with `t."emb" IS NOT NULL`
///    and `MATERIALIZED` CTE (while empty `optional_eq_filters` stays `ReadQueryNearestHnsw`);
/// 2. `D-02`: Multi-hop nullable `LEFT JOIN` predicates covering non-comparison `Binary`
///    (`Coalesce`, `Min`, `Max`), `VisibleOr`, naked boolean `JoinCol`, and `RelCountCmp.rhs`
///    all attach complete hop-chain existence witnesses `"c"."id" IS NOT NULL AND "r"."id" IS NOT NULL`;
/// 3. `D-04`: `compile_external_process_fail_batch_op` and
///    `compile_external_process_reclaim_expired_leases_op` reset `"dispatch_started_at_ms" = NULL`
///    on `'pending'` transitions while preserving `a."dispatch_started_at_ms"` on
///    `'awaiting_reconciliation'` and `'dead_letter'`.

///|
priv enum ScD01Doc {
  Witness
}

///|
priv enum ScD02Reg {
  Witness
}

///|
priv enum ScD02Cust {
  Witness
}

///|
priv enum ScD02Ord {
  Witness
}

///|
priv enum ScD02Item {
  Witness
}

///|
test "hardening_d01 sql_compiler: Nearest Mode B dynamically downgrades to ReadQueryNearestExact when optional_eq_filters is non-empty" {
  let (auth_doc, _, (d_title, d_cat, _d_emb)) = @ontology.define_entity(
    ScD01Doc::Witness,
    "sc_d01_doc",
    fn(m) {
      let title = m.registered_string("title")
      let cat = m.registered_string("cat")
      let emb = m.registered_vector("emb", dims=4)
      (title, cat, emb)
    },
  )
  let _ = d_cat
  let q_near = @ontology.QuerySpec::new(
    name="q_near_opt",
    entity="sc_d01_doc",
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
  let plan = @plan.compile_modules([
    @ontology.SchemaModule::new("m_sc_d01", entities=[auth_doc.build_spec()], queries=[
      q_near,
    ]),
  ])
  let cqp = plan.compiled_query("q_near_opt").unwrap()
  match cqp.nearest_mode {
    Some(@plan.NearestExecutionMode::HnswApprox(..)) => ()
    _ => fail("expected Mode B HnswApprox at compile time")
  }

  // Without optional_eq_filters -> stays Mode B ReadQueryNearestHnsw
  let c_no_opt = @sql_compiler.compile_read_query(plan, q_near, cqp)
  assert_eq(
    c_no_opt.op.op_tag(),
    @sql_compiler.PlanOpTag::ReadQueryNearestHnswTag,
  )

  // With non-empty optional_eq_filters -> MUST downgrade to Mode A ReadQueryNearestExact
  let c_with_opt = @sql_compiler.compile_read_query(
    plan,
    q_near,
    cqp,
    optional_eq_filters=ReadOnlyArray::from_array([
      ("cat", @ontology.ColumnValueType::Text),
    ]),
  )
  assert_eq(
    c_with_opt.op.op_tag(),
    @sql_compiler.PlanOpTag::ReadQueryNearestExactTag,
  )
  match c_with_opt.op {
    @sql_compiler.SqlPlanOp::ReadQueryNearestExact(sql~, ..) => {
      assert_true(sql.contains("MATERIALIZED"))
      assert_true(sql.contains("t.\"emb\" IS NOT NULL"))
      assert_true(sql.contains("t.\"cat\" ="))
    }
    _ => fail("expected ReadQueryNearestExact")
  }
}

///|
test "hardening_d02 sql_compiler: multi-hop LEFT JOIN Coalesce/Min/Max/VisibleOr/bare JoinCol and RelCountCmp.rhs bind full existence witness" {
  let (auth_reg, ent_reg, (_r_flag, _r_lim)) = @ontology.define_entity(
    ScD02Reg::Witness,
    "sc_d02_reg",
    fn(m) {
      let flag = m.registered_bool("flag", nullable=true)
      let lim = m.registered_int("lim", nullable=true)
      (flag, lim)
    },
  )
  let (auth_cust, ent_cust, _c_reg) = @ontology.define_entity(
    ScD02Cust::Witness,
    "sc_d02_cust",
    fn(m) { m.registered_ref(ent_reg, "reg_id", nullable=true) },
  )
  let (auth_ord, ent_ord, o_cust) = @ontology.define_entity(
    ScD02Ord::Witness,
    "sc_d02_ord",
    fn(m) { m.registered_ref(ent_cust, "cust_id", nullable=true) },
  )
  let (auth_item, _ent_item, _i_ord) = @ontology.define_entity(
    ScD02Item::Witness,
    "sc_d02_item",
    fn(m) { m.fact_ref(ent_ord, "ord_id") },
  )

  let joins = [
    @ontology.QueryJoinHop::new(
      join_alias="c",
      from_fk_col="cust_id",
      target_entity="sc_d02_cust",
    ),
    @ontology.QueryJoinHop::new(
      join_alias="r",
      from_alias="c",
      from_fk_col="reg_id",
      target_entity="sc_d02_reg",
    ),
  ]

  let q_coalesce = @ontology.QuerySpec::new(
    name="q_coalesce",
    entity="sc_d02_ord",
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
  let q_min = @ontology.QuerySpec::new(
    name="q_min",
    entity="sc_d02_ord",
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
    entity="sc_d02_ord",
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
    entity="sc_d02_ord",
    joins~,
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::JoinCol(join_alias="r", col="flag"),
          fallback=@ontology.Expr::LitBool(true),
        ),
      ),
    ),
    projections=[@ontology.project_field(o_cust)],
  )
  let q_bare = @ontology.QuerySpec::new(
    name="q_bare",
    entity="sc_d02_ord",
    joins~,
    filter=Some(
      @ontology.query_where(@ontology.Expr::JoinCol(join_alias="r", col="flag")),
    ),
    projections=[@ontology.project_field(o_cust)],
  )
  let q_rel_rhs = @ontology.QuerySpec::new(
    name="q_rel_rhs",
    entity="sc_d02_ord",
    joins~,
    rel_filters=[
      @ontology.QueryRelFilter::RelCountCmp(
        target_entity="sc_d02_item",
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
      "m_sc_d02",
      entities=[
        auth_reg.build_spec(),
        auth_cust.build_spec(),
        auth_ord.build_spec(),
        auth_item.build_spec(),
      ],
      queries=[q_coalesce, q_min, q_max, q_vo, q_bare, q_rel_rhs],
    ),
  ])

  let witness = "\"c\".\"id\" IS NOT NULL AND \"r\".\"id\" IS NOT NULL"
  for q in [q_coalesce, q_min, q_max, q_vo, q_bare, q_rel_rhs] {
    let cq = @sql_compiler.compile_read_query(
      plan,
      q,
      plan.compiled_query(q.name).unwrap(),
    )
    assert_true(cq.sql.contains(witness))
  }
}

///|
test "hardening_d04 sql_compiler: ExternalProcessFailBatch and ReclaimExpiredLeases clear dispatch_started_at_ms on pending while preserving on awaiting_reconciliation and dead_letter" {
  match @sql_compiler.compile_external_process_fail_batch_op() {
    @sql_compiler.SqlPlanOp::ExternalProcessFailBatch(sql~) => {
      assert_true(sql.contains("\"dispatch_started_at_ms\" = CASE"))
      assert_true(sql.contains("THEN a.\"dispatch_started_at_ms\""))
      assert_true(sql.contains("ELSE NULL"))
    }
    _ => fail("expected ExternalProcessFailBatch")
  }
  match @sql_compiler.compile_external_process_reclaim_expired_leases_op() {
    @sql_compiler.SqlPlanOp::ExternalProcessReclaimExpiredLeases(sql~) => {
      assert_true(sql.contains("\"dispatch_started_at_ms\" = CASE"))
      assert_true(sql.contains("THEN a.\"dispatch_started_at_ms\""))
      assert_true(sql.contains("ELSE NULL"))
    }
    _ => fail("expected ExternalProcessReclaimExpiredLeases")
  }
}
