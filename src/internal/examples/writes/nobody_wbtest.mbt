// Who made a row, where it may have been nobody of that kind: it is empty then, whatever it was that made it.

///|
priv struct Buoy {
  for_ : @m.Field[Buoy, String, @m.Fixed]
  by : @m.Field[Buoy, @m.Id[Rower]?, @m.Stamped]
  note : @m.Field[Buoy, @m.Personal[String], @m.Fixed]
}

///|
let buoy_pen : @m.Pen[Buoy] = @m.pen(@m.name("Buoy"), c => {
  let by = c.may_caller("by_id", rower.name)
  {
    for_: c.col("for", plate),
    by,
    note: c.held_by(
      c.col("note", @m.personal(@m.text(least=1, most=20))),
      by.present(),
    ),
  }
})

///|
let buoy : @m.Entity[Buoy] = buoy_pen.entity()

///|
let plate : @m.Type[String] = @m.not_personal(@m.text(least=1, most=20))

///|
priv struct Rower {
  licence : @m.Field[Rower, String, @m.Fixed]
}

///|
let rower : @m.Entity[Rower] = @m.pen(@m.name("Rower"), c => {
  licence: c.col("licence", plate),
}).entity()

///|
let rowing : @m.Who[Rower] = @m.callers("rowing", of=rower)

///|
priv struct Pilot {
  pilot_no : @m.Field[Pilot, String, @m.Fixed]
}

///|
let pilot : @m.Entity[Pilot] = @m.pen(@m.name("Pilot"), c => {
  pilot_no: c.col("pilot_no", plate),
}).entity()

///|
let piloting : @m.Who[Pilot] = @m.callers("piloting", of=pilot)

///|
priv enum Sounded {
  Unsounded
  Deep
}

///|
impl @m.Choice for Sounded with fn text(self) {
  match self {
    Unsounded => "unsounded"
    Deep => "deep"
  }
}

///|
impl @m.State for Sounded with fn next(self) {
  match self {
    Unsounded => [Deep]
    Deep => []
  }
}

///|
/// A place that is to be marked. It is sounded by somebody outside, and looked after when it is due.
priv struct Shoal {
  knot : @m.Field[Shoal, Sounded, @m.Staged]
  due : @m.Field[Shoal, @m.Time, @m.Fixed]
}

///|
let shoal_pen : @m.Pen[Shoal] = @m.pen(@m.name("Shoal"), c => {
  knot: c.state("knot", all=[Unsounded, Deep], born=[Unsounded]),
  due: c.col("due", @m.time),
})

///|
let shoal : @m.Entity[Shoal] = shoal_pen.entity()

///|
let sounded_already : @m.Refusal = @m.refusal("sounded_already")

///|
priv struct Depth {
  fathoms : @m.Field[Depth, Int64, @m.Fixed]
}

///|
/// The answer itself makes one.
let sounding : @m.Process[Shoal, Depth] = shoal_pen.process(
  "Sounding",
  state=s => s.knot,
  starts=[Unsounded],
  sends=_ => [],
  retry=@m.retry(times=5, within=@m.minutes(10)),
  receipt=c => { fathoms: c.col("fathoms", @m.int), },
  completed=(_, h, _) => {
    @m.always(
      shoal_pen.apply(
        h.moves(
          shoal.f.knot,
          from=[Unsounded],
          to=Deep,
          or_refuse=sounded_already,
        ),
        more=[
          buoy_pen.born(_ => {
            [buoy.f.for_.to("answer"), buoy.f.note.to(@m.Personal::of("calm"))]
          }),
        ],
      ),
    )
  },
  failed=(_, _) => @m.always(@m.skip(why="nobody could say")),
  unknown=Unsounded,
  look_up=@m.look_up_every(@m.minutes(5)),
  turned=@m.turned_only_recorded(),
)

///|
let looked_after : @m.Timer[Shoal] = @m.timer(
  "LookedAfter",
  of=shoal,
  at=s => s.due,
  while_=_ => @m.lit(true),
)

///|
priv struct Drops {
  buoys : @m.Appends[Drops, Buoy]
  shoals : @m.Appends[Drops, Shoal]
}

