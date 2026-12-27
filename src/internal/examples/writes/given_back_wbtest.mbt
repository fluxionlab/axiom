// A key that takes the same thing told again for the same thing hands back a column of the row that is there,
// whether the interaction tells of the state of that row or of nothing but that it is done.

///|
#derive(Eq)
enum JotState {
  Jotted
}

///|
impl @m.Choice for JotState with fn text(_) {
  "jotted"
}

///|
impl @m.State for JotState with fn next(_) {
  []
}

///|
struct Jotting {
  line : @m.Field[Jotting, Int64, @m.Fixed]
  no : @m.Field[Jotting, Int64, @m.Stamped]
  depth : @m.Field[Jotting, Int64?, @m.Fixed]
  state : @m.Field[Jotting, JotState, @m.Staged]
}

///|
let jotted_already : @m.Refusal = @m.refusal("jotted_already")

///|
let jotting_pen : @m.Pen[Jotting] = @m.pen(
  @m.name("Jotting"),
  c => {
    line: c.col("line", @m.int),
    no: c.sequence("no", within=[]),
    depth: c.col("depth", @m.opt(@m.int)),
    state: c.state("state", all=[Jotted], born=[Jotted]),
  },
  keys=j => {
    [
      @m.key(
        [j.line.col()],
        replays=true,
        gives_back=[j.no.col(), j.depth.col()],
        or_refuse=jotted_already,
      ),
    ]
  },
)

///|
struct Jots {
  line : @m.Field[Jots, Int64, @m.Told]
  depth : @m.Field[Jots, Int64?, @m.Told]
  rows : @m.Appends[Jots, Jotting]
}

///|
fn[S] jots(
  name : String,
  outcome : @m.Outcome[S],
) -> @m.Interaction[Jots, S, @m.System] {
  @m.interaction(
    name,
    who=@m.system,
    outcome~,
    i => {
      line: i.arg("line", @m.int),
      depth: i.arg("depth", @m.opt(@m.int)),
      rows: i.appends(jotting_pen.entity()),
    },
    decide=(_, a, i) => {
      let j = jotting_pen.entity().f
      [
        jotting_pen.row(i.rows, [
          j.line.to(a[i.line]),
          j.depth.to(a[i.depth]),
          j.state.born(Jotted),
        ]),
      ]
    },
  )
}

///|
let jots_and_is_done : @m.Interaction[Jots, Unit, @m.System] = jots(
  "JotsAndIsDone",
  @m.done(),
)

///|
let jots_and_tells : @m.Interaction[Jots, JotState, @m.System] = jots(
  "JotsAndTells",
  jotting_pen.entity().outcome(j => j.state),
)

///|
/// Everything but the depth of a line that is over a hundred.
let jottings_shown : @m.Grant[Jotting] = {
  let jotting = jotting_pen.entity()
  @m.grant(
    "jottings_shown",
    of=jotting,
    to=@m.anyone,
    allows=(j, _) => j[jotting.f.line].at_most(@m.lit(100L)),
    shows=j => [j.no.see(), j.depth.see()],
  )
}

///|
struct Jottings {
  no : @m.Field[Jottings, Int64, @m.Shown]
}

///|
/// A policy counts where a query goes by it.
let jottings : @m.Query[Jottings] = {
  let jotting = jotting_pen.entity()
  @m.query(
    "jottings",
    of=jotting,
    under=[jottings_shown],
    at_most=10,
    q => { no: q.shows("no", jotting.f.no), },
    order=(j, _, _) => @m.sorted([j[jotting.f.no].asc()]),
  )
}

///|
/// Told twice: what is handed back each time, and whether anything was written.
async fn[S] jotted_twice(
  t : @trial.Trial,
  what : @m.Interaction[Jots, S, @m.System],
  line : Int64,
  depth : Int64?,
) -> Array[(Bool, Int64?, Int64??)] {
  let j = jotting_pen.entity().f
  let out = []
  for _ in 0..<2 {
    let done = t
      .app()
      .dispatch(what, by=t.door().system("the pencil"), [
        what.f.line.to(line),
        what.f.depth.to(depth),
      ])
    out.push((done.changed, done.given(j.no), done.given(j.depth)))
  }
  out
}

///|
async fn handed_back(store : @app.Store) -> Unit {
  let jotting = jotting_pen.entity()
  let t = @trial.Trial::open(
    [
      @m.module_("jots", [
        jotting.part(),
        jots_and_is_done.part(),
        jots_and_tells.part(),
        jottings.part(),
      ]),
    ],
    store~,
    starts_at=start,
  )
  // What is told of the row it is about does not change what the key hands back.
  @debug.assert_eq(jotted_twice(t, jots_and_tells, 1L, Some(7L)), [
    (true, None, None),
    (false, Some(1L), Some(Some(7L))),
  ])
  @debug.assert_eq(jotted_twice(t, jots_and_is_done, 2L, Some(8L)), [
    (true, None, None),
    (false, Some(2L), Some(Some(8L))),
  ])
  // Nothing is in the column, and that he is told: it is other than that he is told nothing.
  @debug.assert_eq(jotted_twice(t, jots_and_is_done, 3L, None), [
    (true, None, None),
    (false, Some(3L), Some(None)),
  ])
  // What he may not see he is not told.
  @debug.assert_eq(jotted_twice(t, jots_and_is_done, 101L, Some(9L)), [
    (true, None, None),
    (false, None, None),
  ])
  t.close()
}

///|
async test "a key hands back what is in the row that is there, whatever the interaction tells of it" {
  handed_back(@app.sqlite(":memory:"))
}

///|
async test "a key hands back what is in the row that is there, on PostgreSQL" {
  @bench.on_postgres("given_back", async fn(url) {
    handed_back(@app.postgres(url))
  })
}
