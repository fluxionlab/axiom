///|
/// M-02 / S2.2 Real PostgreSQL 18.7 (`native` + `js`) comprehensive verification suite:
/// 1. Target-owned natural-key `KeyedProjection` (multi-source Z-Set confluence, layer-end net_delta
///    merge, PK stability across repeated projections / partial removals / net-zero transitions,
///    foreign-key referenceability, `|`/`\` & non-`Text` `Int64` keys, Mode C & Mode D parity).
/// 2. Mutable-pointer materialized `Lookup` with `(child_fk_col, parent_ref_col)`:
///    - Target write version-bump anchor (`parent_ref_col != "id"` + decoy PK immunity + non-`Text`
///      `Int64` key + `NULL` clear + zero-extra-SELECT `_new_ver` propagation);
///    - Independent post-DML ordered reverse refresh (`ORDER BY h."id" COLLATE "C" ASC FOR NO KEY
///      UPDATE OF h`, host `_version` bump + downstream `SameRowScalar` / `GroupAggregate`);
///    - Deferred-FK target-born-after-host layer-end reverse backfill.
/// 3. Risk `R-05` retirement concurrency & barrier stress tests (`max_connections <= 6`):
///    - Multi-table `|C_tbl| >= 2` forward cascade + bidirectional reverse `Lookup` barrier;
///    - Single-table self-referential `|C_tbl| == 1` `emp.mgr_id -> emp.name` `A <-> B` opposite-rename barrier;
///    - Four-connection mixed-isolation stress test (pointer switch + target update + `_GroupAnchor_`
///      late host + deferred-FK backfill + `Latest/Earliest`);
///    - All-member reader/writer advisory fairness gate (0 writer starvation, 0 `NOWAIT` bypass).
/// 4. `O(1)` SQL / `bound_param_count` / `normalized_sql_templates` invariance across `M in {1, 20, 1000}`
///    and high-cardinality (5,000+ rows) PG 18.7 `EXPLAIN (COSTS OFF)` `0 Seq Scan`.

///|
enum S22KpSrcA {
  Witness
}

///|
enum S22KpSrcB {
  Witness
}

///|
enum S22KpSummary {
  Witness
}

///|
enum S22KpConsumer {
  Witness
}

///|
enum S22KpProd {
  Witness
}

///|
enum S22KpProdView {
  Witness
}

///|
enum S22LkpTarget {
  Witness
}

///|
enum S22LkpHost {
  Witness
}

///|
enum S22LkpBucket {
  Witness
}

///|
enum S22LkpIntTarget {
  Witness
}

///|
enum S22LkpIntHost {
  Witness
}

///|
enum S22R5EntA {
  Witness
}

///|
enum S22R5EntB {
  Witness
}

///|
enum S22R5Emp {
  Witness
}

///|
enum S22R5MixTarget {
  Witness
}

///|
enum S22R5MixHost {
  Witness
}

///|
enum S22R5MixBucket {
  Witness
}

///|
enum S22R5MixNatHost {
  Witness
}

///|
enum S22R5MixNatItem {
  Witness
}

///|
enum S22R5MixDefParent {
  Witness
}

///|
enum S22R5MixDefChild {
  Witness
}

///|
fn s22_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn s22_assert_o1_snapshot_equal(
  label : String,
  base : @driver.SqlCountSnapshot,
  cur : @driver.SqlCountSnapshot,
) -> Unit {
  if cur.tx_attempts != 1 || cur.committed_tx != 1 {
    abort(
      "[\{label}] expected tx_attempts=1, committed_tx=1, got tx_attempts=\{cur.tx_attempts}, committed_tx=\{cur.committed_tx}",
    )
  }
  if cur.sql_count != base.sql_count {
    abort(
      "[\{label}] sql_count drifted: base=\{base.sql_count} vs cur=\{cur.sql_count}",
    )
  }
  if cur.max_bound_params_per_stmt != base.max_bound_params_per_stmt {
    abort(
      "[\{label}] max_bound_params_per_stmt drifted: base=\{base.max_bound_params_per_stmt} vs cur=\{cur.max_bound_params_per_stmt}",
    )
  }
  if cur.total_bound_params != base.total_bound_params {
    abort(
      "[\{label}] total_bound_params drifted: base=\{base.total_bound_params} vs cur=\{cur.total_bound_params}",
    )
  }
  if cur.normalized_sql_templates.length() !=
    base.normalized_sql_templates.length() {
    abort(
      "[\{label}] normalized_sql_templates length drifted: base=\{base.normalized_sql_templates.length()} vs cur=\{cur.normalized_sql_templates.length()}",
    )
  }
  for i = 0; i < base.normalized_sql_templates.length(); i = i + 1 {
    if cur.normalized_sql_templates[i] != base.normalized_sql_templates[i] {
      abort(
        "[\{label}] normalized template[\{i}] drifted:\nbase=\{base.normalized_sql_templates[i]}\ncur=\{cur.normalized_sql_templates[i]}",
      )
    }
  }
}

