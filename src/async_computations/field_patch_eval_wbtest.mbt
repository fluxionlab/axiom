///|
fn dec_wb(raw : String) -> @core.DecimalValue {
  @core.DecimalValue::from_string(raw) catch {
    _ => abort("invalid decimal literal in wbtest: " + raw)
  }
}

///|
fn build_eval_test_table_map() -> @storage.EntityToTableMap {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("eval_mod", entities=[
      @core.Entity::new("Ledger", properties=[
        @core.Property::new(
          "status",
          @core.PropertyKind::Scalar(@core.ScalarType::String),
        ),
        @core.Property::new(
          "count",
          @core.PropertyKind::Scalar(@core.ScalarType::Int),
        ),
        @core.Property::new(
          "ratio",
          @core.PropertyKind::Scalar(@core.ScalarType::Float),
        ),
        @core.Property::new(
          "flag",
          @core.PropertyKind::Scalar(@core.ScalarType::Boolean),
        ),
        @core.Property::new(
          "balance",
          @core.PropertyKind::Scalar(
            @core.ScalarType::Decimal(precision=10, scale=2),
          ),
        ),
        @core.Property::new(
          "small_dec",
          @core.PropertyKind::Scalar(
            @core.ScalarType::Decimal(precision=4, scale=2),
          ),
        ),
        @core.Property::new(
          "meta",
          @core.PropertyKind::Scalar(@core.ScalarType::Json),
        ),
        @core.Property::new(
          "updated_at",
          @core.PropertyKind::Scalar(@core.ScalarType::Timestamp),
        ),
      ]),
    ]),
  ]) catch {
    _ => abort("failed to compile eval_mod schema")
  }
  @storage.EntityToTableMap::from_schema(schema)
}

