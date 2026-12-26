// What `held_late` lets through and what it does not. A row may be held late where it is looked for by a
// key that another rule of the same dispatch writes, and for no other reason.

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
let counter : @m.Entity[Counter] = @m.entity(@m.name("Counter"), c => {
  heard: c.mutable("heard", @m.int),
})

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
let pager : @m.Entity[Pager] = @m.entity(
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
struct OnPagers {
  one : @m.Field[OnPagers, @m.Id[Pager], @m.Told]
  other : @m.Field[OnPagers, @m.Id[Pager], @m.Told]
}

///|
/// The one leaves. `tells`: another rule gives it number 3. `named`: a third gives the other ten.
fn leaves(
  name : String,
  tells : Bool,
  named : Bool,
) -> @m.Interaction[OnPagers, Unit, @m.System] {
  let to_named = (
    which : @m.Field[OnPagers, @m.Id[Pager], @m.Told],
    does : (@m.Host[Pager, OnPagers]) -> @m.Effect[Pager, OnPagers],
  ) => {
    @m.at(pager, e => @m.by_id(e[which], missing=@m.skip(why="it is gone")), (
      x,
      _,
    ) => @m.always(@m.apply(does(x))))
  }
  @m.interaction(
    name,
    who=@m.system,
    outcome=@m.done(),
    i => {
      one: i.arg_id("one_id", pager.name, @m.anyones()),
      other: i.arg_id(
        "other_id",
        pager.name,
        @m.anyones().on_its_own(why="any two may be called"),
      ),
    },
    does=(i, _) => {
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
          to_named(i.other, x => {
            x.set(pager.f.got, x[pager.f.got] + @m.lit(10L))
          }),
        )
      }
      out
    },
  )
}

///|
let only_leaves : @m.Interaction[OnPagers, Unit, @m.System] = leaves(
  "OnlyLeaves", false, false,
)

///|
let told_and_leaves : @m.Interaction[OnPagers, Unit, @m.System] = leaves(
  "ToldAndLeaves", true, false,
)

///|
let both_by_name : @m.Interaction[OnPagers, Unit, @m.System] = leaves(
  "BothByName", true, true,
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
  ],
  wires=w => {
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
            @m.apply(x.set(pager.f.got, x[pager.f.got] + @m.lit(100L)), more=[
              x.moves(pager.f.st, from=[Quiet], to=Heard, or_refuse=pager_taken),
            ]),
          )
        },
      ),
    ])
    w.on(pager.f.st.enters(Heard), [
      @m.at(counter, e => @m.by_id(e[pager.f.counter]), (c, _) => {
        @m.always(
          @m.apply(c.set(counter.f.heard, c[counter.f.heard] + @m.lit(1L))),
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
/// `n`: the number the one has before. `row`: what is left out. Says what there is then, and how many were let through.
async fn pagers_come_to(
  what : @m.Interaction[OnPagers, Unit, @m.System],
  n : Int64,
  left_out : LeftOut,
  row : LeftRow,
) -> (String, Int32) {
  let t = @trial.Trial::open(
    [pagers_],
    store=@app.sqlite(":memory:"),
    starts_at=start,
    both_ways=false,
  )
  let at = t.seed(counter, [@trial.holds(counter.f.heard, 0L)])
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
            cells={
              "one_id": Text(one.text(cap)),
              "other_id": Text(other.text(cap)),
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
async test "a row is held late only where the number it is looked for by is written by another rule" {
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
  // By its number, which is what another writes, and by its name.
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
    [true, false, false, false, false],
  )
}
