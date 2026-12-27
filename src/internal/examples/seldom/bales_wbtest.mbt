// Bales in a hold: columns that come and are read together, what a payload leaves as it is, and rows that are not to be one's own.

///|
priv struct Berth {
  quay : @m.Field[Berth, Int64, @m.Fixed]
  nth : @m.Field[Berth, Int64, @m.Fixed]
  chalk : @m.Field[Berth, Int64?, @m.Fixed]
}

///|
let berth : @m.Group[Berth] = @m.group("Berth", c => {
  quay: c.col("quay", @m.int),
  nth: c.col("nth", @m.int),
  chalk: c.col("chalk", @m.opt(@m.int)),
})

///|
priv struct Barge {
  title : @m.Field[Barge, String, @m.Fixed]
}

///|
let barge : @m.Entity[Barge] = @m.pen(@m.name("Barge"), c => {
  title: c.col("title", words),
}).entity()

///|
priv struct Bale {
  by : @m.Field[Bale, @m.Id[Sailor]?, @m.Stamped]
  berth : @m.Placed[Bale, Berth, @m.Fixed]
  on : @m.OneOf[Bale]
  ship : @m.Field[Bale, @m.Id[Barge]?, @m.Picked]
  sailor : @m.Field[Bale, @m.Id[Sailor]?, @m.Picked]
  label : @m.Field[Bale, String, @m.Mutable]
  weight : @m.Field[Bale, @m.Decimal, @m.Mutable]
  knot : @m.Field[Bale, Knot, @m.Staged]
}

///|
let one_is_there : @m.Refusal = @m.refusal("one_is_there")

///|
let bale_gone : @m.Refusal = @m.refusal("bale_gone")

///|
let words : @m.Type[String] = @m.not_personal(@m.text(least=1, most=20))

///|
let bale_pen : @m.Pen[Bale] = @m.pen(
  @m.name("Bale"),
  c => {
    let on = c.points_to_one()
    {
      by: c.may_caller("by_id", sailor.name),
      berth: c.group("berth", berth),
      on,
      ship: on.refers("ship_id", barge.name),
      sailor: on.refers("sailor_id", sailor.name),
      label: c.mutable("label", words),
      weight: c.mutable("weight", @m.decimal(9, 2)),
      knot: c.state("knot", all=[Tight, Undone], born=[Tight, Undone]),
    }
  },
  // One on each ship and one with each sailor, as long as it is tight.
  keys=b => {
    b.on.keys(per=[], while_=b.knot.in_([Tight]), or_refuse=one_is_there)
  },
)

///|
let bale : @m.Entity[Bale] = bale_pen.entity()

///|
priv struct Packs {
  berth : @m.Placed[Packs, Berth, @m.Told]
  ship : @m.Field[Packs, @m.Id[Barge], @m.Told]
  undone : @m.Field[Packs, Bool, @m.Told]
  bales : @m.Appends[Packs, Bale]
}

///|
fn[U] packs(name : String, who : @m.Who[U]) -> @m.Interaction[Packs, Unit, U] {
  @m.interaction(
    name,
    who~,
    outcome=@m.done(ignoring=[bale.f.knot.ignored()]),
    i => {
      berth: i.group("berth", berth),
      ship: i.arg_id("ship_id", barge.name, @m.anyones()),
      undone: i.arg("undone", @m.bool),
      bales: i.appends(bale),
    },
    decide=(_, a, i) => {
      let b = bale.f
      let ten = @m.units(1000L, scale=2)
      [
        bale_pen.row(
          i.bales,
          [
            // The chalk is not taken over: it is another one here.
            ..b.berth.from(a.whole(i.berth), except=[
              @m.left_out(berth.f.chalk, why="it is written anew"),
            ]),
            b.berth.col(berth.f.chalk).to(Some(0L)),
            ..b.on.to(b.ship, a[i.ship]),
            b.label.to("new"),
            b.weight.to(ten.minus(ten.over(3L, round=HalfEven))),
            b.knot.born(if a[i.undone] { Undone } else { Tight }),
          ],
        ),
      ]
    },
  )
}