///|
test "ScalarExpr all 17 variants with DecimalValue exact arithmetic and Kleene 3-valued NULL logic" {
  let host : Map[String, @driver.SqlValue] = Map([])
  host.set("i", @driver.SqlValue::Int(10L))
  host.set("neg_i", @driver.SqlValue::Int(-7L))
  host.set("f", @driver.SqlValue::Float(2.5))
  host.set("neg_f", @driver.SqlValue::Float(-3.25))
  host.set("d", @driver.SqlValue::Decimal(dec_wb("10.50")))
  host.set("neg_d", @driver.SqlValue::Decimal(dec_wb("-4.25")))
  host.set("s", @driver.SqlValue::Text("alpha"))
  host.set("b_true", @driver.SqlValue::Bool(true))
  host.set("b_false", @driver.SqlValue::Bool(false))
  host.set("nil", @driver.SqlValue::Null)
  host.set("meta", @driver.SqlValue::Text("{\"nested\":{\"score\":42}}"))

  // 1-7: Column + 6 literal variants
  assert_eq(
    eval_scalar_expr(@core.ScalarExpr::Column("i"), host),
    @driver.SqlValue::Int(10L),
  )
  assert_eq(
    eval_scalar_expr(@core.ScalarExpr::Column("missing"), host),
    @driver.SqlValue::Null,
  )
  assert_eq(
    eval_scalar_expr(@core.ScalarExpr::Column("meta.nested.score"), host),
    @driver.SqlValue::Int(42L),
  )
  assert_eq(
    eval_scalar_expr(@core.ScalarExpr::IntLit(99L), host),
    @driver.SqlValue::Int(99L),
  )
  assert_eq(
    eval_scalar_expr(@core.ScalarExpr::FloatLit(1.5), host),
    @driver.SqlValue::Float(1.5),
  )
  assert_eq(
    eval_scalar_expr(@core.ScalarExpr::DecimalLit(dec_wb("12.34")), host),
    @driver.SqlValue::Decimal(dec_wb("12.34")),
  )
  assert_eq(
    eval_scalar_expr(@core.ScalarExpr::StringLit("hello"), host),
    @driver.SqlValue::Text("hello"),
  )
  assert_eq(
    eval_scalar_expr(@core.ScalarExpr::BoolLit(true), host),
    @driver.SqlValue::Bool(true),
  )
  assert_eq(
    eval_scalar_expr(@core.ScalarExpr::NullLit, host),
    @driver.SqlValue::Null,
  )

  // 8: Neg
  assert_eq(
    eval_scalar_expr(@core.ScalarExpr::Neg(@core.ScalarExpr::Column("i")), host),
    @driver.SqlValue::Int(-10L),
  )
  assert_eq(
    eval_scalar_expr(@core.ScalarExpr::Neg(@core.ScalarExpr::Column("f")), host),
    @driver.SqlValue::Float(-2.5),
  )
  assert_eq(
    eval_scalar_expr(@core.ScalarExpr::Neg(@core.ScalarExpr::Column("d")), host),
    @driver.SqlValue::Decimal(dec_wb("-10.50")),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Neg(@core.ScalarExpr::Column("nil")),
      host,
    ),
    @driver.SqlValue::Null,
  )

  // 9: Abs
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Abs(@core.ScalarExpr::Column("neg_i")),
      host,
    ),
    @driver.SqlValue::Int(7L),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Abs(@core.ScalarExpr::Column("neg_f")),
      host,
    ),
    @driver.SqlValue::Float(3.25),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Abs(@core.ScalarExpr::Column("neg_d")),
      host,
    ),
    @driver.SqlValue::Decimal(dec_wb("4.25")),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Abs(@core.ScalarExpr::Column("nil")),
      host,
    ),
    @driver.SqlValue::Null,
  )

  // 10: Binary (Add, Sub, Mul, Div, Mod across Int, Float, Decimal, mixed, NULL)
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Binary(
        op=@core.ScalarBinaryOp::Add,
        lhs=@core.ScalarExpr::Column("i"),
        rhs=@core.ScalarExpr::IntLit(5L),
      ),
      host,
    ),
    @driver.SqlValue::Int(15L),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Binary(
        op=@core.ScalarBinaryOp::Sub,
        lhs=@core.ScalarExpr::Column("d"),
        rhs=@core.ScalarExpr::DecimalLit(dec_wb("0.75")),
      ),
      host,
    ),
    @driver.SqlValue::Decimal(dec_wb("9.75")),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Binary(
        op=@core.ScalarBinaryOp::Mul,
        lhs=@core.ScalarExpr::Column("d"),
        rhs=@core.ScalarExpr::IntLit(3L),
      ),
      host,
    ),
    @driver.SqlValue::Decimal(dec_wb("31.50")),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Binary(
        op=@core.ScalarBinaryOp::Div,
        lhs=@core.ScalarExpr::DecimalLit(dec_wb("10.00")),
        rhs=@core.ScalarExpr::DecimalLit(dec_wb("3.00")),
      ),
      host,
      target_decimal_scale=Some(4),
    ),
    @driver.SqlValue::Decimal(dec_wb("3.3333")),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Binary(
        op=@core.ScalarBinaryOp::Mod,
        lhs=@core.ScalarExpr::DecimalLit(dec_wb("10.50")),
        rhs=@core.ScalarExpr::DecimalLit(dec_wb("3.00")),
      ),
      host,
    ),
    @driver.SqlValue::Decimal(dec_wb("1.50")),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Binary(
        op=@core.ScalarBinaryOp::Mod,
        lhs=@core.ScalarExpr::IntLit(10L),
        rhs=@core.ScalarExpr::IntLit(3L),
      ),
      host,
    ),
    @driver.SqlValue::Int(1L),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Binary(
        op=@core.ScalarBinaryOp::Add,
        lhs=@core.ScalarExpr::Column("i"),
        rhs=@core.ScalarExpr::Column("f"),
      ),
      host,
    ),
    @driver.SqlValue::Float(12.5),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Binary(
        op=@core.ScalarBinaryOp::Add,
        lhs=@core.ScalarExpr::Column("d"),
        rhs=@core.ScalarExpr::NullLit,
      ),
      host,
    ),
    @driver.SqlValue::Null,
  )
  // Division by zero & modulo by zero must raise
  let div_zero_failed = try {
    let _ = eval_scalar_expr(
      @core.ScalarExpr::Binary(
        op=@core.ScalarBinaryOp::Div,
        lhs=@core.ScalarExpr::DecimalLit(dec_wb("5.00")),
        rhs=@core.ScalarExpr::DecimalLit(dec_wb("0.00")),
      ),
      host,
    )
    false
  } catch {
    AsyncError::InvalidConfiguration(_) => true
    _ => false
  }
  assert_true(div_zero_failed)
  let mod_zero_failed = try {
    let _ = eval_scalar_expr(
      @core.ScalarExpr::Binary(
        op=@core.ScalarBinaryOp::Mod,
        lhs=@core.ScalarExpr::IntLit(5L),
        rhs=@core.ScalarExpr::IntLit(0L),
      ),
      host,
    )
    false
  } catch {
    AsyncError::InvalidConfiguration(_) => true
    _ => false
  }
  assert_true(mod_zero_failed)

  // 11: Coalesce
  assert_eq(
    eval_scalar_expr(@core.ScalarExpr::Coalesce([]), host),
    @driver.SqlValue::Null,
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Coalesce([
        @core.ScalarExpr::NullLit,
        @core.ScalarExpr::Column("missing"),
        @core.ScalarExpr::IntLit(77L),
        @core.ScalarExpr::IntLit(88L),
      ]),
      host,
    ),
    @driver.SqlValue::Int(77L),
  )

  // 12: Compare (Eq, Ne, Gt, Gte, Lt, Lte + differing decimal scales + NULL -> NULL)
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Compare(
        op=@core.ScalarCompareOp::Eq,
        lhs=@core.ScalarExpr::DecimalLit(dec_wb("1.50")),
        rhs=@core.ScalarExpr::DecimalLit(dec_wb("1.5")),
      ),
      host,
    ),
    @driver.SqlValue::Bool(true),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Compare(
        op=@core.ScalarCompareOp::Ne,
        lhs=@core.ScalarExpr::Column("i"),
        rhs=@core.ScalarExpr::DecimalLit(dec_wb("10.01")),
      ),
      host,
    ),
    @driver.SqlValue::Bool(true),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Compare(
        op=@core.ScalarCompareOp::Gt,
        lhs=@core.ScalarExpr::Column("d"),
        rhs=@core.ScalarExpr::IntLit(10L),
      ),
      host,
    ),
    @driver.SqlValue::Bool(true),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Compare(
        op=@core.ScalarCompareOp::Gte,
        lhs=@core.ScalarExpr::Column("i"),
        rhs=@core.ScalarExpr::IntLit(10L),
      ),
      host,
    ),
    @driver.SqlValue::Bool(true),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Compare(
        op=@core.ScalarCompareOp::Lt,
        lhs=@core.ScalarExpr::Column("s"),
        rhs=@core.ScalarExpr::StringLit("beta"),
      ),
      host,
    ),
    @driver.SqlValue::Bool(true),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Compare(
        op=@core.ScalarCompareOp::Lte,
        lhs=@core.ScalarExpr::Column("d"),
        rhs=@core.ScalarExpr::NullLit,
      ),
      host,
    ),
    @driver.SqlValue::Null,
  )

  // 13-15: And, Or, Not (Kleene 3-valued logic)
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::And(
        @core.ScalarExpr::BoolLit(false),
        @core.ScalarExpr::NullLit,
      ),
      host,
    ),
    @driver.SqlValue::Bool(false),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::And(
        @core.ScalarExpr::BoolLit(true),
        @core.ScalarExpr::NullLit,
      ),
      host,
    ),
    @driver.SqlValue::Null,
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Or(
        @core.ScalarExpr::BoolLit(true),
        @core.ScalarExpr::NullLit,
      ),
      host,
    ),
    @driver.SqlValue::Bool(true),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Or(
        @core.ScalarExpr::BoolLit(false),
        @core.ScalarExpr::NullLit,
      ),
      host,
    ),
    @driver.SqlValue::Null,
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::Not(@core.ScalarExpr::BoolLit(true)),
      host,
    ),
    @driver.SqlValue::Bool(false),
  )
  assert_eq(
    eval_scalar_expr(@core.ScalarExpr::Not(@core.ScalarExpr::NullLit), host),
    @driver.SqlValue::Null,
  )

  // 16-17: IsNull, IsNotNull
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::IsNull(@core.ScalarExpr::Column("nil")),
      host,
    ),
    @driver.SqlValue::Bool(true),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::IsNull(@core.ScalarExpr::Column("i")),
      host,
    ),
    @driver.SqlValue::Bool(false),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::IsNotNull(@core.ScalarExpr::Column("i")),
      host,
    ),
    @driver.SqlValue::Bool(true),
  )
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::IsNotNull(@core.ScalarExpr::Column("nil")),
      host,
    ),
    @driver.SqlValue::Bool(false),
  )
}

