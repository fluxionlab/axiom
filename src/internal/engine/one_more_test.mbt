// A decision goes by all the things of a box, or by those that fit, and then rules make them one more, or
// make one of them another. That is right where something that refuses counts that very thing once more after
// that; whatever else is asked for says nothing of it.

///|
/// The decision goes by the things of the box for which this holds.
fn by_things(
  where_ : @plan.Ast?,
  may_grow? : String,
  gives~ : Array[(Int64, Int64)] = [],
) -> (Array[@plan.GuardedPlan], @code.Codes) {
  let reads : Array[@plan.GuardedPlan] = [
    All(
      entity="Thing",
      within="box",
      where_~,
      may_leave_out=[],
      order=[],
      columns=["n", "m"],
      as_read=[],
      may_grow~,
    ),
  ]
  let codes : @code.Codes = Map::from_array([
    (
      Decide("Go"),
      @code.Code::Decide(async fn(port, told) {
        guard told["box"] is Text(id) else { fail("there is no box") }
        ignore(port.all(0, id, except=None))
        gives.map(one => {
          @code.Given::Append(
            entity="Thing",
            id=None,
            Map::from_array([
              ("box", told["box"]),
              ("kind", Int(0L)),
              ("n", Int(one.0)),
              ("m", Int(one.1)),
              ("at", Int(50L)),
              ("state", Text("New")),
            ]),
          )
        })
      }),
    ),
  ])
  (reads, codes)
}

///|
/// Of the thing in a set.
fn of_line(column : String) -> @plan.Ast {
  cell(Line, "Thing", column, Int)
}

///|
fn at_most(column : String, most : Int64) -> @plan.CheckPlan {
  let value : @plan.Ast = match column {
    "last" | "best" =>
      Apply(OrElse, [cell(Host, "Box", column, Opt(Int)), number(0L)])
    _ => of_box(column)
  }
  {
    cond: Apply(AtMost, [value, number(most)]),
    or_refuse: refusal("too_much"),
  }
}

///|
/// The box becomes full, and what it asks then of itself.
let fills : @plan.StepPlan = step("fills", "Box", around, [
  Moves(column="state", from=["Open"], to="Full", or_refuse=None),
])

///|
fn when_full(check : @plan.CheckPlan) -> @plan.GatePlan {
  {
    column: "state",
    state: "Full",
    cond: check.cond,
    or_refuse: refusal("too_many"),
  }
}

///|
fn on_full(steps : Array[@plan.StepPlan]) -> @plan.WirePlan {
  { on: Enters(entity="Box", column="state", state="Full"), steps, after: [], }
}

///|
/// `ready` counts these instead, and `best` is the `m` of the last of them.
fn ready_counts(program : @plan.Program, where_ : @plan.Ast) -> @plan.Program {
  whole({
    ..program,
    derived: program.derived.map(d => {
      match d.column {
        "ready" => { ..d, where_, }
        "best" =>
          {
            ..d,
            where_,
            formula: Latest(value=of_line("m"), by=of_line("at")),
          }
        _ => d
      }
    }),
  })
}

///|
/// The two things there are have the numbers 5 and 6, in `n` and in `m`.
async fn it_ends(
  program : @plan.Program,
  codes : @code.Codes,
  so : String,
) -> Unit {
  let how = goes(program, codes~, things=[(5L, 5L), (6L, 6L)]).0
  guard how == so || (so != "done" && how.contains(so)) else {
    fail("it ends with \{how}, and not with \{so}")
  }
}

///|
/// The things with this number get nines.
fn nines(name : String, n : Int64, host? : @plan.HostPlan) -> @plan.StepPlan {
  let host = host.unwrap_or(things(same(of_thing("n"), number(n))))
  step(name, "Thing", host, [
    Set(put("m", number(9L))),
    Set(put("k", number(9L))),
  ])
}

///|
let adds : @plan.StepPlan = step("a", "Box", named, [
  new_thing(the_box, told("x")),
])

///|
async test "one more: what is asked for has to count that one" {
  let (reads, codes) = by_things(None)
  let ends = async fn(check : @plan.CheckPlan, so : String) {
    it_ends(boxes([adds], reads~, checks=[check]), codes, so)
  }
  // It counts all of them.
  ends(at_most("things", 9L), "done")
  ends(at_most("things", 2L), "too_much")
  ends(at_most("total", 99L), "done")
  // It counts only those with nines.
  ends(at_most("ready", 9L), "and then a has added")
  // It is the number of one of them.
  ends(at_most("last", 99L), "and then a has added")
}

///|
async test "one more: one that was there and comes to fit" {
  let (reads, codes) = by_things(Some(same(of_line("m"), number(9L))))
  let turns = step("a", "Thing", things(same(of_thing("n"), number(5L))), [
    Set(put("m", number(9L))),
  ])
  it_ends(boxes([turns], reads~), codes, "and then a has added")
  let ends = async fn(check : @plan.CheckPlan, so : String) {
    it_ends(boxes([turns], reads~, checks=[check]), codes, so)
  }
  ends(at_most("total", 99L), "done")
  ends(at_most("total", 14L), "too_much")
  ends(at_most("things", 9L), "done")
  // That one has no nine in `k`.
  ends(at_most("ready", 9L), "and then a has added")
  // It comes to be another, and still does not fit.
  let other = step("a", "Thing", things(same(of_thing("n"), number(5L))), [
    Set(put("m", number(8L))),
  ])
  it_ends(boxes([other], reads~), codes, "done")
  let (reads, codes) = by_things(
    Some(same(of_line("m"), number(9L))),
    may_grow="it is meant",
  )
  it_ends(boxes([turns], reads~), codes, "done")
}

