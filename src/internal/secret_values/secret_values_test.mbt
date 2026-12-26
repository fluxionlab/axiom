///|
fn sv_of(values : Array[@driver.SqlValue]) -> @secret_values.SecretValues {
  let secrets = @secret_values.SecretValues::new()
  for value in values {
    secrets.add(value)
  }
  secrets
}

///|
test "a number is taken out where it stands as one" {
  let secrets = sv_of([
    Int(918273645),
    Int(-5),
    Decimal(@core.DecimalValue::from_string("1250.75")),
    Float(0.125),
  ])
  let told = text => secrets.redact(text)
  assert_eq(
    told("pin=918273645 Int(918273645) p918273645"),
    "pin=[REDACTED] Int([REDACTED]) p[REDACTED]",
  )
  assert_eq(told("9182736450"), "9182736450")
  // The sign is told, the number is not.
  assert_eq(
    told("n=-5, 25P02, HTTP_500, 15"),
    "n=-[REDACTED], 25P02, HTTP_500, 15",
  )
  assert_eq(told("USD1250.75 of 0.125"), "USD[REDACTED] of [REDACTED]")
}

///|
test "of two secrets that are nearly the same the one that stands in more places counts" {
  // The first of them has so few digits that it is only taken out as a word.
  let few = @driver.SqlValue::Float(0.3)
  let many = @driver.SqlValue::Float(0.30000000000000004)
  for secrets in [[few, many], [many, few], [many]] {
    let secrets = sv_of(secrets)
    for written in ["0.29999999999999999", "0.30000000000000004", "0.3000"] {
      assert_eq(secrets.redact("x\{written} "), "x[REDACTED] ")
    }
    assert_eq(secrets.redact("x0.3 0.3"), "x0.3 [REDACTED]")
    assert_true(secrets.is_number(0.3, None))
  }
  assert_true(!sv_of([few]).is_number(0.3, None))
  assert_eq(sv_of([few]).redact("x0.3000 0.3000"), "x0.3000 [REDACTED]")
}

///|
test "each text and each number inside a JSON value is taken out by itself" {
  let secrets = sv_of([
    Text(
      "{\"key\":\"INNER-1\",\"at\":{\"n\":[987654]},\"on\":true,\"q\":\"a\\\"b-c\"}",
    ),
  ])
  assert_eq(
    secrets.redact(
      "INNER-1 987654 true key {\"key\": \"INNER-1\"} a\"b-c a\\\"b-c",
    ),
    "[REDACTED] [REDACTED] true key {\"key\": \"[REDACTED]\"} [REDACTED] [REDACTED]",
  )
  // A decimal is a text in JSON, and is told without the zeros at its end, too.
  assert_eq(sv_of([Text("[\"7812.50\"]")]).redact("7812.5"), "[REDACTED]")
  // What is short is taken out as a word, and not out of other words.
  assert_eq(sv_of([Text("[\"ok\"]")]).redact("ok, token"), "[REDACTED], token")
}

///|
test "bytes are taken out in the forms they are written in" {
  let secrets = sv_of([Bytes(b"KEY-\x01")])
  assert_eq(
    secrets.redact("\\x4b45592d01 4B45592D01"),
    "\\x[REDACTED] [REDACTED]",
  )
  assert_eq(secrets.redact("KEY-\u{01}"), "[REDACTED]")
  assert_eq(secrets.redact(b"KEY-\x01".to_string()), "[REDACTED]")
  assert_eq(
    secrets.redact("<Bytes: [0x4b, 0x45, 0x59, 0x2d, 0x01]>"),
    "<Bytes: [[REDACTED]]>",
  )
  assert_eq(
    secrets.redact("[\n  0x4b,\n  0x45,\n  0x59,\n  0x2d,\n  0x01,\n]"),
    "[\n  [REDACTED],\n]",
  )
  assert_eq(secrets.redact("0x4b, 0x45, 0x59, 0x2d"), "0x4b, 0x45, 0x59, 0x2d")
  // Not every value is a text.
  assert_eq(sv_of([Bytes(b"\xff\xfe\xfd")]).redact("fffefd"), "[REDACTED]")
}

