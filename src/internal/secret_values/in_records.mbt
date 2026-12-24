// The secrets in the JSON of a record, by what the schema declares of it: its secret columns, and those
// of the records its relations lead to. What stands in its other fields is of no declared shape.

///|
/// A record, or a list of such, that is still to be looked through, and what its copy is written to.
priv enum RecordsLeft {
  Records(Array[Json], of~ : Int32, to~ : Array[Json])
  Fields(Map[String, Json], of~ : Int32, to~ : Map[String, Json])
}

///|
priv struct RecordSearch {
  records : ReadOnlyArray[@core.SecretRecord]
  found : SecretValues
  left : Array[RecordsLeft]
  mut changed : Bool
}

///|
/// What stands where record `of` is declared: the record, a list of them, a text of either, or an id.
fn RecordSearch::at_record(
  self : RecordSearch,
  value : Json,
  of~ : Int32,
) -> Json raise @text.JsonTextError {
  match value {
    Array(items) => {
      let to = []
      self.left.push(Records(items, of~, to~))
      Json::array(to)
    }
    Object(fields) => {
      let to = Map([])
      self.left.push(Fields(fields, of~, to~))
      Json::object(to)
    }
    String(text) => {
      let clean = record_text_without(text, self.records, of, self.found)
      if clean == text {
        value
      } else {
        self.changed = true
        Json::string(clean)
      }
    }
    other => other
  }
}

///|
fn RecordSearch::run(self : RecordSearch) -> Unit raise @text.JsonTextError {
  while self.left.pop() is Some(next) {
    match next {
      Records(items, of~, to~) =>
        for item in items {
          to.push(self.at_record(item, of~))
        }
      Fields(fields, of~, to~) => {
        let record = self.records[of]
        for name, field in fields {
          if record.fields.contains(name) {
            self.changed = true
            self.found.add_json(field)
          } else if record.relations
            .iter()
            .find_first(one => one.property == name)
            is Some(related) {
            to.set(name, self.at_record(field, of=related.record))
          } else {
            to.set(name, field)
          }
        }
      }
    }
  }
}

///|
/// The text of record number `of` in `records`, or of a list of such, without what is secret in it,
/// which is added to `found`. It is the same text where there is nothing to take out. A text that is
/// no JSON is an id. One that begins as JSON and cannot be read as such raises, as nobody can say what
/// is in it.
pub fn record_text_without(
  text : String,
  records : ReadOnlyArray[@core.SecretRecord],
  of : Int32,
  found : SecretValues,
) -> String raise @text.JsonTextError {
  guard text.trim_start() is ['{' | '[' | '"', ..] else { return text }
  let value = @text.parse_json(text)
  let search = { records, found, left: [], changed: false, }
  let clean = search.at_record(value, of~)
  search.run()
  if search.changed {
    @text.json_text(clean)
  } else {
    text
  }
}
