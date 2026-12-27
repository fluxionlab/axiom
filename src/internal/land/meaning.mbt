// What the values of a column mean, where the table looks the same whatever they mean: an amount, a
// moment and a length of time are all whole numbers in the database.

///|
/// What a value of this type is, in the words an error tells it with. Two types with the same words
/// are read from one another without a change; what is only asked of a value that is written, as its
/// length, is not in it.
fn meaning(ty : @plan.TypePlan) -> String {
  let bare = match ty.bare() {
    Text(_, _) | OneOf(_) | Id(_) | Points(_, _) => "text"
    Json => "json"
    Int | Decimal(_, 0) => "whole number"
    Decimal(_, n) => "number with \{n} digits after the point"
    Time => "moment"
    Span => "length of time"
    Bool => "yes or no"
    Blob => "large object"
    Vector(n) => "vector of \{n}"
    List(t) => "list of (\{meaning(t)})"
    Record(record) =>
      "record of (\{record.items.map(i => "\{i.name}: \{meaning(i.ty)}").join(", ")})"
    // Compared as they are written down, so that nothing is read as what it is not.
    Date => "day"
    Zone => "time zone"
    Opt(_) | Edit(_) | Secret(_) | Personal(_, _) | NotPersonal(_, _) => ""
  }
  let secret = if ty.secret() { "secret " } else { "" }
  let personal = if ty.personal() { "personal " } else { "" }
  "\{secret}\{personal}\{bare}"
}

///|
/// Whom it is of: who was erased before, was erased by that. Who may see it besides is not in it.
fn whose_it_is(column : @plan.ColumnPlan) -> String {
  let all = column.owners
    .filter(o => !o.shared)
    .map(o => "the \{o.to} at \{o.path.text()}")
  all.sort()
  if all.is_empty() {
    "nobody"
  } else {
    all.join(" and ")
  }
}

///|
/// How a column comes by its values, where the kernel works them out: those that are there were worked
/// out so, and nobody works them out again.
fn worked_out(
  program : @plan.Program,
  entity : String,
  column : @plan.ColumnPlan,
) -> String {
  match column.how {
    Tail(of, n) => "the last \{n} of \{of}"
    Derived =>
      match
        program.derived
        .iter()
        .find_first(d => d.entity == entity && d.column == column.name) {
        Some(d) => {
          let formula = match d.formula {
            Count => "count"
            Sum(x) => "sum \{spelled(x)}"
            Latest(value~, by~) => "latest \{spelled(value)} by \{spelled(by)}"
            Earliest(value~, by~) =>
              "earliest \{spelled(value)} by \{spelled(by)}"
            Lookup(path) => "lookup \{spelled_path(path)}"
          }
          let by = match d.by {
            Refers(column) => column
            Alike(pairs) => "(\{pairs.map(p => "\{p.0}=\{p.1}").join(", ")})"
          }
          "\{formula} of \{d.source}.\{by} where \{spelled(d.where_)}"
        }
        None => ""
      }
    _ => ""
  }
}

///|
/// An expression, without the words that change nothing of what it comes to, such as why a reference
/// may change.
fn spelled(x : @plan.Ast) -> String {
  let row = (r : @plan.Row) => @debug.to_string(r)
  match x {
    Cell(r, path) => "\{row(r)}:\{spelled_path(path)}"
    IdOf(r) => "id(\{row(r)})"
    Lit(l) => @debug.to_string(l)
    Apply(op, parts) =>
      "\{@debug.to_string(op)}(\{parts.map(spelled).join(", ")})"
    Held(h) =>
      "held(\{row(h.on)}\{h.at.map(hop => ".\{hop.via}").join("")}, \{spelled(h.body)})"
    // Nothing that is computed from rows can say any other.
    other => @debug.to_string(other)
  }
}

///|
fn spelled_path(path : @plan.Path) -> String {
  let hops = path.hops.map(h => "\{h.via}>\{h.to}.").join("")
  "\{path.from}.\{hops}\{path.column} \{meaning(path.ty)}"
}

///|
/// All of it, as it is kept beside the fingerprint: for each table each column, with what its values
/// are, where the kernel works them out a digest of how, and whom they are of.
fn Tables::meanings(self : Tables) -> Json {
  let out : Map[String, Json] = Map([])
  for e in self.program.entities {
    let columns : Map[String, Json] = Map([])
    for c in e.columns {
      if looks_up(self.program, e.name, c.name) {
        continue
      }
      let how = worked_out(self.program, e.name, c)
      columns[c.name] = Json::array([
        Json::string(meaning(c.ty)),
        Json::string(if how == "" { "" } else { @digest.sha256_hex(how) }),
        Json::string(whose_it_is(c)),
      ])
    }
    out[e.name] = Json::object(columns)
  }
  Json::object(out)
}

///|
/// The columns whose values would now be read as something else than they were written as.
fn meant_otherwise(before : Json, now : Json) -> Array[String] {
  let out = []
  guard (before, now) is (Object(before), Object(now)) else { return out }
  for entity, columns in now {
    guard (before.get(entity), columns) is (Some(Object(old)), Object(columns)) else {
      continue
    }
    for name, one in columns {
      guard (old.get(name), one)
        is (
          Some(Array([String(was), String(was_how), String(was_whose)])),
          Array([String(is_), String(how), String(whose)]),
        ) else {
        continue
      }
      if was != is_ {
        out.push(
          "\{entity}.\{name}: has a \{was} in the database, and is declared as a \{is_}",
        )
      } else if was_how != how {
        out.push(
          "\{entity}.\{name}: is worked out in another way than what the database has in it",
        )
      } else if was_whose != whose {
        out.push(
          "\{entity}.\{name}: is of \{was_whose} in the database, and is declared to be of \{whose}",
        )
      }
    }
  }
  out
}

///|
/// The same for what is received or sent, by the names of its items.
fn shape_of(items : Map[String, @plan.TypePlan]) -> Json {
  Json::object(
    Map::from_iter(items.iter().map(i => (i.0, Json::string(meaning(i.1))))),
  )
}

///|
/// The items that were something else when `shape` was put down than they are now, those that are gone,
/// and those that have to be there now and were not known then.
fn shaped_otherwise(
  shape : Json,
  items : Map[String, @plan.TypePlan],
) -> Array[String] raise @run.Stop {
  guard shape is Object(shape) else { raise not_as_kept() }
  let out = []
  for name, was in shape {
    if !(items.get(name) is Some(ty) && was == Json::string(meaning(ty))) {
      out.push(name)
    }
  }
  for name, ty in items {
    if !shape.contains(name) && !ty.nullable() {
      out.push(name)
    }
  }
  out
}

///|
/// What is sent for this process, as it is declared now.
fn Tables::sent_items(
  self : Tables,
  process : String,
) -> Map[String, @plan.TypePlan] {
  match self.program.processes.iter().find_first(p => p.name == process) {
    Some(p) => Map::from_iter(p.sends.iter().map(s => (s.name, s.ty)))
    None => Map([])
  }
}
