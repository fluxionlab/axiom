// Who is in a set hangs on other rows: a spot is seen by its lamp or by its fire, and one of the two is always on.

///|
let not_found : @m.Refusal = @m.refusal("not_found")

///|
let off : @m.Refusal = @m.refusal("off")

///|
struct Lamp {
  on : @m.Field[Lamp, Bool, @m.Mutable]
}

///|
let lamp_pen : @m.Pen[Lamp] = @m.pen(@m.name("Lamp"), c => {
  on: c.mutable("on", @m.bool),
})

///|
let lamp : @m.Entity[Lamp] = lamp_pen.entity()

///|
let lit : @m.Who[Lamp] = @m.callers("lit", of=lamp, live=me => {
  [(me[lamp.f.on], off)]
})

///|
struct Fire {
  on : @m.Field[Fire, Bool, @m.Mutable]
}

///|
let fire_pen : @m.Pen[Fire] = @m.pen(@m.name("Fire"), c => {
  on: c.mutable("on", @m.bool),
})

///|
let fire : @m.Entity[Fire] = fire_pen.entity()

///|
let burns : @m.Who[Fire] = @m.callers("burns", of=fire, live=me => {
  [(me[fire.f.on], off)]
})

///|
struct Hall {
  nr : @m.Field[Hall, Int64, @m.Mutable]
}

///|
let hall_pen : @m.Pen[Hall] = @m.pen(@m.name("Hall"), c => {
  nr: c.mutable("nr", @m.int),
})

///|
let hall : @m.Entity[Hall] = hall_pen.entity()

///|
struct Spot {
  hall : @m.Field[Spot, @m.Id[Hall], @m.Link]
  lamp : @m.Field[Spot, @m.Id[Lamp], @m.Link]
  fire : @m.Field[Spot, @m.Id[Fire], @m.Link]
  shut : @m.Field[Spot, Bool, @m.Mutable]
  seen : @m.Field[Spot, Int64, @m.Mutable]
  by_lamp : @m.Field[Spot, Bool, @m.Derived]
  by_fire : @m.Field[Spot, Bool, @m.Derived]
}

///|
let spot_pen : @m.Pen[Spot] = @m.pen(@m.name("Spot"), c => {
  hall: c.refers("hall_id", hall.name),
  lamp: c.refers("lamp_id", lamp.name),
  fire: c.refers("fire_id", fire.name),
  shut: c.mutable("shut", @m.bool),
  seen: c.mutable("seen", @m.int),
  by_lamp: c.derived("by_lamp", @m.bool),
  by_fire: c.derived("by_fire", @m.bool),
})

///|
let spot : @m.Entity[Spot] = spot_pen.entity()

///|
struct Said {
  hall : @m.Field[Said, @m.Id[Hall], @m.Link]
  n : @m.Field[Said, Int64, @m.Fixed]
}

///|
let said_pen : @m.Pen[Said] = @m.pen(@m.name("Said"), c => {
  hall: c.refers("hall_id", hall.name),
  n: c.col("n", @m.int),
})

///|
let said : @m.Entity[Said] = said_pen.entity()

///|
struct Lays {
  many : @m.Field[Lays, Int64, @m.Told]
  halls : @m.Appends[Lays, Hall]
  lamps : @m.Appends[Lays, Lamp]
  fires : @m.Appends[Lays, Fire]
  spots : @m.Appends[Lays, Spot]
}

///|
/// A hall with so many spots, each with a lamp and a fire of its own, and nothing on.
let lays : @m.Interaction[Lays, Unit, @m.System] = @m.interaction(
  "Lays",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    halls: i.appends(hall),
    lamps: i.appends(lamp),
    fires: i.appends(fire),
    spots: i.appends(spot),
  },
  decide=(ctx, args, i) => {
    let h = hall_pen.numbered(ctx, i.halls, [hall.f.nr.to(0L)])
    let out = [h.row()]
    for _ in 0L..<args[i.many] {
      let l = lamp_pen.numbered(ctx, i.lamps, [lamp.f.on.to(false)])
      let f = fire_pen.numbered(ctx, i.fires, [fire.f.on.to(false)])
      out.append([
        l.row(),
        f.row(),
        spot_pen.row(i.spots, [
          spot.f.hall.to(h.id()),
          spot.f.lamp.to(l.id()),
          spot.f.fire.to(f.id()),
          spot.f.shut.to(false),
          spot.f.seen.to(0L),
        ]),
      ])
    }
    out
  },
)

