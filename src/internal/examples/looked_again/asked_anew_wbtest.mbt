// What a dispatch hangs on is asked once more in a test, and there are several kinds of it. One that is not asked any more
// says nothing, and nobody misses it: so each has to come up here.

///|
struct Chest {
  lid : @m.Field[Chest, Lid, @m.Staged]
  many : @m.Field[Chest, Int64, @m.Derived]
}

///|
let chest_pen : @m.Pen[Chest] = @m.pen(
  @m.name("Chest"),
  c => {
    lid: c.state("lid", all=[Open, Shut], born=[Open]),
    many: c.derived("many", @m.int),
  },
  gates=c => {
    [@m.gate(c.lid, Shut, h => h[c.many].at_least(@m.lit(1L)), or_refuse=no)]
  },
)

///|
let chest : @m.Entity[Chest] = chest_pen.entity()

///|
/// It is from a parish or from a ringer.
struct Thing {
  chest : @m.Field[Thing, @m.Id[Chest], @m.Link]
  nr : @m.Field[Thing, Int64, @m.Fixed]
  whence : @m.OneOf[Thing]
  parish : @m.Field[Thing, @m.Id[Parish]?, @m.Picked]
  ringer : @m.Field[Thing, @m.Id[Ringer]?, @m.Picked]
  put_away : @m.Field[Thing, Bool, @m.Mutable]
}

///|
let thing_pen : @m.Pen[Thing] = @m.pen(
  @m.name("Thing"),
  c => {
    let whence = c.points_to_one()
    {
      chest: c.refers("chest_id", chest.name),
      nr: c.col("nr", @m.int),
      whence,
      parish: whence.refers("parish_id", parish.name),
      ringer: whence.refers("ringer_id", ringer.name),
      put_away: c.mutable("put_away", @m.bool),
    }
  },
  keys=t => [@m.key([t.chest.col(), t.nr.col()], replays=true, or_refuse=no)],
)

///|
let thing : @m.Entity[Thing] = thing_pen.entity()

///|
struct Puts {
  chest : @m.Field[Puts, @m.Id[Chest], @m.Told]
  parish : @m.Field[Puts, @m.Id[Parish], @m.Told]
  nr : @m.Field[Puts, Int64, @m.Told]
}

///|
let puts : @m.Interaction[Puts, Unit, @m.System] = @m.interaction(
  "Puts",
  who=@m.system,
  outcome=@m.done(),
  i => {
    chest: i.arg_id("chest_id", chest.name, @m.anyones()),
    parish: i.arg_id(
      "parish_id",
      parish.name,
      @m.anyones().on_its_own(why="any parish does"),
    ),
    nr: i.arg("nr", @m.int),
  },
)

///|
struct Shuts {
  chest : @m.Field[Shuts, @m.Id[Chest], @m.Told]
}

///|
let shuts_it : @m.Interaction[Shuts, Unit, @m.System] = @m.interaction(
  "ShutsIt",
  who=@m.system,
  outcome=@m.done(),
  i => { chest: i.arg_id("chest_id", chest.name, @m.anyones()), },
)

///|
/// A thing is put into a chest, once for each number; and when the chest is shut all in it are put away, and no more
/// come in.
let chests : @m.Module = @m.module_(
  "chests",
  [
    parish.part(),
    ringer.part(),
    chest.part(),
    thing.part(),
    puts.part(),
    shuts_it.part(),
  ],
  wires=w => {
    let f = thing.f
    w.compute(chest.f.many, @m.count(thing, by=f.chest))
    w.when_asked(puts, (i, _) => {
      [
        @m.at(chest, e => @m.by_id(e[i.chest]), (c, e) => {
          @m.always(
            thing_pen.births(_ => {
              [
                f.chest.from(c.id()),
                f.nr.from(e[i.nr]),
                ..f.whence.from(f.parish, e[i.parish]),
                f.put_away.from(@m.lit(false)),
              ]
            }),
          )
        }),
      ]
    })
    w.when_asked(shuts_it, (i, _) => {
      [
        @m.at(chest, e => @m.by_id(e[i.chest]), (c, _) => {
          @m.always(
            chest_pen.apply(
              c.moves(chest.f.lid, from=[Open], to=Shut, or_refuse=no),
            ),
          )
        }),
      ]
    })
    w.on(chest.f.lid.enters(Shut), [
      @m.each(
        thing,
        within=f.chest,
        of=e => e.id(),
        where_=(x, _) => x[f.nr].at_least(@m.lit(0L)),
        door=@m.closed((e, _) => e[chest.f.lid].among([Shut]), or_refuse=no),
        (x, _) => @m.always(thing_pen.apply(x.set(f.put_away, @m.lit(true)))),
      ),
    ])
  },
)

