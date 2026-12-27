// What `held_late` lets through and what it does not. A row may be held late where it is looked for by a
// key of which it cannot be told from the start what it will be, and for no other reason.

///|
#derive(Eq)
priv enum Ring {
  Quiet
  Rings
  Heard
}

///|
impl @m.Choice for Ring with fn text(self) {
  match self {
    Quiet => "quiet"
    Rings => "rings"
    Heard => "heard"
  }
}

///|
impl @m.State for Ring with fn next(self) {
  match self {
    Quiet => [Rings, Heard]
    _ => []
  }
}

///|
/// Where pagers are handed out, and how many of them were heard.
struct Counter {
  heard : @m.Field[Counter, Int64, @m.Mutable]
}

///|
let counter_pen : @m.Pen[Counter] = @m.pen(@m.name("Counter"), c => {
  heard: c.mutable("heard", @m.int),
})

///|
let counter : @m.Entity[Counter] = counter_pen.entity()

///|
/// `n`: the number of the one that is told when this one is called.
struct Pager {
  k : @m.Field[Pager, Int64, @m.Mutable]
  n : @m.Field[Pager, Int64, @m.Mutable]
  got : @m.Field[Pager, Int64, @m.Mutable]
  st : @m.Field[Pager, Ring, @m.Staged]
  counter : @m.Field[Pager, @m.Id[Counter], @m.Link]
}

///|
let pager_taken : @m.Refusal = @m.refusal("pager_taken", status=409)

///|
let pager_pen : @m.Pen[Pager] = @m.pen(
  @m.name("Pager"),
  s => {
    k: s.mutable("k", @m.int),
    n: s.mutable("n", @m.int),
    got: s.mutable("got", @m.int),
    st: s.state("st", all=[Quiet, Rings, Heard], born=[Quiet]),
    counter: s.refers("counter_id", counter.name),
  },
  keys=s => [@m.key([s.k.col()], or_refuse=pager_taken)],
)

///|
let pager : @m.Entity[Pager] = pager_pen.entity()

///|
struct OnPagers {
  one : @m.Field[OnPagers, @m.Id[Pager], @m.Told]
  other : @m.Field[OnPagers, @m.Id[Pager], @m.Told]
}

///|
fn on_pagers(name : String) -> @m.Interaction[OnPagers, Unit, @m.System] {
  @m.interaction(name, who=@m.system, outcome=@m.done(), i => {
    one: i.arg_id("one_id", pager.name, @m.anyones()),
    other: i.arg_id(
      "other_id",
      pager.name,
      @m.anyones().on_its_own(why="any two may be called"),
    ),
  })
}

///|
/// The one leaves. `tells`: another rule gives it number 3. `named`: a third gives the other ten.
fn leaves(i : OnPagers, tells : Bool, named : Bool) -> Array[@m.Step[OnPagers]] {
  let to_named = (
    which : @m.Field[OnPagers, @m.Id[Pager], @m.Told],
    does : (@m.Host[Pager, OnPagers]) -> @m.Effect[Pager, OnPagers],
  ) => {
    @m.at(pager, e => @m.by_id(e[which], missing=@m.skip(why="it is gone")), (
      x,
      _,
    ) => @m.always(pager_pen.apply(does(x))))
  }
  let out = [
    to_named(i.one, x => {
      x.moves(pager.f.st, from=[Quiet], to=Rings, or_refuse=pager_taken)
    }),
  ]
  if tells {
    out.push(to_named(i.one, x => x.set(pager.f.n, @m.lit(3L))))
  }
  if named {
    out.push(
      to_named(i.other, x => x.set(pager.f.got, x[pager.f.got] + @m.lit(10L))),
    )
  }
  out
}

///|
let only_leaves : @m.Interaction[OnPagers, Unit, @m.System] = on_pagers(
  "OnlyLeaves",
)

///|
let told_and_leaves : @m.Interaction[OnPagers, Unit, @m.System] = on_pagers(
  "ToldAndLeaves",
)

///|
let both_by_name : @m.Interaction[OnPagers, Unit, @m.System] = on_pagers(
  "BothByName",
)

