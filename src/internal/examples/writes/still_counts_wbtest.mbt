// Whether somebody counts, asked three ways: of him when he comes himself, of somebody else by a rule, and
// of somebody else by what a query goes by.

///|
/// Somebody with a row of his own.
struct Sentry {
  open : @m.Field[Sentry, Bool, @m.Mutable]
  strong : @m.Field[Sentry, Bool, @m.Mutable]
}

///|
let sentry_row_pen : @m.Pen[Sentry] = @m.pen(@m.name("Sentry"), c => {
  open: c.mutable("open", @m.bool),
  strong: c.mutable("strong", @m.bool),
})

///|
let sentry_row : @m.Entity[Sentry] = sentry_row_pen.entity()

///|
/// What he acts through.
struct Watch {
  by : @m.Field[Watch, @m.Id[Sentry], @m.Link]
  on : @m.Field[Watch, Bool, @m.Mutable]
}

///|
let watch_row_pen : @m.Pen[Watch] = @m.pen(@m.name("Watch"), c => {
  by: c.refers("by_id", sentry_row.name),
  on: c.mutable("on", @m.bool),
})

///|
let watch_row : @m.Entity[Watch] = watch_row_pen.entity()

///|
let shut_ : @m.Refusal = @m.refusal("shut", status=403)

///|
let weak : @m.Refusal = @m.refusal("weak", status=403)

///|
let off : @m.Refusal = @m.refusal("off", status=403)

///|
let no_second : @m.Refusal = @m.refusal("no_second", status=403)

///|
let second_shown : @m.Claim[Bool] = @m.claim("second", @m.bool)

///|
let sentry : @m.Who[Sentry] = @m.callers("sentry", of=sentry_row, live=me => {
  [(me[sentry_row.f.open], shut_)]
})

///|
/// He counts only with something his credentials say.
let sentry_sure : @m.Who[Sentry] = @m.callers("sentry", of=sentry_row, live=me => {
  [
    (me[sentry_row.f.open], shut_),
    (me.claim(second_shown).known(x => x, if_none=false), no_second),
  ]
})

///|
fn strong_only(who : @m.Who[Sentry]) -> @m.Who[Sentry] {
  who.only("strong", me => me[sentry_row.f.strong], or_refuse=weak)
}

///|
fn watching(as_ : @m.Who[Sentry]) -> @m.Who[Watch] {
  @m.acting("watching", of=watch_row, through=watch_row.f.by, as_~, live=me => {
    [(me[watch_row.f.on], off)]
  })
}

///|
/// Something that is about one of them, and by what the rule about it has found.
struct About[U] {
  of : @m.Field[About[U], @m.Id[U], @m.Link]
  counts : @m.Field[About[U], String, @m.Mutable]
}

///|
struct Tell[U] {
  of : @m.Field[Tell[U], @m.Id[U], @m.Told]
  rows : @m.Appends[Tell[U], About[U]]
}

///|
struct Seen_[U] {
  id : @m.Field[Seen_[U], @m.Id[About[U]], @m.Shown]
}

///|
/// The answer when he comes himself, what a rule finds, and whether a query that goes by it shows the row.
async fn[U] asked_of(
  t : @trial.Trial,
  who : AskedOf[U],
  by : @m.By[U],
  id : @m.Id[U],
) -> String {
  let himself = code(() => ignore(t.app().dispatch(who.comes, by~, [])))
  let told = code(async fn() {
    let of = [who.tells.f.of.to(id)]
    ignore(t.app().dispatch(who.tells, by=@m.not_signed_in, of))
  })
  guard told == "done" else { return "\{himself}; telling: \{told}" }
  let by_rule = t.rows(who.about).map(r => r[who.about.f.counts]).join(",")
  let seen = t.app().ask(who.sees, by=@m.not_signed_in, []).rows.length()
  "\{himself}; rule: \{by_rule}; read: \{if seen == 1 { "counts" } else { "does not" }}"
}

///|
struct AskedOf[U] {
  about : @m.Entity[About[U]]
  comes : @m.Interaction[Any_, Unit, U]
  tells : @m.Interaction[Tell[U], Unit, @m.Anyone]
  sees : @m.Query[Seen_[U]]
  modules : Array[@m.Module]
}

