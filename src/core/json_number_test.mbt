// Numbers of JSON: one text for one number, no text of another number, and the bytes of the rule
// before this one wherever that rule wrote the number it was given.

///|
/// The rule before `parse_json`: the text a number came with was not looked at.
fn canonical_before(n : Double) -> String {
  if n.is_nan() {
    "\"[NaN]\""
  } else if n.is_inf() {
    if n > 0.0 {
      "\"[Infinity]\""
    } else {
      "\"[-Infinity]\""
    }
  } else if n == 0.0 {
    "0"
  } else if n.floor() == n &&
    n >= -9007199254740991.0 &&
    n <= 9007199254740991.0 {
    n.to_int64().to_string()
  } else {
    n.to_string()
  }
}

///|
/// The next of a fixed sequence of numbers (splitmix64).
fn next_random(state : Ref[UInt64]) -> UInt64 {
  state.val = state.val + 0x9E3779B97F4A7C15UL
  let a = (state.val ^ (state.val >> 30)) * 0xBF58476D1CE4E5B9UL
  let b = (a ^ (a >> 27)) * 0x94D049BB133111EBUL
  b ^ (b >> 31)
}

///|
/// The ways to write the number `digits` × 10^`exponent`; `digits` begins and ends with none of
/// its own zeros.
fn spellings(
  negative : Bool,
  digits : String,
  exponent : Int32,
) -> Array[String] {
  let sign = if negative { "-" } else { "" }
  let out = [
    "\{sign}\{digits}e\{exponent}",
    "\{sign}\{digits}E\{exponent}",
    "\{sign}\{digits}.0e\{exponent}",
    "\{sign}\{digits}00e\{exponent - 2}",
    "\{sign}0.\{digits}e\{exponent + digits.length()}",
    "\{sign}0.000\{digits}e\{exponent + digits.length() + 3}",
  ]
  if exponent >= 0 && exponent <= 45 {
    out.push(sign + digits + "0".repeat(exponent))
    out.push(sign + digits + "0".repeat(exponent) + ".000")
  }
  if exponent < 0 && exponent >= -45 {
    let padded = "0".repeat((1 - exponent - digits.length()).max(0)) + digits
    let point = padded.length() + exponent
    out.push(sign + padded[:point].to_owned() + "." + padded[point:].to_owned())
    out.push(
      sign + padded[:point].to_owned() + "." + padded[point:].to_owned() + "0",
    )
  }
  out
}

///|
fn random_number(state : Ref[UInt64]) -> (Bool, String, Int32) {
  let length = (next_random(state) % 24UL).to_int() + 1
  let buf = StringBuilder()
  for i in 0..<length {
    let digit = next_random(state)
    // Neither the first nor the last digit is a zero.
    buf.write_string(
      (if i == 0 || i == length - 1 { digit % 9UL + 1UL } else { digit % 10UL }).to_string(),
    )
  }
  let exponent = match next_random(state) % 4UL {
    0UL => 0
    1UL => (next_random(state) % 24UL).to_int()
    2UL => -(next_random(state) % 30UL).to_int()
    _ => (next_random(state) % 700UL).to_int() - 350
  }
  (next_random(state) % 2UL == 0UL, buf.to_string(), exponent)
}

///|
test "one number has one text, however it is written, and another number another" {
  let state : Ref[UInt64] = Ref(1UL)
  let numbers : Map[String, String] = Map([])
  for _ in 0..<20000 {
    let (negative, digits, exponent) = random_number(state)
    let number = "\{negative} \{digits} \{exponent}"
    let mut text : String? = None
    for spelling in spellings(negative, digits, exponent) {
      let written = @core.canonical_json_stringify(@text.parse_json(spelling))
      if text is Some(text) {
        assert_eq(written, text)
      }
      text = Some(written)
      let raw = @json.parse(spelling, preserve_number_repr=true)
      assert_eq(@core.canonical_json_stringify(raw), written)
      // What is stored is read back as the same number.
      let again = @text.parse_json(written)
      assert_eq(@core.canonical_json_stringify(again), written)
      assert_eq(
        @core.canonical_json_stringify(@text.parse_json(@text.json_text(again))),
        written,
      )
    }
    guard text is Some(text) else { continue }
    if numbers.get(text) is Some(other) {
      assert_eq(other, number)
    }
    numbers[text] = number
  }
}

///|
test "the bytes differ from before only where another number was written" {
  let state : Ref[UInt64] = Ref(2UL)
  let mut changed = 0
  for i in 0..<60000 {
    let n = match i % 4 {
      0 => next_random(state).reinterpret_as_double()
      1 => (next_random(state).reinterpret_as_int64() >> (i % 64)).to_double()
      2 =>
        (next_random(state).reinterpret_as_int64() >> 20).to_double() / 1000.0
      _ => (next_random(state).reinterpret_as_int64() >> 11).to_double() * 256.0
    }
    let before = canonical_before(n)
    // Made of a `Double`.
    let now = @core.canonical_json_stringify(Json::number(n))
    if now != before {
      changed += 1
      // An integer beyond 2^53, which `before` is not.
      assert_true(
        n.abs() > 9007199254740991.0 && n.abs() < 36893488147419103232.0,
      )
      assert_true(now.trim_start(chars="-").iter().all(c => c is ('0'..<='9')))
      assert_true(now != before && now.length() == before.length())
      guard @json.parse(now) is Number(read, ..) else { fail(now) }
      assert_eq(read, n)
    }
    guard !n.is_nan() && !n.is_inf() else { continue }
    // Parsed from its shortest text, with the text kept and without.
    let text = n.to_string()
    guard @json.parse(text) is Number(parsed, ..) else { fail(text) }
    assert_eq(parsed, n)
    let kept = @core.canonical_json_stringify(@text.parse_json(text))
    if n.abs() <= 9007199254740991.0 || n.abs() >= 36893488147419103232.0 {
      assert_eq(kept, before)
    } else {
      // The text is an integer, and stays.
      assert_eq(kept, text)
    }
  }
  assert_true(changed > 1000)
}

