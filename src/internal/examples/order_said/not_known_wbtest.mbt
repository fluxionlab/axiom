// Which row a rule finds is not known where somebody before it may have changed what it looks for. That is asked
// for only where somebody can have been before it, and what is not known of two rows does not make them one.

///|
struct Rack {
  most : @m.Field[Rack, Int64, @m.Mutable]
}

///|
let rack_pen : @m.Pen[Rack] = @m.pen(@m.name("Rack"), c => {
  most: c.mutable("most", @m.int),
})

///|
let rack : @m.Entity[Rack] = rack_pen.entity()

///|
struct Cup {
  rack : @m.Field[Cup, @m.Id[Rack], @m.Link]
  k : @m.Field[Cup, Int64, @m.Fixed]
  k2 : @m.Field[Cup, Int64, @m.Fixed]
  n : @m.Field[Cup, Int64, @m.Mutable]
  m : @m.Field[Cup, Int64, @m.Mutable]
}

///|
let cup_pen : @m.Pen[Cup] = @m.pen(
  @m.name("Cup"),
  c => {
    rack: c.refers("rack_id", rack.name),
    k: c.col("k", @m.int),
    k2: c.col("k2", @m.int),
    n: c.mutable("n", @m.int),
    m: c.mutable("m", @m.int),
  },
  keys=c => [@m.key([c.rack.col(), c.k.col()], or_refuse=bad)],
)

///|
let cup : @m.Entity[Cup] = cup_pen.entity()

///|
struct Wash {
  one : @m.Field[Wash, @m.Id[Cup], @m.Found]
  here : @m.Field[Wash, @m.Id[Rack], @m.Found]
  there : @m.Field[Wash, @m.Id[Rack], @m.Found]
}

///|
/// What puts a rule at its place among those that meet in a cup, or leaves it without one.
type Turn = (@m.Cases[Cup, Wash]) -> @m.Cases[Cup, Wash]

///|
/// Two rules that one payload causes, each at its place.
fn told_of_two(
  steps : (Wash, Turn, Turn) -> (@m.Step[Wash], @m.Step[Wash]),
  places : (Int32, Int32)?,
  both~ : Bool = true,
) -> String raise {
  let wash : @m.Interaction[Wash, Unit, @m.System] = @m.interaction(
    "Wash",
    who=@m.system,
    outcome=@m.done(),
    i => {
      one: i.arg_row("one", cup.name, missing=bad),
      here: i.arg_row("here", rack.name, missing=bad),
      there: i.arg_row("there", rack.name, missing=bad),
    },
  )
  let turn = (place : Int32?) => {
    (cases : @m.Cases[Cup, Wash]) => in_its_turn(cup_pen, place, cases)
  }
  let m = @m.module_("cups", [rack.part(), cup.part(), wash.part()], wires=w => {
    w.when_asked(wash, (i, _) => {
      let (a, b) = steps(
        i,
        turn(places.map(p => p.0)),
        turn(places.map(p => p.1)),
      )
      [a, b]
    })
  })
  let program = @check.program([m.plan(@kernel.Cap::mint())])
  guard Rules::of(program).iter().find_first(r => r.root().contains("Wash"))
    is Some(rules) &&
    rules.layers() is [[i, j, ..], ..] else {
    fail("no rules of Wash")
  }
  if both {
    tells(rules.pair(i, j))
  } else {
    match rules.alone(j) {
      [one, ..] => tells(Some(one))
      [] => "nothing to say"
    }
  }
}

