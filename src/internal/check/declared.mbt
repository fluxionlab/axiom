///|
/// What can be told from the entities alone.
let declared : Array[Rule] = [
  // ---- states
  {
    id: "C1.stored_twice",
    code: "C1",
    run: states((_, s) => {
      again(s.all, names=false).map(x => "two states are both stored as \{x}")
    }),
  },
  {
    id: "C1.no_birth",
    code: "C1",
    run: states((_, s) => {
      if s.born is [] {
        ["no state to be born in"]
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
      .reachable()
      .filter(x => !s.all.contains(x))
      .map(x => "state \{x} is not listed in all=")
    }),
  },
  {
    id: "C1.not_reached",
    code: "C1",
    run: states((_, s) => {
      let there = s.reachable()
      // Without a first state none is reached; that is told once, not for each.
      if s.born is [] {
        []
      } else {
        s.all
        .filter(x => !there.contains(x))
        .map(x => "nothing leads to state \{x}")
      }
    }),
  },
  // ---- names and types
  {
    id: "C2.entity_name_twice",
    code: "C2",
    run: w => {
      again(w.entities.map(e => e.name), names=true).map(x => {
        (x, "two entities with this name")
      })
    },
  },
  {
    id: "C2.entity_unlisted",
    code: "C2",
    run: w => {
      let out = []
      let used = (name : String) => {
        if !w.by_name.contains(name) {
          out.push((name, "this entity is used, and is in no module"))
        }
      }
      for e in w.entities {
        for c in e.columns {
          c.ty.targets().each(used)
          for o in c.owners {
            o.path.hops.each(h => used(h.to))
            used(o.to)
          }
        }
      }
      out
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
          ("\{e.name}.\{x}", "two columns with this name")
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
        ["optional twice"]
      } else {
        []
      }
    }),
  },
  {
    id: "C2.edit_in_column",
    code: "C2",
    run: inside(t => {
      if t is Edit(_) {
        Some(
          "edit(..) is what a payload says of a column: a column holds the value itself",
        )
      } else {
        None
      }
    }),
  },
  {
    id: "C2.no_text",
    code: "C2",
    run: inside(t => {
      if t is Text(least, most) && (least < 0 || most < 1 || least > most) {
        Some("no text has at least \{least} and at most \{most} characters")
      } else {
        None
      }
    }),
  },
  {
    id: "C2.no_decimal",
    code: "C2",
    run: inside(t => {
      if t is Decimal(precision, scale) &&
        (precision < 1 || precision > 18 || scale < 0 || scale > precision) {
        Some(
          "decimal(\{precision}, \{scale}) cannot be kept: 1 to 18 digits, and no more of them after the point than there are",
        )
      } else {
        None
      }
    }),
  },
  {
    id: "C2.no_vector",
    code: "C2",
    run: inside(t => {
      if t is Vector(n) && n < 1 {
        Some("a vector of \{n} numbers")
      } else {
        None
      }
    }),
  },
  {
    // The states of a column are told by C1.
    id: "C2.no_choice",
    code: "C2",
    run: inside(t => if t is OneOf([]) { Some("one of nothing") } else { None }),
  },
  {
    id: "C2.choice_twice",
    code: "C2",
    run: inside(t => {
      if t is OneOf(all) && again(all, names=false) is [x, ..] {
        Some("two choices are both stored as \{x}")
      } else {
        None
      }
    }),
  },
  {
    id: "C2.starts",
    code: "C2",
    run: columns((_, _, c) => {
      if c.how is Kept(None) {
        ["starts= is a value the column does not take"]
      } else {
        []
      }
    }),
  },
  {
    id: "C2.tail_length",
    code: "C2",
    run: columns((_, _, c) => {
      if c.how is Tail(_, keep) && (keep < 1 || keep > 4) {
        ["a tail column keeps 1 to 4 characters"]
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
      .filter(s => !o.once && s.found is Some(c) && !settled(c))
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
      if c.ty.personal_inside() {
        ["personal and on_record go on the outside, as in personal(opt(text))"]
      } else {
        []
      }
    }),
  },
  {
    id: "C18.no_owner",
    code: "C18",
    run: columns((_, _, c) => {
      if c.ty is Personal(_, _) &&
        !(c.how is (Derived | Tail(_, _))) &&
        c.owners.iter().all(o => o.shared) {
        ["is personal: say whose it is (held_by), or erasing will not find it"]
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
      // The last characters of a column are his whose the column is.
      let already = if c.how is Tail(_, _) { 1 } else { 0 }
      if already + c.owners.iter().filter(o => !o.shared).count() > 1 {
        [
          "held_by is written twice. It is of one person, and is erased with that person; for others who may see it write shared_with",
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
      .filter(s => s.found is Some({ how: Derived | Tail(_, _), .. }))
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
      .filter(s => s.found is Some({ how: Mutable | Kept(_), .. }))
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
        match s.found {
          Some({ how: Mutable, ty, .. }) => !ty.nullable()
          Some({ how: Kept(starts), .. }) => !(starts is Some(Null))
          _ => false
        }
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
      let lost = s.erases.filter(x => !there.contains(x))
      if lost is [] {
        []
      } else {
        [
          "erases on \{lost.join(", ")}, which is no state of it: write one that can be reached",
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
              back.push("\{edge.0} -> \{to}")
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
      if s.erases is [] || w.holds_data(e.name) {
        []
      } else {
        ["erases a \{e.name}, and nothing personal is held by one"]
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
  {
    // All of them in one sentence: who adds the marks later wants the whole list.
    id: "C41.columns_unsaid",
    code: "C41",
    run: w => {
      let unsaid = []
      for e in w.entities {
        for c in e.columns {
          if c.ty.unsaid() && !(c.how is Derived) {
            unsaid.push("\{e.name}.\{c.name}")
          }
        }
      }
      if unsaid is [] {
        []
      } else {
        [
          (
            unsaid.join(", "),
            "free text, and nobody says whether it is personal: if it is, write personal(..) and held_by; if not, write not_personal(.., why=..)",
          ),
        ]
      }
    },
  },
  // ---- reasons
  {
    id: "C37.empty_reason.points_to_column",
    code: "C37",
    run: blank("points_to"),
  },
  {
    id: "C37.empty_reason.not_personal_column",
    code: "C37",
    run: blank("not_personal"),
  },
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
fn blank(word : String) -> (World) -> Array[(String, String)] {
  columns((_, _, c) => {
    if c.ty.reasons().iter().any(r => r.0 == word && r.1.trim().is_empty()) {
      ["\{word} gives an empty reason: say why"]
    } else {
      []
    }
  })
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
/// What is told of the type of a column and of every type in it.
fn inside(
  told : (@plan.TypePlan) -> String?,
) -> (World) -> Array[(String, String)] {
  columns((_, _, c) => {
    let out = []
    if !(c.how is State(_)) {
      c.ty.walk(t => if told(t) is Some(what) { out.push(what) })
    }
    out
  })
}

///|
/// One step of the way to an owner: which column, the column of that name in the module, and the
/// entity it has to point at.
priv struct Step {
  of : String
  name : String
  found : @plan.ColumnPlan?
  to : String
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
    })
    // That it is in no module is told by itself.
    guard self.by_name.get(hop.to) is Some(next) else { return out }
    at = next
  }
  let last = owner.path.column
  // The row itself: every row has an id.
  if last != "id" {
    out.push({ of: at.name, name: last, found: at.column(last), to: owner.to, })
  }
  out
}

///|
/// Given at birth and never changed.
fn settled(column : @plan.ColumnPlan) -> Bool {
  column.how is (Fixed | Link | Caller(_))
}

///|
/// Some personal data is held by a row of this entity.
fn World::holds_data(self : World, name : String) -> Bool {
  self.entities
  .iter()
  .any(e => {
    e.columns
    .iter()
    .any(c => c.owners.iter().any(o => !o.shared && o.to == name))
  })
}