///|
test "FieldPatchExpr all 10 variants with Decimal(p,s) scaling, overflow rejection, and JSON coercion" {
  let table_map = build_eval_test_table_map()
  let host : Map[String, @driver.SqlValue] = Map([])
  host.set("status", @driver.SqlValue::Text("pending"))
  host.set("count", @driver.SqlValue::Int(4L))
  host.set("balance", @driver.SqlValue::Decimal(dec_wb("100.25")))
  host.set(
    "meta",
    @driver.SqlValue::Text("{\"origin\":\"web\",\"tag\":\"vip\"}"),
  )

  let outcome_json = @json.parse(
    "{\"refund\":\"12.50\",\"reason\":\"timeout\",\"nested\":{\"code\":504}}",
  ) catch {
    _ => abort("bad outcome json")
  }
  let event_json = @json.parse("{\"source\":\"scheduler\",\"bonus\":\"0.75\"}") catch {
    _ => abort("bad event json")
  }
  let ctx = PatchEvalContext::new(
    host,
    1700000000000L,
    outcome_json=Some(outcome_json),
    event_json=Some(event_json),
  )

  let patches : Array[@core.FieldPatchSpec] = [
    // 1: Literal (String)
    @core.FieldPatchSpec::new(
      property="status",
      expr=@core.FieldPatchExpr::literal(Json::string("settled")),
    ),
    // 2: DecimalLiteral with rescaling from scale 4 -> DECIMAL(10, 2)
    @core.FieldPatchSpec::new(
      property="small_dec",
      expr=@core.FieldPatchExpr::DecimalLiteral(dec_wb("12.3499")),
    ),
    // 3: Null
    @core.FieldPatchSpec::new(property="ratio", expr=@core.FieldPatchExpr::Null),
    // 4: NowMs
    @core.FieldPatchSpec::new(
      property="updated_at",
      expr=@core.FieldPatchExpr::NowMs,
    ),
    // 5: OutcomePath (nested) + 8: IncrementInt + 9: AddDecimal(OutcomePath) + 10: Scalar
    @core.FieldPatchSpec::new(
      property="count",
      expr=@core.FieldPatchExpr::IncrementInt(field="count", delta=3L),
    ),
    @core.FieldPatchSpec::new(
      property="balance",
      expr=@core.FieldPatchExpr::AddDecimal(
        field="balance",
        delta_expr=@core.FieldPatchExpr::OutcomePath("refund"),
      ),
    ),
    @core.FieldPatchSpec::new(
      property="flag",
      expr=@core.FieldPatchExpr::Scalar(
        @core.ScalarExpr::Compare(
          op=@core.ScalarCompareOp::Gte,
          lhs=@core.ScalarExpr::Column("balance"),
          rhs=@core.ScalarExpr::DecimalLit(dec_wb("100.00")),
        ),
      ),
    ),
    @core.FieldPatchSpec::new(
      property="meta",
      expr=@core.FieldPatchExpr::literal(
        @json.parse("{\"ok\":true,\"n\":2}") catch {
          _ => Json::null()
        },
      ),
    ),
  ]

  let result = eval_field_patches(table_map, "Ledger", patches, ctx)
  assert_eq(result.get("status"), Some(@driver.SqlValue::Text("settled")))
  assert_eq(
    result.get("small_dec"),
    Some(@driver.SqlValue::Decimal(dec_wb("12.34"))),
  )
  assert_eq(result.get("ratio"), Some(@driver.SqlValue::Null))
  assert_eq(
    result.get("updated_at"),
    Some(@driver.SqlValue::Int(1700000000000L)),
  )
  assert_eq(result.get("count"), Some(@driver.SqlValue::Int(7L)))
  assert_eq(
    result.get("balance"),
    Some(@driver.SqlValue::Decimal(dec_wb("112.75"))),
  )
  assert_eq(result.get("flag"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(
    result.get("meta"),
    Some(@driver.SqlValue::Text("{\"n\":2,\"ok\":true}")),
  )

  // 6: HostField (direct + dotted JSON path) & 7: EventPath (direct + missing -> Null)
  let hf_direct = eval_field_patch_expr(
    @core.FieldPatchExpr::HostField("status"),
    ctx,
  )
  assert_eq(hf_direct, @driver.SqlValue::Text("pending"))
  let hf_nested = eval_field_patch_expr(
    @core.FieldPatchExpr::HostField("meta.tag"),
    ctx,
  )
  assert_eq(hf_nested, @driver.SqlValue::Text("vip"))
  let ep_direct = eval_field_patch_expr(
    @core.FieldPatchExpr::EventPath("source"),
    ctx,
  )
  assert_eq(ep_direct, @driver.SqlValue::Text("scheduler"))
  let ep_missing = eval_field_patch_expr(
    @core.FieldPatchExpr::EventPath("no_such_key"),
    ctx,
  )
  assert_eq(ep_missing, @driver.SqlValue::Null)
  let op_nested = eval_field_patch_expr(
    @core.FieldPatchExpr::OutcomePath("nested.code"),
    ctx,
  )
  assert_eq(op_nested, @driver.SqlValue::Int(504L))

  // IncrementInt from Null/missing starts at 0 + delta
  let inc_from_missing = eval_field_patch_expr(
    @core.FieldPatchExpr::IncrementInt(field="missing_counter", delta=-2L),
    ctx,
  )
  assert_eq(inc_from_missing, @driver.SqlValue::Int(-2L))

  // AddDecimal from missing base + EventPath decimal string
  let add_from_missing = eval_field_patch_expr(
    @core.FieldPatchExpr::AddDecimal(
      field="missing_bal",
      delta_expr=@core.FieldPatchExpr::EventPath("bonus"),
    ),
    ctx,
  )
  assert_eq(add_from_missing, @driver.SqlValue::Decimal(dec_wb("0.75")))

  // AddDecimal with Null delta propagates Null
  let add_null_delta = eval_field_patch_expr(
    @core.FieldPatchExpr::AddDecimal(
      field="balance",
      delta_expr=@core.FieldPatchExpr::Null,
    ),
    ctx,
  )
  assert_eq(add_null_delta, @driver.SqlValue::Null)

  // DECIMAL(4, 2) precision overflow must be rejected (max magnitude is 99.99)
  let overflow_rejected = try {
    let _ = eval_field_patches(
      table_map,
      "Ledger",
      [
        @core.FieldPatchSpec::new(
          property="small_dec",
          expr=@core.FieldPatchExpr::DecimalLiteral(dec_wb("100.00")),
        ),
      ],
      ctx,
    )
    false
  } catch {
    AsyncError::InvalidConfiguration(_) => true
    _ => false
  }
  assert_true(overflow_rejected)
}

///|
test "Scientific notation Double and Json::Number to DecimalValue conversion across all patch & scalar paths" {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("sci_mod", entities=[
      @core.Entity::new("Metric", properties=[
        @core.Property::new(
          "fine_amt",
          @core.PropertyKind::Scalar(
            @core.ScalarType::Decimal(precision=12, scale=8),
          ),
        ),
        @core.Property::new(
          "large_amt",
          @core.PropertyKind::Scalar(
            @core.ScalarType::Decimal(precision=24, scale=2),
          ),
        ),
        @core.Property::new(
          "small_amt",
          @core.PropertyKind::Scalar(
            @core.ScalarType::Decimal(precision=10, scale=2),
          ),
        ),
      ]),
    ]),
  ]) catch {
    _ => abort("failed to compile sci_mod")
  }
  let table_map = @storage.EntityToTableMap::from_schema(schema)
  let host : Map[String, @driver.SqlValue] = Map([])
  host.set("fine_amt", @driver.SqlValue::Decimal(dec_wb("0.00000100")))
  host.set("flt_tiny", @driver.SqlValue::Float(0.0000001))
  host.set("flt_neg", @driver.SqlValue::Float(-2.5e-6))

  let outcome_json = @json.parse(
    "{\"tiny\":0.0000001,\"neg_tiny\":-2.5e-6,\"big\":1e21,\"pos_exp\":1.25e+3}",
  ) catch {
    _ => abort("bad sci json")
  }
  let ctx = PatchEvalContext::new(host, 1000L, outcome_json=Some(outcome_json))

  // 1. Literal(Json::number(0.0000001)) -> DECIMAL(12, 8) = 0.00000010
  let p1 = eval_field_patches(
    table_map,
    "Metric",
    [
      @core.FieldPatchSpec::new(
        property="fine_amt",
        expr=@core.FieldPatchExpr::literal(Json::number(0.0000001)),
      ),
      @core.FieldPatchSpec::new(
        property="large_amt",
        expr=@core.FieldPatchExpr::literal(Json::number(1.0e21)),
      ),
      @core.FieldPatchSpec::new(
        property="small_amt",
        expr=@core.FieldPatchExpr::OutcomePath("pos_exp"),
      ),
    ],
    ctx,
  )
  assert_eq(
    p1.get("fine_amt"),
    Some(@driver.SqlValue::Decimal(dec_wb("0.00000010"))),
  )
  assert_eq(
    p1.get("large_amt"),
    Some(@driver.SqlValue::Decimal(dec_wb("1000000000000000000000.00"))),
  )
  assert_eq(
    p1.get("small_amt"),
    Some(@driver.SqlValue::Decimal(dec_wb("1250.00"))),
  )

  // 2. AddDecimal with OutcomePath scientific notation & negative exponent
  let p2 = eval_field_patches(
    table_map,
    "Metric",
    [
      @core.FieldPatchSpec::new(
        property="fine_amt",
        expr=@core.FieldPatchExpr::AddDecimal(
          field="fine_amt",
          delta_expr=@core.FieldPatchExpr::OutcomePath("neg_tiny"),
        ),
      ),
    ],
    ctx,
  )
  // 0.00000100 + (-0.0000025) = -0.00000150
  assert_eq(
    p2.get("fine_amt"),
    Some(@driver.SqlValue::Decimal(dec_wb("-0.00000150"))),
  )

  // 3. ScalarExpr Binary & Compare mixing Decimal and FloatLit(0.0000001) / Float(-2.5e-6)
  let sum_sci = eval_scalar_expr(
    @core.ScalarExpr::Binary(
      op=@core.ScalarBinaryOp::Add,
      lhs=@core.ScalarExpr::Column("fine_amt"),
      rhs=@core.ScalarExpr::FloatLit(0.0000001),
    ),
    host,
  )
  assert_eq(sum_sci, @driver.SqlValue::Decimal(dec_wb("0.00000110")))

  let cmp_sci = eval_scalar_expr(
    @core.ScalarExpr::Compare(
      op=@core.ScalarCompareOp::Eq,
      lhs=@core.ScalarExpr::DecimalLit(dec_wb("-0.0000025")),
      rhs=@core.ScalarExpr::Column("flt_neg"),
    ),
    host,
  )
  assert_eq(cmp_sci, @driver.SqlValue::Bool(true))

  // 4. Outbox BoolExp Decimal comparison with scientific notation Json::Number (same bug class)
  let ob_match = eval_bool_exp_on_fields(
    @core.BoolExp::atom("fine_amt", @core.MatchOp::gte(Json::number(0.0000001))),
    host,
  )
  assert_true(ob_match)
  let ob_eq = eval_bool_exp_on_fields(
    @core.BoolExp::atom("fine_amt", @core.MatchOp::eq(Json::number(1.0e-6))),
    host,
  )
  assert_true(ob_eq)

  // 5. Scientific notation overflow into DECIMAL(10, 2) must be rejected cleanly
  let sci_overflow = try {
    let _ = eval_field_patches(
      table_map,
      "Metric",
      [
        @core.FieldPatchSpec::new(
          property="small_amt",
          expr=@core.FieldPatchExpr::OutcomePath("big"),
        ),
      ],
      ctx,
    )
    false
  } catch {
    AsyncError::InvalidConfiguration(_) => true
    _ => false
  }
  assert_true(sci_overflow)
}

