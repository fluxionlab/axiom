// Two that board a bus come to it one after the other, in the order of a rank that each of them has in
// another row and that may change. What the turns go by is read like anything else a rule goes by.

///|
struct Rider {
  k : @m.Field[Rider, Int64, @m.Fixed]
  rank : @m.Field[Rider, Int64, @m.Mutable]
}

///|
let rider_pen : @m.Pen[Rider] = @m.pen(@m.name("Rider"), c => {
  k: c.col("k", @m.int),
  rank: c.mutable("rank", @m.int),
})

///|
let rider : @m.Entity[Rider] = rider_pen.entity()

///|
struct Bus {
  last : @m.Field[Bus, Int64, @m.Mutable]
}

///|
let bus_pen : @m.Pen[Bus] = @m.pen(@m.name("Bus"), c => {
  last: c.mutable("last", @m.int),
})

///|
let bus : @m.Entity[Bus] = bus_pen.entity()

///|
struct Boarding {
  bus : @m.Field[Boarding, @m.Id[Bus], @m.Link]
  rider : @m.Field[Boarding, @m.Id[Rider], @m.Link]
  k : @m.Field[Boarding, Int64, @m.Fixed]
}

///|
let boarding_pen : @m.Pen[Boarding] = @m.pen(@m.name("Boarding"), c => {
  bus: c.refers("bus_id", bus.name),
  rider: c.refers("rider_id", rider.name),
  k: c.col("k", @m.int),
})

///|
let boarding : @m.Entity[Boarding] = boarding_pen.entity()

///|
struct Board {
  bus : @m.Field[Board, @m.Id[Bus], @m.Told]
  one : @m.Field[Board, @m.Id[Rider], @m.Told]
  other : @m.Field[Board, @m.Id[Rider], @m.Told]
  rows : @m.Appends[Board, Boarding]
}

///|
let board : @m.Interaction[Board, Unit, @m.System] = @m.interaction(
  "Board",
  who=@m.system,
  outcome=@m.done(),
  i => {
    bus: i.arg_id("bus_id", bus.name, @m.anyones()),
    one: i.arg_id("one_id", rider.name, @m.anyones()),
    other: i.arg_id("other_id", rider.name, @m.anyones()),
    rows: i.appends(boarding),
  },
  decide=(_, args, i) => {
    [(1L, args[i.one]), (2L, args[i.other])].map(one => {
      boarding_pen.row(i.rows, [
        boarding.f.bus.to(args[i.bus]),
        boarding.f.rider.to(one.1),
        boarding.f.k.to(one.0),
      ])
    })
  },
)

///|
/// The bus keeps the number of whoever has boarded last: he of the greater rank. `more`: what else a boarding causes.
fn boards(more : Array[@m.Step[Boarding]]) -> @m.Module {
  @m.module_(
    "buses",
    [rider.part(), bus.part(), boarding.part(), board.part()],
    wires=w => {
      let f = boarding.f
      w.on(
        boarding.born(),
        [
          @m.at(bus, e => @m.by_id(e[f.bus]), (b, e) => {
            @m.always(bus_pen.apply(b.set(bus.f.last, e[f.k])))
          }).in_turn(place=1, by=(e : @m.Event[Boarding, Boarding]) => {
            [e[f.rider.then(rider.f.rank)].first_least()]
          }),
          ..more,
        ],
      )
    },
  )
}

///|
async fn boarded(
  t : @trial.Trial,
  ranks : (Int64, Int64),
) -> (async () -> String, @m.Id[Rider]) {
  let it = t.seed(bus, [@trial.holds(bus.f.last, 0L)])
  let who = (k : Int64, rank : Int64) => {
    t.seed(rider, [@trial.holds(rider.f.k, k), @trial.holds(rider.f.rank, rank)])
  }
  let one = who(1L, ranks.0)
  let other = who(2L, ranks.1)
  let go = async fn() {
    outcome(
      t,
      () => {
        ignore(
          t
          .app()
          .dispatch(board, by=t.door().system("the gate"), [
            board.f.bus.to(it),
            board.f.one.to(one),
            board.f.other.to(other),
          ]),
        )
      },
      () => found(t, "SELECT \"last\" FROM \{@names.table("Bus")}"),
    )
  }
  (go, one)
}

