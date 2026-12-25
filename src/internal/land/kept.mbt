// How what has no column of its own is kept: the cells of a payload, the layers of a caller, the
// changes of a dispatch. JSON that gives back exactly what was put in, whatever type that had.

///|
/// Text, whole numbers, booleans and lists stand as they are. What JSON has no word for is an object
/// with one name, and so is a record, so that none is taken for another.
fn kept(value : @plan.Value) -> Json raise @run.Stop {
  match value {
    Null => Json::null()
    Gone => Json::object({ "gone": Json::boolean(true) })
    Text(s) => {
      if @text.has_half_pair(s) || s.contains("\u{0}") {
        raise Broken("a text that no database keeps")
      }
      Json::string(s)
    }
    Int(n) => @text.json_of_int(n)
    Real(x) => Json::object({ "real": number(x) })
    Bool(b) => Json::boolean(b)
    Many(all) => {
      let out = []
      for v in all {
        out.push(kept(v))
      }
      Json::array(out)
    }
    Floats(all) => {
      let out = []
      for x in all {
        out.push(number(x))
      }
      Json::object({ "floats": Json::array(out) })
    }
    One(cells) => Json::object({ "one": kept_cells(cells) })
  }
}

///|
fn number(x : Double) -> Json raise @run.Stop {
  if x.is_nan() || x.is_inf() {
    raise Broken("a number that is none")
  }
  Json::number(x)
}

///|
fn kept_cells(cells : @plan.Cells) -> Json raise @run.Stop {
  let out : Map[String, Json] = Map([])
  for name, v in cells {
    out[name] = kept(v)
  }
  Json::object(out)
}

///|
fn text_of(json : Json) -> @driver.SqlValue {
  Text(@text.json_text(json))
}

///|
fn unkept(json : Json) -> @plan.Value raise @run.Stop {
  match json {
    Null => Null
    String(s) => Text(s)
    Number(n, repr~) =>
      Int(whole(n, repr) catch { Unfit => raise not_as_kept() })
    True => Bool(true)
    False => Bool(false)
    Array(all) => {
      let out = []
      for v in all {
        out.push(unkept(v))
      }
      Many(out)
    }
    Object(cells) =>
      match cells {
        { "gone": True, .. } => Gone
        { "real": Number(n, ..), .. } => Real(n)
        { "one": inner, .. } => One(unkept_cells(inner))
        { "floats": Array(all), .. } => {
          let out = []
          for x in all {
            guard x is Number(n, ..) else { raise not_as_kept() }
            out.push(n)
          }
          Floats(out)
        }
        _ => raise not_as_kept()
      }
  }
}

///|
fn unkept_cells(json : Json) -> @plan.Cells raise @run.Stop {
  guard json is Object(all) else { raise not_as_kept() }
  let out : @plan.Cells = Map([])
  for name, v in all {
    out[name] = unkept(v)
  }
  out
}

///|
fn not_as_kept() -> @run.Stop {
  Broken("a table of the kernel has something the kernel does not write")
}

///|
fn json_in(value : @driver.SqlValue?) -> Json raise @run.Stop {
  guard value is Some(Text(s)) else { raise not_as_kept() }
  @text.parse_json(s) catch {
    _ => raise not_as_kept()
  }
}

///|
fn layers_json(layers : Array[Owner]) -> Json {
  Json::array(
    layers.map(o => Json::array([Json::string(o.kind), Json::string(o.id)])),
  )
}

///|
fn layers_in(json : Json) -> Array[Owner] raise @run.Stop {
  guard json is Array(all) else { raise not_as_kept() }
  let out = []
  for one in all {
    guard one is Array([String(kind), String(id)]) else { raise not_as_kept() }
    out.push(Owner::{ kind, id, })
  }
  out
}

///|
fn cause_words(cause : @plan.RootKey) -> (String, String) {
  match cause {
    Asked(n) => ("Asked", n)
    Completed(n) => ("Completed", n)
    Failed(n) => ("Failed", n)
    LateCompleted(n) => ("LateCompleted", n)
    LateFailed(n) => ("LateFailed", n)
    TurnedCompleted(n) => ("TurnedCompleted", n)
    TurnedFailed(n) => ("TurnedFailed", n)
    Unknown(n) => ("Unknown", n)
    Nowhere(n) => ("Nowhere", n)
    Due(n) => ("Due", n)
    Seed => ("Seed", "")
  }
}

///|
fn cause_in(
  kind : @driver.SqlValue?,
  name : @driver.SqlValue?,
) -> @plan.RootKey raise @run.Stop {
  match (kind, name) {
    (Some(Text("Asked")), Some(Text(n))) => Asked(n)
    (Some(Text("Completed")), Some(Text(n))) => Completed(n)
    (Some(Text("Failed")), Some(Text(n))) => Failed(n)
    (Some(Text("LateCompleted")), Some(Text(n))) => LateCompleted(n)
    (Some(Text("LateFailed")), Some(Text(n))) => LateFailed(n)
    (Some(Text("TurnedCompleted")), Some(Text(n))) => TurnedCompleted(n)
    (Some(Text("TurnedFailed")), Some(Text(n))) => TurnedFailed(n)
    (Some(Text("Unknown")), Some(Text(n))) => Unknown(n)
    (Some(Text("Nowhere")), Some(Text(n))) => Nowhere(n)
    (Some(Text("Due")), Some(Text(n))) => Due(n)
    (Some(Text("Seed")), _) => Seed
    _ => raise not_as_kept()
  }
}
