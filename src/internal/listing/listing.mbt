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
    "personal data that is reported or answered: it is put down as soon as it comes, and stays while it is not done or was refused. What is of somebody is cleared when he is erased, then too; where he is not found when it comes it is nobody's, and is told of among what is unfinished. Once it is done, what is nobody's is not kept. What another system says of a failure is taken to be of everybody the row is of that it was sent for.",
  ),
  (
    Reported,
    "reported: what is received first is done first, as far as the clocks tell. Two that are received in the same moment, or by two machines whose clocks differ, may be done the other way round; where it matters which happened first, they have to say when, and the rules have to ask that.",
  ),
  (
    ErasedOn,
    "erased on: which state of that person sets off the erasing. NEVER ERASED by a state: none does; if only his state changes, his name and phone are still shown.",
  ),
  (
    Refusals,
    "The codes the application refuses with are all in the last section, refusals: when each of them is the answer. The framework has some of its own, as for what is given in a wrong form, for a version that is no longer the newest, or for nobody signed in; of those only not_found is told.",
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
    [
      "\{@words.told(one.0)}: who has changed what is not kept, \{@words.because(one.1.unwrap_or(""))}",
    ]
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
        Some(why) => ", \{@words.because(why)}"
        // It is personal or secret, and always read then.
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
/// What a pen has said of who is first, and nothing goes by it.
fn decides_nothing(one : @meet.Idle) -> Array[String] {
  let what = if one.rows {
    "the order of its rows that is given by the pen of \{one.pen}"
  } else {
    "its turn from the pen of \{one.pen}"
  }
  let why = if one.no_say {
    "that pen has no say in what it meets others in"
  } else if one.rows {
    "what is done for one of them has no bearing on another"
  } else {
    "it meets nothing that has one from that pen"
  }
  ["\{place([one.rule])}: \{what} decides nothing, for \{why}"]
}

///|
/// A way on which a rule causes itself. How often it goes round nobody can tell from the declarations.
fn comes_back(way : (String, Array[String])) -> Array[String] {
  [
    "\{way.1.join(" > ")}: when \{way.0}, the last of them has been there before. Where it has something to do this time as well, all of it is stopped and nothing is written",
  ]
}

///|
/// Of each row that is named with the version somebody has looked at, the columns that change without making
/// it another version: he is not told that they have.
fn no_new_version(
  interactions : Array[@plan.AskPlan],
  entities : Array[@plan.EntityPlan],
) -> Array[Array[String]] {
  let out = []
  for i in interactions {
    for n in i.named() {
      guard n.item.seen &&
        entities.iter().find_first(e => e.name == n.whose.to) is Some(e) else {
        continue
      }
      let computed = e.columns
        .filter(c => c.how is Derived)
        .map(c => @words.told(c.name))
      if computed is [_, ..] {
        out.push([
          "\{place([i.name, ..n.names])}: he is not told where only \{sorted(computed).join(", ")} of the \{e.name} changed since he looked at it, for the framework computes that",
        ])
      }
    }
  }
  out
}

///|
/// What nothing is done about when it comes later: rows that would have belonged to those a rule has gone
/// through, and answers that find their row gone on.
fn comes_later(modules : Array[@plan.ModulePlan]) -> Array[Array[String]] {
  let program = @check.declared_in(modules)
  let out = []
  let because = (why : String?) => {
    match why {
      Some(why) => ", \{@words.because(why)}"
      // Nothing was said of it at all.
      None => ""
    }
  }
  let add = (line : String) => if !out.contains([line]) { out.push([line]) }
  for c in program.caused() {
    guard c.step.host is Each(each) else { continue }
    let why = match each.shut {
      Closed(_, _) => continue
      StillOpen(why) => Some(why)
      Unsaid => None
    }
    add(
      "\{place([c.step.name])}: a \{c.step.entity} may come in once all is done, and nothing is done to it\{because(why)}",
    )
  }
  for p in program.processes {
    let why = match p.late {
      Rules(..) => continue
      OnlyRecorded(why) => Some(why)
      Unsaid => None
    }
    add(
      "\{@words.told(p.name)}: an answer that comes when another rule has taken the \{p.entity} on is only kept, for somebody to look at\{because(why)}",
    )
  }
  out
}

///|
/// A rule that finds its row by a column which it changes itself. Where one dispatch causes it many times, nobody can
/// look for all the rows at once: which one the second is about is told only once the first has been done.
fn one_by_one(modules : Array[@plan.ModulePlan]) -> Array[Array[String]] {
  let program = @check.declared_in(modules)
  let out = []
  for c in program.caused() {
    // What somebody asks for has one turn. Where no order is said, nobody finds what another has changed.
    guard !(c.step.turns is []) && !(c.ask is Some(_) && c.step.host is At(_)) else {
      continue
    }
    let by = program
      .finds_by_what_it_changes(c.step)
      .map(x => "\{@words.told(x.0)}.\{@words.told(x.1)}")
    guard by is [_, ..] else { continue }
    let by = by.join(", ")
    let line = [
      "\{place([c.step.name])}: it finds its \{c.step.entity} by \{by} and changes that as well, so that of many turns in one dispatch each has to look for its row by itself, and takes statements of its own",
      "  to have all of them done at once, let it only find the \{c.step.entity} and make a row that names it, and let that row's birth cause the change, found by its id; each then finds its row by what stood in \{by} before any of them",
    ]
    if !out.contains(line) {
      out.push(line)
    }
  }
  out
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
  let answers = []
  for m in modules {
    for p in m.parts {
      match p {
        Entity(e, l) => {
          entities.push(e)
          limits.push(l)
        }
        Interaction(i) => interactions.push(i)
        // The rest of it is told of below, as what is not told yet.
        Process(p) => answers.push((p.name, p.receipt))
        Timer(_) | Setting(_) | Unfinished(_) | Query(_) | Wait(_) => ()
      }
    }
  }
  let reports = interactions
    .filter(i => i.once is Some(Reported(_, ..)))
    .map(i => (i.name, i.items))
  let teller = @words.Teller::new()
  let written = @plan.all_written(modules)
  let callers = interactions.map(i => i.who.layers()).flatten()
  let codes = refusals(written.refusals, interactions)
  if codes is [_, ..] {
    teller.note(Refusals)
  }
  if reports is [_, ..] {
    teller.note(Reported)
  }
  let body = [
    ..section("callers", kinds(written.callers, entities, teller)),
    ..section("claims", claims(written.expressions, teller)),
    ..section("columns", columns(entities, callers, teller)),
    ..section(
      "rows nobody writes, there as long as others are",
      projected(entities, teller),
    ),
    ..section("rows that never overlap", never_overlap(limits, teller)),
    ..section(
      "personal data that is reported, and whose it is",
      data_told(entities, reports, teller),
    ),
    ..section(
      "personal data that is answered, and whose it is",
      data_told(entities, answers, teller),
    ),
    ..section(
      "erased on",
      erased_on(
        entities,
        [..reports, ..answers],
        teller,
        @check.declared_in(modules),
      ),
    ),
    ..section("anyone's rows, by who may name them", anyones(interactions)),
    ..section(
      "interactions",
      interactions.map(i => interaction(i, entities, limits, teller)),
    ),
    ..section("refusals", codes),
    ..section("rows of which no record is kept", unrecorded(modules)),
    ..section("read when it is sent", read_anew(modules)),
    ..section("what is no new version", no_new_version(interactions, entities)),
    ..section("what may still come later", comes_later(modules)),
    ..section("rules that have their turns one by one", one_by_one(modules)),
    ..section(
      "rules of which the ids may tell which is first",
      judged.map_or([], j => j.ties.map(told_by_ids)),
    ),
    ..section(
      "said of who is first, and decides nothing",
      judged.map_or([], j => j.idle.map(decides_nothing)),
    ),
    ..section(
      "said to go by what was there before, and nobody changes it",
      judged.map_or([], j => {
        j.as_read_idle.map(one => {
          ["\{place([one.0])}: \{one.1.text()} (as_read)"]
        })
      }),
    ),
    ..section(
      "made in one state or another, and whoever asks is not told in which",
      state_untold(modules),
    ),
    ..section(
      "shown of another row, whatever the policies over there say",
      shown_there(written.policies),
    ),
    ..section("let through, and why", let_through(written.let_through)),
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
  written : Array[@plan.WrittenPlan],
  teller : @words.Teller,
) -> Array[Array[String]] {
  let out : Array[String] = []
  for one in written {
    one.ast.walk(x => {
      if x is Claim(name, ty) {
        let line = "\{@words.told(name)} \{teller.typed(ty)}"
        if !out.contains(line) {
          out.push(line)
        }
      }
    })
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
/// Where something is written down. A rule goes by the name of what it belongs to and its number there.
fn place(names : Array[String]) -> String {
  match names {
    [] => ""
    [name] =>
      match name.split("#").collect() {
        [of, number] if number.iter().all(c => c is ('0'..<='9')) =>
          "\{@words.told(of.to_owned())}#\{number}"
        _ => @words.told(name)
      }
    [name, .. items] => "\{@words.told(name)}.\{@words.item(items.to_owned())}"
  }
}

///|
/// Which of the states, told as in the columns.
fn while_in(states : (String, Array[String])?) -> String {
  match states {
    Some((column, states)) =>
      ", while \{column} = \{states.map(@words.told).join(" or ")}"
    None => ""
  }
}

///|
/// When a code is the answer. A new reason does not compile until it is told here.
fn when_refused(r : @plan.RefusedPlan) -> String {
  let at = place(r.at)
  match r.why {
    NotCounted => "\{at} no longer counts"
    NoRowOfHis =>
      "\{at} has no row any more, or it leads to somebody else; also where the code is let through"
    NotOf(group) => "is \{at}, and not \{@words.told(group)}"
    NotThere => "\{at}: there is no such row"
    GivenUnfit => "\{at}: what is given does not hold together"
    Needed(entity) => "\{at}: what is needed of a \{entity} does not hold"
    Decided => "\{at}: its decision says so"
    Taken(columns, states) =>
      "another \{at} has the same \{columns.join(", ")}\{while_in(states)}"
    PairOfOne(columns) =>
      "a \{at} has the same twice in \{columns.join(" and ")}"
    Gate(column, state) =>
      "a \{at} comes into \{column} = \{@words.told(state)} without what that takes"
    RowUnfit => "a \{at} would be as none may be"
    Overlaps(columns) =>
      "a \{at} overlaps with another of the same \{columns.join(", ")}"
    RuleSays => "\{at}: the rule says so"
    NoAnchor(entity) => "\{at}: the \{entity} whose rows are meant is not there"
    NoneOf(entity) => "\{at}: there is no \{entity} to do it to"
    NotIn(column, from) =>
      "\{at}: \{column} is not \{from.map(@words.told).join(" or ")}"
    Shut(entity) => "\{at}: a \{entity} comes in where none may any more"
  }
}

///|
/// Every code of the application, and when it is the answer; and of those of the kernel the one that tells
/// of a row that somebody names.
fn refusals(
  written : Array[@plan.RefusedPlan],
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
  written.each(r => add(r.code, when_refused(r)))
  for i in interactions {
    for n in i.named() {
      guard n.whose.looks() else { continue }
      let at = "\{@words.told(i.name)}.\{@words.item(n.names)}"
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
      let owners = c.owners
      let points_at = match c.ty.points_to() {
        Some(to) if people.contains(to) && !(c.how is (Caller(_) | Derived)) =>
          Some(to)
        _ => None
      }
      if c.ty.secret() ||
        c.ty.personal() ||
        !c.ty.reasons().is_empty() ||
        c.ty.bare() is OneOf(_) ||
        c.how is (State(_) | Caller(_) | Derived) ||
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
        out.push(["\{e.name}.\{teller.column(c)}\{note}"])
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
/// The personal data another system tells, or a task of the application, of its own accord or when it is asked: it is
/// put down before anything is done about it, and stays where it is refused.
fn data_told(
  entities : Array[@plan.EntityPlan],
  told : Array[(String, Array[@plan.ItemPlan])],
  teller : @words.Teller,
) -> Array[Array[String]] {
  let out = []
  for one in told {
    let (name, items) = one
    for item in items {
      guard item.ty.any_personal() else { continue }
      let whose = match (item.owners.filter(o => !o.shared), item.holder) {
        ([o, ..], _) => {
          let note = if may_name_nobody(entities, one, o.path) {
            teller.remark(
              "where that is nobody, erasing does not reach it before it is done or closed",
            )
          } else {
            ""
          }
          "of \{o.to}(\{o.path.text()})\{note}"
        }
        (_, Some(h)) =>
          "of the \{h.to} whose \{h.by.map(b => "\{b.0} is \{b.1}").join(" and ")}"
        // It is not opened so.
        _ => continue
      }
      teller.note(PutDown)
      out.push(["\{@words.told(name)}.\{@words.told(item.name)}: \{whose}"])
    }
  }
  out
}

///|
/// The way to him begins among these items, or in the row that was sent for, and may lead to nobody.
fn may_name_nobody(
  entities : Array[@plan.EntityPlan],
  told : (String, Array[@plan.ItemPlan]),
  path : @plan.Path,
) -> Bool {
  let entity = (name : String) => {
    entities.iter().find_first(e => e.name == name)
  }
  if path.from != told.0 {
    return entity(path.from) is Some(e) && may_lack(entities, e, path)
  }
  match path.hops {
    [] =>
      told.1.iter().find_first(i => i.name == path.column) is Some(i) &&
      i.ty.nullable()
    [first, .. rest] =>
      first.maybe ||
      (
        entity(first.to) is Some(e) &&
        may_lack(entities, e, { ..path, from: first.to, hops: rest.to_owned(), })
      )
  }
}

///|
/// Everybody personal data is held by, with the states that erase them, and whether any rule brings one there.
fn erased_on(
  entities : Array[@plan.EntityPlan],
  told : Array[(String, Array[@plan.ItemPlan])],
  teller : @words.Teller,
  program : @plan.Program,
) -> Array[Array[String]] {
  let people : Array[String] = []
  for one in told {
    for item in one.1 {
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
  let moved = []
  program.steps(step => {
    for one in step.branches() {
      guard one.1 is Apply(effects) else { continue }
      for effect in effects {
        if effect is Moves(column~, to~, ..) {
          moved.push((step.entity, column, to))
        }
      }
    }
  })
  people.map(name => {
    let on = []
    let mut brought = false
    for e in entities {
      if e.name == name {
        for c in e.columns {
          if c.how is State(s) {
            for x in s.erases {
              on.push("\{c.name} = \{@words.told(x)}")
              brought = brought || moved.contains((name, c.name, x))
            }
          }
        }
      }
    }
    if on is [] {
      [
        "\{name}: NEVER ERASED by a state\{teller.remark("no state of it erases him, so nothing does")}",
      ]
    } else {
      let note = if brought {
        ""
      } else {
        teller.remark("no rule brings one there, so nothing does")
      }
      ["\{name}: \{on.join(", ")}\{note}"]
    }
  })
}

///|
fn projected(
  entities : Array[@plan.EntityPlan],
  teller : @words.Teller,
) -> Array[Array[String]] {
  entities.filter_map(e => {
    guard e.projects is Some({ by: Alike(pairs), .. } as d) else { return None }
    let same = pairs.map(p => {
      if p.0 == p.1 {
        p.0
      } else {
        "\{p.1} (there \{p.0})"
      }
    })
    let which = match d.where_ {
      Lit(Bool(true)) => ""
      cond => " of which \{teller.expr(cond)}"
    }
    Some([
      "\{e.name}: one for all \{d.source} with the same \{same.join(", ")}, as long as there is one\{which}; \{d.column} is how many there are",
    ])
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