///|
fn build_s22_kp_plan() -> @plan.CompiledPlan raise @plan.PlanError {
  // Multi-source confluence KeyedProjection:
  // `kp_src_a` + `kp_src_b` -> `kp_summary` on natural key `(tenant: Text, bucket: Int64)`
  let (auth_a, _ent_a, (a_tenant, a_bkt, a_qty, a_dec, a_batch, a_st)) = @ontology.define_entity(
    S22KpSrcA::Witness,
    "kp_src_a",
    fn(m) {
      (
        m.fact_string("tenant"),
        m.fact_int("bucket"),
        m.registered_int("qty"),
        m.registered_decimal("amt", precision=18, scale=2),
        m.registered_string("batch_tag"),
        m.state_col("state", states=["active", "inactive"], initial_states=[
          "active", "inactive",
        ]),
      )
    },
  )
  let (auth_b, _ent_b, (b_tenant, b_bkt, b_qty, b_dec, b_batch, b_st)) = @ontology.define_entity(
    S22KpSrcB::Witness,
    "kp_src_b",
    fn(m) {
      (
        m.fact_string("tenant"),
        m.fact_int("bucket"),
        m.registered_int("qty"),
        m.registered_decimal("amt", precision=18, scale=2),
        m.registered_string("batch_tag"),
        m.state_col("state", states=["active", "inactive"], initial_states=[
          "active", "inactive",
        ]),
      )
    },
  )
  let (auth_s, ent_s, (_s_tenant, _s_bkt, s_cnt, s_qty, s_dec, s_dbl, s_tag_pfx)
  ) = @ontology.define_entity(S22KpSummary::Witness, "kp_summary", fn(m) {
    (
      m.fact_string("tenant"),
      m.fact_int("bucket"),
      m.derived_int("cnt"),
      m.derived_int("total_qty"),
      m.derived_decimal("total_amt", precision=18, scale=2),
      m.derived_int("doubled_qty"),
      m.derived_string("tag_pfx", nullable=true),
    )
  })
  let (auth_c, _ent_c, (c_sum_id, c_note)) = @ontology.define_entity(
    S22KpConsumer::Witness,
    "kp_consumer",
    fn(m) { (m.fact_ref(ent_s, "summary_id"), m.fact_string("note")) },
  )

  // FD-2 (`ImmediateImmutable` unique key) reducer=None projection: `kp_prod` -> `kp_prod_view`
  let (auth_p, _ent_p, (p_sku, p_lbl, p_st)) = @ontology.define_entity(
    S22KpProd::Witness,
    "kp_prod",
    fn(m) {
      (
        m.fact_string("sku"),
        m.registered_string("label"),
        m.state_col("state", states=["active", "archived"], initial_states=[
          "active",
        ]),
      )
    },
  )
  let (auth_pv, _ent_pv, (_pv_sku, pv_lbl, pv_pfx)) = @ontology.define_entity(
    S22KpProdView::Witness,
    "kp_prod_view",
    fn(m) {
      (
        m.fact_string("sku"),
        m.derived_string("lbl", nullable=true),
        m.derived_string("pfx", nullable=true),
      )
    },
  )

  let flt_a = @ontology.Expr::Binary(
    @ontology.BinaryOp::Eq,
    @ontology.field_expr(a_st),
    @ontology.Expr::LitString("active"),
  )
  let flt_b = @ontology.Expr::Binary(
    @ontology.BinaryOp::Eq,
    @ontology.field_expr(b_st),
    @ontology.Expr::LitString("active"),
  )
  let flt_p = @ontology.Expr::Binary(
    @ontology.BinaryOp::Eq,
    @ontology.field_expr(p_st),
    @ontology.Expr::LitString("active"),
  )
  let keys_ab = ReadOnlyArray::from_array(["tenant", "bucket"])

  let s_spec = auth_s.build_spec(derived=[
    auth_s.define_derived(
      s_cnt,
      @ontology.DerivedDef::keyed_projection(
        source_entity="kp_src_a",
        key_cols=keys_ab,
        value_expr=@ontology.Expr::LitInt(0L),
        reducer=Some(@ontology.ProjectionReducer::Count),
        filter=Some(flt_a),
        extra_sources=ReadOnlyArray::from_array([
          @ontology.KeyedProjectionSource::new(
            source_entity="kp_src_b",
            key_cols=keys_ab,
            value_expr=@ontology.Expr::LitInt(0L),
            reducer=Some(@ontology.ProjectionReducer::Count),
            filter=Some(flt_b),
          ),
        ]),
      ),
    ),
    auth_s.define_derived(
      s_qty,
      @ontology.DerivedDef::keyed_projection(
        source_entity="kp_src_a",
        key_cols=keys_ab,
        value_expr=@ontology.Expr::LitInt(0L),
        reducer=Some(
          @ontology.ProjectionReducer::Sum(@ontology.field_expr(a_qty)),
        ),
        filter=Some(flt_a),
        extra_sources=ReadOnlyArray::from_array([
          @ontology.KeyedProjectionSource::new(
            source_entity="kp_src_b",
            key_cols=keys_ab,
            value_expr=@ontology.Expr::LitInt(0L),
            reducer=Some(
              @ontology.ProjectionReducer::Sum(@ontology.field_expr(b_qty)),
            ),
            filter=Some(flt_b),
          ),
        ]),
      ),
    ),
    auth_s.define_derived(
      s_dec,
      @ontology.DerivedDef::keyed_projection(
        source_entity="kp_src_a",
        key_cols=keys_ab,
        value_expr=@ontology.Expr::LitInt(0L),
        reducer=Some(
          @ontology.ProjectionReducer::Sum(@ontology.field_expr(a_dec)),
        ),
        filter=Some(flt_a),
        extra_sources=ReadOnlyArray::from_array([
          @ontology.KeyedProjectionSource::new(
            source_entity="kp_src_b",
            key_cols=keys_ab,
            value_expr=@ontology.Expr::LitInt(0L),
            reducer=Some(
              @ontology.ProjectionReducer::Sum(@ontology.field_expr(b_dec)),
            ),
            filter=Some(flt_b),
          ),
        ]),
      ),
    ),
    auth_s.define_derived(
      s_tag_pfx,
      @ontology.DerivedDef::keyed_projection(
        source_entity="kp_src_a",
        key_cols=keys_ab,
        value_expr=@ontology.Expr::Unary(
          @ontology.UnaryOp::Substring(start=0, length=4),
          @ontology.field_expr(a_tenant),
        ),
        reducer=None,
        filter=Some(flt_a),
        extra_sources=ReadOnlyArray::from_array([
          @ontology.KeyedProjectionSource::new(
            source_entity="kp_src_b",
            key_cols=keys_ab,
            value_expr=@ontology.Expr::Unary(
              @ontology.UnaryOp::Substring(start=0, length=4),
              @ontology.field_expr(b_tenant),
            ),
            reducer=None,
            filter=Some(flt_b),
          ),
        ]),
      ),
    ),
    auth_s.define_derived(
      s_dbl,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Mul,
          @ontology.field_expr(s_qty),
          @ontology.Expr::LitInt(2L),
        ),
      ),
    ),
  ])

  let p_spec = auth_p.build_spec(uniques=[
    @ontology.UniqueConstraint::UniqueCols(
      name="uq_kp_prod_sku",
      cols=ReadOnlyArray::from_array(["sku"]),
    ),
  ])
  let pv_spec = auth_pv.build_spec(derived=[
    auth_pv.define_derived(
      pv_lbl,
      @ontology.DerivedDef::keyed_projection(
        source_entity="kp_prod",
        key_cols=ReadOnlyArray::from_array(["sku"]),
        value_expr=@ontology.field_expr(p_lbl),
        reducer=None,
        filter=Some(flt_p),
      ),
    ),
    auth_pv.define_derived(
      pv_pfx,
      @ontology.DerivedDef::keyed_projection(
        source_entity="kp_prod",
        key_cols=ReadOnlyArray::from_array(["sku"]),
        value_expr=@ontology.Expr::Unary(
          @ontology.UnaryOp::Substring(start=0, length=3),
          @ontology.field_expr(p_sku),
        ),
        reducer=None,
        filter=Some(flt_p),
      ),
    ),
  ])

  let b_add_a = auth_a.export_birth(
    "add_a",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_a, a_tenant, @ontology.Expr::ArgField("tenant")),
      @ontology.birth_set(auth_a, a_bkt, @ontology.Expr::ArgField("bucket")),
      @ontology.birth_set(auth_a, a_qty, @ontology.Expr::ArgField("qty")),
      @ontology.birth_set(auth_a, a_dec, @ontology.Expr::ArgField("amt")),
      @ontology.birth_set(auth_a, a_batch, @ontology.Expr::ArgField("batch")),
      @ontology.birth_state(auth_a, a_st, "active"),
    ]),
  )
  let b_add_b = auth_b.export_birth(
    "add_b",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_b, b_tenant, @ontology.Expr::ArgField("tenant")),
      @ontology.birth_set(auth_b, b_bkt, @ontology.Expr::ArgField("bucket")),
      @ontology.birth_set(auth_b, b_qty, @ontology.Expr::ArgField("qty")),
      @ontology.birth_set(auth_b, b_dec, @ontology.Expr::ArgField("amt")),
      @ontology.birth_set(auth_b, b_batch, @ontology.Expr::ArgField("batch")),
      @ontology.birth_state(auth_b, b_st, "active"),
    ]),
  )
  let t_deact_a = auth_a.export_transition(
    "deact_a",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_a, a_st, "inactive")]),
  )
  let t_deact_b = auth_b.export_transition(
    "deact_b",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_b, b_st, "inactive")]),
  )
  let t_upd_a_qty = auth_a.export_transition(
    "upd_a_qty",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_a, a_qty, @ontology.Expr::Param("new_qty")),
      @ontology.patch_set(auth_a, a_dec, @ontology.Expr::Param("new_amt")),
    ]),
  )
  // Mode D colliding fold action on `kp_src_a` (reads `kp_summary.total_qty` inside body -> forces FoldOp!)
  let t_fold_bump_a = auth_a.export_transition(
    "fold_bump_a",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        auth_a,
        a_qty,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.field_expr(a_qty),
          @ontology.Expr::ArgField("delta"),
        ),
      ),
      @ontology.patch_set(
        auth_a,
        a_dec,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.field_expr(a_dec),
          @ontology.Expr::ArgField("dec_delta"),
        ),
      ),
    ]),
  )
  let b_add_cons = auth_c.export_birth(
    "add_cons",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_c, c_sum_id, @ontology.Expr::Param("summary_id")),
      @ontology.birth_set(auth_c, c_note, @ontology.Expr::Param("note")),
    ]),
  )
  let b_add_prod = auth_p.export_birth(
    "add_prod",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_p, p_sku, @ontology.Expr::Param("sku")),
      @ontology.birth_set(auth_p, p_lbl, @ontology.Expr::Param("label")),
      @ontology.birth_state(auth_p, p_st, "active"),
    ]),
  )
  let t_upd_prod = auth_p.export_transition(
    "upd_prod",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_p, p_lbl, @ontology.Expr::Param("label")),
    ]),
  )
  let t_arch_prod = auth_p.export_transition(
    "arch_prod",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_p, p_st, "archived")]),
  )

  @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s22_kp",
      entities=[
        auth_a.build_spec(),
        auth_b.build_spec(),
        s_spec,
        auth_c.build_spec(),
        p_spec,
        pv_spec,
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "add_a_batch",
          actions=[
            @ontology.bind_birth_action(
              "act_add_a",
              b_add_a,
              id_expr=@ontology.Expr::ArgField("id"),
              is_batch=true,
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="kp_summary"),
        ),
        @ontology.InteractionDecl::new(
          "add_b_batch",
          actions=[
            @ontology.bind_birth_action(
              "act_add_b",
              b_add_b,
              id_expr=@ontology.Expr::ArgField("id"),
              is_batch=true,
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="kp_summary"),
        ),
        @ontology.InteractionDecl::new(
          "deact_a_by_batch",
          params=[s22_param("batch", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "act_deact_a",
              t_deact_a,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="batch_tag",
                scalar=@ontology.ScalarRef::ParamScalar("batch"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "deact_b_by_batch",
          params=[s22_param("batch", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "act_deact_b",
              t_deact_b,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="batch_tag",
                scalar=@ontology.ScalarRef::ParamScalar("batch"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        // Multi-source same-layer confluence: deactivate `kp_src_a` (-1) AND insert `kp_src_b` (+1) in ONE layer!
        @ontology.InteractionDecl::new(
          "swap_a_to_b_same_layer",
          params=[s22_param("batch", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "act_swap_deact_a",
              t_deact_a,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="batch_tag",
                scalar=@ontology.ScalarRef::ParamScalar("batch"),
                extra_filter=None,
              ),
              binding_ordinal=0,
            ),
            @ontology.bind_birth_action(
              "act_swap_add_b",
              b_add_b,
              id_expr=@ontology.Expr::ArgField("id"),
              is_batch=true,
              binding_ordinal=1,
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "upd_a_one",
          params=[
            s22_param("aid", @ontology.ColumnValueType::Text),
            s22_param("new_qty", @ontology.ColumnValueType::Int64),
            s22_param(
              "new_amt",
              @ontology.ColumnValueType::Decimal(precision=18, scale=2),
            ),
          ],
          actions=[
            @ontology.bind_action(
              "act_upd_a",
              t_upd_a_qty,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("aid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        // Colliding batch fold (Mode D) on `kp_src_a` updating same row twice in canonical payload order
        @ontology.InteractionDecl::new(
          "fold_bump_a_batch",
          params=[s22_param("aid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "act_fold_bump_a",
              t_fold_bump_a,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("aid"),
                extra_filter=None,
              ),
              is_batch=true,
              order=Some(
                @ontology.OrderSpec::ArgOrder(
                  expr=@ontology.Expr::ArgField("seq"),
                ),
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "add_consumer",
          params=[
            s22_param("cid", @ontology.ColumnValueType::Text),
            s22_param("summary_id", @ontology.ColumnValueType::Text),
            s22_param("note", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_add_cons",
              b_add_cons,
              id_expr=@ontology.Expr::Param("cid"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "add_prod",
          params=[
            s22_param("pid", @ontology.ColumnValueType::Text),
            s22_param("sku", @ontology.ColumnValueType::Text),
            s22_param("label", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_add_prod",
              b_add_prod,
              id_expr=@ontology.Expr::Param("pid"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "upd_prod",
          params=[
            s22_param("pid", @ontology.ColumnValueType::Text),
            s22_param("label", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "act_upd_prod",
              t_upd_prod,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("pid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "arch_prod",
          params=[s22_param("pid", @ontology.ColumnValueType::Text)],
          actions=[
            @ontology.bind_action(
              "act_arch_prod",
              t_arch_prod,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("pid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
    ),
  ])
}

///|
/// Test 1: Target-owned `KeyedProjection` multi-source confluence, layer-end net-delta merge,
/// PK stability (repeated projections, partial removals, same-layer net-zero transition, FK refs),
/// `|`/`\` & `Int64` keys, FD-2 `reducer=None`, and Mode C vs Mode D (`eval.mbt`) parity.
async test "m02_s22_01_kp_confluence_pk_stability_mode_c_d_parity" {
  @driver.with_isolated_pg_db("s22_01_kp", max_connections=4, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let cnt_drv = @driver.CountingDriver::new(pg)
    let drv : &@driver.DatabaseDriver = cnt_drv
    let plan = build_s22_kp_plan()
    let eng = @engine.Engine::open(drv, plan)

    let tricky_tenant = "org|a\\b\"1"
    let bkt : Int64 = 42L

    // 1. Insert 2 rows into `kp_src_a` for `(tricky_tenant, 42)` -> creates 1 `kp_summary` row
    cnt_drv.reset()
    let r1 = eng.dispatch(
      "add_a_batch",
      input=@engine.DispatchInput::new(
        batch_items=Map([
          (
            "act_add_a",
            [
              Map([
                ("id", @driver.SqlValue::Text("a1")),
                ("tenant", @driver.SqlValue::Text(tricky_tenant)),
                ("bucket", @driver.SqlValue::Int(bkt)),
                ("qty", @driver.SqlValue::Int(10L)),
                (
                  "amt",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(1050),
                    scale=2,
                  ),
                ),
                ("batch", @driver.SqlValue::Text("ba1")),
              ]),
              Map([
                ("id", @driver.SqlValue::Text("a2")),
                ("tenant", @driver.SqlValue::Text(tricky_tenant)),
                ("bucket", @driver.SqlValue::Int(bkt)),
                ("qty", @driver.SqlValue::Int(5L)),
                (
                  "amt",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(225),
                    scale=2,
                  ),
                ),
                ("batch", @driver.SqlValue::Text("ba2")),
              ]),
            ],
          ),
        ]),
      ),
    )
    // Verify UpdatedVersion("kp_summary") propagated with ZERO extra SELECT!
    match r1.outcome {
      @engine.DispatchOutcome::UpdatedVersion(entity="kp_summary", version~) =>
        assert_eq(version, 1L)
      _ => fail("expected UpdatedVersion(kp_summary, 1)")
    }
    let s1 = cnt_drv.snapshot()
    for tmpl in s1.normalized_sql_templates {
      assert_false(tmpl.contains("COALESCE(MAX"))
    }

    let rows1 = eng.read_table("kp_summary")
    assert_eq(rows1.length(), 1)
    let stable_pk = s21_row_str(rows1[0], "id")
    assert_true(stable_pk.has_prefix("kp:"))
    assert_eq(s21_row_str(rows1[0], "tenant"), tricky_tenant)
    assert_eq(s21_row_int(rows1[0], "bucket"), 42L)
    assert_eq(s21_row_int(rows1[0], "cnt"), 2L)
    assert_eq(s21_row_int(rows1[0], "total_qty"), 15L)
    assert_eq(s21_row_str(rows1[0], "total_amt"), "12.75")
    assert_eq(s21_row_int(rows1[0], "doubled_qty"), 30L)
    assert_eq(s21_row_str(rows1[0], "tag_pfx"), "org|")
    assert_eq(s21_row_int(rows1[0], "_kp_multiplicity"), 8L) // 2 rows * 4 KP columns

    // 2. Attach a foreign-key consumer `kp_consumer` referencing `kp_summary(id)`!
    let _ = eng.dispatch(
      "add_consumer",
      input=@engine.DispatchInput::new(
        params=Map([
          ("cid", @driver.SqlValue::Text("c1")),
          ("summary_id", @driver.SqlValue::Text(stable_pk)),
          ("note", @driver.SqlValue::Text("fk-pinned")),
        ]),
      ),
    )

    // 3. Partial deactivation of `a2` (`batch="ba2"`): PK MUST stay identical & FK intact!
    let _ = eng.dispatch(
      "deact_a_by_batch",
      input=@engine.DispatchInput::new(
        params=Map([("batch", @driver.SqlValue::Text("ba2"))]),
      ),
    )
    let rows2 = eng.read_table("kp_summary")
    assert_eq(rows2.length(), 1)
    assert_eq(s21_row_str(rows2[0], "id"), stable_pk)
    assert_eq(s21_row_int(rows2[0], "cnt"), 1L)
    assert_eq(s21_row_int(rows2[0], "total_qty"), 10L)
    assert_eq(s21_row_str(rows2[0], "total_amt"), "10.50")
    assert_eq(s21_row_int(rows2[0], "doubled_qty"), 20L)

    // 4. Same-layer multi-source net-zero transition:
    //    `kp_src_a` deactivates `a1` (`-1`) while `kp_src_b` inserts `b1` (`+1`) for the SAME key!
    //    Because zero-mult deletion runs at layer-end AFTER both sources merge, `stable_pk` MUST NOT drift
    //    and `kp_consumer`'s FK MUST commit without violation!
    let _ = eng.dispatch(
      "swap_a_to_b_same_layer",
      input=@engine.DispatchInput::new(
        params=Map([("batch", @driver.SqlValue::Text("ba1"))]),
        batch_items=Map([
          (
            "act_swap_add_b",
            [
              Map([
                ("id", @driver.SqlValue::Text("b1")),
                ("tenant", @driver.SqlValue::Text(tricky_tenant)),
                ("bucket", @driver.SqlValue::Int(bkt)),
                ("qty", @driver.SqlValue::Int(25L)),
                (
                  "amt",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(3000),
                    scale=2,
                  ),
                ),
                ("batch", @driver.SqlValue::Text("bb1")),
              ]),
            ],
          ),
        ]),
      ),
    )
    let rows3 = eng.read_table("kp_summary")
    assert_eq(rows3.length(), 1)
    assert_eq(s21_row_str(rows3[0], "id"), stable_pk)
    assert_eq(s21_row_int(rows3[0], "cnt"), 1L)
    assert_eq(s21_row_int(rows3[0], "total_qty"), 25L)
    assert_eq(s21_row_str(rows3[0], "total_amt"), "30.00")
    assert_eq(s21_row_int(rows3[0], "doubled_qty"), 50L)

    // 5. Mode D parity (`fold_bump_a_batch` forces Mode D FoldOp + `eval.mbt` + `execute_kp_layer_merge_in_tx`):
    //    Insert `a3` on a second key `("mode_d|k\\2", 7)`, then fold-bump it twice in one batch!
    let _ = eng.dispatch(
      "add_a_batch",
      input=@engine.DispatchInput::new(
        batch_items=Map([
          (
            "act_add_a",
            [
              Map([
                ("id", @driver.SqlValue::Text("a3")),
                ("tenant", @driver.SqlValue::Text("mode_d|k\\2")),
                ("bucket", @driver.SqlValue::Int(7L)),
                ("qty", @driver.SqlValue::Int(10L)),
                (
                  "amt",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(100),
                    scale=2,
                  ),
                ),
                ("batch", @driver.SqlValue::Text("ba3")),
              ]),
            ],
          ),
        ]),
      ),
    )
    let rows_before_d = eng.read_table("kp_summary")
    assert_eq(rows_before_d.length(), 2)
    let mut md_pk = ""
    for r in rows_before_d {
      if s21_row_str(r, "tenant") == "mode_d|k\\2" {
        md_pk = s21_row_str(r, "id")
      }
    }
    assert_true(md_pk.has_prefix("kp:"))

    let _ = eng.dispatch(
      "fold_bump_a_batch",
      input=@engine.DispatchInput::new(
        params=Map([("aid", @driver.SqlValue::Text("a3"))]),
        batch_items=Map([
          (
            "act_fold_bump_a",
            [
              Map([
                ("seq", @driver.SqlValue::Int(1L)),
                ("delta", @driver.SqlValue::Int(4L)),
                (
                  "dec_delta",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(250),
                    scale=2,
                  ),
                ),
              ]),
              Map([
                ("seq", @driver.SqlValue::Int(2L)),
                ("delta", @driver.SqlValue::Int(6L)),
                (
                  "dec_delta",
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(175),
                    scale=2,
                  ),
                ),
              ]),
            ],
          ),
        ]),
      ),
    )
    let r_md = s21_find_row(eng.read_table("kp_summary"), md_pk)
    assert_eq(s21_row_int(r_md, "cnt"), 1L)
    assert_eq(s21_row_int(r_md, "total_qty"), 20L)
    assert_eq(s21_row_str(r_md, "total_amt"), "5.25")
    assert_eq(s21_row_int(r_md, "doubled_qty"), 40L)

    // Deactivate `a3` -> drops to multiplicity 0 and is cleanly deleted from `kp_summary`!
    let _ = eng.dispatch(
      "deact_a_by_batch",
      input=@engine.DispatchInput::new(
        params=Map([("batch", @driver.SqlValue::Text("ba3"))]),
      ),
    )
    let rows_after_del = eng.read_table("kp_summary")
    assert_eq(rows_after_del.length(), 1)
    assert_eq(s21_row_str(rows_after_del[0], "id"), stable_pk)

    // 6. FD-2 (`ImmediateImmutable` unique key) `reducer=None` projection lifecycle:
    let _ = eng.dispatch(
      "add_prod",
      input=@engine.DispatchInput::new(
        params=Map([
          ("pid", @driver.SqlValue::Text("p1")),
          ("sku", @driver.SqlValue::Text("SKU-99")),
          ("label", @driver.SqlValue::Text("Alpha")),
        ]),
      ),
    )
    let pv1 = eng.read_table("kp_prod_view")
    assert_eq(pv1.length(), 1)
    let pv_pk = s21_row_str(pv1[0], "id")
    assert_eq(s21_row_str(pv1[0], "sku"), "SKU-99")
    assert_eq(s21_row_str(pv1[0], "lbl"), "Alpha")
    assert_eq(s21_row_str(pv1[0], "pfx"), "SKU")

    let _ = eng.dispatch(
      "upd_prod",
      input=@engine.DispatchInput::new(
        params=Map([
          ("pid", @driver.SqlValue::Text("p1")),
          ("label", @driver.SqlValue::Text("Beta")),
        ]),
      ),
    )
    let pv2 = eng.read_table("kp_prod_view")
    assert_eq(pv2.length(), 1)
    assert_eq(s21_row_str(pv2[0], "id"), pv_pk)
    assert_eq(s21_row_str(pv2[0], "lbl"), "Beta")
    assert_eq(s21_row_str(pv2[0], "pfx"), "SKU")

    let _ = eng.dispatch(
      "arch_prod",
      input=@engine.DispatchInput::new(
        params=Map([("pid", @driver.SqlValue::Text("p1"))]),
      ),
    )
    assert_eq(eng.read_table("kp_prod_view").length(), 0)
  })
}

///|
fn build_s22_lookup_plan() -> @plan.CompiledPlan raise @plan.PlanError {
  // Non-PK Text `parent_ref_col = "code"` with downstream SameRowScalar + GroupAggregate + Deferred FK backfill
  let (auth_t, ent_t, (_t_code, t_lbl, t_val)) = @ontology.define_entity(
    S22LkpTarget::Witness,
    "lkp_target",
    fn(m) {
      (
        m.fact_string("code"),
        m.registered_string("label"),
        m.registered_int("val"),
      )
    },
  )
  let (auth_b, ent_b, (_b_name, b_sum_mat)) = @ontology.define_entity(
    S22LkpBucket::Witness,
    "lkp_bucket",
    fn(m) { (m.fact_string("name"), m.derived_int("sum_mat_val")) },
  )
  let (
    auth_h,
    _ent_h,
    (h_bkt, h_tcode, h_batch, h_mat_lbl, h_mat_val, h_dbl_val),
  ) = @ontology.define_entity(S22LkpHost::Witness, "lkp_host", fn(m) {
    (
      m.fact_ref(ent_b, "bucket_id"),
      m.registered_ref(
        ent_t,
        "target_code",
        parent_ref_col="code",
        nullable=true,
      ),
      m.registered_string("batch_tag"),
      m.derived_string("mat_label", nullable=true),
      m.derived_int("mat_val", nullable=true),
      m.derived_int("doubled_val", nullable=true),
    )
  })

  // Non-Text Int64 `parent_ref_col = "code_num"` Lookup pair
  let (auth_it, _ent_it, (_it_num, it_name)) = @ontology.define_entity(
    S22LkpIntTarget::Witness,
    "lkp_int_target",
    fn(m) { (m.fact_int("code_num"), m.registered_string("name")) },
  )
  let (auth_ih, _ent_ih, (ih_num, ih_mat_name)) = @ontology.define_entity(
    S22LkpIntHost::Witness,
    "lkp_int_host",
    fn(m) {
      (
        m.registered_int("target_num", nullable=true),
        m.derived_string("mat_name", nullable=true),
      )
    },
  )

  let t_spec = auth_t.build_spec(uniques=[
    @ontology.UniqueConstraint::UniqueCols(
      name="uq_lkp_target_code",
      cols=ReadOnlyArray::from_array(["code"]),
    ),
  ])
  let h_spec = auth_h.build_spec(derived=[
    auth_h.define_derived(
      h_mat_lbl,
      @ontology.DerivedDef::Lookup(
        pointer_fk=@ontology.FkPair::new("target_code", parent_ref_col="code"),
        target_entity="lkp_target",
        target_col="label",
      ),
    ),
    auth_h.define_derived(
      h_mat_val,
      @ontology.DerivedDef::Lookup(
        pointer_fk=@ontology.FkPair::new("target_code", parent_ref_col="code"),
        target_entity="lkp_target",
        target_col="val",
      ),
    ),
    auth_h.define_derived(
      h_dbl_val,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Mul,
          @ontology.field_expr(h_mat_val),
          @ontology.Expr::LitInt(2L),
        ),
      ),
    ),
  ])
  let b_spec = auth_b.build_spec(derived=[
    auth_b.define_derived(
      b_sum_mat,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="lkp_host",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("bucket_id"),
        ]),
        agg=@ontology.AggOp::Sum(@ontology.field_expr(h_mat_val)),
        filter=None,
      ),
    ),
  ])
  let it_spec = auth_it.build_spec(uniques=[
    @ontology.UniqueConstraint::UniqueCols(
      name="uq_lkp_int_num",
      cols=ReadOnlyArray::from_array(["code_num"]),
    ),
  ])
  let ih_spec = auth_ih.build_spec(
    foreign_keys=[
      {
        name: "fk_lkp_int_host_target",
        child_fk_col: "target_num",
        target_entity: "lkp_int_target",
        parent_ref_col: "code_num",
      },
    ],
    derived=[
      auth_ih.define_derived(
        ih_mat_name,
        @ontology.DerivedDef::Lookup(
          pointer_fk=@ontology.FkPair::new(
            "target_num",
            parent_ref_col="code_num",
          ),
          target_entity="lkp_int_target",
          target_col="name",
        ),
      ),
    ],
  )

  let b_bucket = auth_b.export_birth(
    "b_bucket",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_b, _b_name, @ontology.Expr::Param("name")),
    ]),
  )
  let b_target = auth_t.export_birth(
    "b_target",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_t, _t_code, @ontology.Expr::Param("code")),
      @ontology.birth_set(auth_t, t_lbl, @ontology.Expr::Param("label")),
      @ontology.birth_set(auth_t, t_val, @ontology.Expr::Param("val")),
    ]),
  )
  let b_host = auth_h.export_birth(
    "b_host",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_h, h_bkt, @ontology.Expr::Param("bucket_id")),
      @ontology.birth_set(auth_h, h_tcode, @ontology.Expr::Param("target_code")),
      @ontology.birth_set(auth_h, h_batch, @ontology.Expr::Param("batch")),
    ]),
  )
  let t_switch = auth_h.export_transition(
    "t_switch",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_h, h_tcode, @ontology.Expr::Param("target_code")),
    ]),
  )
  let t_upd_target = auth_t.export_transition(
    "t_upd_target",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_t, t_lbl, @ontology.Expr::Param("label")),
      @ontology.patch_set(auth_t, t_val, @ontology.Expr::Param("val")),
    ]),
  )
  let b_int_t = auth_it.export_birth(
    "b_int_t",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_it, _it_num, @ontology.Expr::Param("code_num")),
      @ontology.birth_set(auth_it, it_name, @ontology.Expr::Param("name")),
    ]),
  )
  let b_int_h = auth_ih.export_birth(
    "b_int_h",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_ih, ih_num, @ontology.Expr::Param("target_num")),
    ]),
  )
  let t_switch_int = auth_ih.export_transition(
    "t_switch_int",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_ih, ih_num, @ontology.Expr::Param("target_num")),
    ]),
  )
  let t_upd_int_t = auth_it.export_transition(
    "t_upd_int_t",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_it, it_name, @ontology.Expr::Param("name")),
    ]),
  )

  @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s22_lkp",
      entities=[t_spec, b_spec, h_spec, it_spec, ih_spec],
      interactions=[
        @ontology.InteractionDecl::new(
          "create_bucket",
          params=[
            s22_param("bid", @ontology.ColumnValueType::Text),
            s22_param("name", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_cb",
              b_bucket,
              id_expr=@ontology.Expr::Param("bid"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "create_target",
          params=[
            s22_param("tid", @ontology.ColumnValueType::Text),
            s22_param("code", @ontology.ColumnValueType::Text),
            s22_param("label", @ontology.ColumnValueType::Text),
            s22_param("val", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_ct",
              b_target,
              id_expr=@ontology.Expr::Param("tid"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "create_host",
          params=[
            s22_param("hid", @ontology.ColumnValueType::Text),
            s22_param("bucket_id", @ontology.ColumnValueType::Text),
            s22_param(
              "target_code",
              @ontology.ColumnValueType::Text,
              required=false,
            ),
            s22_param("batch", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_ch",
              b_host,
              id_expr=@ontology.Expr::Param("hid"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="lkp_target"),
        ),
        @ontology.InteractionDecl::new(
          "switch_host_ptr",
          params=[
            s22_param("hid", @ontology.ColumnValueType::Text),
            s22_param(
              "target_code",
              @ontology.ColumnValueType::Text,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_action(
              "act_sw",
              t_switch,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("hid"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="lkp_target"),
        ),
        @ontology.InteractionDecl::new(
          "update_target",
          params=[
            s22_param("tid", @ontology.ColumnValueType::Text),
            s22_param("label", @ontology.ColumnValueType::Text),
            s22_param("val", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_action(
              "act_ut",
              t_upd_target,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("tid"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="lkp_host"),
        ),
        // Deferred FK: Host born BEFORE Target in the same transaction!
        @ontology.InteractionDecl::new(
          "create_host_then_target_same_tx",
          params=[
            s22_param("hid", @ontology.ColumnValueType::Text),
            s22_param("bucket_id", @ontology.ColumnValueType::Text),
            s22_param("tid", @ontology.ColumnValueType::Text),
            s22_param("code", @ontology.ColumnValueType::Text),
            s22_param("label", @ontology.ColumnValueType::Text),
            s22_param("val", @ontology.ColumnValueType::Int64),
            s22_param("batch", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_def_h",
              auth_h.export_birth(
                "b_host_def",
                body=@ontology.patch_stmt([
                  @ontology.birth_set(
                    auth_h,
                    h_bkt,
                    @ontology.Expr::Param("bucket_id"),
                  ),
                  @ontology.birth_set(
                    auth_h,
                    h_tcode,
                    @ontology.Expr::Param("code"),
                  ),
                  @ontology.birth_set(
                    auth_h,
                    h_batch,
                    @ontology.Expr::Param("batch"),
                  ),
                ]),
              ),
              id_expr=@ontology.Expr::Param("hid"),
              binding_ordinal=0,
            ),
            @ontology.bind_birth_action(
              "act_def_t",
              b_target,
              id_expr=@ontology.Expr::Param("tid"),
              binding_ordinal=1,
            ),
          ],
        ),
        // Int64 non-Text `parent_ref_col = "code_num"` interactions
        @ontology.InteractionDecl::new(
          "create_int_target",
          params=[
            s22_param("tid", @ontology.ColumnValueType::Text),
            s22_param("code_num", @ontology.ColumnValueType::Int64),
            s22_param("name", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_cit",
              b_int_t,
              id_expr=@ontology.Expr::Param("tid"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "create_int_host",
          params=[
            s22_param("hid", @ontology.ColumnValueType::Text),
            s22_param(
              "target_num",
              @ontology.ColumnValueType::Int64,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_cih",
              b_int_h,
              id_expr=@ontology.Expr::Param("hid"),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="lkp_int_target"),
        ),
        @ontology.InteractionDecl::new(
          "switch_int_host",
          params=[
            s22_param("hid", @ontology.ColumnValueType::Text),
            s22_param(
              "target_num",
              @ontology.ColumnValueType::Int64,
              required=false,
            ),
          ],
          actions=[
            @ontology.bind_action(
              "act_sih",
              t_switch_int,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("hid"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="lkp_int_target"),
        ),
        @ontology.InteractionDecl::new(
          "update_int_target",
          params=[
            s22_param("tid", @ontology.ColumnValueType::Text),
            s22_param("name", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "act_uit",
              t_upd_int_t,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("tid"),
                extra_filter=None,
              ),
            ),
          ],
          outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="lkp_int_host"),
        ),
      ],
    ),
  ])
}

///|
/// Test 2: Mutable-pointer `Lookup` with `(child_fk_col, parent_ref_col)` —
/// decoy PK immunity, non-`Text` `Int64` ref col, target write version-bump anchor
/// (zero extra SELECT), NULL pointer clear, ordered reverse refresh with host `_version` bump +
/// downstream `SameRowScalar` & `GroupAggregate`, and deferred-FK target-born-after-host backfill.
async test "m02_s22_02_lookup_anchor_decoy_null_backfill_and_downstream" {
  @driver.with_isolated_pg_db("s22_02_lkp", max_connections=4, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let cnt_drv = @driver.CountingDriver::new(pg)
    let drv : &@driver.DatabaseDriver = cnt_drv
    let plan = build_s22_lookup_plan()
    let eng = @engine.Engine::open(drv, plan)

    // Verify SCC gate is automatically synthesized for `lkp_target <-> lkp_host`!
    assert_true(
      plan.interaction("create_host").unwrap().required_scc_gates.length() >= 1,
    )
    assert_true(
      plan.interaction("update_target").unwrap().required_scc_gates.length() >=
      1,
    )

    let _ = eng.dispatch(
      "create_bucket",
      input=@engine.DispatchInput::new(
        params=Map([
          ("bid", @driver.SqlValue::Text("b1")),
          ("name", @driver.SqlValue::Text("Main")),
        ]),
      ),
    )
    // Seed DECOY primary key row `id="VIP", code="DECOY"` alongside REAL target `id="t1", code="VIP"`!
    let _ = eng.dispatch(
      "create_target",
      input=@engine.DispatchInput::new(
        params=Map([
          ("tid", @driver.SqlValue::Text("VIP")),
          ("code", @driver.SqlValue::Text("DECOY")),
          ("label", @driver.SqlValue::Text("DECOY_LBL")),
          ("val", @driver.SqlValue::Int(999L)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_target",
      input=@engine.DispatchInput::new(
        params=Map([
          ("tid", @driver.SqlValue::Text("t1")),
          ("code", @driver.SqlValue::Text("VIP")),
          ("label", @driver.SqlValue::Text("REAL_VIP")),
          ("val", @driver.SqlValue::Int(10L)),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_target",
      input=@engine.DispatchInput::new(
        params=Map([
          ("tid", @driver.SqlValue::Text("t2")),
          ("code", @driver.SqlValue::Text("STD")),
          ("label", @driver.SqlValue::Text("STANDARD")),
          ("val", @driver.SqlValue::Int(25L)),
        ]),
      ),
    )

    // 1. Birth host `h1` pointing to `code="VIP"`:
    //    - Must lock & bump ONLY `t1._version` (1 -> 2), leaving DECOY `id="VIP"` at `_version == 1`!
    //    - Must propagate `UpdatedVersion("lkp_target") == 2` with ZERO extra SELECT!
    cnt_drv.reset()
    let r_ch = eng.dispatch(
      "create_host",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("h1")),
          ("bucket_id", @driver.SqlValue::Text("b1")),
          ("target_code", @driver.SqlValue::Text("VIP")),
          ("batch", @driver.SqlValue::Text("g1")),
        ]),
      ),
    )
    match r_ch.outcome {
      @engine.DispatchOutcome::UpdatedVersion(entity="lkp_target", version~) =>
        assert_eq(version, 2L)
      _ => fail("expected UpdatedVersion(lkp_target, 2)")
    }
    for tmpl in cnt_drv.snapshot().normalized_sql_templates {
      assert_false(tmpl.contains("COALESCE(MAX"))
    }
    let t_rows1 = eng.read_table("lkp_target")
    assert_eq(s21_row_int(s21_find_row(t_rows1, "VIP"), "_version"), 1L) // Decoy untouched!
    assert_eq(s21_row_int(s21_find_row(t_rows1, "t1"), "_version"), 2L) // Real target bumped!
    let h1 = s21_find_row(eng.read_table("lkp_host"), "h1")
    assert_eq(s21_row_str(h1, "mat_label"), "REAL_VIP")
    assert_eq(s21_row_int(h1, "mat_val"), 10L)
    assert_eq(s21_row_int(h1, "doubled_val"), 20L)
    assert_eq(
      s21_row_int(
        s21_find_row(eng.read_table("lkp_bucket"), "b1"),
        "sum_mat_val",
      ),
      10L,
    )

    // 2. Target update (`t1.val: 10 -> 30`, `t1.label: REAL_VIP -> VIP_V2`):
    //    - Must reverse-refresh `h1` (bumping `h1._version: 1 -> 2` with ZERO extra SELECT!)
    //    - Must propagate to `h1.doubled_val = 60` AND `b1.sum_mat_val = 30`!
    cnt_drv.reset()
    let r_ut = eng.dispatch(
      "update_target",
      input=@engine.DispatchInput::new(
        params=Map([
          ("tid", @driver.SqlValue::Text("t1")),
          ("label", @driver.SqlValue::Text("VIP_V2")),
          ("val", @driver.SqlValue::Int(30L)),
        ]),
      ),
    )
    match r_ut.outcome {
      @engine.DispatchOutcome::UpdatedVersion(entity="lkp_host", version~) =>
        assert_eq(version, 2L)
      _ => fail("expected UpdatedVersion(lkp_host, 2)")
    }
    for tmpl in cnt_drv.snapshot().normalized_sql_templates {
      assert_false(tmpl.contains("COALESCE(MAX"))
    }
    let h1_after = s21_find_row(eng.read_table("lkp_host"), "h1")
    assert_eq(s21_row_int(h1_after, "_version"), 2L)
    assert_eq(s21_row_str(h1_after, "mat_label"), "VIP_V2")
    assert_eq(s21_row_int(h1_after, "mat_val"), 30L)
    assert_eq(s21_row_int(h1_after, "doubled_val"), 60L)
    assert_eq(
      s21_row_int(
        s21_find_row(eng.read_table("lkp_bucket"), "b1"),
        "sum_mat_val",
      ),
      30L,
    )

    // 3. Pointer switch `h1: VIP -> STD` (bumps `t2._version: 1 -> 2`) and then `STD -> NULL`:
    let r_sw1 = eng.dispatch(
      "switch_host_ptr",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("h1")),
          ("target_code", @driver.SqlValue::Text("STD")),
        ]),
      ),
    )
    match r_sw1.outcome {
      @engine.DispatchOutcome::UpdatedVersion(entity="lkp_target", version~) =>
        assert_eq(version, 2L)
      _ => fail("expected UpdatedVersion(lkp_target, 2)")
    }
    let h1_sw1 = s21_find_row(eng.read_table("lkp_host"), "h1")
    assert_eq(s21_row_str(h1_sw1, "mat_label"), "STANDARD")
    assert_eq(s21_row_int(h1_sw1, "mat_val"), 25L)
    assert_eq(s21_row_int(h1_sw1, "doubled_val"), 50L)
    assert_eq(
      s21_row_int(
        s21_find_row(eng.read_table("lkp_bucket"), "b1"),
        "sum_mat_val",
      ),
      25L,
    )

    // Clear pointer to NULL -> materialized cols MUST become NULL & bucket sum drops to 0!
    let _ = eng.dispatch(
      "switch_host_ptr",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("h1")),
          ("target_code", @driver.SqlValue::Null),
        ]),
      ),
    )
    let h1_null = s21_find_row(eng.read_table("lkp_host"), "h1")
    assert_eq(s21_row_str(h1_null, "mat_label"), "<NULL>")
    assert_eq(s21_row_str(h1_null, "mat_val"), "<NULL>")
    assert_eq(s21_row_str(h1_null, "doubled_val"), "<NULL>")
    assert_eq(
      s21_row_int(
        s21_find_row(eng.read_table("lkp_bucket"), "b1"),
        "sum_mat_val",
      ),
      0L,
    )

    // 4. Deferred FK target-born-after-host backfill in the SAME transaction!
    let _ = eng.dispatch(
      "create_host_then_target_same_tx",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("h_late")),
          ("bucket_id", @driver.SqlValue::Text("b1")),
          ("tid", @driver.SqlValue::Text("t_late")),
          ("code", @driver.SqlValue::Text("LATE_CODE")),
          ("label", @driver.SqlValue::Text("LATE_BORN")),
          ("val", @driver.SqlValue::Int(77L)),
          ("batch", @driver.SqlValue::Text("g_late")),
        ]),
      ),
    )
    let h_late = s21_find_row(eng.read_table("lkp_host"), "h_late")
    assert_eq(s21_row_str(h_late, "mat_label"), "LATE_BORN")
    assert_eq(s21_row_int(h_late, "mat_val"), 77L)
    assert_eq(s21_row_int(h_late, "doubled_val"), 154L)
    assert_eq(
      s21_row_int(
        s21_find_row(eng.read_table("lkp_bucket"), "b1"),
        "sum_mat_val",
      ),
      77L,
    )

    // 5. Non-Text `Int64` `parent_ref_col = "code_num"` Lookup (Mode C path!):
    let _ = eng.dispatch(
      "create_int_target",
      input=@engine.DispatchInput::new(
        params=Map([
          ("tid", @driver.SqlValue::Text("1001")), // decoy PK matching Int64 code_num!
          ("code_num", @driver.SqlValue::Int(9999L)),
          ("name", @driver.SqlValue::Text("DECOY_INT")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "create_int_target",
      input=@engine.DispatchInput::new(
        params=Map([
          ("tid", @driver.SqlValue::Text("it_real")),
          ("code_num", @driver.SqlValue::Int(1001L)),
          ("name", @driver.SqlValue::Text("REAL_1001")),
        ]),
      ),
    )
    let r_ih = eng.dispatch(
      "create_int_host",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("ih1")),
          ("target_num", @driver.SqlValue::Int(1001L)),
        ]),
      ),
    )
    match r_ih.outcome {
      @engine.DispatchOutcome::UpdatedVersion(entity="lkp_int_target", version~) =>
        assert_eq(version, 2L)
      _ => fail("expected UpdatedVersion(lkp_int_target, 2)")
    }
    let it_rows = eng.read_table("lkp_int_target")
    assert_eq(s21_row_int(s21_find_row(it_rows, "1001"), "_version"), 1L) // decoy untouched
    assert_eq(s21_row_int(s21_find_row(it_rows, "it_real"), "_version"), 2L)
    assert_eq(
      s21_row_str(
        s21_find_row(eng.read_table("lkp_int_host"), "ih1"),
        "mat_name",
      ),
      "REAL_1001",
    )

    let r_uit = eng.dispatch(
      "update_int_target",
      input=@engine.DispatchInput::new(
        params=Map([
          ("tid", @driver.SqlValue::Text("it_real")),
          ("name", @driver.SqlValue::Text("REAL_1001_V2")),
        ]),
      ),
    )
    match r_uit.outcome {
      @engine.DispatchOutcome::UpdatedVersion(entity="lkp_int_host", version~) =>
        assert_eq(version, 2L)
      _ => fail("expected UpdatedVersion(lkp_int_host, 2)")
    }
    assert_eq(
      s21_row_str(
        s21_find_row(eng.read_table("lkp_int_host"), "ih1"),
        "mat_name",
      ),
      "REAL_1001_V2",
    )
    let _ = eng.dispatch(
      "switch_int_host",
      input=@engine.DispatchInput::new(
        params=Map([
          ("hid", @driver.SqlValue::Text("ih1")),
          ("target_num", @driver.SqlValue::Null),
        ]),
      ),
    )
    assert_eq(
      s21_row_str(
        s21_find_row(eng.read_table("lkp_int_host"), "ih1"),
        "mat_name",
      ),
      "<NULL>",
    )
  })
}

///|
fn build_s22_r05_scc_plan() -> @plan.CompiledPlan raise @plan.PlanError {
  // Part A: Multi-table |C_tbl| == 2: forward cascade (A paused -> B paused) + bidirectional Lookup (A <-> B)
  let (auth_a, ent_a, (a_lbl, a_st, a_bref, a_blbl)) = @ontology.define_entity(
    S22R5EntA::Witness,
    "r5_ent_a",
    fn(m) {
      (
        m.registered_string("label"),
        m.state_col("state", states=["active", "paused"], initial_states=[
          "active",
        ]),
        m.registered_string("b_ref", nullable=true),
        m.derived_string("b_label", nullable=true),
      )
    },
  )
  let (auth_b, _ent_b, (b_lbl, b_st, b_aref, b_albl)) = @ontology.define_entity(
    S22R5EntB::Witness,
    "r5_ent_b",
    fn(m) {
      (
        m.registered_string("label"),
        m.state_col("state", states=["active", "paused"], initial_states=[
          "active",
        ]),
        m.registered_string("a_ref", nullable=true),
        m.derived_string("a_label", nullable=true),
      )
    },
  )
  // Part B: Single-table self-referential |C_tbl| == 1 (`emp.mgr_id -> emp.name`)
  let (auth_e, _ent_e, (e_name, e_mgr, e_mgr_name)) = @ontology.define_entity(
    S22R5Emp::Witness,
    "r5_emp",
    fn(m) {
      (
        m.registered_string("name"),
        m.registered_self_ref("mgr_id", nullable=true),
        m.derived_string("mgr_name", nullable=true),
      )
    },
  )

  let a_spec = auth_a.build_spec(derived=[
    auth_a.define_derived(
      a_blbl,
      @ontology.DerivedDef::Lookup(
        pointer_fk=@ontology.FkPair::new("b_ref"),
        target_entity="r5_ent_b",
        target_col="label",
      ),
    ),
  ])
  let b_spec = auth_b.build_spec(derived=[
    auth_b.define_derived(
      b_albl,
      @ontology.DerivedDef::Lookup(
        pointer_fk=@ontology.FkPair::new("a_ref"),
        target_entity="r5_ent_a",
        target_col="label",
      ),
    ),
  ])
  let e_spec = auth_e.build_spec(derived=[
    auth_e.define_derived(
      e_mgr_name,
      @ontology.DerivedDef::Lookup(
        pointer_fk=@ontology.FkPair::new("mgr_id"),
        target_entity="r5_emp",
        target_col="name",
      ),
    ),
  ])

  let t_upd_a = auth_a.export_transition(
    "t_upd_a",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_a, a_lbl, @ontology.Expr::Param("label")),
    ]),
  )
  let t_pause_a = auth_a.export_transition(
    "t_pause_a",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_a, a_lbl, @ontology.Expr::Param("label")),
      @ontology.patch_state(auth_a, a_st, "paused"),
    ]),
  )
  let t_upd_b = auth_b.export_transition(
    "t_upd_b",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_b, b_lbl, @ontology.Expr::Param("label")),
    ]),
  )
  let t_cascade_pause_b = auth_b.export_transition(
    "t_cascade_pause_b",
    from_states=Some(["active"]),
    body=@ontology.patch_stmt([@ontology.patch_state(auth_b, b_st, "paused")]),
  )
  let t_rename_e = auth_e.export_transition(
    "t_rename_e",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_e, e_name, @ontology.Expr::Param("name")),
    ]),
  )
  let t_switch_mgr = auth_e.export_transition(
    "t_switch_mgr",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_e, e_mgr, @ontology.Expr::Param("mgr_id")),
    ]),
  )
  let _ = a_bref
  let _ = b_aref

  @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s22_r05_scc",
      entities=[a_spec, b_spec, e_spec],
      cascade_rules=[
        @ontology.bind_transition_on_enter(
          "r_pause_b",
          ent_a,
          cause_state="paused",
          t_cascade_pause_b,
          match_spec=@ontology.MatchSpec::MatchByColEq(
            target_col="a_ref",
            scalar=@ontology.ScalarRef::CausePkScalar,
            extra_filter=None,
          ),
        ),
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "upd_a_and_pause",
          params=[
            s22_param("aid", @ontology.ColumnValueType::Text),
            s22_param("label", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "act_pa",
              t_pause_a,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("aid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "upd_a_label",
          params=[
            s22_param("aid", @ontology.ColumnValueType::Text),
            s22_param("label", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "act_ua",
              t_upd_a,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("aid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "upd_b_label",
          params=[
            s22_param("bid", @ontology.ColumnValueType::Text),
            s22_param("label", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "act_ub",
              t_upd_b,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("bid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "rename_emp",
          params=[
            s22_param("eid", @ontology.ColumnValueType::Text),
            s22_param("name", @ontology.ColumnValueType::Text),
          ],
          actions=[
            @ontology.bind_action(
              "act_re",
              t_rename_e,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("eid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "switch_mgr",
          params=[
            s22_param("eid", @ontology.ColumnValueType::Text),
            s22_param("mgr_id", @ontology.ColumnValueType::Text, required=false),
          ],
          actions=[
            @ontology.bind_action(
              "act_sm",
              t_switch_mgr,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("eid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
      ],
    ),
  ])
}

///|
/// Test 3 (`R-05` Part 1 & Part 2):
/// (A) Multi-table `|C_tbl| >= 2` forward cascade + bidirectional reverse `Lookup` concurrent barrier;
/// (B) Single-table self-referential `|C_tbl| == 1` `emp.mgr_id -> emp.name` `A <-> B` opposite-rename barrier.
/// Proves 0 deadlocks, 0 errors, and 0 materialized drift under real PG 18.7 multi-connection concurrency.
async test "m02_s22_03_r05_multitable_scc_and_self_ref_lookup_barriers" {
  @driver.with_isolated_pg_db("s22_03_r05_scc", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = build_s22_r05_scc_plan()
    let eng = @engine.Engine::open(pg, plan, max_retries=16)
    let cap = @kernel.Cap::mint()

    // Verify SCC gate assignments for BOTH 2-table cycle AND 1-table self-reverse loop!
    let mut gid_2tbl : Int64 = 0L
    let mut gid_1tbl_self : Int64 = 0L
    for scc in plan.table_write_graph().sccs {
      if scc.entities.length() == 2 {
        match scc.advisory_gate_id {
          Some(g) => gid_2tbl = g
          None => ()
        }
      }
      if scc.entities.length() == 1 &&
        scc.entities[0] == "r5_emp" &&
        scc.has_self_reverse_loop {
        match scc.advisory_gate_id {
          Some(g) => gid_1tbl_self = g
          None => ()
        }
      }
    }
    assert_true(gid_2tbl > 0L)
    assert_true(gid_1tbl_self > 0L)
    for
      iname in [
        "upd_a_and_pause", "upd_a_label", "upd_b_label", "rename_emp", "switch_mgr",
      ] {
      assert_eq(plan.interaction(iname).unwrap().required_scc_gates.length(), 1)
    }

    // Seed Part A (`r5_ent_a` <-> `r5_ent_b`)
    eng.seed_rows(cap, "r5_ent_a", [
      [
        ("id", @driver.SqlValue::Text("a1")),
        ("label", @driver.SqlValue::Text("A_0")),
        ("state", @driver.SqlValue::Text("active")),
        ("b_ref", @driver.SqlValue::Text("b1")),
      ],
      [
        ("id", @driver.SqlValue::Text("a2")),
        ("label", @driver.SqlValue::Text("A2_0")),
        ("state", @driver.SqlValue::Text("active")),
        ("b_ref", @driver.SqlValue::Text("b1")),
      ],
    ])
    eng.seed_rows(cap, "r5_ent_b", [
      [
        ("id", @driver.SqlValue::Text("b1")),
        ("label", @driver.SqlValue::Text("B_0")),
        ("state", @driver.SqlValue::Text("active")),
        ("a_ref", @driver.SqlValue::Text("a1")),
      ],
    ])

    // Record PostgreSQL 18.7 kernel deadlock counter before Part A & Part B barriers + stress waves!
    // Even a retried `40P01` increments `pg_stat_database.deadlocks`, so `delta == 0` proves
    // strictly ZERO `40P01` deadlocks occurred anywhere in PostgreSQL!
    let _ = pg.query("SELECT pg_stat_clear_snapshot()", [])
    let dl_before_rows = pg.query(
      "SELECT deadlocks FROM pg_stat_database WHERE datname = current_database()",
      [],
    )
    let pg_deadlocks_before = match dl_before_rows[0].get_at(0) {
      Some(@driver.SqlValue::Int(n)) => n
      _ => 0L
    }

    // Part A.0: Explicit `pg_locks` deterministic table-gate queueing barrier on `gid_2tbl`!
    // Hold `LOCK TABLE "_Gate_Scc_<gid>" IN EXCLUSIVE MODE` so BOTH opposite-direction writers
    // (`upd_a_and_pause` and `upd_b_label`) visibly queue on `pg_locks (granted = false)`,
    // release simultaneously, and prove BOTH commit with `0` `40P01` deadlocks!
    let bar_a_att1 : Ref[Int32] = { val: 0, }
    let bar_a_att2 : Ref[Int32] = { val: 0, }
    let bar_a_waiters : Ref[Int64] = { val: 0L, }
    let bar_a_held : Ref[Bool] = { val: false, }
    let gate_tbl_2tbl = @sql_compiler.scc_gate_table_name(gid_2tbl)
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        @driver.with_transaction(
          cap,
          pg,
          isolation=@driver.IsolationLevel::ReadCommitted,
          async fn(btx) {
            let _ = btx.execute(
              "LOCK TABLE \"\{gate_tbl_2tbl}\" IN EXCLUSIVE MODE",
              [],
            )
            bar_a_held.val = true
            for _step = 0; _step < 200; _step = _step + 1 {
              let wrows = pg.query(
                "SELECT count(*) FROM pg_locks WHERE database = (SELECT oid FROM pg_database WHERE datname = current_database()) AND locktype = 'relation' AND relation = '\"\{gate_tbl_2tbl}\"'::regclass AND granted = false AND mode = 'ExclusiveLock'",
                [],
              )
              let w = match wrows[0].get_at(0) {
                Some(@driver.SqlValue::Int(n)) => n
                _ => 0L
              }
              if w >= 2L {
                bar_a_waiters.val = w
                break
              }
              @async.sleep(5)
            }
          },
        )
      })
      group.spawn_bg(async fn() {
        while !bar_a_held.val {
          @async.sleep(2)
        }
        let out = eng.dispatch(
          "upd_a_and_pause",
          input=@engine.DispatchInput::new(
            params=Map([
              ("aid", @driver.SqlValue::Text("a1")),
              ("label", @driver.SqlValue::Text("A_barrier")),
            ]),
          ),
        )
        bar_a_att1.val = out.attempts
      })
      group.spawn_bg(async fn() {
        while !bar_a_held.val {
          @async.sleep(2)
        }
        let out = eng.dispatch(
          "upd_b_label",
          input=@engine.DispatchInput::new(
            params=Map([
              ("bid", @driver.SqlValue::Text("b1")),
              ("label", @driver.SqlValue::Text("B_barrier")),
            ]),
          ),
        )
        bar_a_att2.val = out.attempts
      })
    })
    assert_eq(bar_a_waiters.val, 2L)
    assert_true(bar_a_att1.val >= 1 && bar_a_att1.val <= 2)
    assert_true(bar_a_att2.val >= 1 && bar_a_att2.val <= 2)

    // Part A: 12 concurrent waves of 4 simultaneous writers (forward cascade + opposite-direction reverse Lookup)
    let deadlocks_a : Ref[Int32] = { val: 0, }
    for wave = 0; wave < 12; wave = wave + 1 {
      let w = wave
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          let _ = eng.dispatch(
            "upd_a_label",
            input=@engine.DispatchInput::new(
              params=Map([
                ("aid", @driver.SqlValue::Text("a1")),
                ("label", @driver.SqlValue::Text("A_w\{w}_1")),
              ]),
            ),
          ) catch {
            err => {
              deadlocks_a.val = deadlocks_a.val + 1
              fail("Part A task 1 failed: \{err}")
            }
          }
        })
        group.spawn_bg(async fn() {
          let _ = eng.dispatch(
            "upd_b_label",
            input=@engine.DispatchInput::new(
              params=Map([
                ("bid", @driver.SqlValue::Text("b1")),
                ("label", @driver.SqlValue::Text("B_w\{w}_1")),
              ]),
            ),
          ) catch {
            err => {
              deadlocks_a.val = deadlocks_a.val + 1
              fail("Part A task 2 failed: \{err}")
            }
          }
        })
        group.spawn_bg(async fn() {
          let _ = eng.dispatch(
            "upd_a_label",
            input=@engine.DispatchInput::new(
              params=Map([
                ("aid", @driver.SqlValue::Text("a1")),
                ("label", @driver.SqlValue::Text("A_w\{w}_2")),
              ]),
            ),
          ) catch {
            err => {
              deadlocks_a.val = deadlocks_a.val + 1
              fail("Part A task 3 failed: \{err}")
            }
          }
        })
        group.spawn_bg(async fn() {
          let _ = eng.dispatch(
            "upd_b_label",
            input=@engine.DispatchInput::new(
              params=Map([
                ("bid", @driver.SqlValue::Text("b1")),
                ("label", @driver.SqlValue::Text("B_w\{w}_2")),
              ]),
            ),
          ) catch {
            err => {
              deadlocks_a.val = deadlocks_a.val + 1
              fail("Part A task 4 failed: \{err}")
            }
          }
        })
      })
    }
    assert_eq(deadlocks_a.val, 0)
    let rows_a = eng.read_table("r5_ent_a")
    let rows_b = eng.read_table("r5_ent_b")
    let ra1 = s21_find_row(rows_a, "a1")
    let ra2 = s21_find_row(rows_a, "a2")
    let rb1 = s21_find_row(rows_b, "b1")
    assert_eq(s21_row_str(ra1, "state"), "paused")
    assert_eq(s21_row_str(rb1, "state"), "paused")
    assert_eq(s21_row_str(ra1, "b_label"), s21_row_str(rb1, "label"))
    assert_eq(s21_row_str(ra2, "b_label"), s21_row_str(rb1, "label"))
    assert_eq(s21_row_str(rb1, "a_label"), s21_row_str(ra1, "label"))

    // Seed Part B: single-table self-referential `A <-> B` mutual managers + `C -> A`
    eng.seed_rows(cap, "r5_emp", [
      [
        ("id", @driver.SqlValue::Text("A")),
        ("name", @driver.SqlValue::Text("Alice_0")),
        ("mgr_id", @driver.SqlValue::Text("B")),
      ],
      [
        ("id", @driver.SqlValue::Text("B")),
        ("name", @driver.SqlValue::Text("Bob_0")),
        ("mgr_id", @driver.SqlValue::Text("A")),
      ],
      [
        ("id", @driver.SqlValue::Text("C")),
        ("name", @driver.SqlValue::Text("Carol_0")),
        ("mgr_id", @driver.SqlValue::Text("A")),
      ],
    ])

    // Part B.0: Explicit `pg_locks` deterministic table-gate queueing barrier on `gid_1tbl_self`!
    // Hold `LOCK TABLE "_Gate_Scc_<gid>" IN EXCLUSIVE MODE` so opposite-direction `A <-> B`
    // renames visibly queue in `pg_locks (granted = false)`, release simultaneously, and prove `0` `40P01` retries!
    let bar_b_att1 : Ref[Int32] = { val: 0, }
    let bar_b_att2 : Ref[Int32] = { val: 0, }
    let bar_b_waiters : Ref[Int64] = { val: 0L, }
    let bar_b_held : Ref[Bool] = { val: false, }
    let gate_tbl_1tbl = @sql_compiler.scc_gate_table_name(gid_1tbl_self)
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        @driver.with_transaction(
          cap,
          pg,
          isolation=@driver.IsolationLevel::ReadCommitted,
          async fn(btx) {
            let _ = btx.execute(
              "LOCK TABLE \"\{gate_tbl_1tbl}\" IN EXCLUSIVE MODE",
              [],
            )
            bar_b_held.val = true
            for _step = 0; _step < 200; _step = _step + 1 {
              let wrows = pg.query(
                "SELECT count(*) FROM pg_locks WHERE database = (SELECT oid FROM pg_database WHERE datname = current_database()) AND locktype = 'relation' AND relation = '\"\{gate_tbl_1tbl}\"'::regclass AND granted = false AND mode = 'ExclusiveLock'",
                [],
              )
              let w = match wrows[0].get_at(0) {
                Some(@driver.SqlValue::Int(n)) => n
                _ => 0L
              }
              if w >= 2L {
                bar_b_waiters.val = w
                break
              }
              @async.sleep(5)
            }
          },
        )
      })
      group.spawn_bg(async fn() {
        while !bar_b_held.val {
          @async.sleep(2)
        }
        let out = eng.dispatch(
          "rename_emp",
          input=@engine.DispatchInput::new(
            params=Map([
              ("eid", @driver.SqlValue::Text("A")),
              ("name", @driver.SqlValue::Text("Alice_barrier")),
            ]),
          ),
        )
        bar_b_att1.val = out.attempts
      })
      group.spawn_bg(async fn() {
        while !bar_b_held.val {
          @async.sleep(2)
        }
        let out = eng.dispatch(
          "rename_emp",
          input=@engine.DispatchInput::new(
            params=Map([
              ("eid", @driver.SqlValue::Text("B")),
              ("name", @driver.SqlValue::Text("Bob_barrier")),
            ]),
          ),
        )
        bar_b_att2.val = out.attempts
      })
    })
    assert_eq(bar_b_waiters.val, 2L)
    assert_true(bar_b_att1.val >= 1 && bar_b_att1.val <= 2)
    assert_true(bar_b_att2.val >= 1 && bar_b_att2.val <= 2)

    // Part B: 15 concurrent waves of opposite-direction `A <-> B` renames + `C` pointer switches!
    let deadlocks_b : Ref[Int32] = { val: 0, }
    for wave = 0; wave < 15; wave = wave + 1 {
      let w = wave
      @async.with_task_group(fn(group) {
        group.spawn_bg(async fn() {
          let _ = eng.dispatch(
            "rename_emp",
            input=@engine.DispatchInput::new(
              params=Map([
                ("eid", @driver.SqlValue::Text("A")),
                ("name", @driver.SqlValue::Text("Alice_w\{w}")),
              ]),
            ),
          ) catch {
            err => {
              deadlocks_b.val = deadlocks_b.val + 1
              fail("Part B rename A failed: \{err}")
            }
          }
        })
        group.spawn_bg(async fn() {
          let _ = eng.dispatch(
            "rename_emp",
            input=@engine.DispatchInput::new(
              params=Map([
                ("eid", @driver.SqlValue::Text("B")),
                ("name", @driver.SqlValue::Text("Bob_w\{w}")),
              ]),
            ),
          ) catch {
            err => {
              deadlocks_b.val = deadlocks_b.val + 1
              fail("Part B rename B failed: \{err}")
            }
          }
        })
        group.spawn_bg(async fn() {
          let next_mgr = if w % 2 == 0 { "B" } else { "A" }
          let _ = eng.dispatch(
            "switch_mgr",
            input=@engine.DispatchInput::new(
              params=Map([
                ("eid", @driver.SqlValue::Text("C")),
                ("mgr_id", @driver.SqlValue::Text(next_mgr)),
              ]),
            ),
          ) catch {
            err => {
              deadlocks_b.val = deadlocks_b.val + 1
              fail("Part B switch_mgr C failed: \{err}")
            }
          }
        })
      })
    }
    assert_eq(deadlocks_b.val, 0)
    // Verify PG 18.7 kernel `pg_stat_database.deadlocks` recorded ZERO `40P01` deadlocks!
    let _ = pg.query("SELECT pg_stat_clear_snapshot()", [])
    let dl_after_rows = pg.query(
      "SELECT deadlocks FROM pg_stat_database WHERE datname = current_database()",
      [],
    )
    let pg_deadlocks_after = match dl_after_rows[0].get_at(0) {
      Some(@driver.SqlValue::Int(n)) => n
      _ => -1L
    }
    assert_eq(pg_deadlocks_after - pg_deadlocks_before, 0L)
    let emps = eng.read_table("r5_emp")
    let ea = s21_find_row(emps, "A")
    let eb = s21_find_row(emps, "B")
    let ec = s21_find_row(emps, "C")
    assert_eq(s21_row_str(ea, "mgr_name"), s21_row_str(eb, "name"))
    assert_eq(s21_row_str(eb, "mgr_name"), s21_row_str(ea, "name"))
    let c_mgr = s21_row_str(ec, "mgr_id")
    let expected_c_mgr_name = if c_mgr == "A" {
      s21_row_str(ea, "name")
    } else {
      s21_row_str(eb, "name")
    }
    assert_eq(s21_row_str(ec, "mgr_name"), expected_c_mgr_name)
  })
}

