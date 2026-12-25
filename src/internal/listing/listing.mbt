///|
/// What is told at the head of the listing, each only where the listing tells of it.
let how_to_read : Array[(@words.Topic, String)] = [
  (
    Personal,
    "personal .. of somebody: his personal data, cleared when he is erased.",
  ),
  (
    OnRecord,
    "personal, on_record: personal data too, erased with him in the same way; besides, every time somebody else sees it, that is put on record, and his own seeing it is not.",
  ),
  (Secret, "secret: handed to its owner only."),
  (
    SecretShared,
    "secret: handed only to its owner and to those it is shared with.",
  ),
  (
    Shared,
    "shared with somebody: he may see it too, and that is not put on record; erasing him does not clear it.",
  ),
  (
    NotPersonal,
    "not personal: the author says that it is not personal data, with the reason in brackets.",
  ),
  (
    ErasedOn,
    "erased on: which state of that person sets off the erasing. NEVER ERASED by a state: none does; if only his state changes, his name and phone are still shown.",
  ),
  (
    Remark,
    "What stands in square brackets is a remark of the kernel, not of the author: not always an error, but somebody should look at each one.",
  ),
]

///|
/// Said of every listing: whoever finds nothing about a column has to know why.
let left_out : String = "Only what follows from the declarations and who is given what is told here. Not told are plain columns and references, the value a column starts with, and which states a row can be born in and where each goes on to: the declarations say that."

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
  let teller = @words.Teller::new()
  let body = [
    ..section("columns", columns(entities, teller)),
    ..section("erased on", erased_on(entities, teller)),
  ]
  let how = how_to_read
    // The one about secrets that nobody else sees would not be true of all.
    .filter(h => {
      teller.told_of(h.0) && !(h.0 is Secret && teller.told_of(SecretShared))
    })
    .map(h => h.1)
  let head = if entities is [] {
    []
  } else {
    ["== how to read this", ..how, left_out]
  }
  [..head, ..body].map(line => "\{@text.one_line(line)}\n").join("")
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
fn columns(
  entities : Array[@plan.EntityPlan],
  teller : @words.Teller,
) -> Array[String] {
  let out = []
  for e in entities {
    for c in e.columns {
      let owners = @words.owners_of(c, e)
      if c.ty.secret() ||
        c.ty.personal() ||
        !c.ty.reasons().is_empty() ||
        c.ty.bare() is OneOf(_) ||
        c.how is (State(_) | Caller(_) | Derived | Tail(_, _)) {
        let note = if c.ty.secret() && owners is [] {
          teller.remark("has no owner: nobody can see it")
        } else if owners
          .iter()
          .any(o => !o.shared && may_lack(entities, e, o.path)) {
          teller.remark("rows that point at nobody are out of reach of erasing")
        } else {
          ""
        }
        out.push("\{e.name}.\{teller.column(c, e)}\{note}")
      }
    }
  }
  out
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
/// Everybody personal data is held by, with the states that erase them.
fn erased_on(
  entities : Array[@plan.EntityPlan],
  teller : @words.Teller,
) -> Array[String] {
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
  if people is [_, ..] {
    teller.note(ErasedOn)
  }
  people.map(name => {
    let on = []
    for e in entities {
      if e.name == name {
        for c in e.columns {
          if c.how is State(s) {
            on.append(s.erases.map(x => "\{c.name} = \{@words.told(x)}"))
          }
        }
      }
    }
    if on is [] {
      "\{name}: NEVER ERASED by a state\{teller.remark("no state of it erases him: that takes a call to erase")}"
    } else {
      "\{name}: \{on.join(", ")}"
    }
  })
}
