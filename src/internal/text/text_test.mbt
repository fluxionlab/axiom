///|
fn text_of(units : Array[Int32]) -> String {
  let out = StringBuilder()
  for unit in units {
    out.write_char(unit.unsafe_to_char())
  }
  out.to_string()
}

///|
/// Every text of up to four of: either half, what JSON escapes, and a letter.
fn texts() -> Array[String] {
  let units = [0xD83D, 0xDE00, 0x22, 0x5C, 0x0A, 0x01, 0x61]
  let mut last : Array[Array[Int32]] = [[]]
  let all : Array[String] = [""]
  for _ in 0..<4 {
    let next : Array[Array[Int32]] = []
    for some in last {
      for unit in units {
        next.push([..some, unit])
      }
    }
    for some in next {
      all.push(text_of(some))
    }
    last = next
  }
  all
}

///|
test "json_text writes any text, and reading it gives the text back" {
  for text in texts() {
    let value = Json::object(Map([(text, Json::array([Json::string(text)]))]))
    let written = @text.json_text(value)
    assert_eq(@json.parse(written), value)
    assert_eq(@text.has_half_pair(written), @text.has_half_pair(text))
    assert_eq(@text.json_has_half_pair(value), @text.has_half_pair(text))
    let whole = @text.json_to_tell(value)
    assert_false(@text.json_has_half_pair(whole))
    if !@text.has_half_pair(text) {
      assert_eq(written, value.stringify())
      assert_eq(whole, value)
    }
  }
}

///|
test "json_text writes what has no half as Json::stringify does" {
  let value : Json = {
    "n": [0, -1.5, 1.0e300, null, true, false],
    "": {},
    "nested": { "中文 😀": ["\u{1F}\u{7F}/\\\"\t", []] },
  }
  assert_eq(@text.json_text(value), value.stringify())
  let big = Json::number(1, repr="12345678901234567890")
  assert_eq(
    @text.json_text(Json::array([big, text_of([0xDE00])])),
    {
      let written = "[12345678901234567890,\""
      written + text_of([0xDE00]) + "\"]"
    },
  )
}

///|
/// Next to a half all is as `Json::stringify` writes it without one, where
/// something follows an array or an object that is closed, and where one is empty.
test "json_text writes what is next to a half as Json::stringify does" {
  let value = fn(text : String) -> Json {
    {
      "a": text,
      "b": [1, [], text, { "x": null, "y": [true, [text], 2] }, {}, "z"],
      "c": {},
      "d": { "e": { "f": text }, "g": [] },
      "h": -1.5,
    }
  }
  let low = text_of([0xDE00])
  let expected = value("@").stringify()
  assert_true(
    @text.json_text(value(low)) == expected.replace_all(old="@", new=low),
  )
  let whole = @text.json_to_tell(value(low))
  assert_eq(whole.stringify(), value("\u{FFFD}").stringify())
}

///|
/// `@json.parse` ended the process where the second half stands without the
/// first outside of a string.
test "parse_json reads any text, or refuses it as malformed" {
  let tokens = [
    text_of([0xD83D]),
    text_of([0xDE00]),
    "\"",
    "\\",
    "\n",
    "[",
    "{",
    ",",
    ":",
    "1",
    "t",
  ]
  let mut last = [""]
  for _ in 0..<4 {
    last = last.map(start => tokens.map(token => start + token)).flatten()
    for text in last {
      let read = Some(@text.parse_json(text)) catch { _ => None }
      if !@text.has_half_pair(text) {
        let expected = Some(@json.parse(text)) catch { _ => None }
        assert_eq(read, expected)
      } else if read is Some(value) {
        // Only where the half is in a string, which is read as it is.
        assert_true(@text.json_has_half_pair(value))
      }
    }
  }
}

///|
test "parse_json reads a half within a string, and tells where one outside is" {
  let half = text_of([0xDE00])
  let within = "{\"a \\\"" + half + "\":[\"" + half + "\\n\"]}"
  assert_eq(
    @text.parse_json(within),
    Json::object(Map([("a \"" + half, Json::array([half + "\n"]))])),
  )
  let told = @text.parse_json("[1,\n 2, " + half + "]") catch {
    err => {
      assert_true(err.to_string().has_suffix(" at line 2, column 4"))
      return
    }
  }
  fail("read as \{@debug.to_string(told)}")
}

