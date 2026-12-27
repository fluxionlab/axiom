// One condition is judged in memory where something is written and by the database where something is
// read. Every way of writing one, over values at every edge: `eval`, SQLite and PostgreSQL have to
// say the same, and what cannot be worked out has to be an error in all three.

///|
fn grid_col(
  name : String,
  ty : @plan.TypePlan,
  how~ : @plan.How = Mutable,
) -> @plan.ColumnPlan {
  let owners : Array[@plan.OwnerPlan] = if ty.personal() {
    [
      {
        path: { from: "Grid", hops: [], column: "near", ty: Id("Grid"), },
        to: "Grid",
        shared: false,
        once: false,
      },
    ]
  } else {
    []
  }
  { name, ty, how, owners, group: None, }
}

///|
let grid_words : @plan.TypePlan = NotPersonal(Text(0, 200), "a word")

///|
/// Two columns of every type, and each type once where it may be absent.
let grid_plan : @plan.EntityPlan = {
  name: "Grid",
  columns: [
    grid_col("near", Id("Grid"), how=Link),
    grid_col("far", Opt(Id("Grid")), how=Link),
    grid_col("n", Int),
    grid_col("m", Int),
    grid_col("o", Opt(Int)),
    grid_col("d", Decimal(18, 2)),
    grid_col("e", Decimal(18, 4)),
    grid_col("f", Opt(Decimal(18, 3))),
    grid_col("s", Span),
    grid_col("z", Span),
    grid_col("t", Time),
    grid_col("u", Time),
    grid_col("v", Opt(Time)),
    grid_col("b", Bool),
    grid_col("c", Bool),
    grid_col("a", Opt(Bool)),
    grid_col("w", grid_words),
    grid_col("x", grid_words),
    grid_col("y", Opt(grid_words)),
    grid_col("k", OneOf(["7", "7.0", "it's"])),
    grid_col("name", Personal(Text(0, 200), false)),
    grid_col("memo", Personal(Opt(Text(0, 200)), false)),
  ],
  projects: None,
}

///|
let grid_top : Int64 = 9223372036854775807L

///|
let grid_low : Int64 = -9223372036854775808L

///|
/// Where a floating point number would do, and where it would not; the ends; and both sides of zero.
let grid_ints : Array[Int64] = [
  grid_low,
  grid_low + 1L,
  -9007199254740993L,
  -10L,
  -3L,
  -1L,
  0L,
  1L,
  2L,
  9L,
  10L,
  9007199254740992L,
  9007199254740993L,
  grid_top - 1L,
  grid_top,
]

///|
/// The same for numbers of eighteen digits: a hundred times the one is still kept, of the next not.
let grid_units : Array[Int64] = [
  -999999999999999999L, -92233720368547759L, -12500L, -125L, -1L, 0L, 1L, 125L, 12500L,
  12501L, 9007199254740993L, 92233720368547758L, 92233720368547759L, 999999999999999998L,
  999999999999999999L,
]

///|
/// Capitals with and without marks, what a pattern or a quotation would take for something else,
/// blanks at the end, numbers as they are written, and characters of one and of two units.
let grid_texts : Array[String] = [
  "", "a", "A", "a ", "aa", "b", "É", "é", "it's", "%", "\\", "7", "7.0", "\u{E000}",
  "\u{1F600}",
]

///|
let grid_sides : Int32 = 15

///|
/// The row in which the first columns have the value at `i` and the second ones that at `j`.
fn grid_cells(i : Int32, j : Int32) -> @plan.Cells {
  let at = i * grid_sides + j
  let absent = (every : Int32, v : @plan.Value) => {
    if at % every == 0 {
      @plan.Value::Null
    } else {
      v
    }
  }
  {
    // Rows that are there already, the first one itself.
    "near": Text(grid_id(at / 2)),
    "far": absent(3, Text(grid_id(at * 2 / 3))),
    "n": Int(grid_ints[i]),
    "m": Int(grid_ints[j]),
    "o": absent(4, Int(grid_ints[(i + j) % grid_sides])),
    "d": Int(grid_units[i]),
    "e": Int(grid_units[j]),
    "f": absent(5, Int(grid_units[(i + 2 * j) % grid_sides])),
    "s": Int(grid_ints[i]),
    "z": Int(grid_ints[j]),
    "t": Int(grid_ints[i]),
    "u": Int(grid_ints[j]),
    "v": absent(4, Int(grid_ints[(2 * i + j) % grid_sides])),
    "b": Bool(i % 2 == 0),
    "c": Bool(j % 2 == 0),
    "a": absent(3, Bool((i + j) % 2 == 0)),
    "w": Text(grid_texts[i]),
    "x": Text(grid_texts[j]),
    "y": absent(4, Text(grid_texts[(i + j) % grid_sides])),
    "k": Text(["7", "7.0", "it's"][at % 3]),
    "name": if at % 5 == 0 {
      Gone
    } else {
      Text(grid_texts[i])
    },
    "memo": if at % 5 == 1 {
      Gone
    } else {
      absent(4, Text(grid_texts[j]))
    },
  }
}

///|
fn grid_id(at : Int32) -> String {
  "g\{at}"
}

///|
/// The rows, with one of them as the row an expression speaks of and as the caller.
priv struct GridEyes {
  rows : Map[String, @plan.Cells]
  at : String
}

///|
fn GridEyes::walk(self : GridEyes, path : @plan.Path) -> @plan.Value {
  let mut at = self.at
  for hop in path.hops {
    match self.rows[at][hop.via] {
      Text(id) => at = id
      _ => return Null
    }
  }
  if path.column == "id" {
    Text(at)
  } else {
    self.rows[at][path.column]
  }
}

///|
fn[T] grid_not_asked() -> T raise @eval.Short {
  raise Wrong("no read asks this")
}

///|
impl @eval.View for GridEyes with fn id(self, row) {
  guard row is Line else { grid_not_asked() }
  self.at
}

///|
impl @eval.View for GridEyes with fn cell(self, row, path) {
  guard row is Line else { grid_not_asked() }
  self.walk(path)
}