///|
fn[U] asking_of(who : @m.Who[U], of : @m.Entity[U]) -> AskedOf[U] {
  let about_pen : @m.Pen[About[U]] = @m.pen(@m.name("About"), c => {
    of: c.refers("of_id", of.name),
    counts: c.mutable("counts", public_(@m.text(least=0, most=20))),
  })
  let about : @m.Entity[About[U]] = about_pen.entity()
  let comes : @m.Interaction[Any_, Unit, U] = @m.interaction(
    "Come",
    who~,
    outcome=@m.done(),
    nothing,
  )
  let tells : @m.Interaction[Tell[U], Unit, @m.Anyone] = @m.interaction(
    "Tell",
    who=@m.anyone,
    outcome=@m.done(),
    i => {
      of: i.arg_id("of_id", of.name, @m.anyones()),
      rows: i.appends(about),
    },
    decide=(_, args, i) => {
      [
        about_pen.row(i.rows, [about.f.of.to(args[i.of]), about.f.counts.to("")]),
      ]
    },
  )
  let sees : @m.Query[Seen_[U]] = @m.query(
    "See",
    of=about,
    under=[
      @m.grant(
        "counting",
        of=about,
        to=@m.anyone,
        allows=(a, _) => who.is_live(a[about.f.of]),
        shows=a => [a.of.see()],
      ),
    ],
    at_most=5,
    q => { id: q.id(), },
  )
  let rule : @m.Step[About[U]] = @m.at(about, _ => @m.own_row(), (a, _) => {
    @m.when(
      who.is_live(a[about.f.of]),
      about_pen.apply(a.set(about.f.counts, @m.lit("counts"))),
    ).otherwise(about_pen.apply(a.set(about.f.counts, @m.lit("does not"))))
  })
  {
    about,
    comes,
    tells,
    sees,
    modules: [
      @m.module_(
        "m",
        [
          sentry_row.part(),
          watch_row.part(),
          about.part(),
          comes.part(),
          tells.part(),
          sees.part(),
        ],
        wires=w => w.on(about.born(), [rule]),
      ),
    ],
  }
}

///|
/// Of one with a row of his own.
async fn one_sentry(
  store : @app.Store,
  who : @m.Who[Sentry],
  open~ : Bool,
  strong~ : Bool,
) -> String {
  let asking = asking_of(who, sentry_row)
  let t = @trial.Trial::open(asking.modules, store~, starts_at=start)
  let id = t.seed(sentry_row, [
    @trial.holds(sentry_row.f.open, open),
    @trial.holds(sentry_row.f.strong, strong),
  ])
  let by = t.door().signed_in(who, id, until=start.plus(@m.days(1)))
  let said = asked_of(t, asking, by, id)
  t.close()
  said
}

///|
/// Of one who acts through a row of his.
async fn one_watch(
  store : @app.Store,
  as_ : @m.Who[Sentry],
  open~ : Bool,
  strong~ : Bool,
) -> String {
  let who = watching(as_)
  let asking = asking_of(who, watch_row)
  let t = @trial.Trial::open(asking.modules, store~, starts_at=start)
  let below = t.seed(sentry_row, [
    @trial.holds(sentry_row.f.open, open),
    @trial.holds(sentry_row.f.strong, strong),
  ])
  let id = t.seed(watch_row, [
    @trial.holds(watch_row.f.by, below),
    @trial.holds(watch_row.f.on, true),
  ])
  let by = t
    .door()
    .signed_in(as_, below, until=start.plus(@m.days(1)))
    .acting(who, id)
  let said = asked_of(t, asking, by, id)
  t.close()
  said
}

///|
/// Each way of saying who counts, and what is told of it. Each has a database of its own.
let ways_to_count : Array[(String, async (@app.Store) -> String, String)] = [
  (
    "he counts",
    store => one_sentry(store, sentry, open=true, strong=false),
    "done; rule: counts; read: counts",
  ),
  (
    "he does not",
    store => one_sentry(store, sentry, open=false, strong=false),
    "shut; rule: does not; read: does not",
  ),
  (
    "only, and he is",
    store => one_sentry(store, strong_only(sentry), open=true, strong=true),
    "done; rule: counts; read: counts",
  ),
  (
    "only, and he is not",
    store => one_sentry(store, strong_only(sentry), open=true, strong=false),
    "weak; rule: does not; read: does not",
  ),
  (
    "the one below does not count",
    store => one_watch(store, sentry, open=false, strong=false),
    "shut; rule: does not; read: does not",
  ),
  (
    "the one below is let through",
    store => {
      let as_ = sentry.even_if_not_live([shut_], why="to hand it over")
      one_watch(store, as_, open=false, strong=false)
    },
    "done; rule: counts; read: counts",
  ),
  (
    "only below, and he is not",
    store => one_watch(store, strong_only(sentry), open=true, strong=false),
    "weak; rule: does not; read: does not",
  ),
  (
    "the one below is let through although his credentials do not say it",
    store => {
      let as_ = sentry_sure.even_if_not_live([no_second], why="to hand it over")
      one_watch(store, as_, open=true, strong=false)
    },
    "done; rule: counts; read: counts",
  ),
]

