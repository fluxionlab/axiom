// @meet.Rules one after the other, each of which goes through what the one before has made.

///|
priv struct Hall {
  n : @m.Field[Hall, Int64, @m.Fixed]
}

///|
let hall_pen : @m.Pen[Hall] = @m.pen(@m.name("Hall"), c => {
  n: c.col("n", @m.int),
})

///|
let hall : @m.Entity[Hall] = hall_pen.entity()

///|
priv struct Stool {
  hall : @m.Field[Stool, @m.Id[Hall], @m.Link]
  k : @m.Field[Stool, Int64, @m.Fixed]
  n : @m.Field[Stool, Int64, @m.Mutable]
}

///|
let stool_pen : @m.Pen[Stool] = @m.pen(
  @m.name("Stool"),
  c => {
    hall: c.refers("hall_id", hall.name),
    k: c.col("k", @m.int),
    n: c.mutable("n", @m.int),
  },
  keys=s => [@m.key([s.hall.col(), s.k.col()], or_refuse=taken_stool)],
)

///|
let stool : @m.Entity[Stool] = stool_pen.entity()

///|
let taken_stool : @m.Refusal = @m.refusal("taken_stool", status=409)

///|
priv struct Set_out {
  hall : @m.Field[Set_out, @m.Id[Hall], @m.Told]
}

///|
let set_out : @m.Interaction[Set_out, Unit, @m.System] = @m.interaction(
  "SetOut",
  who=@m.system,
  outcome=@m.done(),
  i => { hall: i.arg_id("hall_id", hall.name, @m.anyones()), },
)

///|
/// For the one with this number, one with the next.
fn next_of(i : Set_out, k : Int64, place : Int32?) -> @m.Step[Set_out] {
  let f = stool.f
  let step = @m.each(
    stool,
    within=f.hall,
    of=e => e[i.hall],
    where_=(x, _) => x[f.k].equals(@m.lit(k)),
    any_order="there is one",
    (x, _) => {
      @m.always(
        stool_pen.births(_ => {
          [
            f.hall.from(x[f.hall]),
            f.k.from(x[f.k] + @m.lit(1L)),
            f.n.from(x[f.n] + @m.lit(1L)),
          ]
        }),
      )
    },
  )
  match place {
    Some(place) => step.in_turn(place~, by=nothing_more())
    None => step
  }
}

///|
/// Puts this many rules beside each other, judges each and each two, and tells whom each meets and how many
/// steps it took.
fn judged_all(
  rules : (Set_out) -> Array[@m.Step[Set_out]],
) -> (Array[String], Int64) raise {
  let m = @m.module_("stools", [hall.part(), stool.part(), set_out.part()], wires=w => {
    w.when_asked(set_out, (i, _) => rules(i))
  })
  let all = @meet.Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
  guard all is [rules, ..] else { fail("no rules") }
  let out = []
  for layer in rules.layers() {
    for x, i in layer {
      if rules.alone(i) is [_, ..] {
        out.push("\{i}")
      }
      for j in layer[x + 1:] {
        if rules.pair(i, j) is Some(_) {
          out.push("\{i} \{j}")
        }
      }
    }
  }
  (out, rules.looked())
}

///|
/// Each goes through what the one before it has made. Of the last one nothing is said.
fn chain(many : Int32) -> (Array[String], Int64) raise {
  judged_all(i => {
    Array::makei(many, k => {
      next_of(i, k.to_int64(), if k == many - 1 { None } else { Some(k) })
    })
  })
}

///|
/// How much more it is with three times as many. There are nine times as many pairs then.
fn more_by(of : (Int32) -> (Array[String], Int64) raise) -> Double raise {
  let few = of(10).1
  let many = of(30).1
  many.to_double() / few.to_double()
}

///|
/// This one took a quarter of an hour, for with each rule before it there were twice as many cases: whether the
/// row that one goes through is this one or that one. But the third goes through the third, and says so.
test "the last of a chain meets the one before it and nobody else, however long it is" {
  assert_eq(chain(3).0, ["1 2"])
  assert_eq(chain(10).0, ["8 9"])
  let more = more_by(chain)
  guard more < 65.0 else { fail("\{more} times as much for thrice as many") }
}

///|
/// Each adds to what stands in the one with its own number, or all of them write into one and the same.
fn sets_number(i : Set_out, k : Int64, to : Int64) -> @m.Step[Set_out] {
  let f = stool.f
  @m.at(
    stool,
    e => {
      @m.by_key(
        [f.hall.matches(e[i.hall]), f.k.matches(@m.lit(k))],
        missing=@m.skip(why="there is none"),
      )
    },
    (x, _) => @m.always(stool_pen.apply(x.set(f.n, @m.lit(to)))),
  )
}

///|
test "rules that have nothing to do with each other, and rules that all write into one row" {
  let own = (many : Int32) => {
    judged_all(i => {
      Array::makei(many, k => sets_number(i, k.to_int64(), k.to_int64()))
    })
  }
  assert_eq(own(30).0, [])
  let more = more_by(own)
  guard more < 12.0 else { fail("\{more} times as much for thrice as many") }
  let one = (many : Int32) => {
    judged_all(i => Array::makei(many, k => sets_number(i, 1L, k.to_int64())))
  }
  assert_eq(one(30).0.length(), 30 * 29 / 2)
  let more = more_by(one)
  guard more < 12.0 else { fail("\{more} times as much for thrice as many") }
}