///|
/// The call names the pager, and one can go on from it.
struct OnOnePager {
  one : @m.Field[OnOnePager, @m.Id[Pager], @m.Found]
}

///|
fn on_one_pager(name : String) -> @m.Interaction[OnOnePager, Unit, @m.System] {
  @m.interaction(name, who=@m.system, outcome=@m.done(), i => {
    one: i.arg_row(
      "one_id",
      pager.name,
      missing=pager_taken,
      on_its_own="any one may be called",
    ),
  })
}

///|
/// The one leaves, and the rule that says so gives it a number as well: 3, or as many as were heard. `counts`:
/// one more is heard before that.
fn numbered_and_leaves(
  i : OnOnePager,
  by_heard : Bool,
  counts : Bool,
) -> Array[@m.Step[OnOnePager]] {
  let out = []
  if counts {
    out.push(
      @m.at(counter, e => @m.by_id(e[i.one.then(pager.f.counter)]), (c, _) => {
        counter_pen.in_turn(
          place=0,
          @m.always(
            counter_pen.apply(
              c.set(counter.f.heard, c[counter.f.heard] + @m.lit(1L)),
            ),
          ),
        )
      }),
    )
  }
  out.push(
    @m.at(pager, e => @m.by_id(e[i.one]), (x, _) => {
      let number = if by_heard {
        x[pager.f.counter.then(counter.f.heard)]
      } else {
        @m.lit(3L)
      }

      counter_pen.in_turn(
        place=1,
        @m.always(
          pager_pen.apply(x.set(pager.f.n, number), more=[
            x.moves(pager.f.st, from=[Quiet], to=Rings, or_refuse=pager_taken),
          ]),
        ),
      )
    }),
  )
  out
}

///|
let given_three : @m.Interaction[OnOnePager, Unit, @m.System] = on_one_pager(
  "GivenThree",
)

///|
let given_as_heard : @m.Interaction[OnOnePager, Unit, @m.System] = on_one_pager(
  "GivenAsHeard",
)

///|
let given_as_counted : @m.Interaction[OnOnePager, Unit, @m.System] = on_one_pager(
  "GivenAsCounted",
)

///|
let pagers_ : @m.Module = @m.module_(
  "pagers",
  [
    counter.part(),
    pager.part(),
    only_leaves.part(),
    told_and_leaves.part(),
    both_by_name.part(),
    given_three.part(),
    given_as_heard.part(),
    given_as_counted.part(),
  ],
  wires=w => {
    w.when_asked(only_leaves, (i, _) => leaves(i, false, false))
    w.when_asked(told_and_leaves, (i, _) => leaves(i, true, false))
    w.when_asked(both_by_name, (i, _) => leaves(i, true, true))
    w.when_asked(given_three, (i, _) => numbered_and_leaves(i, false, false))
    w.when_asked(given_as_heard, (i, _) => numbered_and_leaves(i, true, false))
    w.when_asked(given_as_counted, (i, _) => numbered_and_leaves(i, true, true))
    w.on(pager.f.st.enters(Rings), [
      @m.at(
        pager,
        e => {
          @m.by_key(
            [pager.f.k.matches(e[pager.f.n])],
            missing=@m.skip(why="nobody has it"),
          )
        },
        (x, _) => {
          @m.always(
            pager_pen.apply(x.set(pager.f.got, x[pager.f.got] + @m.lit(100L)), more=[
              x.moves(pager.f.st, from=[Quiet], to=Heard, or_refuse=pager_taken),
            ]),
          )
        },
      ),
    ])
    w.on(pager.f.st.enters(Heard), [
      @m.at(counter, e => @m.by_id(e[pager.f.counter]), (c, _) => {
        @m.always(
          counter_pen.apply(
            c.set(counter.f.heard, c[counter.f.heard] + @m.lit(1L)),
          ),
        )
      }),
    ])
  },
)

///|
/// What a test has left out of what is held.
#derive(Eq)
priv enum LeftOut {
  Nothing
  /// It is missed at the start, as if the kernel had an error there, and found when its turn has come.
  AtTheStart
  Always
}

