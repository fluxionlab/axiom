///|
/// What can be told from the entities alone.
let declared : Array[Rule] = [
  // ---- states
  {
    id: "C1.stored_twice",
    code: "C1",
    run: states((_, s) => {
      again(s.all, names=false).map(x => {
        "two states are both stored as \{told(x)}: give each a text of its own"
      })
    }),
  },
  {
    id: "C1.no_birth",
    code: "C1",
    run: states((_, s) => {
      if s.born is [] {
        ["there is no state to be born in: name at least one in born="]
      } else {
        []
      }
    }),
  },
  {
    id: "C1.not_listed",
    code: "C1",
    run: states((_, s) => {
      s
      .unlisted()
      .map(x => "it can come to state \{told(x)}, which all= does not list")
    }),
  },
  {
    id: "C1.not_reached",
    code: "C1",
    run: states((_, s) => {
      let there = s.reachable()
      // Without a first state none is reached, and where one that is not listed goes on to is not
      // known. Either is told by itself.
      if s.born is [] || !(s.unlisted() is []) {
        []
      } else {
        s.all
        .filter(x => !there.contains(x))
        .map(x => "nothing leads to state \{told(x)}")
      }
    }),
  },
  // ---- names and types
  {
    id: "C2.entity_name_twice",
    code: "C2",
    run: w => {
      again(w.entities.map(e => e.name), names=true).map(x => {
        (x, "two entities have this name, capitals aside: rename one")
      })
    },
  },
  {
    id: "C2.entity_unlisted",
    code: "C2",
    run: w => {
      let by : Map[String, Array[String]] = Map([])
      let used = (name : String, user : String) => {
        if !w.by_name.contains(name) {
          let users = by.get(name).unwrap_or([])
          if !users.contains(user) {
            users.push(user)
          }
          by[name] = users
        }
      }
      for who in w.used {
        if who.of is Some(e) {
          used(e.name, who.name)
        }
      }
      w.in_hand.each(x => used(x.1.name, x.0))
      for x in w.items {
        let (act, p) = x
        p.item.ty.targets().each(to => used(to, "\{act}.\{p.at}"))
      }
      for p in w.places {
        for row in [p.host, p.event, p.line] {
          if row is Entity(name) {
            used(name, p.at)
          }
        }
        p.ast.walk(x => {
          match x {
            Beside({ entity, .. }) | HowMany({ entity, .. }) =>
              used(entity, p.at)
            _ => ()
          }
        })
      }
      for e in w.entities {
        for c in e.columns {
          let user = "\{e.name}.\{c.name}"
          c.ty.targets().each(to => used(to, user))
          for o in c.owners {
            o.path.hops.each(h => used(h.to, user))
            used(o.to, user)
          }
        }
      }
      by
      .iter()
      .map(u => {
        (
          u.0,
          "this entity is in no module, and is used by \{u.1.join(", ")}: list its part in one",
        )
      })
      .collect()
    },
  },
  {
    id: "C2.column_id",
    code: "C2",
    run: columns((_, _, c) => {
      if c.name.to_lower() == "id" {
        ["every row has an id already: give the column another name"]
      } else {
        []
      }
    }),
  },
  {
    id: "C2.name_letters",
    code: "C2",
    run: names(name => {
      if name.iter().next() is Some('a'..<='z' | 'A'..<='Z') &&
        name.iter().all(c => c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '_')) {
        None
      } else {
        Some(
          "will not do as a name: letters, digits and _ only, a letter first",
        )
      }
    }),
  },
  {
    // PostgreSQL cuts a longer one off without a word.
    id: "C2.name_length",
    code: "C2",
    run: names(name => {
      if name.length() > 63 {
        Some("the name is longer than 63 characters")
      } else {
        None
      }
    }),
  },
  {
    id: "C2.column_twice",
    code: "C2",
    run: w => {
      w.entities
      .map(e => {
        again(e.columns.map(c => c.name), names=true).map(x => {
          (
            "\{e.name}.\{x}",
            "two columns have this name, capitals aside: rename one",
          )
        })
      })
      .flatten()
    },
  },
  {
    id: "C2.optional_twice",
    code: "C2",
    run: columns((_, _, c) => {
      if c.ty.optional_twice() {
        [
          "is optional twice, and an empty value inside could not be told from none: write opt once",
        ]
      } else {
        []
      }
    }),
  },
  {
    id: "C2.edit_in_column",
    code: "C2",
    run: inside(payload=false, t => {
      if t is Edit(_) {
        Some(
          "edit(..) is what a payload says of a column: a column and a claim hold the value itself",
        )
      } else {
        None
      }
    }),
  },
  {
    id: "C2.secret_of_none",
    code: "C2",
    run: inside(t => {
      if t is Secret(_) && t.secret_of_none() {
        Some(
          "a secret that may be empty is written opt(secret(..)): of secret(opt(..)) no rule could empty it",
        )
      } else {
        None
      }
    }),
  },
  { id: "C2.no_text", code: "C2", run: inside(no_text), },
  { id: "C2.no_decimal", code: "C2", run: inside(no_decimal), },
  { id: "C2.no_vector", code: "C2", run: inside(no_vector), },
  {
    // The states of a column are told by C1.
    id: "C2.no_choice",
    code: "C2",
    run: inside(no_choice),
  },
  {
    id: "C2.choice_twice",
    code: "C2",
    run: inside(t => {
      if t is OneOf(all) && again(all, names=false) is [x, ..] {
        Some(
          "two choices are both stored as \{told(x)}: give each a text of its own",
        )
      } else {
        None
      }
    }),
  },
  {
    id: "C2.choice_text",
    code: "C2",
    run: w => {
      let out = []
      let look = (at : String, ty : @plan.TypePlan, more : Array[String]) => {
        let all = more.copy()
        ty.walk(t => if t is OneOf(texts) { all.append(texts) })
        for x in all {
          let what = "a value of it is stored as \{@text.quoted(x)}: write text that is seen, in one line and without control characters"
          if !@text.is_plain(x) && !out.contains((at, what)) {
            out.push((at, what))
          }
        }
      }
      for e in w.entities {
        for c in e.columns {
          let states = if c.how is State(s) {
            [..s.born, ..s.next.map(edge => edge.1).flatten()]
          } else {
            []
          }
          look("\{e.name}.\{c.name}", c.ty, states)
        }
      }
      out
    },
  },
  {
    id: "C2.starts",
    code: "C2",
    run: columns((_, _, c) => {
      // Where no value fits, that is told by itself.
      if c.how is Kept(Err(why)) && !takes_nothing(c.ty) {
        ["starts= is a value the column does not take: it takes \{why}"]
      } else {
        []
      }
    }),
  },
  {
    id: "C2.not_a_reference",
    code: "C2",
    run: owners((w, e, _, o) => {
      w
      .steps(e, o)
      .filter(s => {
        !(s.found is Some(c) && c.ty.points_to() is Some(to) && to == s.to)
      })
      .map(s => "\{s.of}.\{s.name} is not a column that points at \{s.to}")
    }),
  },
  {
    // The marks of the column in hand let it through; the column in the module is another one.
    id: "C2.column_differs",
    code: "C2",
    run: owners((w, e, _, o) => {
      w
      .steps(e, o)
      // Where the last step is said to be written once, it may change; none before it may.
      .filter(s => !(o.once && s.last) && s.found is Some(c) && !settled(c))
      .map(s => {
        "\{s.of}.\{s.name} is not as declared in its module: the type, the marks or the owner differ"
      })
    }),
  },
  // ---- whose the data are
  {
    id: "C18.marks_not_outermost",
    code: "C18",
    run: columns((_, _, c) => {
      if c.ty.personal_inside() && !(c.how is Derived && c.ty.personal_apart()) {
        ["personal and on_record go on the outside, as in personal(opt(text))"]
      } else {
        []
      }
    }),
  },
  {
    id: "C18.no_owner",
    code: "C18",
    run: columns((w, e, c) => {
      if w.unheld(e, c) {
        ["is personal: say whose it is (held_by), or erasing will not find it"]
      } else {
        []
      }
    }),
  },
  {
    id: "C18.answer_no_owner",
    code: "C18",
    run: answered_items((p, i) => {
      if i.nobodys() {
        [
          "is personal, and an answer is kept until it is done, and longer where it cannot be done: say whose it is, or erasing will not find it there. Where the answer names him, receipt=c => .. c.held_by(c.col(..), who); where the \{p.entity} it was sent for does, c.held_by_host(c.col(..), its reference to him); where that \{p.entity} is he, c.held_by_itself(c.col(..))",
        ]
      } else {
        []
      }
    }),
  },
  {
    id: "C18.report_no_owner",
    code: "C18",
    run: told_items((ask, i) => {
      if ask.once is Some(Reported(_, ..)) && i.nobodys() {
        [
          "is personal, and what is reported is kept until it is done, and longer where it cannot be done: say whose it is, or erasing will not find it there. Where an item names him, or a row he is told by, i.held_by(i.arg(..), who); where only a key of his is told, i.held_by_one(i.arg(..), who, by=x => [..])",
        ]
      } else {
        []
      }
    }),
  },
  {
    id: "C18.personal_inside",
    code: "C18",
    run: columns((_, _, c) => {
      if c.ty.holds_personal() {
        [
          "holds personal data inside, and the column as a whole is not marked: write personal(the whole type), and say whose it is with held_by",
        ]
      } else {
        []
      }
    }),
  },
  {
    id: "C18.held_by_twice",
    code: "C18",
    run: columns((_, _, c) => {
      if c.owners.iter().filter(o => !o.shared).count() > 1 {
        [
          "held_by is written twice. It is of one person, and is erased with that person; for others who may see it write shared_with",
        ]
      } else {
        []
      }
    }),
  },
  {
    id: "C18.item_held_twice",
    code: "C18",
    run: told_items((_, i) => {
      let owners = i.owners.iter().filter(o => !o.shared).count()
      if owners > 1 || (owners == 1 && i.holder is Some(_)) {
        [
          "is said to be of two people. It is of one, and is erased with that person: keep one of held_by and held_by_one",
        ]
      } else {
        []
      }
    }),
  },
  {
    // Each event keeps the settings that were asked for.
    id: "C18.setting",
    code: "C18",
    run: w => {
      w.program.settings
      .filter(s => s.ty.any_personal())
      .map(s => {
        (
          "the setting \{s.name}",
          "is personal, and a setting is nobody's: every event that goes by it would keep it, and erasing would not find it there. Keep it in a column of whomever it is of, or write not_personal(.., why=..)",
        )
      })
    },
  },
  {
    id: "C18.answer_held_twice",
    code: "C18",
    run: answered_items((_, i) => {
      if i.owners.iter().filter(o => !o.shared).count() > 1 {
        [
          "is said to be of two people. It is of one, and is erased with that person: keep one of held_by, held_by_host and held_by_itself",
        ]
      } else {
        []
      }
    }),
  },
  {
    id: "C18.nothing_personal_in_item",
    code: "C18",
    run: w => {
      let say = (i : @plan.ItemPlan) => {
        if (i.owners is [_, ..] || i.holder is Some(_)) && !i.ty.any_personal() {
          [
            "is said to be somebody's, and nothing in it is personal: write personal(..), or take held_by away",
          ]
        } else {
          []
        }
      }
      [..told_items((_, i) => say(i))(w), ..answered_items((_, i) => say(i))(w)]
    },
  },
  {
    id: "C18.found_and_not_reported",
    code: "C18",
    run: told_items((ask, i) => {
      if i.holder is Some(_) && !(ask.once is Some(Reported(_, ..))) {
        [
          "says by which key whoever it is of is found (held_by_one), and that is asked of what is kept before it is done: write once=reported(..), or let the payload name him and write held_by",
        ]
      } else {
        []
      }
    }),
  },
  {
    id: "C18.shared_with_derived",
    code: "C18",
    run: owners((w, e, _, o) => {
      if !o.once {
        return []
      }
      w
      .steps(e, o)
      .filter(s => s.last && s.found is Some({ how: Derived, .. }))
      .map(s => {
        "shared_with goes by \{s.of}.\{s.name}, which is derived and changes along with other rows: several people in turn would see it, and none on record. Only one fixed at birth will do, or one written once (written_once)"
      })
    }),
  },
  {
    id: "C18.shared_with_secret",
    code: "C18",
    run: owners((w, e, c, o) => {
      if !(o.once && c.ty.secret()) {
        return []
      }
      w
      .steps(e, o)
      .filter(s => s.last && s.found is Some({ how: Mutable | Kept(_), .. }))
      .map(s => {
        "is secret, so shared_with only takes a reference fixed at birth, and \{s.of}.\{s.name} may change"
      })
    }),
  },
  {
    id: "C18.shared_with_mutable",
    code: "C18",
    run: owners((w, e, c, o) => {
      if !o.once || c.ty.secret() {
        return []
      }
      w
      .steps(e, o)
      .filter(s => {
        s.last &&
        (match s.found {
          Some({ how: Mutable, ty, .. }) => !ty.nullable()
          Some({ how: Kept(starts), .. }) => !(starts is Ok(Null))
          _ => false
        })
      })
      .map(s => {
        "shared_with goes by \{s.of}.\{s.name}, which may change. Only one written once will do: optional, and none at birth"
      })
    }),
  },
  // ---- erasing
  {
    id: "C18.erases_no_state",
    code: "C18",
    run: states((_, s) => {
      if s.said_erases && s.erases is [] {
        ["erases names no state: write one that can be reached"]
      } else {
        []
      }
    }),
  },
  {
    id: "C18.erases_unreachable",
    code: "C18",
    run: states((_, s) => {
      let there = s.reachable()
      // One that is listed, and that nothing leads to, is told by C1.
      let lost = s.erases.filter(x => !there.contains(x) && !s.all.contains(x))
      // Where a state that is not listed goes on to is not known; that is told by itself.
      if lost is [] || !(s.unlisted() is []) {
        []
      } else {
        [
          "erases on \{lost.map(told).join(", ")}, which is no state of it: write one that can be reached",
        ]
      }
    }),
  },
  {
    id: "C18.erases_not_last",
    code: "C18",
    run: states((_, s) => {
      let back = []
      for edge in s.next {
        if s.erases.contains(edge.0) {
          for to in edge.1 {
            if !s.erases.contains(to) {
              back.push("\{told(edge.0)} -> \{told(to)}")
            }
          }
        }
      }
      if back is [] {
        []
      } else {
        [
          "erases somebody, and yet it can go on from there: only a last state may (\{back.join(", ")}). What is erased does not come back with the person; for one who is suspended or banned use live=",
        ]
      }
    }),
  },
  {
    id: "C18.erases_nothing_held",
    code: "C18",
    run: states_in((w, e, s) => {
      // Data that nobody holds yet may be his; that is told by itself.
      if s.erases is [] ||
        w.holds_data(e.name) ||
        w.entities.iter().any(e => e.columns.iter().any(c => w.unheld(e, c))) {
        []
      } else {
        [
          "erases a \{e.name}, and nothing personal is held by one: say of what is his that he holds it (held_by). Something he has left as somebody else, before he had an account, goes with him when a rule brings that row into a state that erases it",
        ]
      }
    }),
  },
  // ---- free text
  {
    id: "C41.column_personal_and_not",
    code: "C41",
    run: columns((_, _, c) => {
      if c.ty.said_both() {
        [
          "is said to be personal and also not personal: keep one of personal and not_personal",
        ]
      } else {
        []
      }
    }),
  },
  // ---- reasons
]

