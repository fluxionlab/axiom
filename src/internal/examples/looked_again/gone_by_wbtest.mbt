// A decision goes by how much is in a tank. What follows from it works out how much there is from then on from how
// much there was, and says it in one of several ways.

///|
enum Lid {
  Open
  Shut
}

///|
impl @m.Choice for Lid with fn text(self) {
  match self {
    Open => "open"
    Shut => "shut"
  }
}

///|
impl @m.State for Lid with fn next(self) {
  match self {
    Open => [Shut]
    Shut => [Open]
  }
}

///|
struct Yard {
  /// All that is in its tanks.
  left : @m.Field[Yard, Int64, @m.Derived]
  /// How many of them have anything left.
  with_some : @m.Field[Yard, Int64, @m.Derived]
}

///|
let yard_pen : @m.Pen[Yard] = @m.pen(@m.name("Yard"), c => {
  left: c.derived("left", @m.int),
  with_some: c.derived("with_some", @m.int),
})

///|
let yard : @m.Entity[Yard] = yard_pen.entity()

///|
struct Tank {
  yard : @m.Field[Tank, @m.Id[Yard], @m.Link]
  left : @m.Field[Tank, Int64, @m.Mutable]
  usual : @m.Field[Tank, Int64, @m.Mutable]
  lid : @m.Field[Tank, Lid, @m.Staged]
}

///|
/// `most`: what a tank may have in it at the most is asked when all is done.
fn tank_with(checks : Bool) -> @m.Pen[Tank] {
  @m.pen(
    @m.name("Tank"),
    c => {
      yard: c.refers("yard_id", yard.name),
      left: c.mutable("left", @m.int),
      usual: c.mutable("usual", @m.int),
      lid: c.state("lid", all=[Open, Shut], born=[Open]),
    },
    checks=t => {
      if checks {
        [@m.check(x => x[t.left].at_most(@m.lit(100L)), or_refuse=no)]
      } else {
        []
      }
    },
  )
}

///|
let tank_pen : @m.Pen[Tank] = tank_with(false)

///|
let tank : @m.Entity[Tank] = tank_pen.entity()

///|
let tank_asked_pen : @m.Pen[Tank] = tank_with(true)

///|
/// What is drawn from a tank.
struct Draught {
  tank : @m.Field[Draught, @m.Id[Tank], @m.Link]
  /// Another tank of the yard.
  other : @m.Field[Draught, @m.Id[Tank], @m.Link]
  amount : @m.Field[Draught, Int64, @m.Fixed]
}

///|
let draught_pen : @m.Pen[Draught] = @m.pen(@m.name("Draught"), c => {
  tank: c.refers("tank_id", tank.name),
  other: c.refers("other_id", tank.name),
  amount: c.col("amount", @m.int),
})

///|
let draught : @m.Entity[Draught] = draught_pen.entity()

///|
struct Draw {
  tank : @m.Field[Draw, @m.Id[Tank], @m.Told]
  other : @m.Field[Draw, @m.Id[Tank], @m.Told]
  amount : @m.Field[Draw, Int64, @m.Told]
  level : @m.Field[Draw, @m.Edit[Int64], @m.Told]
  /// Nobody gives this one.
  other_level : @m.Field[Draw, @m.Edit[Int64], @m.Told]
  tanks : @m.Protects[Draw, Tank]
  rows : @m.Appends[Draw, Draught]
  no : @m.Refuses[Draw]
}

///|
/// It goes by what is left in the tank.
let draw : @m.Interaction[Draw, Unit, @m.System] = @m.interaction(
  "Draw",
  who=@m.system,
  outcome=@m.done(),
  i => {
    tank: i.arg_id("tank_id", tank.name, @m.anyones()),
    other: i.arg_id(
      "other_id",
      tank.name,
      @m.anyones().on_its_own(why="any tank does"),
    ),
    amount: i.arg("amount", @m.int),
    level: i.arg("level", @m.edit(@m.int)),
    other_level: i.arg("other_level", @m.edit(@m.int)),
    tanks: i.protects(tank, p => [p.left.col()]),
    rows: i.appends_one(draught),
    no: i.refuses(no),
  },
  decide=(ctx, args, i) => {
    guard ctx.one(i.tanks, args[i.tank]) is Some(row) && row[tank.f.left] > 0L else {
      raise ctx.refuse(i.no)
    }
    [
      draught_pen.row(i.rows, [
        draught.f.tank.to(args[i.tank]),
        draught.f.other.to(args[i.other]),
        draught.f.amount.to(args[i.amount]),
      ]),
    ]
  },
)

///|
fn tanks(
  wires : (@m.Wiring) -> Unit,
  of~ : @m.Entity[Tank] = tank,
) -> Array[@m.Module] {
  [
    @m.module_("tanks", [yard.part(), of.part(), draught.part(), draw.part()], wires=w => {
      w.compute(
        yard.f.left,
        @m.sum(tank, by=tank.f.yard, value=x => x[tank.f.left]),
      )
      w.compute(
        yard.f.with_some,
        @m.count(tank, by=tank.f.yard, where_=t => {
          t[tank.f.left].more(@m.lit(0L))
        }),
      )
      wires(w)
    }),
  ]
}

