///|
/// What a value is stored as and read back, or why it is not taken.
fn[T] there_and_back(t : Type[T], value : T) -> String {
  try {
    let stored = (t.enc)(value)
    let again = (t.enc)((t.dec)(stored))
    if again != stored {
      "read back as another value"
    } else {
      @debug.to_string(stored)
    }
  } catch {
    BadValue(why) => "no: \{why}"
  }
}

///|
fn[T] reads(t : Type[T], stored : @plan.Value) -> String {
  try (t.dec)(stored) catch {
    BadValue(why) => "no: \{why}"
  } noraise {
    _ => "yes"
  }
}

///|
test "text is taken by its length in characters" {
  let t = text(least=1, most=3)
  assert_eq(there_and_back(t, "abc"), "Text(\"abc\")")
  // Four UTF-16 units, two characters.
  assert_true(there_and_back(t, "\u{1F600}\u{1F600}").has_prefix("Text("))
  assert_eq(there_and_back(t, "abcd"), "no: text of at most 3 characters")
  assert_eq(there_and_back(t, ""), "no: text of at least 1 characters")
  assert_eq(there_and_back(t, " \n "), "no: text of at least 1 characters")
  assert_eq(there_and_back(text(least=0, most=3), " "), "Text(\" \")")
}

///|
test "text no database holds is refused going in and coming out" {
  let t = text(least=0, most=9)
  assert_eq(there_and_back(t, "a\u{0}"), "no: text without the character NUL")
  let half = String::from_array([(0xD800).unsafe_to_char()])
  assert_eq(
    there_and_back(t, half),
    "no: text without half of a surrogate pair",
  )
  assert_eq(reads(t, Text(half)), "no: text without half of a surrogate pair")
  assert_eq(reads(t, Int(1L)), "no: text")
}

///|
test "a decimal keeps its digits and its scale" {
  let t = decimal(4, 2)
  assert_eq(there_and_back(t, units(-1250L, scale=2)), "Int(-1250)")
  let wanted = "no: a number of 4 digits, 2 of them after the point"
  assert_eq(there_and_back(t, units(12500L, scale=2)), wanted)
  assert_eq(there_and_back(t, units(1250L, scale=3)), wanted)
  assert_eq(reads(t, Int(12500L)), wanted)
  // The least integer has no opposite: its digits are still counted.
  assert_eq(
    there_and_back(decimal(18, 0), units(-9223372036854775808L, scale=0)),
    "no: a number of 18 digits, 0 of them after the point",
  )
}

///|
test "a length of time beyond the largest integer stops there" {
  assert_eq(days(2L).ms, 172_800_000L)
  assert_eq(hours(9223372036854775807L).ms, 9223372036854775807L)
  assert_eq(hours(-9223372036854775807L).ms, -9223372036854775807L)
}

///|
test "a vector has its dimensions and a direction" {
  let t = vector(2)
  let wanted = "no: 2 numbers, not all of them zero"
  assert_eq(there_and_back(t, Vector::new([0.0, 1.0])), "Floats([0, 1])")
  assert_eq(there_and_back(t, Vector::new([1.0])), wanted)
  assert_eq(there_and_back(t, Vector::new([0.0, 0.0])), wanted)
  assert_eq(there_and_back(t, Vector::new([1.0, @double.not_a_number])), wanted)
}

///|
test "no value, a value that is erased and a change to no value are three" {
  let t = edit(personal(opt(int)))
  assert_eq(there_and_back(t, Keep), "One({})")
  assert_eq(there_and_back(t, To(Known(None))), "One({ \"to\": Null })")
  assert_eq(there_and_back(t, To(Erased)), "One({ \"to\": Gone })")
  assert_eq(there_and_back(t, To(Known(Some(1L)))), "One({ \"to\": Int(1) })")
}

///|
test "neither printing shows a secret or personal data" {
  let s = Secret::of("key")
  assert_eq("\{s} \{@debug.to_string(s)}", "*** \"***\"")
  assert_eq(@debug.to_string(Personal::of("Ann")), "\"<personal>\"")
  assert_eq(@debug.to_string((Erased : Personal[String])), "\"<erased>\"")
}

///|
test "json is kept as it is" {
  assert_eq(
    there_and_back(json, { "a": [1, null] }),
    "Text(\"{\\\"a\\\":[1,null]}\")",
  )
  assert_eq(reads(json, Text("{")), "no: JSON")
}
