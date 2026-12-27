// What is taken out of personal data by asking whether the row still counts, where that asks his name. It is kept
// where the same is kept when the name is asked itself, and nowhere else: not in the record of what has changed,
// not in a request, and not in a total once he is erased.

///|
struct Sitter {
  standing : @m.Field[Sitter, Standing, @m.Staged]
}

///|
let sitter_pen : @m.Pen[Sitter] = @m.pen(@m.name("Sitter"), c => {
  standing: c.erases(c.state("standing", all=[Welcome, Left], born=[Welcome]), on=[
    Left,
  ]),
})

///|
let sitter : @m.Entity[Sitter] = sitter_pen.entity()

///|
struct Wall {
  last : @m.Field[Wall, Int64?, @m.Derived]
}

///|
let wall_pen : @m.Pen[Wall] = @m.pen(@m.name("Wall"), c => {
  last: c.derived("last", @m.opt(@m.int)),
})

///|
let wall : @m.Entity[Wall] = wall_pen.entity()

///|
struct Portrait {
  wall : @m.Field[Portrait, @m.Id[Wall], @m.Link]
  of : @m.Field[Portrait, @m.Id[Sitter], @m.Link]
  name : @m.Field[Portrait, @m.Personal[String], @m.Fixed]
  mark : @m.Field[Portrait, Int64, @m.Mutable]
  due : @m.Field[Portrait, @m.Time?, @m.Mutable]
  rung : @m.Field[Portrait, Int64, @m.Mutable]
  going : @m.Field[Portrait, Going, @m.Staged]
}

///|
let portrait_pen : @m.Pen[Portrait] = @m.pen(@m.name("Portrait"), c => {
  let of = c.refers("sitter_id", sitter.name)
  {
    wall: c.refers("wall_id", wall.name),
    of,
    name: c.held_by(c.col("name", @m.personal(@m.text(least=1, most=20))), of),
    mark: c.mutable("mark", @m.int),
    due: c.mutable("due", @m.opt(@m.time)),
    rung: c.mutable("rung", @m.int),
    going: c.state("going", all=[Going::Asked, Unclear_, Went, Stayed], born=[
      Asked,
    ]),
  }
})

///|
let portrait : @m.Entity[Portrait] = portrait_pen.entity()

///|
/// It is found in nothing else that is stored. The other is what stands there of anybody else.
let of_ann : Int64 = 4242424242

///|
let of_others : Int64 = 1717171717

///|
/// Two moments that tell as much.
fn when_ann() -> @m.Time {
  start.plus(@m.minutes(4242)) catch {
    _ => abort("it is not that late")
  }
}

///|
fn when_another() -> @m.Time {
  start.plus(@m.minutes(1717)) catch {
    _ => abort("it is not that late")
  }
}

///|
/// Whether it is Ann, asked of the name itself or by who counts.
fn[H, V] is_ann(
  by_who : Bool,
  id : @m.Expr[H, V, @m.Id[Portrait]],
  name : @m.Expr[H, V, @m.Personal[String]],
) -> @m.Expr[H, V, Bool] {
  if by_who {
    @m.callers("portrait", of=portrait, live=me => {
      [
        (
          me[portrait.f.name].or_erased(@m.lit("-")).equals(@m.lit("Ann")),
          shut_,
        ),
      ]
    }).is_live(id)
  } else {
    name.or_erased(@m.lit("-")).equals(@m.lit("Ann"))
  }
}

///|
/// What it comes to of him.
fn[H, V] one_or_other(it : @m.Expr[H, V, Bool]) -> @m.Expr[H, V, Int64] {
  @m.choose(it, @m.lit(of_ann), @m.lit(of_others))
}

///|
struct Hangs {
  wall : @m.Field[Hangs, @m.Id[Wall], @m.Told]
  of : @m.Field[Hangs, @m.Id[Sitter], @m.Told]
  name : @m.Field[Hangs, @m.Personal[String], @m.Told]
}

///|
let hangs : @m.Interaction[Hangs, Unit, @m.System] = @m.interaction(
  "Hangs",
  who=@m.system,
  outcome=@m.done(),
  i => {
    wall: i.arg_id("wall_id", wall.name, @m.anyones()),
    of: i.arg_id(
      "sitter_id",
      sitter.name,
      @m.anyones().on_its_own(why="any wall will do"),
    ),
    name: i.arg("name", @m.personal(@m.text(least=1, most=20))),
  },
)

