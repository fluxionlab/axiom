// A rule that goes by what another rule of its layer goes on to change. Both find what was there before, and
// the one that reads says that this is what it means.

///|
struct Tin {
  left : @m.Field[Tin, Int64, @m.Mutable]
  buttons : @m.Field[Tin, Int64, @m.Derived]
  was_empty : @m.Field[Tin, Bool, @m.Kept]
  had_none : @m.Field[Tin, Bool, @m.Kept]
}

///|
let tin_pen : @m.Pen[Tin] = @m.pen(@m.name("Tin"), c => {
  left: c.mutable("left", @m.int),
  buttons: c.derived("buttons", @m.int),
  was_empty: c.kept("was_empty", @m.bool, starts=false),
  had_none: c.kept("had_none", @m.bool, starts=false),
})

///|
let tin_ : @m.Entity[Tin] = tin_pen.entity()

///|
struct Button {
  tin : @m.Field[Button, @m.Id[Tin], @m.Link]
  worth : @m.Field[Button, Int64, @m.Fixed]
}

///|
let button_pen : @m.Pen[Button] = @m.pen(@m.name("Button"), c => {
  tin: c.refers("tin_id", tin_.name),
  worth: c.col("worth", @m.int),
})

///|
let button_ : @m.Entity[Button] = button_pen.entity()

///|
struct OpenTin {
  tins : @m.Appends[OpenTin, Tin]
}

///|
let open_tin : @m.Interaction[OpenTin, Unit, @m.System] = @m.interaction(
  "OpenTin",
  who=@m.system,
  outcome=@m.done(),
  i => { tins: i.appends(tin_), },
  decide=(_, _, i) => [tin_pen.row(i.tins, [tin_.f.left.to(0L)])],
)

///|
struct PutButton {
  tin : @m.Field[PutButton, @m.Id[Tin], @m.Told]
  buttons : @m.Appends[PutButton, Button]
}

///|
let put_button : @m.Interaction[PutButton, Unit, @m.System] = @m.interaction(
  "PutButton",
  who=@m.system,
  outcome=@m.done(),
  i => {
    tin: i.arg_id("tin_id", tin_.name, @m.anyones()),
    buttons: i.appends_one(button_),
  },
  decide=(_, args, i) => {
    [
      button_pen.row(i.buttons, [
        button_.f.tin.to(args[i.tin]),
        button_.f.worth.to(5L),
      ]),
    ]
  },
)

///|
let of_its_tin : (@m.Event[Tin, Button]) -> @m.Target[Tin, Button] = e => {
  @m.by_id(e[button_.f.tin])
}

///|
let tins : @m.Module = @m.module_(
  "tins",
  [tin_.part(), button_.part(), open_tin.part(), put_button.part()],
  wires=w => {
    w.compute(
      tin_.f.buttons,
      @m.count(button_, by=button_.f.tin, where_=_ => @m.lit(true)),
    )
    w.when_asked(put_button, (i, _) => {
      [
        // How many buttons there are does not count yet the one that is just put in.
        @m.at(tin_, e => @m.by_id(e[i.tin]), (p, _) => {
          @m.always(
            tin_pen.apply(
              p.set(tin_.f.had_none, p[tin_.f.buttons].equals(@m.lit(0L))),
            ),
          )
        }).as_read(tin_.f.buttons, why="those before this one"),
      ]
    })
    w.on(button_.born(), [
      @m.at(tin_, of_its_tin, (p, _) => {
        @m.always(
          tin_pen.apply(
            p.set(tin_.f.was_empty, p[tin_.f.left].equals(@m.lit(0L))),
          ),
        )
      }).as_read(tin_.f.left),
      @m.at(tin_, of_its_tin, (p, e) => {
        @m.always(
          tin_pen.apply(p.set(tin_.f.left, p[tin_.f.left] + e[button_.f.worth])),
        )
      }),
    ])
  },
)

///|
test "what a rule has said it goes by as it was stands beside it in the plan" {
  let said = tins.plan(@kernel.Cap::mint()).said
  debug_inspect(
    said,
    content=(
      #|[
      #|  {
      #|    rule: "PutButton#1",
      #|    as_read: [
      #|      {
      #|        entity: "Tin",
      #|        column: Some("buttons"),
      #|        why: Some("those before this one"),
      #|      },
      #|    ],
      #|  },
      #|  {
      #|    rule: "tins: Button born#1",
      #|    as_read: [{ entity: "Tin", column: Some("left"), why: None }],
      #|  },
      #|]
    ),
  )
}