///|
impl @eval.View for GridEyes with fn my_id(self) {
  self.at
}

///|
impl @eval.View for GridEyes with fn mine(self, path) {
  self.walk(path)
}

///|
impl @eval.View for GridEyes with fn claim(_self, name) {
  match grid_by.claims.iter().find_first(c => c.0 == name) {
    Some(c) => c.2
    None => Null
  }
}

///|
impl @eval.View for GridEyes with fn is_live(self, who, id) {
  self.rows.contains(id) &&
  ({
    let there = { ..self, at: id, }
    let mut all = true
    for t in who.terms() {
      all = all && @eval.holds(t.cond, there)
    }
    all
  })
}

///|
impl @eval.View for GridEyes with fn now(_self) {
  10L
}

///|
impl @eval.View for GridEyes with fn digest(_self, _, _) {
  grid_not_asked()
}

///|
impl @eval.View for GridEyes with fn received(_self) {
  grid_not_asked()
}

///|
impl @eval.View for GridEyes with fn setting(_self, _) {
  grid_not_asked()
}

///|
impl @eval.View for GridEyes with fn answer(_self, _) {
  grid_not_asked()
}

///|
impl @eval.View for GridEyes with fn newborn(_self, _) {
  grid_not_asked()
}

///|
impl @eval.View for GridEyes with fn how_many(_self, _) {
  grid_not_asked()
}

///|
let grid_by : @plan.ByPlan = {
  kind: Anyone,
  name: "anyone",
  id: "",
  claims: [
    ("rank", Int, Int(9007199254740993L)),
    ("word", grid_words, Text("it's")),
  ],
  layers: [],
  until: None,
}

///|
priv struct Grid {
  bench : @trial.Bench
  rows : Map[String, @plan.Cells]
  /// What the names above are called in this application.
  names : Map[String, String]
}

///|
/// The same expression where the entity, its columns and its references have these names.
fn grid_renamed(x : @plan.Ast, names : Map[String, String]) -> @plan.Ast {
  let to = (name : String) => names.get(name).unwrap_or(name)
  let ty = (t : @plan.TypePlan) => {
    match t {
      Id(e) => @plan.TypePlan::Id(to(e))
      Opt(Id(e)) => Opt(Id(to(e)))
      t => t
    }
  }
  let hops = (all : Array[@plan.Hop]) => {
    all.map(h => { ..h, via: to(h.via), to: to(h.to), })
  }
  let path = (p : @plan.Path) => @plan.Path::{
    from: to(p.from),
    hops: hops(p.hops),
    column: to(p.column),
    ty: ty(p.ty),
  }
  match x {
    Cell(row, p) => Cell(row, path(p))
    Mine(p) => Mine(path(p))
    Held(h) =>
      Held({
        ..h,
        of: to(h.of),
        at: hops(h.at),
        body: grid_renamed(h.body, names),
      })
    IsLive(who, id) =>
      IsLive(
        {
          ..who,
          of: Some(grid_plan_named(names)),
          live: who.live.map(t => { ..t, cond: grid_renamed(t.cond, names), }),
        },
        grid_renamed(id, names),
      )
    Apply(op, parts) => Apply(op, parts.map(p => grid_renamed(p, names)))
    x => x
  }
}

///|
fn grid_plan_named(names : Map[String, String]) -> @plan.EntityPlan {
  let to = (name : String) => names.get(name).unwrap_or(name)
  let ty = (t : @plan.TypePlan) => {
    match t {
      Id(e) => @plan.TypePlan::Id(to(e))
      Opt(Id(e)) => Opt(Id(to(e)))
      t => t
    }
  }
  {
    name: to(grid_plan.name),
    columns: grid_plan.columns.map(c => {
      ..c,
      name: to(c.name),
      ty: ty(c.ty),
      owners: c.owners.map(o => {
        ..o,
        to: to(o.to),
        path: {
          ..o.path,
          from: to(o.path.from),
          column: to(o.path.column),
          ty: ty(o.path.ty),
        },
      }),
    }),
    projects: None,
  }
}

///|
fn grid_program_named(names : Map[String, String]) -> @plan.Program {
  { ..@plan.Program::empty(), entities: [grid_plan_named(names)], }
}

///|
async fn grid_of(
  bench : @trial.Bench,
  names~ : Map[String, String] = Map([]),
) -> Grid {
  let tables = bench.engine.tables
  let plan = grid_plan_named(names)
  let rows : Map[String, @plan.Cells] = Map([])
  @driver.with_transaction(cap, bench.engine.env.driver, async fn(tx) {
    for i in 0..<grid_sides {
      for j in 0..<grid_sides {
        let id = grid_id(i * grid_sides + j)
        let given = grid_cells(i, j)
        let cells : @plan.Cells = Map([])
        for k, c in grid_plan.columns {
          cells[plan.columns[k].name] = given[c.name]
        }
        rows[id] = cells
        let to = [
          @names.column("id"),
          @names.own(Version),
          @names.own(LastEvent),
        ]
        let types : Array[@plan.TypePlan] = [Id(plan.name), Int, Text(0, 9)]
        let values : Array[@plan.Value] = [Text(id), Int(1L), Text("e1")]
        for c in plan.columns {
          to.push(@names.column(c.name))
          types.push(c.ty)
          values.push(cells[c.name])
          if tables.has_mark(plan.name, c.name) {
            to.push(@names.erased_mark(c.name))
            types.push(Bool)
            values.push(Bool(cells[c.name] is Gone))
          }
        }
        let binds = []
        for i, v in values {
          binds.push(tables.bind(types[i], v))
        }
        let at = types.mapi((i, ty) => tables.parameter(ty, i + 1))
        tx.execute(
          "INSERT INTO \{@names.table(plan.name)} (\{to.join(", ")}) VALUES (\{at.join(", ")})",
          binds,
        )
        |> ignore
      }
    }
  })
  for row in bench.table(plan.name) {
    assert_eq(row.cells, rows[row.key.id])
  }
  { bench, rows, names, }
}

