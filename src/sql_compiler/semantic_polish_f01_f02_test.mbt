///|
/// Regression tests for `M-01-S1` (`F-01` & `F-02`) in `src/sql_compiler`:
/// - `F-01`: `compile_is_live_exists_sql` emits `" AND FALSE"` when `live_col=Some(_)` and
///   `live_states=[]`, preserving outer `CASE WHEN (...) IS NULL THEN NULL::boolean` 3VL.
/// - `F-02`: `compile_read_query` allocates parameter slots 1-to-1 with actually emitted SQL
///   `$1..$N` placeholders across ALL `VisibleOr` query shapes (`TargetCol`, `JoinCol`,
///   `RelExists`/`RelCountCmp`, `is_count_query=true` + `CountOnly`, `OnlyToExclude`,
///   unconditional sibling `Allow(shows_cols, AllowAll)`, multi-col `forced_false`, nested `VisibleOr`).

///|
priv enum SpSqlRoot {
  W
}

///|
priv enum SpSqlJoin {
  W
}

///|
priv enum SpSqlChild {
  W
}

///|
fn sp_sql_param(
  name : String,
  value_type : @ontology.ColumnValueType,
) -> @ontology.ParamDecl {
  { name, value_type, required: true, }
}

///|
/// Scans a compiled PostgreSQL SQL string (skipping single-quoted literals) and returns
/// the sorted unique set of `$k` parameter indices actually referenced in the SQL text.
fn sp_sql_referenced_slots(sql : String) -> Array[Int32] {
  let chars = sql.to_array()
  let n = chars.length()
  let seen : Map[Int32, Bool] = Map([])
  let out : Array[Int32] = []
  let mut i = 0
  let mut in_sq = false
  while i < n {
    let ch = chars[i]
    if in_sq {
      if ch == '\'' {
        if i + 1 < n && chars[i + 1] == '\'' {
          i = i + 2
          continue
        }
        in_sq = false
      }
      i = i + 1
      continue
    }
    if ch == '\'' {
      in_sq = true
      i = i + 1
      continue
    }
    if ch == '$' && i + 1 < n {
      let d0 = chars[i + 1]
      if d0 >= '1' && d0 <= '9' {
        let mut num = d0.to_int() - '0'.to_int()
        let mut j = i + 2
        while j < n && chars[j] >= '0' && chars[j] <= '9' {
          num = num * 10 + (chars[j].to_int() - '0'.to_int())
          j = j + 1
        }
        if !seen.contains(num) {
          seen[num] = true
          out.push(num)
        }
        i = j
        continue
      }
    }
    i = i + 1
  }
  out.sort()
  out
}

///|
fn sp_format_int_list(xs : Array[Int32]) -> String {
  let buf = StringBuilder()
  buf.write_char('[')
  for i = 0; i < xs.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(", ")
    }
    buf.write_string("\{xs[i]}")
  }
  buf.write_char(']')
  buf.to_string()
}

///|
fn assert_sql_slots_exact_1_to_1(
  label : String,
  crq : @sql_compiler.CompiledReadQuery,
  expected_count : Int32,
) -> Unit raise Error {
  let refs = sp_sql_referenced_slots(crq.sql)
  let expected : Array[Int32] = []
  for k = 1; k <= expected_count; k = k + 1 {
    expected.push(k)
  }
  if crq.bindings.length() != expected_count || refs != expected {
    fail(
      "[\{label}] slot mismatch: bindings=\{crq.bindings.length()}, expected=\{expected_count}, sql_refs=\{sp_format_int_list(refs)}, sql=\{crq.sql}",
    )
  }
}