///|
test "what is added later is taken out, too, and a copy stays as it was" {
  let secrets = @secret_values.SecretValues::listed(["one"])
  assert_eq(secrets.redact("one two"), "[REDACTED] two")
  let copy = secrets.copy()
  secrets.add(Text("two"))
  assert_eq(secrets.redact("one two"), "[REDACTED] [REDACTED]")
  assert_eq(copy.redact("one two"), "[REDACTED] two")
  copy.append(secrets)
  secrets.clear()
  assert_eq(copy.redact("one two"), "[REDACTED] [REDACTED]")
  assert_true(secrets.is_empty())
}

///|
test "true, false and nothing are no secrets to look for" {
  assert_true(sv_of([Null, Bool(true), Bool(false)]).is_empty())
}

///|
test "JSON is without the fields of the names and without the secrets" {
  let secrets = sv_of([Text("TOK-1"), Int(918273645), Int(5)])
  let names = Map([("pin", true)])
  let told = (fields : Map[String, Json]) => {
    Json::object(secrets.redact_fields(fields, names)).stringify()
  }
  assert_eq(
    told({ "pin": 1, "a": [{ "pin": { "x": 1 }, "n": 918273645 }, "is TOK-1"] }),
    "{\"a\":[{\"n\":\"[REDACTED]\"},\"is [REDACTED]\"]}",
  )
  // Two names that are the same without the secrets stay two fields.
  assert_eq(
    told({ "TOK-1": 1, "[REDACTED]": 2, "x": 3 }),
    "{\"[REDACTED] 2\":1,\"[REDACTED]\":2,\"x\":3}",
  )
  let text = (text : String) => {
    match secrets.redact_fields({ "text": Json::string(text) }, names)["text"] {
      String(told) => told
      _ => "no text"
    }
  }
  assert_eq(text(" { \"n\" : 7.0 }"), " { \"n\" : 7.0 }")
  assert_eq(text("{\"pin\":0,\"n\":5}"), "{\"n\":[REDACTED]}")
  assert_eq(text("{\"pin\":TOK-1"), "{\"pin\":[REDACTED]")
}

///|
test "JSON without some fields is otherwise as it was" {
  let names = Map([("pin", true)])
  let same = " { \"n\" : 5.0 , \"[REDACTED]\":5 }"
  let without = @secret_values.fields_without(
    {
      "pin": 1,
      "same": Json::string(same),
      "less": "{\"pin\":0,\"n\" : 5}",
      "open": "{\"pin\":",
      "n": [{ "pin": 1, "n": 5 }],
    },
    names,
  )
  assert_eq(
    without,
    Map([
      ("same", Json::string(same)),
      ("less", "{\"n\":5}"),
      ("open", "{\"pin\":"),
      ("n", [{ "n": 5 }]),
    ]),
  )
  assert_eq(@secret_values.json_without("[{\"pin\":0}]", names), "[{}]")
}

///|
test "JSON is looked through however deep it is, and a text as far as it is read" {
  let names = Map([("pin", true)])
  let nested = (depth : Int32, inner : Json) => {
    let mut value = inner
    for _ in 0..<depth {
      value = [value]
    }
    value
  }
  let mut clean = @secret_values.json_without(
    nested(200000, { "pin": 1, "n": 1 }),
    names,
  )
  while clean is Array([inner]) {
    clean = inner
  }
  assert_eq(clean, { "n": 1 })
  let text = (depth : Int32) => {
    let inner = "{\"pin\":1}"
    Json::string("[".repeat(depth) + inner + "]".repeat(depth))
  }
  assert_eq(
    @secret_values.json_without(text(500), names),
    Json::string("[".repeat(500) + "{}" + "]".repeat(500)),
  )
  assert_eq(
    @secret_values.json_without(text(600), names),
    Json::string(@text.UNSEARCHED_JSON),
  )
}