///|
async fn on_grid(
  names~ : Map[String, String] = Map([]),
  f : async (Grid) -> Unit,
) -> Unit {
  @trial.on_sqlite(grid_program_named(names), Map([]), bench => {
    f(grid_of(bench, names~))
  })
}

///|
async fn on_grid_postgres(
  name : String,
  names~ : Map[String, String] = Map([]),
  f : async (Grid) -> Unit,
) -> Unit {
  @trial.on_postgres("grid_\{name}", url => {
    let bench = @trial.Bench::postgres(
      url~,
      schema="axiom_test_grid",
      max_connections=2,
      grid_program_named(names),
      Map([]),
    )
    f(grid_of(bench, names~))
    bench.close()
  })
}

///|
/// What came of it: a value, or none because it cannot be worked out.
fn grid_told(v : @plan.Value) -> String {
  match v {
    Null => "none"
    Int(n) => n.to_string()
    Bool(b) => if b { "yes" } else { "no" }
    Text(s) => @debug.to_string(s)
    v => @debug.to_string(v)
  }
}

///|
/// The same of what the database gives, where `as_` is what it should be: SQLite has no yes and no.
fn grid_given(v : @driver.SqlValue, as_ : @plan.Value) -> String {
  match v {
    Null => "none"
    Int(_) if as_ is Bool(_) && v.as_bool() is Some(b) =>
      if b {
        "yes"
      } else {
        "no"
      }
    Int(n) => n.to_string()
    Bool(b) => if b { "yes" } else { "no" }
    Text(s) => @debug.to_string(s)
    v => "\{@debug.to_string(v)}"
  }
}

///|
/// The statement that works `x` out for these rows, or tells for which of them it holds.
fn Grid::asks(
  self : Grid,
  x : @plan.Ast,
  ids : Array[String],
  holds~ : Bool,
) -> (String, Array[@driver.SqlValue]) raise @run.Stop {
  let print = Print::new(
    self.bench.engine.env,
    self.bench.engine.tables,
    grid_by,
    10L,
  )
  let entity = self.names.get("Grid").unwrap_or("Grid")
  let line = { at: "r", entity, }
  let s = Scope::new(At(line), line)
  let shown = print.show(s, x)
  let listed = ids.map(id => "'\{id}'").join(", ")
  let from = s.joins.map(j => " \{j.text}").join("")
  let text = if holds {
    "SELECT \{id_of("r")} AS i FROM \{@names.table(entity)} r\{from} WHERE \{id_of("r")} IN (\{listed}) AND \{shown}"
  } else {
    "SELECT \{id_of("r")} AS i, \{shown} AS v FROM \{@names.table(entity)} r\{from} WHERE \{id_of("r")} IN (\{listed})"
  }
  print.finished(text)
}

///|
/// What the database makes of `x` in each of these rows. One row that cannot be worked out ends the
/// statement for all, so then each is asked for by itself.
async fn Grid::given(
  self : Grid,
  x : @plan.Ast,
  ids : Array[String],
) -> Map[String, @driver.SqlValue] {
  let driver = self.bench.engine.env.driver
  let out : Map[String, @driver.SqlValue] = Map([])
  let take = (rows : Array[@driver.SqlRow]) => {
    for row in rows {
      if row.get("i") is Some(Text(id)) && row.get("v") is Some(v) {
        out[id] = v
      }
    }
  }
  if ids.is_empty() {
    return out
  }
  let (sql, binds) = self.asks(x, ids, holds=false)
  take(driver.query(sql, binds)) catch {
    _ =>
      for id in ids {
        let (sql, binds) = self.asks(x, [id], holds=false)
        take(driver.query(sql, binds)) catch {
          _ => ()
        }
      }
  }
  out
}

///|
/// The rows in which `eval` has a value for it, with that, and those in which it cannot be worked
/// out.
fn Grid::in_memory(
  self : Grid,
  x : @plan.Ast,
) -> (Map[String, @plan.Value], Array[String]) raise @eval.Short {
  let known : Map[String, @plan.Value] = Map([])
  let wrong = []
  for id, _ in self.rows {
    known[id] = @eval.value(x, GridEyes::{ rows: self.rows, at: id, }) catch {
      Wrong(_) => {
        wrong.push(id)
        continue
      }
      e => raise e
    }
  }
  (known, wrong)
}

///|
/// Where `eval` has a value and the database another one, or none; one line for each kind.
async fn Grid::differs(
  self : Grid,
  name : String,
  x : @plan.Ast,
) -> Array[String] {
  let kinds : Map[String, (Int32, String)] = Map([])
  let put = (kind : String, one : String) => {
    let (n, first) = kinds.get(kind).unwrap_or((0, one))
    kinds[kind] = (n + 1, first)
  }
  let (known, _) = self.in_memory(x)
  let ids = known.keys().collect()
  let given = self.given(x, ids)
  let hold = []
  for id, v in known {
    let should = grid_told(v)
    match given.get(id) {
      None => put("an error instead of a value", "\{id}, \{should}")
      Some(got) => {
        let got = grid_given(got, v)
        if got != should {
          put("another value", "\{id}, \{got} and not \{should}")
        }
      }
    }
    if v is Bool(true) {
      hold.push(id)
    }
  }
  // What holds is what a read lets through.
  // Where a row is let through or not, a database may begin with what `eval` never gets to, and that
  // may be too large.
  let ids = ids.filter(id => {
    !grid_too_large_somewhere(x, { rows: self.rows, at: id, })
  })
  hold.retain(id => ids.contains(id))
  if known.values().any(v => v is Bool(_)) &&
    ids.iter().all(id => given.contains(id)) &&
    !ids.is_empty() {
    let (sql, binds) = self.asks(x, ids, holds=true)
    let got = self.bench.engine.env.driver
      .query(sql, binds)
      .map(r => r.get("i").unwrap().as_text().unwrap())
    got.sort()
    hold.sort()
    if got != hold {
      put("other rows", "\{got.length()} and not \{hold.length()}")
    }
  }
  kinds
  .iter()
  .map(k => "\{name}: \{k.0}, \{k.1.0} times; first \{k.1.1}")
  .collect()
}

