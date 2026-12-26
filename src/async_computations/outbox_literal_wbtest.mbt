///|
/// A value of a declaration is compared in place (`sql_value_equals_literal`), the JSON of a record
/// as JSON (`sql_value_equals_json`): the same answer for every kind of value on either side.
test "the condition of an outbox judges a literal as it judges its JSON" {
  let jsons : Array[Json] = [
    Json::null(),
    Json::boolean(true),
    Json::boolean(false),
    Json::number(0.0),
    Json::number(1.0),
    Json::number(1.5),
    Json::string("1"),
    Json::string("a"),
    Json::array([]),
    Json::array([Json::number(1.0)]),
    Json::object(Map([])),
    Json::object(Map([("a", Json::number(1.0))])),
    Json::array([Json::number(9007199254740992.0, repr="9007199254740992")]),
    Json::array([Json::number(9007199254740992.0, repr="9007199254740993")]),
  ]
  let values : Array[@driver.SqlValue?] = [
    None,
    Some(Null),
    Some(Bool(true)),
    Some(Bool(false)),
    Some(Int(0L)),
    Some(Int(1L)),
    Some(Float(1.5)),
    Some(Decimal(@core.DecimalValue::from_string("1.50"))),
    Some(Text("1")),
    Some(Text("a")),
    Some(Text("[]")),
    Some(Bytes(b"a")),
  ]
  let records : Array[Json?] = [None, ..jsons.map(json => Some(json))]
  let mut equal = 0
  for value in values {
    for record in records {
      for json in jsons {
        let literal = @core.JsonLiteral::new(json)
        let answer = sql_value_equals_literal(value, record, literal)
        assert_eq(answer, sql_value_equals_json(value, record, json))
        assert_eq(
          sql_value_compare_literal(value, record, literal),
          sql_value_compare_json(value, record, json),
        )
        if answer && !literal.is_scalar() {
          equal += 1
        }
      }
    }
  }
  // An array or an object equals itself in the JSON of a record, for a value of no kind and of bytes.
  assert_eq(equal, 2 * 6)
}
