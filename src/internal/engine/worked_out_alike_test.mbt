// What is worked out in memory where a row is written, against what the databases make of it.

///|
let edge_group : @plan.EntityPlan = {
  name: "Shelf",
  columns: [
    column("last", Opt(words), Derived),
    column("first", Opt(words), Derived),
    column("top", Opt(words), Derived),
  ],
  projects: None,
}

///|
let edge_item : @plan.EntityPlan = {
  name: "Book",
  columns: [
    column("shelf", Id("Shelf"), Link),
    column("title", words, Fixed),
    column("n", Int, Fixed),
    column("big", Int, Kept(Ok(Int(9007199254740993L)))),
    column("next", Int, Kept(Ok(Int(9007199254740992L)))),
  ],
  projects: None,
}

///|
fn of_book(column : String) -> @plan.Ast {
  guard edge_item.column(column) is Some(c) else { abort(column) }
  cell(Line, "Book", column, c.ty)
}

///|
fn shelves(checks : Array[@plan.CheckPlan]) -> @plan.Program {
  let derived = (column : String, formula : @plan.FormulaPlan) => @plan.DerivedPlan::{
    entity: "Shelf",
    column,
    formula,
    source: "Book",
    by: Refers("shelf"),
    where_: Lit(Bool(true)),
  }
  {
    ..@plan.Program::empty(),
    entities: [edge_group, edge_item],
    derived: [
      derived("last", Latest(value=of_book("title"), by=of_book("title"))),
      derived("first", Earliest(value=of_book("title"), by=of_book("title"))),
      derived("top", Latest(value=of_book("title"), by=of_book("n"))),
    ],
    limits: [limits("Book", checks~)],
  }
}

///|
fn a_book(title : String, n : Int64) -> @plan.Cells {
  cells([("shelf", Text("s1")), ("title", Text(title)), ("n", Int(n))])
}

///|
/// Texts of which the shorter one comes last, capitals, marks, and characters of two units, which
/// come after those of one that a comparison of units puts behind them.
async fn the_first_and_the_last(bench : @trial.Bench) -> Unit {
  bench.seed([("Shelf", "s1", cells([]))])
  let titles = [
    "aa", "b", "B", "", "a", "é", "z", "\u{E000}", "\u{1F600}", "\u{FF0C}", "zz",
    "\u{1F600}a", "_",
  ]
  let numbers = [
    3L, 10L, 9L, -10L, 9007199254740992L, 9007199254740993L, 9007199254740991L, 9223372036854775806L,
    9223372036854775807L, -9223372036854775808L, 0L, 1L, 2L,
  ]
  for i, title in titles {
    bench.seed([("Book", "b\{i}", a_book(title, numbers[i]))])
    let asked = async fn(by : String) {
      let rows = bench.engine.env.driver.query(
        "SELECT \{@names.column("title")} AS t FROM \{@names.table("Book")} ORDER BY \{by}",
        [],
      )
      rows.map(r => r.get("t").unwrap().as_text().unwrap())
    }
    let by_title = asked(@names.column("title"))
    let by_number = asked(@names.column("n"))
    let shelf = bench.table("Shelf")[0].cells
    @debug.assert_eq(shelf["first"], Text(by_title[0]))
    @debug.assert_eq(shelf["last"], Text(by_title[i]))
    @debug.assert_eq(shelf["top"], Text(by_number[i]))
  }
}

///|
/// Two values a column is born with that a floating point number takes for one.
async fn born_with(bench : @trial.Bench) -> Unit {
  bench.seed([("Shelf", "s1", cells([])), ("Book", "b1", a_book("a", 1L))])
  let book = bench.table("Book")[0].cells
  @debug.assert_eq(book["big"], Int(9007199254740993L))
  @debug.assert_eq(book["next"], Int(9007199254740992L))
}

///|
/// What has to hold of every row, worked out to more than can be kept: the row is not put there, and
/// it is not told that the condition does not hold.
async fn a_check_too_large(
  each : async (@plan.Program, async (@trial.Bench) -> Unit) -> Unit,
) -> Unit {
  let top = 9223372036854775807L
  let low = -9223372036854775808L
  let n = cell(Host, "Book", "n", Int)
  let int = (n : Int64) => @plan.Ast::Lit(Int(n))
  let of = (op : @plan.Op, parts : Array[@plan.Ast]) => {
    @plan.Ast::Apply(op, parts)
  }
  for
    one in [
      (top, of(Add, [n, int(1L)])),
      (low, of(Sub, [n, int(1L)])),
      (top, of(Times, [n, int(2L)])),
      (low, of(Times, [n, int(-1L)])),
      (low, of(Over(Down), [n, int(-1L), int(0L)])),
      (low, of(Over(HalfEven), [n, int(-1L), int(0L)])),
    ] {
    let (start, sum) = one
    // Turned around it holds as little as it does the way it is written.
    for turned in [false, true] {
      let cond = of(Less, [int(0L), sum])
      let cond = if turned { of(Not, [cond]) } else { cond }
      let check : @plan.CheckPlan = { cond, or_refuse: refusal("low"), }
      each(shelves([check]), bench => {
        bench.seed([("Shelf", "s1", cells([]))])
        let said = try {
          bench.seed([("Book", "b1", a_book("a", start))])
          "taken"
        } catch {
          @run.Broken(_) => "broken"
          @run.Refused(plan, ..) => "refused, \{plan.code}"
          e => raise e
        }
        assert_eq(said, "broken")
        assert_eq(bench.table("Book").length(), 0)
      })
    }
  }
}

///|
async test "the first and the last of texts and of numbers are those of the database" {
  @trial.on_both(
    "worked_out_first",
    shelves([]),
    Map([]),
    the_first_and_the_last,
  )
}

///|
async test "a column is born with the very number that is written" {
  @trial.on_both("worked_out_born", shelves([]), Map([]), born_with)
}

///|
async test "a check that cannot be worked out is an error, and the row is not there" {
  a_check_too_large((program, f) => @trial.on_sqlite(program, Map([]), f))
}