///|
/// Which row is left out.
priv enum LeftRow {
  /// The other, looked for by its number.
  FoundByNumber
  /// The other, as the call names it.
  CalledByName
  /// The counter of the pager that was heard.
  WhereItIsFrom
}

///|
/// `n`: the number the one has before. `row`: what is left out. `alone`: the call names one only. `heard`: how
/// many were heard before. Says what there is then, and how many were let through.
async fn[I] pagers_come_to(
  what : @m.Interaction[I, Unit, @m.System],
  n : Int64,
  left_out : LeftOut,
  row : LeftRow,
  alone~ : Bool = false,
  heard~ : Int64 = 0L,
) -> (String, Int32) {
  let t = @trial.Trial::open(
    [pagers_],
    store=@app.sqlite(":memory:"),
    starts_at=start,
    both_ways=false,
  )
  let at = t.seed(counter, [@trial.holds(counter.f.heard, heard)])
  let made = async fn(k, n) {
    t.seed(pager, [
      @trial.holds(pager.f.k, k),
      @trial.holds(pager.f.n, n),
      @trial.holds(pager.f.got, 0L),
      @trial.holds(pager.f.st, Quiet),
      @trial.holds(pager.f.counter, at),
    ])
  }
  let (one, other) = (made(1L, n), made(3L, 0L))
  let program = t.under().env.program
  let is_it = (spot : @plan.Spot) => {
    guard spot is Row(at, i) else { return false }
    guard program.roots.iter().find_first(r => r.root == at) is Some(root) else {
      return false
    }
    guard root.rows[i].reach is Hosts(node~, rule~) else { return false }
    let steps = program.caused_by(at, root.nodes[node])
    match steps.iter().find_first(s => s.name == rule).map(s => s.host) {
      Some(At(ByKey(_, ..))) => row is FoundByNumber
      Some(At(ById(Cell(_, path), ..))) =>
        path.column ==
        (match row {
          FoundByNumber => ""
          CalledByName => "other_id"
          WhereItIsFrom => "counter_id"
        })
      _ => false
    }
  }
  let mut held = false
  let probe : @run.Probe = {
    at: point => if point is Held { held = true },
    leaves_out: spot => {
      match left_out {
        Nothing => false
        AtTheStart => !held && is_it(spot)
        Always => is_it(spot)
      }
    },
    unchecked: false,
  }
  let cap = t.under().env.cap
  let tries = Tries::new("pagers")
  let got = outcome(
    t,
    () => {
      ignore(
        @engine.dispatch(
          t.under().probed(probe),
          Asked(
            interaction=what.name,
            by={
              kind: System,
              name: "system",
              id: "the clerk",
              claims: [],
              layers: [],
              until: None,
            },
            cells=if alone {
              { "one_id": Text(one.text(cap)) }
            } else {
              {
                "one_id": Text(one.text(cap)),
                "other_id": Text(other.text(cap)),
              }
            },
            seen={},
          ),
        ),
      )
    },
    () => {
      found(
        t,
        "SELECT \"k\", \"n\", \"got\" FROM \{@names.table("Pager")} ORDER BY 1",
      )
    },
  )
  let late = held_late(t, tries~)
  t.close()
  let mut let_through = 0
  for _, times in tries.tally {
    let_through += times
  }
  ("\{got}\{late}", let_through)
}

