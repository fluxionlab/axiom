// A decal is on a flask or on a cork, and has to be on one of them; a slip is on one of them, or lies about.
// Each is made by a decision and by a rule, and each is given one, or none.

///|
struct Flask {
  n : @m.Field[Flask, Int64, @m.Fixed]
}

///|
let flask_pen : @m.Pen[Flask] = @m.pen(@m.name("Flask"), c => {
  n: c.col("n", @m.int),
})

///|
struct Cork {
  n : @m.Field[Cork, Int64, @m.Fixed]
}

///|
let cork_pen : @m.Pen[Cork] = @m.pen(@m.name("Cork"), c => {
  n: c.col("n", @m.int),
})

///|
struct Decal {
  on : @m.OneOf[Decal]
  flask : @m.Field[Decal, @m.Id[Flask]?, @m.Picked]
  cork : @m.Field[Decal, @m.Id[Cork]?, @m.Picked]
}

///|
fn decal_columns(c : @m.Columns[Decal], on : @m.OneOf[Decal]) -> Decal {
  ignore(c)
  {
    on,
    flask: on.refers("flask_id", flask_pen.entity().name),
    cork: on.refers("cork_id", cork_pen.entity().name),
  }
}

///|
/// It has to be on something: nothing is said of `or_none`.
let decal_pen : @m.Pen[Decal] = @m.pen(@m.name("Decal"), c => {
  decal_columns(c, c.points_to_one())
})

///|
struct Slip {
  on : @m.OneOf[Slip]
  flask : @m.Field[Slip, @m.Id[Flask]?, @m.Picked]
  cork : @m.Field[Slip, @m.Id[Cork]?, @m.Picked]
}

///|
/// It may be on nothing.
let slip_pen : @m.Pen[Slip] = @m.pen(@m.name("Slip"), c => {
  let on = c.points_to_one(or_none=true)
  {
    on,
    flask: on.refers("flask_id", flask_pen.entity().name),
    cork: on.refers("cork_id", cork_pen.entity().name),
  }
})

///|
#derive(Eq)
enum StuckOn {
  DecalOnNone
  DecalOnCork
  SlipOnNone
  SlipOnCork
}

///|
impl @m.Choice for StuckOn with fn text(self) {
  match self {
    DecalOnNone => "decal on none"
    DecalOnCork => "decal on cork"
    SlipOnNone => "slip on none"
    SlipOnCork => "slip on cork"
  }
}

///|
let ways_stuck : Array[StuckOn] = [
  DecalOnNone,
  DecalOnCork,
  SlipOnNone,
  SlipOnCork,
]

///|
struct Sticks {
  which : @m.Field[Sticks, StuckOn, @m.Told]
  cork : @m.Field[Sticks, @m.Id[Cork], @m.Told]
  decals : @m.Appends[Sticks, Decal]
  slips : @m.Appends[Sticks, Slip]
}

///|
let sticks : @m.Interaction[Sticks, Unit, @m.System] = @m.interaction(
  "Sticks",
  who=@m.system,
  outcome=@m.done(),
  i => {
    which: i.arg("which", @m.one_of(ways_stuck)),
    cork: i.arg_id("cork_id", cork_pen.entity().name, @m.anyones()),
    decals: i.appends(decal_pen.entity()),
    slips: i.appends(slip_pen.entity()),
  },
  decide=(_, a, i) => {
    let (decal, slip) = (decal_pen.entity().f, slip_pen.entity().f)
    [
      match a[i.which] {
        DecalOnNone => decal_pen.row(i.decals, decal.on.none())
        DecalOnCork =>
          decal_pen.row(i.decals, decal.on.to(decal.cork, a[i.cork]))
        SlipOnNone => slip_pen.row(i.slips, slip.on.none())
        SlipOnCork => slip_pen.row(i.slips, slip.on.to(slip.cork, a[i.cork]))
      },
    ]
  },
)

///|
struct Told_to {
  which : @m.Field[Told_to, StuckOn, @m.Told]
  cork : @m.Field[Told_to, @m.Id[Cork], @m.Told]
}

///|
/// The same, and it is a rule that makes the row.
let told_to : @m.Interaction[Told_to, Unit, @m.System] = @m.interaction(
  "ToldTo",
  who=@m.system,
  outcome=@m.done(),
  i => {
    which: i.arg("which", @m.one_of(ways_stuck)),
    cork: i.arg_id("cork_id", cork_pen.entity().name, @m.anyones()),
  },
  decide=(_, _, _) => [],
)

