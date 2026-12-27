// Rules one after the other, each of which goes through what the one before has made.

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
let taken_stool : @m.Refusal = @m.refusal("taken_stool")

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
  @m.each(
    stool,
    within=f.hall,
    of=e => e[i.hall],
    where_=(x, _) => x[f.k].equals(@m.lit(k)),
    through=stool_pen.rows_in_turn(),
    (x, _) => {
      in_its_turn(
        stool_pen,
        place,
        @m.always(
          stool_pen.births(_ => {
            [
              f.hall.from(x[f.hall]),
              f.k.from(x[f.k] + @m.lit(1L)),
              f.n.from(x[f.n] + @m.lit(1L)),
            ]
          }),
        ),
      )
    },
  )
}

///|
/// Puts this many rules beside each other, judges each and each two, and tells whom each meets.
fn judged_all(
  rules : (Set_out) -> Array[@m.Step[Set_out]],
) -> Array[String] raise {
  let m = @m.module_("stools", [hall.part(), stool.part(), set_out.part()], wires=w => {
    w.when_asked(set_out, (i, _) => rules(i))
  })
  let all = Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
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
  out
}

///|
/// Each goes through what the one before it has made. Of the last one nothing is said.
fn chain(many : Int32) -> Array[String] raise {
  judged_all(i => {
    Array::makei(many, k => {
      next_of(i, k.to_int64(), if k == many - 1 { None } else { Some(k) })
    })
  })
}

///|
/// That this one goes through a row of its own number and no other is not told by the columns: it meets every one before
/// it, and those have all said when they have their turns.
test "the last of a chain, of which nothing is said, meets each of those before it, and they do not meet" {
  assert_eq(chain(3), ["0 2", "1 2"])
  assert_eq(chain(10), Array::makei(9, k => "\{k} 9"))
  // Were there twice as many cases with each rule more, this one would not come to an end: it once took a quarter of an hour.
  assert_eq(chain(30), Array::makei(29, k => "\{k} 29"))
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
test "rules that each write into a row of its own meet like rules that all write into one" {
  let every_two = 30 * 29 / 2
  let own = judged_all(i => {
    Array::makei(30, k => sets_number(i, k.to_int64(), k.to_int64()))
  })
  assert_eq(own.length(), every_two)
  let one = judged_all(i => {
    Array::makei(30, k => sets_number(i, 1L, k.to_int64()))
  })
  assert_eq(one, own)
}
