// Rows that lead to others of their own kind.

///|
priv struct Rung {
  up : @m.Field[Rung, @m.Id[Rung]?, @m.Link]
  /// A second one that it leads to: what holds of one way up holds of two that are taken in turn.
  rail : @m.Field[Rung, @m.Id[Rung]?, @m.Link]
  n : @m.Field[Rung, Int64, @m.Mutable]
}

///|
let rung_name : @m.Name[Rung] = @m.name("Rung")

///|
let rung_pen : @m.Pen[Rung] = @m.pen(rung_name, c => {
  up: c.refers_opt("up_id", rung_name),
  rail: c.refers_opt("rail_id", rung_name),
  n: c.mutable("n", @m.int),
})

///|
let rung : @m.Entity[Rung] = rung_pen.entity()

///|
priv struct Climb {
  a : @m.Field[Climb, @m.Id[Rung], @m.Found]
  b : @m.Field[Climb, @m.Id[Rung], @m.Found]
}

///|
let no_rung : @m.Refusal = @m.refusal("no_rung")

///|
let climb : @m.Interaction[Climb, Unit, @m.System] = @m.interaction(
  "Climb",
  who=@m.system,
  outcome=@m.done(),
  i => {
    a: i.arg_row("a", rung_name, missing=no_rung, on_its_own="for this example"),
    b: i.arg_row("b", rung_name, missing=no_rung, on_its_own="for this example"),
  },
)

///|
/// The number of a rung, of the one above it, or of the one above that one.
fn number_of(
  of : @m.Field[Climb, @m.Id[Rung], @m.Found],
  ups : Int32,
  n : Int64,
) -> @m.Step[Climb] {
  let up = rung.f.up
  let then = (x : @m.Host[Rung, Climb]) => {
    rung_pen.apply(x.set(rung.f.n, @m.lit(n)))
  }
  let none = @m.skip(why="it is the highest")
  match ups {
    0 => @m.at(rung, e => @m.by_id(e[of]), (x, _) => @m.always(then(x)))
    1 =>
      @m.at(rung, e => @m.by_maybe(e[of.then(up)], none~), (x, _) => {
        @m.always(then(x))
      })
    _ =>
      @m.at(rung, e => @m.by_maybe(e[of.then(up).maybe_then_opt(up)], none~), (
        x,
        _,
      ) => @m.always(then(x)))
  }
}

///|
fn climbs(steps : (Climb) -> Array[@m.Step[Climb]]) -> String raise {
  let m = @m.module_("rungs", [rung.part(), climb.part()], wires=w => {
    w.when_asked(climb, (i, _) => steps(i))
  })
  let all = Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
  guard all is [rules, ..] else { fail("no rules") }
  tells(rules.pair(0, 1))
}

///|
test "no row is above itself, however far one goes up" {
  inspect(
    climbs(i => [number_of(i.a, 0, 1L), number_of(i.a, 1, 2L)]),
    content="say which is first: Rung.n",
  )
  inspect(
    climbs(i => [number_of(i.a, 0, 1L), number_of(i.a, 2, 2L)]),
    content="say which is first: Rung.n",
  )
  inspect(
    climbs(i => [number_of(i.a, 1, 1L), number_of(i.a, 2, 2L)]),
    content="say which is first: Rung.n",
  )
  // Two may lead to one, and one of two that are given may be above the other.
  inspect(
    climbs(i => [number_of(i.a, 1, 1L), number_of(i.b, 1, 2L)]),
    content="say which is first: Rung.n",
  )
  inspect(
    climbs(i => [number_of(i.a, 0, 1L), number_of(i.b, 2, 2L)]),
    content="say which is first: Rung.n",
  )
}

///|
/// The number of the one that one comes to this way.
fn number_there(
  way : @m.Field[Climb, @m.Id[Rung]?, @m.Walked[@m.Link]],
  n : Int64,
) -> @m.Step[Climb] {
  @m.at(rung, e => @m.by_maybe(e[way], none=@m.skip(why="it is the highest")), (
    x,
    _,
  ) => @m.always(rung_pen.apply(x.set(rung.f.n, @m.lit(n)))))
}

///|
test "nor is it above itself by one way up and then by another" {
  let { up, rail, .. } = rung.f
  let both = (
    one : (Climb) -> @m.Step[Climb],
    other : (Climb) -> @m.Step[Climb],
  ) => climbs(i => [one(i), other(i)])
  let itself = (i : Climb) => number_of(i.a, 0, 1L)
  let there = (first, second) => {
    (i : Climb) => number_there(i.a.then(first).maybe_then_opt(second), 2L)
  }
  inspect(both(itself, there(up, rail)), content="say which is first: Rung.n")
  inspect(both(itself, there(rail, up)), content="say which is first: Rung.n")
  inspect(
    both(i => number_there(i.a.then(up), 1L), there(up, rail)),
    content="say which is first: Rung.n",
  )
  // The two ways may lead to one row, and one of them may lead over the other.
  inspect(
    both(i => number_there(i.a.then(up), 1L), i => {
      number_there(i.a.then(rail), 2L)
    }),
    content="say which is first: Rung.n",
  )
  inspect(
    both(i => number_there(i.a.then(up), 1L), there(rail, up)),
    content="say which is first: Rung.n",
  )
  inspect(
    both(
      i => number_there(i.a.then(rail).maybe_then_opt(up), 1L),
      there(up, rail),
    ),
    content="say which is first: Rung.n",
  )
}
