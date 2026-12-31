///|
/// Whitebox unit test for `M-01-S1` (`F-05`):
/// Verifies `sql_value_compare_semantic` defines a strict total order (reflexive,
/// anti-symmetric, and transitive across ALL triples), eliminating the cross-type
/// 3-cycle `Int(2) < Int(10) < Text("15") < Int(2)` via fixed `type_rank`.

///|
test "m01_s1_f05_sql_value_compare_total_order_wbtest" {
  let vals : Array[@driver.SqlValue] = [
    @driver.SqlValue::Int(-5L),
    @driver.SqlValue::Int(2L),
    @driver.SqlValue::decimal_from_unscaled(
      @bigint.BigInt::from_int64(250L),
      scale=2,
    ),
    @driver.SqlValue::Int(10L),
    @driver.SqlValue::decimal_from_unscaled(
      @bigint.BigInt::from_int64(1000L),
      scale=2,
    ),
    @driver.SqlValue::decimal_from_unscaled(
      @bigint.BigInt::from_int64(1050L),
      scale=2,
    ),
    @driver.SqlValue::Float(1.5),
    @driver.SqlValue::Text("15"),
    @driver.SqlValue::Text("2"),
    @driver.SqlValue::Bool(false),
    @driver.SqlValue::Bool(true),
    @driver.SqlValue::Bytes(b"\x01"),
    @driver.SqlValue::Bytes(b"\x80"),
    @driver.SqlValue::Null,
  ]

  // Direct witness for the historical 3-cycle: Int(2) < Int(10) < Text("15") AND Int(2) < Text("15")!
  let c_2_10 = sql_value_compare_semantic(
    @driver.SqlValue::Int(2L),
    @driver.SqlValue::Int(10L),
  )
  let c_10_t15 = sql_value_compare_semantic(
    @driver.SqlValue::Int(10L),
    @driver.SqlValue::Text("15"),
  )
  let c_2_t15 = sql_value_compare_semantic(
    @driver.SqlValue::Int(2L),
    @driver.SqlValue::Text("15"),
  )
  assert_true(c_2_10 < 0, msg="Int(2) < Int(10)")
  assert_true(c_10_t15 < 0, msg="Int(10) < Text('15') by type_rank")
  assert_true(c_2_t15 < 0, msg="Int(2) < Text('15') by type_rank (no 3-cycle!)")

  // Int(10) == Decimal(10.00) in the unified Numeric rank
  assert_eq(
    sql_value_compare_semantic(
      @driver.SqlValue::Int(10L),
      @driver.SqlValue::decimal_from_unscaled(
        @bigint.BigInt::from_int64(1000L),
        scale=2,
      ),
    ),
    0,
  )

  // Exhaustive reflexivity, anti-symmetry, and transitivity across all triples
  let n = vals.length()
  for i = 0; i < n; i = i + 1 {
    assert_eq(sql_value_compare_semantic(vals[i], vals[i]), 0)
    for j = 0; j < n; j = j + 1 {
      let cij = sql_value_compare_semantic(vals[i], vals[j])
      let cji = sql_value_compare_semantic(vals[j], vals[i])
      if cij < 0 {
        assert_true(cji > 0, msg="anti-symmetry failed for (\{i}, \{j})")
      } else if cij > 0 {
        assert_true(cji < 0, msg="anti-symmetry failed for (\{i}, \{j})")
      } else {
        assert_eq(cji, 0)
      }
      for k = 0; k < n; k = k + 1 {
        let cjk = sql_value_compare_semantic(vals[j], vals[k])
        let cik = sql_value_compare_semantic(vals[i], vals[k])
        if cij <= 0 && cjk <= 0 {
          assert_true(
            cik <= 0,
            msg="transitivity failed for (\{i}, \{j}, \{k})",
          )
          if cij < 0 || cjk < 0 {
            assert_true(
              cik < 0,
              msg="strict transitivity failed for (\{i}, \{j}, \{k})",
            )
          }
        }
      }
    }
  }
}
