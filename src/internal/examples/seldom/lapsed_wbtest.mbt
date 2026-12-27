// Whoever was let in need not count any more when what he asks for is done: that is asked again inside, once what he goes
// by is held.

///|
priv struct Stoker {
  shift : @m.Field[Stoker, Aboard, @m.Staged]
  papers : @m.Field[Stoker, Int64, @m.Fixed]
}

///|
let stoker_pen : @m.Pen[Stoker] = @m.pen(@m.name("Stoker"), c => {
  shift: c.state("shift", all=[On, Off], born=[On]),
  papers: c.col("papers", @m.int),
})

///|
let stoker : @m.Entity[Stoker] = stoker_pen.entity()

///|
let sent_ashore : @m.Refusal = @m.refusal("sent_ashore")

///|
let stokers : @m.Who[Stoker] = @m.callers("stoker", of=stoker, live=s => {
  [
    (s[stoker.f.shift].among([On]), sent_ashore),
    (s[stoker.f.papers].at_least(@m.lit(1L)), no_papers),
  ]
})

///|
let no_papers : @m.Refusal = @m.refusal("no_papers")

///|
let no_chief : @m.Refusal = @m.refusal("no_chief")

///|
/// One who is ashore may still complain of it.
let even_ashore : @m.Who[Stoker] = stokers.even_if_not_live([sent_ashore])

///|
let chiefs : @m.Who[Stoker] = stokers.only(
  "chief",
  me => me[stoker.f.papers].at_least(@m.lit(3L)),
  or_refuse=no_chief,
)

///|
fn may(
  name : String,
  who : @m.Who[Stoker],
) -> @m.Interaction[Unit, Unit, Stoker] {
  @m.interaction(name, who~, outcome=@m.done(), _ => ())
}

///|
/// Who is asked for what: everybody who counts, those who are ashore too, and only a chief.
let engine_room : Array[@m.Interaction[Unit, Unit, Stoker]] = [
  may("Stokes", stokers),
  may("Complains", even_ashore),
  may("OpensValve", chiefs),
]

///|
priv struct Shovelful {
  by : @m.Field[Shovelful, @m.Id[Stoker], @m.Stamped]
}

///|
let shovelful_pen : @m.Pen[Shovelful] = @m.pen(@m.name("Shovelful"), c => {
  by: c.caller("by_id", stoker.name),
})

///|
priv struct Shovels {
  rows : @m.Appends[Shovels, Shovelful]
}

///|
let shovels : @m.Interaction[Shovels, Unit, Stoker] = @m.interaction(
  "Shovels",
  who=stokers,
  outcome=@m.done(),
  i => { rows: i.appends(shovelful_pen.entity()), },
  decide=(_, _, i) => [shovelful_pen.row(i.rows, [])],
)

///|
priv struct Sends_ashore {
  who : @m.Field[Sends_ashore, @m.Id[Stoker], @m.Told]
}

///|
/// `pause`: what it waits for while it holds what it holds.
fn sends_ashore(
  pause : async () -> Unit,
) -> @m.Interaction[Sends_ashore, Unit, @m.System] {
  @m.interaction(
    "SendsAshore",
    who=@m.system,
    outcome=@m.done(),
    i => { who: i.arg_id("stoker_id", stoker.name, @m.anyones()), },
    decide=async fn(_, _, _) {
      pause()
      []
    },
  )
}

///|
fn boiler_room(
  sends_ashore : @m.Interaction[Sends_ashore, Unit, @m.System],
) -> Array[@m.Module] {
  [
    @m.module_(
      "boilers",
      [
        stoker.part(),
        shovelful_pen.entity().part(),
        shovels.part(),
        sends_ashore.part(),
      ],
      wires=w => {
        w.when_asked(sends_ashore, (i, _) => {
          [
            @m.at(stoker, e => @m.by_id(e[i.who]), (s, _) => {
              @m.always(
                stoker_pen.apply(
                  s.moves(
                    stoker.f.shift,
                    from=[On],
                    to=Off,
                    or_refuse=ashore_already,
                  ),
                ),
              )
            }),
          ]
        })
      },
    ),
  ]
}