///|
fn hangs_rules(i : Hangs, _ : @m.Me[Hangs, @m.System]) -> Array[@m.Step[Hangs]] {
  [
    @m.at(wall, e => @m.by_id(e[i.wall]), (_, e) => {
      @m.always(
        portrait_pen.births(_ => {
          [
            portrait.f.wall.from(e[i.wall]),
            portrait.f.of.from(e[i.of]),
            portrait.f.name.from(e[i.name]),
            portrait.f.mark.from(@m.lit(0L)),
            portrait.f.due.from(@m.none()),
            portrait.f.rung.from(@m.lit(0L)),
            portrait.f.going.born(Asked),
          ]
        }),
      )
    }),
  ]
}

///|
struct Goes_ {
  of : @m.Field[Goes_, @m.Id[Sitter], @m.Told]
}

///|
let goes_ : @m.Interaction[Goes_, Unit, @m.System] = @m.interaction(
  "Goes",
  who=@m.system,
  outcome=@m.done(),
  i => { of: i.arg_id("sitter_id", sitter.name, @m.anyones()), },
)

///|
fn goes__rules(i : Goes_, _ : @m.Me[Goes_, @m.System]) -> Array[@m.Step[Goes_]] {
  [
    @m.at(sitter, e => @m.by_id(e[i.of]), (p, _) => {
      @m.always(
        sitter_pen.apply(
          p.moves(sitter.f.standing, from=[Welcome], to=Left, or_refuse=not_now),
        ),
      )
    }),
  ]
}

///|
struct Marks {
  of : @m.Field[Marks, @m.Id[Portrait], @m.Told]
  if_ann : @m.Field[Marks, @m.Time, @m.Told]
  if_not : @m.Field[Marks, @m.Time, @m.Told]
}

///|
/// It is written into plain columns: a number, and the moment a timer goes by.
let marks_it : @m.Interaction[Marks, Unit, @m.System] = @m.interaction(
  "Marks",
  who=@m.system,
  outcome=@m.done(),
  i => {
    of: i.arg_id("portrait_id", portrait.name, @m.anyones()),
    if_ann: i.arg("if_ann", @m.time),
    if_not: i.arg("if_not", @m.time),
  },
)

///|
fn marks_it_rules(i : Marks, by_who : Bool) -> Array[@m.Step[Marks]] {
  [
    @m.at(portrait, e => @m.by_id(e[i.of]), (p, e) => {
      let it = is_ann(by_who, p.id(), p[portrait.f.name])
      @m.always(
        portrait_pen.apply(p.set(portrait.f.mark, one_or_other(it)), more=[
          p.set(
            portrait.f.due,
            @m.some(@m.choose(it, e[i.if_ann], e[i.if_not])),
          ),
        ]),
      )
    }),
  ]
}

///|
let rings_once : @m.Timer[Portrait] = @m.timer(
  "Rings",
  of=portrait,
  at=p => p.due,
  while_=p => p[portrait.f.rung].equals(@m.lit(0L)),
)

///|
fn[V] on_rings_once(
  p : @m.Host[Portrait, V],
  _ : @m.Event[Portrait, V],
) -> @m.Cases[Portrait, V] {
  @m.always(portrait_pen.apply(p.set(portrait.f.rung, @m.lit(1L))))
}

///|
/// It is sent as a plain value.
fn tells(by_who : Bool) -> @m.Process[Portrait, Stamp] {
  portrait_pen.process(
    "Tells",
    state=p => p.going,
    starts=[Asked],
    sends=p => {
      [
        one_or_other(is_ann(by_who, p.id(), p[portrait.f.name])).sent("mark"),
        @m.lit(3L).sent("copies"),
      ]
    },
    retry=@m.retry(times=5, within=@m.minutes(10)),
    receipt=c => ({ no: c.col("no", @m.int), } : Stamp),
    completed=(_, p, _) => {
      @m.always(
        portrait_pen.apply(
          p.moves(
            portrait.f.going,
            from=[Asked, Unclear_],
            to=Went,
            or_refuse=moved_on,
          ),
        ),
      )
    },
    failed=(p, _) => {
      @m.always(
        portrait_pen.apply(
          p.moves(
            portrait.f.going,
            from=[Asked, Unclear_],
            to=Stayed,
            or_refuse=moved_on,
          ),
        ),
      )
    },
    unknown=Unclear_,
    look_up=@m.look_up_every(@m.minutes(5)),
    turned=@m.turned_only_recorded(why="nobody takes it back"),
  )
}

