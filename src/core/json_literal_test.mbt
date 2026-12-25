///|
/// An array in an object in an array, and the two inner containers.
fn jlt_nested() -> (Json, Map[String, Json], Array[Json]) {
  let tags = [Json::string("a")]
  let fields : Map[String, Json] = Map([("tags", Json::array(tags))])
  (Json::array([Json::object(fields), Json::null()]), fields, tags)
}

///|
test "a JSON literal does not follow the JSON it was made from" {
  let (given, fields, tags) = jlt_nested()
  let literal = @core.JsonLiteral::new(given)
  tags.push(Json::string("b"))
  fields["more"] = Json::null()
  if given is Array(items) {
    items.clear()
  }
  assert_eq(literal.to_json(), jlt_nested().0)
}

///|
test "a JSON literal does not follow the JSON it gave out" {
  let literal = @core.JsonLiteral::new(jlt_nested().0)
  guard! literal.to_json() is Array([Object(fields), ..] as items)
  guard! fields["tags"] is Array(tags)
  tags.push(Json::string("b"))
  fields["more"] = Json::null()
  items.clear()
  assert_eq(literal.to_json(), jlt_nested().0)
}

///|
test "a JSON literal is compared and shown as the JSON it stands for" {
  let (json, _, _) = jlt_nested()
  let literal = @core.JsonLiteral::new(json)
  assert_true(literal == @core.JsonLiteral::new(jlt_nested().0))
  assert_false(literal == @core.JsonLiteral::new(Json::null()))
  assert_eq(
    Debug::to_repr(literal).to_string(),
    Debug::to_repr(json).to_string(),
  )
  assert_true(@core.JsonLiteral::new(Json::null()).is_null())
  assert_false(literal.is_null())
}

///|
test "a JSON literal says what it is and what it equals without giving anything out" {
  let scalars : Array[Json] = [
    Json::null(),
    Json::boolean(true),
    Json::number(1.0),
    Json::string("a"),
  ]
  let containers : Array[Json] = [
    Json::array([]),
    Json::object(Map([])),
    jlt_nested().0,
  ]
  let all = [..scalars, ..containers]
  for i, json in all {
    let literal = @core.JsonLiteral::new(json)
    assert_eq(literal.is_scalar(), i < scalars.length())
    for j, other in all {
      assert_eq(literal.equals_json(other), i == j)
    }
  }
  // What it was compared with is not kept.
  let literal = @core.JsonLiteral::new(jlt_nested().0)
  let (compared, fields, _) = jlt_nested()
  assert_true(literal.equals_json(compared))
  fields.clear()
  assert_false(literal.equals_json(compared))
  assert_eq(literal.to_json(), jlt_nested().0)
}

///|
/// Two literals are the same where they stand for the same value, whatever a float makes of it.
test "a JSON literal is compared by the exact amount of its numbers" {
  let of = (text : String) => {
    let number = Json::number(9007199254740992.0, repr=text)
    let object = Json::object({ "a": [number], "b": null })
    let turned = Json::object({ "b": null, "a": [number] })
    (
      @core.JsonLiteral::new(number),
      @core.JsonLiteral::new(object),
      turned,
      @core.BoolExp::atom("n", @core.MatchOp::in_([1, number])),
      @core.DefaultValueSpec::literal(number),
    )
  }
  let one = of("9007199254740993")
  for
    other in [
      ("9007199254740993", true),
      ("9007199254740993.0", true),
      ("9007199254740992", false),
      ("9007199254740993.5", false),
    ] {
    let (text, is_same) = other
    let it = of(text)
    assert_eq(
      [
        one.0 == it.0,
        one.1 == it.1,
        one.1.equals_json(it.2),
        one.3 == it.3,
        one.4 == it.4,
      ],
      [is_same, is_same, is_same, is_same, is_same],
      msg=text,
    )
  }
}

///|
/// One custom type may be declared by several modules, if they all say the same of it.
test "a custom type declared twice has the same numbers in its arguments" {
  let compiles = (texts : Array[String]) => {
    let modules = []
    for i, text in texts {
      modules.push(
        @core.SchemaModule::new("m\{i}", custom_property_types=[
          @core.CustomPropertyTypeDesc::new(
            "Range",
            sqlite_type="TEXT",
            postgres_type="TEXT",
            args=Some(
              Json::object({
                "max": Json::number(9007199254740992.0, repr=text),
              }),
            ),
          ),
        ]),
      )
    }
    try {
      let _ = @core.Schema::compile(modules)
      true
    } catch {
      ConflictingDeclaration(kind="CustomPropertyType", name="Range", ..) =>
        false
      error => raise error
    }
  }
  assert_true(compiles(["9007199254740993", "9007199254740993.0"]))
  assert_false(compiles(["9007199254740992", "9007199254740993"]))
}
