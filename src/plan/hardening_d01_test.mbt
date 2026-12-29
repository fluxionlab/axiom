///|
/// Hardening regression tests for `M-03 / S3.1` (`D-01` — `Nearest` Mode B physical
/// isolation strict bounds in `src/plan/query_plan.mbt`):
/// 1. Case B1 (public table) with `q.rel_filters` (`RelExists` or `RelCountCmp`) MUST
///    fall back to `NearestExecutionMode::AuthorizedExact` (Mode A) with zero HNSW
///    synthesized;
/// 2. Case B2 (exclusive per-partition partial HNSW) with `q.rel_filters` MUST fall back
///    to `NearestExecutionMode::AuthorizedExact` (Mode A);
/// 3. Case B1 with an explicitly declared global HNSW index of MISMATCHED `VectorMetric`
///    (`L2` declared vs `Cosine` queried, or `Cosine` declared vs `L2` queried) MUST fall
///    back to `NearestExecutionMode::AuthorizedExact` (Mode A) without synthesizing a
///    second opposite-metric HNSW index;
/// 4. Positive compatibility: zero-declared-HNSW public unfiltered `Nearest` still picks
///    Mode B (`HnswApprox`) and synthesizes a matching HNSW index, and explicitly declared
///    matching-metric global HNSW uses that declared index name in Mode B.

///|
priv enum D01Doc {
  Witness
}

///|
priv enum D01Tag {
  Witness
}

