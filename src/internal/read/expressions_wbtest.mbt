// Expressions made up at random over one row. What the database says, what is worked out in memory
// by the engine and what the rules say have to be the same, at the ends of the range too.
//
// Made up here:
// - `Lit` of every kind but `Choice` and `NoValue`; `Now`; `Cell` of the row and of the row above,
//   which there may not be; `Held` of the row itself;
// - `Apply` of `Add`, `Sub`, `Times`, `Over` with each way of rounding, `Later`, `Since`, `Less`,
//   `AtMost`, `Equal`, `In` of what is written there, `Contains`, `And`, `Or`, `Not`, `IsNone`,
//   `Known`, `There`, `UnlessErased`, `Opened`, `OrElse`, `OrErased`, `If`.
//
// Not made up here:
// - `Lit` of `Choice` and `NoValue`, `Cell` of a choice, a state or a reference, `IdOf`, `Mine`,
//   `MineId`, `Claim`, `IsLive`, `Held` said of a row above, `In` of a list of ids. Most of these
//   `made_up_wbtest.mbt` has, in whole queries, and there `eval` is not asked;
// - `Arg`, `IfGiven`, `Beside`, `OrHidden`: only a query has them and `eval` refuses them. They are in
//   `made_up_wbtest.mbt` too;
// - `OrKeep`, `Digest`: no read has them;
// - personal data that is computed and may be of nobody (`Opt(Personal(_))`): in
//   `made_up_wbtest.mbt` and `desks_wbtest.mbt`.

///|
pub struct Slip {
  a : @m.Field[Slip, Int64, @m.Mutable]
  b : @m.Field[Slip, Int64, @m.Mutable]
  n : @m.Field[Slip, Int64?, @m.Mutable]
  d2 : @m.Field[Slip, @m.Decimal, @m.Mutable]
  d4 : @m.Field[Slip, @m.Decimal, @m.Mutable]
  d1 : @m.Field[Slip, @m.Decimal?, @m.Mutable]
  s : @m.Field[Slip, String, @m.Mutable]
  u : @m.Field[Slip, String?, @m.Mutable]
  f : @m.Field[Slip, Bool, @m.Mutable]
  w : @m.Field[Slip, @m.Time, @m.Mutable]
  k : @m.Field[Slip, @m.Span, @m.Mutable]
  p : @m.Field[Slip, @m.Personal[String], @m.Mutable]
  q : @m.Field[Slip, @m.Personal[String?], @m.Mutable]
  of : @m.Field[Slip, @m.Id[User], @m.Link]
  up : @m.Field[Slip, @m.Id[Slip]?, @m.Link]
}

///|
let slip_name : @m.Name[Slip] = @m.name("Slip")

///|
let slip_pen : @m.Pen[Slip] = @m.pen(slip_name, c => {
  let of = c.refers("of", user.name)
  {
    a: c.mutable("a", @m.int),
    b: c.mutable("b", @m.int),
    n: c.mutable("n", @m.opt(@m.int)),
    d2: c.mutable("d2", @m.decimal(18, 2)),
    d4: c.mutable("d4", @m.decimal(18, 4)),
    d1: c.mutable("d1", @m.opt(@m.decimal(18, 1))),
    s: c.mutable("s", said()),
    u: c.mutable("u", @m.opt(said())),
    f: c.mutable("f", @m.bool),
    w: c.mutable("w", @m.time),
    k: c.mutable("k", @m.span),
    p: c.held_by(c.mutable("p", @m.personal(word())), of),
    q: c.held_by(c.mutable("q", @m.personal(@m.opt(word()))), of),
    of,
    up: c.refers_opt("up", slip_name),
  }
})

///|
let slip : @m.Entity[Slip] = slip_pen.entity()

///|
/// What an expression of each type may be made of, besides what every one may.
priv struct Leaves {
  z : Rnd
  row : @plan.Row
  ints : Array[@plan.Ast]
  decimals : Array[@plan.Ast]
  texts : Array[@plan.Ast]
}

///|
let to_up : @plan.Hop = { via: "up", to: "Slip", maybe: true, now: false, }

///|
/// A column of the row, by its name.
fn Leaves::col(self : Leaves, column : String, up~ : Bool = false) -> @plan.Ast {
  let ty = slip_program.entity("Slip").unwrap().column(column).unwrap().ty
  let ty : @plan.TypePlan = if up && !ty.nullable() { Opt(ty) } else { ty }
  Cell(self.row, {
    from: "Slip",
    hops: if up {
      [to_up]
    } else {
      []
    },
    column,
    ty,
  })
}

