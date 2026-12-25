// JSON without the secrets in it. What is in it of a secret can be the value of a field that has the
// name of a secret column, a known secret in a string, a number or the name of a field, or either of
// them in a string that is JSON itself.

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
  /// What has to be looked through, in the order it is come to: a name of a field, or a string, which
  /// may be JSON itself.
  asked : Array[Asked]
  /// The same without the secrets, once all of it is known, and how many of them were used.
  mut told : Array[String]?
  mut used : Int32
  mut changed : Bool
}

///|
priv enum Asked {
  Name(String)
  Value(String)
}

///|
/// The text without the secrets. As long as not all are known it is as it was, and is noted. So JSON
/// is gone through twice, and the secrets are looked for once in all of it.
fn Cleaning::ask(self : Cleaning, asked : Asked) -> String {
  match self.told {
    Some(told) => {
      self.used += 1
      told[self.used - 1]
    }
    None => {
      self.asked.push(asked)
      match asked {
        Name(text) | Value(text) => text
      }
    }
  }
}

///|
fn Cleaning::of(self : Cleaning, value : Json) -> Json {
  match value {
    String(text) => {
      let clean = self.ask(Value(text))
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
  /// The number to go on with for each name that was given to more than one field.
  numbers : Map[String, Int32],
) -> String {
  let clean = self.ask(Name(name))
  if clean == name {
    return name
  }
  self.changed = true
  let mut unused = clean
  let mut n = numbers.get(clean).unwrap_or(2)
  while fields.contains(unused) || to.contains(unused) {
    self.secrets.forms().steps.taken += 1.0
    unused = "\{clean} \{n}"
    n += 1
  }
  numbers[clean] = n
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
      Fields(fields, to~) => {
        let numbers = Map([])
        for name, item in fields {
          if self.names.contains(name) {
            self.changed = true
          } else {
            to.set(self.name(name, fields, to, numbers), self.of(item))
          }
        }
      }
    }
  }
}

///|
/// Each of `values` without the fields that are called one of `names` and without the secrets, and
/// whether that changed it.
fn SecretValues::redact_values(
  self : SecretValues,
  values : Array[Json],
  names : Map[String, Bool],
) -> Array[(Json, Bool)] {
  let cleaning : Cleaning = {
    secrets: self,
    names,
    left: [],
    asked: [],
    told: None,
    used: 0,
    changed: false,
  }
  for value in values {
    ignore(cleaning.of(value))
    cleaning.run()
  }
  cleaning.told = Some(self.redact_asked(cleaning.asked, names))
  values.map(value => {
    cleaning.changed = false
    let clean = cleaning.of(value)
    cleaning.run()
    (clean, cleaning.changed)
  })
}

///|
/// `fields` of an object without those that are called one of `names` and without the secrets, at any
/// depth, also in strings that are JSON. For what tells of an error: what is worked with, stored or
/// given back must not change by what a secret happens to be (`fields_without`).
pub fn SecretValues::redact_fields(
  self : SecretValues,
  fields : Map[String, Json],
  names : Map[String, Bool],
) -> Map[String, Json] {
  guard self.redact_values([Json::object(fields)], names)
    is [(Object(clean), _)] else {
    abort("an object without some of its fields is an object")
  }
  clean
}

///|
/// `fields` of an object without those that are called one of `names`, at any depth, also in strings
/// that are JSON. The rest is as it was.
pub fn fields_without(
  fields : Map[String, Json],
  names : Map[String, Bool],
) -> Map[String, Json] {
  SecretValues::new().redact_fields(fields, names)
}

///|
/// `fields_without` for any JSON.
pub fn json_without(value : Json, names : Map[String, Bool]) -> Json {
  SecretValues::new().redact_values([value], names)[0].0
}

///|
/// Names and strings of JSON without the secrets. A string that is JSON itself is also without the
/// fields that are called one of `names`, and stays JSON; it is the same text where there is nothing
/// to take out. Of one that is too deep to be searched for `names` nothing is told but that.
///
/// JSON in a string has a string that is JSON in turn, and so on, for no more than a few levels: each
/// of them doubles what is written before a quote.
fn SecretValues::redact_asked(
  self : SecretValues,
  asked : Array[Asked],
  names : Map[String, Bool],
) -> Array[String] {
  let texts = []
  let too_deep = []
  let values = []
  let places = []
  for i, one in asked {
    match one {
      Name(text) => texts.push(text)
      Value(text) => {
        texts.push(text)
        if text.trim_start() is ['{' | '[' | '"', ..] {
          try @text.parse_json(text) catch {
            TooDeep if !names.is_empty() => {
              texts[i] = ""
              too_deep.push(i)
            }
            _ => ()
          } noraise {
            value => {
              values.push(value)
              places.push(i)
            }
          }
        }
      }
    }
  }
  if !values.is_empty() {
    for i, clean in self.redact_values(values, names) {
      if clean.1 {
        texts[places[i]] = @text.json_text(clean.0)
      }
    }
  }
  let told = self.redact_all(texts)
  for i in too_deep {
    told[i] = @text.UNSEARCHED_JSON
  }
  told
}
