///|
/// Told at the head of the listing, each only where the words it explains are used.
let how_to_read : Array[(Array[String], String)] = [
  (
    [" personal"],
    "personal .. of somebody: his personal data, cleared when he is erased.",
  ),
  (
    ["on_record", "ON RECORD"],
    "personal, on_record: personal data too, erased with him in the same way; besides, every time somebody else sees it, that is put on record, and his own seeing it is not.",
  ),
  (["secret", "SECRET"], "secret: handed to its owner only."),
  (
    ["shared with"],
    "shared with somebody: he may see it too, and that is not put on record; erasing him does not clear it.",
  ),
  (
    ["not personal"],
    "not personal: the author says that it is not personal data, with the reason in brackets.",
  ),
  (
    ["erased on"],
    "erased on: which state of that person sets off the erasing. NEVER ERASED by a state: none does; if only his state changes, his name and phone are still shown.",
  ),
  (
    ["   [", "    [", "  ["],
    "What stands in square brackets is a remark of the kernel, not of the author: not always an error, but somebody should look at each one.",
  ),
]

///|
/// The whole listing. Its order goes by name, not by the order of the declarations or by how they
/// are divided into modules.
pub fn listing(modules : Array[@plan.ModulePlan]) -> String {
  let entities = []
  for m in modules {
    for p in m.parts {
      match p {
        Entity(e) => entities.push(e)
      }
    }
  }
  let body = [
    ..section("columns", columns(entities)),
    ..section("erased on", erased_on(entities)),
  ]
  let text = body.join("\n")
  let how = how_to_read
    .filter(h => h.0.iter().any(word => text.contains(word)))
    .map(h => h.1)
  let head = if how is [] { [] } else { ["== how to read this", ..how] }
  [..head, ..body].map(line => line + "\n").join("")
}

///|
fn section(title : String, lines : Array[String]) -> Array[String] {
  if lines is [] {
    return []
  }
  let sorted = lines.copy()
  sorted.sort_by(by_letters)
  ["== \{title}", ..sorted]
}

///|
/// `String` compares by length first; a reader looks for a name by its letters.
fn by_letters(a : String, b : String) -> Int32 {
  let mut i = 0
  while i < a.length() && i < b.length() {
    let order = a.code_unit_at(i).compare(b.code_unit_at(i))
    if order != 0 {
      return order
    }
    i += 1
  }
  a.length().compare(b.length())
}

///|
/// The columns somebody should look at: whose data they are, who fills them in, what can become of
/// them. A plain number that no one computes is not told.
fn columns(entities : Array[@plan.EntityPlan]) -> Array[String] {
  let out = []
  for e in entities {
    for c in e.columns {
      let owners = owners_of(c, e)
      if c.ty.secret() ||
        c.ty.personal() ||
        !c.ty.reasons().is_empty() ||
        c.ty.bare() is OneOf(_) ||
        c.how is (State(_) | Caller(_) | Derived | Tail(_, _)) {
        let note = if c.ty.secret() && owners is [] {
          "   [has no owner: nobody can see it]"
        } else if owners
          .iter()
          .any(o => !o.shared && may_lack(entities, e, o.path)) {
          "   [rows that point at nobody are out of reach of erasing]"
        } else {
          ""
        }
        out.push("\{e.name}.\{column(c, owners)}\{note}")
      }
    }
  }
  out
}

///|
/// The last characters of a column are his whose the column is.
fn owners_of(
  c : @plan.ColumnPlan,
  e : @plan.EntityPlan,
) -> Array[@plan.OwnerPlan] {
  if c.how is Tail(of, _) && e.column(of) is Some(source) {
    source.owners
  } else {
    c.owners
  }
}

