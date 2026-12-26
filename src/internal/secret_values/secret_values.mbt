///|
/// Stands in a text for the secrets taken out of it.
pub let placeholder : String = "[REDACTED]"

///|
/// How a text has to stand in another one to be taken for the secret.
priv enum Stands {
  /// Anywhere.
  Anywhere
  /// With no digit next to it: 1234 is not in 91234.
  AsNumber
  /// With no letter, digit or underscore next to it. For what is so short that it is part of
  /// words that have nothing to do with it: a 5 is not in HTTP_500.
  AsWord
  /// As `AsWord`, with any white space between its items, each of which is a word: `Debug` writes the bytes of a value one by one, on
  /// lines of their own where they are many.
  AsList
}

///|
priv enum Given {
  Value(@driver.SqlValue)
  InJson(Json)
  Listed(String)
}

///|
/// Of a longer content that is kept elsewhere only the whole of its text is looked for, and not what
/// is in it if it is JSON, nor its bytes as numbers: that takes seconds for some megabytes.
const LONGEST_CONTENT_IN_EVERY_FORM : Int32 = 65536

///|
/// No column holds a decimal with more digits.
const LONGEST_DECIMAL : Int32 = 1024

///|
/// The values of secret columns and secret payload items that an operation has come across, to be
/// taken out of what it tells. This is the only place that says in which forms a value can be found
/// in a text.
struct SecretValues {
  given : Array[Given]
  /// What is kept elsewhere, by the names it has there. It is a secret if one of them is.
  elsewhere : Map[Array[String], Bytes]
  /// The forms of what is given, made when they are first asked for.
  mut forms : Forms?
}

///|
priv struct Forms {
  texts : Map[String, Stands]
  numbers : Numbers
  /// Whether there is one that is `AsList`.
  mut lists : Bool
  /// The longest text that is made ready for the secrets, and not they for it.
  longest_indexed : Int32
  steps : Steps
}

///|
/// That takes some hundred bytes for each unit, and on js some seconds for some millions of them.
const LONGEST_INDEXED : Int32 = 524288

///|
pub fn SecretValues::new() -> SecretValues {
  { given: [], elsewhere: Map([]), forms: None, }
}

///|
/// Of texts the application says are secret.
pub fn SecretValues::listed(texts : ArrayView[String]) -> SecretValues {
  {
    given: [..texts.map(text => Listed(text))],
    elsewhere: Map([]),
    forms: None,
  }
}

///|
fn SecretValues::give(self : SecretValues, given : Given) -> Unit {
  self.given.push(given)
  self.forms = None
}

///|
pub fn SecretValues::add(self : SecretValues, value : @driver.SqlValue) -> Unit {
  match value {
    Null | Bool(_) => ()
    _ => self.give(Value(value))
  }
}

///|
/// Adds every text and every number in `value`, and not the names of its fields.
pub fn SecretValues::add_json(self : SecretValues, value : Json) -> Unit {
  self.give(InJson(value))
}

///|
/// Adds `content`, which is kept elsewhere, for when a value given before or after this is or has in
/// it one of `names`, by which it is found there. Under the same names is the same content, which is
/// kept once however often it is read.
pub fn SecretValues::add_kept_elsewhere(
  self : SecretValues,
  names : Array[String],
  content : Bytes,
) -> Unit {
  if !self.elsewhere.contains(names) {
    self.elsewhere[names.copy()] = content
    self.forms = None
  }
}

///|
pub fn SecretValues::append(self : SecretValues, other : SecretValues) -> Unit {
  if !other.given.is_empty() {
    self.given.append(other.given.copy())
    self.forms = None
  }
  for names, content in other.elsewhere {
    self.add_kept_elsewhere(names, content)
  }
}

///|
pub fn SecretValues::copy(self : SecretValues) -> SecretValues {
  {
    given: self.given.copy(),
    elsewhere: self.elsewhere.copy(),
    forms: self.forms,
  }
}

///|
pub fn SecretValues::clear(self : SecretValues) -> Unit {
  self.given.clear()
  self.elsewhere.clear()
  self.forms = None
}

///|
pub fn SecretValues::is_empty(self : SecretValues) -> Bool {
  self.given.is_empty() && self.elsewhere.is_empty()
}

///|
fn Forms::note(self : Forms, text : String, stands : Stands) -> Unit {
  if text.is_empty() {
    return
  }
  let stands = match (self.texts.get(text), stands) {
    (Some(Anywhere), _) | (_, Anywhere) => Anywhere
    (Some(AsNumber), _) | (_, AsNumber) => AsNumber
    (_, AsList) => AsList
    _ => AsWord
  }
  if stands is AsList {
    self.lists = true
  }
  self.texts.set(text, stands)
}

///|
/// `text`, also as JSON and `Debug` write it, and as an error has it once the halves of surrogate
/// pairs are replaced in it.
fn note_text(forms : Forms, text : String, stands : Stands) -> Unit {
  let quoted = @text.json_text(Json::string(text))
  let escaped = quoted.unsafe_substring(start=1, end=quoted.length() - 1)
  for form in [text, escaped] {
    forms.note(form, stands)
    forms.note(@text.without_half_pairs(form), stands)
  }
}

