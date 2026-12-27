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
