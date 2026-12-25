// Where a page goes on, as text in the hands of the caller. It holds what the last row was ordered by
// and nothing he has not been handed; of personal data only the id of the row. It is not bound to
// him: whoever has it asks the next page as himself.

///|
/// The digest of the arguments. They may be words somebody was looked for by, so they are not told.
fn mark_of(args : @plan.Cells) -> String {
  @digest.sha256_hex(@text.json_text(cells_told(args)))
}

///|
fn cells_told(cells : @plan.Cells) -> Json {
  let names = cells.keys().collect()
  names.sort()
  Json::array(
    names.map(name => Json::array([Json::string(name), told(cells[name])])),
  )
}

///|
/// Two values of the same type come to the same text only if they are the same.
fn told(value : @plan.Value) -> Json {
  match value {
    Null => Json::null()
    Text(s) => Json::string(s)
    Int(n) => @text.json_of_int(n)
    Bool(b) => Json::boolean(b)
    Real(x) => Json::string(x.to_string())
    Many(all) => Json::array(all.map(told))
    Floats(all) => Json::array(all.map(x => Json::string(x.to_string())))
    One(cells) => cells_told(cells)
    Gone => Json::object({ "gone": Json::boolean(true) })
  }
}

///|
/// The page after the one that ends with this row.
fn Question::cursor(self : Question, last : Row) -> String raise @run.Stop {
  let sorts = chosen(self.query, self.args).map(s => {
    (settled(s.by, self.args), s.desc)
  })
  let at = if by_person(sorts).is_empty() {
    let keys = []
    for key in last.keys {
      keys.push(
        match key {
          Text(s) => Json::string(s)
          Int(n) => Json::object({ "n": Json::string(n.to_string()) })
          Bool(b) => Json::boolean(b)
          _ =>
            raise Broken(
              "\{self.query.name}: the rows are ordered by what may be nothing",
            )
        },
      )
    }
    ("keys", Json::array(keys))
  } else {
    // Whether it had been erased by then, or is erased only until the next page is asked for.
    ("row", Json::array([Json::string(last.seen.id), Json::boolean(last.gone)]))
  }
  @text.json_text(
    Json::object(
      Map([
        ("of", Json::string(self.query.name)),
        ("with", Json::string(mark_of(self.args))),
        at,
      ]),
    ),
  )
}

///|
/// What a cursor says. One of another query, or of this one asked with something else, is of no use.
fn Question::after(self : Question, text : String) -> After raise @run.Stop {
  let json = @text.parse_json(text) catch { _ => raise stale(self.query) }
  guard json is Object(all) &&
    all.get("of") == Some(Json::string(self.query.name)) &&
    all.get("with") == Some(Json::string(mark_of(self.args))) else {
    raise stale(self.query)
  }
  match (all.get("keys"), all.get("row")) {
    (Some(Array(keys)), None) => {
      let out : Array[@driver.SqlValue] = []
      for key in keys {
        out.push(
          match key {
            String(s) => Text(s)
            True => Bool(true)
            False => Bool(false)
            Object({ "n": String(n), .. }) =>
              Int(@string.parse_int64(n) catch { _ => raise stale(self.query) })
            _ => raise stale(self.query)
          },
        )
      }
      Keys(out)
    }
    (None, Some(Array([String(id), True]))) => Row(id, gone=true)
    (None, Some(Array([String(id), False]))) => Row(id, gone=false)
    _ => raise stale(self.query)
  }
}
