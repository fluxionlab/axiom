///|
let max : Int64 = 9223372036854775807L

///|
let min : Int64 = -9223372036854775808L

///|
test "a text of digits is its integer or nothing" {
  for
    item in [
      ("0", Some(0L)),
      ("-0", Some(0L)),
      ("+7", Some(7L)),
      ("007", Some(7L)),
      ("9223372036854775807", Some(max)),
      ("-9223372036854775808", Some(min)),
      ("9223372036854775808", None),
      ("-9223372036854775809", None),
      ("18446744073709551617", None),
      ("98765400000000000000", None),
      ("", None),
      ("-", None),
      ("+-1", None),
      ("1.0", None),
      ("1e3", None),
      (" 1", None),
      ("１", None),
    ] {
    let (text, expected) = item
    assert_eq((text, @exact_int.from_text(text)), (text, expected))
  }
}

///|
test "a double is the integer it is equal to or nothing" {
  for
    item in [
      (0.0, Some(0L)),
      (-3.0, Some(-3L)),
      (9007199254740992.0, Some(9007199254740992L)),
      (9223372036854774784.0, Some(9223372036854774784L)),
      (-9223372036854775808.0, Some(min)),
      (9223372036854775808.0, None),
      (-9223372036854777856.0, None),
      (1.0e300, None),
      (1.5, None),
      (0.0 / 0.0, None),
      (1.0 / 0.0, None),
    ] {
    let (number, expected) = item
    assert_eq(@exact_int.from_double(number), expected)
  }
}

///|
test "arithmetic beyond the range is nothing" {
  let numbers = [
    min,
    min + 1L,
    -4611686018427387905L,
    -4611686018427387904L,
    -3037000500L,
    -10L,
    -1L,
    0L,
    1L,
    2L,
    3037000500L,
    4611686018427387904L,
    max - 1L,
    max,
  ]
  let exact = (n : @bigint.BigInt) => @exact_int.from_text(n.to_string())
  for a in numbers {
    let big_a = @bigint.BigInt::from_int64(a)
    assert_eq(@exact_int.neg(a), exact(-big_a))
    assert_eq(@exact_int.abs(a), if a < 0L { exact(-big_a) } else { Some(a) })
    for b in numbers {
      let big_b = @bigint.BigInt::from_int64(b)
      assert_eq(@exact_int.add(a, b), exact(big_a + big_b))
      assert_eq(@exact_int.sub(a, b), exact(big_a - big_b))
      assert_eq(@exact_int.mul(a, b), exact(big_a * big_b))
      assert_eq(
        @exact_int.div(a, b),
        if b == 0L {
          None
        } else {
          exact(big_a / big_b)
        },
      )
    }
  }
}

///|
test "a JSON number is the integer its text writes or nothing" {
  let number = (text : String) => {
    match @json.parse(text, preserve_number_repr=true) {
      Number(n, repr~) =>
        match @exact_int.from_json_number(n, repr) {
          Ok(value) => Some(value)
          Err(_) => None
        }
      _ => fail("no number")
    }
  }
  for
    item in [
      ("0", Some(0L)),
      ("-0.0", Some(0L)),
      ("0e999999999999999999999", Some(0L)),
      ("1.0", Some(1L)),
      ("10e-1", Some(1L)),
      ("0.1E1", Some(1L)),
      ("1e18", Some(1000000000000000000L)),
      ("9007199254740993.0", Some(9007199254740993L)),
      ("9.007199254740993e15", Some(9007199254740993L)),
      ("9223372036854775807.0", Some(max)),
      ("9223372036854775807e0", Some(max)),
      ("92233720368547758070e-1", Some(max)),
      ("-9223372036854775808.00", Some(min)),
      ("9223372036854775808", None),
      ("-9223372036854775809", None),
      ("9007199254740992.5", None),
      ("1.0000000000000000000001", None),
      ("1e-400", None),
      ("1e400", None),
      ("1e999999999", None),
      ("1e-999999999", None),
      ("1e99999999999999999999", None),
      ("1.5", None),
    ] {
    let (text, expected) = item
    assert_eq((text, number(text)), (text, expected))
  }
}

