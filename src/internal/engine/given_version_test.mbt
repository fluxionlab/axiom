// A decision gives a new version of a row, and a rule writes it down. What the row comes to by that alone the
// decision has put there itself. Whatever else is written of it is what a rule has done: in another rule, in the
// same one beside the version, or in another branch of a rule that could have written it down.

///|
/// The decision goes by the things for which `where_` holds, and gives new versions of these: each its `m`.
fn versions_of(
  where_ : @plan.Ast,
  gives : Array[(String, Int64)],
) -> (Array[@plan.GuardedPlan], @code.Codes) {
  let (reads, _) = by_things(Some(where_))
  let codes : @code.Codes = Map::from_array([
    (
      Decide("Go"),
      @code.Code::Decide(async fn(port, told) {
        guard told["box"] is Text(id) else { fail("there is no box") }
        ignore(port.all(0, id, except=None))
        let out : Array[@code.Given] = []
        for one in gives {
          guard port.one(1, one.0) is Some(old) else {
            fail("there is no \{one.0}")
          }
          out.push(
            Version(
              rewrite=0,
              id=one.0,
              version=old.version,
              Map([("m", Int(one.1))]),
            ),
          )
        }
        out
      }),
    ),
  ])
  (
    [
      ..reads,
      One(entity="Thing", key=None, columns=["n"], as_read=[("m", "as it was")]),
    ],
    codes,
  )
}

///|
/// There are t0 with 5 in `n` and `m`, and t1 with 6.
async fn version_ends(
  name : String,
  where_ : @plan.Ast,
  gives : Array[(String, Int64)],
  so : String,
  checks~ : Array[@plan.CheckPlan] = [],
  gates~ : Array[@plan.GatePlan] = [],
  wires~ : Array[@plan.WirePlan] = [],
  steps : Array[@plan.StepPlan],
) -> Unit {
  let (reads, codes) = versions_of(where_, gives)
  let program = boxes(steps, reads~, checks~, gates~, wires~)
  let program = whole({
    ..program,
    asks: [
      {
        ..program.asks[0],
        rewrites: [{ entity: "Thing", columns: ["m"], blind: None, }],
      },
    ],
  })
  it_ends(program, codes, so) catch {
    error => fail("\{name}: \{error}")
  }
}

///|
let writes_it : @plan.EffectPlan = Rewrite(["m"])

///|
let ninth : @plan.EffectPlan = Set(put("k", number(9L)))

///|
/// Those with nine in `k`, which no version says anything of.
let of_nines : @plan.Ast = same(of_line("k"), number(9L))

///|
fn when(
  one : @plan.StepPlan,
  cond : @plan.Ast,
  effects : Array[@plan.EffectPlan],
  otherwise : @plan.ThenPlan,
) -> @plan.StepPlan {
  {
    ..one,
    arms: [
      { if_: When(cond), then: Apply(effects), },
      { if_: Otherwise, then: otherwise, },
    ],
  }
}

///|
fn to_the_first(
  name : String,
  effects : Array[@plan.EffectPlan],
) -> @plan.StepPlan {
  step(name, "Thing", things(same(of_thing("n"), number(5L))), effects)
}

///|
async test "a version: what is written beside it the decision has not given" {
  let seven = [("t0", 7L)]
  version_ends(
    "it is written down, and nothing else",
    of_nines,
    seven,
    "done",
    [to_the_first("a", [writes_it])],
  )
  version_ends("another rule", of_nines, seven, "and then b has added t0", [
    stands(to_the_first("a", [writes_it]), 1),
    stands(to_the_first("b", [ninth]), 2),
  ])
  let beside = [to_the_first("a", [writes_it, ninth])]
  version_ends(
    "the same rule", of_nines, seven, "and then a has added t0", beside,
  )
  version_ends(
    "the same rule, and it is counted",
    of_nines,
    seven,
    "done",
    checks=[at_most("things", 9L)],
    beside,
  )
  // The first time it is written down, and the second time, as it is 7 by then, the other is done.
  let either = (name : String) => {
    when(
      to_the_first(name, []),
      same(of_thing("m"), number(5L)),
      [writes_it],
      Apply([ninth]),
    )
  }
  version_ends("the other branch", of_nines, seven, "and then b has added t0", [
    stands(either("a"), 1),
    stands(either("b"), 2),
  ])
}

///|
async test "a version: of two rows only that one is told which a rule has written more of" {
  let one = when(
    step("a", "Thing", things(yes), []),
    same(of_thing("n"), number(6L)),
    [writes_it, ninth],
    Apply([writes_it]),
  )
  let two = [("t0", 7L), ("t1", 8L)]
  version_ends("the second", of_nines, two, "and then a has added t1", [one])
  // By what it gives both are among them, whatever else is written.
  let seven : @plan.Ast = Apply(AtMost, [number(7L), of_line("m")])
  version_ends("both by themselves", seven, two, "done", [one])
}