///|
fn columns(
  told : (World, @plan.EntityPlan, @plan.ColumnPlan) -> Array[String],
) -> (World) -> Array[(String, String)] {
  w => {
    let out = []
    for e in w.entities {
      for c in e.columns {
        for what in told(w, e, c) {
          out.push(("\{e.name}.\{c.name}", what))
        }
      }
    }
    out
  }
}

///|
fn states_in(
  told : (World, @plan.EntityPlan, @plan.StatePlan) -> Array[String],
) -> (World) -> Array[(String, String)] {
  columns((w, e, c) => if c.how is State(s) { told(w, e, s) } else { [] })
}

///|
fn states(
  told : (World, @plan.StatePlan) -> Array[String],
) -> (World) -> Array[(String, String)] {
  states_in((w, _, s) => told(w, s))
}

///|
fn owners(
  told : (World, @plan.EntityPlan, @plan.ColumnPlan, @plan.OwnerPlan) -> Array[
    String,
  ],
) -> (World) -> Array[(String, String)] {
  columns((w, e, c) => c.owners.map(o => told(w, e, c, o)).flatten())
}

///|
/// What is there more than once. Of names capitals make no difference: to SQLite they are one.
fn again(all : Array[String], names~ : Bool) -> Array[String] {
  let seen : Map[String, Int32] = Map([])
  let out = []
  for x in all {
    let key = if names { x.to_lower() } else { x }
    let n = seen.get(key).unwrap_or(0)
    if n == 1 {
      out.push(x)
    }
    seen[key] = n + 1
  }
  out
}

