// JSON without the secrets in it. Whatever the framework stores or tells of JSON goes through here:
// what is in it of a secret can be the value of a field that has the name of a secret column, a
// known secret in a string, a number or the name of a field, or either of them in a string that is
// JSON itself.

///|
/// An array or an object that is still to be looked through, and the one that what is kept of it is
/// written to. JSON is not gone through by a call for each level, which would end the process where
/// it is deep.
priv enum Left {
  Items(Array[Json], to~ : Array[Json])
  Fields(Map[String, Json], to~ : Map[String, Json])
}

///|
priv struct Cleaning {
  secrets : SecretValues
  /// The names of the fields that are left out.
  names : Map[String, Bool]
  left : Array[Left]
  mut changed : Bool
}

///|
fn Cleaning::of(self : Cleaning, value : Json) -> Json {
  match value {
    String(text) => {
      let clean = self.secrets.redact_text(text, self.names)
      if clean == text {
        value
      } else {
        self.changed = true
        Json::string(clean)
      }
    }
    Number(number, repr~) if self.secrets.is_number(number, repr) => {
      self.changed = true
      Json::string(placeholder)
    }
    Array(items) => {
      let to = []
      self.left.push(Items(items, to~))
      Json::array(to)
    }
    Object(fields) => {
      let to = Map([])
      self.left.push(Fields(fields, to~))
      Json::object(to)
    }
    other => other
  }
}

///|
/// The name to keep a field under. Two that are the same without the secrets stay two.
fn Cleaning::name(
  self : Cleaning,
  name : String,
  fields : Map[String, Json],
  to : Map[String, Json],
) -> String {
  let clean = self.secrets.redact(name)
  if clean == name {
    return name
  }
  self.changed = true
  let mut unused = clean
  for n = 2; fields.contains(unused) || to.contains(unused); n = n + 1 {
    unused = "\{clean} \{n}"
  }
  unused
}

///|
fn Cleaning::run(self : Cleaning) -> Unit {
  while self.left.pop() is Some(next) {
    match next {
      Items(items, to~) =>
        for item in items {
          to.push(self.of(item))
        }
      Fields(fields, to~) =>
        for name, item in fields {
          if self.names.contains(name) {
            self.changed = true
          } else {
            to.set(self.name(name, fields, to), self.of(item))
          }
        }
    }
  }
}

///|
fn SecretValues::cleaning(
  self : SecretValues,
  names : Map[String, Bool],
) -> Cleaning {
  { secrets: self, names, left: [], changed: false, }
}

///|
/// `value` without the fields that are called one of `names` and without the secrets, at any depth,
/// also in strings that are JSON.
pub fn SecretValues::redact_json(
  self : SecretValues,
  value : Json,
  names : Map[String, Bool],
) -> Json {
  let cleaning = self.cleaning(names)
  let clean = cleaning.of(value)
  cleaning.run()
  clean
}

///|
/// `redact_json` for the fields of an object.
pub fn SecretValues::redact_fields(
  self : SecretValues,
  fields : Map[String, Json],
  names : Map[String, Bool],
) -> Map[String, Json] {
  let clean : Map[String, Json] = Map([])
  let cleaning = self.cleaning(names)
  cleaning.left.push(Fields(fields, to=clean))
  cleaning.run()
  clean
}

///|
/// `redact_json` for JSON that is given as its text, which stays JSON; it is the same text where
/// there is nothing to take out. Of a text that is not JSON the secrets are taken out; of one that
/// is too deep to be searched for `names` nothing is told but that.
pub fn SecretValues::redact_json_text(
  self : SecretValues,
  text : String,
  names : Map[String, Bool],
) -> String {
  if names.is_empty() && self.is_empty() {
    return text
  }
  guard text.trim_start() is ['{' | '[' | '"', ..] else {
    return self.redact(text)
  }
  let value = @text.parse_json(text) catch {
    TooDeep if !names.is_empty() => return @text.UNSEARCHED_JSON
    _ => return self.redact(text)
  }
  let cleaning = self.cleaning(names)
  let clean = cleaning.of(value)
  cleaning.run()
  if cleaning.changed {
    @text.json_text(clean)
  } else {
    text
  }
}

///|
/// `text` without the secrets, and where it is JSON, also without the fields that are called one of
/// `names`.
pub fn SecretValues::redact_text(
  self : SecretValues,
  text : String,
  names : Map[String, Bool],
) -> String {
  self.redact(self.redact_json_text(text, names))
}

///|
/// The text of a record, or of a list of records, without the `fields` that are secret. What stands
/// inside its other fields is of no declared shape, and is kept as it is. The text may itself be in
/// a string.
pub fn record_json_without(
  text : String,
  fields : ReadOnlyArray[String],
) -> String {
  guard text.trim_start() is ['{' | '[' | '"', ..] else { return text }
  let value = @text.parse_json(text) catch { _ => return text }
  let mut changed = false
  let without = (value : Json) => {
    guard value is Object(record) else { return value }
    let kept = Map([])
    for name, field in record {
      if fields.contains(name) {
        changed = true
      } else {
        kept.set(name, field)
      }
    }
    Json::object(kept)
  }
  let clean = match value {
    Array(records) => Json::array(records.map(without))
    String(inner) => {
      let clean = record_json_without(inner, fields)
      changed = clean != inner
      Json::string(clean)
    }
    _ => without(value)
  }
  if changed {
    @text.json_text(clean)
  } else {
    text
  }
}