///|
test "hardening_d01 plan: Nearest with rel_filters (Case B1 & B2) or mismatched global HNSW metric falls back to AuthorizedExact (Mode A)" {
  let (auth_doc, ent_doc, (d_title, _d_emb, d_part)) = @ontology.define_entity(
    D01Doc::Witness,
    "d01_doc",
    fn(m) {
      let title = m.registered_string("title")
      let emb = m.registered_vector("emb", dims=4)
      let part = m.fact_string("tenant")
      (title, emb, part)
    },
  )
  let (auth_tag, _ent_tag, (_t_doc, _t_label)) = @ontology.define_entity(
    D01Tag::Witness,
    "d01_tag",
    fn(m) {
      let doc_id = m.fact_ref(ent_doc, "doc_id")
      let lbl = m.registered_string("label")
      (doc_id, lbl)
    },
  )
  let _ = d_part

  // 1. Public table + RelExists -> MUST be AuthorizedExact (Mode A), ZERO HNSW synthesized
  let plan_rel_b1 = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_d01_rel_b1",
      entities=[auth_doc.build_spec(), auth_tag.build_spec()],
      queries=[
        @ontology.QuerySpec::new(
          name="q_near_rel_exists",
          entity="d01_doc",
          rel_filters=[
            @ontology.QueryRelFilter::RelExists(
              target_entity="d01_tag",
              target_fk_col="doc_id",
              root_ref_col="id",
              predicate=Some(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(entity="d01_tag", col="label"),
                  @ontology.Expr::LitString("featured"),
                ),
              ),
            ),
          ],
          projections=[@ontology.project_field(d_title)],
          nearest=Some(
            @ontology.NearestSpec::new(
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
              limit=5,
              ann_k=15,
            ),
          ),
        ),
        @ontology.QuerySpec::new(
          name="q_near_rel_count",
          entity="d01_doc",
          rel_filters=[
            @ontology.QueryRelFilter::RelCountCmp(
              target_entity="d01_tag",
              target_fk_col="doc_id",
              root_ref_col="id",
              predicate=None,
              op=@ontology.BinaryOp::Gte,
              rhs=@ontology.Expr::LitInt(1L),
            ),
          ],
          projections=[@ontology.project_field(d_title)],
          nearest=Some(
            @ontology.NearestSpec::new(
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
              limit=5,
              ann_k=15,
            ),
          ),
        ),
      ],
    ),
  ])
  assert_eq(
    plan_rel_b1.compiled_query("q_near_rel_exists").unwrap().nearest_mode,
    Some(@plan.NearestExecutionMode::AuthorizedExact),
  )
  assert_eq(
    plan_rel_b1.compiled_query("q_near_rel_count").unwrap().nearest_mode,
    Some(@plan.NearestExecutionMode::AuthorizedExact),
  )
  let mut hnsw_cnt_rel_b1 = 0
  for idx in plan_rel_b1.indexes() {
    if idx.entity == "d01_doc" && idx.vector_metric is Some(_) {
      hnsw_cnt_rel_b1 = hnsw_cnt_rel_b1 + 1
    }
  }
  assert_eq(hnsw_cnt_rel_b1, 0)

  // 2. Exclusive partial HNSW (Case B2) + RelExists -> MUST be AuthorizedExact (Mode A)
  let plan_rel_b2 = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_d01_rel_b2",
      entities=[
        auth_doc.build_spec(vector_indexes=[
          @ontology.VectorIndexDecl::new(
            name="idx_d01_doc_part_t1",
            vector_col="emb",
            metric=@ontology.VectorMetric::Cosine,
            partition_pred=Some(("tenant", "t1")),
          ),
        ]),
        auth_tag.build_spec(),
      ],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_tenant",
          entity="d01_doc",
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="d01_doc", col="tenant"),
              @ontology.Expr::LitString("t1"),
            ),
          ),
        ),
      ],
      queries=[
        @ontology.QuerySpec::new(
          name="q_near_part_rel",
          entity="d01_doc",
          rel_filters=[
            @ontology.QueryRelFilter::RelExists(
              target_entity="d01_tag",
              target_fk_col="doc_id",
              root_ref_col="id",
              predicate=None,
            ),
          ],
          projections=[@ontology.project_field(d_title)],
          nearest=Some(
            @ontology.NearestSpec::new(
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
              limit=5,
              ann_k=15,
              partition_literal=Some(("tenant", "t1")),
            ),
          ),
        ),
      ],
    ),
  ])
  assert_eq(
    plan_rel_b2.compiled_query("q_near_part_rel").unwrap().nearest_mode,
    Some(@plan.NearestExecutionMode::AuthorizedExact),
  )

  // 3. Public table with explicit global L2 HNSW, queried with Cosine -> MUST be AuthorizedExact (Mode A),
  //    and MUST NOT synthesize a Cosine HNSW index; same metric L2 -> Mode B reusing declared index name!
  let plan_mismatch = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_d01_metric_mismatch",
      entities=[
        auth_doc.build_spec(vector_indexes=[
          @ontology.VectorIndexDecl::new(
            name="idx_d01_global_l2",
            vector_col="emb",
            metric=@ontology.VectorMetric::L2,
          ),
        ]),
      ],
      queries=[
        @ontology.QuerySpec::new(
          name="q_near_cos_mismatch",
          entity="d01_doc",
          projections=[@ontology.project_field(d_title)],
          nearest=Some(
            @ontology.NearestSpec::new(
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
              limit=5,
              ann_k=15,
            ),
          ),
        ),
        @ontology.QuerySpec::new(
          name="q_near_l2_match",
          entity="d01_doc",
          projections=[@ontology.project_field(d_title)],
          nearest=Some(
            @ontology.NearestSpec::new(
              vector_col="emb",
              metric=@ontology.VectorMetric::L2,
              limit=5,
              ann_k=15,
            ),
          ),
        ),
      ],
    ),
  ])
  assert_eq(
    plan_mismatch.compiled_query("q_near_cos_mismatch").unwrap().nearest_mode,
    Some(@plan.NearestExecutionMode::AuthorizedExact),
  )
  assert_eq(
    plan_mismatch.compiled_query("q_near_l2_match").unwrap().nearest_mode,
    Some(
      @plan.NearestExecutionMode::HnswApprox(
        index_name="idx_d01_global_l2",
        partition_where=None,
      ),
    ),
  )
  let mut cos_hnsw_cnt = 0
  let mut l2_hnsw_cnt = 0
  for idx in plan_mismatch.indexes() {
    if idx.entity == "d01_doc" {
      match idx.vector_metric {
        Some(@ontology.VectorMetric::Cosine) => cos_hnsw_cnt = cos_hnsw_cnt + 1
        Some(@ontology.VectorMetric::L2) => l2_hnsw_cnt = l2_hnsw_cnt + 1
        None => ()
      }
    }
  }
  assert_eq(cos_hnsw_cnt, 0)
  assert_eq(l2_hnsw_cnt, 1)

  // 4. Reverse mismatch: explicit global Cosine HNSW, queried with L2 -> AuthorizedExact (Mode A)
  let plan_mismatch_rev = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_d01_metric_mismatch_rev",
      entities=[
        auth_doc.build_spec(vector_indexes=[
          @ontology.VectorIndexDecl::new(
            name="idx_d01_global_cos",
            vector_col="emb",
            metric=@ontology.VectorMetric::Cosine,
          ),
        ]),
      ],
      queries=[
        @ontology.QuerySpec::new(
          name="q_near_l2_mismatch",
          entity="d01_doc",
          projections=[@ontology.project_field(d_title)],
          nearest=Some(
            @ontology.NearestSpec::new(
              vector_col="emb",
              metric=@ontology.VectorMetric::L2,
              limit=5,
              ann_k=15,
            ),
          ),
        ),
      ],
    ),
  ])
  assert_eq(
    plan_mismatch_rev.compiled_query("q_near_l2_mismatch").unwrap().nearest_mode,
    Some(@plan.NearestExecutionMode::AuthorizedExact),
  )
  for idx in plan_mismatch_rev.indexes() {
    if idx.entity == "d01_doc" &&
      idx.vector_metric == Some(@ontology.VectorMetric::L2) {
      fail(
        "unexpected synthesized L2 HNSW index on explicit Cosine-only entity",
      )
    }
  }

  // 5. Positive compat: zero declared HNSW on pure public unfiltered query -> Mode B + synthesized HNSW
  let plan_zero_decl = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_d01_zero_decl",
      entities=[auth_doc.build_spec()],
      queries=[
        @ontology.QuerySpec::new(
          name="q_near_auto",
          entity="d01_doc",
          projections=[@ontology.project_field(d_title)],
          nearest=Some(
            @ontology.NearestSpec::new(
              vector_col="emb",
              metric=@ontology.VectorMetric::Cosine,
              limit=5,
              ann_k=15,
            ),
          ),
        ),
      ],
    ),
  ])
  match plan_zero_decl.compiled_query("q_near_auto").unwrap().nearest_mode {
    Some(@plan.NearestExecutionMode::HnswApprox(partition_where=None, ..)) => ()
    _ =>
      fail(
        "expected pure public zero-declared-HNSW query to keep Mode B HnswApprox",
      )
  }
}
