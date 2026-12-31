///|
/// Unit tests for `@sql_compiler.compile_policy_expr_sql` (`M-02-S1`, `D-04`, `N-01`):
/// verifies Kleene 3VL fail-closed compilation for `PolicyExpr::OnlyBy` and `Not(OnlyBy)`
/// across bound, missing, unmapped, alias-mapped, empty-alias, and nested `Has` contexts.

///|
test "m02_s1_sql: compile_policy_expr_sql compiles OnlyBy and Not(OnlyBy) with Kleene 3VL semantics" {
  let slots : Map[String, String] = Map([("access_token", "($1::text)")])
  let onlyby_bound = @sql_compiler.compile_policy_expr_sql(
    @ontology.PolicyExpr::OnlyBy(col="access_token"),
    param_slots=slots,
  )
  assert_eq(onlyby_bound, "(t.\"access_token\" = ($1::text))")
  assert_false(onlyby_bound.contains("IS NOT NULL"))

  let not_onlyby_bound = @sql_compiler.compile_policy_expr_sql(
    @ontology.PolicyExpr::Not(@ontology.PolicyExpr::OnlyBy(col="access_token")),
    param_slots=slots,
  )
  assert_eq(not_onlyby_bound, "(NOT ((t.\"access_token\" = ($1::text))))")

  // Missing slot -> NULL::boolean (NOT FALSE) so NOT(OnlyBy) evaluates to UNKNOWN (fail-closed)
  let onlyby_missing = @sql_compiler.compile_policy_expr_sql(
    @ontology.PolicyExpr::OnlyBy(col="access_token"),
    param_slots=Map([]),
  )
  assert_eq(onlyby_missing, "NULL::boolean")

  let not_onlyby_missing = @sql_compiler.compile_policy_expr_sql(
    @ontology.PolicyExpr::Not(@ontology.PolicyExpr::OnlyBy(col="access_token")),
    param_slots=Map([]),
  )
  assert_eq(not_onlyby_missing, "(NOT (NULL::boolean))")

  // strict_onlyby_map=true with unmapped column -> NULL::boolean even if param_slots has same name
  let onlyby_unmapped = @sql_compiler.compile_policy_expr_sql(
    @ontology.PolicyExpr::OnlyBy(col="access_token"),
    param_slots=slots,
    strict_onlyby_map=true,
  )
  assert_eq(onlyby_unmapped, "NULL::boolean")

  // Alias mapping via onlyby_param_map
  let alias_slots : Map[String, String] = Map([("tok", "($2::text)")])
  let onlyby_alias = @sql_compiler.compile_policy_expr_sql(
    @ontology.PolicyExpr::OnlyBy(col="access_token"),
    param_slots=alias_slots,
    onlyby_param_map=Map([("access_token", "tok")]),
    strict_onlyby_map=true,
  )
  assert_eq(onlyby_alias, "(t.\"access_token\" = ($2::text))")

  // Empty table alias + nested Has(entity, Not(OnlyBy)) used by write-side caller_policy
  let write_has_bound = @sql_compiler.compile_policy_expr_sql(
    @ontology.PolicyExpr::Has(
      entity="vault",
      predicate=@ontology.PolicyExpr::Not(
        @ontology.PolicyExpr::OnlyBy(col="access_token"),
      ),
    ),
    table_alias="",
    param_slots=slots,
  )
  assert_eq(
    write_has_bound, "EXISTS (SELECT 1 FROM \"vault\" AS _hp WHERE ((NOT ((_hp.\"access_token\" = ($1::text))))) IS TRUE)",
  )

  let write_has_missing = @sql_compiler.compile_policy_expr_sql(
    @ontology.PolicyExpr::Has(
      entity="vault",
      predicate=@ontology.PolicyExpr::Not(
        @ontology.PolicyExpr::OnlyBy(col="access_token"),
      ),
    ),
    table_alias="",
    param_slots=Map([]),
  )
  assert_eq(
    write_has_missing, "EXISTS (SELECT 1 FROM \"vault\" AS _hp WHERE ((NOT (NULL::boolean))) IS TRUE)",
  )

  // IsLiveEntity + compound And/Or/AllowAll/DenyAll/OnlyToExclude (Plan 2A)
  let live_sql = @sql_compiler.compile_policy_expr_sql(
    @ontology.PolicyExpr::IsLiveEntity(
      subject_entity="account",
      subject_expr=@ontology.Expr::CallerId,
      live_col=Some("status"),
      live_states=ReadOnlyArray::from_array(["active"]),
    ),
    table_alias="",
    param_slots=Map([("__caller_id", "($1::text)")]),
  )
  assert_eq(
    live_sql, "(CASE WHEN (($1::text)) IS NULL THEN NULL::boolean ELSE EXISTS (SELECT 1 FROM \"account\" AS _lv WHERE _lv.\"id\" = (($1::text)) AND _lv.\"_erased\" = FALSE AND _lv.\"status\" IN ('active')) END)",
  )

  assert_eq(
    @sql_compiler.compile_policy_expr_sql(@ontology.PolicyExpr::AllowAll),
    "TRUE",
  )
  assert_eq(
    @sql_compiler.compile_policy_expr_sql(@ontology.PolicyExpr::DenyAll),
    "FALSE",
  )
  assert_eq(
    @sql_compiler.compile_policy_expr_sql(@ontology.PolicyExpr::OnlyToExclude),
    "NULL::boolean",
  )
}

