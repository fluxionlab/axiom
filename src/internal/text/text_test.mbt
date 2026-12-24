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
    let whole = @text.json_without_half_pairs(value)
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
