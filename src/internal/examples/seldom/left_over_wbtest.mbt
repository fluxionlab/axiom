// What is left for somebody to look at: how often a thing is tried before that and how long lies between, and an answer
// that comes when nobody waits for it any more.

///|
priv struct Gauge {
  knot : @m.Field[Gauge, Knot, @m.Staged]
  level : @m.Field[Gauge, Int64, @m.Mutable]
  due : @m.Field[Gauge, @m.Time, @m.Fixed]
}

///|
let gauge_pen : @m.Pen[Gauge] = @m.pen(@m.name("Gauge"), c => {
  knot: c.state("knot", all=[Tight, Undone], born=[Tight]),
  level: c.mutable("level", @m.int),
  due: c.col("due", @m.time),
})

///|
let gauge : @m.Entity[Gauge] = gauge_pen.entity()

///|
priv struct Depth {
  fathoms : @m.Field[Depth, Int64, @m.Fixed]
}

///|
let down_already : @m.Refusal = @m.refusal("down_already")

///|
/// There is no room for the level twice.
let rises : @m.Timer[Gauge] = @m.timer("Rises", of=gauge, at=g => g.due, while_=_ => {
  @m.lit(true)
})

///|
fn reading(late : @m.Late[Gauge, Depth]) -> @m.Process[Gauge, Depth] {
  gauge_pen.process(
    "Reading",
    state=g => g.knot,
    starts=[Tight],
    sends=_ => [],
    retry=@m.retry(times=5, within=@m.minutes(10)),
    receipt=c => { fathoms: c.col("fathoms", @m.int), },
    completed=(p, h, e) => {
      @m.always(gauge_pen.apply(h.set(gauge.f.level, e.answer(p.fathoms))))
    },
    failed=(_, _) => @m.always(@m.skip(why="nobody could say")),
    unknown=Tight,
    look_up=@m.look_up_every(@m.minutes(5)),
    turned=@m.turned_only_recorded(),
    late~,
  )
}

///|
priv struct Takes_down {
  gauge : @m.Field[Takes_down, @m.Id[Gauge], @m.Told]
}

///|
let takes_down : @m.Interaction[Takes_down, Unit, @m.System] = @m.interaction(
  "TakesDown",
  who=@m.system,
  outcome=@m.done(),
  i => { gauge: i.arg_id("gauge_id", gauge.name, @m.anyones()), },
)

///|
/// What somebody is to look at, whether or not anybody is said to.
async fn troubles(engine : @engine.Engine) -> Array[String] {
  engine.env.driver
  .query(
    "SELECT \"kind\", \"at\" FROM \{@names.kernel_table(Trouble)} WHERE \"kind\" <> 'trying'",
    [],
  )
  .map(r => {
    match (r.get_at(0), r.get_at(1)) {
      (Some(Text(kind)), Some(Text(at))) => "\{kind} \{at}"
      _ => "?"
    }
  })
}