///|
test "a JSON number without its text is an integer as far as no two are the same float" {
  let number = (n : Double) => {
    match @exact_int.from_json_number(n, None) {
      Ok(value) => Some(value)
      Err(_) => None
    }
  }
  for
    item in [
      (9007199254740991.0, Some(9007199254740991L)),
      (-9007199254740991.0, Some(-9007199254740991L)),
      (9007199254740992.0, None),
      (-9223372036854775808.0, None),
      (1.5, None),
      (0.0 / 0.0, None),
    ] {
    let (given, expected) = item
    assert_eq(number(given), expected)
  }
}

///|
test "a JSON number read for no column is not another integer" {
  for
    item in [
      ("7.0", "Int(7)"),
      ("1.5", "Float(1.5)"),
      ("1e300", "Float("),
      ("9007199254740993.0", "Int(9007199254740993)"),
      ("9007199254740992.5", "Float("),
      ("1e-400", "Float("),
      ("9223372036854775808", "Float("),
    ] {
    let (text, expected) = item
    guard @json.parse(text, preserve_number_repr=true) is Number(n, repr~) else {
      fail("no number")
    }
    let read = @debug.to_string(@exact_int.value_from_json_number(n, repr))
    assert_true(read.has_prefix(expected))
  }
  assert_eq(
    @exact_int.value_from_json_number(1.0e18, None),
    Int(1000000000000000000L),
  )
}

///|
test "a JSON number for a column of text is the same number, in one way" {
  for
    item in [
      ("7.0", "7"),
      ("1.50", "1.5"),
      ("9007199254740993.0", "9007199254740993"),
      ("9007199254740992.5", "9007199254740992.5"),
      ("9223372036854775808", "9223372036854775808"),
      ("1e300", "1e+300"),
      ("1e+300", "1e+300"),
      ("1e400", "1e400"),
      ("1e-400", "1e-400"),
      ("1e99999999999999999999", "1e99999999999999999999"),
      ("1e-99999999999999999999", "1e-99999999999999999999"),
    ] {
    let (text, expected) = item
    guard @json.parse(text, preserve_number_repr=true) is Number(n, repr~) else {
      fail("no number")
    }
    assert_eq(@exact_int.text_from_json_number(n, repr), expected)
  }
}

///|
test "a written decimal keeps its digits" {
  for
    item in [
      ("1.50", Some("1.50")),
      ("15e-1", Some("1.5")),
      ("-1.5e-3", Some("-0.0015")),
      ("1.5e3", Some("1500")),
      ("123456789012345678.25", Some("123456789012345678.25")),
      ("0e5", Some("0")),
      ("1e1001", None),
      ("x", None),
    ] {
    let (text, expected) = item
    assert_eq(
      (text, @exact_int.decimal_from_written(text).map(d => d.to_string())),
      (text, expected),
    )
  }
}

///|
test "an int and a float make the exact integer or are told to be lost" {
  let mixed = (op : @core.ScalarBinaryOp, n : Int64, f : Double) => {
    @exact_int.mixed(op, Int(n), Float(f))
  }
  let cases : Array[(@core.ScalarBinaryOp, Int64, Double, @exact_int.Mixed)] = [
    (Add, max, 0.0, Exactly(max)),
    (Add, max, 1.0, Lost),
    (Add, min, -1.0, Lost),
    (Add, max, -9223372036854777856.0, Exactly(-2049L)),
    (Add, 9007199254740993L, 1.0, Exactly(9007199254740994L)),
    (Mul, 3L, 2.0, Exactly(6L)),
    (Sub, min, -9223372036854775808.0, Exactly(0L)),
    (Add, 1L, 0.5, AsFloats),
    (Add, 9007199254740993L, 0.5, Lost),
    (Div, 1L, 2.0, AsFloats),
    (Div, max, 1.0, Lost),
  ]
  for item in cases {
    let (op, n, f, expected) = item
    assert_eq(mixed(op, n, f), expected)
  }
  assert_eq(
    @exact_int.mixed(Sub, Float(-9223372036854775808.0), Int(min)),
    Exactly(0L),
  )
}

