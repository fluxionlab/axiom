///|
/// What is told at the head of the listing, each only where the listing tells of it.
let how_to_read : Array[(@words.Topic, String)] = [
  (
    Condition,
    "Every line of a condition has to hold; after any of, one is enough. me is the caller, $x a parameter he gives, now this moment, x1 a row of another table.",
  ),
  (
    Stops,
    "counts while, NO LONGER COUNTS while: whether he may still act in those states. One who no longer counts only sees what is for anyone, as if not signed in, and can do nothing; ALSO ONE WHO NO LONGER COUNTS marks the exceptions.",
  ),
  (
    AlwaysCounts,
    "always counts: this kind of caller is never suspended and never leaves.",
  ),
  (
    Only,
    "only so-and-so: a smaller group within this kind of caller; its condition is printed once, under callers. Whoever does not fit gets the code after else.",
  ),
  (
    Waived,
    "[ALSO ONE WHO NO LONGER COUNTS: codes, because reason]: one who no longer counts normally only sees what is for anyone; this place is an exception, for the codes it names only. still refused: these stay shut out; still only: what has to hold all the same.",
  ),
  (
    IfNone,
    "(if none: no): when that item is none, it does not hold; yes means that it holds all the same. (if a, a.b none: no) says which ones: if any of them is none, that is the answer.",
  ),
  (
    IfErased,
    "(if erased: no): once that person is erased, this does not hold; none or erased means the answer is the same for both.",
  ),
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
    Refusals,
    "The refusal codes are all in the last section, refusals: when each of them is the answer.",
  ),
  (
    Remark,
    "What stands in square brackets is a remark of the kernel, not of the author: not always an error, but somebody should look at each one.",
  ),
]

///|
/// Said of every listing: whoever finds nothing about a column has to know why.
let left_out : String = "Only what follows from the declarations and who is given what is told here. Not told are columns and references that nothing follows from, the value a column starts with, and which states a row can be born in and where each goes on to: the declarations say that."

///|
/// The whole listing. Its order goes by name, not by the order of the declarations or by how they
/// are divided into modules.
pub fn listing(modules : Array[@plan.ModulePlan]) -> String {
  let entities = []
  let interactions : Array[@plan.InteractionPlan] = []
  for m in modules {
    for p in m.parts {
      match p {
        Entity(e) => entities.push(e)
        Interaction(i) => interactions.push(i)
      }
    }
  }
  let teller = @words.Teller::new()
  let callers = interactions.map(i => i.who.layers()).flatten()
  let needed = interactions.map(i => i.who.needed()).flatten()
  let codes = refusals(callers)
  if codes is [_, ..] {
    teller.note(Refusals)
  }
  let body = [
    ..section("callers", kinds(needed, entities, teller)),
    ..section("claims", claims(callers, teller)),
    ..section("columns", columns(entities, callers, teller)),
    ..section("erased on", erased_on(entities, teller)),
    ..section("interactions", interactions.map(i => interaction(i, teller))),
    ..section("refusals", codes),
  ]
  let how = how_to_read
    // The one about secrets that nobody else sees would not be true of all.
    .filter(h => {
      teller.told_of(h.0) && !(h.0 is Secret && teller.told_of(SecretShared))
    })
    .map(h => h.1)
  let head = if body is [] && entities is [] {
    []
  } else {
    ["== how to read this", ..how, left_out]
  }
  [..head, ..body].map(line => "\{@text.one_line(line)}\n").join("")
}

///|
/// Each entry is one line or, with lines of its own below it, several. Entries go by the letters of
/// their first line.
fn section(title : String, entries : Array[Array[String]]) -> Array[String] {
  if entries is [] {
    return []
  }
  let sorted = entries.copy()
  sorted.sort_by((a, b) => by_letters(a[0], b[0]))
  ["== \{title}", ..sorted.flatten()]
}

///|
fn sorted(lines : Array[String]) -> Array[String] {
  let out = lines.copy()
  out.sort_by(by_letters)
  out
}