///|
/// The text is looked at in blocks: a pair and a half at each place of them,
/// and over their ends.
test "has_half_pair finds a half wherever it is, and no whole pair" {
  let high = text_of([0xD83D])
  let low = text_of([0xDE00])
  for filler in ["a", "中", "😀"] {
    for before in 0..<140 {
      for after in [0, 1, 63, 64, 65] {
        let start = filler.repeat(before)
        let end = filler.repeat(after)
        assert_false(@text.has_half_pair(start + end))
        assert_false(@text.has_half_pair(start + "a😀" + end))
        assert_true(@text.has_half_pair(start + high + end))
        assert_true(@text.has_half_pair(start + low + end))
        assert_true(@text.has_half_pair(start + low + high + end))
      }
    }
  }
}

///|
/// `last` within `depth` arrays and objects, by turns.
fn nested(depth : Int32, last : Json) -> Json {
  let mut value = last
  for i in 0..<depth {
    value = if i % 2 == 0 {
      Json::array([value])
    } else {
      Json::object(Map([("k", value)]))
    }
  }
  value
}

///|
/// `nested`, written as JSON, for a `last` that is written as `last`.
fn nested_text(depth : Int32, last : String) -> String {
  let half = depth / 2
  "{\"k\":[".repeat(half) + last + "]}".repeat(half)
}

///|
/// The core library writes JSON however deep it is, and so does the framework,
/// which looks at it, copies it and refuses it without a call for each level:
/// that ended the process, on js from 3400 levels, on native from 80000.
test "JSON is looked at, written and copied however deep it is" {
  let depth = 200000
  let low = text_of([0xDE00])
  // Not compared with `assert_eq`, which would print them.
  let whole = nested(depth, Json::string("a"))
  assert_true(@text.json_is_too_deep(whole))
  assert_false(@text.json_has_half_pair(whole))
  assert_true(@text.json_text(whole) == nested_text(depth, "\"a\""))
  let copy = @text.copied_json(whole)
  assert_true(@text.json_text(copy) == nested_text(depth, "\"a\""))
  let broken = nested(depth, Json::string(low))
  assert_true(@text.json_has_half_pair(broken))
  assert_true(@text.json_text(broken) == nested_text(depth, "\"" + low + "\""))
}

///|
test "an error tells JSON as deep as it is taken" {
  let low = text_of([0xDE00])
  let limit = @text.MAX_JSON_DEPTH
  assert_eq(
    @text.json_text(@text.json_to_tell(nested(limit, Json::string(low)))),
    nested_text(limit, "\"\u{FFFD}\""),
  )
  for depth in [limit + 2, 200000] {
    let deep = nested(depth, Json::string(low))
    let expected = nested_text(
      limit, "\"[beyond 256 arrays and objects in one another]\"",
    )
    assert_eq(@text.json_text(@text.json_to_tell(deep)), expected)
    assert_eq(@text.json_text(@text.json_within_depth(deep)), expected)
    assert_eq(
      @text.json_text(Json::object(@text.fields_to_tell(Map([(low, deep)])))),
      "{\"\u{FFFD}\":" + expected + "}",
    )
  }
  let kept = nested(limit, Json::string(low))
  assert_true(@text.json_within_depth(kept) == kept)
}

///|
/// Beside what is deep there is much that is not, and `[` in strings.
test "JSON is too deep by the arrays and objects in one another alone" {
  let limit = @text.MAX_JSON_DEPTH
  let wide = Json::array(
    Array::makei(1000, i => {
      if i % 2 == 0 {
        Json::array([])
      } else {
        Json::object(Map([("[{\"\\", Json::string("[[{{\\\""))]))
      }
    }),
  )
  assert_false(@text.json_is_too_deep(Json::null(), limit=0))
  assert_true(@text.json_is_too_deep([], limit=0))
  for last in [Json::null(), Json::array([]), Json::object(Map([])), wide] {
    let own = match last {
      Null => 0
      Array([]) | Object(_) => 1
      _ => 2
    }
    for depth in [limit - own, limit - own + 1] {
      // An even number around it, for `nested_text`.
      let value = Json::array([Json::null(), nested(depth - 1, last)])
      let too_deep = depth + own > limit
      assert_eq(@text.json_is_too_deep(value), too_deep)
      assert_eq(@text.json_text_is_too_deep(value.stringify()), too_deep)
    }
  }
}

