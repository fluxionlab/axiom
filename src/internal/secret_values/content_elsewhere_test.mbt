///|
let long_words : String = "some words of it, ".repeat(5000)

///|
test "a content kept elsewhere is a secret if what it is found by is, given before or after it" {
  let descriptor = "{\"uri\":\"blob:1\",\"byte_length\":9}"
  for first in [true, false] {
    for
      column in [
        @driver.SqlValue::Text(descriptor),
        Bytes(@utf8.encode(descriptor)),
      ] {
      let known = @secret_values.SecretValues::new()
      if first {
        known.add(column)
      }
      known.add_kept_elsewhere(
        ["blob:1", descriptor],
        @utf8.encode("the paper"),
      )
      known.add_kept_elsewhere(["blob:2"], @utf8.encode("the memo"))
      if !first {
        known.add(column)
      }
      assert_eq(known.redact("the paper, the memo"), "[REDACTED], the memo")
    }
  }
}

///|
test "of a long content kept elsewhere the whole is looked for and not what is in it" {
  let told = (content : String, error : String) => {
    let known = @secret_values.SecretValues::new()
    known.add(Text("blob:1"))
    known.add_kept_elsewhere(["blob:1"], @utf8.encode(content))
    known.redact(error)
  }
  let short = "[\"PIN-7319\"]"
  let long = "[\"PIN-7319\",\"\{long_words}\"]"
  assert_eq(told(short, "it has PIN-7319"), "it has [REDACTED]")
  assert_eq(told(long, "it has PIN-7319"), "it has PIN-7319")
  assert_eq(told(long, "it is " + long), "it is [REDACTED]")
  assert_eq(
    told(long, "it is " + Json::string(long).stringify()),
    "it is \"[REDACTED]\"",
  )
}

///|
test "a long content kept elsewhere that is no text is not looked for" {
  let told = (length : Int32) => {
    let content = Bytes::make(length, b'\xff')
    let known = @secret_values.SecretValues::new()
    known.add(Text("blob:1"))
    known.add_kept_elsewhere(["blob:1"], content)
    known.redact("it is " + "ff".repeat(length))
  }
  assert_eq(told(100), "it is [REDACTED]")
  assert_eq(told(70000).length(), 140006)
}