///|
let packs_himself : @m.Interaction[Packs, Unit, Sailor] = packs(
  "PacksHimself", afloat,
)

///|
let packed : @m.Interaction[Packs, Unit, Sailor] = packs("Packed", afloat)

///|
priv struct Mends {
  bale : @m.Field[Mends, @m.Id[Bale], @m.Told]
  label : @m.Field[Mends, @m.Edit[String], @m.Told]
}

///|
/// Not one he has packed himself.
let mends : @m.Interaction[Mends, Unit, Sailor] = @m.interaction(
  "Mends",
  who=afloat,
  outcome=@m.done(),
  i => {
    bale: i.arg_id(
      "bale_id",
      bale.name,
      @m.anyones().never_mine((b, me) => {
        b[bale.f.by].known(by => by.equals(me.id()), if_none=false)
      }),
    ),
    label: i.arg("label", @m.edit(words)),
  },
)

///|
priv struct Moves_on {
  bales : @m.Field[Moves_on, Array[@m.Id[Bale]], @m.Told]
  to : @m.Field[Moves_on, @m.Id[Sailor], @m.Told]
  old : @m.Protects[Moves_on, Bale]
  made : @m.Appends[Moves_on, Bale]
  gone : @m.Refuses[Moves_on]
}

///|
/// For each that is named another one in the same place, all of it with the chalk, and with him.
fn moves_on(
  name : String,
  may_repeat : Bool,
) -> @m.Interaction[Moves_on, Unit, @m.System] {
  @m.interaction(
    name,
    who=@m.system,
    outcome=@m.done(ignoring=[bale.f.knot.ignored()]),
    i => {
      bales: i.arg_ids(
        "bale_ids",
        bale.name,
        @m.anyones().on_its_own(why="whoever has them, all go"),
        may_repeat~,
      ),
      to: i.arg_id("to_id", sailor.name, @m.anyones()),
      old: i.protects(bale, b => b.berth.cols()),
      made: i.appends(bale),
      gone: i.refuses(bale_gone),
    },
    decide=async fn(ctx, a, i) {
      let b = bale.f
      let out = []
      for id in a[i.bales] {
        guard ctx.one(i.old, id) is Some(old) else { raise ctx.refuse(i.gone) }
        out.push(
          bale_pen.row(
            i.made,
            [
              ..b.berth.from(old.whole(b.berth)),
              ..b.on.to(b.sailor, a[i.to]),
              b.label.to("moved"),
              b.weight.to(@m.units(0L, scale=2)),
              b.knot.born(Undone),
            ],
          ),
        )
      }
      out
    },
  )
}

///|
let moves_each : @m.Interaction[Moves_on, Unit, @m.System] = moves_on(
  "MovesEach", false,
)

///|
let moves_as_often : @m.Interaction[Moves_on, Unit, @m.System] = moves_on(
  "MovesAsOften", true,
)

///|
/// The code of what refuses it.
async fn refused_as(f : async () -> Unit) -> String {
  try {
    f()
    "done"
  } catch {
    @m.Refused(code~, ..) => code
    @app.Broken(why) => fail(why)
    error => raise error
  }
}