///|
test "parse_json reads as deep as the framework writes, and no deeper" {
  let limit = @text.MAX_READ_JSON_DEPTH
  assert_true(
    @text.parse_json(nested_text(limit, "1")) == nested(limit, Json::number(1)),
  )
  for depth in [limit + 2, 200000] {
    let told = @text.parse_json(nested_text(depth, "1")) catch {
      TooDeep => continue
      err => fail(err.to_string())
    }
    fail("\{depth} levels are read: \{told is Array(_)}")
  }
  // What is not JSON is told as that.
  let told = @text.parse_json("[".repeat(200000)) catch {
    NotJson(_) => return
    err => fail(err.to_string())
  }
  fail("read: \{told is Array(_)}")
}

///|
test "JSON that is taken can be read once the framework has put its own around it" {
  assert_true(
    @text.MAX_JSON_DEPTH + @text.MAX_WRAPPED_JSON_DEPTH <=
    @text.MAX_READ_JSON_DEPTH,
  )
  assert_true(
    @text.MAX_KEPT_JSON_DEPTH + @text.MAX_WRAPPED_JSON_DEPTH <=
    @text.MAX_READ_JSON_DEPTH,
  )
}

///|
test "a name is told with the few it may have been meant for" {
  let known = ["AddItem", "AddItems", "RemoveItem", "Pay", "additem", "Ship"]
  assert_eq(@text.similar_names("AddItme", known), [
    "AddItem", "additem", "AddItems",
  ])
  assert_eq(@text.similar_names("ADDITEM", known), [
    "AddItem", "additem", "AddItems",
  ])
  assert_eq(@text.similar_names("Pya", known), ["Pay"])
  assert_eq(@text.similar_names("Pay", known), [])
  assert_eq(@text.similar_names("Cancel", known), [])
  assert_eq(@text.similar_names("", known), [])
  assert_eq(@text.similar_names("x", []), [])
}

///|
test "a number is written without its exponent" {
  for
    item in [
      ("1.50", Some("1.50")),
      ("15e-1", Some("1.5")),
      ("-1.5E-3", Some("-0.0015")),
      ("1.5e3", Some("1500")),
      ("0e5", Some("0")),
      ("1e1001", None),
      ("1e-1001", None),
      ("xe1", None),
    ] {
    assert_eq((item.0, @text.without_exponent(item.0)), item)
  }
}

///|
test "a number without its text may be rounded beyond 2^53" {
  assert_false(@text.may_be_rounded(9007199254740991.0, None))
  assert_false(@text.may_be_rounded(1.5, None))
  assert_false(
    @text.may_be_rounded(9007199254740992.0, Some("9007199254740992")),
  )
  assert_true(@text.may_be_rounded(9007199254740992.0, None))
  assert_true(@text.may_be_rounded(-9007199254740992.0, Some(" ")))
}

///|
test "what is stored under the text of a number is found under the texts it had" {
  for
    one in [
      (
        "[5,0.1,1e+21,9007199254740992,\"9007199254740993\",{\"b\":true,\"a\":null}]",
        [],
      ),
      ("[9007199254740993]", ["[9007199254740992]"]),
      ("{\"b\":0.10000000000000000001,\"a\":0}", ["{\"b\":0.1,\"a\":0}"]),
      ("[1152921504606846976]", ["[1152921504606847000]"]),
      (
        "[1152921504606846977]",
        ["[1152921504606846976]", "[1152921504606847000]"],
      ),
      ("[1e400]", ["[\"Infinity\"]"]),
    ] {
    let (text, before) = one
    assert_eq(
      (text, @text.json_texts_of_earlier_versions(text)),
      (text, before),
    )
  }
}