///|
async test "the turns go by a column of the row a reference leads to" {
  for one in [((1L, 2L), "2"), ((2L, 1L), "1")] {
    on_both("who has the greater rank boards last", one.1, async fn(store) {
      let t = @trial.Trial::open([boards([])], store~, starts_at=start)
      let (go, _) = boarded(t, one.0)
      let got = go()
      let notes = t.layer_notes().filter(n => n.contains("in turn"))
      t.close()
      "\{got}\{notes.join(", ")}"
    })
  }
}

///|
/// The turns are told before anybody has done anything. So they go by the ranks there were, also where
/// one that comes before changes them, and that is noted.
async test "the turns go by what was when the layer began, and it is told" {
  let f = boarding.f
  let turn_about = @m.at(rider, e => @m.by_id(e[f.rider]), (r, _) => {
    @m.always(
      rider_pen.apply(r.set(rider.f.rank, @m.lit(5L) - r[rider.f.rank])),
    )
  })
  for
    more in [
      turn_about,
      turn_about.in_turn(place=0, by=(_ : @m.Event[Unit, Boarding]) => []),
    ] {
    on_both("one rule changes the ranks", "2, in turn by what was", async fn(
      store,
    ) {
      let t = @trial.Trial::open([boards([more])], store~, starts_at=start)
      let (go, _) = boarded(t, (1L, 2L))
      let got = go()
      let old = t.layer_notes().any(n => n.contains("in turn by what was"))
      t.close()
      if old {
        "\{got}, in turn by what was"
      } else {
        got
      }
    })
  }
}

///|
/// Sets the number of the bus to that of whoever has boarded, and so much more. `only`: for the one with this
/// number, and for nobody else.
fn numbers_the_bus(more : Int64, only? : Int64) -> @m.Step[Boarding] {
  let f = boarding.f
  @m.at(bus, e => @m.by_id(e[f.bus]), (b, e) => {
    let sets = bus_pen.apply(b.set(bus.f.last, e[f.k] + @m.lit(more)))
    match only {
      None => @m.always(sets)
      Some(k) =>
        @m.when(e[f.k].equals(@m.lit(k)), sets).otherwise(
          @m.skip(why="another"),
        )
    }
  })
}