///|
/// What is told of the names of entities and columns.
fn names(told : (String) -> String?) -> (World) -> Array[(String, String)] {
  w => {
    let out = []
    for e in w.entities {
      if told(e.name) is Some(what) {
        out.push((e.name, what))
      }
      for c in e.columns {
        if told(c.name) is Some(what) {
          out.push(("\{e.name}.\{c.name}", what))
        }
      }
    }
    out
  }
}

///|
/// What is told of the type of a column, a claim or an item of a payload and of every type in it.
fn inside(
  told : (@plan.TypePlan) -> String?,
  payload~ : Bool = true,
) -> (World) -> Array[(String, String)] {
  w => {
    let out = []
    let look = (at : String, ty : @plan.TypePlan) => {
      ty.walk(t => if told(t) is Some(what) { out.push((at, what)) })
    }
    for e in w.entities {
      for c in e.columns {
        // The states are told by C1.
        if !(c.how is State(_)) {
          look("\{e.name}.\{c.name}", c.ty)
        }
      }
    }
    for c in w.claims() {
      look("claim \{c.0}", c.1)
    }
    if payload {
      for i in w.interactions {
        i.items.each(item => look(parameter(i.name, item.name), item.ty))
      }
    }
    out
  }
}

///|
/// One step of the way to an owner: which column, the column of that name in the module, and the
/// entity it has to point at.
priv struct Step {
  of : String
  name : String
  found : @plan.ColumnPlan?
  to : String
  last : Bool
}

