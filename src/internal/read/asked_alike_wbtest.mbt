// The same as an application writes it: with its types, through the policies, the query and the pages.

///|
pub struct Lamp {
  /// Whether anybody may see it.
  open : @m.Field[Lamp, Bool, @m.Mutable]
  yes : @m.Field[Lamp, Bool, @m.Mutable]
  n : @m.Field[Lamp, Int64, @m.Mutable]
  m : @m.Field[Lamp, Int64, @m.Mutable]
  note : @m.Field[Lamp, String?, @m.Mutable]
  near : @m.Field[Lamp, @m.Id[Lamp]?, @m.Link]
}

///|
/// `called`: the name its second column has.
fn lamp_with(called : String) -> @m.Entity[Lamp] {
  let name : @m.Name[Lamp] = @m.name("Lamp")
  @m.pen(name, c => {
    open: c.mutable("open", @m.bool),
    yes: c.mutable(called, @m.bool),
    n: c.mutable("n", @m.int),
    m: c.mutable("m", @m.int),
    note: c.mutable("note", @m.opt(said())),
    near: c.refers_opt("near", name),
  }).entity()
}

///|
pub struct Lamps {
  lamp : @m.Field[Lamps, @m.Id[Lamp], @m.Shown]
  n : @m.Field[Lamps, Int64, @m.Shown]
}

///|
/// Two at a time, the ids of the lamps he may see and for which this holds.
fn lamps_where(
  lamp : @m.Entity[Lamp],
  allows~ : (@m.Line[Lamp, @m.Reader]) -> @m.Expr[Lamp, @m.Reader, Bool] = _ => {
    @m.lit(true)
  },
  order~ : (@m.Line[Lamp, Lamps]) -> Array[@m.Sort[Lamp, Lamps]] = _ => [],
  where_ : (@m.Line[Lamp, Lamps]) -> @m.Expr[Lamp, Lamps, Bool],
) -> @m.Query[Lamps] {
  let all : @m.Grant[Lamp] = @m.grant(
    "all",
    of=lamp,
    to=@m.anyone,
    allows=(c, _) => allows(c),
    shows=c => [c.n.see()],
  )
  @m.query(
    "lamps",
    of=lamp,
    under=[all],
    at_most=2,
    q => { lamp: q.id(), n: q.shows("n", lamp.f.n), },
    where_=(c, _, _) => where_(c),
    order=(c, _, _) => @m.sorted(order(c)),
  )
}

///|
/// Each lamp by its cells in the order they are declared, without the reference.
let four_lamps : Array[(String, Array[@plan.Value])] = [
  ("a", [Bool(false), Bool(false), Int(9223372036854775807L), Int(1L), Null]),
  ("b", [Bool(true), Bool(true), Int(3L), Int(3L), Text("x")]),
  ("c", [Bool(true), Bool(false), Int(2L), Int(3L), Null]),
  ("d", [Bool(false), Bool(true), Int(3L), Int(3L), Text("y")]),
]

///|
/// Puts the four there, or these.
async fn lamps_put(
  bench : @trial.Bench,
  lamp : @m.Entity[Lamp],
  rows~ : Array[(String, Array[@plan.Value])] = four_lamps,
) -> Unit {
  let env = bench.engine.env
  let tables = bench.engine.tables
  let names = lamp_plan(lamp).columns.map(c => c.name)
  for one in rows {
    let types = lamp_plan(lamp).columns.map(c => c.ty)
    let values : Array[@plan.Value] = [..one.1, Null]
    let binds : Array[@driver.SqlValue] = [Text(one.0)]
    let at = ["\{tables.parameter(Id("Lamp"), 1)}"]
    for i, v in values {
      binds.push(tables.bind(types[i], v))
      at.push(tables.parameter(types[i], i + 2))
    }
    let to = [
      @names.column("id"),
      ..names.map(@names.column),
      @names.own(Version),
      @names.own(LastEvent),
    ]
    env.driver.execute(
      "INSERT INTO \{@names.table("Lamp")} (\{to.join(", ")}) VALUES (\{at.join(", ")}, 1, 'e1')",
      binds,
    )
    |> ignore
  }
}

///|
/// Every page of it, one id after the other, and the count, or the error that came instead.
async fn lamps_told(
  bench : @trial.Bench,
  lamp : @m.Entity[Lamp],
  q : @m.Query[Lamps],
) -> String {
  lamps_put(bench, lamp)
  let out = lamps_paged(bench, q) catch {
    @run.Broken(_) => ["broken"]
    e => raise e
  }
  let n = count(
    bench.engine.env,
    bench.engine.tables,
    @m.not_signed_in.plan(cap),
    q.plan(cap),
    {},
  ) catch {
    @run.Broken(_) => -1
    e => raise e
  }
  "\{out.join(" ")}, \{n}"
}

///|
async fn lamps_paged(
  bench : @trial.Bench,
  q : @m.Query[Lamps],
) -> Array[String] {
  let out = []
  let mut after = None
  for ;; {
    let page = ask(
      bench.engine.env,
      bench.engine.tables,
      @m.not_signed_in.plan(cap),
      q.plan(cap),
      {},
      after~,
    )
    out.append(page.rows.map(r => r.id))
    guard page.next is Some(next) && out.length() < 9 else { return out }
    after = Some(next)
  }
}

