///|
/// Exhaustive white-box unit tests for `patch_eval.mbt` covering all 17
/// `@core.ScalarExpr` variants, all 10 `@core.FieldPatchExpr` variants,
/// exact `@core.DecimalValue` (`BigInt`) arithmetic without `Double` truncation,
/// SQL 3-valued logic, and `ColumnLogicalKind` normalization & error guards.

///|
fn wb_dec(s : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(s) catch {
    _ => abort("invalid decimal literal in wbtest: " + s)
  }
}

///|
test "patch_eval wb: all 17 ScalarExpr variants + exact 18-digit Decimal + 3VL" {
  let fields : Map[String, @driver.SqlValue] = Map([
    ("qty", @driver.SqlValue::Int(3L)),
    ("neg_qty", @driver.SqlValue::Int(-7L)),
    ("rate", @driver.SqlValue::Float(2.5)),
    ("price", @driver.SqlValue::Decimal(wb_dec("123456789012.345678"))),
    ("fee", @driver.SqlValue::Decimal(wb_dec("0.000001"))),
    ("label", @driver.SqlValue::Text("alpha")),
    ("flag_t", @driver.SqlValue::Bool(true)),
    ("flag_f", @driver.SqlValue::Bool(false)),
    ("missing_col", @driver.SqlValue::Null),
  ])
  let host = @storage.Record::new(fields~)
  let h = "wb_scalar"

  // 1-7: Column, IntLit, FloatLit, DecimalLit, StringLit, BoolLit, NullLit
  assert_eq(
    eval_scalar_expr(h, @core.ScalarExpr::Column("qty"), host),
    @driver.SqlValue::Int(3L),
  )
  assert_eq(
    eval_scalar_expr(h, @core.ScalarExpr::IntLit(42L), host),
    @driver.SqlValue::Int(42L),
  )
  assert_eq(
    eval_scalar_expr(h, @core.ScalarExpr::FloatLit(1.25), host),
    @driver.SqlValue::Float(1.25),
  )
  assert_eq(
    eval_scalar_expr(h, @core.ScalarExpr::DecimalLit(wb_dec("9.876543")), host),
    @driver.SqlValue::Decimal(wb_dec("9.876543")),
  )
  assert_eq(
    eval_scalar_expr(h, @core.ScalarExpr::StringLit("ok"), host),
    @driver.SqlValue::Text("ok"),
  )
  assert_eq(
    eval_scalar_expr(h, @core.ScalarExpr::BoolLit(true), host),
    @driver.SqlValue::Bool(true),
  )
  assert_eq(
    eval_scalar_expr(h, @core.ScalarExpr::NullLit, host),
    @driver.SqlValue::Null,
  )

  // 8-9: Neg, Abs (Int, Float, Decimal, Null)
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::Neg(@core.ScalarExpr::Column("qty")),
      host,
    ),
    @driver.SqlValue::Int(-3L),
  )
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::Neg(@core.ScalarExpr::Column("price")),
      host,
    ),
    @driver.SqlValue::Decimal(wb_dec("-123456789012.345678")),
  )
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::Abs(@core.ScalarExpr::Column("neg_qty")),
      host,
    ),
    @driver.SqlValue::Int(7L),
  )
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::Abs(
        @core.ScalarExpr::Neg(@core.ScalarExpr::Column("price")),
      ),
      host,
    ),
    @driver.SqlValue::Decimal(wb_dec("123456789012.345678")),
  )
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::Abs(@core.ScalarExpr::Column("missing_col")),
      host,
    ),
    @driver.SqlValue::Null,
  )

  // 10: Binary (Add, Sub, Mul, Div, Mod) with exact 18-digit Decimal (no Double truncation)
  let sum_18 = eval_scalar_expr(
    h,
    @core.ScalarExpr::add(
      @core.ScalarExpr::col("price"),
      @core.ScalarExpr::col("fee"),
    ),
    host,
  )
  assert_eq(sum_18, @driver.SqlValue::Decimal(wb_dec("123456789012.345679")))
  let sub_18 = eval_scalar_expr(
    h,
    @core.ScalarExpr::sub(
      @core.ScalarExpr::col("price"),
      @core.ScalarExpr::col("fee"),
    ),
    host,
  )
  assert_eq(sub_18, @driver.SqlValue::Decimal(wb_dec("123456789012.345677")))
  let mul_dec = eval_scalar_expr(
    h,
    @core.ScalarExpr::mul(
      @core.ScalarExpr::col("price"),
      @core.ScalarExpr::col("qty"),
    ),
    host,
  )
  assert_eq(mul_dec, @driver.SqlValue::Decimal(wb_dec("370370367037.037034")))
  let div_dec = eval_scalar_expr(
    h,
    @core.ScalarExpr::div(
      @core.ScalarExpr::decimal(wb_dec("10.000000")),
      @core.ScalarExpr::int(4L),
    ),
    host,
  )
  assert_eq(div_dec, @driver.SqlValue::Decimal(wb_dec("2.500000")))
  let div_zero = eval_scalar_expr(
    h,
    @core.ScalarExpr::div(
      @core.ScalarExpr::decimal(wb_dec("10.00")),
      @core.ScalarExpr::int(0L),
    ),
    host,
  )
  assert_eq(div_zero, @driver.SqlValue::Null)
  let mod_dec = eval_scalar_expr(
    h,
    @core.ScalarExpr::Binary(
      op=@core.ScalarBinaryOp::Mod,
      lhs=@core.ScalarExpr::decimal(wb_dec("10.50")),
      rhs=@core.ScalarExpr::decimal(wb_dec("3.00")),
    ),
    host,
  )
  assert_eq(mod_dec, @driver.SqlValue::Decimal(wb_dec("1.50")))
  let mod_int = eval_scalar_expr(
    h,
    @core.ScalarExpr::Binary(
      op=@core.ScalarBinaryOp::Mod,
      lhs=@core.ScalarExpr::int(11L),
      rhs=@core.ScalarExpr::int(4L),
    ),
    host,
  )
  assert_eq(mod_int, @driver.SqlValue::Int(3L))
  let mul_float = eval_scalar_expr(
    h,
    @core.ScalarExpr::mul(
      @core.ScalarExpr::col("rate"),
      @core.ScalarExpr::col("qty"),
    ),
    host,
  )
  assert_eq(mul_float, @driver.SqlValue::Float(7.5))

  // 11: Coalesce
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::Coalesce([
        @core.ScalarExpr::col("missing_col"),
        @core.ScalarExpr::NullLit,
        @core.ScalarExpr::col("qty"),
        @core.ScalarExpr::int(99L),
      ]),
      host,
    ),
    @driver.SqlValue::Int(3L),
  )
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::Coalesce([@core.ScalarExpr::NullLit]),
      host,
    ),
    @driver.SqlValue::Null,
  )

  // 12: Compare (Eq, Ne, Gt, Gte, Lt, Lte across Decimal, Int, Text, Null)
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::gt(
        @core.ScalarExpr::add(
          @core.ScalarExpr::col("price"),
          @core.ScalarExpr::col("fee"),
        ),
        @core.ScalarExpr::col("price"),
      ),
      host,
    ),
    @driver.SqlValue::Bool(true),
  )
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::eq(
        @core.ScalarExpr::decimal(wb_dec("1.50")),
        @core.ScalarExpr::decimal(wb_dec("1.500000")),
      ),
      host,
    ),
    @driver.SqlValue::Bool(true),
  )
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::lt(
        @core.ScalarExpr::col("label"),
        @core.ScalarExpr::str("beta"),
      ),
      host,
    ),
    @driver.SqlValue::Bool(true),
  )
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::lte(
        @core.ScalarExpr::col("qty"),
        @core.ScalarExpr::int(3L),
      ),
      host,
    ),
    @driver.SqlValue::Bool(true),
  )
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::gte(
        @core.ScalarExpr::col("qty"),
        @core.ScalarExpr::int(4L),
      ),
      host,
    ),
    @driver.SqlValue::Bool(false),
  )
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::ne(
        @core.ScalarExpr::col("missing_col"),
        @core.ScalarExpr::int(1L),
      ),
      host,
    ),
    @driver.SqlValue::Null,
  )

  // 13-17: And, Or, Not, IsNull, IsNotNull (SQL 3VL)
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::and_(
        @core.ScalarExpr::col("flag_f"),
        @core.ScalarExpr::NullLit,
      ),
      host,
    ),
    @driver.SqlValue::Bool(false),
  )
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::and_(
        @core.ScalarExpr::col("flag_t"),
        @core.ScalarExpr::NullLit,
      ),
      host,
    ),
    @driver.SqlValue::Null,
  )
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::or_(
        @core.ScalarExpr::col("flag_t"),
        @core.ScalarExpr::NullLit,
      ),
      host,
    ),
    @driver.SqlValue::Bool(true),
  )
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::or_(
        @core.ScalarExpr::col("flag_f"),
        @core.ScalarExpr::NullLit,
      ),
      host,
    ),
    @driver.SqlValue::Null,
  )
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::not_(@core.ScalarExpr::col("flag_t")),
      host,
    ),
    @driver.SqlValue::Bool(false),
  )
  assert_eq(
    eval_scalar_expr(h, @core.ScalarExpr::not_(@core.ScalarExpr::NullLit), host),
    @driver.SqlValue::Null,
  )
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::IsNull(@core.ScalarExpr::col("missing_col")),
      host,
    ),
    @driver.SqlValue::Bool(true),
  )
  assert_eq(
    eval_scalar_expr(
      h,
      @core.ScalarExpr::IsNotNull(@core.ScalarExpr::col("qty")),
      host,
    ),
    @driver.SqlValue::Bool(true),
  )
}