///|
/// `total`: whether the one on the wall is asked so too.
fn portraits(by_who : Bool, total~ : Bool = by_who) -> Array[@m.Module] {
  [
    @m.module_(
      "portraits",
      [
        sitter.part(),
        wall.part(),
        portrait.part(),
        hangs.part(),
        goes_.part(),
        marks_it.part(),
        rings_once.part(),
        tells(by_who).part(),
      ],
      wires=w => {
        w.when_asked(goes_, goes__rules)
        w.when_asked(marks_it, (i, _) => marks_it_rules(i, by_who))
        w.when_asked(hangs, hangs_rules)
        w.on(rings_once.due(), [
          @m.at(portrait, _ => @m.own_row(), on_rings_once),
        ])
        w.compute(
          wall.f.last,
          @m.latest(
            portrait,
            by=portrait.f.wall,
            order=p => p[portrait.f.rung],
            value=p => one_or_other(is_ann(total, p.id(), p[portrait.f.name])),
          ),
        )
      },
    ),
  ]
}

///|
/// Everywhere in the database where this stands: every column of every table there is is looked at.
async fn stands_in(t : @trial.Trial, what : String) -> Array[String] {
  let driver = t.under().env.driver
  let pg = driver.dialect() == Postgres
  let words = (sql : String) => {
    driver
    .query(sql, [])
    .map(r => {
      guard r.values is [Text(x), ..] else { abort("one text") }
      x
    })
  }
  let out = []
  let tables = words(
    if pg {
      "SELECT table_name::text FROM information_schema.tables WHERE table_schema = current_schema()"
    } else {
      "SELECT name FROM sqlite_master WHERE type = 'table'"
    },
  )
  assert_true(tables.length() > 10, msg=tables.join(", "))
  for table in tables {
    let columns = words(
      if pg {
        "SELECT column_name::text FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = '\{table}'"
      } else {
        "SELECT name FROM pragma_table_info('\{table}')"
      },
    )
    for column in columns {
      let found = driver.query(
        "SELECT 1 FROM \"\{table}\" WHERE CAST(\"\{column}\" AS TEXT) LIKE '%\{what}%'",
        [],
      )
      if !found.is_empty() {
        out.push("\{table}.\{column}")
      }
    }
  }
  out.sort()
  out
}

///|
/// The columns in which his name stands, and those in which anything stands that tells it was his.
async fn tells_of_ann(t : @trial.Trial) -> Array[String] {
  let out = [
    ..stands_in(t, "Ann"),
    ..stands_in(t, "\{of_ann}"),
    ..stands_in(t, "\{when_ann().ms()}"),
  ]
  // Whoever asked has told both moments, and a timer that went off was due at one.
  out.filter(at => !at.has_prefix("_Event_."))
}