///|
fn a_yard(more : Array[@m.Part], whose : @m.Unfinished) -> Array[@m.Module] {
  [
    @m.module_(
      "gauges",
      [gauge.part(), rises.part(), ..more, takes_down.part(), whose.part()],
      wires=w => {
        w.on(rises.due(), [
          @m.at(gauge, _ => @m.own_row(), (g, _) => {
            @m.always(
              gauge_pen.apply(
                g.set(gauge.f.level, g[gauge.f.level] + g[gauge.f.level]),
              ),
            )
          }),
        ])
        w.when_asked(takes_down, (i, _) => {
          [
            @m.at(gauge, e => @m.by_id(e[i.gauge]), (g, _) => {
              @m.always(
                gauge_pen.apply(
                  g.moves(
                    gauge.f.knot,
                    from=[Tight],
                    to=Undone,
                    or_refuse=down_already,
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
priv struct Puts_up {
  level : @m.Field[Puts_up, Int64, @m.Told]
  due : @m.Field[Puts_up, @m.Time, @m.Told]
  gauges : @m.Appends[Puts_up, Gauge]
}

///|
let puts_up : @m.Interaction[Puts_up, Unit, @m.System] = @m.interaction(
  "PutsUp",
  who=@m.system,
  outcome=@m.done(ignoring=[gauge.f.knot.ignored()]),
  i => {
    level: i.arg("level", @m.int),
    due: i.arg("due", @m.time),
    gauges: i.appends(gauge),
  },
  decide=(_, a, i) => {
    [
      gauge_pen.row(i.gauges, [
        gauge.f.knot.born(Tight),
        gauge.f.level.to(a[i.level]),
        gauge.f.due.to(a[i.due]),
      ]),
    ]
  },
)

///|
/// After how many minutes it is given up. The clock of a test does not go on where something fails, so it is one of
/// its own that goes on here.
async fn given_up_after(store : @app.Store, whose : @m.Unfinished) -> Int32 {
  let modules = a_yard([puts_up.part()], whose)
  @debug.assert_eq(@app.check_all(modules), [])
  let now = Ref(0L)
  let (app, door) = @app.App::open(modules, store~, clock=() => {
    @m.at_ms(now.val)
  })
  let engine = app.engine(@kernel.Cap::mint())
  let worker = @outside.Worker::new(engine, name="one", [])
  ignore(
    app.dispatch(puts_up, by=door.system("the yard"), [
      puts_up.f.level.to(9_000_000_000_000_000_000L),
      puts_up.f.due.to(@m.at_ms(0L)),
    ]),
  )
  let mut after = -1
  for minute in 0..<40 {
    now.val = minute.to_int64() * 60_000L
    ignore(
      worker.due_round(@run.Halt::new()) catch {
        @run.Stop::Broken(_) => { did: 0, more: false, next_at: None, }
        stop => raise stop
      },
    )
    if troubles(engine) is [_, ..] {
      after = minute
      break
    }
  }
  app.close()
  after
}

///|
let patience : Array[(String, @m.Unfinished, Int32)] = [
  ("somebody, nothing said", @m.unfinished_goes_to(@m.system), 2),
  ("somebody, once", @m.unfinished_goes_to(@m.system, tries=1), 0),
  (
    "somebody, five minutes apart",
    @m.unfinished_goes_to(@m.system, apart=@m.minutes(5)),
    10,
  ),
  ("nobody, nothing said", @m.unfinished_only_kept(), 2),
  ("nobody, once", @m.unfinished_only_kept(tries=1), 0),
  (
    "nobody, twice, five minutes apart",
    @m.unfinished_only_kept(tries=2, apart=@m.minutes(5)),
    5,
  ),
]

///|
async test "a thing is tried as often and as far apart as is said before it is left" {
  let out = []
  for one in patience {
    out.push((one.0, given_up_after(@app.sqlite(":memory:"), one.1)))
  }
  @debug.assert_eq(out, patience.map(p => (p.0, p.2)))
}

///|
async test "a thing is tried as often as is said before it is left, on PostgreSQL" {
  for n, one in patience {
    @bench.on_postgres("patience_\{n}", async fn(url) {
      @debug.assert_eq(
        (one.0, given_up_after(@app.postgres(url), one.1)),
        (one.0, one.2),
      )
    })
  }
}

///|
/// What is left of an answer to a gauge that has been taken down, and the level it stands at.
async fn answered_late(
  store : @app.Store,
  late : @m.Late[Gauge, Depth],
) -> String {
  let reads = reading(late)
  let modules = a_yard(
    [puts_up.part(), reads.part()],
    @m.unfinished_goes_to(@m.system),
  )
  @debug.assert_eq(@app.check_all(modules), [])
  let t = @trial.Trial::open(modules, store~, starts_at=@m.at_ms(0L))
  let one = t
    .app()
    .dispatch(puts_up, by=t.door().system("the yard"), [
      puts_up.f.level.to(1L),
      puts_up.f.due.to(@m.at_ms(0L).plus(@m.days(9))),
    ])
    .born(gauge)[0]
  ignore(
    t
    .app()
    .dispatch(takes_down, by=t.door().system("the yard"), [
      takes_down.f.gauge.to(one),
    ]),
  )
  t.answers(reads, one, Completed([reads.f.fathoms.to(5L)]))
  let level = t.row(gauge, one).unwrap()[gauge.f.level]
  let said = troubles(t.under()).join(", ")
  t.close()
  "level \{level}, left: \{said}"
}

///|
async fn late_answers(
  on : async (String, @m.Late[Gauge, Depth]) -> String,
) -> Unit {
  @debug.assert_eq(on("does", @m.late_does()), "level 1, left: nowhere Reading")
  @debug.assert_eq(on("only", @m.late_only_recorded()), "level 1, left: ")
}

///|
async test "an answer nobody waits for is left to somebody, unless it is enough to have it on record" {
  late_answers((_, late) => answered_late(@app.sqlite(":memory:"), late))
}

///|
async test "an answer nobody waits for is left to somebody, on PostgreSQL" {
  late_answers((name, late) => {
    let mut said = ""
    @bench.on_postgres("late_\{name}", async fn(url) {
      said = answered_late(@app.postgres(url), late)
    })
    said
  })
}