///|
/// He is let in once, and shovels before he is sent ashore and after it.
async fn let_in_once(store : @app.Store) -> Unit {
  let sends_ashore = sends_ashore(() => ())
  let modules = boiler_room(sends_ashore)
  @debug.assert_eq(@app.check_all(modules), [])
  let t = @trial.Trial::open(modules, store~, starts_at=@m.at_ms(0L))
  let one = t.seed(stoker, [
    @trial.holds(stoker.f.shift, On),
    @trial.holds(stoker.f.papers, 1L),
  ])
  let by = t.door().signed_in(stokers, one, until=@m.at_ms(1000L))
  let shovel = async fn() {
    refused_as(() => ignore(t.app().dispatch(shovels, by~, [])))
  }
  let before = shovel()
  ignore(
    t
    .app()
    .dispatch(sends_ashore, by=t.door().system("the mate"), [
      sends_ashore.f.who.to(one),
    ]),
  )
  @debug.assert_eq(
    (before, shovel(), t.rows(shovelful_pen.entity()).length()),
    ("done", "sent_ashore", 1),
  )
  t.close()
}

///|
async test "who was let in and is sent ashore since then is refused" {
  let_in_once(@app.sqlite(":memory:"))
}

///|
async test "who was let in and is sent ashore since then is refused, on PostgreSQL" {
  @bench.on_postgres("lapsed", async fn(url) { let_in_once(@app.postgres(url)) })
}

///|
/// Somebody is sending him ashore, and is not through with it, when he shovels: he waits for how that ends.
async test "who is being sent ashore meanwhile is refused, on PostgreSQL" {
  @bench.on_postgres("lapses", async fn(url) {
    let mut held = false
    let mut told = ""
    let mut before = "nobody was sent"
    let sends_ashore = sends_ashore(async fn() {
      held = true
      // Long enough for the other to be through, if he does not wait.
      for _ in 0..<30 {
        @async.sleep(10)
      }
      before = told
    })
    let t = @trial.Trial::open(
      boiler_room(sends_ashore),
      store=@app.postgres(url),
      starts_at=@m.at_ms(0L),
    )
    let one = t.seed(stoker, [
      @trial.holds(stoker.f.shift, On),
      @trial.holds(stoker.f.papers, 1L),
    ])
    let by = t.door().signed_in(stokers, one, until=@m.at_ms(1000L))
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() {
        ignore(
          t
          .app()
          .dispatch(sends_ashore, by=t.door().system("the mate"), [
            sends_ashore.f.who.to(one),
          ]),
        )
      })
      group.spawn_bg(async fn() {
        while !held {
          @async.sleep(1)
        }
        told = refused_as(() => ignore(t.app().dispatch(shovels, by~, [])))
      })
    })
    @debug.assert_eq(
      (before, told, t.rows(shovelful_pen.entity()).length()),
      ("", "sent_ashore", 0),
    )
    t.close()
  })
}

///|
async fn who_may(store : @app.Store) -> Unit {
  let modules = [
    @m.module_("boilers", [stoker.part(), ..engine_room.map(i => i.part())]),
  ]
  @debug.assert_eq(@app.check_all(modules), [])
  let t = @trial.Trial::open(modules, store~, starts_at=@m.at_ms(0L))
  let told = []
  for one in [(Aboard::On, 3L), (On, 1L), (On, 0L), (Off, 3L), (Off, 0L)] {
    let id = t.seed(stoker, [
      @trial.holds(stoker.f.shift, one.0),
      @trial.holds(stoker.f.papers, one.1),
    ])
    let answers = []
    for i in engine_room {
      let by = t.door().signed_in(stokers, id, until=@m.at_ms(1000L))
      answers.push(refused_as(() => ignore(t.app().dispatch(i, by~, []))))
    }
    told.push(answers.join(", "))
  }
  @debug.assert_eq(told, [
    "done, done, done", "done, done, no_chief", "no_papers, no_papers, no_papers",
    "sent_ashore, done, sent_ashore", "sent_ashore, no_papers, sent_ashore",
  ])
  t.close()
}

///|
async test "who may: all that count, those ashore too, only a chief" {
  who_may(@app.sqlite(":memory:"))
}

///|
async test "who may: all that count, those ashore too, only a chief, on PostgreSQL" {
  @bench.on_postgres("who_may", async fn(url) { who_may(@app.postgres(url)) })
}
