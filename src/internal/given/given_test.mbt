///|
fn item(name : String, ty : @plan.TypePlan) -> @plan.ItemPlan {
  {
    name,
    ty,
    whose: None,
    seen: false,
    missing: None,
    repeats: false,
    only_noted: false,
    holder: None,
    owners: [],
  }
}

///|
/// What comes of this text of JSON under these items: the values, or where it will not do, and why.
fn told(
  items : Array[@plan.ItemPlan],
  text : String,
) -> Result[@plan.Cells, (String, String, Int32?)] raise {
  let json = @text.parse_json(text)
  Ok(@given.read(items, json)) catch {
    @given.Unfit::Unfit(field~, rule~, limit~) => Err((field, rule, limit))
  }
}

///|
/// The same of one value of this type.
fn of(
  ty : @plan.TypePlan,
  text : String,
) -> Result[@plan.Value, (String, Int32?)] raise {
  match told([item("x", ty)], "{\"x\":\{text}}") {
    Ok(cells) => Ok(cells["x"])
    Err((_, rule, limit)) => Err((rule, limit))
  }
}

///|
test "numbers are taken digit by digit, and none is cut off or rounded" {
  assert_eq(of(Int, "9007199254740993"), Ok(Int(9007199254740993L)))
  assert_eq(of(Int, "-9223372036854775808"), Ok(Int(-9223372036854775808L)))
  assert_eq(of(Int, "1.0"), Ok(Int(1L)))
  assert_eq(of(Int, "12e2"), Ok(Int(1200L)))
  for text in ["1.5", "9223372036854775808", "1e30", "\"1\"", "true"] {
    assert_eq(of(Int, text), Err(("integer", None)))
  }
  assert_eq(of(Time, "1700000000000"), Ok(Int(1700000000000L)))
  assert_eq(of(Span, "-5"), Ok(Int(-5L)))
  let money : @plan.TypePlan = Decimal(18, 2)
  assert_eq(of(money, "\"12.50\""), Ok(Int(1250L)))
  assert_eq(of(money, "12.5"), Ok(Int(1250L)))
  assert_eq(of(money, "\"-0.05\""), Ok(Int(-5L)))
  assert_eq(of(money, "\"1.500\""), Ok(Int(150L)))
  assert_eq(of(money, "\"9007199254740993.01\""), Ok(Int(900719925474099301L)))
  assert_eq(of(money, "9007199254740993.01"), Ok(Int(900719925474099301L)))
  assert_eq(of(money, "\"1.505\""), Err(("digits_after", Some(2))))
  assert_eq(of(money, "1e30"), Err(("digits", Some(18))))
  assert_eq(of(Decimal(3, 2), "\"10.00\""), Err(("digits", Some(3))))
  assert_eq(of(money, "\"a lot\""), Err(("decimal", None)))
  assert_eq(of(money, "true"), Err(("decimal", None)))
}

///|
test "an integer of JSON made in code that may have been another is not taken" {
  let of = (n : Double) => {
    let _ = @given.read([item("x", Int)], { "x": Json::number(n) }) catch {
      @given.Unfit::Unfit(rule~, ..) => return rule
    }
    ""
  }
  assert_eq(of(9007199254740991.0), "")
  assert_eq(of(9007199254740992.0), "exact")
  assert_eq(of(@double.not_a_number), "integer")
}

///|
test "text is as long as was declared, and one a database takes" {
  let name : @plan.TypePlan = Text(1, 3)
  assert_eq(of(name, "\"a😀b\""), Ok(Text("a😀b")))
  assert_eq(of(name, "\"abcd\""), Err(("at_most", Some(3))))
  assert_eq(of(name, "\"\""), Err(("at_least", Some(1))))
  assert_eq(of(name, "\" \""), Err(("not_blank", None)))
  assert_eq(of(name, "\"\\u0000\""), Err(("characters", None)))
  assert_eq(of(name, "1"), Err(("text", None)))
  assert_eq(of(Text(0, 3), "\"\""), Ok(Text("")))
  assert_eq(of(Id("User"), "\"u1\""), Ok(Text("u1")))
  assert_eq(of(Points("User", "why"), "7"), Err(("id", None)))
  assert_eq(of(OneOf(["Up", "Down"]), "\"Up\""), Ok(Text("Up")))
  assert_eq(of(OneOf(["Up", "Down"]), "\"up\""), Err(("one_of", None)))
  assert_eq(of(Bool, "false"), Ok(Bool(false)))
  assert_eq(of(Bool, "0"), Err(("bool", None)))
}