///|
/// Every kind of caller that is used, once, with the narrower groups that are named somewhere.
fn kinds(
  used : Array[@plan.WhoPlan],
  entities : Array[@plan.EntityPlan],
  teller : @words.Teller,
) -> Array[Array[String]] {
  let kinds : Map[String, @plan.WhoPlan] = Map([])
  let groups : Map[String, Array[String]] = Map([])
  for w in used {
    kinds[w.name] = w
    let lines = groups.get(w.name).unwrap_or([])
    for line in teller.narrowed(w) {
      if !lines.contains(line) {
        lines.push(line)
      }
    }
    groups[w.name] = lines
  }
  kinds
  .values()
  .map(w => {
    let stops = match w.of {
      Some(of) =>
        teller.stops(
          w,
          entities.iter().find_first(e => e.name == of.name).unwrap_or(of),
        )
      None => []
    }
    let mut asks_him = false
    for t in w.live {
      t.cond.walk(x => if x is Mine(_) { asks_him = true })
    }
    let note = if w.kind is Account && !asks_him && stops is [] {
      teller.remark("whether he counts never asks his own row")
    } else {
      ""
    }
    [
      "\{teller.declared(w)}\{note}",
      ..stops,
      ..sorted(groups.get(w.name).unwrap_or([])),
    ]
  })
  .collect()
}

///|
fn claims(
  used : Array[@plan.WhoPlan],
  teller : @words.Teller,
) -> Array[Array[String]] {
  let out : Array[String] = []
  for w in used {
    for t in w.terms() {
      t.cond.walk(x => {
        if x is Claim(name, ty) {
          let line = "\{@words.told(name)} \{teller.typed(ty)}"
          if !out.contains(line) {
            out.push(line)
          }
        }
      })
    }
  }
  out.map(line => [line])
}

///|
fn interaction(
  i : @plan.InteractionPlan,
  teller : @words.Teller,
) -> Array[String] {
  let out = ["\{@words.told(i.name)} <- \{teller.used(i.who)}"]
  if i.appends is [_, ..] {
    out.push("  appends: \{sorted(i.appends.map(e => e.name)).join(", ")}")
  }
  out
}

///|
/// Every code an application answers with, and when. So far these are the ones of its callers.
fn refusals(used : Array[@plan.WhoPlan]) -> Array[Array[String]] {
  let when : Map[String, Array[String]] = Map([])
  let add = (code : String, what : String) => {
    let all = when.get(code).unwrap_or([])
    if !all.contains(what) {
      all.push(what)
    }
    when[code] = all
  }
  for w in used {
    for t in w.live {
      add(t.or_refuse.code, "\{@words.told(w.name)} no longer counts")
    }
    for o in w.only {
      add(
        o.term.or_refuse.code,
        "is \{@words.told(w.name)}, and not \{@words.told(o.name)}",
      )
    }
  }
  when
  .iter()
  .map(kv => {
    match kv.1 {
      [one] => ["\{@words.told(kv.0)}: \{one}"]
      several => ["\{@words.told(kv.0)}:", ..sorted(several).map(x => "  \{x}")]
    }
  })
  .collect()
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
  callers : Array[@plan.WhoPlan],
  teller : @words.Teller,
) -> Array[Array[String]] {
  let out = []
  let people = callers.filter_map(w => w.of.map(e => e.name))
  for e in entities {
    for c in e.columns {
      let owners = @words.owners_of(c, e)
      let points_at = match c.ty.points_to() {
        Some(to) if people.contains(to) &&
          !(c.how is (Caller(_) | Derived | Tail(_, _))) => Some(to)
        _ => None
      }
      if c.ty.secret() ||
        c.ty.personal() ||
        !c.ty.reasons().is_empty() ||
        c.ty.bare() is OneOf(_) ||
        c.how is (State(_) | Caller(_) | Derived | Tail(_, _)) ||
        points_at is Some(_) {
        let note = if points_at is Some(to) {
          teller.remark(
            "points at \{to} and is not stamped: see who fills it in",
          )
        } else if c.ty.secret() && owners is [] {
          teller.remark("has no owner: nobody can see it")
        } else if owners
          .iter()
          .any(o => !o.shared && may_lack(entities, e, o.path)) {
          teller.remark("rows that point at nobody are out of reach of erasing")
        } else {
          ""
        }
        out.push(["\{e.name}.\{teller.column(c, e)}\{note}"])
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
) -> Array[Array[String]] {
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
      [
        "\{name}: NEVER ERASED by a state\{teller.remark("no state of it erases him: that takes a call to erase")}",
      ]
    } else {
      ["\{name}: \{on.join(", ")}"]
    }
  })
}