///|
struct Turns {
  lamp : @m.Field[Turns, @m.Id[Lamp], @m.Told]
  fire : @m.Field[Turns, @m.Id[Fire], @m.Told]
  hall : @m.Field[Turns, @m.Id[Hall], @m.Told]
  lit : @m.Field[Turns, Bool, @m.Told]
}

///|
/// The one goes on and the other off.
fn turns_named(name : String) -> @m.Interaction[Turns, Unit, @m.System] {
  @m.interaction(name, who=@m.system, outcome=@m.done(), i => {
    lamp: i.arg_id("lamp_id", lamp.name, @m.anyones()),
    fire: i.arg_id("fire_id", fire.name, @m.anyones().on_its_own(why="any")),
    hall: i.arg_id("hall_id", hall.name, @m.anyones().on_its_own(why="any")),
    lit: i.arg("lit", @m.bool),
  })
}

///|
let turns : @m.Interaction[Turns, Unit, @m.System] = turns_named("Turns")

///|
/// The same, and the hall is told of it.
let turns_and_tells : @m.Interaction[Turns, Unit, @m.System] = turns_named(
  "TurnsAndTells",
)

///|
struct Looks {
  hall : @m.Field[Looks, @m.Id[Hall], @m.Told]
  halls : @m.Protects[Looks, Hall]
  spots : @m.ProtectsSet[Looks, Spot, Hall]
  says : @m.Appends[Looks, Said]
}

///|
/// How many spots of the hall are seen, and the number of the hall.
let looks : @m.Interaction[Looks, Unit, @m.System] = @m.interaction(
  "Looks",
  who=@m.system,
  outcome=@m.done(),
  i => {
    hall: i.arg_id("hall_id", hall.name, @m.anyones()),
    halls: i.protects(hall, h => [h.nr.col()]),
    spots: i.protects_set(
      spot,
      within=s => s.hall,
      where_=(s, _) => {
        s[spot.f.shut].negate() &
        (lit.is_live(s[spot.f.lamp]) | burns.is_live(s[spot.f.fire]))
      },
      s => [s.hall.col()],
    ),
    says: i.appends(said),
  },
  decide=(ctx, args, i) => {
    guard ctx.one(i.halls, args[i.hall]) is Some(h) else { return [] }
    let seen = ctx.all(i.spots, args[i.hall]).length().to_int64()
    [
      said_pen.row(i.says, [
        said.f.hall.to(args[i.hall]),
        said.f.n.to(seen * 10L + h[hall.f.nr]),
      ]),
    ]
  },
)

///|
struct Marks {
  hall : @m.Field[Marks, @m.Id[Hall], @m.Told]
}

///|
/// The same by rules: every spot that is seen is marked, and the number of the hall is written down.
let marks : @m.Interaction[Marks, Unit, @m.System] = @m.interaction(
  "Marks",
  who=@m.system,
  outcome=@m.done(),
  i => { hall: i.arg_id("hall_id", hall.name, @m.anyones()), },
)

///|
fn looked_up(w : @m.Wiring) -> Unit {
  w.compute(spot.f.by_lamp, @m.lookup(spot.f.lamp.then(lamp.f.on)))
  w.compute(spot.f.by_fire, @m.lookup(spot.f.fire.then(fire.f.on)))
}

///|
fn turned(i : Turns) -> Array[@m.Step[Turns]] {
  [
    @m.at(lamp, e => @m.by_id(e[i.lamp], missing=@m.refuse(not_found)), (x, e) => {
      @m.always(lamp_pen.apply(x.set(lamp.f.on, e[i.lit])))
    }),
    @m.at(fire, e => @m.by_id(e[i.fire], missing=@m.refuse(not_found)), (x, e) => {
      @m.always(fire_pen.apply(x.set(fire.f.on, e[i.lit].negate())))
    }),
  ]
}