///|
test "patch_eval wb: all 10 FieldPatchExpr variants + ColumnLogicalKind normalization" {
  let host = @storage.Record::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("job-1")),
      ("retries", @driver.SqlValue::Int(2L)),
      ("spent", @driver.SqlValue::Decimal(wb_dec("100000000000.123456"))),
      ("unit_cost", @driver.SqlValue::Decimal(wb_dec("0.000001"))),
      ("note", @driver.SqlValue::Text("init")),
    ]),
  )
  let ev_rec = @storage.Record::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("ev-1")),
      ("name", @driver.SqlValue::Text("FinishJob")),
      (
        "payload_json",
        @driver.SqlValue::Text(
          "{\"delta\":\"0.000003\",\"tag\":\"v2\",\"outcome\":{\"url\":\"https://cdn.example/out.mp4\"}}",
        ),
      ),
    ]),
  )
  let ev = @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Create,
    record_name=@core.interaction_event_entity_name,
    record_id="ev-1",
    record=Some(ev_rec),
  )
  let explicit_outcome = @json.parse(
    "{\"artifact\":{\"url\":\"https://direct.example/a.bin\"}}",
  )
  let h = "wb_patch"
  let dec18_6 = Some(@storage.ColumnLogicalKind::Decimal(precision=18, scale=6))

  // 1. Literal (with exact Decimal normalization from string)
  assert_eq(
    eval_field_patch_expr(
      h,
      @core.FieldPatchExpr::Literal(Json::string("999999999999.654321")),
      host,
      Some(ev),
      1700000000123L,
      target_kind=dec18_6,
    ),
    @driver.SqlValue::Decimal(wb_dec("999999999999.654321")),
  )
  // 2. DecimalLiteral
  assert_eq(
    eval_field_patch_expr(
      h,
      @core.FieldPatchExpr::DecimalLiteral(wb_dec("12.340000")),
      host,
      Some(ev),
      1700000000123L,
    ),
    @driver.SqlValue::Decimal(wb_dec("12.340000")),
  )
  // 3. Null
  assert_eq(
    eval_field_patch_expr(
      h,
      @core.FieldPatchExpr::Null,
      host,
      Some(ev),
      1700000000123L,
    ),
    @driver.SqlValue::Null,
  )
  // 4. NowMs
  assert_eq(
    eval_field_patch_expr(
      h,
      @core.FieldPatchExpr::NowMs,
      host,
      Some(ev),
      1700000000123L,
    ),
    @driver.SqlValue::Int(1700000000123L),
  )
  // 5. OutcomePath (both explicit outcome JSON and event payload.outcome fallback)
  assert_eq(
    eval_field_patch_expr(
      h,
      @core.FieldPatchExpr::OutcomePath("artifact.url"),
      host,
      Some(ev),
      1700000000123L,
      outcome=Some(explicit_outcome),
    ),
    @driver.SqlValue::Text("https://direct.example/a.bin"),
  )
  assert_eq(
    eval_field_patch_expr(
      h,
      @core.FieldPatchExpr::OutcomePath("url"),
      host,
      Some(ev),
      1700000000123L,
    ),
    @driver.SqlValue::Text("https://cdn.example/out.mp4"),
  )
  // 6. HostField
  assert_eq(
    eval_field_patch_expr(
      h,
      @core.FieldPatchExpr::HostField("note"),
      host,
      Some(ev),
      1700000000123L,
    ),
    @driver.SqlValue::Text("init"),
  )
  // 7. EventPath
  assert_eq(
    eval_field_patch_expr(
      h,
      @core.FieldPatchExpr::EventPath("payload.tag"),
      host,
      Some(ev),
      1700000000123L,
    ),
    @driver.SqlValue::Text("v2"),
  )
  // 8. IncrementInt
  assert_eq(
    eval_field_patch_expr(
      h,
      @core.FieldPatchExpr::IncrementInt(field="retries", delta=3L),
      host,
      Some(ev),
      1700000000123L,
    ),
    @driver.SqlValue::Int(5L),
  )
  // 9. AddDecimal (exact 18-digit addition with EventPath delta, zero Double)
  let added = eval_field_patch_expr(
    h,
    @core.FieldPatchExpr::AddDecimal(
      field="spent",
      delta_expr=@core.FieldPatchExpr::EventPath("payload.delta"),
    ),
    host,
    Some(ev),
    1700000000123L,
    target_kind=dec18_6,
  )
  assert_eq(added, @driver.SqlValue::Decimal(wb_dec("100000000000.123459")))
  // 10. Scalar
  let scalar_res = eval_field_patch_expr(
    h,
    @core.FieldPatchExpr::Scalar(
      @core.ScalarExpr::add(
        @core.ScalarExpr::col("spent"),
        @core.ScalarExpr::col("unit_cost"),
      ),
    ),
    host,
    Some(ev),
    1700000000123L,
    target_kind=dec18_6,
  )
  assert_eq(
    scalar_res,
    @driver.SqlValue::Decimal(wb_dec("100000000000.123457")),
  )

  // Normalization: Decimal overflow rejects cleanly
  let overflow_rejected = try {
    let _ = normalize_patch_value_for_column(
      h,
      "small_dec",
      @driver.SqlValue::Decimal(wb_dec("12345.67")),
      Some(@storage.ColumnLogicalKind::Decimal(precision=5, scale=2)),
    )
    false
  } catch {
    @runtime.RuntimeError::ComputationFailed(..) => true
    _ => false
  }
  assert_true(overflow_rejected)

  // Normalization: non-integer Decimal into Int rejects cleanly
  let frac_to_int_rejected = try {
    let _ = normalize_patch_value_for_column(
      h,
      "retries",
      @driver.SqlValue::Decimal(wb_dec("1.5")),
      Some(@storage.ColumnLogicalKind::Int),
    )
    false
  } catch {
    @runtime.RuntimeError::ComputationFailed(..) => true
    _ => false
  }
  assert_true(frac_to_int_rejected)
}