///|
fn build_s22_r05_mixed_plan() -> @plan.CompiledPlan raise @plan.PlanError {
  // Group 1: Lookup (`parent_ref_col="code"`) + SameRowScalar + GroupAggregate
  let (auth_t, ent_t, (_t_code, t_lbl, t_val)) = @ontology.define_entity(
    S22R5MixTarget::Witness,
    "r5m_target",
    fn(m) {
      (
        m.fact_string("code"),
        m.registered_string("label"),
        m.registered_int("val"),
      )
    },
  )
  let (auth_b, ent_b, (_b_name, b_sum)) = @ontology.define_entity(
    S22R5MixBucket::Witness,
    "r5m_bucket",
    fn(m) { (m.fact_string("name"), m.derived_int("sum_val")) },
  )
  let (auth_h, _ent_h, (h_bkt, h_tcode, h_mlbl, h_mval, h_dbl)) = @ontology.define_entity(
    S22R5MixHost::Witness,
    "r5m_host",
    fn(m) {
      (
        m.fact_ref(ent_b, "bucket_id"),
        m.registered_ref(
          ent_t,
          "target_code",
          parent_ref_col="code",
          nullable=true,
        ),
        m.derived_string("mat_label", nullable=true),
        m.derived_int("mat_val", nullable=true),
        m.derived_int("doubled_val", nullable=true),
      )
    },
  )

  // Group 2: Natural-key `_GroupAnchor_` + `Latest` / `Earliest` + late host birth
  let (auth_nh, _ent_nh, (nh_ten, nh_yr, nh_cnt, nh_sum, nh_lat, nh_ear)) = @ontology.define_entity(
    S22R5MixNatHost::Witness,
    "r5m_nat_host",
    fn(m) {
      (
        m.fact_string("tenant"),
        m.fact_int("yr"),
        m.derived_int("cnt"),
        m.derived_int("sum_amt"),
        m.derived_int("latest_amt", nullable=true),
        m.derived_int("earliest_amt", nullable=true),
      )
    },
  )
  let (auth_ni, _ent_ni, (ni_ten, ni_yr, ni_ts, ni_amt)) = @ontology.define_entity(
    S22R5MixNatItem::Witness,
    "r5m_nat_item",
    fn(m) {
      (
        m.fact_string("tenant"),
        m.fact_int("yr"),
        m.registered_int("ts"),
        m.registered_int("amt"),
      )
    },
  )
  let nat_fks = ReadOnlyArray::from_array([
    @ontology.FkPair::new("tenant", parent_ref_col="tenant"),
    @ontology.FkPair::new("yr", parent_ref_col="yr"),
  ])

  // Group 3: Deferred FK child-before-parent + late parent birth backfill (GroupAgg + Latest + Lookup!)
  let (auth_dp, ent_dp, (dp_code, dp_lbl, dp_sum, dp_lat)) = @ontology.define_entity(
    S22R5MixDefParent::Witness,
    "r5m_def_parent",
    fn(m) {
      (
        m.fact_string("pcode"),
        m.registered_string("plabel"),
        m.derived_int("child_sum"),
        m.derived_int("latest_val", nullable=true),
      )
    },
  )
  let (auth_dc, _ent_dc, (dc_pcode, dc_ts, dc_val, dc_plbl)) = @ontology.define_entity(
    S22R5MixDefChild::Witness,
    "r5m_def_child",
    fn(m) {
      (
        m.fact_ref(ent_dp, "parent_code", parent_ref_col="pcode"),
        m.registered_int("ts"),
        m.registered_int("val"),
        m.derived_string("mat_plabel", nullable=true),
      )
    },
  )
  let def_fks = ReadOnlyArray::from_array([
    @ontology.FkPair::new("parent_code", parent_ref_col="pcode"),
  ])

  let t_spec = auth_t.build_spec(uniques=[
    @ontology.UniqueConstraint::UniqueCols(
      name="uq_r5m_t_code",
      cols=ReadOnlyArray::from_array(["code"]),
    ),
  ])
  let h_spec = auth_h.build_spec(derived=[
    auth_h.define_derived(
      h_mlbl,
      @ontology.DerivedDef::Lookup(
        pointer_fk=@ontology.FkPair::new("target_code", parent_ref_col="code"),
        target_entity="r5m_target",
        target_col="label",
      ),
    ),
    auth_h.define_derived(
      h_mval,
      @ontology.DerivedDef::Lookup(
        pointer_fk=@ontology.FkPair::new("target_code", parent_ref_col="code"),
        target_entity="r5m_target",
        target_col="val",
      ),
    ),
    auth_h.define_derived(
      h_dbl,
      @ontology.DerivedDef::SameRowScalar(
        expr=@ontology.Expr::Binary(
          @ontology.BinaryOp::Mul,
          @ontology.field_expr(h_mval),
          @ontology.Expr::LitInt(2L),
        ),
      ),
    ),
  ])
  let b_spec = auth_b.build_spec(derived=[
    auth_b.define_derived(
      b_sum,
      @ontology.DerivedDef::GroupAggregate(
        source_entity="r5m_host",
        group_by_fks=ReadOnlyArray::from_array([
          @ontology.FkPair::new("bucket_id"),
        ]),
        agg=@ontology.AggOp::Sum(@ontology.field_expr(h_mval)),
        filter=None,
      ),
    ),
  ])
  let nh_spec = auth_nh.build_spec(
    uniques=[
      @ontology.UniqueConstraint::UniqueCols(
        name="uq_r5m_nh_ty",
        cols=ReadOnlyArray::from_array(["tenant", "yr"]),
      ),
    ],
    derived=[
      auth_nh.define_derived(
        nh_cnt,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="r5m_nat_item",
          group_by_fks=nat_fks,
          agg=@ontology.AggOp::Count,
          filter=None,
        ),
      ),
      auth_nh.define_derived(
        nh_sum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="r5m_nat_item",
          group_by_fks=nat_fks,
          agg=@ontology.AggOp::Sum(@ontology.field_expr(ni_amt)),
          filter=None,
        ),
      ),
      auth_nh.define_derived(
        nh_lat,
        @ontology.DerivedDef::Extremum(
          source_entity="r5m_nat_item",
          group_by_fks=nat_fks,
          kind=@ontology.ExtremumKind::Latest,
          order_col="ts",
          value_col="amt",
          filter=None,
        ),
      ),
      auth_nh.define_derived(
        nh_ear,
        @ontology.DerivedDef::Extremum(
          source_entity="r5m_nat_item",
          group_by_fks=nat_fks,
          kind=@ontology.ExtremumKind::Earliest,
          order_col="ts",
          value_col="amt",
          filter=None,
        ),
      ),
    ],
  )
  let dp_spec = auth_dp.build_spec(
    uniques=[
      @ontology.UniqueConstraint::UniqueCols(
        name="uq_r5m_dp_code",
        cols=ReadOnlyArray::from_array(["pcode"]),
      ),
    ],
    derived=[
      auth_dp.define_derived(
        dp_sum,
        @ontology.DerivedDef::GroupAggregate(
          source_entity="r5m_def_child",
          group_by_fks=def_fks,
          agg=@ontology.AggOp::Sum(@ontology.field_expr(dc_val)),
          filter=None,
        ),
      ),
      auth_dp.define_derived(
        dp_lat,
        @ontology.DerivedDef::Extremum(
          source_entity="r5m_def_child",
          group_by_fks=def_fks,
          kind=@ontology.ExtremumKind::Latest,
          order_col="ts",
          value_col="val",
          filter=None,
        ),
      ),
    ],
  )
  let dc_spec = auth_dc.build_spec(derived=[
    auth_dc.define_derived(
      dc_plbl,
      @ontology.DerivedDef::Lookup(
        pointer_fk=@ontology.FkPair::new("parent_code", parent_ref_col="pcode"),
        target_entity="r5m_def_parent",
        target_col="plabel",
      ),
    ),
  ])
  let _ = _t_code
  let _ = _b_name
  let _ = h_bkt

  let t_sw = auth_h.export_transition(
    "t_sw",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_h, h_tcode, @ontology.Expr::Param("code")),
    ]),
  )
  let t_ut = auth_t.export_transition(
    "t_ut",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_t, t_lbl, @ontology.Expr::Param("label")),
      @ontology.patch_set(auth_t, t_val, @ontology.Expr::Param("val")),
    ]),
  )
  let b_nh = auth_nh.export_birth(
    "b_nh",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_nh, nh_ten, @ontology.Expr::Param("tenant")),
      @ontology.birth_set(auth_nh, nh_yr, @ontology.Expr::Param("yr")),
    ]),
  )
  let b_ni = auth_ni.export_birth(
    "b_ni",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_ni, ni_ten, @ontology.Expr::Param("tenant")),
      @ontology.birth_set(auth_ni, ni_yr, @ontology.Expr::Param("yr")),
      @ontology.birth_set(auth_ni, ni_ts, @ontology.Expr::Param("ts")),
      @ontology.birth_set(auth_ni, ni_amt, @ontology.Expr::Param("amt")),
    ]),
  )
  let b_dc = auth_dc.export_birth(
    "b_dc",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_dc, dc_pcode, @ontology.Expr::Param("pcode")),
      @ontology.birth_set(auth_dc, dc_ts, @ontology.Expr::Param("ts")),
      @ontology.birth_set(auth_dc, dc_val, @ontology.Expr::Param("val")),
    ]),
  )
  let b_dp = auth_dp.export_birth(
    "b_dp",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_dp, dp_code, @ontology.Expr::Param("pcode")),
      @ontology.birth_set(auth_dp, dp_lbl, @ontology.Expr::Param("plabel")),
    ]),
  )

  @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_s22_r05_mix",
      entities=[
        t_spec,
        b_spec,
        h_spec,
        nh_spec,
        auth_ni.build_spec(),
        dp_spec,
        dc_spec,
      ],
      interactions=[
        @ontology.InteractionDecl::new(
          "switch_ptr",
          params=[
            s22_param("hid", @ontology.ColumnValueType::Text),
            s22_param("code", @ontology.ColumnValueType::Text, required=false),
          ],
          actions=[
            @ontology.bind_action(
              "act_sw",
              t_sw,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("hid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "upd_target",
          params=[
            s22_param("tid", @ontology.ColumnValueType::Text),
            s22_param("label", @ontology.ColumnValueType::Text),
            s22_param("val", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_action(
              "act_ut",
              t_ut,
              match_spec=@ontology.MatchSpec::MatchByColEq(
                target_col="id",
                scalar=@ontology.ScalarRef::ParamScalar("tid"),
                extra_filter=None,
              ),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "add_nat_item",
          params=[
            s22_param("iid", @ontology.ColumnValueType::Text),
            s22_param("tenant", @ontology.ColumnValueType::Text),
            s22_param("yr", @ontology.ColumnValueType::Int64),
            s22_param("ts", @ontology.ColumnValueType::Int64),
            s22_param("amt", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_ni",
              b_ni,
              id_expr=@ontology.Expr::Param("iid"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "create_nat_host",
          params=[
            s22_param("hid", @ontology.ColumnValueType::Text),
            s22_param("tenant", @ontology.ColumnValueType::Text),
            s22_param("yr", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_nh",
              b_nh,
              id_expr=@ontology.Expr::Param("hid"),
            ),
          ],
        ),
        @ontology.InteractionDecl::new(
          "child_then_parent_backfill",
          params=[
            s22_param("cid", @ontology.ColumnValueType::Text),
            s22_param("pid", @ontology.ColumnValueType::Text),
            s22_param("pcode", @ontology.ColumnValueType::Text),
            s22_param("plabel", @ontology.ColumnValueType::Text),
            s22_param("ts", @ontology.ColumnValueType::Int64),
            s22_param("val", @ontology.ColumnValueType::Int64),
          ],
          actions=[
            @ontology.bind_birth_action(
              "act_dc",
              b_dc,
              id_expr=@ontology.Expr::Param("cid"),
              binding_ordinal=0,
            ),
            @ontology.bind_birth_action(
              "act_dp",
              b_dp,
              id_expr=@ontology.Expr::Param("pid"),
              binding_ordinal=1,
            ),
          ],
        ),
      ],
    ),
  ])
}

///|
/// Test 4 (`R-05` Part 3 & Part 4):
/// (A) Four-connection mixed-isolation stress test (pointer switch + target update + `_GroupAnchor_`
///     late host creation + deferred-FK child-then-parent backfill + `Latest/Earliest`) with 0 deadlocks
///     and 100% SQL ground-truth reconciliation (0 drift);
/// (B) All-member reader/writer advisory fairness gate (`acquire_fairness_gate`) proving zero writer
///     starvation and zero `NOWAIT` bypass (`finish_order == ["R1", "W1", "R2"]`).
async test "m02_s22_04_r05_four_conn_mixed_isolation_and_fairness_gate" {
  @driver.with_isolated_pg_db("s22_04_r05_mix", max_connections=6, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let plan = build_s22_r05_mixed_plan()
    let eng = @engine.Engine::open(pg, plan, max_retries=24)
    let cap = @kernel.Cap::mint()

    // Seed Group 1 (with decoy PK `id="C1", code="DECOY"`)
    eng.seed_rows(cap, "r5m_bucket", [
      [
        ("id", @driver.SqlValue::Text("b1")),
        ("name", @driver.SqlValue::Text("B1")),
      ],
    ])
    eng.seed_rows(cap, "r5m_target", [
      [
        ("id", @driver.SqlValue::Text("C1")),
        ("code", @driver.SqlValue::Text("DECOY")),
        ("label", @driver.SqlValue::Text("DECOY")),
        ("val", @driver.SqlValue::Int(9999L)),
      ],
      [
        ("id", @driver.SqlValue::Text("t1")),
        ("code", @driver.SqlValue::Text("C1")),
        ("label", @driver.SqlValue::Text("L1_0")),
        ("val", @driver.SqlValue::Int(10L)),
      ],
      [
        ("id", @driver.SqlValue::Text("t2")),
        ("code", @driver.SqlValue::Text("C2")),
        ("label", @driver.SqlValue::Text("L2_0")),
        ("val", @driver.SqlValue::Int(20L)),
      ],
    ])
    eng.seed_rows(cap, "r5m_host", [
      [
        ("id", @driver.SqlValue::Text("h1")),
        ("bucket_id", @driver.SqlValue::Text("b1")),
        ("target_code", @driver.SqlValue::Text("C1")),
      ],
      [
        ("id", @driver.SqlValue::Text("h2")),
        ("bucket_id", @driver.SqlValue::Text("b1")),
        ("target_code", @driver.SqlValue::Text("C2")),
      ],
    ])

    // Part A: 4 simultaneous connections across 10 waves
    let err_cnt : Ref[Int32] = { val: 0, }
    @async.with_task_group(fn(group) {
      // Conn 1: Pointer switching on `h1` & `h2` (`C1` / `C2` / `NULL`)
      group.spawn_bg(async fn() {
        for i = 0; i < 10; i = i + 1 {
          let hid = if i % 2 == 0 { "h1" } else { "h2" }
          let next_code : @driver.SqlValue = if i % 3 == 0 {
            @driver.SqlValue::Text("C2")
          } else if i % 3 == 1 {
            @driver.SqlValue::Text("C1")
          } else {
            @driver.SqlValue::Null
          }
          let _ = eng.dispatch(
            "switch_ptr",
            input=@engine.DispatchInput::new(
              params=Map([
                ("hid", @driver.SqlValue::Text(hid)),
                ("code", next_code),
              ]),
            ),
          ) catch {
            err => {
              err_cnt.val = err_cnt.val + 1
              fail("Conn 1 switch_ptr failed: \{err}")
            }
          }
        }
      })
      // Conn 2: Concurrent target updates (`t1` & `t2`) triggering reverse Lookup + SameRowScalar + GroupAgg
      group.spawn_bg(async fn() {
        for i = 0; i < 10; i = i + 1 {
          let tid = if i % 2 == 0 { "t1" } else { "t2" }
          let _ = eng.dispatch(
            "upd_target",
            input=@engine.DispatchInput::new(
              params=Map([
                ("tid", @driver.SqlValue::Text(tid)),
                ("label", @driver.SqlValue::Text("L_\{tid}_\{i}")),
                ("val", @driver.SqlValue::Int((10 + i * 3).to_int64())),
              ]),
            ),
          ) catch {
            err => {
              err_cnt.val = err_cnt.val + 1
              fail("Conn 2 upd_target failed: \{err}")
            }
          }
        }
      })
      // Conn 3: Natural-key `_GroupAnchor_` detail inserts + mid-stream late host creation (`Latest/Earliest`)
      group.spawn_bg(async fn() {
        for i = 0; i < 8; i = i + 1 {
          let _ = eng.dispatch(
            "add_nat_item",
            input=@engine.DispatchInput::new(
              params=Map([
                ("iid", @driver.SqlValue::Text("ni_\{i}")),
                ("tenant", @driver.SqlValue::Text("T_MIX")),
                ("yr", @driver.SqlValue::Int(2026L)),
                ("ts", @driver.SqlValue::Int((100 + i * 10).to_int64())),
                ("amt", @driver.SqlValue::Int((5 + i * 2).to_int64())),
              ]),
            ),
          ) catch {
            err => {
              err_cnt.val = err_cnt.val + 1
              fail("Conn 3 add_nat_item failed: \{err}")
            }
          }
          if i == 3 {
            let _ = eng.dispatch(
              "create_nat_host",
              input=@engine.DispatchInput::new(
                params=Map([
                  ("hid", @driver.SqlValue::Text("nh_late")),
                  ("tenant", @driver.SqlValue::Text("T_MIX")),
                  ("yr", @driver.SqlValue::Int(2026L)),
                ]),
              ),
            ) catch {
              err => {
                err_cnt.val = err_cnt.val + 1
                fail("Conn 3 create_nat_host failed: \{err}")
              }
            }
          }
        }
      })
      // Conn 4: Deferred-FK child-before-parent + late parent birth backfill (GroupAgg + Latest + Lookup!)
      group.spawn_bg(async fn() {
        for i = 0; i < 6; i = i + 1 {
          let _ = eng.dispatch(
            "child_then_parent_backfill",
            input=@engine.DispatchInput::new(
              params=Map([
                ("cid", @driver.SqlValue::Text("dc_\{i}")),
                ("pid", @driver.SqlValue::Text("dp_\{i}")),
                ("pcode", @driver.SqlValue::Text("PC_\{i}")),
                ("plabel", @driver.SqlValue::Text("PL_\{i}")),
                ("ts", @driver.SqlValue::Int((50 + i).to_int64())),
                ("val", @driver.SqlValue::Int((100 + i * 7).to_int64())),
              ]),
            ),
          ) catch {
            err => {
              err_cnt.val = err_cnt.val + 1
              fail("Conn 4 child_then_parent_backfill failed: \{err}")
            }
          }
        }
      })
    })
    assert_eq(err_cnt.val, 0)

    // 100% SQL ground-truth reconciliation across ALL 3 groups (0 drift!)
    // Group 1: decoy PK untouched, every host matches target, bucket sum matches SUM(mat_val)
    let decoy_t = s21_find_row(eng.read_table("r5m_target"), "C1")
    assert_eq(s21_row_int(decoy_t, "_version"), 1L)
    let g1_check = pg.query(
      "SELECT h.\"id\", h.\"mat_label\", t.\"label\" AS exp_lbl, h.\"mat_val\", t.\"val\" AS exp_val, h.\"doubled_val\" FROM \"r5m_host\" AS h LEFT JOIN \"r5m_target\" AS t ON h.\"target_code\" = t.\"code\" ORDER BY h.\"id\" COLLATE \"C\" ASC",
      [],
    )
    let mut exp_bkt_sum : Int64 = 0L
    for r in g1_check {
      assert_eq(s21_row_str(r, "mat_label"), s21_row_str(r, "exp_lbl"))
      assert_eq(s21_row_str(r, "mat_val"), s21_row_str(r, "exp_val"))
      if s21_row_str(r, "exp_val") == "<NULL>" {
        assert_eq(s21_row_str(r, "doubled_val"), "<NULL>")
      } else {
        let ev = s21_row_int(r, "exp_val")
        assert_eq(s21_row_int(r, "doubled_val"), ev * 2L)
        exp_bkt_sum = exp_bkt_sum + ev
      }
    }
    assert_eq(
      s21_row_int(s21_find_row(eng.read_table("r5m_bucket"), "b1"), "sum_val"),
      exp_bkt_sum,
    )

    // Group 2: late host reconciled with ALL 8 items (`cnt=8`, `sum_amt=96`, `earliest=5`, `latest=19`)
    let nh_row = s21_find_row(eng.read_table("r5m_nat_host"), "nh_late")
    assert_eq(s21_row_int(nh_row, "cnt"), 8L)
    assert_eq(s21_row_int(nh_row, "sum_amt"), 96L)
    assert_eq(s21_row_int(nh_row, "earliest_amt"), 5L)
    assert_eq(s21_row_int(nh_row, "latest_amt"), 19L)

    // Group 3: all 6 deferred-FK child+parent pairs backfilled accurately
    let dps = eng.read_table("r5m_def_parent")
    let dcs = eng.read_table("r5m_def_child")
    assert_eq(dps.length(), 6)
    assert_eq(dcs.length(), 6)
    for i = 0; i < 6; i = i + 1 {
      let dp = s21_find_row(dps, "dp_\{i}")
      let dc = s21_find_row(dcs, "dc_\{i}")
      let exp_v = (100 + i * 7).to_int64()
      assert_eq(s21_row_int(dp, "child_sum"), exp_v)
      assert_eq(s21_row_int(dp, "latest_val"), exp_v)
      assert_eq(s21_row_str(dc, "mat_plabel"), "PL_\{i}")
    }

    // Part B: All-member reader/writer advisory fairness gate (0 writer starvation, 0 NOWAIT bypass)
    let bucket_key : Int64 = 9001L
    let finish_order : Array[String] = []
    let r1_locked : Ref[Bool] = { val: false, }
    let release_r1 : Ref[Bool] = { val: false, }

    @async.with_task_group(fn(group) {
      // R1: acquires shared fairness gate and holds until W1 and R2 are both queued in pg_locks!
      group.spawn_bg(async fn() {
        let tx = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
        eng.acquire_fairness_gate(cap, tx, bucket_key, exclusive=false)
        r1_locked.val = true
        while !release_r1.val {
          @async.sleep(5)
        }
        finish_order.push("R1")
        pg.commit(tx)
      })
      // W1: waits for R1 lock, then requests exclusive fairness gate (queues behind R1)
      group.spawn_bg(async fn() {
        while !r1_locked.val {
          @async.sleep(5)
        }
        let tx = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
        eng.acquire_fairness_gate(cap, tx, bucket_key, exclusive=true)
        finish_order.push("W1")
        pg.commit(tx)
      })
      // Coordinator + R2: waits until W1 is visibly waiting in pg_locks, launches R2, waits until R2 is queued, then releases R1!
      group.spawn_bg(async fn() {
        while !r1_locked.val {
          @async.sleep(5)
        }
        // Wait until W1 (ExclusiveLock, granted=false) appears in pg_locks for bucket_key
        let mut w1_waiting = false
        for _step = 0; _step < 200; _step = _step + 1 {
          let lrows = pg.query(
            "SELECT COUNT(*) AS c FROM pg_locks WHERE database = (SELECT oid FROM pg_database WHERE datname = current_database()) AND locktype = 'advisory' AND objsubid = 1 AND mode = 'ExclusiveLock' AND granted = FALSE AND ((classid::bigint << 32) | objid::bigint) = $1::bigint",
            [@driver.SqlValue::Int(bucket_key)],
          )
          if lrows.length() > 0 && s21_row_int(lrows[0], "c") >= 1L {
            w1_waiting = true
            break
          }
          @async.sleep(5)
        }
        assert_true(w1_waiting)

        // Spawn R2 requesting shared gate AFTER W1 is queued
        group.spawn_bg(async fn() {
          let tx = pg.begin_transaction(@driver.IsolationLevel::ReadCommitted)
          eng.acquire_fairness_gate(cap, tx, bucket_key, exclusive=false)
          finish_order.push("R2")
          pg.commit(tx)
        })

        // Wait until R2 (ShareLock, granted=false) is queued behind W1 in pg_locks (proves R2 did NOT bypass W1!)
        let mut r2_queued = false
        for _step = 0; _step < 200; _step = _step + 1 {
          let lrows = pg.query(
            "SELECT COUNT(*) AS c FROM pg_locks WHERE database = (SELECT oid FROM pg_database WHERE datname = current_database()) AND locktype = 'advisory' AND objsubid = 1 AND mode = 'ShareLock' AND granted = FALSE AND ((classid::bigint << 32) | objid::bigint) = $1::bigint",
            [@driver.SqlValue::Int(bucket_key)],
          )
          if lrows.length() > 0 && s21_row_int(lrows[0], "c") >= 1L {
            r2_queued = true
            break
          }
          @async.sleep(5)
        }
        assert_true(r2_queued)
        release_r1.val = true
      })
    })
    // Strict fairness order: R1 finishes -> W1 acquires BEFORE R2 -> R2 finishes last (r2_bypassed == false!)
    assert_eq(finish_order, ["R1", "W1", "R2"])
  })
}

///|
/// Builds a Mode-C-eligible batch Lookup plan for `M in {1, 20, 1000}` O(1) SQL & 0 Seq Scan verification.
fn build_s22_o1_lookup_plan() -> @plan.CompiledPlan raise @plan.PlanError {
  let (auth_t, ent_t, (t_code, t_lbl, t_batch)) = @ontology.define_entity(
    S22LkpTarget::Witness,
    "o1_lkp_target",
    fn(m) {
      (
        m.fact_string("code"),
        m.registered_string("label"),
        m.registered_string("batch_tag"),
      )
    },
  )
  let (auth_h, _ent_h, (h_tcode, h_batch, h_mlbl)) = @ontology.define_entity(
    S22LkpHost::Witness,
    "o1_lkp_host",
    fn(m) {
      (
        m.registered_ref(
          ent_t,
          "target_code",
          parent_ref_col="code",
          nullable=true,
        ),
        m.registered_string("batch_tag"),
        m.derived_string("mat_label", nullable=true),
      )
    },
  )
  let t_spec = auth_t.build_spec(uniques=[
    @ontology.UniqueConstraint::UniqueCols(
      name="uq_o1_lkp_t_code",
      cols=ReadOnlyArray::from_array(["code"]),
    ),
  ])
  let h_spec = auth_h.build_spec(derived=[
    auth_h.define_derived(
      h_mlbl,
      @ontology.DerivedDef::Lookup(
        pointer_fk=@ontology.FkPair::new("target_code", parent_ref_col="code"),
        target_entity="o1_lkp_target",
        target_col="label",
      ),
    ),
  ])

  let b_t_batch = auth_t.export_birth(
    "b_t_batch",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_t, t_code, @ontology.Expr::ArgField("code")),
      @ontology.birth_set(auth_t, t_lbl, @ontology.Expr::ArgField("label")),
      @ontology.birth_set(auth_t, t_batch, @ontology.Expr::ArgField("batch")),
    ]),
  )
  let b_h_batch = auth_h.export_birth(
    "b_h_batch",
    body=@ontology.patch_stmt([
      @ontology.birth_set(auth_h, h_tcode, @ontology.Expr::ArgField("code")),
      @ontology.birth_set(auth_h, h_batch, @ontology.Expr::ArgField("batch")),
    ]),
  )
  let t_sw_batch = auth_h.export_transition(
    "t_sw_batch",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_h, h_tcode, @ontology.Expr::Param("new_code")),
    ]),
  )
  let t_ut_batch = auth_t.export_transition(
    "t_ut_batch",
    body=@ontology.patch_stmt([
      @ontology.patch_set(auth_t, t_lbl, @ontology.Expr::Param("new_label")),
    ]),
  )

  @plan.compile_modules([
    @ontology.SchemaModule::new("m_s22_o1_lkp", entities=[t_spec, h_spec], interactions=[
      @ontology.InteractionDecl::new("birth_targets", actions=[
        @ontology.bind_birth_action(
          "act_bt",
          b_t_batch,
          id_expr=@ontology.Expr::ArgField("id"),
          is_batch=true,
        ),
      ]),
      @ontology.InteractionDecl::new("birth_hosts", actions=[
        @ontology.bind_birth_action(
          "act_bh",
          b_h_batch,
          id_expr=@ontology.Expr::ArgField("id"),
          is_batch=true,
        ),
      ]),
      @ontology.InteractionDecl::new(
        "switch_hosts_by_batch",
        params=[
          s22_param("batch", @ontology.ColumnValueType::Text),
          s22_param("new_code", @ontology.ColumnValueType::Text, required=false),
        ],
        actions=[
          @ontology.bind_action(
            "act_swb",
            t_sw_batch,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="batch_tag",
              scalar=@ontology.ScalarRef::ParamScalar("batch"),
              extra_filter=None,
            ),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "update_targets_by_batch",
        params=[
          s22_param("batch", @ontology.ColumnValueType::Text),
          s22_param("new_label", @ontology.ColumnValueType::Text),
        ],
        actions=[
          @ontology.bind_action(
            "act_utb",
            t_ut_batch,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="batch_tag",
              scalar=@ontology.ScalarRef::ParamScalar("batch"),
              extra_filter=None,
            ),
          ),
        ],
      ),
      // Deferred FK: batch of M hosts born before M targets in ONE transaction!
      @ontology.InteractionDecl::new("birth_hosts_then_targets", actions=[
        @ontology.bind_birth_action(
          "act_def_bh",
          b_h_batch,
          id_expr=@ontology.Expr::ArgField("id"),
          is_batch=true,
          binding_ordinal=0,
        ),
        @ontology.bind_birth_action(
          "act_def_bt",
          b_t_batch,
          id_expr=@ontology.Expr::ArgField("id"),
          is_batch=true,
          binding_ordinal=1,
        ),
      ]),
    ]),
  ])
}

