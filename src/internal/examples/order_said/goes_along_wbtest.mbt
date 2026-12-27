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
/// The box goes, and then the thing with the number 8 is given a five. It leaves its number to nobody if it has
/// gone along; and it is the thing that has it, never the box, which has a column with the same name as well.
test "whoever goes along leaves the key, and the row it went along with does not get it" {
  let m = @m.module_("boxes", [box.part(), thing.part(), clear.part()], wires=w => {
    w.when_asked(clear, (i, _) => {
      [
        @m.at(box, e => @m.by_id(e[i.box]), (x, _) => {
          thing_pen.in_turn(place=0, @m.always(box_pen.apply(x.remove())))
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
              place=1,
              @m.always(thing_pen.apply(x.set(thing.f.n, @m.lit(5L)))),
            )
          },
        ),
        @m.at(box, e => @m.by_id(e[i.box]), (x, _) => {
          @m.always(box_pen.apply(x.set(box.f.n, @m.lit(1L))))
        }),
      ]
    })
  })
  let all = @meet.Rules::of(@check.program([m.plan(@kernel.Cap::mint())]))
  guard all is [rules, ..] else { fail("no rules") }
  inspect(tells(rules.pair(0, 2)), content="say which is first")
  inspect(tells(rules.pair(1, 2)), content="nothing to say")
}
