///|
/// Whitebox verification of `ERStorage::decode_row_to_fields` physical column-name
/// fallback and SQLite non-zero integer boolean normalization.

///|
test "decode_row_to_fields normalizes non-zero SQLite Bool ints and falls back to physical column names" {
  let item = @core.Entity::new("DecodeWbItem", properties=[
    @core.Property::boolean("isActive"),
    @core.Property::decimal("unitPrice", precision=12, scale=2),
    @core.Property::float("weightScore"),
    @core.Property::int("countVal"),
  ])
  let schema = @core.Schema::new(entities=[item])
  let storage = ERStorage::new(schema, @driver.Dialect::Sqlite)
  let mapping = storage
    .table_map(@kernel.Cap::mint())
    .get_entity("DecodeWbItem")
    .unwrap()

  // Simulate an unaliased raw SQLite SqlRow carrying physical column names
  let col_active = mapping.column_by_property.get("isActive").unwrap()
  let col_price = mapping.column_by_property.get("unitPrice").unwrap()
  let col_weight = mapping.column_by_property.get("weightScore").unwrap()
  let col_count = mapping.column_by_property.get("countVal").unwrap()

  let raw_row : @driver.SqlRow = {
    columns: [
      col_active.column_name,
      col_price.column_name,
      col_weight.column_name,
      col_count.column_name,
      "__axiom_synthetic_tag",
    ],
    values: [
      @driver.SqlValue::Int(2L),
      @driver.SqlValue::Int(12345L),
      @driver.SqlValue::Int(7L),
      @driver.SqlValue::Int(99L),
      @driver.SqlValue::Text("keep_me"),
    ],
  }
  let decoded = storage.decode_row_to_fields(
    mapping.column_by_property,
    raw_row,
  )
  assert_eq(decoded.get("isActive"), Some(@driver.SqlValue::Bool(true)))
  assert_eq(
    decoded.get("unitPrice"),
    Some(@driver.SqlValue::Decimal(@core.DecimalValue::from_string("123.45"))),
  )
  assert_eq(decoded.get("weightScore"), Some(@driver.SqlValue::Float(7.0)))
  assert_eq(decoded.get("countVal"), Some(@driver.SqlValue::Int(99L)))
  assert_eq(
    decoded.get("__axiom_synthetic_tag"),
    Some(@driver.SqlValue::Text("keep_me")),
  )

  // Negative/zero integer normalization on Bool column
  let raw_zero_neg : @driver.SqlRow = {
    columns: ["isActive"],
    values: [@driver.SqlValue::Int(0L)],
  }
  let dec_zero = storage.decode_row_to_fields(
    mapping.column_by_property,
    raw_zero_neg,
  )
  assert_eq(dec_zero.get("isActive"), Some(@driver.SqlValue::Bool(false)))

  let raw_neg : @driver.SqlRow = {
    columns: ["isActive"],
    values: [@driver.SqlValue::Int(-5L)],
  }
  let dec_neg = storage.decode_row_to_fields(
    mapping.column_by_property,
    raw_neg,
  )
  assert_eq(dec_neg.get("isActive"), Some(@driver.SqlValue::Bool(true)))
}