///|
test "parse_json_strict rejects duplicate keys including nested and unicode-escaped equivalents" {
  let cases = [
    "{\"a\":1,\"a\":2}", "{\"outer\":{\"k\":1,\"k\":2}}", "{\"a\":1,\"\\u0061\":2}",
    "{\"nested\":[{\"x\":true,\"\\u0078\":false}]}",
  ]
  for raw in cases {
    let rejected = try {
      ignore(@text.parse_json_strict(raw))
      false
    } catch {
      @text.JsonTextError::NotJson(_) => true
      @text.JsonTextError::TooDeep => false
    }
    assert_true(rejected)
  }
  // Distinct keys and exact number representation preservation succeed.
  let parsed = @text.parse_json_strict(
    "{\"a\":9007199254740993,\"b\":{\"c\":0.10000000000000000001}}",
  )
  assert_eq(
    @text.json_text(@text.json_with_sorted_keys(parsed)),
    "{\"a\":9007199254740993,\"b\":{\"c\":0.10000000000000000001}}",
  )
}

///|
test "parse_json_strict guards unpaired UTF-16 surrogates and enforces depth limit" {
  // Unpaired trailing surrogate outside JSON string is rejected cleanly without crashing.
  let buf = StringBuilder()
  buf.write_string("{\"a\":1}")
  buf.write_char(Int32::unsafe_to_char(0xDC00))
  let bad_surrogate = buf.to_string()
  let surrogate_rejected = try {
    ignore(@text.parse_json_strict(bad_surrogate))
    false
  } catch {
    @text.JsonTextError::NotJson(_) => true
    @text.JsonTextError::TooDeep => false
  }
  assert_true(surrogate_rejected)

  // Nesting depth at MAX_JSON_DEPTH succeeds; MAX_JSON_DEPTH + 1 raises TooDeep.
  let ok_depth = "[".repeat(@text.MAX_JSON_DEPTH) +
    "]".repeat(@text.MAX_JSON_DEPTH)
  let _ = @text.parse_json_strict(ok_depth)

  let too_deep_text = "[".repeat(@text.MAX_JSON_DEPTH + 1) +
    "]".repeat(@text.MAX_JSON_DEPTH + 1)
  let depth_rejected = try {
    ignore(@text.parse_json_strict(too_deep_text))
    false
  } catch {
    @text.JsonTextError::TooDeep => true
    @text.JsonTextError::NotJson(_) => false
  }
  assert_true(depth_rejected)
}

///|
test "parse_json_strict with preserve_number_repr=true keeps trailing zeros while preserving depth, duplicate-key, and surrogate guards" {
  // Trailing zeros preserved through `json_with_sorted_keys` and `json_text` (`R3-B-05`, `L-04`)
  let parsed = @text.parse_json_strict(
    "{\"b\":10.50,\"a\":{\"x\":0.00,\"y\":100.250}}",
    preserve_number_repr=true,
  )
  assert_eq(
    @text.json_text(@text.json_with_sorted_keys(parsed)),
    "{\"a\":{\"x\":0.00,\"y\":100.250},\"b\":10.50}",
  )
  // Default (`preserve_number_repr=false`) remains unchanged
  let parsed_default = @text.parse_json_strict("{\"d\":10.50}")
  assert_eq(@text.json_text(parsed_default), "{\"d\":10.5}")

  // Duplicate keys still rejected with `preserve_number_repr=true`
  let dup_rejected = try {
    ignore(
      @text.parse_json_strict(
        "{\"d\":10.50,\"d\":10.50}",
        preserve_number_repr=true,
      ),
    )
    false
  } catch {
    @text.JsonTextError::NotJson(_) => true
    @text.JsonTextError::TooDeep => false
  }
  assert_true(dup_rejected)

  // Unpaired UTF-16 surrogate outside strings still rejected cleanly
  let buf = StringBuilder()
  buf.write_string("{\"d\":10.50}")
  buf.write_char(Int32::unsafe_to_char(0xDC00))
  let surr_rejected = try {
    ignore(@text.parse_json_strict(buf.to_string(), preserve_number_repr=true))
    false
  } catch {
    @text.JsonTextError::NotJson(_) => true
    @text.JsonTextError::TooDeep => false
  }
  assert_true(surr_rejected)

  // Nesting depth limit still enforced with `preserve_number_repr=true`
  let too_deep = "[".repeat(5) + "10.50" + "]".repeat(5)
  let deep_rejected = try {
    ignore(
      @text.parse_json_strict(too_deep, limit=4, preserve_number_repr=true),
    )
    false
  } catch {
    @text.JsonTextError::TooDeep => true
    @text.JsonTextError::NotJson(_) => false
  }
  assert_true(deep_rejected)
}