///|
/// A number without its sign.
fn note_number(forms : Forms, text : String) -> Unit {
  let text = if text.has_prefix("-") {
    text.unsafe_substring(start=1, end=text.length())
  } else {
    text
  }
  let digits = text.iter().filter(c => c is ('0'..<='9')).count()
  forms.note(text, stands_of(digits.to_int64()))
  forms.numbers.note(text)
}

///|
/// A decimal number as it is written, and as `Debug` writes it, which is without its point. Both also
/// without the zeros at its end.
fn note_decimal(forms : Forms, number : @core.DecimalValue) -> Unit {
  for number in [number, number.normalize()] {
    note_number(forms, number.to_string())
    note_number(forms, number.unscaled.to_string())
  }
}

///|
fn note_json(forms : Forms, value : Json) -> Unit {
  let left = [value]
  while left.pop() is Some(value) {
    match value {
      String(text) => {
        note_text(
          forms,
          text,
          if text.length() < 4 {
            AsWord
          } else {
            Anywhere
          },
        )
        // JSON may stand in a text, as that of a JSON column does.
        if text.trim_start() is ['{' | '[' | '"', ..] {
          left.push(@text.parse_json(text)) catch {
            _ => ()
          }
        }
        // Decimals are texts in JSON. To read one takes the square of its length.
        if text.length() <= LONGEST_DECIMAL {
          note_decimal(forms, @core.DecimalValue::from_string(text)) catch {
            _ => ()
          }
        }
      }
      Number(number, repr~) => {
        note_number(forms, @text.number_text(number, repr))
        forms.numbers.note_double(number)
        if repr is Some(text) {
          note_number(forms, text)
        }
      }
      Array(items) => left.append(items)
      Object(fields) =>
        for _, field in fields {
          left.push(field)
        }
      True | False | Null => ()
    }
  }
}

///|
fn note_value(forms : Forms, value : @driver.SqlValue) -> Unit {
  match value {
    Null | Bool(_) => ()
    Text(text) => {
      note_text(forms, text, Anywhere)
      // A JSON column is read as its text, and PostgreSQL writes that in its own way: what is in it
      // is looked for one by one.
      if text.trim_start() is ['{' | '[' | '"', ..] {
        note_json(forms, @text.parse_json(text)) catch {
          _ => ()
        }
      }
    }
    Int(number) => note_number(forms, number.to_string())
    Decimal(number) => note_decimal(forms, number)
    Float(number) => {
      note_number(forms, @text.number_text(number, None))
      forms.numbers.note_double(number)
    }
    Bytes(bytes) => {
      if bytes.is_empty() {
        return
      }
      let hex = StringBuilder()
      for byte in bytes {
        hex.write_string(byte.to_hex())
      }
      let hex = hex.to_string()
      forms.note(hex.to_lower(), Anywhere)
      forms.note(hex.to_upper(), Anywhere)
      forms.note(bytes.to_string(), Anywhere)
      forms.note(
        bytes.iter().map(byte => "0x" + byte.to_hex().to_lower()).join(","),
        AsList,
      )
      let text = @utf8.decode(bytes) catch { _ => return }
      note_text(forms, text, Anywhere)
    }
  }
}

///|
fn note_content(forms : Forms, content : Bytes) -> Unit {
  let whole = content.length() <= LONGEST_CONTENT_IN_EVERY_FORM
  if whole {
    note_value(forms, Bytes(content))
  }
  let text = @utf8.decode(content) catch { _ => return }
  if whole {
    note_value(forms, Text(text))
  } else {
    note_text(forms, text, Anywhere)
  }
}

///|
fn SecretValues::forms(self : SecretValues) -> Forms {
  if self.forms is Some(forms) {
    return forms
  }
  let steps : Steps = { taken: 0.0, nodes: 0, }
  let forms : Forms = {
    texts: Map([]),
    numbers: Numbers::new(steps),
    lists: false,
    longest_indexed: LONGEST_INDEXED,
    steps,
  }
  for given in self.given {
    match given {
      Value(value) => note_value(forms, value)
      InJson(value) => note_json(forms, value)
      Listed(text) => note_text(forms, text, Anywhere)
    }
  }
  // Which of them are secrets is known before any is noted: what is in one is no name of another.
  let contents = []
  for names, content in self.elsewhere {
    if names.any(name => forms.texts.contains(name)) {
      contents.push(content)
    }
  }
  for content in contents {
    note_content(forms, content)
  }
  forms.numbers.sort()
  self.forms = Some(forms)
  forms
}

///|
fn is_digit(unit : Int32) -> Bool {
  unit is ('0'..<='9')
}

///|
fn is_of_word(unit : Int32) -> Bool {
  unit is ('0'..<='9' | 'a'..<='z' | 'A'..<='Z' | '_')
}

///|
/// Whether it is part of something else next to `unit`.
fn Stands::joins(self : Stands, unit : Int32) -> Bool {
  match self {
    Anywhere => false
    AsNumber => is_digit(unit)
    AsWord | AsList => is_of_word(unit)
  }
}

