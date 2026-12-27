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
  (
    Anyones,
    "anyone's: any id is taken, whoever it belongs to. A query still only gives what he can see; in an interaction it is up to the rules that follow to stop him.",
  ),
  (
    HisOwn,
    "his own: if the row named is not his, the answer is not_found, the same as when there is no such row.",
  ),
  (FoundBy, "found by: looked up by these columns, not by id."),
  (
    Locks,
    "locks: the rows locked while checking whether it is his own, held until the commit.",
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
    Overlap,
    "rows that never overlap: each lasts from the one up to the other, which is no part of it; without the first it began before everything, without the second it never ends. One without a value in what is to be the same is in nobody's way. One that ends before it begins is refused with the same code. Whoever writes such rows with the same values does it one after the other.",
  ),
  (
    PutDown,
    "personal data that is reported: it is put down as soon as it comes, and stays while it is not done or was refused. What is of somebody is cleared when he is erased, then too; where he is not found when it comes it is nobody's, and is told of among what is unfinished. Once it is done, what is nobody's is not kept.",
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
fn unbuilt(modules : Array[@plan.ModulePlan]) -> Array[String] {
  let out = []
  for m in modules {
    for one in m.unbuilt() {
      let line = "\{@words.told(one.0)}: \{one.1}"
      if !out.contains(line) {
        out.push(line)
      }
    }
  }
  out
}

///|
/// Those that switch off the record of what becomes of their rows.
fn unrecorded(modules : Array[@plan.ModulePlan]) -> Array[Array[String]] {
  modules
  .map(m => m.unrecorded)
  .flatten()
  .map(one => {
    let why = match one.1 {
      Some(why) => "because \{@text.quoted(why)}"
      None => "and NO REASON is given"
    }
    ["\{@words.told(one.0)}: who has changed what is not kept, \{why}"]
  })
}

///|
/// What a process does not keep with a request, but reads when it sends it: whoever sees it here knows that
/// a second attempt may tell the other side something else.
fn read_anew(modules : Array[@plan.ModulePlan]) -> Array[Array[String]] {
  let program = @check.declared_in(modules)
  let hidden = program.hidden()
  let out = []
  for p in program.processes {
    for one in p.sends {
      guard hidden.read_anew(one) else { continue }
      let why = match one.anew {
        Some(why) => ", because \{@text.quoted(why)}"
        None => ""
      }
      out.push([
        "\{@words.told(p.name)}, \{@words.told(one.name)}: read when it is sent, at each attempt, so two attempts may differ\{why}",
      ])
    }
  }
  out
}

///|
/// Two of one place, which may be alike in all that the order goes by.
fn told_by_ids(one : @meet.Meeting) -> Array[String] {
  ["\{one.who()}: \{one.text()}"]
}

///|
/// A way on which a rule causes itself again. How often it goes round nobody can tell from the declarations.
fn comes_back(way : (String, Array[String])) -> Array[String] {
  [
    "\{way.1.join(" > ")}: when \{way.0}, the last of them has been there before. It is done the second time as well, and where it comes back once more all of it is stopped and nothing is written",
  ]
}

///|
/// The whole listing. Its order goes by name, not by the order of the declarations or by how they
/// are divided into modules. `judged`: what the check comes to of which rule is first; none where the declarations have
/// other mistakes, for it is not asked then.
pub fn listing(
  modules : Array[@plan.ModulePlan],
  judged~ : @meet.Judged?,
) -> String {
  let entities = []
  let limits : Array[@plan.LimitsPlan] = []
  let interactions : Array[@plan.AskPlan] = []
  for m in modules {
    for p in m.parts {
      match p {
        Entity(e, l) => {
          entities.push(e)
          limits.push(l)
        }
        Interaction(i) => interactions.push(i)
        // Told of below, as what is not told yet.
        Process(_)
        | Timer(_)
        | Setting(_)
        | Unfinished(_)
        | Query(_)
        | Wait(_)
        | Contact(_) => ()
      }
    }
  }
  let teller = @words.Teller::new()
  let callers = interactions.map(i => i.who.layers()).flatten()
  let needed = interactions.map(i => i.needed()).flatten()
  let codes = refusals(callers, interactions)
  if codes is [_, ..] {
    teller.note(Refusals)
  }
  let body = [
    ..section("callers", kinds(needed, entities, teller)),
    ..section("claims", claims(callers, interactions, teller)),
    ..section("columns", columns(entities, callers, teller)),
    ..section("rows that never overlap", never_overlap(limits, teller)),
    ..section(
      "personal data that is reported, and whose it is",
      reported_data(interactions, teller),
    ),
    ..section("erased on", erased_on(entities, interactions, teller)),
    ..section("anyone's rows, by who may name them", anyones(interactions)),
    ..section(
      "interactions",
      interactions.map(i => interaction(i, entities, limits, teller)),
    ),
    ..section("refusals", codes),
    ..section("rows of which no record is kept", unrecorded(modules)),
    ..section("read when it is sent", read_anew(modules)),
    ..section(
      "rules of which the ids may tell which is first",
      judged.map_or([], j => j.ties.map(told_by_ids)),
    ),
    ..section(
      "rules that come back to themselves",
      judged.map_or([], j => j.round.map(comes_back)),
    ),
    ..section(
      "declared, and NOT TOLD HERE YET",
      unbuilt(modules).map(line => [line]),
    ),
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
  sorted.sort_by((a, b) => @plan.by_letters(a[0], b[0]))
  ["== \{title}", ..sorted.flatten()]
}

///|
fn sorted(lines : Array[String]) -> Array[String] {
  let out = lines.copy()
  out.sort_by(@plan.by_letters)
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
  interactions : Array[@plan.AskPlan],
  teller : @words.Teller,
) -> Array[Array[String]] {
  let out : Array[String] = []
  let look = (x : @plan.Ast) => {
    if x is Claim(name, ty) {
      let line = "\{@words.told(name)} \{teller.typed(ty)}"
      if !out.contains(line) {
        out.push(line)
      }
    }
  }
  for w in used {
    w.terms().each(t => t.cond.walk(look))
  }
  for i in interactions {
    for n in i.named() {
      n.whose.ways().each(way => way.1.walk(look))
    }
  }
  out.map(line => [line])
}

///|
/// The items that take anybody's row, together under who may give them.
fn anyones(interactions : Array[@plan.AskPlan]) -> Array[Array[String]] {
  let by : Map[String, Array[String]] = Map([])
  for i in interactions {
    for n in i.named() {
      if n.whose.by is Anyones && i.who.kind is Account {
        let lines = by.get(i.who.name).unwrap_or([])
        lines.push(
          "  \{@words.told(i.name)}.\{@words.item(n.names)}: \{n.whose.to}",
        )
        by[i.who.name] = lines
      }
    }
  }
  by.iter().map(kv => ["\{@words.told(kv.0)}:", ..sorted(kv.1)]).collect()
}

///|
fn interaction(
  i : @plan.AskPlan,
  entities : Array[@plan.EntityPlan],
  limits : Array[@plan.LimitsPlan],
  teller : @words.Teller,
) -> Array[String] {
  let out = ["\{@words.told(i.name)} <- \{teller.used(i.who)}"]
  for n in i.named() {
    out.append(
      teller.named(n, name => entities.iter().find_first(e => e.name == name), name => {
        limits.iter().find_first(l => l.entity == name).map_or([], l => l.keys)
      }),
    )
  }
  if i.appends is [_, ..] {
    out.push("  appends: \{sorted(i.appends).join(", ")}")
  }
  out
}

///|
/// Every code an application answers with, and when.
fn refusals(
  used : Array[@plan.WhoPlan],
  interactions : Array[@plan.AskPlan],
) -> Array[Array[String]] {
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
  for i in interactions {
    for n in i.named() {
      let at = "\{@words.told(i.name)}.\{@words.item(n.names)}"
      if n.whose.looks() {
        let not_so = match n.whose.by {
          Anyones => "it does not meet what is asked of a named row"
          His(_) => "it is not his own"
          Code(_, _, _) => "the code is wrong"
        }
        add(
          "not_found",
          "\{at}: there is no such row, or \{not_so}; the answer is the same for both",
        )
      }
      if n.item.missing is Some(r) {
        add(r.code, "\{at}: there is no such row")
      }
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
/// The personal data another system tells, or a task of the application: it is put down before anything
/// is done about it, and stays where it is refused.
fn reported_data(
  interactions : Array[@plan.AskPlan],
  teller : @words.Teller,
) -> Array[Array[String]] {
  let out = []
  for i in interactions {
    guard i.once is Some(Reported(_, ..)) else { continue }
    for item in i.items {
      guard item.ty.any_personal() else { continue }
      teller.note(PutDown)
      let whose = match (item.owners.filter(o => !o.shared), item.holder) {
        ([o, ..], _) => "of \{o.to}(\{o.path.text()})"
        (_, Some(h)) =>
          "of the \{h.to} whose \{h.by.map(b => "\{b.0} is \{b.1}").join(" and ")}"
        _ =>
          "NOBODY'S\{teller.remark("nobody says whose it is: while it is not done, erasing somebody does not reach it, and it is told of among what is unfinished until it is closed (held_by, held_by_one)")}"
      }
      out.push(["\{@words.told(i.name)}.\{@words.told(item.name)}: \{whose}"])
    }
  }
  out
}

///|
/// Everybody personal data is held by, with the states that erase them.
fn erased_on(
  entities : Array[@plan.EntityPlan],
  interactions : Array[@plan.AskPlan],
  teller : @words.Teller,
) -> Array[Array[String]] {
  let people : Array[String] = []
  for i in interactions {
    guard i.once is Some(Reported(_, ..)) else { continue }
    for item in i.items {
      for
        name in [
          ..item.owners.filter(o => !o.shared).map(o => o.to),
          ..item.holder.map_or([], h => [h.to]),
        ] {
        if !people.contains(name) {
          people.push(name)
        }
      }
    }
  }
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

///|
/// Which rows never overlap, each with what whoever would make them is answered.
fn never_overlap(
  limits : Array[@plan.LimitsPlan],
  teller : @words.Teller,
) -> Array[Array[String]] {
  let out = []
  for l in limits {
    for a in l.aparts {
      teller.note(Overlap)
      let counts = match a.while_ {
        Some((column, states)) =>
          ", while \{column} = \{states.map(@words.told).join(" or ")}"
        None => ""
      }
      out.push([
        "\{l.entity}: from \{a.from} to \{a.until}, no two with the same \{a.columns.join(", ")}\{counts}, else \{@words.told(a.or_refuse.code)}",
      ])
    }
  }
  out
}