///|
async test "whatever is asked once more is asked of something here" {
  let seen : Map[String, Int32] = Map([])
  let on = async fn(
    name : String,
    modules : Array[@m.Module],
    f : async (@trial.Trial, @m.By[@m.System]) -> Unit,
  ) {
    on_new("anew_\{name}", modules, async fn(t, by) {
      f(t, by)
      for kind, n in t.under().asked_anew() {
        seen[kind] = seen.get_or_default(kind, 0) + n
      }
    })
  }
  on("chests", [chests], async fn(t, by) {
    let p = t.seed(parish, [@trial.holds(parish.f.open, true)])
    let c = t.seed(chest, [@trial.holds(chest.f.lid, Open)])
    let app = t.app()
    for _ in 0..<2 {
      ignore(
        app.dispatch(puts, by~, [
          puts.f.chest.to(c),
          puts.f.parish.to(p),
          puts.f.nr.to(1L),
        ]),
      )
    }
    ignore(app.dispatch(shuts_it, by~, [shuts_it.f.chest.to(c)]))
  })
  let left = tank.f.left
  for
    one in [
      (
        "tanks",
        then_left(pen=asking_pen, (_, e) => {
          e[draught.f.tank.then(left)] - e[draught.f.amount]
        }),
      ),
      ("given", as_given(true)),
    ] {
    on(one.0, one.1, async fn(t, by) {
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
      ignore(
        said_by(() => {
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
        }),
      )
    })
  }
  // One card more, by a rule, where the tray counts them.
  let tray = trays(true)
  let lay = lay_by(tray, Whole, true)
  on("trays", trays_of(tray, lay, by_rule=true), async fn(t, by) {
    let id = t.seed(tray, [])
    ignore(
      t
      .app()
      .dispatch(lay, by~, [lay.f.tray.to(id), lay.f.n.to(9L), lay.f.many.to(1L)]),
    )
  })
  on(
    "coasts",
    coasts(
      @m.lookup(berth.f.quay.then(quay.f.most)),
      @m.lookup(quay.f.harbour.then(harbour.f.most)),
    ),
    async fn(t, by) {
      let c = t.seed(coast, [@trial.holds(coast.f.most, 10L)])
      let h = t.seed(harbour, [@trial.holds(harbour.f.coast, c)])
      let q = t.seed(quay, [@trial.holds(quay.f.harbour, h)])
      ignore(
        t.seed(berth, [
          @trial.holds(berth.f.quay, q),
          @trial.holds(berth.f.length, 3L),
        ]),
      )
      ignore(
        t.app().dispatch(allow, by~, [allow.f.coast.to(c), allow.f.most.to(5L)]),
      )
    },
  )
  on("bells", bells(b => b[bell.f.tower.then(tower.f.open)]), async fn(t, by) {
    let p = t.seed(parish, [@trial.holds(parish.f.open, true)])
    let w = t.seed(tower, [
      @trial.holds(tower.f.parish, p),
      @trial.holds(tower.f.open, true),
    ])
    let r = t.seed(ringer, [@trial.holds(ringer.f.awake, true)])
    let b = t.seed(bell, [
      @trial.holds(bell.f.tower, w),
      @trial.holds(bell.f.ringer, r),
      @trial.holds(bell.f.open, true),
      @trial.holds(bell.f.hour, start),
      @trial.holds(bell.f.rung, 0L),
    ])
    let app = t.app()
    let given = [bell_opens.f.row.to(b), bell_opens.f.open.to(false)]
    ignore(app.dispatch(bell_opens, by~, given))
    let given = [tower_opens.f.row.to(w), tower_opens.f.open.to(false)]
    ignore(app.dispatch(tower_opens, by~, given))
  })
  let kinds = [
    "come into a state", "behind a door", "told again", "worked out", "worked out, if given",
    "gone by", "a set, when a layer is done", "a set, when all is done", "one more of a set",
    "a total", "a check", "a check of a row below", "one of several", "a key", "a timer",
    "a timer of a row below",
  ]
  assert_eq(kinds.filter(kind => !seen.contains(kind)), [])
  // One that is new is to be written down here as well.
  assert_eq(seen.keys().filter(kind => !kinds.contains(kind)).collect(), [])
}