///|
/// Numbers at both ends of the range, around zero and in between.
fn some_int(z : Rnd) -> Int64 {
  if z.one(60) {
    z.next(9).to_int64() - 4L
  } else {
    z.pick([
      9223372036854775807L,
      -9223372036854775807L - 1L,
      9223372036854775806L,
      -9223372036854775807L,
      4611686018427387904L,
      -4611686018427387904L,
      3037000500L,
      -3037000500L,
      922337203685477580L,
      922337203685477581L,
    ])
  }
}

///|
let most_of_18 : Int64 = 999999999999999999L

///|
/// Fits into 18 digits.
fn some_decimal(z : Rnd) -> Int64 {
  z.pick([
    0L,
    1L,
    -1L,
    5L,
    10L,
    15L,
    50L,
    100L,
    150L,
    1500L,
    15000L,
    -150L,
    -15000L,
    most_of_18,
    -most_of_18,
    92233720368547758L,
  ])
}

///|
fn some_text(z : Rnd) -> String {
  z.pick([
    "", "a", "A", "b", "B", "é", "É", "ab", "aB", "O'k", "%", "_", "\\", "a\nb",
    "\u{1F600}", "\u{FB01}", "İ", "z",
  ])
}

///|
fn Leaves::int(self : Leaves, deep : Int32) -> @plan.Ast {
  let z = self.z
  if deep == 0 || z.one(25) {
    if !self.ints.is_empty() && z.one(50) {
      return z.pick(self.ints)
    }
    return match z.next(4) {
      0 => Lit(Int(some_int(z)))
      1 => self.col("a")
      2 => self.col("b")
      _ => Apply(OrElse, [self.col("n"), Lit(Int(some_int(z)))])
    }
  }
  let next = deep - 1
  match z.next(8) {
    0 | 1 => Apply(Add, [self.int(next), self.int(next)])
    2 => Apply(Sub, [self.int(next), self.int(next)])
    3 => Apply(Times, [self.int(next), self.int(next)])
    4 | 5 =>
      Apply(Over(z.pick([Down, Up, HalfEven])), [
        self.int(next),
        self.int(next),
        self.int(next),
      ])
    6 => Apply(OrElse, [self.col("n", up=z.one(50)), self.int(next)])
    _ => Apply(If, [self.bool(next), self.int(next), self.int(next)])
  }
}

///|
fn Leaves::decimal(self : Leaves, deep : Int32) -> @plan.Ast {
  let z = self.z
  if deep == 0 || z.one(25) {
    if !self.decimals.is_empty() && z.one(50) {
      return z.pick(self.decimals)
    }
    return match z.next(4) {
      0 => Lit(Decimal(some_decimal(z), z.next(5)))
      1 => self.col("d2")
      2 => self.col("d4")
      _ => Apply(OrElse, [self.col("d1"), self.col("d2")])
    }
  }
  let next = deep - 1
  match z.next(7) {
    0 | 1 => Apply(Add, [self.decimal(next), self.decimal(next)])
    2 => Apply(Sub, [self.decimal(next), self.decimal(next)])
    3 => Apply(Times, [self.decimal(next), self.int(next)])
    4 =>
      Apply(Over(z.pick([Down, Up, HalfEven])), [
        self.decimal(next),
        self.int(next),
        self.decimal(next),
      ])
    5 =>
      Apply(OrElse, [
        self.col(z.pick(["d1", "d2", "d4"]), up=true),
        self.decimal(next),
      ])
    _ => Apply(If, [self.bool(next), self.decimal(next), self.decimal(next)])
  }
}

///|
fn Leaves::text(self : Leaves, deep : Int32) -> @plan.Ast {
  let z = self.z
  if deep == 0 || z.one(35) {
    if !self.texts.is_empty() && z.one(50) {
      return z.pick(self.texts)
    }
    return match z.next(3) {
      0 => Lit(Text(some_text(z)))
      1 => self.col("s")
      _ => Apply(OrElse, [self.col("u"), self.col("s")])
    }
  }
  let next = deep - 1
  match z.next(3) {
    0 => Apply(OrElse, [self.col("u", up=z.one(50)), self.text(next)])
    1 => Apply(OrErased, [self.col("p"), self.text(next)])
    _ => Apply(If, [self.bool(next), self.text(next), self.text(next)])
  }
}