///|
/// The way to an owner, up to where it cannot be followed.
fn World::steps(
  self : World,
  from : @plan.EntityPlan,
  owner : @plan.OwnerPlan,
) -> Array[Step] {
  let out = []
  let mut at = from
  for hop in owner.path.hops {
    out.push({
      of: at.name,
      name: hop.via,
      found: at.column(hop.via),
      to: hop.to,
      last: false,
    })
    // That it is in no module is told by itself.
    guard self.by_name.get(hop.to) is Some(next) else { return out }
    at = next
  }
  let last = owner.path.column
  // The row itself: every row has an id.
  if last != "id" {
    out.push({
      of: at.name,
      name: last,
      found: at.column(last),
      to: owner.to,
      last: true,
    })
  }
  out
}

///|
fn no_text(t : @plan.TypePlan) -> String? {
  if t is Text(least, most) && (least < 0 || most < 1 || least > most) {
    Some(
      "no text has at least \{least} and at most \{most} characters: least= is 0 or more, and most= is 1 or more and no less than least=",
    )
  } else {
    None
  }
}

///|
fn no_decimal(t : @plan.TypePlan) -> String? {
  if t is Decimal(precision, scale) &&
    (precision < 1 || precision > 18 || scale < 0 || scale > precision) {
    Some(
      "decimal(\{precision}, \{scale}) cannot be kept: 1 to 18 digits, and no more of them after the point than there are",
    )
  } else {
    None
  }
}