///|
fn told_to_rules(
  i : Told_to,
  _ : @m.Me[Told_to, @m.System],
) -> Array[@m.Step[Told_to]] {
  let (decal, slip) = (decal_pen.entity().f, slip_pen.entity().f)
  let missing = @m.refuse(@m.refusal("no_such_cork"))
  [
    @m.at(cork_pen.entity(), e => @m.by_id(e[i.cork], missing~), (cork, e) => {
      @m.when(
        e[i.which].among([DecalOnNone]),
        decal_pen.births(_ => decal.on.none()),
      )
      .when(
        e[i.which].among([DecalOnCork]),
        decal_pen.births(_ => decal.on.from(decal.cork, cork.id())),
      )
      .when(
        e[i.which].among([SlipOnNone]),
        slip_pen.births(_ => slip.on.none()),
      )
      .otherwise(slip_pen.births(_ => slip.on.from(slip.cork, cork.id())))
    }),
  ]
}

///|
/// What came of each, and what the row it has made is on.
async fn all_stuck(store : @app.Store) -> Array[String] {
  let (decal, slip) = (decal_pen.entity(), slip_pen.entity())
  let t = @trial.Trial::open(
    [
      @m.module_(
        "decals",
        [
          flask_pen.entity().part(),
          cork_pen.entity().part(),
          decal.part(),
          slip.part(),
          sticks.part(),
          told_to.part(),
        ],
        wires=w => w.when_asked(told_to, told_to_rules),
      ),
    ],
    store~,
    starts_at=start,
  )
  let cork = t.seed(cork_pen.entity(), [@trial.holds(cork_pen.entity().f.n, 1L)])
  let by = t.door().system("the shelf")
  let out = []
  let mut decals = 0
  let mut slips = 0
  for by_rule in [false, true] {
    for which in ways_stuck {
      let said = try {
        if by_rule {
          ignore(
            t
            .app()
            .dispatch(told_to, by~, [
              told_to.f.which.to(which),
              told_to.f.cork.to(cork),
            ]),
          )
        } else {
          ignore(
            t
            .app()
            .dispatch(sticks, by~, [
              sticks.f.which.to(which),
              sticks.f.cork.to(cork),
            ]),
          )
        }
        "done"
      } catch {
        @app.Broken::Broken(why) => why
        error => raise error
      }
      let on_cork = t
        .rows(decal)
        .filter(r => r[decal.f.cork] is Some(_))
        .length() +
        t.rows(slip).filter(r => r[slip.f.cork] is Some(_)).length()
      let (l, s) = (t.rows(decal).length(), t.rows(slip).length())
      out.push(
        "\{if by_rule { "rule" } else { "decision" }}, \{@m.Choice::text(which)}: \{said}; new decals \{l - decals}, new slips \{s - slips}, on a cork \{on_cork}",
      )
      decals = l
      slips = s
    }
  }
  t.close()
  out
}

///|
let what_is_stuck : Array[String] = [
  "decision, decal on none: Decal: of flask_id, cork_id one has to be there, and there are 0; new decals 0, new slips 0, on a cork 0",
  "decision, decal on cork: done; new decals 1, new slips 0, on a cork 1", "decision, slip on none: done; new decals 0, new slips 1, on a cork 1",
  "decision, slip on cork: done; new decals 0, new slips 1, on a cork 2", "rule, decal on none: Decal: of flask_id, cork_id one has to be there, and there are 0; new decals 0, new slips 0, on a cork 2",
  "rule, decal on cork: done; new decals 1, new slips 0, on a cork 3", "rule, slip on none: done; new decals 0, new slips 1, on a cork 3",
  "rule, slip on cork: done; new decals 0, new slips 1, on a cork 4",
]

///|
async test "one of several references has to be there, unless it was said that it may be none" {
  @debug.assert_eq(all_stuck(@app.sqlite(":memory:")), what_is_stuck)
}

///|
async test "one of several references has to be there, or may be none, on PostgreSQL" {
  @bench.on_postgres("one_or_none", async fn(url) {
    @debug.assert_eq(all_stuck(@app.postgres(url)), what_is_stuck)
  })
}
