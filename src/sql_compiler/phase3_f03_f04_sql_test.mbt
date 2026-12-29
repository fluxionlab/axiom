///|
/// Phase 3 M-04 / S4.1 pure SQL compiler tests (`wasm-gc` + `native` + `js`) for `F-03` and `F-04`:
/// - `F-03`: `= ANY($k::text[]/bigint[])`, `<> ALL($k::text[]/bigint[])`, `starts_with(...)`,
///   and `OFFSET $k::bigint` across `ReadQuerySelect`, `ReadQueryGroupBy`, `ReadQueryNearestExact`,
///   and `ReadQueryNearestHnsw` (with `_ann` `ann_k >= offset + limit`).
/// - `F-04`: `compile_subject_erase_business_table_op` PG 18 `RETURNING OLD."<col>"::text`
///   when `blob_ref_cols` is non-empty (0 extra SQL, 0 new `SqlPlanOp`), and `_Change_` skipping
///   `SecretPersonal` columns on both `INSERT`/`UPDATE` and `DELETE`.

///|
priv enum SqlF03Item {
  Witness
}

///|
priv enum SqlF04User {
  Witness
}

///|
priv enum SqlF04Cred {
  Witness
}

///|
fn sql_f03_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
test "phase3_f03_sql: InParam, NotInParam, StartsWith, and OFFSET pushdown across all 4 query shapes" {
  let (auth_i, _, (i_code, i_score, i_grp, i_vec)) = @ontology.define_entity(
    SqlF03Item::Witness,
    "sf03_item",
    fn(m) {
      let c = m.registered_string("code", nullable=true)
      let s = m.registered_int("score", nullable=true)
      let g = m.registered_string("grp", nullable=true)
      let v = m.registered_vector("emb", dims=3)
      (c, s, g, v)
    },
  )
  let spec_i = auth_i.build_spec(vector_indexes=[
    @ontology.VectorIndexDecl::new(
      name="idx_sf03_hnsw",
      vector_col="emb",
      metric=@ontology.VectorMetric::L2,
    ),
  ])
  let q_sel = @ontology.QuerySpec::new(
    name="q_sel",
    entity="sf03_item",
    projections=[@ontology.project_field(i_code)],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::And,
          @ontology.Expr::InParam(
            expr=@ontology.field_expr(i_code),
            param="codes",
          ),
          @ontology.Expr::Binary(
            @ontology.BinaryOp::And,
            @ontology.Expr::NotInParam(
              expr=@ontology.field_expr(i_score),
              param="bad_scores",
            ),
            @ontology.Expr::StartsWith(
              expr=@ontology.field_expr(i_code),
              prefix=@ontology.Expr::Param("pfx"),
            ),
          ),
        ),
      ),
    ),
    params=[
      sql_f03_param("codes", @ontology.ColumnValueType::TextArray),
      sql_f03_param("bad_scores", @ontology.ColumnValueType::IntArray),
      sql_f03_param("pfx", @ontology.ColumnValueType::Text),
    ],
    limit=Some(5),
  )
  let q_grp = @ontology.QuerySpec::new(
    name="q_grp",
    entity="sf03_item",
    group_by=["grp"],
    aggregates=[{ output_name: "cnt", op: @ontology.QueryAggOp::CountAll, }],
    limit=Some(2),
  )
  let q_near_exact = @ontology.QuerySpec::new(
    name="q_near_exact",
    entity="sf03_item",
    projections=[@ontology.project_field(i_code)],
    nearest=Some(
      @ontology.NearestSpec::new(
        vector_col="emb",
        param_name="qvec",
        metric=@ontology.VectorMetric::L2,
        limit=2,
        ann_k=4,
        force_exact=true,
      ),
    ),
    params=[sql_f03_param("qvec", @ontology.ColumnValueType::Text)],
  )
  let q_near_hnsw = @ontology.QuerySpec::new(
    name="q_near_hnsw",
    entity="sf03_item",
    projections=[@ontology.project_field(i_code)],
    nearest=Some(
      @ontology.NearestSpec::new(
        vector_col="emb",
        param_name="qvec",
        metric=@ontology.VectorMetric::L2,
        limit=2,
        ann_k=3,
      ),
    ),
    params=[sql_f03_param("qvec", @ontology.ColumnValueType::Text)],
  )
  let _ = (i_grp, i_vec)
  let plan = @plan.compile_modules([
    {
      name: "sf03",
      entities: ReadOnlyArray::from_array([spec_i]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([
        q_sel, q_grp, q_near_exact, q_near_hnsw,
      ]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])

  // 1) ReadQuerySelect with InParam/NotInParam/StartsWith + OFFSET
  let cs = @sql_compiler.compile_read_query(
    plan,
    q_sel,
    plan.compiled_query("q_sel").unwrap(),
    offset=Some(3),
  )
  assert_true(cs.sql.contains("= ANY($1::text[])"))
  assert_true(cs.sql.contains("<> ALL($2::bigint[])"))
  assert_true(cs.sql.contains("starts_with("))
  assert_true(cs.sql.contains("OFFSET $"))
  assert_true(
    cs.bindings.contains(@sql_compiler.QueryParamBinding::QueryOffset(offset=3)),
  )

  // 2) ReadQueryGroupBy with OFFSET
  let cg = @sql_compiler.compile_read_query(
    plan,
    q_grp,
    plan.compiled_query("q_grp").unwrap(),
    offset=Some(1),
  )
  assert_true(cg.sql.contains("OFFSET $"))
  assert_true(
    cg.bindings.contains(@sql_compiler.QueryParamBinding::QueryOffset(offset=1)),
  )

  // 3) ReadQueryNearestExact with OFFSET
  let cne = @sql_compiler.compile_read_query(
    plan,
    q_near_exact,
    plan.compiled_query("q_near_exact").unwrap(),
    offset=Some(2),
  )
  assert_true(cne.sql.contains("OFFSET $"))
  assert_true(
    cne.bindings.contains(
      @sql_compiler.QueryParamBinding::QueryOffset(offset=2),
    ),
  )

  // 4) ReadQueryNearestHnsw with OFFSET=5, limit=2, declared ann_k=3 -> eff_ann_k must expand to 7!
  let cnh = @sql_compiler.compile_read_query(
    plan,
    q_near_hnsw,
    plan.compiled_query("q_near_hnsw").unwrap(),
    offset=Some(5),
  )
  assert_true(cnh.sql.contains("OFFSET $"))
  assert_true(
    cnh.bindings.contains(
      @sql_compiler.QueryParamBinding::NearestAnnK(ann_k=7L),
    ),
  )
  assert_true(
    cnh.bindings.contains(
      @sql_compiler.QueryParamBinding::QueryOffset(offset=5),
    ),
  )
}

///|
test "phase3_f04_sql: RETURNING OLD for blob_ref_cols and _Change_ skips SecretPersonal" {
  let (auth_u, ent_u, _) = @ontology.define_entity(
    SqlF04User::Witness,
    "sf04_user",
    fn(m) {
      m.registered_personal_string("name", subject_entity="sf04_user", subject_path=[
        "id",
      ])
    },
  )
  let (auth_c, _, _) = @ontology.define_entity(
    SqlF04Cred::Witness,
    "sf04_cred",
    fn(m) {
      let _ = m.fact_ref(ent_u, "user_id")
      let _ = m.registered_secret_personal_string(
        "secret_key",
        subject_entity="sf04_user",
        subject_path=["user_id"],
        nullable=false,
      )
      let _ = m.registered_secret_personal_string(
        "cert_blob",
        subject_entity="sf04_user",
        subject_path=["user_id"],
        nullable=true,
        is_blob_ref=true,
      )
      let _ = m.registered_personal_string(
        "avatar_blob",
        subject_entity="sf04_user",
        subject_path=["user_id"],
        nullable=true,
        is_blob_ref=true,
      )
      m.registered_string("label", nullable=true)
    },
  )
  let spec_u = auth_u.build_spec()
  let spec_c = auth_c.build_spec(record_changes=true)
  let plan = @plan.compile_modules([
    {
      name: "sf04",
      entities: ReadOnlyArray::from_array([spec_u, spec_c]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    },
  ])
  let ep = plan.erasure_plan("sf04_user").unwrap()
  for tgt in ep.targets {
    let spec = plan.entity(tgt.entity).unwrap()
    let op = @sql_compiler.compile_subject_erase_business_table_op(spec, tgt)
    let sql = match op {
      @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
      _ => ""
    }
    if tgt.entity == "sf04_cred" {
      assert_true(
        sql.contains(
          "RETURNING OLD.\"cert_blob\"::text, OLD.\"avatar_blob\"::text",
        ),
      )
    } else if tgt.entity == "sf04_user" {
      assert_false(sql.contains("RETURNING"))
    }
  }
  // Verify _Change_ SQL on DELETE and UPDATE/INSERT skips SecretPersonal columns (`secret_key`, `cert_blob`)
  let del_op = @sql_compiler.compile_set_delete_with_change_op(
    spec_c, "t.\"id\" = 'c1'",
  )
  let del_sql = match del_op {
    @sql_compiler.SqlPlanOp::SetDeleteWithChange(sql~, ..) => sql
    _ => ""
  }
  assert_false(del_sql.contains("'secret_key'"))
  assert_false(del_sql.contains("'cert_blob'"))
  assert_true(del_sql.contains("'avatar_blob'"))
  assert_true(del_sql.contains("'label'"))

  let fold_op = @sql_compiler.compile_fold_writeback_op(spec_c)
  let fold_sql = match fold_op {
    @sql_compiler.SqlPlanOp::FoldWriteBackWithChange(sql~, ..) => sql
    _ => ""
  }
  assert_false(fold_sql.contains("'secret_key'"))
  assert_false(fold_sql.contains("'cert_blob'"))
  assert_true(fold_sql.contains("'avatar_blob'"))
  assert_true(fold_sql.contains("'label'"))
}