///|
fn no_vector(t : @plan.TypePlan) -> String? {
  if t is Vector(n) && n < 1 {
    Some("a vector of \{n} numbers holds nothing: it takes at least 1")
  } else {
    None
  }
}

///|
fn no_choice(t : @plan.TypePlan) -> String? {
  if t is OneOf([]) {
    Some("there is nothing to choose from: one_of names at least one value")
  } else {
    None
  }
}

///|
/// A type in it that no value fits.
fn takes_nothing(ty : @plan.TypePlan) -> Bool {
  let mut nothing = false
  ty.walk(t => {
    for wrong in [no_text, no_decimal, no_vector, no_choice] {
      if wrong(t) is Some(_) {
        nothing = true
      }
    }
  })
  nothing
}

///|
/// Of every item of a payload, those in records not among them: they are of whoever the whole is of.
fn told_items(
  say : (@plan.AskPlan, @plan.ItemPlan) -> Array[String],
) -> (World) -> Array[(String, String)] {
  w => {
    w.interactions
    .map(a => {
      a.items
      .map(i => say(a, i).map(what => ("\{a.name}.\{i.name}", what)))
      .flatten()
    })
    .flatten()
  }
}

///|
/// The same of every item of an answer.
fn answered_items(
  say : (@plan.ProcessPlan, @plan.ItemPlan) -> Array[String],
) -> (World) -> Array[(String, String)] {
  w => {
    w.program.processes
    .map(p => {
      p.receipt
      .map(i => say(p, i).map(what => ("\{p.name}.\{i.name}", what)))
      .flatten()
    })
    .flatten()
  }
}