///|
/// Both riders have one rank. Whoever has boarded last is then the one whose boarding has the greater id: that
/// they have the same rank is no reason to ask for an order that is said already.
async test "where the turns are the same, the ids of the rows that have caused them tell who is first" {
  let f = boarding.f
  let by_rank = (step : @m.Step[Boarding], place : Int32) => {
    step.in_turn(place~, by=(e : @m.Event[Boarding, Boarding]) => {
      [e[f.rider.then(rider.f.rank)].first_least()]
    })
  }
  let go = async fn(
    name : String,
    expect : String,
    steps : Array[@m.Step[Boarding]],
    ranks : (Int64, Int64),
  ) {
    let m = @m.module_(
      "buses",
      [rider.part(), bus.part(), boarding.part(), board.part()],
      wires=w => w.on(boarding.born(), steps),
    )
    on_both(name, expect, async fn(store) {
      let t = opened_unsaid([m], store)
      let mut out = ""
      // Each time the ids are others.
      for _ in 0..<6 {
        let (go, _) = boarded(t, ranks)
        let got = go()
        out = if got.contains("needs an order") || got.contains("BROKEN") {
          got
        } else {
          let last = found(
            t,
            "SELECT \"last\" % 10 FROM \{@names.table("Bus")} ORDER BY \"id\"",
          )
          let greatest = found(
            t,
            "SELECT \"k\" FROM \{@names.table("Boarding")} AS \"b\" WHERE NOT EXISTS (SELECT 1 FROM \{@names.table("Boarding")} AS \"o\" WHERE \"o\".\"bus_id\" = \"b\".\"bus_id\" AND \"o\".\"id\" > \"b\".\"id\") ORDER BY \"bus_id\"",
          )
          if last == greatest {
            "the greater id is last"
          } else {
            "the last are \{last}, and the greater ids have \{greatest}"
          }
        }
        guard out == "the greater id is last" else { break }
      }
      t.close()
      out
    })
  }
  let by_id = "the greater id is last"
  go("one rule, two causes", by_id, [by_rank(numbers_the_bus(0L), 0)], (1L, 1L))
  // The second rule writes for the causes for which the first does as well: with one cause nothing tells them
  // apart, whatever the ranks are.
  for ranks in [(1L, 1L), (1L, 2L)] {
    go(
      "two rules with one place, and one cause",
      "needs an order",
      [by_rank(numbers_the_bus(0L), 0), by_rank(numbers_the_bus(10L), 0)],
      ranks,
    )
  }
  // Nor where each goes by another column, which has the same number in some rows and not in others.
  let by_number = numbers_the_bus(10L).in_turn(place=0, by=(
    e : @m.Event[Boarding, Boarding],
  ) => [e[f.k].first_least()])
  for ranks in [(1L, 2L), (2L, 1L), (5L, 6L)] {
    for
      steps in [
        [by_rank(numbers_the_bus(0L), 0), by_number],
        [by_number, by_rank(numbers_the_bus(0L), 0)],
      ] {
      go(
        "two rules with one place and one cause, by two columns", "needs an order",
        steps, ranks,
      )
    }
  }
  go(
    "two rules, one place after the other",
    by_id,
    [by_rank(numbers_the_bus(0L), 0), by_rank(numbers_the_bus(10L), 1)],
    (1L, 1L),
  )
  // Each of the two does something for one cause only, and never for the same: so the ids do tell.
  let first = numbers_the_bus(0L, only=1L)
  let second = numbers_the_bus(10L, only=2L)
  for
    steps in [
      [by_rank(first, 0), by_rank(second, 0)],
      [by_rank(second, 0), by_rank(first, 0)],
    ] {
    go("two rules with one place, and two causes", by_id, steps, (1L, 1L))
  }
  // What the one says has no meaning for the other: that is so with whatever ranks there are, whichever of them
  // says more and whichever is listed first.
  let turned = (
    step : @m.Step[Boarding],
    by : (@m.Event[Boarding, Boarding]) -> Array[@m.InTurn[Boarding, Boarding]],
  ) => step.in_turn(place=0, by~)
  let rank = (e : @m.Event[Boarding, Boarding]) => e[f.rider.then(rider.f.rank)]
  for
    one in [
      (
        "one goes by more than the other",
        (e : @m.Event[Boarding, Boarding]) => {
          [rank(e).first_least(), e[f.k].first_least()]
        },
      ),
      ("the one goes up and the other down", e => [rank(e).first_greatest()]),
      ("the other goes by nothing", _ => []),
    ] {
    for ranks in [(1L, 1L), (1L, 2L), (2L, 1L)] {
      for
        steps in [
          [by_rank(first, 0), turned(second, one.1)],
          [turned(second, one.1), by_rank(first, 0)],
          [turned(first, one.1), by_rank(second, 0)],
          [by_rank(second, 0), turned(first, one.1)],
        ] {
        go(one.0, "needs an order", steps, ranks)
      }
    }
  }
}

///|
/// Somebody is changing the rank, over a connection of his own, and has not committed yet: whoever goes
/// by it waits for him, and goes by the new one.
async test "postgres: what the turns go by is held" {
  @bench.on_postgres("in_turn", async fn(url) {
    let t = @trial.Trial::open(
      [boards([])],
      store=@app.postgres(url),
      starts_at=start,
    )
    let (go, one) = boarded(t, (1L, 2L))
    let env = t.under().env
    let mut got = ""
    let mut before = ""
    @async.with_task_group(async fn(group) {
      @driver.with_transaction(env.cap, env.driver, async fn(tx) {
        ignore(
          tx.execute(
            "UPDATE \{@names.table("Rider")} SET \"rank\" = 9 WHERE \"k\" = 1",
            [],
          ),
        )
        group.spawn_bg(async fn() { got = go() })
        // Long enough for it to be through, if it does not wait.
        for _ in 0..<30 {
          @async.sleep(10)
        }
        before = got
      })
    })
    t.close()
    assert_eq((before, got), ("", "1"))
  })
}