///|
fn lamp_plan(lamp : @m.Entity[Lamp]) -> @plan.EntityPlan {
  guard part_plan(lamp.part()) is Entity(e, _) else { abort("no entity") }
  e
}

///|
fn part_plan(part : @m.Part) -> @plan.PartPlan {
  @m.module_("lamps", [part]).plan(cap).parts[0]
}

///|
/// What a page and a count say of it, in both databases. `should` is what `eval` says of each row.
async fn lamps_say(
  name : String,
  lamp : @m.Entity[Lamp],
  q : @m.Query[Lamps],
  should : String,
  postgres~ : Bool,
) -> Array[String] {
  let program = {
    ..@plan.Program::empty(),
    entities: [lamp_plan(lamp)],
    queries: [q.plan(cap)],
  }
  let out = []
  let look = async fn(bench : @trial.Bench) {
    let got = lamps_told(bench, lamp, q)
    if got != should {
      out.push(
        "\{name}, \{@debug.to_string(bench.dialect)}: \{got}; and not \{should}",
      )
    }
  }
  if postgres {
    @trial.on_postgres("lamps", url => {
      let bench = @trial.Bench::postgres(
        url~,
        schema="axiom_test_lamps",
        program,
        Map([]),
      )
      look(bench)
      bench.close()
    })
  } else {
    @trial.on_sqlite(program, Map([]), look)
  }
  out
}

///|
async fn a_sum_too_large(postgres~ : Bool) -> Array[String] {
  let lamp = lamp_with("yes")
  let f = lamp.f
  let one : @m.Expr[Lamp, Lamps, Int64] = @m.lit(1L)
  let two : @m.Expr[Lamp, Lamps, Int64] = @m.lit(2L)
  [
    ..lamps_say(
      "n + 1 = n + 2",
      lamp,
      lamps_where(lamp, c => (c[f.n] + one).equals(c[f.n] + two)),
      "broken, -1",
      postgres~,
    ),
    ..lamps_say(
      "n + m > 0",
      lamp,
      lamps_where(lamp, c => (c[f.n] + c[f.m]).more(@m.lit(0L))),
      "broken, -1",
      postgres~,
    ),
  ]
}

///|
async fn a_condition_compared(postgres~ : Bool) -> Array[String] {
  let lamp = lamp_with("yes")
  let f = lamp.f
  [
    ..lamps_say(
      "yes says whether n = m",
      lamp,
      lamps_where(lamp, c => c[f.yes].equals(c[f.n].equals(c[f.m]))),
      "a b c d, 4",
      postgres~,
    ),
    ..lamps_say(
      "yes says whether there is no note",
      lamp,
      lamps_where(lamp, c => c[f.yes].equals(c[f.note].is_none())),
      ", 0",
      postgres~,
    ),
    ..lamps_say(
      "open as the policy says it",
      lamp,
      lamps_where(lamp, allows=c => c[f.open].equals(c[f.note].is_none()), _ => {
        @m.lit(true)
      }),
      // `d` is not open, and it has a note.
      "c d, 2",
      postgres~,
    ),
  ]
}

///|
async fn ordered_by_a_condition(postgres~ : Bool) -> Array[String] {
  let lamp = lamp_with("yes")
  let f = lamp.f
  lamps_say(
    "whether n = m, then n the other way",
    lamp,
    lamps_where(lamp, order=c => [c[f.n].equals(c[f.m]).asc(), c[f.n].desc()], _ => {
      @m.lit(true)
    }),
    // The id goes the way of the last before it.
    "a c d b, 4",
    postgres~,
  )
}

///|
async fn a_column_called_true(postgres~ : Bool) -> Array[String] {
  let out = []
  for called in ["yes", "true", "TRUE", "false"] {
    let lamp = lamp_with(called)
    let f = lamp.f
    out.append(
      lamps_say(
        "open is true, beside a column \{called}",
        lamp,
        lamps_where(lamp, allows=c => c[f.open].equals(@m.lit(true)), _ => {
          @m.lit(true)
        }),
        "b c, 2",
        postgres~,
      ),
    )
    out.append(
      lamps_say(
        "open is false, beside a column \{called}",
        lamp,
        lamps_where(lamp, allows=c => c[f.open].equals(@m.lit(false)), _ => {
          @m.lit(true)
        }),
        "a d, 2",
        postgres~,
      ),
    )
  }
  out
}

///|
async test "sqlite: a sum too large to be kept ends a query" {
  assert_eq(a_sum_too_large(postgres=false), [])
}

///|
async test "postgres: a sum too large to be kept ends a query" {
  assert_eq(a_sum_too_large(postgres=true), [])
}

///|
async test "sqlite: a query asks whether two conditions are alike" {
  assert_eq(a_condition_compared(postgres=false), [])
}

///|
async test "postgres: a query asks whether two conditions are alike" {
  assert_eq(a_condition_compared(postgres=true), [])
}

///|
async test "sqlite: pages in the order of a condition" {
  assert_eq(ordered_by_a_condition(postgres=false), [])
}

///|
async test "postgres: pages in the order of a condition" {
  assert_eq(ordered_by_a_condition(postgres=true), [])
}

///|
async test "sqlite: a policy says true where a column has that name" {
  assert_eq(a_column_called_true(postgres=false), [])
}

///|
async test "postgres: a policy says true where a column has that name" {
  assert_eq(a_column_called_true(postgres=true), [])
}
