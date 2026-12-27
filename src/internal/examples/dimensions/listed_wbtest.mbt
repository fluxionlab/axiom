// The rows are not thought of here one by one: they are read off the types of the plan. Every constructor is named by a
// match that leaves none out and every limit by a pattern that names them all, so that one that is added does not compile
// until it has a name here; and a name that no declaration of the table has is red until it has a row, or a reason why not.

///|
/// All the names, each with why there is no row for it, where there is none. What is only told apart by its columns, as
/// a key that replays, has no name of its own.
let names : Array[(String, String?)] = {
  let elsewhere = (where_ : String) => {
    Some(
      "how a row is found or changed, and nothing that hangs on it: \{where_}",
    )
  }
  [
    ("formula Count", None),
    ("formula Sum", None),
    ("formula Latest", None),
    ("formula Earliest", None),
    ("formula Lookup", None),
    ("kept by Refers", None),
    ("kept by Alike", None),
    ("rows that stand for others", None),
    ("limit keys", None),
    ("limit gates", None),
    ("limit checks", None),
    ("limit aparts", None),
    ("limit one_of", None),
    ("limit on_remove", None),
    ("limit sequences", None),
    ("caused by Born", None),
    ("caused by Enters", None),
    ("read One", None),
    ("read All", None),
    ("door Closed", None),
    ("door StillOpen", None),
    ("door Unsaid", None),
    ("part Entity", None),
    ("part Interaction", None),
    ("part Process", None),
    ("part Timer", None),
    (
      "part Setting",
      Some(
        "it is the same as long as the application is open, and no row changes it",
      ),
    ),
    ("part Unfinished", None),
    ("part Query", None),
    (
      "part Wait",
      Some(
        "it asks by a query, which has a row, whether something holds by now",
      ),
    ),
    (
      "part Contact",
      Some(
        "whose something is when a contact turns out to be somebody: examples/writes goes through it",
      ),
    ),
    ("found ById", None),
    ("found ByMaybe", elsewhere("counted/odd_wbtest")),
    ("found ByKey", None),
    ("found OrBorn", None),
    ("found OwnRow", None),
    ("found Each", None),
    ("done Set", None),
    ("done SetIfGiven", elsewhere("counted/odd_wbtest")),
    ("done Moves", None),
    ("done Remove", None),
    ("done Born", None),
    ("said once", elsewhere("counted/again_wbtest")),
  ]
}

///|
/// The names of all there is in this application.
fn names_in(program : @plan.Program) -> Array[String] {
  let out = []
  let see = (name : String) => if !out.contains(name) { out.push(name) }
  for d in program.derived {
    see(
      match d.formula {
        Count => "formula Count"
        Sum(_) => "formula Sum"
        Latest(..) => "formula Latest"
        Earliest(..) => "formula Earliest"
        Lookup(_) => "formula Lookup"
      },
    )
  }
  for d in program.derived {
    see(
      match d.by {
        Refers(_) => "kept by Refers"
        Alike(_) => "kept by Alike"
      },
    )
  }
  for e in program.entities {
    let { name: _, columns: _, projects, } = e
    if projects is Some(_) {
      see("rows that stand for others")
    }
  }
  for limits in program.limits {
    let {
      entity: _,
      keys,
      gates,
      checks,
      aparts,
      one_of,
      on_remove,
      sequences,
    } = limits
    for
      one in [
        ("keys", keys.is_empty()),
        ("gates", gates.is_empty()),
        ("checks", checks.is_empty()),
        ("aparts", aparts.is_empty()),
        ("one_of", one_of.is_empty()),
        ("on_remove", on_remove.is_empty()),
        ("sequences", sequences.is_empty()),
      ] {
      if !one.1 {
        see("limit \{one.0}")
      }
    }
  }
  let step = (s : @plan.StepPlan) => {
    match s.host {
      At(find) =>
        see(
          match find {
            ById(_) => "found ById"
            ByMaybe(_) => "found ByMaybe"
            ByKey(_) => "found ByKey"
            OrBorn(_) => "found OrBorn"
            OwnRow => "found OwnRow"
          },
        )
      Each(each) => {
        see("found Each")
        see(
          match each.shut {
            Closed(_, _) => "door Closed"
            StillOpen(_) => "door StillOpen"
            Unsaid => "door Unsaid"
          },
        )
      }
    }
    for branch in s.branches() {
      guard branch.1 is Apply(effects) else { continue }
      for effect in effects {
        see(
          match effect {
            Set(_) => "done Set"
            SetIfGiven(_) => "done SetIfGiven"
            Moves(..) => "done Moves"
            Remove => "done Remove"
            Born(_) => "done Born"
          },
        )
      }
    }
  }
  for wire in program.wires {
    see(
      match wire.on {
        Born(_) => "caused by Born"
        Enters(..) => "caused by Enters"
      },
    )
    wire.steps.each(step)
  }
  for ask in program.asks {
    ask.steps.each(step)
    if ask.once is Some(_) {
      see("said once")
    }
    for read in ask.reads {
      see(
        match read {
          One(..) => "read One"
          All(..) => "read All"
        },
      )
    }
  }
  out
}