///|
async test "one more: it is asked for before that one is counted" {
  let (reads, codes) = by_things(None)
  let program = (gate : @plan.CheckPlan, checks : Array[@plan.CheckPlan]) => {
    boxes([adds], reads~, checks~, gates=[when_full(gate)], wires=[
      on_new([fills]),
      on_full([
        nines(
          "n",
          2L,
          host=things(
            same(of_thing("n"), number(2L)),
            of=IdOf(Event),
            with_new=true,
          ),
        ),
      ]),
    ])
  }
  // It is there, and has no nines yet when it is asked how many have.
  it_ends(program(at_most("ready", 9L), []), codes, "and then a has added")
  it_ends(program(at_most("ready", 9L), [at_most("ready", 9L)]), codes, "done")
  it_ends(
    program(at_most("ready", 9L), [at_most("ready", 0L)]),
    codes,
    "too_much",
  )
  // This one has counted it from the beginning.
  it_ends(program(at_most("things", 9L), []), codes, "done")
  it_ends(program(at_most("things", 2L), []), codes, "too_many")
}

///|
async test "two more, by two rules: each has to be counted, and after it is there" {
  let (reads, codes) = by_things(None)
  let another = step("c", "Box", At(OwnRow), [
    new_thing(IdOf(Event), number(3L), kind=7L),
  ])
  let program = (
    steps : Array[@plan.StepPlan],
    then : Array[@plan.StepPlan],
    gate : @plan.CheckPlan,
    checks : Array[@plan.CheckPlan],
  ) => {
    ready_counts(
      boxes(steps, reads~, checks~, gates=[when_full(gate)], wires=[
        on_new([fills]),
        on_full(then),
      ]),
      same(of_line("kind"), number(7L)),
    )
  }
  let all = at_most("things", 9L)
  let sevens = at_most("ready", 9L)
  // One, then the count, then the other.
  it_ends(program([adds], [another], all, []), codes, "and then c has added")
  it_ends(program([adds], [another], all, [all]), codes, "done")
  it_ends(program([adds], [another], all, [sevens]), codes, "done")
  it_ends(program([adds], [another], sevens, [sevens]), codes, "a has added")
  // Both, then the count.
  let two = step("b", "Box", named, [new_thing(the_box, number(3L), kind=7L)])
  it_ends(program([adds, two], [], all, []), codes, "done")
  it_ends(
    program([adds, two], [], at_most("things", 3L), []),
    codes,
    "too_many",
  )
  // It counts one of the two only.
  it_ends(program([adds, two], [], sevens, []), codes, "a has added")
}

///|
async test "one more: what the decision hands over is its own, and what comes of it is not" {
  let nine : @plan.Ast = same(of_line("m"), number(9L))
  let (reads, codes) = by_things(Some(nine), gives=[(1L, 9L)])
  it_ends(boxes([], reads~), codes, "done")
  let (reads, codes) = by_things(Some(nine), gives=[(1L, 0L)])
  it_ends(boxes([], reads~), codes, "done")
  let turns = step("a", "Thing", At(OwnRow), [Set(put("m", number(9L)))])
  let program = (checks : Array[@plan.CheckPlan]) => {
    boxes([], reads~, checks~, wires=[on_new([turns])])
  }
  it_ends(program([]), codes, "and then a has added")
  it_ends(program([at_most("total", 99L)]), codes, "done")
}

///|
async test "one more: a new version that the decision gives is its own as well" {
  let (reads, _) = by_things(Some(same(of_line("m"), number(9L))))
  let reads = [
    ..reads,
    One(entity="Thing", key=None, columns=["n"], as_read=[]),
  ]
  let codes : @code.Codes = Map::from_array([
    (
      Decide("Go"),
      @code.Code::Decide(async fn(port, told) {
        guard told["box"] is Text(id) else { fail("there is no box") }
        guard port.all(0, id, except=None) is [] else {
          fail("one has nines already")
        }
        guard port.one(1, "t0") is Some(old) else { fail("there is no t0") }
        [
          Version(
            rewrite=0,
            id="t0",
            version=old.version,
            Map([("m", Int(9L))]),
          ),
        ]
      }),
    ),
  ])
  let writes = (effects : Array[@plan.EffectPlan]) => {
    step("a", "Thing", things(same(of_thing("n"), number(5L))), effects)
  }
  let program = (steps : Array[@plan.StepPlan]) => {
    let program = boxes(steps, reads~)
    whole({
      ..program,
      asks: [
        {
          ..program.asks[0],
          rewrites: [{ entity: "Thing", columns: ["m"], blind: None, }],
        },
      ],
    })
  }
  it_ends(program([writes([Rewrite(["m"])])]), codes, "done")
}

///|
async test "one of them is another: what is asked for has to count that one" {
  let (reads, codes) = by_things(None)
  let grows = step("a", "Thing", things(same(of_thing("n"), number(5L))), [
    Set(put("m", plus(of_thing("m"), number(1L)))),
  ])
  let ends = async fn(
    where_ : @plan.Ast,
    check : @plan.CheckPlan,
    so : String,
  ) {
    it_ends(
      ready_counts(boxes([grows], reads~, checks=[check]), where_),
      codes,
      so,
    )
  }
  let m = of_line("m")
  ends(yes, at_most("total", 99L), "done")
  ends(yes, at_most("total", 11L), "too_much")
  // It goes by `m`, and this one is not among them, neither before nor after.
  ends(same(m, number(9L)), at_most("ready", 9L), "a has changed that")
  // It was among them, or it has come to be.
  ends(same(m, number(5L)), at_most("ready", 9L), "done")
  ends(same(m, number(6L)), at_most("ready", 9L), "done")
  // It is the number of the other one.
  ends(yes, at_most("best", 99L), "a has changed that")
}
