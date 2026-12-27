// Whoever is erased while something is written of others in the same dispatch: what is his goes, and theirs
// stays. Of whom a row is, it is told by the row itself, or by a reference of it.

///|
struct Home {
  street : @m.Field[Home, @m.Personal[String], @m.Fixed]
  floor : @m.Field[Home, Int64, @m.Fixed]
}

///|
let home : @m.Group[Home] = @m.group("Home", c => {
  street: c.col("street", @m.personal(@m.text(least=1, most=50))),
  floor: c.col("floor", @m.int),
})

///|
struct Lodger {
  name : @m.Field[Lodger, @m.Personal[String?], @m.Mutable]
  home : @m.Placed[Lodger, Home, @m.Mutable]
  presence : @m.Field[Lodger, Presence, @m.Staged]
}

///|
let lodger_pen : @m.Pen[Lodger] = @m.pen(@m.name("Lodger"), c => {
  name: c.held_by_itself(c.mutable("name", words)),
  home: c.mutable_group("home", home).held_by_itself(),
  presence: c.erases(c.state("presence", all=[Here, Left], born=[Here]), on=[
    Left,
  ]),
})

///|
let lodger : @m.Entity[Lodger] = lodger_pen.entity()

///|
/// Another kind of person, who is told by the row itself as well.
struct Cook {
  name : @m.Field[Cook, @m.Personal[String?], @m.Mutable]
  presence : @m.Field[Cook, Presence, @m.Staged]
}

///|
let cook_pen : @m.Pen[Cook] = @m.pen(@m.name("Cook"), c => {
  name: c.held_by_itself(c.mutable("name", words)),
  presence: c.erases(c.state("presence", all=[Here, Left], born=[Here]), on=[
    Left,
  ]),
})

///|
let cook : @m.Entity[Cook] = cook_pen.entity()

///|
/// What is of a lodger and stands in another row.
struct Errand {
  of : @m.Field[Errand, @m.Id[Lodger], @m.Link]
  text : @m.Field[Errand, @m.Personal[String?], @m.Mutable]
}

///|
let errand_pen : @m.Pen[Errand] = @m.pen(@m.name("Errand"), c => {
  let of = c.refers("of_id", lodger.name)
  { of, text: c.held_by(c.mutable("text", words), of), }
})

///|
let errand : @m.Entity[Errand] = errand_pen.entity()

///|
struct BothLeave {
  one : @m.Field[BothLeave, @m.Id[Lodger], @m.Told]
  other : @m.Field[BothLeave, @m.Id[Lodger], @m.Told]
}

///|
let both_leave : @m.Interaction[BothLeave, Unit, @m.System] = @m.interaction(
  "BothLeave",
  who=@m.system,
  outcome=@m.done(),
  i => {
    one: i.arg_id("one", lodger.name, @m.anyones()),
    other: i.arg_id("other", lodger.name, @m.anyones()),
  },
)

///|
fn both_leave_rules(
  i : BothLeave,
  _ : @m.Me[BothLeave, @m.System],
) -> Array[@m.Step[BothLeave]] {
  let leaves = (who, place) => {
    @m.at(lodger, e => @m.by_id(e[who], missing=@m.refuse(has_left)), (g, _) => {
      lodger_pen.in_turn(
        place~,
        @m.always(
          lodger_pen.apply(
            g.moves(lodger.f.presence, from=[Here], to=Left, or_refuse=has_left),
          ),
        ),
      )
    })
  }
  [leaves(i.one, 0), leaves(i.other, 1)]
}

///|
/// A lodger and a cook leave, and another lodger has another name from now on. Both lodgers have asked for
/// something, and somebody new moves in.
struct MovesOut {
  one : @m.Field[MovesOut, @m.Id[Lodger], @m.Told]
  cook : @m.Field[MovesOut, @m.Id[Cook], @m.Told]
  other : @m.Field[MovesOut, @m.Id[Lodger], @m.Told]
  name : @m.Field[MovesOut, @m.Personal[String?], @m.Told]
  fresh : @m.Field[MovesOut, @m.Personal[String?], @m.Told]
}

///|
let moves_out : @m.Interaction[MovesOut, Unit, @m.System] = @m.interaction(
  "MovesOut",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let other = i.arg_id("other", lodger.name, @m.anyones())
    {
      one: i.arg_id("one", lodger.name, @m.anyones()),
      cook: i.arg_id("cook", cook.name, @m.anyones()),
      other,
      name: i.held_by(i.arg("name", words), other),
      fresh: i.arg("fresh", words),
    }
  },
)

