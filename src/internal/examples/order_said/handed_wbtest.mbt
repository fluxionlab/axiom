// A row that the decision hands over, and a rule of the same dispatch that makes sure of one of that kind.

///|
priv struct Slot {
  n : @m.Field[Slot, Int64, @m.Fixed]
}

///|
let slot_pen : @m.Pen[Slot] = @m.pen(@m.name("Slot"), c => {
  n: c.col("n", @m.int),
})

///|
let slot : @m.Entity[Slot] = slot_pen.entity()

///|
priv struct Game {
  slot : @m.Field[Game, @m.Id[Slot], @m.Link]
  hint : @m.Field[Game, String, @m.Fixed]
  at : @m.Field[Game, Int64, @m.Mutable]
}

///|
let words : @m.Type[String] = @m.text(least=0, most=20)

///|
fn games(name : String) -> @m.Pen[Game] {
  @m.pen(
    @m.name(name),
    c => {
      slot: c.refers("slot_id", slot.name),
      hint: c.col("hint", words),
      at: c.mutable("at", @m.int),
    },
    keys=g => [@m.key([g.slot.col(), g.hint.col()], or_refuse=bad_game)],
  )
}

///|
let bad_game : @m.Refusal = @m.refusal("bad_game")

///|
/// The one the decision hands over, and another kind of the same make.
let game_pen : @m.Pen[Game] = games("Game")

///|
let game : @m.Entity[Game] = game_pen.entity()

///|
let board_pen : @m.Pen[Game] = games("Board")

///|
let board : @m.Entity[Game] = board_pen.entity()

///|
priv struct Play {
  slot : @m.Field[Play, @m.Id[Slot], @m.Told]
  screen : @m.Field[Play, String, @m.Told]
  games : @m.Appends[Play, Game]
}

///|
let play : @m.Interaction[Play, Unit, @m.System] = @m.interaction(
  "Play",
  who=@m.system,
  outcome=@m.done(),
  i => {
    slot: i.arg_id("slot_id", slot.name, @m.anyones()),
    screen: i.arg("screen", words),
    games: i.appends(game),
  },
  // Nobody can tell from what is declared that the hint is never the screen.
  decide=(_, args, i) => {
    [
      game_pen.row(i.games, [
        game.f.slot.to(args[i.slot]),
        game.f.hint.to("made up"),
        game.f.at.to(0L),
      ]),
    ]
  },
)

///|
/// The row of this slot and this screen, or a new one; one that was there is told the number 1.
fn[V] on_screen(
  pen : @m.Pen[Game],
  slot : (@m.Event[Game, V]) -> @m.Expr[Game, V, @m.Id[Slot]],
  screen : (@m.Event[Game, V]) -> @m.Expr[Game, V, String],
) -> @m.Step[V] {
  let of = pen.entity()
  @m.at(
    of,
    e => {
      pen.or_born([of.f.slot.matches(slot(e)), of.f.hint.matches(screen(e))], [
        of.f.at.from(@m.lit(0L)),
      ])
    },
    (x, _) => {
      @m.when(x.newborn(), @m.skip(why="it is new")).otherwise(
        pen.apply(x.set(of.f.at, @m.lit(1L))),
      )
    },
  )
}

///|
fn alone(wires : (@m.Wiring) -> Unit) -> Array[String] {
  let m = @m.module_(
    "games",
    [slot.part(), game.part(), board.part(), play.part()],
    wires~,
  )
  let out = []
  for rules in Rules::of(@check.program([m.plan(@kernel.Cap::mint())])) {
    for layer in rules.layers() {
      for i in layer {
        for one in rules.alone(i) {
          out.push("\{one.who()}: \{one.text()}")
        }
      }
    }
  }
  out
}

///|
/// This one is refused, and rightly: were the two one row, either the rule would find what has just been
/// handed over, or it would have been there first, and it comes to something else.
test "a rule that makes sure of a row of the kind the decision hands over is refused, with the ways out" {
  let found = alone(w => {
    w.when_asked(play, (i, _) => {
      [on_screen(game_pen, e => e[i.slot], e => e[i.screen])]
    })
  })
  assert_eq(found.length(), 1)
  let told = found[0]
  for
    part in [
      "what the decision hands over", "which Game there are", "Let the birth of that row cause the rule",
    ] {
    guard told.contains(part) else { fail("\{part}: not in \{told}") }
  }
  // Whoever makes sure of a row has to find the one that has just been handed over, so it is not told to go by what was there before.
  guard !told.contains("OnlyOld") && !told.contains("as_read") else {
    fail("it is told a way that is none: \{told}")
  }
}

///|
/// Each of the ways out is let through.
test "it may be of another kind, be caused by the birth, or take only the rows that were there" {
  let of_another_kind = alone(w => {
    w.when_asked(play, (i, _) => {
      [on_screen(board_pen, e => e[i.slot], e => e[i.screen])]
    })
  })
  assert_eq(of_another_kind, [])
  let by_the_birth = alone(w => {
    w.on(game.born(), [
      on_screen(board_pen, e => e[game.f.slot], e => e[game.f.hint]),
    ])
  })
  assert_eq(by_the_birth, [])
  let of_a_slot = (rows : @m.Rows) => {
    alone(w => {
      w.when_asked(play, (i, _) => {
        [
          @m.each(
            game,
            within=game.f.slot,
            of=e => e[i.slot],
            where_=(_, _) => @m.lit(true),
            rows~,
            (x, _) => @m.always(game_pen.apply(x.set(game.f.at, @m.lit(1L)))),
          ),
        ]
      })
    })
  }
  assert_eq(of_a_slot(@m.OnlyOld), [])
  let with_new = of_a_slot(@m.WithNew)
  assert_eq(with_new.length(), 1)
  guard with_new[0].contains(".as_read(") else {
    fail("it is not told the way that is taken above: \{with_new[0]}")
  }
}