///|
/// Everything that is done with a portrait of Ann, and where she can be told by after each.
async fn done_with_ann(by_who : Bool, store : @app.Store) -> Array[String] {
  let out = []
  let t = @trial.Trial::open(portraits(by_who), store~, starts_at=start)
  let by = t.door().system("the clerk")
  let put = async fn(what : String, f : async () -> Unit) {
    out.push("\{what}: \{code(f)}; \{tells_of_ann(t).join(" ")}")
  }
  let hang = async fn(on : @m.Id[Wall], of : @m.Id[Sitter]) {
    ignore(
      t
      .app()
      .dispatch(hangs, by~, [
        hangs.f.wall.to(on),
        hangs.f.of.to(of),
        hangs.f.name.to(@m.Personal::of("Ann")),
      ]),
    )
  }
  let leave = async fn(of : @m.Id[Sitter]) {
    ignore(t.app().dispatch(goes_, by~, [goes_.f.of.to(of)]))
  }
  let ann = t.seed(sitter, [@trial.holds(sitter.f.standing, Welcome)])
  let first = t.seed(wall, [])
  put("she is hung", () => hang(first, ann))
  guard t.rows(portrait) is [one] else { fail("one portrait") }
  put("she is marked", () => {
    ignore(
      t
      .app()
      .dispatch(marks_it, by~, [
        marks_it.f.of.to(one.id()),
        marks_it.f.if_ann.to(when_ann()),
        marks_it.f.if_not.to(when_another()),
      ]),
    )
  })
  put("she goes", () => leave(ann))
  let sent = async fn() {
    out.push(
      "sent: \{t.sent().map(one => @text.json_text(one.content)).join(" ")}",
    )
  }
  sent()
  put("days go by", () => t.pass(@m.days(4)))
  // She is hung without her name: whatever goes by it is as for anybody else.
  let second = t.seed(wall, [])
  put("she is hung once more", () => hang(second, ann))
  sent()
  let third = t.seed(wall, [])
  // Another of that name, of whom the request goes out before she goes.
  let other = t.seed(sitter, [@trial.holds(sitter.f.standing, Welcome)])
  put("another is hung", () => hang(third, other))
  sent()
  put("the other goes", () => leave(other))
  put("an hour goes by", () => t.pass(@m.minutes(60)))
  sent()
  let states = []
  for p in t.rows(portrait) {
    states.push(
      "\{p[portrait.f.mark]} \{@m.Choice::text(p[portrait.f.going])} \{p[portrait.f.rung]}",
    )
  }
  states.sort()
  t.close()
  [..out, ..states]
}

///|
/// What a rule has written into a plain column stays there: only a rule can take it away.
let kept_of_ann : Array[String] = [
  "she is hung: done; Portrait.name Wall.last", "she is marked: done; Portrait.name Wall.last Portrait.mark Portrait.due",
  "she goes: done; Portrait.mark Portrait.due", "sent: {\"mark\":1717171717,\"copies\":3}",
  "days go by: done; Portrait.mark Portrait.due", "she is hung once more: done; Portrait.mark Portrait.due",
  "sent: {\"mark\":1717171717,\"copies\":3} {\"mark\":1717171717,\"copies\":3}",
  "another is hung: done; Portrait.name Wall.last Portrait.mark Portrait.due", "sent: {\"mark\":1717171717,\"copies\":3} {\"mark\":1717171717,\"copies\":3} {\"mark\":4242424242,\"copies\":3}",
  "the other goes: done; Portrait.mark Portrait.due", "an hour goes by: done; Portrait.mark Portrait.due",
  "sent: {\"mark\":1717171717,\"copies\":3} {\"mark\":1717171717,\"copies\":3} {\"mark\":4242424242,\"copies\":3}",
  "0 unclear 0", "0 unclear 0", "4242424242 unclear 1",
]

///|
async test "what is taken out of a name by whether the row counts is kept where the name itself would be, and goes when she is erased" {
  let wrong = []
  let on = async fn(
    db : String,
    on : async (async (@app.Store) -> Unit) -> Unit,
  ) {
    for by_who in [true, false] {
      let out = []
      on(async fn(store) { out.append(done_with_ann(by_who, store)) })
      if out != kept_of_ann {
        wrong.push(
          "\n\{db}, \{if by_who { "asked" } else { "written out" }}:\n\{out.join("\n")}",
        )
      }
    }
  }
  on("SQLite", async fn(f) { f(@app.sqlite(":memory:")) })
  on("PostgreSQL", async fn(f) {
    @bench.on_postgres("portraits", async fn(url) { f(@app.postgres(url)) })
  })
  assert_eq(wrong.join(""), "")
}

///|
/// The same on both databases and both ways to say it, each in an application of its own.
async fn of_each(
  name : String,
  f : async (@trial.Trial, Bool) -> Array[String],
  portraits~ : (Bool) -> Array[@m.Module] = by_who => portraits(by_who),
) -> String {
  let wrong = []
  for by_who in [false, true] {
    let one = async fn(db : String, store : @app.Store) {
      let t = @trial.Trial::open(portraits(by_who), store~, starts_at=start)
      for what in f(t, by_who) {
        wrong.push(
          "\n\{db}, \{if by_who { "asked" } else { "written out" }}: \{what}",
        )
      }
      t.close()
    }
    one("SQLite", @app.sqlite(":memory:"))
    @bench.on_postgres(name, async fn(url) {
      one("PostgreSQL", @app.postgres(url))
    })
  }
  wrong.join("")
}

