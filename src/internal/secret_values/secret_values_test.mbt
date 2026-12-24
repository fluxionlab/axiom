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
  let told = (value : Json) => secrets.redact_json(value, names).stringify()
  assert_eq(
    told({ "pin": 1, "a": [{ "pin": { "x": 1 }, "n": 918273645 }, "is TOK-1"] }),
    "{\"a\":[{\"n\":\"[REDACTED]\"},\"is [REDACTED]\"]}",
  )
  // Two names that are the same without the secrets stay two fields.
  assert_eq(
    told({ "TOK-1": 1, "[REDACTED]": 2, "x": 3 }),
    "{\"[REDACTED] 2\":1,\"[REDACTED]\":2,\"x\":3}",
  )
  // The text of JSON stays JSON. A number of few digits is told in it as it is in JSON.
  let told = text => secrets.redact_json_text(text, names)
  assert_eq(told(" { \"n\" : 5.0 , \"m\":5 }"), " { \"n\" : 5.0 , \"m\":5 }")
  assert_eq(told("{\"pin\":0,\"n\":5}"), "{\"n\":5}")
  assert_eq(
    secrets.redact_text("{\"pin\":0,\"n\":5}", names),
    "{\"n\":[REDACTED]}",
  )
  assert_eq(told("{\"pin\":TOK-1"), "{\"pin\":[REDACTED]")
}

///|
test "JSON is looked through however deep it is" {
  let secrets = sv_of([Text("TOK-1")])
  let names = Map([("pin", true)])
  let depth = 200000
  let nested = inner => "[".repeat(depth) + inner + "]".repeat(depth)
  assert_true(
    secrets.redact_json_text(nested("{\"pin\":1}"), names) == nested("{}"),
  )
}