///|
/// All of them are tried, so that one run shows each that is told otherwise.
async test "whether somebody counts is the same, whoever asks: he himself, a rule, a query" {
  let wrong = []
  let tried = async fn(store : @app.Store, at : String, nth : Int32) {
    let (about, ask, wanted) = ways_to_count[nth]
    let said = ask(store) catch { error => told_of(error) }
    if said != wanted {
      wrong.push("\{at}, \{about}:\n  \{said}\nand not\n  \{wanted}")
    }
  }
  for nth in 0..<ways_to_count.length() {
    tried(@app.sqlite(":memory:"), "SQLite", nth)
    @bench.on_postgres("still_counts_\{nth}", async fn(url) {
      tried(@app.postgres(url), "PostgreSQL", nth)
    })
  }
  if wrong is [_, ..] {
    fail(wrong.join("\n"))
  }
}

///|
/// A place somebody looks after, open or shut.
struct Gatehouse {
  by : @m.Field[Gatehouse, @m.Id[Sentry], @m.Link]
  open : @m.Field[Gatehouse, Bool, @m.Mutable]
}

///|
let gatehouse_pen : @m.Pen[Gatehouse] = @m.pen(@m.name("Gatehouse"), c => {
  by: c.refers("by_id", sentry_row.name),
  open: c.mutable("open", @m.bool),
})

///|
let gatehouse : @m.Entity[Gatehouse] = gatehouse_pen.entity()

///|
struct Duty {
  by : @m.Field[Duty, @m.Id[Gatehouse], @m.Link]
  on : @m.Field[Duty, Bool, @m.Mutable]
}

///|
let duty_row_pen : @m.Pen[Duty] = @m.pen(@m.name("Duty"), c => {
  by: c.refers("by_id", gatehouse.name),
  on: c.mutable("on", @m.bool),
})

///|
let duty_row : @m.Entity[Duty] = duty_row_pen.entity()

///|
struct GiveUp {
  duty : @m.Field[GiveUp, @m.Id[Duty], @m.Found]
}

///|
/// The payload names a duty, which is his as long as whoever acts through it counts: `below` is who that is,
/// one layer down.
async fn giving_up(below : @m.Who[Gatehouse]) -> String {
  let duty = @m.acting("duty", of=duty_row, through=duty_row.f.by, as_=below, live=me => {
    [(me[duty_row.f.on], off)]
  })
  let gives_up : @m.Interaction[GiveUp, Unit, Sentry] = @m.interaction(
    "GiveUp",
    who=sentry,
    outcome=@m.done(),
    i => {
      duty: i.arg_row(
        "duty",
        duty_row.name,
        whose=@m.mine((d, him) => {
          duty.is_live(d.id()) &
          d[duty_row.f.by.then(gatehouse.f.by)].equals(him.id())
        }),
      ),
    },
  )
  let t = @trial.Trial::open(
    [
      @m.module_(
        "m",
        [sentry_row.part(), gatehouse.part(), duty_row.part(), gives_up.part()],
        wires=w => {
          w.when_asked(gives_up, (i, _) => {
            [
              @m.at(duty_row, e => @m.by_id(e[i.duty]), (d, _) => {
                @m.always(
                  duty_row_pen.apply(d.set(duty_row.f.on, @m.lit(false))),
                )
              }),
            ]
          })
        },
      ),
    ],
    store=@app.sqlite(":memory:"),
    starts_at=start,
  )
  let him = t.seed(sentry_row, [
    @trial.holds(sentry_row.f.open, true),
    @trial.holds(sentry_row.f.strong, true),
  ])
  let place = t.seed(gatehouse, [
    @trial.holds(gatehouse.f.by, him),
    @trial.holds(gatehouse.f.open, true),
  ])
  let id = t.seed(duty_row, [
    @trial.holds(duty_row.f.by, place),
    @trial.holds(duty_row.f.on, true),
  ])
  let by = t.door().signed_in(sentry, him, until=start.plus(@m.days(1)))
  let said = code(() => {
    ignore(t.app().dispatch(gives_up, by~, [gives_up.f.duty.to(id)]))
  })
  t.close()
  said
}

///|
/// The row that somebody else's counting hangs on is not among those that are held, so it is not asked for,
/// however far below it is said.
async test "whose a row is cannot go by somebody who counts only while another does" {
  let open_ = (me : @m.Me[@m.Plain, Gatehouse]) => (me[gatehouse.f.open], shut_)
  let alone = @m.callers("gatehouse", of=gatehouse, live=me => [open_(me)])
  let leaning = @m.callers("gatehouse", of=gatehouse, live=me => {
    [open_(me), (sentry.is_live(me[gatehouse.f.by]), weak)]
  })
  assert_eq(giving_up(alone), "done")
  let told = giving_up(leaning) catch { error => told_of(error) }
  assert_eq(
    told, "open GiveUp.duty: whether gatehouse counts, who does so only as long as somebody else does, in whose a row is, cannot be asked of the database yet",
  )
}
