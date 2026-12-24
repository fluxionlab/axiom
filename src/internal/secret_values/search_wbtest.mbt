///|
/// Where `secret` ends in `text`, if it starts at `start`.
fn sw_end(
  secret : String,
  stands : Stands,
  text : String,
  start : Int32,
) -> Int32? {
  let mut at = start
  for unit in secret.code_units() {
    if stands is AsList {
      while at < text.length() && text.code_unit_at(at) is (' ' | '\n') {
        at += 1
      }
    }
    if at == text.length() || text.code_unit_at(at) != unit {
      return None
    }
    at += 1
  }
  Some(at)
}

///|
/// `text` without `secrets`, each looked for from every place on.
fn sw_plainly(secrets : Map[String, Stands], text : String) -> String {
  let found = []
  for secret, stands in secrets {
    for start in 0..<text.length() {
      if text.code_unit_at(start) == secret.code_unit_at(0) &&
        sw_end(secret, stands, text, start) is Some(end) &&
        stands.holds(text, start, end) {
        found.push((start, end))
      }
    }
  }
  without(text, found)
}

///|
test "all texts are found in one pass where each is found alone" {
  let mut seed = 20261225L
  let below = (n : Int32) => {
    seed = (seed * 1103515245L + 12345L) % 2147483648L
    (seed / 65536L % n.to_int64()).to_int()
  }
  // Few letters, so that the texts begin, end and hold one another.
  let text = (letters : String, length : Int32) => {
    let out = StringBuilder()
    for _ in 0..<length {
      let at = below(letters.length())
      out.write_string(letters.unsafe_substring(start=at, end=at + 1))
    }
    out.to_string()
  }
  let mut taken_out = 0
  for round in 0..<4000 {
    let letters = ["ab", "a1 ", "01.", "ab,\n ", "a_1-"][round % 5]
    let secrets : Map[String, Stands] = Map([])
    for _ in 0..<=below(8) {
      let secret = text(letters, 1 + below(6))
      let stands = [Anywhere, AsNumber, AsWord, AsList][below(4)]
      // A list has no white space of its own.
      if !(stands is AsList && (secret.contains(" ") || secret.contains("\n"))) {
        secrets[secret] = stands
      }
    }
    let steps : Steps = { taken: 0L, }
    let forms : Forms = {
      texts: secrets,
      numbers: Numbers::new(steps),
      search: None,
      steps,
    }
    let known : SecretValues = { given: [Listed("")], forms: Some(forms), }
    let error = text(letters, below(40))
    let plainly = sw_plainly(secrets, error)
    if known.redact(error) != plainly {
      fail(
        "\{secrets.keys().collect().join("|")} in \{error}: \{known.redact(error)}, not \{plainly}",
      )
    }
    if plainly != error {
      taken_out += 1
    }
  }
  assert_true(taken_out > 1000)
}