///|
/// Test 5: `O(1)` SQL / `bound_param_count` / `normalized_sql_templates` across `M in {1, 20, 1000}`
/// AND high-cardinality (5,000+ rows) PG 18.7 `EXPLAIN (COSTS OFF)` `0 Seq Scan` for BOTH:
/// (A) `KeyedProjection` (single-source birth, deactivation, and multi-source confluence);
/// (B) `Lookup` (host birth w/ target write anchor, pointer switch, target update reverse refresh,
///     and deferred-FK target-born-after-host backfill).
async test "m02_s22_05_o1_sql_params_templates_and_explain_zero_seq_scan" {
  @driver.with_isolated_pg_db("s22_05_o1", max_connections=4, async fn(pg_raw) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let cap = @kernel.Cap::mint()

    // =========================================================================
    // (A) KeyedProjection O(1) SQL + 0 Seq Scan on 5,000+ background rows
    // =========================================================================
    let kp_cap : SqlCaptureDriver = { inner: pg, captured: [], }
    let kp_cap_drv : &@driver.DatabaseDriver = kp_cap
    let kp_cnt = @driver.CountingDriver::new(kp_cap_drv)
    let kp_drv : &@driver.DatabaseDriver = kp_cnt
    let kp_eng = @engine.Engine::open(kp_drv, build_s22_kp_plan())

    // Seed 5,000 background rows into BOTH `kp_src_a` AND `kp_src_b` across 2,500 distinct natural keys
    let bg_a : Array[Array[(String, @driver.SqlValue)]] = []
    let bg_b : Array[Array[(String, @driver.SqlValue)]] = []
    for i = 0; i < 5000; i = i + 1 {
      bg_a.push([
        ("id", @driver.SqlValue::Text("bga_\{i}")),
        ("tenant", @driver.SqlValue::Text("bgt_\{i % 2500}")),
        ("bucket", @driver.SqlValue::Int(1L)),
        ("qty", @driver.SqlValue::Int(1L)),
        (
          "amt",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int(100),
            scale=2,
          ),
        ),
        ("batch_tag", @driver.SqlValue::Text("bg_b_\{i % 500}")),
        ("state", @driver.SqlValue::Text("active")),
      ])
      bg_b.push([
        ("id", @driver.SqlValue::Text("bgb_\{i}")),
        ("tenant", @driver.SqlValue::Text("bgt_\{i % 2500}")),
        ("bucket", @driver.SqlValue::Int(1L)),
        ("qty", @driver.SqlValue::Int(1L)),
        (
          "amt",
          @driver.SqlValue::decimal_from_unscaled(
            @bigint.BigInt::from_int(100),
            scale=2,
          ),
        ),
        ("batch_tag", @driver.SqlValue::Text("bg_bb_\{i % 500}")),
        ("state", @driver.SqlValue::Text("active")),
      ])
    }
    kp_eng.seed_rows(cap, "kp_src_a", bg_a)
    kp_eng.seed_rows(cap, "kp_src_b", bg_b)
    let _ = pg.execute("ANALYZE", [])

    let mut kp_birth_ref : @driver.SqlCountSnapshot? = None
    let mut kp_swap_ref : @driver.SqlCountSnapshot? = None
    let mut kp_deact_ref : @driver.SqlCountSnapshot? = None

    for m_size in [1, 20, 1000] {
      let a_items : Array[Map[String, @driver.SqlValue]] = []
      let b_items : Array[Map[String, @driver.SqlValue]] = []
      for j = 0; j < m_size; j = j + 1 {
        a_items.push(
          Map([
            ("id", @driver.SqlValue::Text("kpa_\{m_size}_\{j}")),
            ("tenant", @driver.SqlValue::Text("kt_\{m_size}_\{j}")),
            ("bucket", @driver.SqlValue::Int(99L)),
            ("qty", @driver.SqlValue::Int(3L)),
            (
              "amt",
              @driver.SqlValue::decimal_from_unscaled(
                @bigint.BigInt::from_int(150),
                scale=2,
              ),
            ),
            ("batch", @driver.SqlValue::Text("kb_a_\{m_size}")),
          ]),
        )
        b_items.push(
          Map([
            ("id", @driver.SqlValue::Text("kpb_\{m_size}_\{j}")),
            ("tenant", @driver.SqlValue::Text("kt_\{m_size}_\{j}")),
            ("bucket", @driver.SqlValue::Int(99L)),
            ("qty", @driver.SqlValue::Int(7L)),
            (
              "amt",
              @driver.SqlValue::decimal_from_unscaled(
                @bigint.BigInt::from_int(350),
                scale=2,
              ),
            ),
            ("batch", @driver.SqlValue::Text("kb_b_\{m_size}")),
          ]),
        )
      }

      // 1. KeyedProjection batch birth (M in {1, 20, 1000})
      kp_cap.captured.clear()
      kp_cnt.reset()
      let _ = kp_eng.dispatch(
        "add_a_batch",
        input=@engine.DispatchInput::new(
          batch_items=Map([("act_add_a", a_items)]),
        ),
      )
      let snap_b = kp_cnt.snapshot()
      match kp_birth_ref {
        None => kp_birth_ref = Some(snap_b)
        Some(base) => s22_assert_o1_snapshot_equal("kp_birth", base, snap_b)
      }
      if m_size == 20 {
        for stmt in kp_cap.captured {
          if !stmt.0.has_prefix("SET ") &&
            !stmt.0.has_prefix("LOCK TABLE ") &&
            !stmt.0.contains("pg_advisory") {
            s21_assert_no_seq_scan(pg, "kp_birth_M20", stmt.0, stmt.1)
          }
        }
      }

      // 2. KeyedProjection multi-source same-layer confluence swap (`SourceA -M` + `SourceB +M`)
      kp_cap.captured.clear()
      kp_cnt.reset()
      let _ = kp_eng.dispatch(
        "swap_a_to_b_same_layer",
        input=@engine.DispatchInput::new(
          params=Map([("batch", @driver.SqlValue::Text("kb_a_\{m_size}"))]),
          batch_items=Map([("act_swap_add_b", b_items)]),
        ),
      )
      let snap_s = kp_cnt.snapshot()
      match kp_swap_ref {
        None => kp_swap_ref = Some(snap_s)
        Some(base) => s22_assert_o1_snapshot_equal("kp_swap", base, snap_s)
      }
      if m_size == 20 {
        for stmt in kp_cap.captured {
          if !stmt.0.has_prefix("SET ") &&
            !stmt.0.has_prefix("LOCK TABLE ") &&
            !stmt.0.contains("pg_advisory") {
            s21_assert_no_seq_scan(pg, "kp_swap_M20", stmt.0, stmt.1)
          }
        }
      }

      // 3. KeyedProjection deactivation (`SourceB -M` -> deletes all M zero-mult rows)
      kp_cap.captured.clear()
      kp_cnt.reset()
      let _ = kp_eng.dispatch(
        "deact_b_by_batch",
        input=@engine.DispatchInput::new(
          params=Map([("batch", @driver.SqlValue::Text("kb_b_\{m_size}"))]),
        ),
      )
      let snap_d = kp_cnt.snapshot()
      match kp_deact_ref {
        None => kp_deact_ref = Some(snap_d)
        Some(base) => s22_assert_o1_snapshot_equal("kp_deact", base, snap_d)
      }
      if m_size == 20 {
        for stmt in kp_cap.captured {
          if !stmt.0.has_prefix("SET ") &&
            !stmt.0.has_prefix("LOCK TABLE ") &&
            !stmt.0.contains("pg_advisory") {
            s21_assert_no_seq_scan(pg, "kp_deact_M20", stmt.0, stmt.1)
          }
        }
      }
    }

    // =========================================================================
    // (B) Lookup O(1) SQL + 0 Seq Scan on 5,000+ background rows
    // =========================================================================
    s21_reset_public_schema(pg)
    let lkp_cap : SqlCaptureDriver = { inner: pg, captured: [], }
    let lkp_cap_drv : &@driver.DatabaseDriver = lkp_cap
    let lkp_cnt = @driver.CountingDriver::new(lkp_cap_drv)
    let lkp_drv : &@driver.DatabaseDriver = lkp_cnt
    let lkp_eng = @engine.Engine::open(lkp_drv, build_s22_o1_lookup_plan())

    // Seed 2,500 targets + 5,000 hosts
    let bg_t : Array[Array[(String, @driver.SqlValue)]] = []
    for i = 0; i < 2500; i = i + 1 {
      bg_t.push([
        ("id", @driver.SqlValue::Text("bgt_\{i}")),
        ("code", @driver.SqlValue::Text("BGC_\{i}")),
        ("label", @driver.SqlValue::Text("BGL_\{i}")),
        ("batch_tag", @driver.SqlValue::Text("bgtb_\{i % 500}")),
      ])
    }
    lkp_eng.seed_rows(cap, "o1_lkp_target", bg_t)
    let bg_h : Array[Array[(String, @driver.SqlValue)]] = []
    for i = 0; i < 5000; i = i + 1 {
      bg_h.push([
        ("id", @driver.SqlValue::Text("bgh_\{i}")),
        ("target_code", @driver.SqlValue::Text("BGC_\{i % 2500}")),
        ("batch_tag", @driver.SqlValue::Text("bghb_\{i % 500}")),
      ])
    }
    lkp_eng.seed_rows(cap, "o1_lkp_host", bg_h)
    let _ = pg.execute("ANALYZE", [])

    let mut lkp_birth_ref : @driver.SqlCountSnapshot? = None
    let mut lkp_switch_ref : @driver.SqlCountSnapshot? = None
    let mut lkp_rev_ref : @driver.SqlCountSnapshot? = None
    let mut lkp_def_ref : @driver.SqlCountSnapshot? = None

    for m_size in [1, 20, 1000] {
      // Seed target pair for birth + switch
      let t_seed : Array[Map[String, @driver.SqlValue]] = [
        Map([
          ("id", @driver.SqlValue::Text("ot_a_\{m_size}")),
          ("code", @driver.SqlValue::Text("OCA_\{m_size}")),
          ("label", @driver.SqlValue::Text("OLA_\{m_size}")),
          ("batch", @driver.SqlValue::Text("otb_a_\{m_size}")),
        ]),
        Map([
          ("id", @driver.SqlValue::Text("ot_b_\{m_size}")),
          ("code", @driver.SqlValue::Text("OCB_\{m_size}")),
          ("label", @driver.SqlValue::Text("OLB_\{m_size}")),
          ("batch", @driver.SqlValue::Text("otb_b_\{m_size}")),
        ]),
      ]
      let _ = lkp_eng.dispatch(
        "birth_targets",
        input=@engine.DispatchInput::new(batch_items=Map([("act_bt", t_seed)])),
      )

      // 1. Lookup host birth (M in {1, 20, 1000}) w/ Target Write Version-Bump Anchor
      let h_items : Array[Map[String, @driver.SqlValue]] = []
      for j = 0; j < m_size; j = j + 1 {
        h_items.push(
          Map([
            ("id", @driver.SqlValue::Text("oh_\{m_size}_\{j}")),
            ("code", @driver.SqlValue::Text("OCA_\{m_size}")),
            ("batch", @driver.SqlValue::Text("ohb_\{m_size}")),
          ]),
        )
      }
      lkp_cap.captured.clear()
      lkp_cnt.reset()
      let _ = lkp_eng.dispatch(
        "birth_hosts",
        input=@engine.DispatchInput::new(batch_items=Map([("act_bh", h_items)])),
      )
      let snap_hb = lkp_cnt.snapshot()
      match lkp_birth_ref {
        None => lkp_birth_ref = Some(snap_hb)
        Some(base) => s22_assert_o1_snapshot_equal("lkp_birth", base, snap_hb)
      }
      if m_size == 20 {
        for stmt in lkp_cap.captured {
          if !stmt.0.has_prefix("SET ") &&
            !stmt.0.has_prefix("LOCK TABLE ") &&
            !stmt.0.contains("pg_advisory") {
            s21_assert_no_seq_scan(pg, "lkp_birth_M20", stmt.0, stmt.1)
          }
        }
      }

      // 2. Lookup pointer switch on M hosts (`OCA -> OCB`) w/ Target Write Version-Bump Anchor
      lkp_cap.captured.clear()
      lkp_cnt.reset()
      let _ = lkp_eng.dispatch(
        "switch_hosts_by_batch",
        input=@engine.DispatchInput::new(
          params=Map([
            ("batch", @driver.SqlValue::Text("ohb_\{m_size}")),
            ("new_code", @driver.SqlValue::Text("OCB_\{m_size}")),
          ]),
        ),
      )
      let snap_sw = lkp_cnt.snapshot()
      match lkp_switch_ref {
        None => lkp_switch_ref = Some(snap_sw)
        Some(base) => s22_assert_o1_snapshot_equal("lkp_switch", base, snap_sw)
      }
      if m_size == 20 {
        for stmt in lkp_cap.captured {
          if !stmt.0.has_prefix("SET ") &&
            !stmt.0.has_prefix("LOCK TABLE ") &&
            !stmt.0.contains("pg_advisory") {
            s21_assert_no_seq_scan(pg, "lkp_switch_M20", stmt.0, stmt.1)
          }
        }
      }

      // 3. Lookup target update reverse-refreshing M hosts (`ORDER BY h."id" COLLATE "C" ASC FOR NO KEY UPDATE OF h`)
      lkp_cap.captured.clear()
      lkp_cnt.reset()
      let _ = lkp_eng.dispatch(
        "update_targets_by_batch",
        input=@engine.DispatchInput::new(
          params=Map([
            ("batch", @driver.SqlValue::Text("otb_b_\{m_size}")),
            ("new_label", @driver.SqlValue::Text("OLB_V2_\{m_size}")),
          ]),
        ),
      )
      let snap_rv = lkp_cnt.snapshot()
      match lkp_rev_ref {
        None => lkp_rev_ref = Some(snap_rv)
        Some(base) =>
          s22_assert_o1_snapshot_equal("lkp_reverse_refresh", base, snap_rv)
      }
      if m_size == 20 {
        for stmt in lkp_cap.captured {
          if !stmt.0.has_prefix("SET ") &&
            !stmt.0.has_prefix("LOCK TABLE ") &&
            !stmt.0.contains("pg_advisory") {
            s21_assert_no_seq_scan(pg, "lkp_reverse_M20", stmt.0, stmt.1)
          }
        }
      }

      // 4. Deferred-FK target-born-after-host backfill across M in {1, 20, 1000}
      let def_h : Array[Map[String, @driver.SqlValue]] = []
      let def_t : Array[Map[String, @driver.SqlValue]] = []
      for j = 0; j < m_size; j = j + 1 {
        def_h.push(
          Map([
            ("id", @driver.SqlValue::Text("dh_\{m_size}_\{j}")),
            ("code", @driver.SqlValue::Text("DC_\{m_size}_\{j}")),
            ("batch", @driver.SqlValue::Text("dhb_\{m_size}")),
          ]),
        )
        def_t.push(
          Map([
            ("id", @driver.SqlValue::Text("dt_\{m_size}_\{j}")),
            ("code", @driver.SqlValue::Text("DC_\{m_size}_\{j}")),
            ("label", @driver.SqlValue::Text("DL_\{m_size}_\{j}")),
            ("batch", @driver.SqlValue::Text("dtb_\{m_size}")),
          ]),
        )
      }
      lkp_cap.captured.clear()
      lkp_cnt.reset()
      let _ = lkp_eng.dispatch(
        "birth_hosts_then_targets",
        input=@engine.DispatchInput::new(
          batch_items=Map([("act_def_bh", def_h), ("act_def_bt", def_t)]),
        ),
      )
      let snap_df = lkp_cnt.snapshot()
      match lkp_def_ref {
        None => lkp_def_ref = Some(snap_df)
        Some(base) =>
          s22_assert_o1_snapshot_equal("lkp_deferred_backfill", base, snap_df)
      }
      if m_size == 20 {
        for stmt in lkp_cap.captured {
          if !stmt.0.has_prefix("SET ") &&
            !stmt.0.has_prefix("LOCK TABLE ") &&
            !stmt.0.contains("pg_advisory") {
            s21_assert_no_seq_scan(pg, "lkp_deferred_M20", stmt.0, stmt.1)
          }
        }
      }
      // Spot-check backfilled row
      let chk = pg.query(
        "SELECT \"mat_label\" FROM \"o1_lkp_host\" WHERE \"id\" = $1::text",
        [@driver.SqlValue::Text("dh_\{m_size}_0")],
      )
      assert_eq(s21_row_str(chk[0], "mat_label"), "DL_\{m_size}_0")
    }
  })
}