///|
test "a number is a secret however it is written" {
  let whole = (secret : @driver.SqlValue, text : String) => {
    let told = sv_of([secret]).redact("is \{text}, Float(\{text})")
    if told == "is [REDACTED], Float([REDACTED])" {
      None
    } else {
      Some(told)
    }
  }
  let decimal = text => {
    @driver.SqlValue::Decimal(@core.DecimalValue::from_string(text))
  }
  let cases : Array[(@driver.SqlValue, Array[String])] = [
    (
      Float(1.0e20),
      [
        "1e+20", "1e20", "1E+20", "1E20", "1.0e+20", "1.0e20", "1e+020", "100000000000000000000",
        "100000000000000000000.0", "10e19",
      ],
    ),
    (
      Float(1.0e-7),
      ["1e-07", "1e-7", "1E-07", "1.0e-07", "0.0000001", ".0000001", "1.00e-7"],
    ),
    (Float(12345.0), ["12345", "12345.0", "1.2345e4", "1.2345e+04", "012345"]),
    // A database may write fewer digits than tell the number from the ones next to it.
    (
      Float(0.1 + 0.2),
      [
        "0.30000000000000004", "0.3", "3.0000000000000004e-01", "0.300000000000000",
      ],
    ),
    (
      Float(1152921504606846976.0),
      [
        "1152921504606846976", "1152921504606847000", "1.152921504606847e+18", "1.15292150460685e+18",
      ],
    ),
    (Float(5.0e-324), ["5e-324", "4.94065645841247e-324"]),
    (Int(918273645), ["918273645.0", "9.18273645e8", "9.18273645E+08"]),
    (
      Int(1234567890123456789L),
      ["1234567890123456789", "1.2345678901234568e+18"],
    ),
    (decimal("1250.750"), ["1250.75", "1250.7500", "1.25075e3", "1.25075E+03"]),
    (decimal("100000000000000000000"), ["1e+20", "1e20"]),
    (
      Text("{\"n\":1e20,\"m\":[2.5e-9]}"),
      ["1e+20", "100000000000000000000", "2.5E-09", "0.0000000025"],
    ),
  ]
  let left = []
  for one in cases {
    for text in one.1 {
      if whole(one.0, text) is Some(told) {
        left.push("\{text}: \{told}")
      }
    }
  }
  assert_eq(left.join("\n"), "")
}

///|
test "a number that is not the secret stays, also next to it" {
  let secrets = sv_of([
    Float(1.0e20),
    Float(100000.0),
    Float(0.25),
    Int(1234567890123456789L),
    Int(5),
  ])
  for
    text in [
      "1e+21", "1e+2", "1.1e+20", "1e+200", "11e+20", "1e-20", "0.2500001", "1234567890123456788",
      "a1e5b", "1e5b", "HTTP_500", "50", "5e1", "1e999999999999999999",
    ] {
    assert_eq(secrets.redact(text), text)
  }
}

///|
test "a number in JSON is a secret however it is written" {
  let secrets = sv_of([
    Float(1.0e20),
    Float(1.0e-7),
    Decimal(@core.DecimalValue::from_string("300000000000000000000000")),
  ])
  let told = secrets.redact_fields(
    {
      "a": Json::number(1.0e20),
      "b": Json::number(1.0e20, repr="100000000000000000000"),
      "c": Json::number(1.0e-7, repr="1E-07"),
      "d": Json::number(3.0e23),
      "e": Json::number(1.0e21),
    },
    Map([]),
  )
  assert_eq(
    told,
    Map([
      ("a", "[REDACTED]"),
      ("b", "[REDACTED]"),
      ("c", "[REDACTED]"),
      ("d", "[REDACTED]"),
      ("e", Json::number(1.0e21)),
    ]),
  )
}