///|
fn Leaves::time(self : Leaves, deep : Int32) -> @plan.Ast {
  let z = self.z
  if deep == 0 || z.one(35) {
    return match z.next(5) {
      0 => Now
      1 => Lit(Forever)
      _ => self.col("w")
    }
  }
  let next = deep - 1
  match z.next(3) {
    0 => Apply(If, [self.bool(next), self.time(next), self.time(next)])
    _ => Apply(Later, [self.time(next), self.span(next)])
  }
}

///|
fn Leaves::span(self : Leaves, deep : Int32) -> @plan.Ast {
  let z = self.z
  if deep == 0 || z.one(50) {
    return if z.one(50) { Lit(Span(some_int(z))) } else { self.col("k") }
  }
  Apply(Since, [self.time(deep - 1), self.time(deep - 1)])
}

///|
fn Leaves::bool(self : Leaves, deep : Int32) -> @plan.Ast {
  let z = self.z
  let deep = @cmp.maximum(deep - 1, 0)
  if z.one(45) && deep > 0 {
    return match z.next(3) {
      0 => Apply(And, [self.bool(deep), self.bool(deep)])
      1 => Apply(Or, [self.bool(deep), self.bool(deep), self.bool(deep)])
      _ => Apply(Not, [self.bool(deep)])
    }
  }
  let two = (z.pick([Equal, Less, AtMost]) : @plan.Op)
  match z.next(16) {
    0 | 1 => Apply(two, [self.int(deep), self.int(deep)])
    2 | 3 | 4 => Apply(two, [self.decimal(deep), self.decimal(deep)])
    5 => Apply(two, [self.time(deep), self.time(deep)])
    6 => Apply(two, [self.span(deep), self.span(deep)])
    7 => Apply(Equal, [self.text(deep), self.text(deep)])
    8 => Apply(Contains, [self.text(deep), self.text(deep)])
    9 => Apply(In, [self.int(deep), self.int(0), self.int(0), self.int(0)])
    10 => Apply(In, [self.decimal(deep), self.decimal(0), self.decimal(0)])
    11 => {
      let up = z.one(50)
      match z.next(3) {
        0 => {
          let n = self.col("n", up~)
          let ints = [..self.ints, Apply(There, [n])]
          Apply(Known(z.one(50)), [n, { ..self, ints, }.bool(deep)])
        }
        1 => {
          let d = self.col("d1", up~)
          let decimals = [..self.decimals, Apply(There, [d])]
          Apply(Known(z.one(50)), [d, { ..self, decimals, }.bool(deep)])
        }
        _ => {
          let u = self.col("u", up~)
          let texts = [..self.texts, Apply(There, [u])]
          Apply(Known(z.one(50)), [u, { ..self, texts, }.bool(deep)])
        }
      }
    }
    12 => {
      let p = self.col("p")
      let texts = [..self.texts, Apply(Opened, [p])]
      Apply(UnlessErased(z.one(50)), [p, { ..self, texts, }.bool(deep)])
    }
    13 => {
      // Of the row above, which there may not be; and it may be erased.
      let p = self.col("p", up=true)
      let there : @plan.Ast = Apply(There, [p])
      let texts = [..self.texts, Apply(Opened, [there])]
      Apply(Known(z.one(50)), [
        p,
        Apply(UnlessErased(z.one(50)), [there, { ..self, texts, }.bool(deep)]),
      ])
    }
    14 => {
      let q = self.col("q")
      let opened : @plan.Ast = Apply(Opened, [q])
      let texts = [..self.texts, Apply(There, [opened])]
      Apply(UnlessErased(z.one(50)), [
        q,
        z.pick([
          Apply(IsNone, [opened]),
          Apply(Known(z.one(50)), [opened, { ..self, texts, }.bool(deep)]),
        ]),
      ])
    }
    _ =>
      z.pick([
        self.col("f"),
        Apply(IsNone, [self.col("n", up=z.one(50))]),
        Apply(IsNone, [self.col("p", up=true)]),
      ])
  }
}

///|
fn Leaves::any(self : Leaves) -> (@plan.Ast, @plan.TypePlan) {
  let deep = self.z.next(4) + 1
  match self.z.next(10) {
    0 | 1 => (self.int(deep), Int)
    2 | 3 => {
      let x = self.decimal(deep)
      (x, Decimal(18, @eval.scale(x).unwrap()))
    }
    4 => (self.text(deep), Text(0, 200))
    5 => (self.time(deep), Time)
    6 => (self.span(deep), Span)
    7 if self.row is Line => {
      // The same by a name.
      let body = { ..self, row: Host, }.bool(deep)
      (Held({ name: "of_it", of: "Slip", on: Line, at: [], body, }), Bool)
    }
    _ => (self.bool(deep), Bool)
  }
}