///|
test "m01_s1_f01_is_live_entity_empty_states_sql" {
  // Empty live_states with live_col=Some("status") MUST emit AND FALSE (fail-closed)
  // while keeping CASE WHEN (...) IS NULL THEN NULL::boolean for 3VL parity with RefOracleDb.
  let empty_states_sql = @sql_compiler.compile_policy_expr_sql(
    @ontology.PolicyExpr::IsLiveEntity(
      subject_entity="user",
      subject_expr=@ontology.Expr::TargetCol(entity="doc", col="owner_id"),
      live_col=Some("status"),
      live_states=ReadOnlyArray::from_array([]),
    ),
    table_alias="t",
  )
  assert_eq(
    empty_states_sql, "(CASE WHEN (t.\"owner_id\") IS NULL THEN NULL::boolean ELSE EXISTS (SELECT 1 FROM \"user\" AS _lv WHERE _lv.\"id\" = (t.\"owner_id\") AND _lv.\"_erased\" = FALSE AND FALSE) END)",
  )

  // Non-empty live_states still emits IN (...) without AND FALSE
  let active_sql = @sql_compiler.compile_policy_expr_sql(
    @ontology.PolicyExpr::IsLiveEntity(
      subject_entity="user",
      subject_expr=@ontology.Expr::TargetCol(entity="doc", col="owner_id"),
      live_col=Some("status"),
      live_states=ReadOnlyArray::from_array(["active", "trial"]),
    ),
    table_alias="t",
  )
  assert_true(active_sql.contains("AND _lv.\"status\" IN ('active', 'trial')"))
  assert_false(active_sql.contains("AND FALSE"))

  // live_col=None with empty live_states still checks only _erased = FALSE (no AND FALSE)
  let no_col_sql = @sql_compiler.compile_policy_expr_sql(
    @ontology.PolicyExpr::IsLiveEntity(
      subject_entity="user",
      subject_expr=@ontology.Expr::TargetCol(entity="doc", col="owner_id"),
      live_col=None,
      live_states=ReadOnlyArray::from_array([]),
    ),
    table_alias="t",
  )
  assert_eq(
    no_col_sql, "(CASE WHEN (t.\"owner_id\") IS NULL THEN NULL::boolean ELSE EXISTS (SELECT 1 FROM \"user\" AS _lv WHERE _lv.\"id\" = (t.\"owner_id\") AND _lv.\"_erased\" = FALSE) END)",
  )
}