///|
test "JSON, vectors and large objects" {
  assert_eq(
    of(Json, "{\"n\":9007199254740993}"),
    Ok(Text("{\"n\":9007199254740993}")),
  )
  assert_eq(of(Json, "null"), Ok(Text("null")))
  assert_eq(of(Opt(Json), "null"), Ok(Null))
  let deep = "[".repeat(300) + "]".repeat(300)
  assert_eq(of(Json, deep), Err(("levels", Some(@text.MAX_JSON_DEPTH))))
  assert_eq(of(Vector(2), "[1, 0.5]"), Ok(Floats([1.0, 0.5])))
  assert_eq(of(Vector(2), "[1]"), Err(("length", Some(2))))
  assert_eq(of(Vector(2), "[0, 0]"), Err(("not_all_zero", None)))
  assert_eq(of(Vector(2), "[1, \"2\"]"), Err(("number", None)))
  assert_eq(
    of(Blob, "{\"key\":\"k\",\"size\":3,\"media\":\"image/png\"}"),
    Ok(Many([Text("k"), Int(3L), Text("image/png")])),
  )
  assert_eq(of(Blob, "\"k\""), Err(("blob", None)))
}

///|
test "left out and null are one, but for what a column is to become" {
  let items = [
    item("note", Personal(Opt(Text(0, 9)), on_record=false)),
    item("name", Edit(Opt(Text(0, 9)))),
    item("size", Edit(Int)),
  ]
  let empty : @plan.Value = One(Map([]))
  assert_eq(
    told(items, "{}"),
    Ok({ "note": Null, "name": empty, "size": empty }),
  )
  assert_eq(
    told(items, "{\"note\":null,\"name\":null,\"size\":3}"),
    Ok({
      "note": Null,
      "name": One({ "to": Null }),
      "size": One({ "to": Int(3L) }),
    }),
  )
  assert_eq(told(items, "{\"size\":null}"), Err(("size", "required", None)))
  assert_eq(@given.filled(items, { "size": One({ "to": Int(3L) }) }), {
    "size": One({ "to": Int(3L) }),
    "note": Null,
    "name": empty,
  })
}

///|
test "it says where, and never what was given" {
  let line : @plan.TypePlan = Record({
    who: {
      kind: Anyone,
      name: "anyone",
      of: None,
      live: [],
      never_stops: None,
      layer: None,
      only: [],
      waiver: None,
    },
    items: [item("count", Int), item("note", Opt(Secret(Text(0, 3))))],
    checks: [],
    unfit: [],
  })
  let items = [item("lines", List(line))]
  assert_eq(
    told(items, "{\"lines\":[{\"count\":1},{\"count\":2,\"note\":\"x\"}]}"),
    Ok({
      "lines": Many([
        One({ "count": Int(1L), "note": Null }),
        One({ "count": Int(2L), "note": Text("x") }),
      ]),
    }),
  )
  assert_eq(
    told(
      items, "{\"lines\":[{\"count\":1},{\"count\":2,\"note\":\"13800000000\"}]}",
    ),
    Err(("lines[1].note", "at_most", Some(3))),
  )
  assert_eq(
    told(items, "{\"lines\":[{}]}"),
    Err(("lines[0].count", "required", None)),
  )
  assert_eq(
    told(items, "{\"lines\":[{\"count\":1,\"cuont\":1}]}"),
    Err(("lines[0].cuont", "unknown", None)),
  )
  assert_eq(told(items, "{\"lines\":{}}"), Err(("lines", "list", None)))
  assert_eq(told(items, "{\"lines\":[3]}"), Err(("lines[0]", "record", None)))
  assert_eq(told(items, "[]"), Err(("", "record", None)))
}

///|
/// No text of JSON can say it, but JSON made in code can.
test "half a pair of surrogates is not taken" {
  let out = StringBuilder()
  out.write_char((0xD83D).unsafe_to_char())
  let half = out.to_string()
  for ty in [@plan.TypePlan::Text(0, 9), Id("User"), Json] {
    let rule = try
      @given.read([item("x", ty)], { "x": Json::string(half) })
    catch {
      @given.Unfit::Unfit(rule~, ..) => rule
    } noraise {
      _ => ""
    }
    assert_eq(rule, "characters")
  }
}

///|
test "a day and a time zone are taken as they are written" {
  assert_eq(of(Date, "\"1970-01-02\""), Ok(Int(1L)))
  assert_eq(of(Date, "\"2028-02-29\""), Ok(Int(21243L)))
  for
    text in [
      "\"2026-02-29\"", "\"2026-3-8\"", "\"2026/03/08\"", "\"2026-03-08T00:00\"",
      "\"+026-03-08\"", "\"\"", "20520", "true",
    ] {
    assert_eq(of(Date, text), Err(("date", None)))
  }
  assert_eq(of(Zone, "\"Asia/Tokyo\""), Ok(Text("Asia/Tokyo")))
  for text in ["\"asia/tokyo\"", "\"Nowhere/At_All\"", "\"\"", "9"] {
    assert_eq(of(Zone, text), Err(("zone", None)))
  }
  assert_eq(of(Opt(Zone), "null"), Ok(Null))
}
