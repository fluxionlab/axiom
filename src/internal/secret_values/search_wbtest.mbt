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
      let from = at
      while at < text.length() && text.code_unit_at(at) is (' ' | '\n') {
        at += 1
      }
      // White space is between items, and not in one.
      if at > from &&
        is_of_word(unit.to_int()) &&
        is_of_word(text.code_unit_at(from - 1).to_int()) {
        return None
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
  for round in 0..<8000 {
    // The texts are longer than some pieces, and some secrets are longer than half of one.
    let half = if round < 4000 { HALF_PIECE } else { 1 + below(9) }
    let letters = ["ab", "a1 ", "01.", "ab,\n ", "a_1-"][round % 5]
    let secrets : Map[String, Stands] = Map([])
    for _ in 0..<=below(8) {
      let secret = text(letters, 1 + below(6))
      let stands = [Anywhere, AsNumber, AsWord, AsList][below(4)]
      // A list has no white space of its own, and words at its ends.
      let ends = is_of_word(secret.code_unit_at(0).to_int()) &&
        is_of_word(secret.code_unit_at(secret.length() - 1).to_int())
      if !(stands is AsList) ||
        (ends && !secret.contains(" ") && !secret.contains("\n")) {
        secrets[secret] = stands
      }
    }
    let steps : Steps = { taken: 0.0, nodes: 0.0, }
    let forms : Forms = {
      texts: secrets,
      numbers: Numbers::new(steps),
      lists: secrets.values().any(stands => stands is AsList),
      half_piece: half,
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

///|
test "a number is found near one of many as it is near each, also next to none" {
  let mut seed = 20261225L
  let below = (n : Int32) => {
    seed = (seed * 1103515245L + 12345L) % 2147483648L
    (seed / 65536L % n.to_int64()).to_int()
  }
  // So few that they are often the same but for their last digits. None is whole: of a whole number
  // every digit has to be the same.
  let number = () => {
    let value = ["0.12345", "1250.75", "77777.5", "0.30000000000000004"][below(
        4,
      )]
    value +
    ["", "0000000000001", "00000000000000001", "9999999999999"][below(4)] +
    ["", "e-3", "e-7"][below(3)]
  }
  let mut taken_out = 0
  for _ in 0..<4000 {
    let steps : Steps = { taken: 0.0, nodes: 0.0, }
    let numbers = Numbers::new(steps)
    let secrets = []
    for _ in 0..<=below(6) {
      match below(5) {
        0 => numbers.note_double(0.0 / 0.0)
        1 => numbers.note_double(1.0 / 0.0)
        2 => numbers.note("9".repeat(400))
        _ =>
          if double_of(number()) is Some(value) {
            numbers.note_double(value)
            secrets.push(value)
          }
      }
    }
    numbers.sort()
    for _ in 0..<5 {
      let written = number()
      guard double_of(written) is Some(value) else {
        fail("\{written} is a number")
      }
      let near = secrets.any(secret => {
        (value - secret).abs() <= secret * AS_ONE_IN_FIFTEEN_DIGITS
      })
      if (numbers.get(written) is Some(_)) != near {
        fail(
          "\{written} is near one of \{secrets.map(secret => secret.to_string()).join(", ")}: \{near}",
        )
      }
      if near {
        taken_out += 1
      }
    }
  }
  assert_true(taken_out > 1000)
}