///|
test "field_patch_eval wb: If short-circuit, SubDecimal, AddInt, SubInt, and Div/Mod zero guards" {
  let host_fields : Map[String, @driver.SqlValue] = Map([
    ("balance", @driver.SqlValue::Decimal(dec_wb("100.5000"))),
    ("quota", @driver.SqlValue::Int(25L)),
    ("denom_zero", @driver.SqlValue::Int(0L)),
    ("f_zero", @driver.SqlValue::Float(0.0)),
    ("d_zero", @driver.SqlValue::Decimal(dec_wb("0.0000"))),
    ("flag", @driver.SqlValue::Bool(true)),
  ])
  let ctx = PatchEvalContext::new(
    host_fields,
    2000L,
    outcome_fields=Map([
      ("amount", @driver.SqlValue::Text("12.2500")),
      ("delta_int", @driver.SqlValue::Int(7L)),
    ]),
  )

  // ScalarExpr::If short-circuits over divide-by-zero
  assert_eq(
    eval_scalar_expr(
      @core.ScalarExpr::if_(
        cond=@core.ScalarExpr::ne(
          @core.ScalarExpr::col("denom_zero"),
          @core.ScalarExpr::int(0L),
        ),
        then_expr=@core.ScalarExpr::div(
          @core.ScalarExpr::int(10L),
          @core.ScalarExpr::col("denom_zero"),
        ),
        else_expr=@core.ScalarExpr::int(99L),
      ),
      host_fields,
    ),
    @driver.SqlValue::Int(99L),
  )

  // SubDecimal, AddInt, SubInt, FieldPatchExpr::If
  assert_eq(
    eval_field_patch_expr(
      @core.FieldPatchExpr::SubDecimal(
        field="balance",
        delta_expr=@core.FieldPatchExpr::OutcomePath("amount"),
      ),
      ctx,
    ),
    @driver.SqlValue::Decimal(dec_wb("88.2500")),
  )
  assert_eq(
    eval_field_patch_expr(
      @core.FieldPatchExpr::AddInt(
        field="quota",
        delta_expr=@core.FieldPatchExpr::OutcomePath("delta_int"),
      ),
      ctx,
    ),
    @driver.SqlValue::Int(32L),
  )
  assert_eq(
    eval_field_patch_expr(
      @core.FieldPatchExpr::SubInt(
        field="quota",
        delta_expr=@core.FieldPatchExpr::OutcomePath("delta_int"),
      ),
      ctx,
    ),
    @driver.SqlValue::Int(18L),
  )
  assert_eq(
    eval_field_patch_expr(
      @core.FieldPatchExpr::If(
        cond=@core.ScalarExpr::col("flag"),
        then_expr=@core.FieldPatchExpr::SubDecimal(
          field="balance",
          delta_expr=@core.FieldPatchExpr::OutcomePath("amount"),
        ),
        else_expr=@core.FieldPatchExpr::HostField("balance"),
      ),
      ctx,
    ),
    @driver.SqlValue::Decimal(dec_wb("88.2500")),
  )

  // All 6 Div/Mod by zero combinations must raise InvalidConfiguration
  let zero_exprs : Array[@core.ScalarExpr] = [
    @core.ScalarExpr::Binary(
      op=@core.ScalarBinaryOp::Div,
      lhs=@core.ScalarExpr::int(10L),
      rhs=@core.ScalarExpr::col("denom_zero"),
    ),
    @core.ScalarExpr::Binary(
      op=@core.ScalarBinaryOp::Mod,
      lhs=@core.ScalarExpr::int(10L),
      rhs=@core.ScalarExpr::col("denom_zero"),
    ),
    @core.ScalarExpr::Binary(
      op=@core.ScalarBinaryOp::Div,
      lhs=@core.ScalarExpr::float(10.0),
      rhs=@core.ScalarExpr::col("f_zero"),
    ),
    @core.ScalarExpr::Binary(
      op=@core.ScalarBinaryOp::Mod,
      lhs=@core.ScalarExpr::float(10.0),
      rhs=@core.ScalarExpr::col("f_zero"),
    ),
    @core.ScalarExpr::Binary(
      op=@core.ScalarBinaryOp::Div,
      lhs=@core.ScalarExpr::col("balance"),
      rhs=@core.ScalarExpr::col("d_zero"),
    ),
    @core.ScalarExpr::Binary(
      op=@core.ScalarBinaryOp::Mod,
      lhs=@core.ScalarExpr::col("balance"),
      rhs=@core.ScalarExpr::col("d_zero"),
    ),
  ]
  for zexpr in zero_exprs {
    let failed = try {
      let _ = eval_scalar_expr(zexpr, host_fields)
      false
    } catch {
      AsyncError::InvalidConfiguration(_) => true
      _ => false
    }
    assert_true(failed)
  }
}

