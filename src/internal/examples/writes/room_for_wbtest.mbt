// The decision looks at all the times somebody has taken, and finds that there is room. What follows from
// it takes that time: one more of the rows it went by. That stops the dispatch, unless it is said why it
// is right.

///|
struct Player {
  since : @m.Field[Player, Int64, @m.Fixed]
}

///|
let player_ : @m.Pen[Player] = @m.pen(@m.name("Player"), c => {
  since: c.col("since", @m.int),
})

///|
struct Match {
  player : @m.Field[Match, @m.Id[Player], @m.Link]
  from : @m.Field[Match, Int64, @m.Fixed]
  till : @m.Field[Match, Int64, @m.Fixed]
}

///|
let match_ : @m.Pen[Match] = @m.pen(@m.name("Match"), c => {
  player: c.refers("player_id", player_.entity().name),
  from: c.col("from", @m.int),
  till: c.col("till", @m.int),
})

///|
struct Taken {
  player : @m.Field[Taken, @m.Id[Player], @m.Link]
  from : @m.Field[Taken, Int64, @m.Fixed]
  till : @m.Field[Taken, Int64, @m.Fixed]
}

///|
let taken_ : @m.Pen[Taken] = @m.pen(@m.name("Taken"), c => {
  player: c.refers("player_id", player_.entity().name),
  from: c.col("from", @m.int),
  till: c.col("till", @m.int),
})

///|
let no_room : @m.Refusal = @m.refusal("no_room", status=409)

///|
struct Arrange {
  player : @m.Field[Arrange, @m.Id[Player], @m.Told]
  from : @m.Field[Arrange, Int64, @m.Told]
  till : @m.Field[Arrange, Int64, @m.Told]
  taken : @m.ProtectsSet[Arrange, Taken, Player]
  rows : @m.Appends[Arrange, Match]
  no_room : @m.Refuses[Arrange]
}

///|
fn arrange(may_grow? : String) -> @m.Interaction[Arrange, Unit, @m.System] {
  let (match_e, taken) = (match_.entity(), taken_.entity())
  @m.interaction(
    "Arrange",
    who=@m.system,
    outcome=@m.done(),
    i => {
      let from = i.arg("from", @m.int)
      let till = i.arg("till", @m.int)
      {
        player: i.arg_id("player_id", player_.entity().name, @m.anyones()),
        from,
        till,
        taken: i.protects_set(
          taken,
          within=t => t.player,
          where_=(t, e) => {
            t[taken.f.from].less(e[till]) & t[taken.f.till].more(e[from])
          },
          may_grow?,
          t => [t.from.col()],
        ),
        rows: i.appends_one(match_e),
        no_room: i.refuses(no_room),
      }
    },
    decide=(ctx, args, i) => {
      if !ctx.all(i.taken, args[i.player]).is_empty() {
        raise ctx.refuse(i.no_room)
      }
      [
        match_.row(i.rows, [
          match_e.f.player.to(args[i.player]),
          match_e.f.from.to(args[i.from]),
          match_e.f.till.to(args[i.till]),
        ]),
      ]
    },
    does=(_, _) => [],
  )
}

///|
/// What comes of a match from 10 to 20, and then of one from 15 to 25 and one from 20 to 30.
async fn arranged(
  store : @app.Store,
  ask : @m.Interaction[Arrange, Unit, @m.System],
) -> Array[String] {
  let (match_e, taken) = (match_.entity(), taken_.entity())
  let takes : @m.Step[Match] = @m.at(match_e, _ => @m.own_row(), (m, _) => {
    @m.always(
      taken_.births(_ => {
        [
          taken.f.player.from(m[match_e.f.player]),
          taken.f.from.from(m[match_e.f.from]),
          taken.f.till.from(m[match_e.f.till]),
        ]
      }),
    )
  })
  let trial = @trial.Trial::open(
    [
      @m.module_(
        "matches",
        [player_.entity().part(), match_e.part(), taken.part(), ask.part()],
        wires=w => w.on(match_e.born(), [takes]),
      ),
    ],
    store~,
    starts_at=start,
  )
  let one = trial.seed(player_.entity(), [
    @trial.holds(player_.entity().f.since, 0L),
  ])
  let out = []
  for at in [10L, 15L, 20L] {
    out.push(
      try {
        ignore(
          trial
          .app()
          .dispatch(ask, by=trial.door().system("the desk"), [
            ask.f.player.to(one),
            ask.f.from.to(at),
            ask.f.till.to(at + 10L),
          ]),
        )
        "ok"
      } catch {
        @m.Refused(code~, ..) => code
        @app.Broken(why) =>
          if why.contains("say so with may_grow") {
            "stopped"
          } else {
            why
          }
        error => raise error
      },
    )
  }
  trial.close()
  out
}

///|
async test "what follows from a decision adds one of the rows it went by only where it is said why" {
  let on = async fn(store : @app.Store) {
    assert_eq(arranged(store, arrange()), ["stopped", "stopped", "stopped"])
  }
  let on_said = async fn(store : @app.Store) {
    assert_eq(
      arranged(store, arrange(may_grow="it is the time it has found room for")),
      ["ok", "no_room", "ok"],
    )
  }
  on(@app.sqlite(":memory:"))
  on_said(@app.sqlite(":memory:"))
  @bench.on_postgres("room", async fn(url) { on_said(@app.postgres(url)) })
}
