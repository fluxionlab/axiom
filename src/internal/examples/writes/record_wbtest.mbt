// What is put on record of each dispatch: declared nowhere, switched off for one entity, and read by who
// is told after the commit.

///|
struct Cup {
  owner : @m.Field[Cup, String, @m.Mutable]
  code : @m.Field[Cup, @m.Secret[String], @m.Mutable]
  fills : @m.Field[Cup, Int64, @m.Kept]
}

///|
fn cup_pen_of(quiet : Bool, why : String?) -> @m.Pen[Cup] {
  let pen = @m.pen(@m.name("Cup"), c => {
    owner: c.mutable(
      "owner",
      @m.not_personal(@m.text(least=1, most=20), why="the name of a table"),
    ),
    code: c.mutable("code", @m.secret(@m.text(least=1, most=20))),
    fills: c.kept("fills", @m.int, starts=0L),
  })
  if quiet {
    pen.unrecorded(why?)
  } else {
    pen
  }
}

///|
struct Pour {
  cup : @m.Field[Pour, @m.Id[Cup], @m.Told]
  code : @m.Field[Pour, @m.Secret[String], @m.Told]
}

///|
type Pouring = @m.Interaction[Pour, Unit, @m.System]

///|
fn pouring(pen : @m.Pen[Cup]) -> (Array[@m.Module], Pouring, @m.Entity[Cup]) {
  let cup = pen.entity()
  let pour : Pouring = @m.interaction(
    "Pour",
    who=@m.system,
    outcome=@m.done(),
    i => {
      cup: i.arg_id("cup_id", cup.name, @m.anyones()),
      code: i.arg("code", @m.secret(@m.text(least=1, most=20))),
    },
  )
  let modules = [
    @m.module_("cups", [cup.part(), pour.part()], wires=w => {
      w.when_asked(pour, (i, _) => {
        [
          @m.at(cup, e => @m.by_id(e[i.cup], missing=@m.refuse(no_bell)), (c, e) => {
            @m.always(
              pen.apply(c.set(cup.f.fills, c[cup.f.fills] + @m.lit(1L)), more=[
                c.set(cup.f.code, e[i.code]),
              ]),
            )
          }),
        ]
      })
    }),
  ]
  (modules, pour, cup)
}

///|
/// What whoever is told after the commit finds on record of one `Pour`.
async fn found_after(store : @app.Store, quiet : Bool) -> Array[@m.Change] {
  let (modules, pour, _) = pouring(cup_pen_of(quiet, None))
  let found = []
  let cap = @kernel.Cap::mint()
  let (app, door) = @app.App::open_as(
    modules,
    cap,
    store~,
    settings=[],
    post_commit=[
      @app.post_commit("reads", async fn(d) {
        guard d.what == "Pour" else { return }
        assert_eq(d.who, "system the cook")
        found.append(d.changes())
        // Read again it is the same.
        assert_eq(d.changes().length(), if quiet { 0 } else { 1 })
      }),
    ],
    blobs=_ => None,
    digest_keys=_ => Map([]),
    clock=() => 1_750_000_000_000L,
    take_back=false,
    in_test=true,
  )
  let engine = app.engine(cap)
  @engine.seed(
    engine,
    { entity: "Cup", id: "c1", },
    Map([("owner", Text("four")), ("code", Text("kiwi-9"))]),
  )
  ignore(
    app.dispatch(pour, by=door.system("the cook"), [
      pour.f.cup.to(@m.Id::parse("c1")),
      pour.f.code.to(@m.Secret::of("mango-7")),
    ]),
  )
  assert_eq(engine.unheard(), 0)
  app.close()
  found
}

///|
async test "who is told after the commit reads from the record what was done, and by which rule" {
  let on = async fn(store : @app.Store) {
    guard found_after(store, false) is [one] else { fail("one row") }
    assert_eq((one.entity, one.row, one.what), ("Cup", "c1", "changed"))
    let cells = one.cells
    assert_eq(cells.keys().collect(), ["code", "fills"])
    let fills = cells["fills"]
    assert_eq(
      (fills.by, fills.hidden, fills.before, fills.after),
      (["Pour#1"], false, Json::number(0), Json::number(1)),
    )
    let code = cells["code"]
    assert_eq(
      (code.by, code.hidden, code.before, code.after),
      (["Pour#1"], true, Json::null(), Json::null()),
    )
  }
  on(@app.sqlite(":memory:"))
  @bench.on_postgres("record_read", async fn(url) { on(@app.postgres(url)) })
}

///|
async test "of an entity that says so none is kept, and the listing says why" {
  assert_eq(found_after(@app.sqlite(":memory:"), true).length(), 0)
  let listed = (quiet, why : String?) => {
    let (modules, _, _) = pouring(cup_pen_of(quiet, why))
    assert_eq(@app.check_all(modules).map(f => "\{f}"), [])
    @app.listing(modules)
  }
  let title = "rows of which no record is kept"
  assert_true(!listed(false, None).contains(title))
  let why = listed(true, Some("it is filled all day"))
  assert_true(why.contains(title), msg=why)
  assert_true(
    why.contains(
      "Cup: who has changed what is not kept, because \"it is filled all day\"",
    ),
    msg=why,
  )
  assert_true(
    listed(true, None).contains(
      "Cup: who has changed what is not kept, and NO REASON is given",
    ),
  )
}