///|
test "a number of a declaration keeps the digits no Float holds" {
  for
    item in [
      ("7", "Int(7)"),
      ("9007199254740993", "Int(9007199254740993)"),
      ("9007199254740993.0", "Int(9007199254740993)"),
      ("1.5", "Float(1.5)"),
      ("0.10", "Float(0.1)"),
      ("9223372036854775808", "Float("),
      ("1e300", "Float("),
      ("9223372036854775809", "Decimal("),
      ("9007199254740992.5", "Decimal("),
      ("1234567890123456.78", "Decimal("),
    ] {
    let (text, expected) = item
    guard @json.parse(text, preserve_number_repr=true) is Number(n, repr~) else {
      fail("no number")
    }
    let read = @debug.to_string(@exact_int.literal_from_json_number(n, repr))
    assert_true(read.has_prefix(expected))
  }
  assert_eq(
    @exact_int.literal_from_json_number(1.0e18, None),
    Int(1000000000000000000L),
  )
}

///|
test "numbers of different kinds are compared as the numbers they are" {
  let decimal = (text : String) => {
    @driver.SqlValue::Decimal(@core.DecimalValue::from_string(text))
  }
  // From the smallest; those in one array are the same number.
  let ordered : Array[Array[@driver.SqlValue]] = [
    [Float(-1.0 / 0.0)],
    [Float(-1.0e300)],
    [Int(min), Float(-9223372036854775808.0)],
    [Int(-9007199254740993L)],
    [Int(-9007199254740992L), Float(-9007199254740992.0)],
    [Float(-0.5), decimal("-0.50")],
    [Int(0L), Float(0.0), Float(-0.0), decimal("0")],
    [decimal("0.1"), Float(0.1)],
    [Int(9007199254740992L), Float(9007199254740992.0)],
    [decimal("9007199254740992.5")],
    [Int(9007199254740993L), decimal("9007199254740993")],
    [Float(1152921504606846976.0), Int(1152921504606846976L)],
    [Int(1152921504606846977L)],
    [Int(max)],
    [Float(9223372036854775808.0), decimal("9223372036854775808")],
    [Float(1.0 / 0.0)],
  ]
  for i, left in ordered {
    for j, right in ordered {
      for a in left {
        for b in right {
          assert_eq(@exact_int.compare(a, b), Some(i.compare(j)))
        }
      }
    }
  }
  for
    value in (
      [Int(1L), Float(1.0), decimal("1"), Text("1")] : Array[@driver.SqlValue]) {
    assert_eq(@exact_int.compare(value, Float(0.0 / 0.0)), None)
    assert_eq(@exact_int.compare(value, Text("1")), None)
    assert_eq(@exact_int.compare(Null, value), None)
  }
}

///|
test "a value is compared with JSON as its column holds it" {
  let number = (text : String) => @json.parse(text, preserve_number_repr=true)
  let compare = @exact_int.compare_with_json
  assert_eq(
    compare(Int(9007199254740992L), number("9007199254740993")),
    Some(-1),
  )
  assert_eq(
    compare(Int(9007199254740993L), number("9007199254740992.5")),
    Some(1),
  )
  // A float is as near to the number as a float can be.
  assert_eq(compare(Float(0.1), number("0.1000000000000000000001")), Some(0))
  let decimal = @core.DecimalValue::from_string("1.50")
  assert_eq(compare(Decimal(decimal), number("1.5")), Some(0))
  assert_eq(compare(Decimal(decimal), Json::string("1.5")), Some(0))
  assert_eq(compare(Decimal(decimal), Json::string("x")), None)
  assert_eq(compare(Int(1L), Json::string("1")), None)
  assert_eq(compare(Int(1L), Json::boolean(true)), None)
}