///|
/// Makes one, and a shoal, for which a rule makes another.
fn[U] drops(name : String, who : @m.Who[U]) -> @m.Interaction[Drops, Unit, U] {
  @m.interaction(
    name,
    who~,
    outcome=@m.done(ignoring=[shoal.f.knot.ignored()]),
    i => { buoys: i.appends(buoy), shoals: i.appends(shoal), },
    decide=(_, _, i) => {
      [
        buoy_pen.row(i.buoys, [
          buoy.f.for_.to(name),
          buoy.f.note.to(@m.Personal::of("calm")),
        ]),
        shoal_pen.row(i.shoals, [
          shoal.f.knot.born(Unsounded),
          shoal.f.due.to(@m.at_ms(0L).plus(@m.hours(1))),
        ]),
      ]
    },
  )
}

///|
let drops_one : @m.Interaction[Drops, Unit, Rower] = drops("rower", rowing)

///|
let drops_another : @m.Interaction[Drops, Unit, Pilot] = drops(
  "pilot", piloting,
)

///|
let came_loose : @m.Interaction[Drops, Unit, @m.System] = drops(
  "system", @m.system,
)

///|
/// What each was made for, and whether Ann is said to have made it, in this order.
async fn who_dropped_them(store : @app.Store) -> Unit {
  let modules = [
    @m.module_(
      "buoys",
      [
        rower.part(),
        pilot.part(),
        buoy.part(),
        shoal.part(),
        sounding.part(),
        looked_after.part(),
        drops_one.part(),
        drops_another.part(),
        came_loose.part(),
        @m.unfinished_goes_to(@m.system).part(),
      ],
      wires=w => {
        w.on(shoal.born(), [
          @m.at(shoal, _ => @m.own_row(), (_, _) => {
            @m.always(
              buoy_pen.births(_ => {
                [
                  buoy.f.for_.to("rule"),
                  buoy.f.note.to(@m.Personal::of("calm")),
                ]
              }),
            )
          }),
        ])
        w.on(looked_after.due(), [
          @m.at(shoal, _ => @m.own_row(), (_, _) => {
            @m.always(
              buoy_pen.births(_ => {
                [
                  buoy.f.for_.to("timer"),
                  buoy.f.note.to(@m.Personal::of("calm")),
                ]
              }),
            )
          }),
        ])
      },
    ),
  ]
  @debug.assert_eq(@app.check_all(modules), [])
  let t = @trial.Trial::open(modules, store~, starts_at=@m.at_ms(0L))
  let ann = t.seed(rower, [@trial.holds(rower.f.licence, "ann")])
  let joe = t.seed(pilot, [@trial.holds(pilot.f.pilot_no, "joe")])
  let until = @m.at_ms(0L).plus(@m.days(1))
  let seen : Array[@m.Id[Buoy]] = []
  let new = async fn() -> Array[String] {
    let out = []
    for r in t.rows(buoy) {
      if !seen.contains(r.id()) {
        seen.push(r.id())
        let by = match r[buoy.f.by] {
          Some(id) => if id == ann { "ann" } else { "somebody else" }
          None => "nobody"
        }
        out.push("\{r[buoy.f.for_]}: \{by}")
      }
    }
    out.sort()
    out
  }
  let hers = t
    .app()
    .dispatch(drops_one, by=t.door().signed_in(rowing, ann, until~), [])
    .born(shoal)[0]
  @debug.assert_eq(new(), ["rule: ann", "rower: ann"])
  ignore(
    t
    .app()
    .dispatch(drops_another, by=t.door().signed_in(piloting, joe, until~), []),
  )
  @debug.assert_eq(new(), ["rule: nobody", "pilot: nobody"])
  ignore(t.app().dispatch(came_loose, by=t.door().system("the tide"), []))
  @debug.assert_eq(new(), ["rule: nobody", "system: nobody"])
  // Of the shoal that she has made too: it is not she who calls now.
  t.answers(sounding, hers, Completed([sounding.f.fathoms.to(3L)]))
  @debug.assert_eq(new(), ["answer: nobody"])
  t.pass(@m.hours(2))
  @debug.assert_eq(new(), ["timer: nobody", "timer: nobody", "timer: nobody"])
  t.close()
}

///|
async test "who made a row is empty where nobody of that kind has" {
  who_dropped_them(@app.sqlite(":memory:")) catch {
    @app.Broken(why) => fail(why)
    error => raise error
  }
}

///|
async test "who made a row is empty where nobody of that kind has, on PostgreSQL" {
  @bench.on_postgres("nobody_made", async fn(url) {
    who_dropped_them(@app.postgres(url)) catch {
      @app.Broken(why) => fail(why)
      error => raise error
    }
  })
}