///|
test "async field_patch_eval Decimal Div matches sync patch_eval on Decimal(18, 4) (1 / 3 -> 0.3333)" {
  let entity = @core.Entity::new("DivAlign", properties=[
    @core.Property::decimal("num", precision=18, scale=0),
    @core.Property::decimal("den", precision=18, scale=0),
    @core.Property::decimal("ratio", precision=18, scale=4, nullable=true),
  ])
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("div_align_mod", entities=[entity]),
  ])
  let table_map = @storage.EntityToTableMap::from_schema(schema)
  let ctx = PatchEvalContext::new(
    Map([
      ("num", @driver.SqlValue::Decimal(dec_wb("1"))),
      ("den", @driver.SqlValue::Decimal(dec_wb("3"))),
    ]),
    1000L,
  )
  let patch_res = eval_field_patches(
    table_map,
    "DivAlign",
    [
      @core.FieldPatchSpec::new(
        property="ratio",
        expr=@core.FieldPatchExpr::Scalar(
          @core.ScalarExpr::Binary(
            op=@core.ScalarBinaryOp::Div,
            lhs=@core.ScalarExpr::Column("num"),
            rhs=@core.ScalarExpr::Column("den"),
          ),
        ),
      ),
    ],
    ctx,
  )
  assert_eq(
    patch_res.get("ratio"),
    Some(@driver.SqlValue::Decimal(dec_wb("0.3333"))),
  )
}

///|
/// The value is computed from the row, which may hold a secret.
test "a patch whose decimal does not fit its column is refused without the value" {
  let schema = @core.Schema::new(entities=[
    @core.Entity::new("Purse", properties=[
      @core.Property::decimal("held", precision=6, scale=2, sensitivity=Secret),
    ]),
  ])
  let purse = @storage.EntityToTableMap::from_schema(schema)
    .get_entity("Purse")
    .unwrap()
  let held = purse.columns.iter().find_first(c => c.property_name == "held")
  let sum : @driver.SqlValue = Decimal(
    @core.DecimalValue::from_string("10076.54"),
  )
  let told = try {
    ignore(coerce_sql_value_for_column(sum, held))
    "fits"
  } catch {
    AsyncError::InvalidConfiguration(message) => message
    _ => "another error"
  }
  assert_eq(told, "decimal value exceeds DECIMAL(6,2) for column 'held'")
}