///|
/// What is left from then on.
fn then_left(
  value : (@m.Host[Tank, Draught], @m.Event[Tank, Draught]) -> @m.Expr[
    Tank,
    Draught,
    Int64,
  ],
  pen~ : @m.Pen[Tank] = tank_pen,
) -> Array[@m.Module] {
  tanks(of=pen.entity(), w => {
    w.on(draught.born(), [
      @m.at(tank, e => @m.by_id(e[draught.f.tank]), (p, e) => {
        @m.always(pen.apply(p.set(tank.f.left, value(p, e))))
      }),
    ])
  })
}

///|
/// The tank is shut, and that is what causes the rule that says what is left.
fn once_shut(
  value : (@m.Host[Tank, Tank], @m.Event[Tank, Tank]) -> @m.Expr[
    Tank,
    Tank,
    Int64,
  ],
) -> Array[@m.Module] {
  tanks(w => {
    w.on(draught.born(), [
      @m.at(tank, e => @m.by_id(e[draught.f.tank]), (p, _) => {
        @m.always(tank_pen.apply(p.moves(tank.f.lid, from=[Open], to=Shut)))
      }),
    ])
    w.on(tank.f.lid.enters(Shut), [
      @m.at(tank, _ => @m.own_row(), (p, e) => {
        @m.always(tank_pen.apply(p.set(tank.f.left, value(p, e))))
      }),
    ])
  })
}

///|
/// What was given is left from then on. `asks`: the tank itself is asked whether it is.
fn as_given(asks : Bool) -> Array[@m.Module] {
  tanks(w => {
    w.when_asked(draw, (i, _) => {
      [
        @m.at(tank, e => @m.by_id(e[i.tank]), (p, e) => {
          @m.always(
            tank_pen.apply(
              p.set_if_given(
                tank.f.left,
                if asks {
                  @m.choose(
                    p[tank.f.left].more(@m.lit(3L)),
                    e[i.level],
                    e[i.other_level],
                  )
                } else {
                  e[i.level]
                },
              ),
            ),
          )
        }),
      ]
    })
  })
}

///|
/// Each says that 7 is left, where 10 was; another tank has 10 as well. `Seen`: it is 7 because it was 10, and by
/// that number the decision has gone, which counts no more. `Done`: it is 7 whatever it was, or something that
/// refuses has asked for it once more.
enum Comes {
  Seen
  Done
}

///|
async test "whether a number is worked out from the one the decision went by does not hang on how it is read" {
  let d = draught.f
  let left = tank.f.left
  let ways : Array[(String, Array[@m.Module], Comes)] = [
    ("host", then_left((p, e) => p[left] - e[d.amount]), Seen),
    ("reference", then_left((_, e) => e[d.tank.then(left)] - e[d.amount]), Seen),
    (
      "chosen_by_it",
      then_left((_, e) => {
        @m.choose(e[d.tank.then(left)].more(@m.lit(3L)), @m.lit(7L), @m.lit(0L))
      }),
      Seen,
    ),
    (
      "sum",
      then_left((p, e) => {
        p[tank.f.yard.then(yard.f.left)] - e[d.amount] - @m.lit(10L)
      }),
      Seen,
    ),
    (
      "count",
      then_left((p, _) => p[tank.f.yard.then(yard.f.with_some)] + @m.lit(5L)),
      Seen,
    ),
    ("given_by_it", as_given(true), Seen),
    ("own_row", once_shut((_, e) => e[left] - @m.lit(3L)), Seen),
    ("own_row_was", once_shut((_, e) => e.was(left) - @m.lit(3L)), Seen),
    ("own_host", once_shut((p, _) => p[left] - @m.lit(3L)), Seen),
    // Those owe it nothing.
    ("written_in_it", then_left((_, _) => @m.lit(7L)), Done),
    ("given", as_given(false), Done),
    ("other_column", then_left((p, _) => p[tank.f.usual]), Done),
    (
      "other_tank",
      then_left((_, e) => e[d.other.then(left)] - e[d.amount]),
      Done,
    ),
    // Something that refuses asks for it when all is done.
    (
      "asked_again",
      then_left(pen=tank_asked_pen, (_, e) => e[d.tank.then(left)] - e[d.amount]),
      Done,
    ),
  ]
  for one in ways {
    let (name, modules, comes) = one
    on_new("tanks_\{name}", modules, async fn(t, by) {
      let y = t.seed(yard, [])
      let a_tank = () => {
        t.seed(tank, [
          @trial.holds(tank.f.yard, y),
          @trial.holds(left, 10L),
          @trial.holds(tank.f.usual, 7L),
          @trial.holds(tank.f.lid, Open),
        ])
      }
      let (one, other) = (a_tank(), a_tank())
      let said = said_by(() => {
        ignore(
          t
          .app()
          .dispatch(draw, by~, [
            draw.f.tank.to(one),
            draw.f.other.to(other),
            draw.f.amount.to(3L),
            draw.f.level.to(@m.Edit::To(7L)),
            draw.f.other_level.to(@m.Edit::Keep),
          ]),
        )
      })
      let is_left = t.row(tank, one).unwrap()[left]
      match comes {
        Seen => {
          assert_true(said.contains("it went by Tank "), msg="\{name}: \{said}")
          assert_eq((name, is_left), (name, 10L))
        }
        Done => assert_eq((name, said, is_left), (name, "done", 7L))
      }
    })
  }
}
