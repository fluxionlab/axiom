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

  // IsLiveEntity + compound And/Or/AllowAll/DenyAll/OnlyToExclude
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
    live_sql, "EXISTS (SELECT 1 FROM \"account\" AS _lv WHERE _lv.\"id\" = (($1::text)) AND _lv.\"_erased\" = FALSE AND _lv.\"status\" IN ('active'))",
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
    "FALSE",
  )
}