///|
/// Whether what is in `text` from `start` to `end` stands there as `self` says.
fn Stands::holds(
  self : Stands,
  text : String,
  start : Int32,
  end : Int32,
) -> Bool {
  !(start > 0 && self.joins(text.code_unit_at(start - 1).to_int())) &&
  !(end < text.length() && self.joins(text.code_unit_at(end).to_int()))
}

///|
/// `text` without the secrets. Where some of them overlap, one placeholder stands for all, so that
/// no end of one is left. A placeholder is not looked through again.
pub fn SecretValues::redact(self : SecretValues, text : String) -> String {
  self.redact_all([text])[0]
}

///|
/// Each of `texts` without the secrets, in about the time that is taken for one that is as long as
/// all of them.
fn SecretValues::redact_all(
  self : SecretValues,
  texts : Array[String],
) -> Array[String] {
  if self.given.is_empty() || texts.iter().all(text => text.is_empty()) {
    return texts
  }
  let forms = self.forms()
  let found : Array[Array[(Int32, Int32)]] = texts.map(text => {
    let found = []
    forms.numbers.find(text, found)
    found
  })
  let units = units_of(texts)
  // Where in `units` each text begins.
  let begins = []
  let mut begin = 0
  for text in texts {
    begins.push(begin)
    begin += text.length() + 1
  }
  let tell = (start : Int32, end : Int32) => {
    let mut text = 0
    let mut after = texts.length()
    while after - text > 1 {
      let middle = text + (after - text) / 2
      if begins[middle] <= start {
        text = middle
      } else {
        after = middle
      }
    }
    found[text].push((start - begins[text], end - begins[text]))
  }
  forms.find(units, lists=false, tell)
  if forms.lists {
    let (units, places) = without_spaces(units)
    forms.find(units, lists=true, (start, end) => {
      tell(places[start], places[end - 1] + 1)
    })
  }
  texts.mapi((i, text) => without(text, found[i]))
}

///|
/// Finds in `units` the secrets that are lists, or all the others, in a time that grows with the
/// length of both and with no more kept in the meantime than some times `units`.
fn Forms::find(
  self : Forms,
  units : Array[Int32],
  lists~ : Bool,
  tell : (Int32, Int32) -> Unit,
) -> Unit {
  let secrets = []
  let mut length = 0.0
  for secret, stands in self.texts {
    if (stands is AsList) == lists && secret.length() <= units.length() {
      secrets.push((secret, stands))
      length += secret.length().to_double()
    }
  }
  if length > units.length().to_double() &&
    units.length() <= self.longest_indexed {
    let search = Search::new(units, self.steps)
    for one in secrets {
      search.note(one.0, one.1)
    }
    search.each(tell)
    return
  }
  // No more secrets at once than are as long as the text. Two of these lots are longer than it, so
  // that it is not gone through more often than the secrets are longer than it, twice.
  let mut tree = Tree::new(self.steps)
  for one in secrets {
    if tree.length > units.length() - one.0.length() {
      tree.each(units, tell)
      tree = Tree::new(self.steps)
    }
    tree.add(one.0, one.1)
  }
  if tree.length > 0 {
    tree.each(units, tell)
  }
}

///|
/// `text` with a placeholder for what stands at the places `found`.
fn without(text : String, found : Array[(Int32, Int32)]) -> String {
  if found.is_empty() {
    return text
  }
  found.sort_by((a, b) => {
    let by_start = a.0.compare(b.0)
    if by_start != 0 {
      by_start
    } else {
      b.1.compare(a.1)
    }
  })
  let out = StringBuilder()
  let mut told = 0
  let mut covered = 0
  for i, one in found {
    let (start, end) = one
    if i > 0 && start < covered {
      covered = if end > covered { end } else { covered }
      told = covered
      continue
    }
    out.write_string(text.unsafe_substring(start=told, end=start))
    out.write_string(placeholder)
    covered = end
    told = end
  }
  out.write_string(text.unsafe_substring(start=told, end=text.length()))
  out.to_string()
}

///|
/// How much has been done to find the secrets given until now, for tests that it does not grow
/// faster than the texts do.
pub fn SecretValues::steps(self : SecretValues) -> Int64 {
  self.forms().steps.taken.to_int64()
}

///|
/// How much has been kept in the meantime, at most, for tests that it grows with what is looked
/// through and not with the secrets.
pub fn SecretValues::nodes(self : SecretValues) -> Int32 {
  self.forms().steps.nodes
}

///|
/// Whether the JSON number is one of the secrets. A number of few digits is not told from any other
/// that happens to be the same.
pub fn SecretValues::is_number(
  self : SecretValues,
  value : Double,
  repr : String?,
) -> Bool {
  if self.given.is_empty() {
    return false
  }
  let text = @text.number_text(value, repr)
  let text = if text.has_prefix("-") {
    text.unsafe_substring(start=1, end=text.length())
  } else {
    text
  }
  let forms = self.forms()
  forms.texts.get(text) is Some(AsNumber | Anywhere) ||
  forms.numbers.get(text) is Some(AsNumber)
}
