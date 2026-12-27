// Where it is said who comes first, whoever comes later finds what the earlier ones have done, also
// where he only looks.

///|
struct Tally {
  counted : @m.Field[Tally, Int64, @m.Derived]
}

///|
let tally_pen : @m.Pen[Tally] = @m.pen(@m.name("Tally"), c => {
  counted: c.derived("counted", @m.int),
})

///|
let tally : @m.Entity[Tally] = tally_pen.entity()

///|
struct Tick {
  tally : @m.Field[Tick, @m.Id[Tally], @m.Link]
  nth : @m.Field[Tick, Int64, @m.Fixed]
  counts : @m.Field[Tick, Bool, @m.Fixed]
  saw : @m.Field[Tick, Int64, @m.Kept]
  has_counted : @m.Field[Tick, Bool, @m.Kept]
}

///|
let tick_pen : @m.Pen[Tick] = @m.pen(@m.name("Tick"), c => {
  tally: c.refers("tally_id", tally.name),
  nth: c.col("nth", @m.int),
  counts: c.col("counts", @m.bool),
  saw: c.kept("saw", @m.int, starts=-1L),
  has_counted: c.kept("has_counted", @m.bool, starts=false),
})

///|
let tick : @m.Entity[Tick] = tick_pen.entity()

///|
struct TickAll {
  counts : @m.Field[TickAll, Array[Bool], @m.Told]
  tallies : @m.Appends[TickAll, Tally]
  ticks : @m.Appends[TickAll, Tick]
}

///|
/// The last one asked for is the first in line.
let tick_all : @m.Interaction[TickAll, Unit, @m.System] = @m.interaction(
  "TickAll",
  who=@m.system,
  outcome=@m.done(),
  i => {
    counts: i.arg("counts", @m.list(@m.bool)),
    tallies: i.appends(tally),
    ticks: i.appends(tick),
  },
  decide=(ctx, args, i) => {
    let one = tally_pen.numbered(ctx, i.tallies, [])
    let all = args[i.counts]
    [
      one.row(),
      ..Array::makei(all.length(), n => {
        let at = all.length() - 1 - n
        tick_pen.row(i.ticks, [
          tick.f.tally.to(one.id()),
          tick.f.nth.to(at.to_int64()),
          tick.f.counts.to(all[at]),
        ])
      }),
    ]
  },
)

///|
let ticks : @m.Module = @m.module_(
  "ticks",
  [tally.part(), tick.part(), tick_all.part()],
  wires=w => {
    w.compute(
      tally.f.counted,
      @m.count(tick, by=tick.f.tally, where_=x => x[tick.f.has_counted]),
    )
    w.on(tick.born(), [
      @m.at(tick, _ => @m.own_row(), (x, e) => {
        tick_pen.in_turn(
          by=[e[tick.f.nth].first_least()],
          @m.when(
            x[tick.f.counts],
            tick_pen.apply(x.set(tick.f.has_counted, @m.lit(true))),
          ).otherwise(
            tick_pen.apply(
              x.set(tick.f.saw, x[tick.f.tally.then(tally.f.counted)]),
            ),
          ),
        )
      }),
    ])
  },
)

///|
async test "one that only looks finds what those before him in line have done, and not those after him" {
  let on = async fn(store : @app.Store) {
    let trial = @trial.Trial::open([ticks], store~, starts_at=start)
    let system = trial.door().system("the clock")
    ignore(
      trial
      .app()
      .dispatch(tick_all, by=system, [
        tick_all.f.counts.to([false, true, false, true, true, false]),
      ]),
    )
    let engine = trial.under()
    let saw = engine.env.driver
      .query("SELECT \"saw\" FROM \{@names.table("Tick")} ORDER BY \"nth\"", [])
      .map(r => {
        match r.get_at(0) {
          Some(Int(n)) => n
          _ => -2L
        }
      })
    assert_eq(saw, [0L, -1L, 1L, -1L, -1L, 3L])
    trial.close()
  }
  on(@app.sqlite(":memory:"))
  @bench.on_postgres("ticks", async fn(url) { on(@app.postgres(url)) })
}