///|
fn name_of(part : @plan.PartPlan) -> String {
  match part {
    Entity(_, _) => "part Entity"
    Interaction(_) => "part Interaction"
    Process(_) => "part Process"
    Timer(_) => "part Timer"
    Setting(_) => "part Setting"
    Unfinished(_) => "part Unfinished"
    Query(_) => "part Query"
    Wait(_) => "part Wait"
    Contact(_) => "part Contact"
  }
}

///|
/// What a row is about, by the name it has in the types.
fn Kind::stands_for(self : Kind) -> String {
  match self {
    Count => "formula Count"
    Sum => "formula Sum"
    Latest => "formula Latest"
    Earliest => "formula Earliest"
    Lookup => "formula Lookup"
    Stands => "rows that stand for others"
    Turned => "kept by Alike"
    Key => "limit keys"
    Finds => "found OrBorn"
    Gate => "limit gates"
    Check => "limit checks"
    Apart => "limit aparts"
    OneOf => "limit one_of"
    OnRemove => "limit on_remove"
    Sequence => "limit sequences"
    All => "read All"
    One => "read One"
    Closed => "door Closed"
    Sweep => "door StillOpen"
    Enters => "caused by Enters"
    Born => "caused by Born"
    Timer => "part Timer"
    Process => "part Process"
    Query => "part Query"
  }
}

///|
/// Every kind once.
fn Kind::nth(self : Kind) -> Int32 {
  match self {
    Count => 0
    Sum => 1
    Latest => 2
    Earliest => 3
    Lookup => 4
    Stands => 5
    Turned => 6
    Key => 7
    Finds => 8
    Gate => 9
    Check => 10
    Apart => 11
    OneOf => 12
    OnRemove => 13
    Sequence => 14
    All => 15
    One => 16
    Closed => 17
    Sweep => 18
    Enters => 19
    Born => 20
    Timer => 21
    Process => 22
    Query => 23
  }
}

///|
/// Every way once.
fn Way::nth(self : Way) -> Int32 {
  match self {
    Stays => 0
    Starts => 1
    Stops => 2
    NoKey => 3
    SameKey => 4
    NewForOld => 5
    NewForRemoved => 6
    Removed => 7
    BornWith => 8
    BothStay => 9
    BothStart => 10
    OneThenOther => 11
    SecondArm => 12
    ErasedBefore => 13
    ErasedWithin => 14
    ErasedAfter => 15
    Nested => 16
    TwoWays => 17
    ChangedThenRead => 18
    ReadThenChanged => 19
    WhenDue => 20
    WhenAnswered => 21
    EachCauses => 22
    EachMakes => 23
    TakesAll => 24
  }
}

///|
test "there is a row for every kind of thing the plan has, or a reason why not" {
  // The lists that are gone through have everything there is a constructor for, up to the last that has a number.
  assert_eq(
    all_kinds_there_are.map(k => k.nth()),
    Array::makei(all_kinds_there_are.length(), i => i),
  )
  assert_eq(
    all_columns.map(c => c.0.nth()),
    Array::makei(all_columns.length(), i => i),
  )
  let cap = @kernel.Cap::mint()
  let there = Map([])
  for slot in all_cells() {
    guard slot is Tried(cell) else { continue }
    let plan = cell.module_().0.plan(cap)
    let has = names_in(@check.program([plan]))
    for part in plan.parts {
      has.push(name_of(part))
    }
    assert_true(
      has.contains(cell.kind.stands_for()),
      msg="\{cell} is about \{cell.kind.stands_for()}, and has only \{has.join(", ")}",
    )
    for name in has {
      there[name] = ()
    }
  }
  for one in names {
    let (name, why_not) = one
    if there.contains(name) == (why_not is Some(_)) {
      fail(
        "\{name}: \{if why_not is None { "no declaration of the table has it" } else { "it is in the table by now, and is said not to be" }}",
      )
    }
  }
  for name, _ in there {
    assert_true(names.iter().any(n => n.0 == name), msg="\{name} is in no list")
  }
}