///|
/// The same where one part has settled an `And` or an `Or`. `eval` goes from the left and never gets
/// there where a part before it cannot be worked out; a database begins with whichever it likes.
fn grid_settled(x : @plan.Ast, eyes : GridEyes) -> @plan.Ast {
  guard x is Apply(op, parts) else { return x }
  let parts = parts.map(p => grid_settled(p, eyes))
  let ends : Bool? = match op {
    And => Some(false)
    Or => Some(true)
    _ => None
  }
  if ends is Some(end) {
    for part in parts {
      let said = @eval.value(part, eyes) catch { _ => Null }
      if said is Bool(b) && b == end {
        return Lit(Bool(end))
      }
    }
  }
  Apply(op, parts)
}

///|
/// Whether a number is too large somewhere in it, though it may not be asked for.
fn grid_too_large_somewhere(x : @plan.Ast, eyes : GridEyes) -> Bool {
  let mut found = false
  x.walk(y => {
    ignore(@eval.value(y, eyes)) catch {
      Wrong(why) => found = found || why.contains("beyond the largest")
      _ => ()
    }
  })
  found
}

///|
/// Where `eval` cannot work it out and the database gives a value all the same: another one than
/// there is in whatever order it is worked out.
async fn Grid::answers(
  self : Grid,
  name : String,
  x : @plan.Ast,
) -> Array[String] {
  let (_, wrong) = self.in_memory(x)
  let bad = []
  for id, v in self.given(x, wrong) {
    let eyes : GridEyes = { rows: self.rows, at: id, }
    let should = @eval.value(grid_settled(x, eyes), eyes) catch { _ => Gone }
    let got = grid_given(v, should)
    if should is Gone || got != grid_told(should) {
      bad.push("\{id}, \{got}")
    }
  }
  if bad.is_empty() {
    []
  } else {
    [
      "\{name}: a value instead of an error, \{bad.length()} times; first \{bad[0]}",
    ]
  }
}

///|
/// All that is told of them, in one error.
async fn Grid::agree(
  self : Grid,
  all : Array[(String, @plan.Ast)],
  told : async (Grid, String, @plan.Ast) -> Array[String],
) -> Unit {
  let out = []
  for one in all {
    out.append(told(self, one.0, grid_renamed(one.1, self.names)))
  }
  if !out.is_empty() {
    fail("\{out.length()} differ, of \{all.length()}:\n\{out.join("\n")}")
  }
}

///|
async fn Grid::all_same(self : Grid, all : Array[(String, @plan.Ast)]) -> Unit {
  self.agree(all, (g, name, x) => g.differs(name, x))
}

///|
async fn Grid::all_refused(
  self : Grid,
  all : Array[(String, @plan.Ast)],
) -> Unit {
  self.agree(all, (g, name, x) => g.answers(name, x))
}

///|
fn grid_cell(column : String, by~ : Array[String] = []) -> @plan.Ast {
  let hops = by.map(via => @plan.Hop::{
    via,
    to: "Grid",
    maybe: via == "far",
    now: false,
  })
  let ty = grid_plan.column(column).unwrap().ty
  let ty : @plan.TypePlan = if by.contains("far") && !ty.nullable() {
    Opt(ty)
  } else {
    ty
  }
  Cell(Line, { from: "Grid", hops, column, ty, })
}

///|
fn grid_do(op : @plan.Op, parts : Array[@plan.Ast]) -> @plan.Ast {
  Apply(op, parts)
}

///|
fn grid_int(n : Int64) -> @plan.Ast {
  Lit(Int(n))
}

///|
fn grid_text(s : String) -> @plan.Ast {
  Lit(Text(s))
}

///|
/// Every operation that gives a number, a moment or a length of time.
fn grid_sums() -> Array[(String, @plan.Ast)] {
  let cell = column => grid_cell(column)
  let out = []
  for pair in [("n", "m"), ("d", "e"), ("e", "d"), ("d", "d"), ("s", "z")] {
    let (a, b) = pair
    out.push(("\{a} + \{b}", grid_do(Add, [cell(a), cell(b)])))
    out.push(("\{a} - \{b}", grid_do(Sub, [cell(a), cell(b)])))
    out.push(("\{a} * m", grid_do(Times, [cell(a), cell("m")])))
    for round in [@plan.Round::Down, Up, HalfEven] {
      let way = @debug.to_string(round)
      out.push(
        (
          "\{a} / m \{way}, else \{b}",
          grid_do(Over(round), [cell(a), cell("m"), cell(b)]),
        ),
      )
      out.push(
        (
          "\{a} / 2 \{way}, else \{b}",
          grid_do(Over(round), [cell(a), grid_int(2L), cell(b)]),
        ),
      )
    }
  }
  for n in [grid_low, -1L, 9007199254740993L, grid_top] {
    out.push(("n + \{n}", grid_do(Add, [cell("n"), grid_int(n)])))
    out.push(("\{n} - n", grid_do(Sub, [grid_int(n), cell("n")])))
    out.push(("n * \{n}", grid_do(Times, [cell("n"), grid_int(n)])))
  }
  // The smallest number has no opposite, and there is a test of its own for dividing by it.
  let out = out.map(one => {
    if one.1 is Apply(Over(HalfEven), [a, Cell(_, _) as n, zero]) {
      let n = grid_do(If, [
        grid_do(Equal, [n, grid_int(grid_low)]),
        grid_int(3L),
        n,
      ])
      (one.0, grid_do(Over(HalfEven), [a, n, zero]))
    } else {
      one
    }
  })
  out.push(("t + z", grid_do(Later, [cell("t"), cell("z")])))
  out.push(("t - u", grid_do(Since, [cell("t"), cell("u")])))
  out.push(("for ever - u", grid_do(Since, [Lit(Forever), cell("u")])))
  out.push(("now + s", grid_do(Later, [Now, cell("s")])))
  out
}

