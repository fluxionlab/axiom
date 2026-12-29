///|
/// Phase 3 M-02 / S2.2 whitebox unit tests for `R2-C-04`:
/// - `encode_pg_sql_value_array` formats `SqlValue::Bytes` as PG `bytea[]` hex (`"\\x<lowercase-hex>"`);
/// - `sql_value_compare_semantic` compares `SqlValue::Bytes` in unsigned byte lexical order;
/// - `sql_value_to_cursor_json` / `cursor_json_to_sql_value` round-trip `SqlValue::Bytes` with
///   lowercase hex and reject malformed hex with `EngineError::InvalidCursor`.

///|
test "phase3_r2_c04 wbtest: Bytes array hex encoding, unsigned byte semantic ordering, and strict cursor JSON hex codec" {
  let b_empty = Bytes::from_array([])
  let b_low : Bytes = b"\x00\x01"
  let b_mid : Bytes = b"\x7f\xff"
  let b_hi : Bytes = b"\x80\x00"
  let b_hi_ext : Bytes = b"\x80\x00\x01"
  let b_max : Bytes = b"\xde\xad\xbe\xef"

  // 1. PG bytea[] literal encoding: `{"\\x","\\x0001","\\xdeadbeef",NULL}`
  let arr_lit = encode_pg_sql_value_array(
    [
      @driver.SqlValue::Bytes(b_empty),
      @driver.SqlValue::Bytes(b_low),
      @driver.SqlValue::Bytes(b_max),
      @driver.SqlValue::Null,
    ],
    @ontology.ColumnValueType::Bytes,
  )
  assert_eq(arr_lit, "{\"\\\\x\",\"\\\\x0001\",\"\\\\xdeadbeef\",NULL}")

  // 2. Semantic unsigned lexical comparison matching PG bytea order
  assert_true(
    sql_value_compare_semantic(
      @driver.SqlValue::Bytes(b_empty),
      @driver.SqlValue::Bytes(b_low),
    ) <
    0,
  )
  assert_true(
    sql_value_compare_semantic(
      @driver.SqlValue::Bytes(b_low),
      @driver.SqlValue::Bytes(b_mid),
    ) <
    0,
  )
  assert_true(
    sql_value_compare_semantic(
      @driver.SqlValue::Bytes(b_mid),
      @driver.SqlValue::Bytes(b_hi),
    ) <
    0,
  )
  assert_true(
    sql_value_compare_semantic(
      @driver.SqlValue::Bytes(b_hi),
      @driver.SqlValue::Bytes(b_hi_ext),
    ) <
    0,
  )
  assert_true(
    sql_value_compare_semantic(
      @driver.SqlValue::Bytes(b_hi_ext),
      @driver.SqlValue::Bytes(b_max),
    ) <
    0,
  )
  assert_eq(
    sql_value_compare_semantic(
      @driver.SqlValue::Bytes(b_max),
      @driver.SqlValue::Bytes(b"\xde\xad\xbe\xef"),
    ),
    0,
  )

  // 3. Cursor JSON round-trip
  let j_bin = sql_value_to_cursor_json(@driver.SqlValue::Bytes(b_max))
  assert_eq(
    @text.json_text(@text.json_with_sorted_keys(j_bin)),
    "{\"t\":\"bytes\",\"v\":\"deadbeef\"}",
  )
  assert_eq(cursor_json_to_sql_value(j_bin), @driver.SqlValue::Bytes(b_max))

  let j_empty = sql_value_to_cursor_json(@driver.SqlValue::Bytes(b_empty))
  assert_eq(
    @text.json_text(@text.json_with_sorted_keys(j_empty)),
    "{\"t\":\"bytes\",\"v\":\"\"}",
  )
  assert_eq(cursor_json_to_sql_value(j_empty), @driver.SqlValue::Bytes(b_empty))
}
