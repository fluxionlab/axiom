///|
/// Two parts of manifests are the same where they stand for the same value: numbers by their exact
/// amount, objects in whatever order their keys are, and the rest letter by letter.
test "parts of manifests are the same where they stand for the same value" {
  let read = (text : String) => @text.parse_json(text)
  let one_each : Array[Array[String]] = [
    ["1", "1.0", "1e0", "10e-1", "1.000"],
    ["0", "0.0", "-0", "0e5", "-0.00"],
    ["1.5", "1.50", "15e-1"],
    ["9007199254740992", "9007199254740992.0", "9.007199254740992e15"],
    ["9007199254740993", "9007199254740993.0", "9007199254740993e0"],
    ["9007199254740992.01"],
    ["9007199254740992.02"],
    ["0.1"],
    ["0.10000000000000000001"],
    ["1e400", "10e399"],
    ["1e401"],
    ["-1e400"],
    ["1e-400"],
    ["1e-401"],
    ["\"1\""],
    ["\"1.0\""],
    ["\"a\""],
    ["\"A\""],
    ["null"],
    ["false"],
    ["[]"],
    ["{}"],
    ["[1,2]", "[1.0,2e0]"],
    ["[2,1]"],
    [
      "{\"a\":1,\"b\":{\"c\":9007199254740993,\"d\":[]}}", "{\"b\":{\"d\":[],\"c\":9007199254740993.0},\"a\":1.0}",
    ],
    ["{\"a\":1,\"b\":{\"c\":9007199254740992,\"d\":[]}}"],
    ["{\"a\":1}"],
    ["{\"a\":1,\"b\":null}"],
  ]
  let wrong : Array[String] = []
  for i, some in one_each {
    for j, others in one_each {
      for a in some {
        for b in others {
          if is_same_json(Some(read(a)), Some(read(b))) != (i == j) {
            wrong.push("\{a} and \{b}")
          }
        }
      }
    }
  }
  assert_eq(wrong, [])
}
