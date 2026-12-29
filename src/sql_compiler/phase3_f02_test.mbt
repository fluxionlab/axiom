///|
/// Phase 3 M-03 / S3.2 SQL compiler unit tests for `F-02` (`Expr::TargetVersion`).
test "phase3_f02_sql: Expr::TargetVersion compiles to qualified _version column and Int64 arithmetic" {
  let sql_t = @sql_compiler.compile_expr_sql(
    @ontology.Expr::TargetVersion,
    table_alias="t",
  )
  assert_eq(sql_t, "t.\"_version\"")

  let sql_hp = @sql_compiler.compile_expr_sql(
    @ontology.Expr::TargetVersion,
    table_alias="_hp",
  )
  assert_eq(sql_hp, "_hp.\"_version\"")

  let sql_cas = @sql_compiler.compile_expr_sql(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::TargetVersion,
      @ontology.Expr::Param("expected_ver"),
    ),
    table_alias="t",
    param_slots=Map([("expected_ver", "$3::bigint")]),
  )
  assert_eq(sql_cas, "((t.\"_version\") = ($3::bigint))")

  // TargetVersion is Int64 (not Text), so `TargetVersion + 1` emits numeric `+`, never `||`.
  let sql_add = @sql_compiler.compile_expr_sql(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Add,
      @ontology.Expr::TargetVersion,
      @ontology.Expr::LitInt(1L),
    ),
    table_alias="t",
  )
  assert_eq(sql_add, "((t.\"_version\") + ('1'::bigint))")
}