///|
/// Something in it is personal, and nobody has said whose.
fn @plan.ItemPlan::nobodys(self : @plan.ItemPlan) -> Bool {
  self.ty.any_personal() &&
  self.holder is None &&
  self.owners.iter().all(o => o.shared)
}

///|
/// Personal data of which it is not said whose it is. What is looked up is kept where it comes from, and is of
/// whoever that says.
fn World::unheld(
  self : World,
  e : @plan.EntityPlan,
  c : @plan.ColumnPlan,
) -> Bool {
  // A computed one is somebody's as well, be it that there may be no row to compute it from.
  (c.ty is Personal(_, ..) || (c.how is Derived && c.ty.personal())) &&
  c.owners.iter().all(o => o.shared) &&
  !(@locks.formula(self.program, e.name, c.name) is Some(Lookup(_)))
}

///|
/// A text the author chose, as it is where all of it is seen.
fn told(text : String) -> String {
  if @text.is_plain(text) {
    text
  } else {
    @text.quoted(text)
  }
}

///|
/// Given at birth and never changed.
fn settled(column : @plan.ColumnPlan) -> Bool {
  column.how is (Fixed | Link | Caller(_))
}

///|
/// Some personal data is held by a row of this entity.
fn World::holds_data(self : World, name : String) -> Bool {
  self.interactions
  .iter()
  .any(a => {
    a.items
    .iter()
    .any(i => {
      (i.holder is Some(h) && h.to == name) ||
      i.owners.iter().any(o => !o.shared && o.to == name)
    })
  }) ||
  self.entities
  .iter()
  .any(e => {
    e.columns
    .iter()
    .any(c => c.owners.iter().any(o => !o.shared && o.to == name))
  })
}
