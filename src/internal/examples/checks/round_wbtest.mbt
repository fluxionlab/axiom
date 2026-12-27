///|
/// A rung of a ladder. It leads to the one above it and to its rail, and shows two numbers that stand
/// somewhere else.
priv struct Rung {
  up : @m.Field[Rung, @m.Id[Rung]?, @m.Link]
  rail : @m.Field[Rung, @m.Id[Rail], @m.Link]
  n : @m.Field[Rung, Int64, @m.Mutable]
  above : @m.Field[Rung, Int64, @m.Derived]
  one : @m.Field[Rung, Int64?, @m.Derived]
  two : @m.Field[Rung, Int64?, @m.Derived]
}

///|
let rung_name : @m.Name[Rung] = @m.name("Rung")

///|
let rung_pen : @m.Pen[Rung] = @m.pen(rung_name, c => {
  up: c.refers_opt("up_id", rung_name),
  rail: c.refers("rail_id", rail_name),
  n: c.mutable("n", @m.int),
  above: c.derived("above", @m.int),
  one: c.derived("one", @m.opt(@m.int)),
  two: c.derived("two", @m.opt(@m.int)),
})

///|
let rung : @m.Entity[Rung] = rung_pen.entity()

///|
/// A rail leads to a rung as well, and shows a number of its rungs.
priv struct Rail {
  lowest : @m.Field[Rail, @m.Id[Rung]?, @m.Link]
  sum : @m.Field[Rail, Int64, @m.Derived]
  shows : @m.Field[Rail, Int64?, @m.Derived]
}

///|
let rail_name : @m.Name[Rail] = @m.name("Rail")

///|
let rail_pen : @m.Pen[Rail] = @m.pen(rail_name, c => {
  lowest: c.refers_opt("lowest_id", rung_name),
  sum: c.derived("sum", @m.int),
  shows: c.derived("shows", @m.opt(@m.int)),
})

///|
let rail : @m.Entity[Rail] = rail_pen.entity()

///|
fn ladder(
  one : @m.Formula[Rung, Int64?, @m.Derived],
  two : @m.Formula[Rung, Int64?, @m.Derived],
  shows : @m.Formula[Rail, Int64?, @m.Derived],
) -> Array[@m.Module] {
  bulbs([rung.part(), rail.part()], wires=w => {
    w.compute(rung.f.one, one)
    w.compute(rung.f.two, two)
    w.compute(rail.f.shows, shows)
    // How many rungs lead to it, and the sum of all at one rail.
    w.compute(
      rung.f.above,
      @m.count(rung, by=rung.f.up.present(), where_=_ => @m.lit(true)),
    )
    w.compute(rail.f.sum, @m.sum(rung, by=rung.f.rail, value=x => x[rung.f.n]))
  })
}

///|
/// Of a rung: a total may not go by a computed column as it is written, but a condition with a name may.
let rung_shows : @m.Condition[Rung] = @m.condition("shows", of=rung, r => {
  r[rung.f.one].is_none().negate()
})

///|
fn looks_itself_up(column : String, way : String) -> String {
  "C8 \{column}: is looked up by way of itself: \{way}. No row holds it; look up a column that a row is given, or one that is counted"
}

///|
/// A column that is looked up may lead to another that is, and to a row of its own kind. What it may not
/// is to come back to itself.
let round : Array[Example] = {
  let r = rung.f
  let above = (of : @m.Field[Rung, Int64?, @m.Derived]) => {
    @m.lookup(r.up.maybe_then_opt(of))
  }
  let n_above = @m.lookup(r.up.maybe_then(r.n))
  let n_lowest = @m.lookup(rail.f.lowest.maybe_then(r.n))
  [
    no(
      "round_1",
      "a column of the row above, which is this same column",
      ladder(above(r.one), n_above, n_lowest),
      [looks_itself_up("Rung.one", "Rung.one by Rung.one")],
    ),
    no(
      "round_2",
      "two columns, each of which is the other one of the row above",
      ladder(above(r.two), above(r.one), n_lowest),
      [
        looks_itself_up("Rung.one", "Rung.one by Rung.two by Rung.one"),
        looks_itself_up("Rung.two", "Rung.two by Rung.one by Rung.two"),
      ],
    ),
    no(
      "round_3",
      "by a row of another kind and back",
      ladder(
        @m.lookup(r.rail.then(rail.f.shows)),
        n_above,
        @m.lookup(rail.f.lowest.maybe_then_opt(r.one)),
      ),
      [
        looks_itself_up("Rail.shows", "Rail.shows by Rung.one by Rail.shows"),
        looks_itself_up("Rung.one", "Rung.one by Rail.shows by Rung.one"),
      ],
    ),
    no(
      "round_4",
      "one that only leads to two that go round: it is told of these two alone",
      ladder(
        @m.lookup(r.rail.then(rail.f.shows)),
        above(r.one),
        @m.lookup(rail.f.lowest.maybe_then_opt(r.one)),
      ),
      [
        looks_itself_up("Rail.shows", "Rail.shows by Rung.one by Rail.shows"),
        looks_itself_up("Rung.one", "Rung.one by Rail.shows by Rung.one"),
      ],
    ),
    no(
      "round_5",
      "looked up in the rail, which goes by it to count its rungs",
      ladder(
        @m.lookup(r.rail.then(rail.f.shows)),
        n_above,
        @m.latest(rung, by=r.rail, value=x => x[r.n], order=x => x[r.n], where_=x => {
          x.holds(rung_shows)
        }),
      ),
      [
        "C8 Rail.shows: asks Rung.one, which is computed itself, and is not computed anew when that one changes: it can only go by columns Rung is given itself",
      ],
    ),
    yes(
      "round_6",
      "another column of a row of its own kind",
      ladder(n_above, n_above, n_lowest),
    ),
    yes(
      "round_7",
      "one that is looked up, which is another column of the row above",
      ladder(above(r.two), n_above, n_lowest),
    ),
    yes(
      "round_8",
      "what is counted at a row of its own kind",
      ladder(@m.lookup(r.up.maybe_then(r.above)), n_above, n_lowest),
    ),
    yes(
      "round_9",
      "by the rail to a rung, and there to the rung above",
      ladder(
        n_above,
        @m.lookup(r.rail.then(rail.f.shows)),
        @m.lookup(rail.f.lowest.maybe_then_opt(r.one)),
      ),
    ),
  ]
}