///|
let halls : @m.Module = @m.module_(
  "halls",
  [
    lamp.part(),
    fire.part(),
    hall.part(),
    spot.part(),
    said.part(),
    lays.part(),
    turns.part(),
    turns_and_tells.part(),
    looks.part(),
    marks.part(),
    shuts.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    looked_up(w)
    w.when_asked(turns, (i, _) => turned(i))
    w.when_asked(turns_and_tells, (i, _) => {
      [
        ..turned(i),
        @m.at(hall, e => @m.by_id(e[i.hall], missing=@m.refuse(not_found)), (
          x,
          _,
        ) => @m.always(hall_pen.apply(x.set(hall.f.nr, @m.lit(1L))))),
      ]
    })
    w.when_asked(shuts, (i, _) => {
      [
        @m.at(spot, e => @m.by_id(e[i.spot], missing=@m.refuse(not_found)), (
          x,
          _,
        ) => @m.always(spot_pen.apply(x.set(spot.f.shut, @m.lit(true))))),
      ]
    })
    w.when_asked(marks, (i, _) => {
      [
        @m.each(
          spot,
          within=spot.f.hall,
          of=e => e[i.hall],
          missing=not_found,
          where_=(s, _) => {
            s[spot.f.shut].negate() &
            (lit.is_live(s[spot.f.lamp]) | burns.is_live(s[spot.f.fire]))
          },
          (x, _) => {
            @m.always(
              spot_pen.apply(x.set(spot.f.seen, x[spot.f.seen] + @m.lit(1L))),
            )
          },
        ),
        @m.at(hall, e => @m.by_id(e[i.hall], missing=@m.refuse(not_found)), (
          x,
          _,
        ) => {
          @m.always(
            said_pen.births(_ => {
              [said.f.hall.from(x.id()), said.f.n.from(x[hall.f.nr])]
            }),
          )
        }),
      ]
    })
  },
)

///|
async fn Yard::hall(self : Yard, many : Int32) -> Ids {
  ids_of(self.does(lays, [lays.f.many.to(many.to_int64())]))
}

///|
async fn Yard::turn(
  self : Yard,
  by : @m.Interaction[Turns, Unit, @m.System],
  ids : Ids,
  lit : Bool,
  n~ : Int32 = 0,
) -> Unit {
  ignore(
    self.does(by, [
      by.f.lamp.to(id(ids, "Lamp", n~)),
      by.f.fire.to(id(ids, "Fire", n~)),
      by.f.hall.to(id(ids, "Hall")),
      by.f.lit.to(lit),
    ]),
  )
}

///|
fn seen_by_others(name : String, looks : async (Yard, Ids) -> Unit) -> Scene {
  {
    name,
    lays: yard => yard.hall(1),
    looks,
    first: (yard, ids) => yard.turn(turns_and_tells, ids, false),
    second: (yard, ids) => yard.turn(turns, ids, true),
    sees: ids => {
      let of = "\"hall_id\" = '\{ids["Hall"][0]}'"
      "SELECT 'said ' || coalesce((SELECT sum(\"n\") FROM \"Said\" WHERE \{of}), -1) || ', marked ' || (SELECT sum(\"seen\") FROM \"Spot\" WHERE \{of})"
    },
  }
}

///|
/// The two are read one after the other. Whoever turns the one on and the other off in between has to wait, or
/// neither would be seen, and there never was a moment at which neither was on.
async test "a row that is left out of a set for what stands in others is left out in the end as well" {
  let scenes = [
    seen_by_others("what a decision asks for", (yard, ids) => yard.looks_at(ids)),
    seen_by_others("what a rule goes through", (yard, ids) => yard.marks_in(ids)),
  ]
  go_through("between", halls, scenes)
}

///|
async fn on_two(
  name : String,
  module_ : @m.Module,
  f : async (Yard, Yard) -> Unit,
) -> Unit {
  @bench.on_postgres(name, async fn(url) {
    let open = async fn() {
      Yard::open(@driver.PostgresDriver::open(url, max_connections=4), module_)
    }
    let yard = open()
    let other = open()
    f(yard, other)
    yard.told.under.close()
    other.told.under.close()
  })
}

///|
struct Shuts {
  spot : @m.Field[Shuts, @m.Id[Spot], @m.Told]
}

///|
let shuts : @m.Interaction[Shuts, Unit, @m.System] = @m.interaction(
  "Shuts",
  who=@m.system,
  outcome=@m.done(),
  i => { spot: i.arg_id("spot_id", spot.name, @m.anyones()), },
)

///|
async fn Yard::looks_at(self : Yard, ids : Ids) -> Unit {
  ignore(self.does(looks, [looks.f.hall.to(id(ids, "Hall"))]))
}

///|
async fn Yard::marks_in(self : Yard, ids : Ids) -> Unit {
  ignore(self.does(marks, [marks.f.hall.to(id(ids, "Hall"))]))
}

