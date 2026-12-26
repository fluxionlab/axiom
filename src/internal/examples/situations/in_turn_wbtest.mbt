// Two that board a bus come to it one after the other, in the order of a rank that each of them has in
// another row and that may change. What the turns go by is read like anything else a rule goes by.

///|
struct Rider {
  k : @m.Field[Rider, Int64, @m.Fixed]
  rank : @m.Field[Rider, Int64, @m.Mutable]
}

///|
let rider : @m.Entity[Rider] = @m.entity(@m.name("Rider"), c => {
  k: c.col("k", @m.int),
  rank: c.mutable("rank", @m.int),
})

///|
struct Bus {
  last : @m.Field[Bus, Int64, @m.Mutable]
}

///|
let bus : @m.Entity[Bus] = @m.entity(@m.name("Bus"), c => {
  last: c.mutable("last", @m.int),
})

///|
struct Boarding {
  bus : @m.Field[Boarding, @m.Id[Bus], @m.Link]
  rider : @m.Field[Boarding, @m.Id[Rider], @m.Link]
  k : @m.Field[Boarding, Int64, @m.Fixed]
}

///|
let boarding : @m.Entity[Boarding] = @m.entity(@m.name("Boarding"), c => {
  bus: c.refers("bus_id", bus.name),
  rider: c.refers("rider_id", rider.name),
  k: c.col("k", @m.int),
})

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
      i.rows.row([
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
            @m.always(@m.apply(b.set(bus.f.last, e[f.k])))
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
    @m.always(@m.apply(r.set(rider.f.rank, @m.lit(5L) - r[rider.f.rank])))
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