///|
async fn hang_ann(t : @trial.Trial, of : @m.Id[Sitter]) -> @m.Id[Wall] {
  let on = t.seed(wall, [])
  ignore(
    t
    .app()
    .dispatch(hangs, by=t.door().system("the clerk"), [
      hangs.f.wall.to(on),
      hangs.f.of.to(of),
      hangs.f.name.to(@m.Personal::of("Ann")),
    ]),
  )
  on
}

///|
async test "what whether the row counts takes out of a name is not in the record of changes, nor in a request" {
  assert_eq(
    of_each("not_on_record", async fn(t, by_who) {
      let ann = t.seed(sitter, [@trial.holds(sitter.f.standing, Welcome)])
      ignore(hang_ann(t, ann))
      for one in t.rows(portrait) {
        ignore(
          t
          .app()
          .dispatch(marks_it, by=t.door().system("the clerk"), [
            marks_it.f.of.to(one.id()),
            marks_it.f.if_ann.to(when_ann()),
            marks_it.f.if_not.to(when_another()),
          ]),
        )
      }
      tells_of_ann(t).filter(at => at.has_prefix("_"))
    }),
    "",
  )
}

///|
/// The words are personal data of whoever the request told of. They go as soon as something is done about
/// them; here they say once more, otherwise, that it has failed, and stay as they were received.
async test "what the other side says when it fails is of whoever it was told of, whichever way it was told" {
  assert_eq(
    of_each(
      portraits=by_who => portraits(by_who, total=false),
      "words_of_failure",
      async fn(t, by_who) {
        let ann = t.seed(sitter, [@trial.holds(sitter.f.standing, Welcome)])
        ignore(hang_ann(t, ann))
        guard t.rows(portrait) is [one] else { fail("one portrait") }
        let told = tells(by_who)
        t.answers(told, one.id(), Failed(code="closed", message="come back"))
        t.pass(@m.minutes(1))
        // Somebody has to look at it, and is told so.
        ignore(
          code(() => {
            t.answers(
              told,
              one.id(),
              Failed(code="no_such_mark", message="there is no \{of_ann}"),
            )
          }),
        )
        let kept = stands_in(t, "there is no")
        ignore(
          t
          .app()
          .dispatch(goes_, by=t.door().system("the clerk"), [goes_.f.of.to(ann)]),
        )
        match (kept, stands_in(t, "there is no")) {
          (["_Personal_.value"], []) => []
          (kept, left) =>
            ["kept in [\{kept.join(" ")}], left in [\{left.join(" ")}]"]
        }
      },
    ),
    "",
  )
}

///|
async test "she can be erased where a total goes by whether the row of hers counts, which goes by her name" {
  assert_eq(
    of_each("can_be_erased", async fn(t, _) {
      let ann = t.seed(sitter, [@trial.holds(sitter.f.standing, Welcome)])
      let on = hang_ann(t, ann)
      let said = code(() => {
        ignore(
          t
          .app()
          .dispatch(goes_, by=t.door().system("the clerk"), [goes_.f.of.to(ann)]),
        )
      })
      let last = t.row(wall, on).unwrap()[wall.f.last]
      if said == "done" && last == Some(of_others) {
        []
      } else {
        [said, @debug.to_string(last)]
      }
    }),
    "",
  )
}

///|
async test "of one who is erased already a total keeps nothing, whichever way it asks her name" {
  assert_eq(
    of_each("erased_already", async fn(t, _) {
      let ann = t.seed(sitter, [@trial.holds(sitter.f.standing, Welcome)])
      ignore(
        t
        .app()
        .dispatch(goes_, by=t.door().system("the clerk"), [goes_.f.of.to(ann)]),
      )
      // Whether it is refused is not asked here.
      ignore(code(() => ignore(hang_ann(t, ann))))
      tells_of_ann(t)
    }),
    "",
  )
}

///|
struct Porch {
  colour : @m.Field[Porch, String, @m.Fixed]
}

///|
let porch_pen : @m.Pen[Porch] = @m.pen(@m.name("Porch"), c => {
  colour: c.col("colour", @m.text(least=0, most=20)),
})

///|
let porch : @m.Entity[Porch] = porch_pen.entity()