///|
test "a number is stored again in the way @json.parse and stringify store it" {
  let state : Ref[UInt64] = Ref(3UL)
  let texts = [
    "0", "-0", "1", "1.0", "1e0", "1.50", "-2.500e2", "0.10", "1E+2", "9007199254740991",
    "9007199254740993", "1152921504606846976", "1152921504606847000", "1e18", "1e22",
    "1e300",
  ]
  for _ in 0..<5000 {
    let n = next_random(state).reinterpret_as_double()
    if !n.is_nan() && !n.is_inf() {
      texts.push(n.to_string())
    }
  }
  // Up to 15 digits and beyond, with the point in every place.
  for i in 0..<20000 {
    let digits = (next_random(state) >> (i % 64)).to_string()
    let point = (next_random(state) % (digits.length().to_uint64() + 1UL)).to_int()
    let before = if point == 0 { "0" } else { digits[:point].to_owned() }
    let text = if point == digits.length() {
      digits
    } else {
      before + "." + digits[point:].to_owned()
    }
    let one = @text.parse_json(text)
    guard one is Number(n, repr~) else { fail(text) }
    // The number `text` is, whether the text is kept or the `Double` is that number.
    assert_eq(@text.number_text(n, repr), @text.number_text(n, Some(text)))
  }
  for text in texts {
    let object = "{\"a\":[\{text},{\"b\":\{text}}],\"c\":\"\{text}\"}"
    assert_eq(
      @text.parse_json(object).stringify(),
      @json.parse(object).stringify(),
    )
  }
}

///|
test "every integer of a row keeps its digits" {
  let state : Ref[UInt64] = Ref(4UL)
  let integers = [
    0L, 1L, -1L, 9007199254740991L, 9007199254740992L, 9007199254740993L, -9007199254740993L,
    1152921504606846976L, 1234567890123456789L, 9223372036854775807L, -9223372036854775808L,
  ]
  for i in 0..<20000 {
    integers.push(next_random(state).reinterpret_as_int64() >> (i % 64))
  }
  for n in integers {
    let json = @text.json_of_int(n)
    assert_eq(@text.json_text(json), n.to_string())
    assert_eq(@core.canonical_json_stringify(json), n.to_string())
    assert_eq(
      @core.canonical_json_stringify(@text.parse_json(@text.json_text(json))),
      n.to_string(),
    )
  }
}

///|
test "numbers no Double holds, and those that are none" {
  let written = text => @core.canonical_json_stringify(@text.parse_json(text))
  debug_inspect(
    [
      "9007199254740992.5", "12345678901234567890123", "1e400", "-1E+400", "1e-400",
      "0.10000000000000000001", "1.00", "-0.0", "0e999",
    ].map(written),
    content=(
      #|[
      #|  "9007199254740992.5",
      #|  "12345678901234567890123",
      #|  "1e400",
      #|  "-1e400",
      #|  "1e-400",
      #|  "0.10000000000000000001",
      #|  "1",
      #|  "0",
      #|  "0",
      #|]
    ),
  )
  for n in [0.0 / 0.0, 1.0 / 0.0, -1.0 / 0.0] {
    assert_eq(
      @core.canonical_json_stringify(Json::number(n)),
      canonical_before(n),
    )
  }
}

///|
test "a number keeps its value as deep as JSON is read, and next to half a surrogate pair" {
  let half = (0xDC00).unsafe_to_char().to_string()
  // With the object in the innermost of them.
  let depth = @text.MAX_READ_JSON_DEPTH - 1
  let inner = "{\"n\":1152921504606846976,\"m\":9007199254740992.50}"
  let deep = "[".repeat(depth) + inner + "]".repeat(depth)
  assert_true(
    @text.json_text(@text.parse_json(deep)) == deep.replace(old=".50", new=".5"),
  )
  // What is written may be deeper.
  let mut deeper = @text.parse_json(inner)
  for _ in 0..<200000 {
    deeper = [deeper]
  }
  assert_true(
    @text.json_text(deeper) ==
    "[".repeat(200000) + inner.replace(old=".50", new=".5") + "]".repeat(200000),
  )
  // A number made of a `Double` has no text with it.
  let made = Json::number(1152921504606846976.0)
  for text in ["", half] {
    let value = Json::object(
      Map([("a", Json::array([made, Json::string(text)])), ("b", made)]),
    )
    assert_eq(
      @text.json_text(value).replace(old=half, new=""),
      "{\"a\":[1152921504606846976,\"\"],\"b\":1152921504606846976}",
    )
  }
}