///|
async test "a row is held late only where the number it is looked for by cannot be told from the start" {
  // It is given number 3 in the same dispatch: which row that is is found out when its turn has come, and
  // so is its counter.
  assert_eq(
    pagers_come_to(told_and_leaves, 0L, Nothing, FoundByNumber),
    ("1 3 0, 3 0 100", 2),
  )
  // The call names the other as well: so the row is held from the start, but that it is the one with this
  // number, and so where it is from, is found out late all the same.
  assert_eq(
    pagers_come_to(both_by_name, 0L, Nothing, FoundByNumber),
    ("1 3 0, 3 0 110", 1),
  )
  // It had number 3 before, and nobody writes it: all is held from the start.
  assert_eq(
    pagers_come_to(only_leaves, 3L, Nothing, FoundByNumber),
    ("1 3 0, 3 0 100", 0),
  )
  // The rule that causes it gives the number. It is one that is written there, or how many there are that were
  // heard, and nobody comes before that changes it: all is held from the start.
  assert_eq(
    pagers_come_to(given_three, 0L, Nothing, FoundByNumber, alone=true),
    ("1 3 0, 3 0 100", 0),
  )
  assert_eq(
    pagers_come_to(
      given_as_heard,
      0L,
      Nothing,
      FoundByNumber,
      alone=true,
      heard=3L,
    ),
    ("1 3 0, 3 0 100", 0),
  )
  // One more has been heard before that: what the number is hangs on what another rule writes, two steps away.
  // The counter is held for that other rule, and only the pager is late.
  assert_eq(
    pagers_come_to(
      given_as_counted,
      0L,
      Nothing,
      FoundByNumber,
      alone=true,
      heard=2L,
    ),
    ("1 3 0, 3 0 100", 1),
  )
}

///|
async test "a row that is missed for another reason is an error, in the same table and of the same rule" {
  for
    case in [
      // The other is named, and missed.
      (both_by_name, 0L, CalledByName, "Pager"),
      // It is looked for by a number that nobody writes, and missed.
      (only_leaves, 3L, FoundByNumber, "Pager"),
      // It is held from the start, and its counter is missed.
      (only_leaves, 3L, WhereItIsFrom, "Counter"),
    ] {
    let (what, n, row, entity) = case
    let (got, _) = pagers_come_to(what, n, AtTheStart, row)
    guard got.contains("; BROKEN held late: the row \{entity} ") else {
      fail("\{what.name}, \{entity}: \{got}")
    }
  }
  // It is looked for by a number that is given by the rule that causes it, and can be told.
  let (got, _) = pagers_come_to(
    given_three,
    0L,
    AtTheStart,
    FoundByNumber,
    alone=true,
  )
  guard got.contains("; BROKEN held late: the row Pager ") else {
    fail("\{given_three.name}: \{got}")
  }
}

///|
async test "a line taken out of what is held is an error, also where the row may be held late" {
  for
    case in [
      (told_and_leaves, 0L, FoundByNumber),
      (told_and_leaves, 0L, WhereItIsFrom),
      (both_by_name, 0L, CalledByName),
      (only_leaves, 3L, FoundByNumber),
    ] {
    let (what, n, row) = case
    let (got, _) = pagers_come_to(what, n, Always, row)
    guard got.contains("BROKEN") else { fail("\{what.name}: \{got}") }
  }
}

///|
async test "of several reasons to hold a row late each has to be the one that is let through" {
  let t = opened([pagers_], @app.sqlite(":memory:"))
  let program = t.under().env.program
  t.close()
  guard program.roots.iter().find_first(r => r.root == Asked("BothByName"))
    is Some(root) else {
    fail("no such interaction")
  }
  // By its number, which cannot be told, and by its name.
  let mut found = None
  let mut named = None
  for i, line in root.rows {
    if line.reach is Hosts(node~, rule~) {
      let steps = program.caused_by(root.root, root.nodes[node])
      match steps.iter().find_first(s => s.name == rule).map(s => s.host) {
        Some(At(ByKey(_, ..))) => found = Some(i)
        Some(At(ById(_, ..))) => named = Some(i)
        _ => ()
      }
    }
  }
  guard (found, named) is (Some(found), Some(named)) else {
    fail("no such lines")
  }
  let held_by = (lines : Array[Int32]) => {
    let at = lines
      .map(i => "line \{i} of \{@debug.to_string(root.root)}")
      .join(", ")
    found_on_the_way(program, "held late: the row Pager 7 by \{at}", [])
  }
  assert_eq(
    [
      held_by([found]),
      held_by([named]),
      held_by([found, named]),
      held_by([named, found]),
      found_on_the_way(program, "held late: the row Pager 7 by no line", []),
    ],
    [Some(FoundLate::ByItsKey), None, None, None, None],
  )
}