///|
test "m02_s1_sql_plan2a: IsLive/IsLiveEntity NULL-guard, Has anti-poisoning + caller guard, and OnlyToExclude 3VL" {
  let caller_slots : Map[String, String] = Map([("__caller_id", "($1::text)")])
  let single_subj = ReadOnlyArray::from_array(["user"])
  let multi_subj = ReadOnlyArray::from_array(["user", "org"])
  let fk_targets : Map[@ontology.ColRef, String] = Map([
    (@ontology.ColRef::new("doc", "author_id"), "user"),
  ])

  // 1. IsLive(CallerId): wrapped in CASE WHEN (...) IS NULL THEN NULL::boolean
  let is_live_caller = @sql_compiler.compile_policy_expr_sql(
    @ontology.PolicyExpr::IsLive(
      subject_expr=@ontology.Expr::CallerId,
      is_caller_param_derived=false,
    ),
    table_alias="",
    param_slots=caller_slots,
    subject_entities=single_subj,
  )
  assert_eq(
    is_live_caller, "(CASE WHEN (($1::text)) IS NULL THEN NULL::boolean ELSE EXISTS (SELECT 1 FROM \"user\" AS _lv WHERE _lv.\"id\" = (($1::text)) AND _lv.\"_erased\" = FALSE) END)",
  )

  // 2. IsLive(TargetCol(doc, author_id)): nullable FK wrapped in CASE WHEN (t."author_id") IS NULL
  let is_live_fk = @sql_compiler.compile_policy_expr_sql(
    @ontology.PolicyExpr::IsLive(
      subject_expr=@ontology.Expr::TargetCol(entity="doc", col="author_id"),
      is_caller_param_derived=false,
    ),
    table_alias="t",
    fk_targets~,
    subject_entities=single_subj,
  )
  assert_eq(
    is_live_fk, "(CASE WHEN (t.\"author_id\") IS NULL THEN NULL::boolean ELSE EXISTS (SELECT 1 FROM \"user\" AS _lv WHERE _lv.\"id\" = (t.\"author_id\") AND _lv.\"_erased\" = FALSE) END)",
  )

  // 3. IsLive fallback paths -> NULL::boolean (NOT FALSE) so Not(IsLive) stays UNKNOWN
  let is_live_multi = @sql_compiler.compile_policy_expr_sql(
    @ontology.PolicyExpr::IsLive(
      subject_expr=@ontology.Expr::CallerId,
      is_caller_param_derived=false,
    ),
    param_slots=caller_slots,
    subject_entities=multi_subj,
  )
  assert_eq(is_live_multi, "NULL::boolean")

  let is_live_non_fk = @sql_compiler.compile_policy_expr_sql(
    @ontology.PolicyExpr::IsLive(
      subject_expr=@ontology.Expr::TargetCol(entity="doc", col="missing_fk"),
      is_caller_param_derived=false,
    ),
    fk_targets~,
    subject_entities=single_subj,
  )
  assert_eq(is_live_non_fk, "NULL::boolean")

  let is_live_bad_expr = @sql_compiler.compile_policy_expr_sql(
    @ontology.PolicyExpr::IsLive(
      subject_expr=@ontology.Expr::LitString("u1"),
      is_caller_param_derived=false,
    ),
    subject_entities=single_subj,
  )
  assert_eq(is_live_bad_expr, "NULL::boolean")

  // 4. Has referencing CallerId (direct + deeply nested + OnlyBy mapped to __caller_id):
  //    - bound __caller_id: CASE WHEN EXISTS (...) THEN TRUE WHEN (($1::text)) IS NULL THEN NULL::boolean ELSE FALSE END
  //    - unmapped __caller_id: CASE WHEN EXISTS (...) THEN TRUE ELSE NULL::boolean END
  let has_ban_caller = @ontology.PolicyExpr::Has(
    entity="ban_list",
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="ban_list", col="user_id"),
        @ontology.Expr::CallerId,
      ),
    ),
  )
  let has_caller_bound = @sql_compiler.compile_policy_expr_sql(
    has_ban_caller,
    table_alias="",
    param_slots=caller_slots,
  )
  assert_eq(
    has_caller_bound, "(CASE WHEN EXISTS (SELECT 1 FROM \"ban_list\" AS _hp WHERE (((_hp.\"user_id\") = (($1::text)))) IS TRUE) THEN TRUE WHEN (($1::text)) IS NULL THEN NULL::boolean ELSE FALSE END)",
  )
  let has_caller_unmapped = @sql_compiler.compile_policy_expr_sql(
    has_ban_caller,
    table_alias="",
    param_slots=Map([]),
  )
  assert_eq(
    has_caller_unmapped, "(CASE WHEN EXISTS (SELECT 1 FROM \"ban_list\" AS _hp WHERE (((_hp.\"user_id\") = (NULL))) IS TRUE) THEN TRUE ELSE NULL::boolean END)",
  )

  // Nested Has(outer, And(AllowAll, Has(inner, Predicate(uid == CallerId))))
  let nested_has_caller = @ontology.PolicyExpr::Has(
    entity="team",
    predicate=@ontology.PolicyExpr::And(
      @ontology.PolicyExpr::AllowAll,
      @ontology.PolicyExpr::Has(
        entity="ban_list",
        predicate=@ontology.PolicyExpr::Predicate(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="ban_list", col="user_id"),
            @ontology.Expr::CallerId,
          ),
        ),
      ),
    ),
  )
  let nested_has_unmapped = @sql_compiler.compile_policy_expr_sql(
    nested_has_caller,
    table_alias="",
    param_slots=Map([]),
  )
  assert_true(
    nested_has_unmapped.has_prefix(
      "(CASE WHEN EXISTS (SELECT 1 FROM \"team\" AS _hp WHERE",
    ) &&
    nested_has_unmapped.has_suffix("THEN TRUE ELSE NULL::boolean END)"),
  )
  let nested_has_bound = @sql_compiler.compile_policy_expr_sql(
    nested_has_caller,
    table_alias="",
    param_slots=caller_slots,
  )
  assert_true(
    nested_has_bound.has_prefix(
      "(CASE WHEN EXISTS (SELECT 1 FROM \"team\" AS _hp WHERE",
    ) &&
    nested_has_bound.has_suffix(
      "THEN TRUE WHEN (($1::text)) IS NULL THEN NULL::boolean ELSE FALSE END)",
    ),
  )

  // Has with OnlyBy mapped to __caller_id via onlyby_param_map
  let has_onlyby_caller = @ontology.PolicyExpr::Has(
    entity="ban_list",
    predicate=@ontology.PolicyExpr::OnlyBy(col="user_id"),
  )
  assert_eq(
    @sql_compiler.compile_policy_expr_sql(
      has_onlyby_caller,
      param_slots=caller_slots,
      onlyby_param_map=Map([("user_id", "__caller_id")]),
      strict_onlyby_map=true,
    ),
    "(CASE WHEN EXISTS (SELECT 1 FROM \"ban_list\" AS _hp WHERE ((_hp.\"user_id\" = ($1::text))) IS TRUE) THEN TRUE WHEN (($1::text)) IS NULL THEN NULL::boolean ELSE FALSE END)",
  )
  assert_eq(
    @sql_compiler.compile_policy_expr_sql(
      has_onlyby_caller,
      param_slots=Map([]),
      onlyby_param_map=Map([("user_id", "__caller_id")]),
      strict_onlyby_map=true,
    ),
    "(CASE WHEN EXISTS (SELECT 1 FROM \"ban_list\" AS _hp WHERE (NULL::boolean) IS TRUE) THEN TRUE ELSE NULL::boolean END)",
  )

  // 5. Has NOT referencing CallerId keeps bare standard relational EXISTS (no CASE wrapper)
  let has_no_caller = @ontology.PolicyExpr::Has(
    entity="flag",
    predicate=@ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="flag", col="active"),
        @ontology.Expr::LitBool(true),
      ),
    ),
  )
  assert_eq(
    @sql_compiler.compile_policy_expr_sql(has_no_caller, param_slots=Map([])),
    "EXISTS (SELECT 1 FROM \"flag\" AS _hp WHERE (((_hp.\"active\") = (TRUE))) IS TRUE)",
  )

  // 6. Top-level PolicyMode::OnlyToExclude still preserves `(NOT COALESCE((...), FALSE))`
  let ent_pol_sql = @sql_compiler.compile_entity_policies_sql(
    ReadOnlyArray::from_array([
      @ontology.PolicySpec::new(
        name="allow_all",
        entity="doc",
        mode=@ontology.PolicyMode::Allow,
        predicate=@ontology.PolicyExpr::AllowAll,
      ),
      @ontology.PolicySpec::new(
        name="excl_hidden",
        entity="doc",
        mode=@ontology.PolicyMode::OnlyToExclude,
        predicate=@ontology.PolicyExpr::Predicate(
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.Expr::TargetCol(entity="doc", col="hidden"),
            @ontology.Expr::LitBool(true),
          ),
        ),
      ),
    ]),
  )
  assert_eq(
    ent_pol_sql,
    Some("(NOT COALESCE((((t.\"hidden\") = (TRUE))), FALSE))"),
  )
}