///|
/// There may be rows of `e` from which the way leads to nobody.
fn may_lack(
  entities : Array[@plan.EntityPlan],
  e : @plan.EntityPlan,
  path : @plan.Path,
) -> Bool {
  let mut at = e
  for hop in path.hops {
    if hop.maybe {
      return true
    }
    guard entities.iter().find_first(x => x.name == hop.to) is Some(next) else {
      return false
    }
    at = next
  }
  at.column(path.column) is Some(c) && c.ty.nullable()
}

///|
fn column(c : @plan.ColumnPlan, owners : Array[@plan.OwnerPlan]) -> String {
  let states = if c.how is State(s) { Some(s) } else { None }
  let out = StringBuilder()
  out.write_string(c.name)
  out.write_string(" ")
  out.write_string(
    match states {
      Some(s) => "state \{s.all.join("|")}"
      None => value(c.ty)
    },
  )
  out.write_string(marks(c.ty))
  if states is Some({ erases: [_, ..] as erases, .. }) {
    out.write_string(" erases on \{erases.join("|")}")
  }
  if c.ty.points_to() is Some(to) {
    out.write_string(" -> \{to}")
  }
  if c.ty.bare() is Points(_, why) {
    out.write_string(", MUTABLE because \{why}")
  }
  match c.how {
    Caller(_) => out.write_string(", stamped: who is calling")
    Tail(of, keep) => out.write_string(" = last \{keep} of \{of}")
    _ => ()
  }
  for shared in [false, true] {
    let them = owners
      .filter(o => o.shared == shared)
      .map(o => "\{o.to}(\{o.path.text()})")
    if them is [_, ..] {
      out.write_string(if shared { " shared with " } else { " of " })
      out.write_string(them.join(" and "))
    }
  }
  out.to_string()
}

///|
/// The type as it is stored; `?` says that it may be absent.
fn value(ty : @plan.TypePlan) -> String {
  let absent = if ty.nullable() { "?" } else { "" }
  let secret = if ty.secret() { "secret " } else { "" }
  "\{secret}\{bare(ty)}\{absent}"
}

///|
fn bare(ty : @plan.TypePlan) -> String {
  match ty.bare() {
    Text(least, most) => "text(\{least}..\{most})"
    Int => "int"
    Bool => "bool"
    Time => "time"
    Span => "span"
    Decimal(precision, scale) => "decimal(\{precision}, \{scale})"
    Json => "json"
    Blob => "blob"
    Vector(n) => "vector(\{n})"
    OneOf(all) => "one of \{all.join("|")}"
    Id(_) => "id"
    Points(_, _) => "points"
    List(t) => "list of \{bare(t)}\{if t.nullable() { "?" } else { "" }}"
    Record(cells) =>
      "record(\{cells.map(c => "\{c.0} \{value(c.1)}\{marks(c.1)}").join(", ")})"
    Opt(_) | Edit(_) | Secret(_) | Personal(_, _) | NotPersonal(_, _) =>
      abort("a type without the words around it")
  }
}

///|
fn marks(ty : @plan.TypePlan) -> String {
  if ty.on_record() {
    " personal, on_record"
  } else if ty.personal() {
    " personal"
  } else {
    let why = ty.reasons().filter(r => r.0 == "not_personal").map(r => r.1)
    if why is [] {
      ""
    } else {
      " not personal (\{why.join("; ")})"
    }
  }
}

///|
/// Everybody personal data is held by, with the states that erase them.
fn erased_on(entities : Array[@plan.EntityPlan]) -> Array[String] {
  let people : Array[String] = []
  for e in entities {
    for c in e.columns {
      for o in c.owners {
        if !o.shared && !people.contains(o.to) {
          people.push(o.to)
        }
      }
    }
  }
  people.map(name => {
    let on = []
    for e in entities {
      if e.name == name {
        for c in e.columns {
          if c.how is State(s) {
            on.append(s.erases.map(x => "\{c.name} = \{x}"))
          }
        }
      }
    }
    if on is [] {
      "\{name}: NEVER ERASED by a state   [no state of it erases him: that takes a call to erase]"
    } else {
      "\{name}: \{on.join(", ")}"
    }
  })
}