///|
/// Every way two values are compared, and what an absent one counts as.
fn grid_comparisons() -> Array[(String, @plan.Ast)] {
  let cell = column => grid_cell(column)
  let there = column => grid_do(There, [grid_cell(column)])
  let out : Array[(String, @plan.Ast)] = []
  let ways = (a : @plan.Ast, b : @plan.Ast, said : String) => {
    out.push(("\{said}: =", grid_do(Equal, [a, b])))
    out.push(("\{said}: not =", grid_do(Not, [grid_do(Equal, [a, b])])))
    out.push(("\{said}: <", grid_do(Less, [a, b])))
    out.push(("\{said}: <=", grid_do(AtMost, [a, b])))
    out.push(("\{said}: not <", grid_do(Not, [grid_do(Less, [a, b])])))
  }
  for pair in [("n", "m"), ("d", "e"), ("d", "d"), ("s", "z"), ("t", "u")] {
    ways(cell(pair.0), cell(pair.1), "\{pair.0}, \{pair.1}")
  }
  for n in grid_ints {
    ways(cell("n"), grid_int(n), "n, \{n}")
    ways(cell("s"), Lit(Span(n)), "s, \{n} ms")
  }
  for one in [(1L, 0), (125L, 2), (12500L, 4), (1250000L, 6), (-1L, 18)] {
    ways(cell("d"), Lit(Decimal(one.0, one.1)), "d, \{one.0} of \{one.1}")
  }
  ways(cell("t"), Lit(Forever), "t, for ever")
  ways(cell("t"), Now, "t, now")
  let same = (a, b) => grid_do(Equal, [a, b])
  for s in [..grid_texts, "a\nb", "\"", "''", "--", "$1", "?1"] {
    out.push(("w = \{@debug.to_string(s)}", same(cell("w"), grid_text(s))))
    out.push(
      (
        "w has \{@debug.to_string(s)}",
        grid_do(Contains, [cell("w"), grid_text(s)]),
      ),
    )
  }
  out.push(("w = x", same(cell("w"), cell("x"))))
  out.push(("w has x", grid_do(Contains, [cell("w"), cell("x")])))
  out.push(("b = c", same(cell("b"), cell("c"))))
  out.push(("b", cell("b")))
  out.push(("not b", grid_do(Not, [cell("b")])))
  out.push(("b = true", same(cell("b"), Lit(Bool(true)))))
  out.push(("near = its id", same(cell("near"), IdOf(Line))))
  for all in [[], ["7"], ["7", "7.0"], ["it's", "7"]] {
    let all = all.map(s => @plan.Ast::Lit(Choice(s)))
    let one = grid_do(In, [cell("k"), ..all])
    out.push(("k in \{all.length()}", one))
    out.push(("k not in \{all.length()}", grid_do(Not, [one])))
  }
  let few = grid_do(In, [cell("n"), grid_int(9L), cell("m"), grid_int(10L)])
  out.push(("n in 9, m, 10", few))
  // Absent on either side.
  for
    pair in [
      ("o", "m", @plan.Op::Less),
      ("f", "e", Less),
      ("f", "d", Equal),
      ("v", "u", AtMost),
      ("y", "x", Equal),
      ("y", "x", Contains),
      ("a", "b", Equal),
    ] {
    let (a, b, op) = pair
    let said = "\{a} \{@debug.to_string(op)} \{b}"
    for if_none in [true, false] {
      let one = grid_do(Known(if_none), [
        cell(a),
        grid_do(op, [there(a), cell(b)]),
      ])
      out.push(("\{said}, none \{if_none}", one))
      out.push(("not: \{said}, none \{if_none}", grid_do(Not, [one])))
      let turned = grid_do(Known(if_none), [
        cell(a),
        grid_do(Not, [grid_do(op, [there(a), cell(b)])]),
      ])
      out.push(("\{said} turned around, none \{if_none}", turned))
    }
    out.push(
      (
        "\{said}, or the other",
        grid_do(op, [grid_do(OrElse, [cell(a), cell(b)]), cell(b)]),
      ),
    )
    out.push(("\{a} is none", grid_do(IsNone, [cell(a)])))
  }
  for if_none in [true, false] {
    for inner in [true, false] {
      out.push(
        (
          "o = far.n, none \{if_none} \{inner}",
          grid_do(Known(if_none), [
            cell("o"),
            grid_do(Known(inner), [
              grid_cell("n", by=["far"]),
              grid_do(Equal, [
                there("o"),
                grid_do(There, [grid_cell("n", by=["far"])]),
              ]),
            ]),
          ]),
        ),
      )
    }
  }
  out
}