///|
async fn a_hold(store : @app.Store) -> Unit {
  let modules = [
    @m.module_(
      "hold",
      [
        sailor.part(),
        barge.part(),
        bale.part(),
        packs_himself.part(),
        packed.part(),
        mends.part(),
        moves_each.part(),
        moves_as_often.part(),
      ],
      wires=w => {
        w.when_asked(mends, (i, _) => {
          [
            @m.at(bale, e => @m.by_id(e[i.bale]), (b, e) => {
              @m.always(
                bale_pen.apply(
                  b.set(bale.f.label, e[i.label].or_keep(b[bale.f.label])),
                ),
              )
            }),
          ]
        })
      },
    ),
  ]
  @debug.assert_eq(@app.check_all(modules), [])
  let t = @trial.Trial::open(modules, store~, starts_at=@m.at_ms(0L))
  let app = t.app()
  let ann = t.seed(sailor, [@trial.holds(sailor.f.nick, "ann")])
  let bob = t.seed(sailor, [@trial.holds(sailor.f.nick, "bob")])
  let brig = t.seed(barge, [@trial.holds(barge.f.title, "brig")])
  let let_in = who => {
    t.door().signed_in(afloat, who, until=@m.at_ms(0L).plus(@m.days(1)))
  }
  let system = t.door().system("the crane")
  let pack = (undone : Bool) => {
    [
      packed.f.berth.col(berth.f.quay).to(4L),
      packed.f.berth.col(berth.f.nth).to(2L),
      packed.f.berth.col(berth.f.chalk).to(Some(77L)),
      packed.f.ship.to(brig),
      packed.f.undone.to(undone),
    ]
  }
  let by_ann = app
    .dispatch(packs_himself, by=let_in(ann), pack(false))
    .born(bale)[0]
  // Another tight one on this ship is one too many, and one that is undone is not.
  assert_eq(
    refused_as(() => ignore(app.dispatch(packed, by=let_in(bob), pack(false)))),
    "one_is_there",
  )
  let by_bob = app.dispatch(packed, by=let_in(bob), pack(true)).born(bale)[0]
  let told = async fn(id : @m.Id[Bale]) -> String {
    let r = t.row(bale, id).unwrap()
    let b = bale.f
    let by = match r[b.by] {
      Some(id) => if id == ann { "ann" } else { "bob" }
      None => "nobody"
    }
    "\{r[b.label]}, \{r[b.weight].units()}, by \{by}, at \{r[b.berth.col(berth.f.quay)]}/\{r[b.berth.col(berth.f.nth)]}, chalk \{r[b.berth.col(berth.f.chalk)].unwrap_or(-1L)}"
  }
  @debug.assert_eq(told(by_ann), "new, 667, by ann, at 4/2, chalk 0")
  @debug.assert_eq(told(by_bob), "new, 667, by bob, at 4/2, chalk 0")
  // His own he does not mend. What is not said of the label leaves it as it is.
  let mend = async fn(who, id, label : @m.Edit[String]) {
    refused_as(() => {
      ignore(
        app.dispatch(mends, by=let_in(who), [
          mends.f.bale.to(id),
          mends.f.label.to(label),
        ]),
      )
    })
  }
  let mended = [
    mend(ann, by_ann, To("mine")),
    mend(bob, by_ann, To("torn")),
    mend(bob, by_ann, Keep),
    mend(ann, by_bob, Keep),
    told(by_ann),
    told(by_bob),
  ]
  @debug.assert_eq(mended, [
    "not_found", "done", "done", "done", "torn, 667, by ann, at 4/2, chalk 0", "new, 667, by bob, at 4/2, chalk 0",
  ])
  // One that is named twice is refused, but where it may be.
  let go_on = async fn(what : @m.Interaction[Moves_on, Unit, @m.System]) {
    refused_as(() => {
      ignore(
        app.dispatch(what, by=system, [
          what.f.bales.to([by_ann, by_bob, by_ann]),
          what.f.to.to(bob),
        ]),
      )
    })
  }
  @debug.assert_eq(
    (go_on(moves_each), t.rows(bale).length()),
    ("named_twice", 2),
  )
  @debug.assert_eq((go_on(moves_as_often), t.rows(bale).length()), ("done", 5))
  let moved = []
  for r in t.rows(bale) {
    if r[bale.f.sailor] == Some(bob) {
      moved.push(told(r.id()))
    }
  }
  moved.sort()
  @debug.assert_eq(
    moved,
    Array::make(3, "moved, 0, by nobody, at 4/2, chalk 0"),
  )
  t.close()
}

///|
async test "bales are packed, mended and moved on" {
  a_hold(@app.sqlite(":memory:")) catch {
    @app.Broken(w) => fail("BROKEN " + w)
    e => raise e
  }
}

///|
async test "bales are packed, mended and moved on, on PostgreSQL" {
  @bench.on_postgres("bales", async fn(url) { a_hold(@app.postgres(url)) })
}