///|
fn moves_out_rules(
  i : MovesOut,
  _ : @m.Me[MovesOut, @m.System],
) -> Array[@m.Step[MovesOut]] {
  [
    @m.at(lodger, e => @m.by_id(e[i.one], missing=@m.refuse(has_left)), (g, _) => {
      lodger_pen.in_turn(
        place=0,
        @m.always(
          lodger_pen.apply(
            g.moves(lodger.f.presence, from=[Here], to=Left, or_refuse=has_left),
            more=[
              errand_pen.born(_ => {
                [errand.f.of.from(g.id()), errand.f.text.from(g[lodger.f.name])]
              }),
            ],
          ),
        ),
      )
    }),
    @m.at(cook, e => @m.by_id(e[i.cook], missing=@m.refuse(has_left)), (g, _) => {
      @m.always(
        cook_pen.apply(
          g.moves(cook.f.presence, from=[Here], to=Left, or_refuse=has_left),
        ),
      )
    }),
    @m.at(lodger, e => @m.by_id(e[i.other], missing=@m.refuse(has_left)), (g, e) => {
      lodger_pen.in_turn(
        place=1,
        @m.always(
          lodger_pen.apply(g.set(lodger.f.name, e[i.name]), more=[
            errand_pen.born(_ => {
              [errand.f.of.from(g.id()), errand.f.text.from(e[i.name])]
            }),
            cook_pen.born(_ => {
              [cook.f.name.from(e[i.fresh]), cook.f.presence.born(Here)]
            }),
          ]),
        ),
      )
    }),
  ]
}

///|
let boarding_house : @m.Module = @m.module_(
  "boarding_house",
  [
    lodger.part(),
    cook.part(),
    errand.part(),
    both_leave.part(),
    moves_out.part(),
  ],
  wires=w => {
    w.when_asked(moves_out, moves_out_rules)
    w.when_asked(both_leave, both_leave_rules)
  },
)

///|
async fn moved_in(t : @trial.Trial, name : String) -> @m.Id[Lodger] {
  t.seed(lodger, [
    @trial.holds(lodger.f.name, his(Some(name))),
    @trial.holds(
      lodger.f.home.col(home.f.street),
      @m.Personal::of("\{name} ROAD"),
    ),
    @trial.holds(lodger.f.home.col(home.f.floor), 3L),
    @trial.holds(lodger.f.presence, Here),
  ])
}

///|
/// Where any of it is found in what is kept.
async fn found(t : @trial.Trial, text : String) -> Array[String] {
  let out = []
  for
    one in [
      (@names.table("Lodger"), "name"),
      (@names.table("Lodger"), "home_street"),
      (@names.table("Cook"), "name"),
      (@names.table("Errand"), "text"),
      (@names.kernel_table(Personal), "value"),
      (@names.kernel_table(Event), "payload"),
      (@names.kernel_table(Change), "was"),
      (@names.kernel_table(Change), "now"),
    ] {
    let (table, column) = one
    let rows = t.under().env.driver.query(
      "SELECT 1 FROM \{table} WHERE CAST(\"\{column}\" AS TEXT) LIKE '%\{text}%'",
      [],
    )
    if !rows.is_empty() {
      out.push(column)
    }
  }
  out
}

///|
async test "two of a kind are erased at once, and nothing of either is left" {
  on_new("erased_two", [boarding_house], async fn(t) {
    let (ann, bob, cid) = (
      moved_in(t, "ANN"),
      moved_in(t, "BOB"),
      moved_in(t, "CID"),
    )
    let by = t.door().system("the desk")
    ignore(
      t
      .app()
      .dispatch(both_leave, by~, [
        both_leave.f.one.to(ann),
        both_leave.f.other.to(bob),
      ]),
    )
    assert_eq(found(t, "ANN"), [])
    assert_eq(found(t, "BOB"), [])
    // The end of it is a column of its own.
    assert_eq(found(t, "NN"), [])
    assert_eq(found(t, "CID"), ["name", "home_street"])
    ignore(cid)
  })
}

///|
async test "one is erased while others of his kind and of another are written: his goes, and theirs stays" {
  on_new("erased_one", [boarding_house], async fn(t) {
    let (ann, bob) = (moved_in(t, "ANN"), moved_in(t, "BOB"))
    let eve = t.seed(cook, [
      @trial.holds(cook.f.name, his(Some("EVE"))),
      @trial.holds(cook.f.presence, Here),
    ])
    let by = t.door().system("the desk")
    ignore(
      t
      .app()
      .dispatch(moves_out, by~, [
        moves_out.f.one.to(ann),
        moves_out.f.cook.to(eve),
        moves_out.f.other.to(bob),
        moves_out.f.name.to(his(Some("BERT"))),
        moves_out.f.fresh.to(his(Some("DORA"))),
      ]),
    )
    for gone in ["ANN", "EVE"] {
      assert_eq((gone, found(t, gone)), (gone, []))
    }
    assert_eq(found(t, "BERT"), ["name", "text", "value"])
    assert_eq(found(t, "BOB ROAD"), ["home_street"])
    assert_eq(found(t, "DORA"), ["name"])
  })
}