///|
/// What the engine sees of a row when it works something out in memory.
priv struct Seeing(Eye)

///|
fn Seeing::told(self : Seeing, x : @plan.Ast) -> @plan.Value raise @eval.Short {
  self.0.value(x) catch {
    Refused(why) | Nonsense(why) => raise Wrong(why)
  }
}

///|
impl @eval.View for Seeing with fn id(self, row) {
  guard self.told(IdOf(row)) is Text(id) else { raise Wrong("no such row") }
  id
}

///|
impl @eval.View for Seeing with fn cell(self, row, path) {
  self.told(Cell(row, path))
}

///|
impl @eval.View for Seeing with fn my_id(_) {
  raise Wrong("nobody")
}

///|
impl @eval.View for Seeing with fn mine(_, _) {
  raise Wrong("nobody")
}

///|
impl @eval.View for Seeing with fn claim(_, _) {
  raise Wrong("nobody")
}

///|
impl @eval.View for Seeing with fn is_live(_, _, _) {
  raise Wrong("nobody")
}

///|
impl @eval.View for Seeing with fn now(self) {
  self.0.world.now
}

///|
impl @eval.View for Seeing with fn digest(_, _, _) {
  raise Wrong("no digest")
}

///|
impl @eval.View for Seeing with fn received(_) {
  raise Wrong("no event")
}

///|
impl @eval.View for Seeing with fn setting(_, _) {
  raise Wrong("no setting")
}

///|
impl @eval.View for Seeing with fn answer(_, _) {
  raise Wrong("no answer")
}

///|
impl @eval.View for Seeing with fn newborn(_, _) {
  false
}

///|
impl @eval.View for Seeing with fn how_many(_, _) {
  raise Wrong("nobody has counted")
}

///|
/// Short enough to be read.
fn brief(x : @plan.Ast) -> String {
  match x {
    Lit(v) => "\{@debug.to_string(v)}"
    Cell(_, path) => path.text()
    Apply(op, parts) =>
      "\{@debug.to_string(op)}(\{parts.map(brief).join(", ")})"
    Held(h) => "held \{brief(h.body)}"
    x => @debug.to_string(x)
  }
}

///|
/// Whether a number is too large anywhere in it, though it may not be asked for.
fn Eye::too_large_somewhere(self : Eye, x : @plan.Ast) -> Bool {
  let mut found = false
  let look = (eye : Eye, x : @plan.Ast) => {
    x.walk(y => {
      ignore(eye.value(y)) catch {
        Nonsense("too large") => found = true
        _ => ()
      }
    })
  }
  look(self, x)
  if x is Held(h) {
    let host = self.world.follow(self.line, h.at) catch { _ => nowhere }
    look({ ..self, host, }, h.body)
  }
  found
}

///|
/// Whether not all of it is always asked for.
fn may_leave_out(x : @plan.Ast) -> Bool {
  let mut found = false
  x.walk(y => {
    if y
      is Apply(
        And
        | Or
        | If
        | In
        | Known(_)
        | UnlessErased(_)
        | OrElse
        | OrErased
        | Over(_),
        _,
      ) {
      found = true
    }
  })
  found
}

///|
fn slips(z : Rnd, program : @plan.Program) -> World {
  let rows : Map[String, Map[String, @plan.Cells]] = Map([])
  for e in program.entities {
    rows[e.name] = Map([])
  }
  for x in users {
    rows["User"][x] = {
      "name": Text(x),
      "life": Text("on"),
      "vip": Bool(true),
      "phone": Text(x),
      "bio": Text(x),
    }
  }
  let int = () => @plan.Value::Int(some_int(z))
  let decimal = () => @plan.Value::Int(some_decimal(z))
  let text = () => @plan.Value::Text(some_text(z))
  let maybe = (v : () -> @plan.Value) => {
    if z.one(40) {
      @plan.Value::Null
    } else {
      v()
    }
  }
  for i in 0..<12 {
    let gone = z.one(30)
    rows["Slip"]["l\{i}"] = {
      "a": int(),
      "b": int(),
      "n": maybe(int),
      "d2": decimal(),
      "d4": decimal(),
      "d1": maybe(decimal),
      "s": text(),
      "u": maybe(text),
      "f": Bool(z.one(50)),
      "w": z.pick([Int(0L), Int(5L), Int(9223372036854775807L), int()]),
      "k": int(),
      "p": if gone {
        Gone
      } else {
        text()
      },
      "q": if gone {
        Gone
      } else {
        maybe(text)
      },
      "of": Text(z.pick(users)),
      "up": if i == 0 || z.one(40) {
        Null
      } else {
        Text("l\{z.next(i)}")
      },
    }
  }
  { program, rows, erasing: [{ kind: "User", id: "ann", }], now: 7L, }
}