///|
test "m01_s1_f02_visible_or_exact_slot_allocation_sql" {
  let (auth_j, ent_j, (_j_pub, _j_priv, _j_owner, _j_denied)) = @ontology.define_entity(
    SpSqlJoin::W,
    "sp_vo_join",
    fn(m) {
      let jpub = m.registered_string("jpub")
      let jpriv = m.registered_string("jpriv")
      let jowner = m.fact_string("jowner")
      let jdenied = m.registered_string("jdenied")
      (jpub, jpriv, jowner, jdenied)
    },
  )
  let (
    auth_r,
    ent_r,
    (r_pub, _r_priv, _r_ungranted, _r_owner, _r_blocked, _r_jfk, _r_cnt),
  ) = @ontology.define_entity(SpSqlRoot::W, "sp_vo_root", fn(m) {
    let pub_col = m.registered_string("pub_col")
    let priv_col = m.registered_string("priv_col")
    let ungranted = m.registered_string("ungranted_col")
    let owner = m.fact_string("owner_id")
    let blocked = m.registered_string("blocked_by", nullable=true)
    let jfk = m.fact_ref(ent_j, "join_id", nullable=true)
    let cnt = m.registered_int("expected_cnt")
    (pub_col, priv_col, ungranted, owner, blocked, jfk, cnt)
  })
  let (auth_c, _ent_c, (_c_rfk, _c_pub, _c_priv, _c_owner)) = @ontology.define_entity(
    SpSqlChild::W,
    "sp_vo_child",
    fn(m) {
      let rfk = m.fact_ref(ent_r, "root_id")
      let cpub = m.registered_string("cpub")
      let cpriv = m.registered_string("cpriv")
      let cowner = m.fact_string("cowner")
      (rfk, cpub, cpriv, cowner)
    },
  )
  let _ = r_pub
  let spec_r = auth_r.build_spec()
  let spec_j = auth_j.build_spec()
  let spec_c = auth_c.build_spec()

  let pol_r_pub = @ontology.PolicySpec::new(
    name="pol_r_pub",
    entity="sp_vo_root",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["pub_col", "join_id"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_r_priv = @ontology.PolicySpec::new(
    name="pol_r_priv",
    entity="sp_vo_root",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["priv_col", "expected_cnt", "join_id"],
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="sp_vo_root", col="owner_id"),
        @ontology.Expr::CallerId,
      ),
    ),
  )
  let pol_r_denied = @ontology.PolicySpec::new(
    name="pol_r_denied",
    entity="sp_vo_root",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["ungranted_col", "join_id"],
    predicate=@ontology.PolicyExpr::DenyAll,
  )
  let pol_r_excl = @ontology.PolicySpec::new(
    name="pol_r_excl",
    entity="sp_vo_root",
    mode=@ontology.PolicyMode::OnlyToExclude,
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="sp_vo_root", col="blocked_by"),
        @ontology.Expr::CallerId,
      ),
    ),
  )
  let pol_r_priv_param = @ontology.PolicySpec::new(
    name="pol_r_priv_param",
    entity="sp_vo_root",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["priv_col"],
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="sp_vo_root", col="owner_id"),
        @ontology.Expr::Param("owner"),
      ),
    ),
  )
  let pol_j_pub = @ontology.PolicySpec::new(
    name="pol_j_pub",
    entity="sp_vo_join",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["jpub"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_j_priv = @ontology.PolicySpec::new(
    name="pol_j_priv",
    entity="sp_vo_join",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["jpriv"],
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="sp_vo_join", col="jowner"),
        @ontology.Expr::CallerId,
      ),
    ),
  )
  let pol_j_denied = @ontology.PolicySpec::new(
    name="pol_j_denied",
    entity="sp_vo_join",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["jdenied"],
    predicate=@ontology.PolicyExpr::DenyAll,
  )
  let pol_c_pub = @ontology.PolicySpec::new(
    name="pol_c_pub",
    entity="sp_vo_child",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["cpub", "root_id"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_c_priv = @ontology.PolicySpec::new(
    name="pol_c_priv",
    entity="sp_vo_child",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["cpriv", "root_id"],
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="sp_vo_child", col="cowner"),
        @ontology.Expr::CallerId,
      ),
    ),
  )

  let q_root_pub_vo = @ontology.QuerySpec::new(
    name="q_root_pub_vo",
    entity="sp_vo_root",
    projections=[],
    computed_projections=[
      (
        "v_pub",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::TargetCol(entity="sp_vo_root", col="pub_col"),
          fallback=@ontology.Expr::LitString("hidden"),
        ),
      ),
    ],
  )
  let q_root_priv_vo = @ontology.QuerySpec::new(
    name="q_root_priv_vo",
    entity="sp_vo_root",
    projections=[],
    computed_projections=[
      (
        "v_priv",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::TargetCol(
            entity="sp_vo_root",
            col="priv_col",
          ),
          fallback=@ontology.Expr::LitString("hidden"),
        ),
      ),
    ],
  )
  // Multi-col forced_false (N-01): ungranted_col is FALSE -> entire VisibleOr collapses to fallback,
  // consuming 0 slots from priv_col's CallerId policy!
  let q_forced_false_vo = @ontology.QuerySpec::new(
    name="q_forced_false_vo",
    entity="sp_vo_root",
    projections=[],
    computed_projections=[
      (
        "v_ff",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::TargetCol(entity="sp_vo_root", col="ungranted_col"),
            @ontology.Expr::TargetCol(entity="sp_vo_root", col="priv_col"),
          ),
          fallback=@ontology.Expr::LitString("fallback"),
        ),
      ),
    ],
  )
  // Nested VisibleOr where outer col_expr ("pub_col") is AlwaysTrue -> fallback never emitted
  let q_nested_outer_true = @ontology.QuerySpec::new(
    name="q_nested_outer_true",
    entity="sp_vo_root",
    projections=[],
    computed_projections=[
      (
        "v_nest",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::TargetCol(entity="sp_vo_root", col="pub_col"),
          fallback=@ontology.Expr::VisibleOr(
            col_expr=@ontology.Expr::TargetCol(
              entity="sp_vo_root",
              col="priv_col",
            ),
            fallback=@ontology.Expr::LitString("inner_fb"),
          ),
        ),
      ),
    ],
  )
  // Join hop NOT referenced in VisibleOr + JoinCol on jpub (AllowAll) vs jpriv (CallerId) vs forced_false
  let hop_j = @ontology.QueryJoinHop::new(
    join_alias="j",
    from_fk_col="join_id",
    target_entity="sp_vo_join",
  )
  let q_join_unreferenced_vo = @ontology.QuerySpec::new(
    name="q_join_unreferenced_vo",
    entity="sp_vo_root",
    joins=[hop_j],
    projections=[],
    computed_projections=[
      (
        "v_pub",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::TargetCol(entity="sp_vo_root", col="pub_col"),
          fallback=@ontology.Expr::LitString("hidden"),
        ),
      ),
    ],
  )
  let q_join_pub_vo = @ontology.QuerySpec::new(
    name="q_join_pub_vo",
    entity="sp_vo_root",
    joins=[hop_j],
    projections=[],
    computed_projections=[
      (
        "v_jpub",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::JoinCol(join_alias="j", col="jpub"),
          fallback=@ontology.Expr::LitString("hidden"),
        ),
      ),
    ],
  )
  let q_join_priv_vo = @ontology.QuerySpec::new(
    name="q_join_priv_vo",
    entity="sp_vo_root",
    joins=[hop_j],
    projections=[],
    computed_projections=[
      (
        "v_jpriv",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::JoinCol(join_alias="j", col="jpriv"),
          fallback=@ontology.Expr::LitString("hidden"),
        ),
      ),
    ],
  )
  let q_join_forced_false_vo = @ontology.QuerySpec::new(
    name="q_join_forced_false_vo",
    entity="sp_vo_root",
    joins=[hop_j],
    projections=[],
    computed_projections=[
      (
        "v_jff",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::JoinCol(join_alias="j", col="jdenied"),
            @ontology.Expr::JoinCol(join_alias="j", col="jpriv"),
          ),
          fallback=@ontology.Expr::LitString("hidden"),
        ),
      ),
    ],
  )
  // RelExists & RelCountCmp shapes
  let q_rel_pub_vo = @ontology.QuerySpec::new(
    name="q_rel_pub_vo",
    entity="sp_vo_root",
    projections=[],
    rel_filters=[
      @ontology.QueryRelFilter::RelExists(
        target_entity="sp_vo_child",
        target_fk_col="root_id",
        root_ref_col="id",
        predicate=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::VisibleOr(
              col_expr=@ontology.Expr::TargetCol(
                entity="sp_vo_child",
                col="cpub",
              ),
              fallback=@ontology.Expr::LitString(""),
            ),
            @ontology.Expr::LitString("ok"),
          ),
        ),
      ),
    ],
  )
  let q_rel_priv_vo = @ontology.QuerySpec::new(
    name="q_rel_priv_vo",
    entity="sp_vo_root",
    projections=[],
    rel_filters=[
      @ontology.QueryRelFilter::RelExists(
        target_entity="sp_vo_child",
        target_fk_col="root_id",
        root_ref_col="id",
        predicate=Some(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::VisibleOr(
              col_expr=@ontology.Expr::TargetCol(
                entity="sp_vo_child",
                col="cpriv",
              ),
              fallback=@ontology.Expr::LitString(""),
            ),
            @ontology.Expr::LitString("ok"),
          ),
        ),
      ),
    ],
  )
  let q_rel_cnt_rhs_priv_vo = @ontology.QuerySpec::new(
    name="q_rel_cnt_rhs_priv_vo",
    entity="sp_vo_root",
    projections=[],
    rel_filters=[
      @ontology.QueryRelFilter::RelCountCmp(
        target_entity="sp_vo_child",
        target_fk_col="root_id",
        root_ref_col="id",
        predicate=None,
        op=@ontology.BinaryOp::Gte,
        rhs=@ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::TargetCol(
            entity="sp_vo_root",
            col="expected_cnt",
          ),
          fallback=@ontology.Expr::LitInt(0L),
        ),
      ),
    ],
  )

  let mod_base = @ontology.SchemaModule::new(
    "sp_vo_base",
    entities=[spec_r, spec_j, spec_c],
    policies=[
      pol_r_pub, pol_r_priv, pol_r_denied, pol_j_pub, pol_j_priv, pol_j_denied, pol_c_pub,
      pol_c_priv,
    ],
    queries=[
      q_root_pub_vo, q_root_priv_vo, q_forced_false_vo, q_nested_outer_true, q_join_unreferenced_vo,
      q_join_pub_vo, q_join_priv_vo, q_join_forced_false_vo, q_rel_pub_vo, q_rel_priv_vo,
      q_rel_cnt_rhs_priv_vo,
    ],
  )
  let plan_base = @plan.compile_modules([mod_base])

  fn compile_q(
    plan : @plan.CompiledPlan,
    q : @ontology.QuerySpec,
  ) -> @sql_compiler.CompiledReadQuery {
    let cqp = plan.compiled_query(q.name).unwrap()
    @sql_compiler.compile_read_query(plan, q, cqp)
  }

  // Root shapes
  assert_sql_slots_exact_1_to_1(
    "root_pub_vo",
    compile_q(plan_base, q_root_pub_vo),
    0,
  )
  assert_sql_slots_exact_1_to_1(
    "root_priv_vo",
    compile_q(plan_base, q_root_priv_vo),
    1,
  )
  assert_sql_slots_exact_1_to_1(
    "forced_false_vo",
    compile_q(plan_base, q_forced_false_vo),
    0,
  )
  assert_sql_slots_exact_1_to_1(
    "nested_outer_true",
    compile_q(plan_base, q_nested_outer_true),
    0,
  )
  // Join shapes
  assert_sql_slots_exact_1_to_1(
    "join_unreferenced_vo",
    compile_q(plan_base, q_join_unreferenced_vo),
    0,
  )
  assert_sql_slots_exact_1_to_1(
    "join_pub_vo",
    compile_q(plan_base, q_join_pub_vo),
    0,
  )
  assert_sql_slots_exact_1_to_1(
    "join_priv_vo",
    compile_q(plan_base, q_join_priv_vo),
    1,
  )
  assert_sql_slots_exact_1_to_1(
    "join_forced_false_vo",
    compile_q(plan_base, q_join_forced_false_vo),
    0,
  )
  // RelExists & RelCountCmp shapes
  assert_sql_slots_exact_1_to_1(
    "rel_pub_vo",
    compile_q(plan_base, q_rel_pub_vo),
    0,
  )
  assert_sql_slots_exact_1_to_1(
    "rel_priv_vo",
    compile_q(plan_base, q_rel_priv_vo),
    1,
  )
  assert_sql_slots_exact_1_to_1(
    "rel_cnt_rhs_priv_vo",
    compile_q(plan_base, q_rel_cnt_rhs_priv_vo),
    1,
  )

  // OnlyToExclude(CallerId) + Allow(shows_cols=["pub_col"], AllowAll) + sibling Allow(shows_cols=["priv_col"], Param("owner")):
  // VisibleOr on pub_col MUST emit OnlyToExclude ($1=CallerId) and ZERO Param("owner") slot!
  let q_excl_pub_vo = @ontology.QuerySpec::new(
    name="q_excl_pub_vo",
    entity="sp_vo_root",
    params=[sp_sql_param("owner", @ontology.ColumnValueType::Text)],
    projections=[],
    computed_projections=[
      (
        "v_pub",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::TargetCol(entity="sp_vo_root", col="pub_col"),
          fallback=@ontology.Expr::LitString("hidden"),
        ),
      ),
    ],
  )
  let plan_excl = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "sp_vo_excl",
      entities=[spec_r, spec_j],
      policies=[pol_r_pub, pol_r_priv_param, pol_r_excl, pol_j_pub],
      queries=[q_excl_pub_vo],
    ),
  ])
  assert_sql_slots_exact_1_to_1(
    "excl_pub_vo",
    compile_q(plan_excl, q_excl_pub_vo),
    1,
  )

  // CountOnly(AllowAll) + Allow(shows_cols=["priv_col"], CallerId) + is_count_query=true (COUNT(*))
  // with VisibleOr("priv_col") in q.filter (N-01): MUST allocate CallerId slot ($1) even when is_count_query=true!
  let pol_r_count = @ontology.PolicySpec::new(
    name="pol_r_count",
    entity="sp_vo_root",
    mode=@ontology.PolicyMode::CountOnly,
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let q_count_priv_vo = @ontology.QuerySpec::new(
    name="q_count_priv_vo",
    entity="sp_vo_root",
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::VisibleOr(
            col_expr=@ontology.Expr::TargetCol(
              entity="sp_vo_root",
              col="priv_col",
            ),
            fallback=@ontology.Expr::LitString("hidden"),
          ),
          @ontology.Expr::LitString("secret_hit"),
        ),
      ),
    ),
    aggregates=[{ op: @ontology.QueryAggOp::CountAll, output_name: "total", }],
  )
  let q_count_pub_vo = @ontology.QuerySpec::new(
    name="q_count_pub_vo",
    entity="sp_vo_root",
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::VisibleOr(
            col_expr=@ontology.Expr::TargetCol(
              entity="sp_vo_root",
              col="pub_col",
            ),
            fallback=@ontology.Expr::LitString("hidden"),
          ),
          @ontology.Expr::LitString("ok"),
        ),
      ),
    ),
    aggregates=[{ op: @ontology.QueryAggOp::CountAll, output_name: "total", }],
  )
  let plan_cnt = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "sp_vo_cnt",
      entities=[spec_r, spec_j],
      policies=[pol_r_count, pol_r_pub, pol_r_priv, pol_j_pub],
      queries=[q_count_priv_vo, q_count_pub_vo],
    ),
  ])
  assert_sql_slots_exact_1_to_1(
    "count_priv_vo",
    compile_q(plan_cnt, q_count_priv_vo),
    1,
  )
  assert_sql_slots_exact_1_to_1(
    "count_pub_vo",
    compile_q(plan_cnt, q_count_pub_vo),
    0,
  )
}