///|
/// By how much more there is to do for texts that are ten times as long, whatever is in them: js does
/// nothing else in the meantime.
test "to take secrets out takes as long as the texts are, and not the square of it" {
  let list = (count : Int32, item : (Int32) -> String) => {
    "[" + Array::makei(count, item).join(",") + "]"
  }
  let nearly = (length : Int32) => {
    "a".repeat(length - 1) + "b" + "a".repeat(length)
  }
  let digits = (i : Int32) => (100000 + i).to_string()
  // So many texts, each one longer by a letter, are `n` letters together.
  let texts_of = (n : Int32) => (2 * n).to_double().sqrt().to_int()
  let shapes : Array[(String, (Int32) -> (Array[@driver.SqlValue], String))] = [
    ("one letter", n => ([Text("a".repeat(n))], nearly(n))),
    (
      "one letter, bytes",
      n => {
        let zeros = Bytes::make(n / 5, 0)
        let told = "0x00, ".repeat(n / 5 - 1) +
          "0x01, " +
          "0x00, ".repeat(n / 5)
        ([Bytes(zeros)], told)
      },
    ),
    (
      "each in the next",
      n => (Array::makei(texts_of(n), i => Text("a".repeat(i + 4))), nearly(n)),
    ),
    (
      "numbers each in the next",
      n => {
        let numbers = Array::makei(n / 100, i => "1".repeat(i % 300 + 4))
        (
          [Text(list(n / 100, i => numbers[i]))],
          "1".repeat(n) + " " + "1 ".repeat(n),
        )
      },
    ),
    (
      "many texts",
      n => {
        let texts = list(n / 10, i => "\"v\{digits(i)}\"")
        ([Text(texts)], "of " + texts)
      },
    ),
    (
      "many numbers",
      n => {
        (
          [Text(list(n / 10, i => "0.\{digits(i)}7"))],
          list(n / 10, i => "0.\{digits(i)}3"),
        )
      },
    ),
    (
      "numbers each in the next, and none on its own",
      n => {
        let many = if texts_of(n) < 300 { texts_of(n) } else { 300 }
        (
          [Text(list(many, i => "1".repeat(i + 4)))],
          ("1".repeat(many + 4) + ".").repeat(n / many),
        )
      },
    ),
    (
      "bytes each in the next, and none on its own",
      n => {
        let many = texts_of(n / 5)
        (
          Array::makei(many, i => Bytes(Bytes::make(i + 1, 0))),
          ("0x00, ".repeat(many) + "0x00a, ").repeat(n / many / 5),
        )
      },
    ),
    (
      "one long number",
      n => ([Text("[\"" + "9".repeat(n) + "\"]")], "9".repeat(n)),
    ),
  ]
  let told = []
  for shape in shapes {
    let (name, of_length) = shape
    let steps = (length : Int32) => {
      let (values, error) = of_length(length)
      let secrets = sv_of(values)
      ignore(secrets.redact(error))
      secrets.steps()
    }
    let (few, many) = (steps(10000), steps(100000))
    // Steps are taken at all, and those in a sorted list are a few more where it is longer.
    if few < 1000L || many > few * 13L {
      told.push("\{name}: \{few}, then \{many}")
    }
  }
  assert_eq(told.join("\n"), "")
}

///|
test "many names that are secrets are told apart in as many steps" {
  let steps = (count : Int32) => {
    let names = Array::makei(count, i => "v\{100000 + i}")
    let secrets = @secret_values.SecretValues::listed(names)
    let fields : Map[String, Json] = Map([])
    for name in names {
      fields[name] = 1
    }
    let told = secrets.redact_fields(fields, Map([]))
    assert_eq(told.length(), count)
    assert_true(told.contains("[REDACTED] \{count}"))
    secrets.steps()
  }
  let (few, many) = (steps(300), steps(3000))
  assert_true(many <= few * 13L)
}

///|
test "a long text is looked through for more than a short one before it" {
  let long = Array::makei(700, i => (1000 + i).to_string()).join("-")
  let secrets = sv_of([Text(long), Text("hunter22")])
  assert_eq(secrets.redact("no hunter22"), "no [REDACTED]")
  assert_eq(secrets.redact("a \{long} b hunter22"), "a [REDACTED] b [REDACTED]")
  assert_eq(secrets.redact("no hunter22"), "no [REDACTED]")
}

///|
/// To read a decimal takes the square of its length, so that a text of JSON with more than 1024
/// digits is not read as one. As it is it is a secret all the same.
test "digits in JSON that are too many for a decimal are taken out as they are" {
  let told = (length : Int32) => {
    let digits = "7".repeat(length)
    let secrets = sv_of([Text("[\"\{digits}\"]")])
    (
      secrets.redact("read \{digits} twice"),
      secrets.redact("read [\"\{digits}\"] twice"),
      secrets.redact("read \{digits}.0 twice"),
    )
  }
  let (plain, in_json, as_decimal) = told(1024)
  assert_eq(plain, "read [REDACTED] twice")
  assert_eq(in_json, "read [REDACTED] twice")
  assert_eq(as_decimal, "read [REDACTED] twice")
  let (plain, in_json, as_decimal) = told(1025)
  assert_eq(plain, "read [REDACTED] twice")
  assert_eq(in_json, "read [REDACTED] twice")
  assert_eq(as_decimal, "read [REDACTED].0 twice")
}