///|
async fn Trying::expressions(self : Trying, z : Rnd, count : Int32) -> Unit {
  let world = slips(z, self.env.program)
  self.fill(world)
  let by = @m.not_signed_in.plan(cap)
  for _ in 0..<count {
    let (x, ty) = Leaves::{ z, row: Line, ints: [], decimals: [], texts: [], }.any()
    let id = "l\{z.next(12)}"
    let eye : Eye = {
      world,
      by,
      me: nowhere,
      line: { entity: "Slip", id: Some(id), },
      host: nowhere,
      beside: [],
      args: {},
      sees: _ => false,
    }
    let tell = (v : @plan.Value) => @debug.to_string(v)
    let want = outcome_by_row(() => eye.value(x), tell)
    let in_memory = tell(@eval.value(x, Seeing(eye))) catch {
      Wrong(why) => "broken: \{why}"
      NotRead(_, _) => "a row that is not there"
    }
    let got = outcome(
      () => {
        let print = Print::new(self.env, self.tables, by, world.now)
        let s = Scope::new(Nobody, { at: "r", entity: "Slip", })
        let shown = print.show(s, x)
        let from = from_where(print.from("Slip"), "r", s.joins, [
          "\{id_of("r")} = \{print.bind("row", Id("Slip"), Text(id))}",
        ])
        let (text, binds) = print.finished("SELECT \{shown} AS v \{from}")
        let rows = self.env.driver.query(text, binds) catch {
          e => raise self.tables.stop_of(e)
        }
        self.tables.value(ty, rows[0].get("v").unwrap())
      },
      tell,
    )
    let what = "\{brief(x)} of \{id}: \{world.rows["Slip"][id].iter().map(c => "\{c.0} \{@debug.to_string(c.1)}").collect().join(", ")}"
    let wrong = (s : String) => s.has_prefix("broken")
    // In memory it is left out what the rules leave out; a database may ask for all of it.
    if wrong(want) != wrong(in_memory) || (!wrong(want) && want != in_memory) {
      self.wrong.push(
        "\{what}\n  in memory: \{in_memory}\n  the rules: \{want}",
      )
    }
    let large = eye.too_large_somewhere(x)
    let same = if wrong(want) {
      wrong(got) || (large && may_leave_out(x))
    } else {
      want == got || (large && wrong(got))
    }
    if !same {
      self.wrong.push(
        "\{what}\n  the database: \{got}\n  the rules:    \{want}",
      )
    }
    self.saw(
      if wrong(want) {
        "too large"
      } else if large {
        "too large where nobody asks"
      } else if ty is Bool {
        "yes or no"
      } else {
        "a value"
      },
    )
    if self.wrong.length() > 3 {
      break
    }
  }
}

///|
let slip_program : @plan.Program = {
  ..@plan.Program::empty(),
  entities: @m.module_("slips", [user.part(), slip.part()]).plan(cap).parts.filter_map(p => {
      if p is Entity(e, _) {
        Some(e)
      } else {
        None
      }
    },
  ),
}

///|
async fn expressions(bench : @trial.Bench) -> Unit {
  let it = trying(bench)
  let z : Rnd = { s: 71UL, }
  for _ in 0..<10 {
    it.expressions(z, 200)
  }
  it.end()
  for
    what in ["a value", "yes or no", "too large", "too large where nobody asks"] {
    if it.came.get(what).unwrap_or(0) < 50 {
      fail("\{what} came \{it.came.get(what).unwrap_or(0)} times")
    }
  }
}

///|
async test "expressions" {
  @trial.on_sqlite(slip_program, Map([]), expressions)
}

///|
async test "expressions, on PostgreSQL" {
  @trial.on_postgres("read_expressions", url => {
    let bench = @trial.Bench::postgres(
      url~,
      schema="axiom_test_expressions",
      slip_program,
      Map([]),
    )
    expressions(bench)
    bench.close()
  })
}
