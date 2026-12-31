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
/// Universal slot-completeness invariant verifier (`F-02b` / `REQ-02`):
/// lexically scans `crq.sql` (skipping single-quoted literals including `''` escapes)
/// and asserts the referenced `$k` placeholder set equals `[1, 2, ..., crq.bindings.length()]`
/// with zero dangling bindings and zero out-of-range placeholders.
fn assert_contiguous_used_slots(
  label : String,
  crq : @sql_compiler.CompiledReadQuery,
) -> Unit raise Error {
  let refs = sp_sql_referenced_slots(crq.sql)
  let expected : Array[Int32] = []
  for k = 1; k <= crq.bindings.length(); k = k + 1 {
    expected.push(k)
  }
  if refs != expected {
    fail(
      "[\{label}] non-contiguous or dangling SQL slots: bindings=\{crq.bindings.length()}, sql_refs=\{sp_format_int_list(refs)}, sql=\{crq.sql}",
    )
  }
}

///|
fn assert_sql_slots_exact_1_to_1(
  label : String,
  crq : @sql_compiler.CompiledReadQuery,
  expected_count : Int32,
) -> Unit raise Error {
  assert_contiguous_used_slots(label, crq)
  if crq.bindings.length() != expected_count {
    let refs = sp_sql_referenced_slots(crq.sql)
    fail(
      "[\{label}] slot count mismatch: bindings=\{crq.bindings.length()}, expected=\{expected_count}, sql_refs=\{sp_format_int_list(refs)}, sql=\{crq.sql}",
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

///|
priv enum SpF02bVec {
  W
}

///|
priv enum SpF02bSubjA {
  W
}

///|
priv enum SpF02bSubjB {
  W
}

///|
test "m01_s1_f02b_single_source_lazy_slots_sql" {
  let (auth_j, ent_j, (_j_pub, _j_priv, _j_owner, _j_denied)) = @ontology.define_entity(
    SpSqlJoin::W,
    "f02b_join",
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
    _ent_r,
    (r_pub, _r_priv, _r_ungranted, _r_owner, _r_grp, _r_jfk, _r_ts, _r_vec),
  ) = @ontology.define_entity(SpSqlRoot::W, "f02b_root", fn(m) {
    let pub_col = m.registered_string("pub_col")
    let priv_col = m.registered_string("priv_col")
    let ungranted = m.registered_string("ungranted_col")
    let owner = m.fact_string("owner_id")
    let grp = m.registered_string("grp_col")
    let jfk = m.fact_ref(ent_j, "join_id", nullable=true)
    let ts = m.registered_timestamp("ts_col")
    let vec = m.registered_vector("emb", dims=3, nullable=true)
    (pub_col, priv_col, ungranted, owner, grp, jfk, ts, vec)
  })
  let (auth_v, _ent_v, (v_pub, _v_vec)) = @ontology.define_entity(
    SpF02bVec::W,
    "f02b_pub_vec",
    fn(m) {
      (
        m.registered_string("pub_col"),
        m.registered_vector("emb", dims=3, nullable=true),
      )
    },
  )
  let _ = v_pub
  let spec_r = auth_r.build_spec()
  let spec_j = auth_j.build_spec()
  let spec_v = auth_v.build_spec()

  let pol_r_pub = @ontology.PolicySpec::new(
    name="pol_f02b_r_pub",
    entity="f02b_root",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["pub_col", "grp_col", "join_id", "ts_col", "emb"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_r_priv = @ontology.PolicySpec::new(
    name="pol_f02b_r_priv",
    entity="f02b_root",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["pub_col", "grp_col", "join_id", "ts_col", "emb", "priv_col"],
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="f02b_root", col="owner_id"),
        @ontology.Expr::CallerId,
      ),
    ),
  )
  let pol_r_denied = @ontology.PolicySpec::new(
    name="pol_f02b_r_denied",
    entity="f02b_root",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=[
      "pub_col", "grp_col", "join_id", "ts_col", "emb", "ungranted_col",
    ],
    predicate=@ontology.PolicyExpr::DenyAll,
  )
  let pol_j_pub = @ontology.PolicySpec::new(
    name="pol_f02b_j_pub",
    entity="f02b_join",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["jpub"],
    predicate=@ontology.PolicyExpr::AllowAll,
  )
  let pol_j_priv = @ontology.PolicySpec::new(
    name="pol_f02b_j_priv",
    entity="f02b_join",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["jpriv"],
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="f02b_join", col="jowner"),
        @ontology.Expr::CallerId,
      ),
    ),
  )
  let pol_j_denied = @ontology.PolicySpec::new(
    name="pol_f02b_j_denied",
    entity="f02b_join",
    mode=@ontology.PolicyMode::Allow,
    shows_cols=["jdenied"],
    predicate=@ontology.PolicyExpr::DenyAll,
  )

  let hop_j = @ontology.QueryJoinHop::new(
    join_alias="j",
    from_fk_col="join_id",
    target_entity="f02b_join",
  )

  // 1) VO_INNER_A1: AlwaysTrue VisibleOr with fallback containing Param (plus zero-col-ref literal col_expr)
  let q_vo_inner_a1 = @ontology.QuerySpec::new(
    name="q_f02b_vo_inner_a1",
    entity="f02b_root",
    params=[sp_sql_param("fb_p", @ontology.ColumnValueType::Text)],
    projections=[],
    computed_projections=[
      (
        "v_a1",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::TargetCol(entity="f02b_root", col="pub_col"),
          fallback=@ontology.Expr::Param("fb_p"),
        ),
      ),
      (
        "v_a1_lit",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::LitString("const_val"),
          fallback=@ontology.Expr::Param("fb_p"),
        ),
      ),
    ],
  )
  // 2) VO_INNER_A2: AlwaysTrue VisibleOr with fallback containing CallerId
  let q_vo_inner_a2 = @ontology.QuerySpec::new(
    name="q_f02b_vo_inner_a2",
    entity="f02b_root",
    projections=[],
    computed_projections=[
      (
        "v_a2",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::TargetCol(entity="f02b_root", col="pub_col"),
          fallback=@ontology.Expr::CallerId,
        ),
      ),
    ],
  )
  // 3) VO_INNER_B1 (no join): forced_false VisibleOr with col_expr containing Param & CallerId
  let q_vo_inner_b1_nojoin = @ontology.QuerySpec::new(
    name="q_f02b_vo_inner_b1_nojoin",
    entity="f02b_root",
    params=[sp_sql_param("dead_p", @ontology.ColumnValueType::Text)],
    projections=[],
    computed_projections=[
      (
        "v_b1_p",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::TargetCol(entity="f02b_root", col="ungranted_col"),
            @ontology.Expr::Param("dead_p"),
          ),
          fallback=@ontology.Expr::LitString("fb"),
        ),
      ),
      (
        "v_b1_c",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::TargetCol(entity="f02b_root", col="ungranted_col"),
            @ontology.Expr::CallerId,
          ),
          fallback=@ontology.Expr::LitString("fb2"),
        ),
      ),
    ],
  )
  // 4) VO_INNER_B1 (simple JoinCol witness in filter & non-filter context):
  // `build_branch_aware_join_witness_sql` emits zero-param `"j"."id" IS NOT NULL`, so `dead_p` MUST NOT be bound.
  let q_vo_inner_b1_simple_join = @ontology.QuerySpec::new(
    name="q_f02b_vo_inner_b1_simple_join",
    entity="f02b_root",
    params=[sp_sql_param("dead_p", @ontology.ColumnValueType::Text)],
    joins=[hop_j],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::VisibleOr(
            col_expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Add,
              @ontology.Expr::JoinCol(join_alias="j", col="jdenied"),
              @ontology.Expr::Param("dead_p"),
            ),
            fallback=@ontology.Expr::LitString("fb"),
          ),
          @ontology.Expr::LitString("fb"),
        ),
      ),
    ),
    projections=[],
    computed_projections=[
      (
        "v_b1_proj",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Add,
            @ontology.Expr::JoinCol(join_alias="j", col="jdenied"),
            @ontology.Expr::Param("dead_p"),
          ),
          fallback=@ontology.Expr::LitString("fb"),
        ),
      ),
    ],
  )
  // 5) VO_INNER_B1 (branch-aware witness WITH live param `cond_p` and dead param `dead_p`):
  //    And / Or / Coalesce / IfElse with `wa != wb` / `wt != we`
  let q_vo_b1_branch_and = @ontology.QuerySpec::new(
    name="q_f02b_vo_b1_branch_and",
    entity="f02b_root",
    params=[
      sp_sql_param("cond_p", @ontology.ColumnValueType::Text),
      sp_sql_param("dead_r", @ontology.ColumnValueType::Text),
    ],
    joins=[hop_j],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::And,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="f02b_root", col="ungranted_col"),
              @ontology.Expr::Param("cond_p"),
            ),
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::JoinCol(join_alias="j", col="jdenied"),
              @ontology.Expr::Param("dead_r"),
            ),
          ),
          fallback=@ontology.Expr::LitBool(true),
        ),
      ),
    ),
    projections=[],
  )
  let q_vo_b1_branch_or = @ontology.QuerySpec::new(
    name="q_f02b_vo_b1_branch_or",
    entity="f02b_root",
    params=[
      sp_sql_param("cond_p", @ontology.ColumnValueType::Text),
      sp_sql_param("dead_r", @ontology.ColumnValueType::Text),
    ],
    joins=[hop_j],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::Binary(
            @ontology.BinaryOp::Or,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::TargetCol(entity="f02b_root", col="ungranted_col"),
              @ontology.Expr::Param("cond_p"),
            ),
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::JoinCol(join_alias="j", col="jdenied"),
              @ontology.Expr::Param("dead_r"),
            ),
          ),
          fallback=@ontology.Expr::LitBool(true),
        ),
      ),
    ),
    projections=[],
  )
  let q_vo_b1_branch_coalesce = @ontology.QuerySpec::new(
    name="q_f02b_vo_b1_branch_coalesce",
    entity="f02b_root",
    params=[
      sp_sql_param("cond_p", @ontology.ColumnValueType::Text),
      sp_sql_param("dead_r", @ontology.ColumnValueType::Text),
    ],
    joins=[hop_j],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::VisibleOr(
            col_expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Coalesce,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Add,
                @ontology.Expr::TargetCol(
                  entity="f02b_root",
                  col="ungranted_col",
                ),
                @ontology.Expr::Param("cond_p"),
              ),
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Add,
                @ontology.Expr::JoinCol(join_alias="j", col="jdenied"),
                @ontology.Expr::Param("dead_r"),
              ),
            ),
            fallback=@ontology.Expr::LitString("fb"),
          ),
          @ontology.Expr::LitString("fb"),
        ),
      ),
    ),
    projections=[],
  )
  let q_vo_b1_branch_ifelse = @ontology.QuerySpec::new(
    name="q_f02b_vo_b1_branch_ifelse",
    entity="f02b_root",
    params=[
      sp_sql_param("cond_p", @ontology.ColumnValueType::Text),
      sp_sql_param("dead_t", @ontology.ColumnValueType::Text),
      sp_sql_param("dead_e", @ontology.ColumnValueType::Text),
    ],
    joins=[hop_j],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.Expr::VisibleOr(
            col_expr=@ontology.Expr::IfElse(
              cond=@ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::TargetCol(
                  entity="f02b_root",
                  col="ungranted_col",
                ),
                @ontology.Expr::Param("cond_p"),
              ),
              then_expr=@ontology.Expr::Binary(
                @ontology.BinaryOp::Add,
                @ontology.Expr::JoinCol(join_alias="j", col="jdenied"),
                @ontology.Expr::Param("dead_t"),
              ),
              else_expr=@ontology.Expr::Param("dead_e"),
            ),
            fallback=@ontology.Expr::LitString("fb"),
          ),
          @ontology.Expr::LitString("fb"),
        ),
      ),
    ),
    projections=[],
  )
  // 6) VO_INNER_B1 branch-aware witness `wa == wb` / `wt == we` collapse:
  //    both sides yield identical witness `"j"."id" IS NOT NULL`, so condition/sub-expr params MUST NOT be bound!
  let q_vo_b1_eq_witness = @ontology.QuerySpec::new(
    name="q_f02b_vo_b1_eq_witness",
    entity="f02b_root",
    params=[
      sp_sql_param("p1", @ontology.ColumnValueType::Text),
      sp_sql_param("p2", @ontology.ColumnValueType::Text),
    ],
    joins=[hop_j],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::And,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::VisibleOr(
              col_expr=@ontology.Expr::IfElse(
                cond=@ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.Expr::TargetCol(
                    entity="f02b_root",
                    col="ungranted_col",
                  ),
                  @ontology.Expr::Param("p1"),
                ),
                then_expr=@ontology.Expr::JoinCol(join_alias="j", col="jdenied"),
                else_expr=@ontology.Expr::JoinCol(join_alias="j", col="jpub"),
              ),
              fallback=@ontology.Expr::LitString("fb"),
            ),
            @ontology.Expr::LitString("fb"),
          ),
          @ontology.Expr::VisibleOr(
            col_expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::And,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::JoinCol(join_alias="j", col="jdenied"),
                @ontology.Expr::Param("p1"),
              ),
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Eq,
                @ontology.Expr::JoinCol(join_alias="j", col="jpub"),
                @ontology.Expr::Param("p2"),
              ),
            ),
            fallback=@ontology.Expr::LitBool(true),
          ),
        ),
      ),
    ),
    projections=[],
  )
  // 7) NowMs / InParam / NotInParam inside pruned vs active VisibleOr branches
  let q_vo_nowms_in_pruned = @ontology.QuerySpec::new(
    name="q_f02b_vo_nowms_in_pruned",
    entity="f02b_root",
    params=[
      sp_sql_param("dead_in", @ontology.ColumnValueType::TextArray),
      sp_sql_param("dead_notin", @ontology.ColumnValueType::TextArray),
    ],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::And,
          @ontology.Expr::VisibleOr(
            col_expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Gte,
              @ontology.Expr::TargetCol(entity="f02b_root", col="ts_col"),
              @ontology.Expr::LitInt(0L),
            ),
            fallback=@ontology.Expr::Binary(
              @ontology.BinaryOp::And,
              @ontology.Expr::Binary(
                @ontology.BinaryOp::Lte,
                @ontology.Expr::TargetCol(entity="f02b_root", col="ts_col"),
                @ontology.Expr::NowMs,
              ),
              @ontology.Expr::InParam(
                expr=@ontology.Expr::TargetCol(
                  entity="f02b_root",
                  col="pub_col",
                ),
                param="dead_in",
              ),
            ),
          ),
          @ontology.Expr::VisibleOr(
            col_expr=@ontology.Expr::NotInParam(
              expr=@ontology.Expr::TargetCol(
                entity="f02b_root",
                col="ungranted_col",
              ),
              param="dead_notin",
            ),
            fallback=@ontology.Expr::LitBool(true),
          ),
        ),
      ),
    ),
    projections=[],
  )
  let q_vo_nowms_in_active = @ontology.QuerySpec::new(
    name="q_f02b_vo_nowms_in_active",
    entity="f02b_root",
    params=[
      sp_sql_param("live_in", @ontology.ColumnValueType::TextArray),
      sp_sql_param("live_notin", @ontology.ColumnValueType::TextArray),
    ],
    filter=Some(
      @ontology.query_where(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::And,
          @ontology.Expr::VisibleOr(
            col_expr=@ontology.Expr::Binary(
              @ontology.BinaryOp::Lte,
              @ontology.Expr::TargetCol(entity="f02b_root", col="ts_col"),
              @ontology.Expr::NowMs,
            ),
            fallback=@ontology.Expr::LitBool(false),
          ),
          @ontology.Expr::Binary(
            @ontology.BinaryOp::And,
            @ontology.Expr::InParam(
              expr=@ontology.Expr::TargetCol(entity="f02b_root", col="pub_col"),
              param="live_in",
            ),
            @ontology.Expr::NotInParam(
              expr=@ontology.Expr::TargetCol(entity="f02b_root", col="pub_col"),
              param="live_notin",
            ),
          ),
        ),
      ),
    ),
    projections=[],
  )
  // 8) is_group_or_agg_query + computed_projections (Param + VisibleOr) -> ReadQueryGroupBy
  let q_group_with_computed = @ontology.QuerySpec::new(
    name="q_f02b_group_with_computed",
    entity="f02b_root",
    params=[
      sp_sql_param("unused_cp", @ontology.ColumnValueType::Text),
      sp_sql_param("unused_fb", @ontology.ColumnValueType::Text),
    ],
    group_by=["grp_col"],
    aggregates=[
      @ontology.QueryAggCol::new(
        output_name="cnt",
        op=@ontology.QueryAggOp::CountAll,
      ),
    ],
    computed_projections=[
      ("dead_cp1", @ontology.Expr::Param("unused_cp")),
      (
        "dead_cp2",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::TargetCol(entity="f02b_root", col="priv_col"),
          fallback=@ontology.Expr::Param("unused_fb"),
        ),
      ),
    ],
  )
  // 9) Duplicate `out_alias` shadowed by `projections` / earlier `computed_projections`
  let q_dup_out_alias = @ontology.QuerySpec::new(
    name="q_f02b_dup_out_alias",
    entity="f02b_root",
    params=[
      sp_sql_param("live_cp", @ontology.ColumnValueType::Text),
      sp_sql_param("shadowed_p1", @ontology.ColumnValueType::Text),
      sp_sql_param("shadowed_p2", @ontology.ColumnValueType::Text),
    ],
    projections=[@ontology.project_field(r_pub)],
    computed_projections=[
      ("pub_col", @ontology.Expr::Param("shadowed_p1")),
      ("calc_x", @ontology.Expr::Param("live_cp")),
      (
        "calc_x",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::TargetCol(entity="f02b_root", col="priv_col"),
          fallback=@ontology.Expr::Param("shadowed_p2"),
        ),
      ),
    ],
  )
  // 10) NearestExact & NearestHnsw (covering all 5 SqlPlanOp query shapes)
  let q_nearest_exact = @ontology.QuerySpec::new(
    name="q_f02b_nearest_exact",
    entity="f02b_root",
    params=[
      sp_sql_param("qvec", @ontology.ColumnValueType::Vector(dims=3)),
      sp_sql_param("fb_p", @ontology.ColumnValueType::Text),
    ],
    projections=[],
    computed_projections=[
      (
        "v_pub",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::TargetCol(entity="f02b_root", col="pub_col"),
          fallback=@ontology.Expr::Param("fb_p"),
        ),
      ),
    ],
    nearest=Some(
      @ontology.NearestSpec::new(
        vector_col="emb",
        metric=@ontology.VectorMetric::L2,
        param_name="qvec",
        limit=5,
        force_exact=true,
      ),
    ),
  )
  let q_nearest_hnsw = @ontology.QuerySpec::new(
    name="q_f02b_nearest_hnsw",
    entity="f02b_pub_vec",
    params=[
      sp_sql_param("qvec", @ontology.ColumnValueType::Vector(dims=3)),
      sp_sql_param("fb_p", @ontology.ColumnValueType::Text),
    ],
    projections=[],
    computed_projections=[
      (
        "v_pub",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::TargetCol(
            entity="f02b_pub_vec",
            col="pub_col",
          ),
          fallback=@ontology.Expr::Param("fb_p"),
        ),
      ),
    ],
    nearest=Some(
      @ontology.NearestSpec::new(
        vector_col="emb",
        metric=@ontology.VectorMetric::L2,
        param_name="qvec",
        limit=5,
        ann_k=10,
      ),
    ),
  )
  let q_seek_cursor = @ontology.QuerySpec::new(
    name="q_f02b_seek_cursor",
    entity="f02b_root",
    params=[sp_sql_param("fb_p", @ontology.ColumnValueType::Text)],
    projections=[@ontology.project_field(r_pub)],
    computed_projections=[
      (
        "v_pub",
        @ontology.Expr::VisibleOr(
          col_expr=@ontology.Expr::TargetCol(entity="f02b_root", col="pub_col"),
          fallback=@ontology.Expr::Param("fb_p"),
        ),
      ),
    ],
    order_by=[("pub_col", @ontology.SortDir::AscNullsFirst)],
    limit=Some(10),
  )

  let mod_f02b = @ontology.SchemaModule::new(
    "m_f02b_sql",
    entities=[spec_r, spec_j, spec_v],
    policies=[
      pol_r_pub, pol_r_priv, pol_r_denied, pol_j_pub, pol_j_priv, pol_j_denied,
    ],
    queries=[
      q_vo_inner_a1, q_vo_inner_a2, q_vo_inner_b1_nojoin, q_vo_inner_b1_simple_join,
      q_vo_b1_branch_and, q_vo_b1_branch_or, q_vo_b1_branch_coalesce, q_vo_b1_branch_ifelse,
      q_vo_b1_eq_witness, q_vo_nowms_in_pruned, q_vo_nowms_in_active, q_group_with_computed,
      q_dup_out_alias, q_nearest_exact, q_nearest_hnsw, q_seek_cursor,
    ],
  )
  let plan_f02b = @plan.compile_modules([mod_f02b])

  fn compile_q(q : @ontology.QuerySpec) -> @sql_compiler.CompiledReadQuery {
    let cqp = plan_f02b.compiled_query(q.name).unwrap()
    @sql_compiler.compile_read_query(plan_f02b, q, cqp)
  }

  // VO_INNER_A1 & A2
  let c_a1 = compile_q(q_vo_inner_a1)
  assert_eq(c_a1.op.op_tag(), @sql_compiler.PlanOpTag::ReadQuerySelectTag)
  assert_sql_slots_exact_1_to_1("f02b_vo_inner_a1", c_a1, 0)

  let c_a2 = compile_q(q_vo_inner_a2)
  assert_sql_slots_exact_1_to_1("f02b_vo_inner_a2", c_a2, 0)

  // VO_INNER_B1: no join & simple join witness
  assert_sql_slots_exact_1_to_1(
    "f02b_vo_inner_b1_nojoin",
    compile_q(q_vo_inner_b1_nojoin),
    0,
  )
  assert_sql_slots_exact_1_to_1(
    "f02b_vo_inner_b1_simple_join",
    compile_q(q_vo_inner_b1_simple_join),
    0,
  )

  // VO_INNER_B1: branch-aware witness WITH live param `cond_p` (1 slot) and dead params pruned
  assert_sql_slots_exact_1_to_1(
    "f02b_vo_b1_branch_and",
    compile_q(q_vo_b1_branch_and),
    1,
  )
  assert_sql_slots_exact_1_to_1(
    "f02b_vo_b1_branch_or",
    compile_q(q_vo_b1_branch_or),
    1,
  )
  assert_sql_slots_exact_1_to_1(
    "f02b_vo_b1_branch_coalesce",
    compile_q(q_vo_b1_branch_coalesce),
    1,
  )
  assert_sql_slots_exact_1_to_1(
    "f02b_vo_b1_branch_ifelse",
    compile_q(q_vo_b1_branch_ifelse),
    1,
  )

  // VO_INNER_B1: branch-aware witness `wa == wb` / `wt == we` collapse -> 0 slots
  assert_sql_slots_exact_1_to_1(
    "f02b_vo_b1_eq_witness",
    compile_q(q_vo_b1_eq_witness),
    0,
  )

  // NowMs / InParam / NotInParam pruned vs active
  assert_sql_slots_exact_1_to_1(
    "f02b_vo_nowms_in_pruned",
    compile_q(q_vo_nowms_in_pruned),
    0,
  )
  assert_sql_slots_exact_1_to_1(
    "f02b_vo_nowms_in_active",
    compile_q(q_vo_nowms_in_active),
    3,
  )

  // ReadQueryGroupBy + computed_projections -> 0 slots
  let c_grp = compile_q(q_group_with_computed)
  assert_eq(c_grp.op.op_tag(), @sql_compiler.PlanOpTag::ReadQueryGroupByTag)
  assert_sql_slots_exact_1_to_1("f02b_group_with_computed", c_grp, 0)

  // Duplicate out_alias shadowing -> only `live_cp` (1 slot)
  let c_dup = compile_q(q_dup_out_alias)
  assert_sql_slots_exact_1_to_1("f02b_dup_out_alias", c_dup, 1)

  // All remaining SqlPlanOp shapes: NearestExact, NearestHnsw, SeekCursor
  let c_ne = compile_q(q_nearest_exact)
  assert_eq(c_ne.op.op_tag(), @sql_compiler.PlanOpTag::ReadQueryNearestExactTag)
  assert_sql_slots_exact_1_to_1("f02b_nearest_exact", c_ne, 2)

  let c_nh = compile_q(q_nearest_hnsw)
  assert_eq(c_nh.op.op_tag(), @sql_compiler.PlanOpTag::ReadQueryNearestHnswTag)
  assert_sql_slots_exact_1_to_1("f02b_nearest_hnsw", c_nh, 3)

  let cqp_seek = plan_f02b.compiled_query(q_seek_cursor.name).unwrap()
  let c_seek = @sql_compiler.compile_read_query(
    plan_f02b,
    q_seek_cursor,
    cqp_seek,
    cursor_null_mask=Some(ReadOnlyArray::from_array([false])),
  )
  assert_eq(c_seek.op.op_tag(), @sql_compiler.PlanOpTag::ReadQuerySeekCursorTag)
  assert_sql_slots_exact_1_to_1("f02b_seek_cursor", c_seek, 3)

  // 11) PolicyExpr::Predicate with embedded VisibleOr (empty visible_or_conds -> col_expr pruned,
  //     zero dead slot) AND defensive PolicyExpr::IsLive degraded to `NULL::boolean` (multi-subject
  //     plan via explicit CompiledQueryPlan) plus active single-subject IsLive(CallerId) (1 slot).
  let (auth_sa, _, _) = @ontology.define_entity(SpF02bSubjA::W, "f02b_subj_a", fn(
    m,
  ) {
    m.registered_personal_string("email", subject_entity="f02b_subj_a", subject_path=[
      "id",
    ])
  })
  let (auth_sb, _, _) = @ontology.define_entity(SpF02bSubjB::W, "f02b_subj_b", fn(
    m,
  ) {
    m.registered_personal_string("email", subject_entity="f02b_subj_b", subject_path=[
      "id",
    ])
  })
  let q_pol_pred_vo = @ontology.QuerySpec::new(
    name="q_f02b_pol_pred_vo",
    entity="f02b_pub_vec",
    params=[sp_sql_param("dead_pol_p", @ontology.ColumnValueType::Text)],
    projections=[],
  )
  let plan_pol_deg = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_f02b_pol_deg",
      entities=[spec_v, auth_sa.build_spec(), auth_sb.build_spec()],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_pred_vo_deg",
          entity="f02b_pub_vec",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::Predicate(
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.Expr::VisibleOr(
                col_expr=@ontology.Expr::Binary(
                  @ontology.BinaryOp::Add,
                  @ontology.Expr::TargetCol(
                    entity="f02b_pub_vec",
                    col="pub_col",
                  ),
                  @ontology.Expr::Param("dead_pol_p"),
                ),
                fallback=@ontology.Expr::LitString("ok"),
              ),
              @ontology.Expr::LitString("ok"),
            ),
          ),
        ),
      ],
      queries=[q_pol_pred_vo],
    ),
  ])
  let cqp_pol_deg = plan_pol_deg.compiled_query(q_pol_pred_vo.name).unwrap()
  let c_pol_pred_vo = @sql_compiler.compile_read_query(
    plan_pol_deg, q_pol_pred_vo, cqp_pol_deg,
  )
  assert_sql_slots_exact_1_to_1("f02b_pol_pred_vo", c_pol_pred_vo, 0)

  // Defensive check: direct `CompiledQueryPlan` with degraded `IsLive(CallerId)` under 2 subjects
  // MUST NOT allocate `__caller_id` slot when `IsLive` degrades to `"NULL::boolean"`.
  let cqp_islive_deg : @plan.CompiledQueryPlan = {
    ..cqp_pol_deg,
    applicable_policies: ReadOnlyArray::from_array([
      @ontology.PolicySpec::new(
        name="pol_islive_deg",
        entity="f02b_pub_vec",
        mode=@ontology.PolicyMode::Allow,
        predicate=@ontology.PolicyExpr::IsLive(
          subject_expr=@ontology.Expr::CallerId,
          is_caller_param_derived=false,
        ),
      ),
    ]),
  }
  let c_islive_deg = @sql_compiler.compile_read_query(
    plan_pol_deg, q_pol_pred_vo, cqp_islive_deg,
  )
  assert_sql_slots_exact_1_to_1("f02b_pol_islive_deg", c_islive_deg, 0)

  // Positive control: single-subject `IsLive(CallerId)` allocates exactly 1 CallerId slot.
  let plan_single_subj = @plan.compile_modules([
    @ontology.SchemaModule::new(
      "m_f02b_single_subj",
      entities=[spec_v, auth_sa.build_spec()],
      policies=[
        @ontology.PolicySpec::new(
          name="pol_islive_active",
          entity="f02b_pub_vec",
          mode=@ontology.PolicyMode::Allow,
          predicate=@ontology.PolicyExpr::IsLive(
            subject_expr=@ontology.Expr::CallerId,
            is_caller_param_derived=false,
          ),
        ),
      ],
      queries=[q_pol_pred_vo],
    ),
  ])
  let c_islive_act = @sql_compiler.compile_read_query(
    plan_single_subj,
    q_pol_pred_vo,
    plan_single_subj.compiled_query(q_pol_pred_vo.name).unwrap(),
  )
  assert_sql_slots_exact_1_to_1("f02b_pol_islive_active", c_islive_act, 1)
}