///|
/// What is walked to, who is calling, what has been erased, and conditions with a name.
fn grid_others() -> Array[(String, @plan.Ast)] {
  let cell = column => grid_cell(column)
  let out : Array[(String, @plan.Ast)] = []
  for by in [["near"], ["near", "near"], ["near", "near", "near"]] {
    let n = grid_cell("n", by~)
    let said = by.join(".")
    out.push((said, n))
    out.push(("\{said} < m", grid_do(Less, [n, cell("m")])))
    out.push(
      (
        "a name at \{said}",
        Held({
          name: "small",
          of: "Grid",
          on: Line,
          at: by.map(via => @plan.Hop::{
            via,
            to: "Grid",
            maybe: false,
            now: false,
          }),
          body: grid_named(),
        }),
      ),
    )
  }
  out.push(
    (
      "a name",
      Held({ name: "small", of: "Grid", on: Line, at: [], body: grid_named(), }),
    ),
  )
  for by in [["far"], ["far", "far"], ["near", "far"], ["far", "near"]] {
    let said = by.join(".")
    for column in ["n", "o", "d", "b", "w", "y", "id"] {
      let x = if column == "id" {
        @plan.Ast::Cell(Line, {
          from: "Grid",
          hops: by.map(via => @plan.Hop::{
            via,
            to: "Grid",
            maybe: via == "far",
            now: false,
          }),
          column: "id",
          ty: Opt(Id("Grid")),
        })
      } else {
        grid_cell(column, by~)
      }
      out.push(("\{said}.\{column}", x))
      out.push(("\{said}.\{column} is none", grid_do(IsNone, [x])))
    }
  }
  for if_erased in [true, false] {
    let one = grid_do(UnlessErased(if_erased), [
      cell("name"),
      grid_do(Equal, [grid_do(Opened, [cell("name")]), cell("x")]),
    ])
    out.push(("name = x, erased \{if_erased}", one))
    out.push(("not: name = x, erased \{if_erased}", grid_do(Not, [one])))
    for if_none in [true, false] {
      let memo = grid_do(Opened, [cell("memo")])
      let one = grid_do(UnlessErased(if_erased), [
        cell("memo"),
        grid_do(Known(if_none), [
          memo,
          grid_do(Contains, [grid_do(There, [memo]), cell("w")]),
        ]),
      ])
      out.push(("memo has w, erased \{if_erased}, none \{if_none}", one))
      out.push(
        (
          "not: memo has w, erased \{if_erased}, none \{if_none}",
          grid_do(Not, [one]),
        ),
      )
    }
  }
  out.push(
    ("name, or else", grid_do(OrErased, [cell("name"), grid_text("it's")])),
  )
  out.push(("memo, or else", grid_do(OrErased, [cell("memo"), cell("y")])))
  let rank : @plan.Ast = Claim("rank", Int)
  out.push(
    (
      "n < the rank he has",
      grid_do(Known(false), [
        rank,
        grid_do(Less, [cell("n"), grid_do(There, [rank])]),
      ]),
    ),
  )
  let word : @plan.Ast = Claim("word", grid_words)
  out.push(
    (
      "w = the word he has",
      grid_do(Known(false), [
        word,
        grid_do(Equal, [cell("w"), grid_do(There, [word])]),
      ]),
    ),
  )
  let missing : @plan.Ast = Claim("missing", Int)
  out.push(("he has none", grid_do(IsNone, [missing])))
  out.push(
    (
      "none he has, yes",
      grid_do(Known(true), [
        missing,
        grid_do(Less, [cell("n"), grid_do(There, [missing])]),
      ]),
    ),
  )
  out.push(("near is he", grid_do(Equal, [cell("near"), MineId])))
  let mine : @plan.Ast = Mine({ from: "Grid", hops: [], column: "m", ty: Int, })
  out.push(("n < his m", grid_do(Less, [cell("n"), mine])))
  out.push(("near counts", IsLive(grid_who(), cell("near"))))
  out.push(
    ("near does not count", grid_do(Not, [IsLive(grid_who(), cell("near"))])),
  )
  out.push(("now", Now))
  out.push(("now, however late", EvenLate("it only waits")))
  // A value that no other way of writing one can tell.
  out.push(
    (
      "z at that very moment",
      grid_do(Equal, [cell("z"), Lit(Of(Time, Int(1000L)))]),
    ),
  )
  out.push(
    (
      "near is that one",
      grid_do(Equal, [cell("near"), Lit(Of(Id("Grid"), Text(grid_id(3))))]),
    ),
  )
  // What becomes of personal data is as personal as it was, and erased where that was.
  let name = cell("name")
  let becomes = grid_do(Inside, [
    name,
    grid_do(If, [
      grid_do(Equal, [grid_do(Opened, [name]), cell("x")]),
      cell("w"),
      grid_do(Opened, [name]),
    ]),
  ])
  out.push(
    ("what a name becomes, or else", grid_do(OrErased, [becomes, cell("y")])),
  )
  for if_erased in [true, false] {
    out.push(
      (
        "what a name becomes = w, erased \{if_erased}",
        grid_do(UnlessErased(if_erased), [
          becomes,
          grid_do(Equal, [grid_do(Opened, [becomes]), cell("w")]),
        ]),
      ),
    )
  }
  let choice = grid_do(If, [cell("b"), cell("d"), cell("e")])
  out.push(("d if b, else e", choice))
  out.push(
    (
      "d if b, else e, < f or 0",
      grid_do(Less, [choice, grid_do(OrElse, [cell("f"), Lit(Decimal(0L, 0))])]),
    ),
  )
  out.push(
    (
      "none if b, else o",
      grid_do(IsNone, [grid_do(If, [cell("b"), Lit(NoValue), cell("o")])]),
    ),
  )
  out
}

///|
fn grid_named() -> @plan.Ast {
  let on = (x : @plan.Ast) => {
    if x is Cell(_, p) {
      @plan.Ast::Cell(Host, p)
    } else {
      x
    }
  }
  grid_do(Or, [
    grid_do(Less, [on(grid_cell("n")), on(grid_cell("n", by=["near"]))]),
    grid_do(Known(false), [
      on(grid_cell("n", by=["far"])),
      grid_do(Equal, [
        grid_do(There, [on(grid_cell("n", by=["far"]))]),
        on(grid_cell("m")),
      ]),
    ]),
    grid_do(Equal, [IdOf(Host), on(grid_cell("near"))]),
  ])
}

///|
fn grid_who() -> @plan.WhoPlan {
  let mine = column => {
    @plan.Ast::Mine({
      from: "Grid",
      hops: [],
      column,
      ty: grid_plan.column(column).unwrap().ty,
    })
  }
  {
    kind: Account,
    name: "somebody",
    of: Some(grid_plan),
    live: [
      { cond: mine("b"), or_refuse: { code: "gone", status: 403, }, },
      {
        cond: grid_do(Less, [grid_int(0L), mine("m")]),
        or_refuse: { code: "low", status: 403, },
      },
    ],
    never_stops: None,
    layer: None,
    only: [],
    waiver: None,
  }
}

