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