///|
/// The first gives a cup another number and makes one; the second looks for the cup that has the number for
/// its key.
fn by_the_number(
  i : Wash,
  first : Turn,
  second : Turn,
) -> (@m.Step[Wash], @m.Step[Wash]) {
  let f = cup.f
  (
    @m.at(cup, e => @m.by_id(e[i.one]), (x, _) => {
      first(
        @m.always(
          cup_pen.apply(x.set(f.n, @m.lit(5L)), more=[
            cup_pen.born(_ => {
              [
                f.rack.from(x[f.rack]),
                f.k.from(@m.lit(9L)),
                f.k2.from(@m.lit(0L)),
                f.n.from(@m.lit(0L)),
                f.m.from(@m.lit(0L)),
              ]
            }),
          ]),
        ),
      )
    }),
    @m.at(
      cup,
      e => {
        @m.by_key(
          [f.rack.matches(e[i.here]), f.k.matches(e[i.one.then(f.n)])],
          missing=@m.skip(why="there is none"),
        )
      },
      (x, _) => second(@m.always(cup_pen.apply(x.set(f.m, x[f.n])))),
    ),
  )
}

///|
test "what is looked for is not known only if somebody before it may have changed it" {
  // Of one place and one cause: neither finds what the other has done.
  inspect(
    told_of_two(by_the_number, Some((0, 0))),
    content="other places: one row has caused both",
  )
  // The order is said, and nothing has to be asked.
  inspect(told_of_two(by_the_number, Some((0, 1))), content="nothing to say")
}

///|
/// The first makes a cup and gives another a number; the second goes through one rack or the other, by what that
/// number is, and does something to each cup.
fn by_the_rack(
  i : Wash,
  first : Turn,
  second : Turn,
) -> (@m.Step[Wash], @m.Step[Wash]) {
  let f = cup.f
  (
    @m.at(cup, e => @m.by_id(e[i.one]), (x, e) => {
      first(
        @m.always(
          cup_pen.apply(x.set(f.n, @m.lit(5L)), more=[
            cup_pen.born(_ => {
              [
                f.rack.from(e[i.there]),
                f.k.from(@m.lit(9L)),
                f.k2.from(@m.lit(0L)),
                f.n.from(@m.lit(0L)),
                f.m.from(@m.lit(0L)),
              ]
            }),
          ]),
        ),
      )
    }),
    @m.each(
      cup,
      within=f.rack,
      of=e => {
        @m.choose(e[i.one.then(f.n)].less(@m.lit(3L)), e[i.here], e[i.there])
      },
      where_=(_, _) => @m.lit(true),
      through=@m.any_order(why="each on its own"),
      (x, _) => second(@m.always(cup_pen.apply(x.set(f.m, x[f.n])))),
    ),
  )
}

///|
test "two of one set are two rows, whatever is known of them" {
  inspect(
    told_of_two(by_the_rack, Some((0, 1)), both=false),
    content="nothing to say",
  )
}

///|
/// Both give the cup in the payload a number of its own: the one it has here.
fn both_give(
  one : (@m.Host[Cup, Wash]) -> @m.Expr[Cup, Wash, Int64],
  other : (@m.Host[Cup, Wash]) -> @m.Expr[Cup, Wash, Int64],
) -> String raise {
  let f = cup.f
  let gives = (
    i : Wash,
    what : (@m.Host[Cup, Wash]) -> @m.Expr[Cup, Wash, Int64],
  ) => {
    @m.at(cup, e => @m.by_id(e[i.one]), (x, _) => {
      @m.always(cup_pen.apply(x.set(f.n, what(x))))
    })
  }
  told_of_two((i, _, _) => (gives(i, one), gives(i, other)), None)
}

///|
test "what never changes of the row that is written is one value for both, if both say it in one way" {
  let f = cup.f
  inspect(
    both_give(x => x[f.k], x => x[f.k]),
    content="say which is first: Cup.n",
  )
  inspect(
    both_give(x => x[f.k] + @m.lit(1L), x => x[f.k] + @m.lit(1L)),
    content="say which is first: Cup.n",
  )
  // Two columns that never change may hold two numbers.
  inspect(
    both_give(x => x[f.k], x => x[f.k2]),
    content="say which is first: Cup.n",
  )
  // Somebody may change this one in between.
  inspect(
    both_give(x => x[f.m], x => x[f.m]),
    content="say which is first: Cup.n",
  )
}