///|
async test "a version: what the decision has given is its own, whatever else the rule writes" {
  let nine = same(of_line("m"), number(9L))
  version_ends("beside", nine, [("t0", 9L)], "done", [
    to_the_first("a", [writes_it, ninth]),
  ])
  // It takes both.
  let both : @plan.Ast = Apply(And, [nine, of_nines])
  version_ends("half of it", both, [("t0", 9L)], "and then a has added t0", [
    to_the_first("a", [writes_it, ninth]),
  ])
  // A rule has made it nine before that.
  version_ends("a rule was first", nine, [("t0", 9L)], "done", [
    stands(to_the_first("a", [Set(put("m", number(9L)))]), 1),
    stands(to_the_first("b", [writes_it]), 2),
  ])
}

///|
async test "a version: whether it fits hangs on another row" {
  let as_noted = same(
    of_line("m"),
    cell(Line, "Thing", "note", Int, hops=[
      { via: "box", to: "Box", maybe: false, now: false, },
    ]),
  )
  let notes = step("a", "Box", named, [Set(put("note", number(9L)))])
  // The note is 0 when the decision is taken.
  version_ends("as it was", as_noted, [("t0", 0L)], "done", [
    to_the_first("b", [writes_it, ninth]),
  ])
  version_ends(
    "another since",
    as_noted,
    [("t0", 9L)],
    "and then b has added t0",
    [stands(notes, 1), stands(to_the_first("b", [writes_it]), 2)],
  )
  version_ends("another afterwards", as_noted, [("t0", 9L)], "has added t0", [
    stands(to_the_first("b", [writes_it]), 1),
    stands(notes, 2),
  ])
}

///|
/// The decision goes by the things that have what their box notes, and gives a new version of the box. Those that
/// come in by that alone it has let in itself, and not those that come in by what the rule writes beside it.
async test "a version: others come in by it, or by what is written beside it" {
  let as_noted = same(
    of_line("m"),
    cell(Line, "Thing", "note", Int, hops=[
      { via: "box", to: "Box", maybe: false, now: false, },
    ]),
  )
  let goes = async fn(
    name : String,
    column : String,
    effects : Array[@plan.EffectPlan],
    so : String,
  ) {
    let (reads, _) = by_things(Some(as_noted))
    let codes : @code.Codes = Map::from_array([
      (
        Decide("Go"),
        @code.Code::Decide(async fn(port, told) {
          guard told["box"] is Text(id) else { fail("there is no box") }
          ignore(port.all(0, id, except=None))
          guard port.one(1, id) is Some(old) else { fail("there is no box") }
          [
            Version(
              rewrite=0,
              id~,
              version=old.version,
              Map([(column, Int(5L))]),
            ),
          ]
        }),
      ),
    ])
    let program = boxes(
      [step("a", "Box", named, effects)],
      reads=[..reads, One(entity="Box", key=None, columns=["sum"], as_read=[])],
    )
    let program = whole({
      ..program,
      asks: [
        {
          ..program.asks[0],
          rewrites: [{ entity: "Box", columns: [column], blind: None, }],
        },
      ],
    })
    it_ends(program, codes, so) catch {
      error => fail("\{name}: \{error}")
    }
  }
  goes("by it", "note", [Rewrite(["note"])], "done")
  goes(
    "beside it",
    "sum",
    [Rewrite(["sum"]), Set(put("note", number(5L)))],
    "has added t0",
  )
}

///|
/// A row the decision hands over is there before any rule. What a rule makes of it, be it the one of its birth,
/// is not the decision's.
async test "a new row: what a rule writes of it is not the decision's" {
  let nine = same(of_line("m"), number(9L))
  let both : @plan.Ast = Apply(And, [nine, of_nines])
  let on_birth = (effects : Array[@plan.EffectPlan]) => {
    [on_new([step("a", "Thing", At(OwnRow), effects)])]
  }
  let (reads, codes) = by_things(Some(both), gives=[(1L, 9L)])
  it_ends(
    boxes([], reads~, wires=on_birth([ninth])),
    codes,
    "and then a has added",
  )
  it_ends(
    boxes([], reads~, wires=on_birth([ninth]), checks=[at_most("things", 9L)]),
    codes,
    "done",
  )
  let (reads, codes) = by_things(Some(nine), gives=[(1L, 9L)])
  it_ends(boxes([], reads~, wires=on_birth([ninth])), codes, "done")
}

///|
/// A decision goes by what each thing of the box holds, and then one of them grows. That is right where something
/// goes through them once more, and refuses; through all of them, and not through that one alone.
async test "one of them is another: a rule that goes through some of them has not gone through all" {
  let (reads, codes) = by_things(None)
  let grows = to_the_first("a", [Set(put("m", plus(of_thing("m"), number(1L))))])
  let goes = async fn(which : @plan.Ast, so : String) {
    let looks = {
      ..step("b", "Thing", things(which, of=IdOf(Event)), []),
      arms: [
        {
          if_: When(Apply(AtMost, [number(99L), of_thing("m")])),
          then: Refuse(refusal("too_much")),
        },
        { if_: Otherwise, then: Skip(Some("it is fine")), },
      ],
    }
    let moves = step("m", "Box", named, [
      Moves(column="state", from=["Open"], to="Full", or_refuse=None),
    ])
    it_ends(boxes([grows, moves], reads~, wires=[on_full([looks])]), codes, so)
  }
  goes(yes, "done")
  goes(same(of_thing("n"), number(5L)), "a has changed that")
  goes(same(of_thing("n"), number(6L)), "a has changed that")
}