///|
/// Everybody who comes at once takes what the others are left out by as well, and all take it in one order.
async test "whoever looks and whoever turns the lamps never wait for each other" {
  on_two("at once", halls, async fn(yard, other) {
    let many = 4
    let ids = yard.hall(many)
    for n in 0..<many {
      yard.turn(turns, ids, n % 2 == 0, n~)
    }
    @async.with_task_group(fn(group) {
      for of in [yard, other] {
        group.spawn_bg(async fn() {
          for _ in 0..<6 {
            of.looks_at(ids)
          }
        })
        group.spawn_bg(async fn() {
          for _ in 0..<6 {
            of.marks_in(ids)
          }
        })
        group.spawn_bg(async fn() {
          for k in 0..<12 {
            of.turn(turns, ids, k % 3 == 0, n=many - 1 - k % many)
          }
        })
      }
    })
    if yard.told.gave_up is [_, ..] || other.told.gave_up is [_, ..] {
      fail(
        "they have waited for each other: \{[..yard.told.gave_up, ..other.told.gave_up].join(", ")}",
      )
    }
    // At any moment each is lit by the one or by the other.
    let seen = yard.told.under
      .query(
        "SELECT count(*) || ' looks, ' || min(\"n\") || ' to ' || max(\"n\") FROM \"Said\" WHERE \"n\" > 0",
        [],
      )
      .map(row => {
        match row.get_at(0) {
          Some(Text(text)) => text
          _ => ""
        }
      })
    guard seen == ["12 looks, 40 to 40"] else { fail(seen.join(", ")) }
    let marked = yard.told.under.query(
      "SELECT 1 FROM \"Spot\" WHERE \"seen\" <> 12",
      [],
    )
    guard marked is [] else { fail("some were passed over") }
  })
}

///|
/// The lamp and the fire of a spot that is shut do not matter: it is left out whatever they say.
async test "what is left out for what stands in itself keeps nobody waiting" {
  on_two("shut", halls, async fn(yard, other) {
    for what in ["looks", "marks"] {
      let ids = yard.hall(2)
      ignore(yard.does(shuts, [shuts.f.spot.to(id(ids, "Spot"))]))
      let does = if what == "looks" { Yard::looks_at } else { Yard::marks_in }
      let told : Array[String] = []
      for n in 0..<2 {
        @async.with_task_group(async fn(group) {
          yard.told.before = Some(async fn(_, sql) {
            guard sql == "COMMIT" && told.length() == n else { return }
            let done = Ref(false)
            group.spawn_bg(async fn() {
              other.turn(turns, ids, true, n~)
              done.val = true
            })
            while !done.val && !other.somebody_waits() {
              @async.sleep(3)
            }
            told.push(if done.val { "done" } else { "waits" })
          })
          does(yard, ids)
          yard.told.before = None
        })
      }
      guard told == ["done", "waits"] else {
        fail("\{what}: \{told.join(", ")}")
      }
    }
  })
}

///|
/// So many times six spots: one that is lit, one that is not, and one that is lit and shut, once by the lamp and once
/// by the fire. What a fire says is only asked where the lamp is out, so each time has to have both.
async fn Yard::sent_with(
  self : Yard,
  many : Int32,
  does : async (Yard, Ids) -> Unit,
) -> Int32 {
  let ids = self.hall(6 * many)
  for n in 0..<(2 * many) {
    self.turn(turns, ids, n % 2 == 0, n=3 * n)
    self.turn(turns, ids, n % 2 == 0, n=3 * n + 2)
    ignore(self.does(shuts, [shuts.f.spot.to(id(ids, "Spot", n=3 * n + 2))]))
  }
  self.told.sent.clear()
  does(self, ids)
  self.told.sent.length()
}

///|
/// In a test it is an error of the kernel where something is gone by that was not told to be held beforehand.
async test "what they are left out by is held from the start, in as many statements for twelve times as for one" {
  let count = async fn(under : &@driver.DatabaseDriver) {
    let yard = Yard::open(under, halls, in_test=true)
    for does in [Yard::looks_at, Yard::marks_in] {
      let one = yard.sent_with(1, does)
      for many in [4, 12] {
        let sent = yard.sent_with(many, does)
        guard sent == one else {
          fail("\{sent} statements for \{many} times, \{one} for one")
        }
      }
    }
    under.close()
  }
  count(@driver.SqliteDriver::open_memory())
  @bench.on_postgres("as many", async fn(url) {
    count(@driver.PostgresDriver::open(url, max_connections=2))
  })
}