///|
/// Conditions put together by chance, the same ones each time. Nothing in them is ever worked out to
/// more than can be kept, so nothing is an error.
fn grid_by_chance(count : Int32) -> Array[(String, @plan.Ast)] {
  let mut seed = 20_251_225
  let pick = (n : Int32) => {
    seed = (seed * 1103515245 + 12345) & 0x7fffffff
    (seed >> 8) % n
  }
  let few = [..grid_comparisons(), ..grid_others()].filter(one => {
    grid_is_yes_or_no(one.1) &&
    !(one.0.has_prefix("d") || one.0.has_prefix("f"))
  })
  fn some(depth : Int32) -> @plan.Ast {
    if depth == 0 {
      return few[pick(few.length())].1
    }
    match pick(7) {
      0 | 1 => grid_do(And, Array::makei(1 + pick(3), _ => some(depth - 1)))
      2 | 3 => grid_do(Or, Array::makei(1 + pick(3), _ => some(depth - 1)))
      4 => grid_do(Not, [some(depth - 1)])
      5 => grid_do(If, [some(depth - 1), some(depth - 1), some(depth - 1)])
      _ => grid_do(Known(pick(2) == 0), [grid_cell("a"), some(depth - 1)])
    }
  }

  Array::makei(count, i => ("by chance \{i}", some(1 + i % 4)))
}

///|
fn grid_is_yes_or_no(x : @plan.Ast) -> Bool {
  match x {
    Apply(
      And
      | Or
      | Not
      | Equal
      | Less
      | AtMost
      | In
      | Contains
      | IsNone
      | Known(_)
      | UnlessErased(_),
      _,
    )
    | IsLive(_, _)
    | Held(_) => true
    _ => false
  }
}

///|
/// Conditions are values too, and two of them can be asked to be the same.
fn grid_conditions_compared() -> Array[(String, @plan.Ast)] {
  let cell = column => grid_cell(column)
  let two = [
    ("n = m", grid_do(Equal, [cell("n"), cell("m")])),
    ("n < m", grid_do(Less, [cell("n"), cell("m")])),
    ("a is none", grid_do(IsNone, [cell("a")])),
    ("k in 7", grid_do(In, [cell("k"), Lit(Choice("7"))])),
    ("w has x", grid_do(Contains, [cell("w"), cell("x")])),
    ("not c", grid_do(Not, [cell("c")])),
    ("b and c", grid_do(And, [cell("b"), cell("c")])),
    ("near counts", IsLive(grid_who(), cell("near"))),
  ]
  let out = []
  for a in two {
    // `some(…)` of a condition is the condition itself.
    out.push(("(\{a.0}) is none", grid_do(IsNone, [a.1])))
    for if_none in [true, false] {
      out.push(
        (
          "(\{a.0}), none \{if_none}",
          grid_do(Known(if_none), [a.1, grid_do(There, [a.1])]),
        ),
      )
    }
    out.push(("(\{a.0}) or else c", grid_do(OrElse, [a.1, cell("c")])))
    out.push(("b = (\{a.0})", grid_do(Equal, [cell("b"), a.1])))
    out.push(("(\{a.0}) = b", grid_do(Equal, [a.1, cell("b")])))
    out.push(("(\{a.0}) = true", grid_do(Equal, [a.1, Lit(Bool(true))])))
    for b in two {
      out.push(("(\{a.0}) = (\{b.0})", grid_do(Equal, [a.1, b.1])))
    }
  }
  out
}

///|
fn grid_all() -> Array[(String, @plan.Ast)] {
  [..grid_sums(), ..grid_comparisons(), ..grid_others(), ..grid_by_chance(400)]
}

///|
fn grid_by_the_smallest() -> Array[(String, @plan.Ast)] {
  ["n", "d", "s"].map(a => {
    (
      "\{a} / the smallest",
      grid_do(Over(HalfEven), [grid_cell(a), grid_int(grid_low), grid_cell(a)]),
    )
  })
}

///|
/// In which order rows come by each of these: as `eval` has it, and as the statement of a page.
async fn Grid::orders(self : Grid) -> Unit {
  let cell = column => grid_cell(column)
  let out = []
  for
    one in [
      ("n", cell("n")),
      ("d", cell("d")),
      ("t", cell("t")),
      ("b", cell("b")),
      ("w", cell("w")),
      ("the id", IdOf(Line)),
      ("near", cell("near")),
      ("k", cell("k")),
      ("y or x", grid_do(OrElse, [cell("y"), cell("x")])),
      ("y or a word", grid_do(OrElse, [cell("y"), grid_text("B")])),
      ("w or x", grid_do(If, [cell("b"), cell("w"), cell("x")])),
      ("a word or w", grid_do(If, [cell("b"), grid_text("B"), cell("w")])),
      (
        "one of two words",
        grid_do(If, [cell("b"), grid_text("a"), grid_text("B")]),
      ),
      ("the name", grid_do(OrErased, [cell("name"), grid_text("~")])),
      ("whether n < m", grid_do(Less, [cell("n"), cell("m")])),
    ] {
    let x = grid_renamed(one.1, self.names)
    let rows = []
    for id, _ in self.rows {
      rows.push((@eval.value(x, GridEyes::{ rows: self.rows, at: id, }), id))
    }
    let mut torn = false
    rows.sort_by((a, b) => {
      let first = @eval.compare(a.0, b.0) catch {
        _ => {
          torn = true
          0
        }
      }
      if first != 0 {
        first
      } else {
        @eval.compare(Text(a.1), Text(b.1)) catch {
          _ => 0
        }
      }
    })
    assert_false(torn)
    let print = Print::new(
      self.bench.engine.env,
      self.bench.engine.tables,
      grid_by,
      10L,
    )
    let entity = self.names.get("Grid").unwrap_or("Grid")
    let line = { at: "r", entity, }
    let s = Scope::new(At(line), line)
    let (sql, binds) = print.finished(
      "SELECT \{id_of("r")} AS i, \{print.key(s, x)} AS k FROM \{@names.table(entity)} r ORDER BY k, i",
    )
    let got = self.bench.engine.env.driver
      .query(sql, binds)
      .map(r => r.get("i").unwrap().as_text().unwrap())
    if got != rows.map(r => r.1) {
      out.push(one.0)
    }
  }
  assert_eq(out, [])
}

