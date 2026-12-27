///|
/// What a value is stored as and read back, or why it is not taken. Half of a surrogate pair is told
/// by its number: `moon test` leaves out a test that fails with one in its message, and says that all
/// have passed.
fn[T] there_and_back(t : Type[T], value : T) -> String {
  let said = try {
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
  @text.one_line(said)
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
  for unseen in [" \n ", "\u{3000}", "\u{200B}"] {
    assert_eq(
      there_and_back(t, unseen),
      "no: text with something in it that is seen",
    )
  }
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
  assert_eq(there_and_back(t, units(9999L, scale=2)), "Int(9999)")
  assert_eq(there_and_back(t, units(-9999L, scale=2)), "Int(-9999)")
  assert_eq(there_and_back(t, units(12500L, scale=2)), wanted)
  assert_eq(there_and_back(t, units(10000L, scale=2)), wanted)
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
/// What JSON text is read as and written again.
fn again(text : String) -> String {
  try (json.enc)((json.dec)(Text(text))) catch {
    BadValue(why) => "no: \{why}"
  } noraise {
    Text(written) => written
    _ => "no text"
  }
}

///|
test "json is kept as it is" {
  assert_eq(
    there_and_back(json, { "a": [1, null] }),
    "Text(\"{\\\"a\\\":[1,null]}\")",
  )
  assert_eq(reads(json, Text("{")), "no: JSON")
  assert_eq(reads(json, Int(1L)), "no: JSON")
  // No `Double` holds these.
  for
    text in [
      "1152921504606846976", "9007199254740993", "0.10000000000000000555",
    ] {
    assert_eq(again(text), text)
  }
}

///|
test "half of a surrogate pair is refused in json, wherever it is" {
  let half = String::from_array([(0xDC00).unsafe_to_char()])
  let wanted = "no: JSON without half of a surrogate pair"
  // Next to what is escaped `Json::stringify` ends the process.
  assert_eq(there_and_back(json, Json::string(half + "\"")), wanted)
  assert_eq(
    there_and_back(json, [Json::object(Map([(half, Json::null())]))]),
    wanted,
  )
  assert_eq(reads(json, Text("[\"" + half + "\"]")), wanted)
  // Outside of a string `@json.parse` does.
  assert_eq(reads(json, Text("[" + half + "]")), "no: JSON")
}

///|
test "json has no NaN and no infinity" {
  let wanted = "no: JSON without NaN and infinity"
  let not_finite = [
    @double.not_a_number, @double.infinity, @double.neg_infinity,
  ]
  for n in not_finite {
    assert_eq(there_and_back(json, Json::number(n)), wanted)
    assert_eq(there_and_back(json, { "a": [Json::number(n)] }), wanted)
  }
  // Text that looks like what they are printed as is text.
  assert_eq(again("\"[NaN]\""), "\"[NaN]\"")
  // More than a `Double` holds, and a number all the same.
  assert_eq(again("1e400"), "1e400")
}

///|
test "json is as deep as what is read back" {
  let nested = (levels : Int32) => "[".repeat(levels) + "]".repeat(levels)
  let most = @text.MAX_JSON_DEPTH
  assert_eq(again(nested(most)), nested(most))
  assert_eq(again(nested(most + 1)), "no: JSON of at most \{most} levels")
}

///|
test "a moment, a length of time and a decimal tell what they hold" {
  assert_eq(at_ms(5L).ms(), 5L)
  assert_eq(hours(1L).ms(), 3_600_000L)
  let price = units(1250L, scale=2)
  assert_eq((price.units(), price.scale()), (1250L, 2))
}

///|
test "what was erased is not stored as what is empty" {
  let t = personal(opt(int))
  assert_eq((t.enc)(Erased), Gone)
  assert_eq((t.enc)(Known(None)), Null)
}

///|
test "a choice takes what it was declared with, and nothing added to the list later" {
  let all = [Red, Green]
  let t = one_of(all)
  all.clear()
  assert_eq(reads(t, Text("green")), "yes")
}

///|
test "personal data is changed where it is" {
  let mut asked = 0
  let longer = (s : String) => {
    asked += 1
    "\{s}!"
  }
  assert_true(Personal::of("a").inside(longer) == Known("a!"))
  assert_true((Personal::Erased : Personal[String]).inside(longer) == Erased)
  assert_eq(asked, 1)
}

///|
test "no value, a value and an erased one are three things in a computed column" {
  let ty = apart(on_record(opt(int)))
  @debug.assert_eq(ty.plan, Opt(Personal(Int, on_record=true)))
  for
    given in [
      ((None : Personal[Int64]?), @plan.Value::Null),
      (Some(Known(3)), Int(3)),
      (Some(Erased), Gone),
    ] {
    @debug.assert_eq((ty.enc)(given.0), given.1)
    assert_true((ty.dec)(given.1) == given.0)
    // The type a column is declared with reads it the same way.
    let declared = opt(on_record(int))
    @debug.assert_eq(declared.plan, ty.plan)
    assert_true((declared.dec)(given.1) == given.0)
  }
}
