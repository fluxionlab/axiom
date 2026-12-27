// A row goes, and those in it go along.

///|
priv struct Box {
  n : @m.Field[Box, Int64, @m.Mutable]
}

///|
let box_pen : @m.Pen[Box] = @m.pen(@m.name("Box"), c => {
  n: c.mutable("n", @m.int),
})

///|
let box : @m.Entity[Box] = box_pen.entity()

///|
priv struct Thing {
  box : @m.Field[Thing, @m.Id[Box], @m.Link]
  k : @m.Field[Thing, Int64, @m.Fixed]
  n : @m.Field[Thing, Int64, @m.Mutable]
}

///|
let thing_pen : @m.Pen[Thing] = @m.pen(
  @m.name("Thing"),
  c => {
    box: c.refers("box_id", box.name, on_remove=@m.RemoveToo),
    k: c.col("k", @m.int),
    n: c.mutable("n", @m.int),
  },
  keys=t => [@m.key([t.k.col()], or_refuse=bad_game)],
)

///|
let thing : @m.Entity[Thing] = thing_pen.entity()

///|
priv struct Clear {
  box : @m.Field[Clear, @m.Id[Box], @m.Found]
}

///|
let clear : @m.Interaction[Clear, Unit, @m.System] = @m.interaction(
  "Clear",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let why = "for this example"
    { box: i.arg_row("box", box.name, missing=gone, on_its_own=why), }
  },
)

///|
/// The box goes, the thing with the number 8 is given a five, and the box is given a one.
fn cleared(places : (Int32, Int32), box_places : (Int32?, Int32?)) -> @m.Module {
  @m.module_("boxes", [box.part(), thing.part(), clear.part()], wires=w => {
    w.when_asked(clear, (i, _) => {
      [
        @m.at(box, e => @m.by_id(e[i.box]), (x, _) => {
          thing_pen.in_turn(
            place=places.0,
            in_its_turn(
              box_pen,
              box_places.0,
              @m.always(box_pen.apply(x.remove())),
            ),
          )
        }),
        @m.at(
          thing,
          _ => {
            @m.by_key(
              [thing.f.k.matches(@m.lit(8L))],
              missing=@m.skip(why="there is none"),
            )
          },
          (x, _) => {
            thing_pen.in_turn(
              place=places.1,
              @m.always(thing_pen.apply(x.set(thing.f.n, @m.lit(5L)))),
            )
          },
        ),
        @m.at(box, e => @m.by_id(e[i.box], missing=@m.skip(why="it is gone")), (
          x,
          _,
        ) => {
          in_its_turn(
            box_pen,
            box_places.1,
            @m.always(box_pen.apply(x.set(box.f.n, @m.lit(1L)))),
          )
        }),
      ]
    })
  })
}

///|
/// The thing leaves its number to nobody if it has gone along; and it is the thing that has it, never the box, which has
/// a column with the same name as well.
async test "whoever goes along leaves the key, and the row it went along with does not get it" {
  let all = Rules::of(
    @check.program([cleared((0, 1), (None, None)).plan(@kernel.Cap::mint())]),
  )
  guard all is [rules, ..] else { fail("no rules") }
  inspect(
    tells(rules.pair(0, 2)),
    content="say which is first: which Box there are",
  )
  inspect(tells(rules.pair(1, 2)), content="nothing to say")
  // The thing 8 is in the box that goes, or in the other one.
  for inside in [true, false] {
    let left = if inside { "9 0" } else { "8 5, 9 0" }
    for of_box in orders {
      for of_thing in [(0, 1), (1, 0)] {
        ends(
          "8 is in it \{inside}",
          by_order(of_box, "3 0 | \{left}", "3 0 | \{left}"),
          cleared(of_thing, of_box),
          [("Box", "\"n\", 0"), ("Thing", "\"k\", \"n\"")],
          async fn(t) {
            let one = t.seed(box, [@trial.holds(box.f.n, 0L)])
            let other = t.seed(box, [@trial.holds(box.f.n, 3L)])
            for its in [(8L, if inside { one } else { other }), (9L, other)] {
              ignore(
                t.seed(thing, [
                  @trial.holds(thing.f.box, its.1),
                  @trial.holds(thing.f.k, its.0),
                  @trial.holds(thing.f.n, 0L),
                ]),
              )
            }
            ignore(
              t
              .app()
              .dispatch(clear, by=t.door().system("c"), [clear.f.box.to(one)]),
            )
          },
        )
      }
    }
  }
}

///|
/// The box goes, and for the thing with the number 9, which is in another box, a new one is put into it.
fn cleared_and_filled(places : (Int32?, Int32?)) -> @m.Module {
  @m.module_("boxes", [box.part(), thing.part(), clear.part()], wires=w => {
    w.when_asked(clear, (i, _) => {
      [
        @m.at(box, e => @m.by_id(e[i.box]), (x, _) => {
          in_its_turn(
            box_pen,
            places.0,
            in_its_turn(
              thing_pen,
              places.0,
              @m.always(box_pen.apply(x.remove())),
            ),
          )
        }),
        @m.at(
          thing,
          _ => {
            @m.by_key([thing.f.k.matches(@m.lit(9L))], missing=@m.refuse(gone))
          },
          (_, e) => {
            in_its_turn(
              box_pen,
              places.1,
              in_its_turn(
                thing_pen,
                places.1,
                @m.always(
                  thing_pen.births(_ => {
                    [
                      thing.f.box.from(e[i.box]),
                      thing.f.k.from(@m.lit(7L)),
                      thing.f.n.from(@m.lit(5L)),
                    ]
                  }),
                ),
              ),
            )
          },
        ),
      ]
    })
  })
}

///|
/// What is put there afterwards finds no box, and that is refused. What is put into it before it goes would go along;
/// but what a dispatch makes it does not take away again, and it is stopped. Nothing is kept either way. A reference
/// with which a row goes along never changes, so a row that was there before cannot get into this.
async test "a new one is neither put into a box that has gone nor taken along with the one it was put into" {
  let all = Rules::of(
    @check.program([cleared_and_filled((None, None)).plan(@kernel.Cap::mint())]),
  )
  guard all is [rules, ..] else { fail("no rules") }
  inspect(
    tells(rules.pair(0, 1)),
    content=(
      #|say which is first: which Box there are, which Thing there are
    ),
  )
  for places in orders {
    ends(
      "the box goes at \{places.0.unwrap_or(-1)} and is filled at \{places.1.unwrap_or(-1)}",
      by_order(
        places, "refused", "stops: Clear#1: a Thing was made by this very dispatch and is removed again",
      ),
      cleared_and_filled(places),
      [("Box", "\"n\", 0"), ("Thing", "\"k\", \"n\"")],
      async fn(t) {
        let one = t.seed(box, [@trial.holds(box.f.n, 0L)])
        let other = t.seed(box, [@trial.holds(box.f.n, 3L)])
        for its in [(8L, one), (9L, other)] {
          ignore(
            t.seed(thing, [
              @trial.holds(thing.f.box, its.1),
              @trial.holds(thing.f.k, its.0),
              @trial.holds(thing.f.n, 0L),
            ]),
          )
        }
        ignore(
          t
          .app()
          .dispatch(clear, by=t.door().system("c"), [clear.f.box.to(one)]),
        )
      },
    )
  }
}
