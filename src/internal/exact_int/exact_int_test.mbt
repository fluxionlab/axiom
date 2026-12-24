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