///|
test "to look for a few short secrets keeps as much as they are long, however long the error is" {
  let secrets = sv_of([Text("PIN-7319"), Text("CODE-4242")])
  for error in ["ab-7319 CODE ".repeat(10), "ab-7319 CODE ".repeat(20000)] {
    assert_eq(
      secrets.redact(error + "PIN-7319 CODE-4242"),
      error + "[REDACTED] [REDACTED]",
    )
    // One for each unit of theirs, and one where all begin.
    assert_eq(secrets.nodes(), 18)
  }
}

///|
/// A handler may have read all rows of a table before it fails: what is kept for each of their
/// secrets would end the process.
test "what is kept to look through an error grows with the error, and not with the secrets" {
  let nodes = (rows : Int32, error : (Array[Bytes]) -> String) => {
    let read = Array::makei(rows, i => {
      Bytes::makei(256, at => ((i + 1) * (at + 7) * 2654435 / 1024).to_byte())
    })
    let secrets = sv_of(read.map(row => Bytes(row)))
    let error = error(read)
    ignore(secrets.redact(error))
    (secrets.nodes(), error.length())
  }
  let plain = "the other side did not answer; ".repeat(30)
  let (few, _) = nodes(10, _ => plain)
  let (many, _) = nodes(2000, _ => plain)
  assert_eq(many, few)
  // Fewer than two for each unit.
  let errors : Array[(Array[Bytes]) -> String] = [
    _ => plain,
    _ => "a" + "b".repeat(5000),
    _ => "ab".repeat(2000) + "c" + "ab".repeat(2000),
    read => {
      read[3].to_string() +
      read[5].iter().map(byte => "0x" + byte.to_hex().to_lower()).join(", ")
    },
  ]
  for error in errors {
    let (nodes, length) = nodes(100, error)
    assert_true(nodes <= 2 * length + 2)
  }
}

///|
test "what is not a number, or is too large for one, takes no other number with it" {
  let error = "row 3 of 20000, code 40001, took 12.5 ms or 1.25e+4, at 1.3333333333333332593"
  let clean = "row 3 of 20000, code 40001, took 12.5 ms or 1.25e+4, at [REDACTED]"
  let known : Array[@driver.SqlValue] = [Float(4.0 / 3.0), Float(0.0625125)]
  let odd : Array[@driver.SqlValue] = [
    Float(0.0 / 0.0),
    Float(1.0 / 0.0),
    Float(-1.0 / 0.0),
    Text("[" + "9".repeat(400) + "]"),
  ]
  assert_eq(sv_of(known).redact(error), clean)
  for value in odd {
    assert_eq(sv_of([value]).redact(error), error)
    assert_eq(sv_of([value, known[0], known[1]]).redact(error), clean)
    assert_eq(sv_of([known[0], value, known[1]]).redact(error), clean)
    assert_eq(sv_of([known[0], known[1], value]).redact(error), clean)
  }
}

///|
test "many strings of JSON are looked through as one, each for itself" {
  let steps = (count : Int32) => {
    let texts = Array::makei(count, i => "v\{100000 + i}")
    let secrets = @secret_values.SecretValues::listed(texts)
    let fields : Map[String, Json] = {
      "plain": Json::array(texts.map(text => Json::string(text))),
      "json": Json::string(
        Json::array(texts.map(text => Json::string("of " + text))).stringify(),
      ),
    }
    let told = secrets.redact_fields(fields, Map([]))
    guard told is { "plain": Array(plain), "json": String(json), .. } else {
      fail("the fields are still there")
    }
    assert_true(plain.all(text => text is String("[REDACTED]")))
    assert_eq(
      json,
      "[" + Array::make(count, "\"of [REDACTED]\"").join(",") + "]",
    )
    secrets.steps()
  }
  let (few, many) = (steps(300), steps(3000))
  assert_true(many <= few * 13L)
  // What one ends with and the next begins with is not a secret.
  let secrets = @secret_values.SecretValues::listed(["hunter"])
  assert_eq(
    secrets.redact_fields({ "a": ["hun", "ter"], "hun": "ter hunter" }, Map([])),
    { "a": ["hun", "ter"], "hun": "ter [REDACTED]" },
  )
}