///|
/// Which porch it is on tells his name, and so does the colour that is read off that porch.
struct Boarder {
  on : @m.Field[Boarder, @m.Id[Porch], @m.Link]
  other : @m.Field[Boarder, @m.Id[Porch], @m.Link]
  colour : @m.Field[Boarder, String, @m.Mutable]
  of_other : @m.Field[Boarder, String, @m.Mutable]
  counts : @m.Field[Boarder, String, @m.Mutable]
}

///|
let boarder_pen : @m.Pen[Boarder] = @m.pen(@m.name("Boarder"), c => {
  on: c.refers("on_id", porch.name),
  other: c.refers("other_id", porch.name),
  colour: c.mutable("colour", @m.text(least=0, most=20)),
  of_other: c.mutable("of_other", @m.text(least=0, most=20)),
  counts: c.mutable("counts", @m.text(least=0, most=20)),
})

///|
let boarder : @m.Entity[Boarder] = boarder_pen.entity()

///|
/// He comes by way of the porch he is on, and counts as long as that does.
let boarding : @m.Who[Boarder] = @m.acting(
  "boarding",
  of=boarder,
  through=boarder.f.on,
  as_=@m.callers("porch", of=porch, live=me => {
    [(me[porch.f.colour].equals(@m.lit("grey")).negate(), shut_)]
  }),
  live=me => [(me[boarder.f.of_other].equals(@m.lit("grey")).negate(), shut_)],
)

///|
struct Boards {
  name : @m.Field[Boards, @m.Personal[String], @m.Told]
  a : @m.Field[Boards, @m.Id[Porch], @m.Told]
  b : @m.Field[Boards, @m.Id[Porch], @m.Told]
}

///|
struct Paints {
  of : @m.Field[Paints, @m.Id[Boarder], @m.Told]
}

///|
test "what is read off a row that personal data has chosen tells of it as well" {
  let porches = @m.anyones().on_its_own(why="any two will do")
  let boards : @m.Interaction[Boards, Unit, @m.System] = @m.interaction(
    "Boards",
    who=@m.system,
    outcome=@m.done(),
    i => {
      name: i.arg("name", @m.personal(@m.text(least=1, most=20))),
      a: i.arg_id("a_id", porch.name, porches),
      b: i.arg_id("b_id", porch.name, porches),
    },
  )
  let paints : @m.Interaction[Paints, Unit, @m.System] = @m.interaction(
    "Paints",
    who=@m.system,
    outcome=@m.done(),
    i => { of: i.arg_id("boarder_id", boarder.name, @m.anyones()), },
  )
  let program = @check.program(
    plans([
      @m.module_(
        "boarders",
        [porch.part(), boarder.part(), boards.part(), paints.part()],
        wires=w => {
          w.when_asked(boards, (i, _) => {
            [
              @m.at(porch, e => @m.by_id(e[i.a]), (_, e) => {
                let ann = e[i.name].or_erased(@m.lit("-")).equals(@m.lit("Ann"))
                @m.always(
                  boarder_pen.births(_ => {
                    [
                      boarder.f.on.from(@m.choose(ann, e[i.a], e[i.b])),
                      boarder.f.other.from(e[i.b]),
                      boarder.f.colour.from(@m.lit("none")),
                      boarder.f.of_other.from(@m.lit("none")),
                      boarder.f.counts.from(@m.lit("none")),
                    ]
                  }),
                )
              }),
            ]
          })
          w.when_asked(paints, (i, _) => {
            [
              @m.at(boarder, e => @m.by_id(e[i.of]), (p, _) => {
                @m.always(
                  boarder_pen.apply(
                    p.set(
                      boarder.f.colour,
                      p[boarder.f.on.then(porch.f.colour)],
                    ),
                    more=[
                      p.set(
                        boarder.f.counts,
                        @m.choose(
                          boarding.is_live(p.id()),
                          @m.lit("yes"),
                          @m.lit("no"),
                        ),
                      ),
                      p.set(
                        boarder.f.of_other,
                        p[boarder.f.other.then(porch.f.colour)],
                      ),
                    ],
                  ),
                )
              }),
            ]
          })
        },
      ),
    ]),
  )
  guard program.entity("Boarder") is Some(plan) else { fail("no boarder") }
  let hidden = program.hidden()
  assert_eq(
    plan.columns.filter(c => hidden.column("Boarder", c)).map(c => c.name),
    ["on_id", "colour", "counts"],
  )
}