///|
async test "whoever says that he goes by what was there before finds that" {
  let on = async fn(store : @app.Store) {
    let trial = @trial.Trial::open([tins], store~, starts_at=start)
    let system = trial.door().system("the owner")
    let app = trial.app()
    let one = app.dispatch(open_tin, by=system, []).born(tin_)[0]
    let engine = trial.under()
    let found = async fn() {
      let told = (column : String) => {
        "CASE WHEN \"\{column}\" THEN 'yes' ELSE 'no' END"
      }
      let rows = engine.env.driver.query(
        "SELECT \"left\", \"buttons\", \{told("was_empty")}, \{told("had_none")} FROM \{@names.table("Tin")}",
        [],
      )
      guard rows is [row] else { fail("one tin") }
      (row.get_at(0), row.get_at(1), row.get_at(2), row.get_at(3))
    }
    let put = async fn() {
      ignore(app.dispatch(put_button, by=system, [put_button.f.tin.to(one)]))
    }
    put()
    assert_true(
      found()
      is (Some(Int(5)), Some(Int(1)), Some(Text("yes")), Some(Text("yes"))),
    )
    put()
    assert_true(
      found()
      is (Some(Int(10)), Some(Int(2)), Some(Text("no")), Some(Text("no"))),
    )
    trial.close()
  }
  on(@app.sqlite(":memory:"))
  @bench.on_postgres("old_reads", async fn(url) { on(@app.postgres(url)) })
}

///|
/// One rule adds up what is put into a tin, and another tells whether there was anything before. `adds` and `tells`: the
/// places that the pen of the tin gives them.
fn adds_and_tells(adds : Int32, tells : Int32?) -> Array[@m.Module] {
  let parts = [tin_.part(), button_.part(), put_button.part()]
  let both = @m.module_("tins", parts, wires=w => {
    w.compute(
      tin_.f.buttons,
      @m.count(button_, by=button_.f.tin, where_=_ => @m.lit(true)),
    )
    w.on(button_.born(), [
      @m.at(tin_, of_its_tin, (p, e) => {
        tin_pen.in_turn(
          @m.always(
            tin_pen.apply(
              p.set(tin_.f.left, p[tin_.f.left] + e[button_.f.worth]),
            ),
          ),
          place=adds,
        )
      }),
      @m.at(tin_, of_its_tin, (p, _) => {
        let cases = @m.always(
          tin_pen.apply(
            p.set(tin_.f.was_empty, p[tin_.f.left].equals(@m.lit(0L))),
          ),
        )
        match tells {
          None => cases
          Some(place) => tin_pen.in_turn(cases, place~)
        }
      }).as_read(tin_.f.left),
    ])
  })
  [both]
}

///|
test "whoever goes by what was there before may be told to come before whoever changes it, and at no other time" {
  let told = (adds, tells) => {
    @app.check_all(adds_and_tells(adds, tells)).map(f => "\{f}").join("\n")
  }
  assert_eq(told(1, Some(0)), "")
  // At one place some that tell would come after some that add up.
  assert_eq(told(1, Some(1)), told(1, Some(2)))
  inspect(
    told(1, Some(2)),
    content=(
      #|C73.who_is_first tins: Button born#1 ; tins: Button born#2: when PutButton is asked, each of these is said to come before the next, and the last before the first: tins: Button born#1, tins: Button born#2. Let the places of in_turn go one way. One that is said to go by what was there before (as_read) comes before whoever changes that
    ),
  )
  // Else it is only said who is first of those that add up.
  assert_eq(told(1, None), "")
}

///|
/// A tin has one lid of each size.
struct Lid {
  tin : @m.Field[Lid, @m.Id[Tin], @m.Link]
  size : @m.Field[Lid, Int64, @m.Fixed]
}

///|
let lid_pen : @m.Pen[Lid] = @m.pen(
  @m.name("Lid"),
  c => { tin: c.refers("tin_id", tin_.name), size: c.col("size", @m.int), },
  keys=l => {
    [@m.key([l.tin.col(), l.size.col()], or_refuse=@m.refusal("two_lids"))]
  },
)

///|
let lid : @m.Entity[Lid] = lid_pen.entity()

///|
test "whoever makes sure of a row goes by what the others have made, whatever is said of it" {
  let makes_sure = () => {
    @m.at(
      lid,
      e => {
        lid_pen.or_born(
          [lid.f.tin.matches(e[button_.f.tin]), lid.f.size.matches(@m.lit(1L))],
          [],
        )
      },
      (_, _) => @m.always(@m.skip(why="it is there now")),
    ).as_read(lid)
  }
  let parts = [tin_.part(), button_.part(), lid.part(), put_button.part()]
  let two = @m.module_("tins", parts, wires=w => {
    w.compute(
      tin_.f.buttons,
      @m.count(button_, by=button_.f.tin, where_=_ => @m.lit(true)),
    )
    w.on(button_.born(), [makes_sure(), makes_sure()])
  })
  inspect(
    @app.check_all([two]).map(f => "\{f}").join("\n"),
    content=(
      #|C73.who_is_first tins: Button born#1 ; tins: Button born#2: when PutButton is asked, both have to do with which Lid there are, and one of them changes it. Nothing says which is first. Put the cases of both in in_turn(..) of the pen of Lid, the first with place=0 and the other with place=1: the other finds what the first has done
    ),
  )
}