///|
/// Words that mean something in SQL, to the kernel, or in what is written about a condition. An
/// application may call its things so.
let grid_words_taken : Array[String] = [
  "record", "source", "target", "self", "old", "new", "host", "event", "was", "after",
  "line", "me", "now", "x", "r", "j1", "t", "k1", "one", "m0", "i", "v", "select",
  "from", "where", "order", "group", "by", "having", "limit", "offset", "union",
  "join", "left", "on", "using", "with", "as", "and", "or", "not", "null", "is",
  "in", "case", "when", "then", "else", "end", "exists", "between", "like", "cast",
  "collate", "distinct", "all", "any", "array", "user", "current_user", "table",
  "column", "index", "primary", "references", "check", "default", "value", "values",
  "key", "rowid", "count", "lower", "coalesce", "excluded", "session", "row", "json_each",
  "interval", "timestamp", "date", "payload", "link", "state", "status", "version",
  "aside", "born",
]

///|
/// Each round gives the entity and all its columns other names, until every word was used.
fn grid_rounds() -> Array[Map[String, String]] {
  let things = [grid_plan.name, ..grid_plan.columns.map(c => c.name)]
  let out = []
  let mut at = 0
  while at < grid_words_taken.length() {
    let names : Map[String, String] = Map([])
    for thing in things {
      names[thing] = grid_words_taken[at % grid_words_taken.length()]
      at += 1
    }
    out.push(names)
  }
  out
}

///|
/// Whether a read can say it as well as `eval`: the others are errors in one of the two.
fn grid_said_by_both(op : @plan.Op) -> Bool {
  match op {
    // What a payload changes and a digest are only worked out where something is written, and what a
    // policy hides only in a read. The days of a time zone are never asked of a database.
    OrKeep
    | Digest(_)
    | OrHidden
    | DateOf
    | WeekdayOf
    | MinuteOfDay
    | MomentOf
    | DaysAfter => false
    Add
    | Sub
    | Times
    | Over(_)
    | Later
    | Since
    | Less
    | AtMost
    | Equal
    | In
    | Contains
    | And
    | Or
    | Not
    | IsNone
    | Known(_)
    | UnlessErased(_)
    | There
    | Opened
    | Inside
    | OrElse
    | OrErased
    | If => true
  }
}

///|
test "every way of writing a condition is among those compared" {
  let ops : Map[String, Unit] = Map([])
  let kinds : Map[String, Unit] = Map([])
  for one in grid_all() {
    one.1.walk(x => {
      match x {
        Apply(op, _) => {
          assert_true(grid_said_by_both(op)) catch {
            _ => abort("no read says \{@debug.to_string(op)}")
          }
          ops[@debug.to_string(op)] = ()
        }
        Cell(_, _) => kinds["cell"] = ()
        IdOf(_) => kinds["id"] = ()
        Mine(_) => kinds["mine"] = ()
        MineId => kinds["my id"] = ()
        Claim(_, _) => kinds["claim"] = ()
        IsLive(_, _) => kinds["counts"] = ()
        Lit(_) => kinds["written"] = ()
        Now => kinds["now"] = ()
        Held(_) => kinds["a name"] = ()
        // Only a query has them, and `eval` raises on each.
        Arg(_, _) | IfGiven(_, _) | Beside(_) => abort("only of a query")
        EvenLate(_) => kinds["now, however late"] = ()
        // Only a dispatch knows them, and a read raises on each.
        Received | Answer(_, _) | Newborn(_) | HowMany(_) =>
          abort("only of a dispatch")
        // No read has it yet.
        Setting(_, _) => abort("a setting")
      }
    })
  }
  // Three ways of rounding, and `Known` and `UnlessErased` with either answer.
  assert_eq(ops.length(), 27)
  assert_eq(kinds.length(), 10)
}

///|
async test "sqlite: what can be worked out in memory is the same in a read" {
  on_grid(g => g.all_same(grid_all()))
}

///|
async test "postgres: what can be worked out in memory is the same in a read" {
  on_grid_postgres("same", g => g.all_same(grid_all()))
}

///|
async test "sqlite: what cannot be worked out in memory is an error in a read" {
  on_grid(g => g.all_refused(grid_all()))
}

///|
async test "postgres: what cannot be worked out in memory is an error in a read" {
  on_grid_postgres("refused", g => g.all_refused(grid_all()))
}

///|
async test "sqlite: a condition that is itself compared or asked for" {
  on_grid(g => g.all_same(grid_conditions_compared()))
}

///|
async test "postgres: a condition that is itself compared or asked for" {
  on_grid_postgres("conditions", g => g.all_same(grid_conditions_compared()))
}

///|
async test "sqlite: a number divided by the smallest there is" {
  on_grid(g => g.all_same(grid_by_the_smallest()))
}

///|
async test "postgres: a number divided by the smallest there is" {
  on_grid_postgres("smallest", g => g.all_same(grid_by_the_smallest()))
}

///|
async test "sqlite: rows come in the order that values have in memory" {
  on_grid(g => g.orders())
}

///|
async test "postgres: rows come in the order that values have in memory" {
  on_grid_postgres("orders", g => g.orders())
}

///|
/// Every round is gone through, and all is told in one error where an
/// answer was another one for the names alone.
async fn names_taken(
  open : async (Int32, Map[String, String], async (Grid) -> Unit) -> Unit,
) -> Unit {
  let out = []
  for i, names in grid_rounds() {
    open(i, names, g => {
      g.all_same([..grid_comparisons(), ..grid_others()])
      g.orders()
    }) catch {
      e => {
        let called = names.iter().map(n => "\{n.0} is \{n.1}").join(", ")
        out.push("\{called}:\n\{e}")
      }
    }
  }
  if !out.is_empty() {
    fail(out.join("\n"))
  }
}

///|
async test "sqlite: a name that means something elsewhere is a name like any other" {
  names_taken((_, names, f) => on_grid(names~, f))
}

///|
async test "postgres: a name that means something elsewhere is a name like any other" {
  names_taken((i, names, f) => on_grid_postgres("names_\{i}", names~, f))
}
