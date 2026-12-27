///|
/// Rows by their ids, each with the columns it has. A path that was not told as needed raises.
priv struct Rows {
  rows : Map[String, Map[String, @plan.Value]]
  /// Which row each word stands for.
  at : Array[(@plan.Row, String)]
  me : String?
  told : Array[(@plan.Row, Array[@plan.Hop])]
  told_mine : Array[Array[@plan.Hop]]
}

///|
fn Rows::walk(self : Rows, from : String, path : @plan.Path) -> @plan.Value {
  let mut at = self.rows[from]
  for hop in path.hops {
    match at[hop.via] {
      Text(id) => at = self.rows[id]
      _ => return Null
    }
  }
  at[path.column]
}

///|
impl View for Rows with fn id(self, row) {
  match self.at.iter().find_first(x => x.0 == row) {
    Some((_, id)) => id
    None => raise NotRead(row, [])
  }
}

///|
impl View for Rows with fn cell(self, row, path) {
  let from = View::id(self, row)
  guard path.hops is [] || self.told.contains((row, path.hops)) else {
    raise NotRead(row, path.hops)
  }
  self.walk(from, path)
}

///|
impl View for Rows with fn my_id(self) {
  guard self.me is Some(id) else { raise Wrong("nobody") }
  id
}

///|
impl View for Rows with fn mine(self, path) {
  guard path.hops is [] || self.told_mine.contains(path.hops) else {
    raise Wrong("not told as needed")
  }
  self.walk(View::my_id(self), path)
}

///|
impl View for Rows with fn claim(_self, name) {
  if name == "shop" {
    Text("s1")
  } else {
    Null
  }
}

///|
impl View for Rows with fn is_live(self, who, id) {
  for term in who.counted_by() {
    let there = { ..self, me: Some(id), told_mine: needed_mine(term.cond), }
    if !holds(term.cond, there) {
      return false
    }
  }
  true
}

///|
impl View for Rows with fn now(_self) {
  1000L
}

///|
impl View for Rows with fn digest(_self, key, text) {
  "\{key}:\{text}"
}

///|
impl View for Rows with fn received(_self) {
  900L
}

///|
impl View for Rows with fn setting(_self, name) {
  raise Wrong(name)
}

///|
impl View for Rows with fn answer(_self, name) {
  raise Wrong(name)
}

///|
impl View for Rows with fn newborn(_self, row) {
  row is Event
}

///|
impl View for Rows with fn how_many(_self, set) {
  raise Wrong(set.entity)
}

///|
fn hop(via : String, to : String, maybe~ : Bool = false) -> @plan.Hop {
  { via, to, maybe, now: false, }
}

///|
fn path(
  column : String,
  ty : @plan.TypePlan,
  hops~ : Array[@plan.Hop] = [],
) -> @plan.Path {
  { from: "", hops, column, ty, }
}

///|
fn sample() -> Map[String, Map[String, @plan.Value]] {
  Map([
    (
      "o1",
      Map([
        ("two", Int(1250L)),
        ("four", Int(125000L)),
        ("fine", Int(125001L)),
        ("none", Null),
        ("gone", Gone),
        ("name", Text("Äb Cd")),
        ("buyer", Text("u1")),
        ("agent", Null),
        ("edit", One(Map([("to", Int(3L))]))),
        ("keep", One(Map([]))),
      ]),
    ),
    (
      "u1",
      Map([("name", Text("Ann")), ("team", Text("t1")), ("on", Bool(true))]),
    ),
    (
      "u2",
      Map([("name", Text("Bo")), ("team", Text("t2")), ("on", Bool(true))]),
    ),
    ("t1", Map([("open", Bool(true))])),
    ("t2", Map([("open", Bool(false))])),
  ])
}

///|
fn view_of(x : @plan.Ast) -> &View {
  Rows::{
    rows: sample(),
    at: [(Host, "o1"), (Event, "u2")],
    me: Some("u1"),
    told: needed(x),
    told_mine: needed_mine(x),
  }
}

///|
fn ask(x : @plan.Ast) -> @plan.Value raise Short {
  value(x, view_of(x))
}

///|
fn wrong(x : @plan.Ast) -> Bool {
  try ask(x) catch {
    Wrong(_) => true
    NotRead(_, _) => false
  } noraise {
    _ => false
  }
}

///|
fn host(column : String, ty : @plan.TypePlan) -> @plan.Ast {
  Cell(Host, path(column, ty))
}

///|
fn int(n : Int64) -> @plan.Ast {
  Lit(Int(n))
}

///|
let top : Int64 = 9223372036854775807L

///|
let bottom : Int64 = -9223372036854775808L

///|
test "decimals of different scales are the same number written differently" {
  let two = host("two", Decimal(12, 2))
  let four = host("four", Decimal(12, 4))
  let fine = host("fine", Decimal(12, 4))
  @debug.assert_eq(ask(Apply(Equal, [two, four])), Bool(true))
  @debug.assert_eq(ask(Apply(Equal, [four, two])), Bool(true))
  @debug.assert_eq(ask(Apply(Equal, [two, fine])), Bool(false))
  @debug.assert_eq(ask(Apply(Less, [two, fine])), Bool(true))
  @debug.assert_eq(ask(Apply(Less, [fine, two])), Bool(false))
  @debug.assert_eq(ask(Apply(AtMost, [four, two])), Bool(true))
  @debug.assert_eq(ask(Apply(In, [two, Lit(Decimal(125L, 1))])), Bool(true))
  @debug.assert_eq(ask(Apply(Add, [two, fine])), Int(250001L))
  @debug.assert_eq(ask(Apply(Sub, [fine, two])), Int(1L))
  let either : @plan.Ast = Apply(If, [Lit(Bool(true)), two, fine])
  @debug.assert_eq(ask(either), Int(125000L))
  @debug.assert_eq(scale(either), Some(4))
  @debug.assert_eq(
    ask(Apply(OrElse, [host("none", Opt(Decimal(12, 4))), two])),
    Int(125000L),
  )
  @debug.assert_eq(
    ask(
      Apply(OrErased, [
        host("gone", Personal(Decimal(12, 4), on_record=false)),
        two,
      ]),
    ),
    Int(125000L),
  )
  @debug.assert_eq(
    ask(Apply(OrKeep, [host("edit", Edit(Decimal(12, 1))), two])),
    Int(30L),
  )
  @debug.assert_eq(
    ask(Apply(OrKeep, [host("keep", Edit(Decimal(12, 4))), two])),
    Int(125000L),
  )
  // 12.50 over 4 is 3.125: rounded to two digits, whatever the other value has.
  @debug.assert_eq(
    ask(Apply(Over(Down), [two, int(4L), Lit(Decimal(0L, 4))])),
    Int(31200L),
  )
  @debug.assert_eq(
    ask(Apply(Over(Down), [two, int(0L), Lit(Decimal(5L, 4))])),
    Int(5L),
  )
}

///|
test "a decimal gets the digits of its column, and none is lost" {
  let go = (x : @plan.Ast, ty : @plan.TypePlan) => {
    let r : Result[@plan.Value, Short] = Ok(value_for(x, ty, view_of(x))) catch {
      e => Err(e)
    }
    r
  }
  let two = host("two", Decimal(12, 2))
  @debug.assert_eq(go(two, Decimal(12, 4)), Ok(Int(125000L)))
  @debug.assert_eq(go(two, Opt(Decimal(12, 1))), Ok(Int(125L)))
  assert_true(go(two, Decimal(12, 0)) is Err(Wrong(_)))
  @debug.assert_eq(go(two, Decimal(12, 2)), Ok(Int(1250L)))
  @debug.assert_eq(
    go(host("none", Opt(Decimal(12, 2))), Opt(Decimal(12, 4))),
    Ok(Null),
  )
  @debug.assert_eq(go(int(7L), Int), Ok(Int(7L)))
}

///|
test "a result beyond the largest number is an error, not another number" {
  for
    x in [
      @plan.Ast::Apply(Add, [int(top), int(1L)]),
      Apply(Add, [int(bottom), int(-1L)]),
      Apply(Sub, [int(bottom), int(1L)]),
      Apply(Sub, [int(0L), int(bottom)]),
      Apply(Times, [int(top), int(2L)]),
      Apply(Times, [int(4294967296L), int(4294967296L)]),
      Apply(Times, [int(-1L), int(bottom)]),
      Apply(Times, [int(bottom), int(-1L)]),
      Apply(Over(Down), [int(bottom), int(-1L), int(0L)]),
      Apply(Later, [int(bottom), int(-1L)]),
      Apply(Equal, [Lit(Decimal(top, 0)), Lit(Decimal(1L, 2))]),
    ] {
    assert_true(wrong(x))
  }
  @debug.assert_eq(ask(Apply(Add, [int(top), int(-1L)])), Int(top - 1L))
  @debug.assert_eq(ask(Apply(Sub, [int(-1L), int(bottom)])), Int(top))
  @debug.assert_eq(ask(Apply(Times, [int(bottom), int(1L)])), Int(bottom))
  @debug.assert_eq(
    ask(Apply(Over(HalfEven), [int(top), int(bottom), int(0L)])),
    Int(-1L),
  )
}

///|
test "for ever stays for ever" {
  let forever : @plan.Ast = Lit(Forever)
  let at = (n : Int64) => @plan.Ast::Lit(Span(n))
  @debug.assert_eq(ask(Apply(Later, [forever, at(-5L)])), Int(top))
  @debug.assert_eq(ask(Apply(Later, [Now, at(top)])), Int(top))
  @debug.assert_eq(ask(Apply(Later, [Now, at(5L)])), Int(1005L))
  // A moment before 1970 is a number below zero.
  @debug.assert_eq(ask(Apply(Since, [forever, int(-5L)])), Int(top))
  @debug.assert_eq(ask(Apply(Since, [Now, int(-5L)])), Int(1005L))
}

///|
test "rounding, on both sides of zero" {
  let over = (a : Int64, n : Int64, way : @plan.Round) => {
    ask(Apply(Over(way), [int(a), int(n), int(99L)]))
  }
  for
    c in [
      (5L, 2L, 2L, 3L, 2L),
      (7L, 2L, 3L, 4L, 4L),
      (-5L, 2L, -3L, -2L, -2L),
      (-7L, 2L, -4L, -3L, -4L),
      (5L, -2L, -3L, -2L, -2L),
      (-7L, -2L, 3L, 4L, 4L),
      (1L, 3L, 0L, 1L, 0L),
      (-2L, 3L, -1L, 0L, -1L),
      (4L, 3L, 1L, 2L, 1L),
      (6L, 3L, 2L, 2L, 2L),
      (6L, 0L, 99L, 99L, 99L),
    ] {
    let (a, n, down, up, even) = c
    @debug.assert_eq(over(a, n, Down), Int(down))
    @debug.assert_eq(over(a, n, Up), Int(up))
    @debug.assert_eq(over(a, n, HalfEven), Int(even))
  }
}

///|
test "text that is contained, and what has no value" {
  let name = host("name", Text(0, 99))
  let has = (s : String) => ask(Apply(Contains, [name, Lit(Text(s))]))
  @debug.assert_eq(has("B C"), Bool(true))
  @debug.assert_eq(has("Ä"), Bool(true))
  // Only A to Z: to one of the databases the other letters have no small form.
  @debug.assert_eq(has("ä"), Bool(false))
  @debug.assert_eq(has("bd"), Bool(false))
  let none = host("none", Opt(Int))
  let gone = host("gone", Personal(Int, on_record=false))
  for op in [@plan.Op::Equal, Less, AtMost] {
    assert_true(wrong(Apply(op, [none, int(1L)])))
    assert_true(wrong(Apply(op, [int(1L), gone])))
  }
  assert_true(wrong(Apply(Equal, [none, none])))
  assert_true(wrong(Apply(Digest("k"), [gone])))
  assert_true(wrong(Apply(Not, [])))
  @debug.assert_eq(ask(Apply(Digest("k"), [name])), Text("k:Äb Cd"))
  assert_false(holds(none, view_of(none)))
  assert_false(holds(gone, view_of(gone)))
  @debug.assert_eq(ask(Claim("shop", Text(0, 9))), Text("s1"))
  @debug.assert_eq(ask(Apply(IsNone, [Claim("other", Text(0, 9))])), Bool(true))
}

///|
/// `open` of the team of whoever is asked about.
fn counted(layer? : @plan.LayerPlan) -> @plan.WhoPlan {
  {
    kind: Account,
    name: "counted",
    of: Some({ name: "User", columns: [], projects: None, }),
    live: [
      {
        cond: Mine(path("open", Bool, hops=[hop("team", "Team")])),
        or_refuse: { code: "closed", },
      },
    ],
    never_stops: None,
    layer,
    only: [],
    waiver: None,
  }
}

///|
test "a condition with a name is about the row it is said of" {
  let named : @plan.Ast = Cell(Host, path("name", Text(0, 99)))
  let is_ann : @plan.Ast = Apply(Equal, [named, Lit(Text("Ann"))])
  let said = (on : @plan.Row, at : Array[@plan.Hop], body : @plan.Ast) => {
    @plan.Ast::Held({ name: "c", of: "User", on, at, body, })
  }
  let buyer = hop("buyer", "User")
  @debug.assert_eq(ask(said(Host, [buyer], is_ann)), Bool(true))
  @debug.assert_eq(ask(said(Event, [], is_ann)), Bool(false))
  @debug.assert_eq(ask(said(Event, [], named)), Text("Bo"))
  @debug.assert_eq(ask(said(Host, [buyer], IdOf(Host))), Text("u1"))
  @debug.assert_eq(ask(said(Event, [], IdOf(Host))), Text("u2"))
  @debug.assert_eq(ask(said(Host, [buyer], IdOf(Event))), Text("u2"))
  @debug.assert_eq(
    ask(said(Host, [buyer], Cell(Event, path("name", Text(0, 99))))),
    Text("Bo"),
  )
  // One within the other, and the caller, who is the same everywhere.
  let open : @plan.Ast = Cell(Host, path("open", Bool))
  @debug.assert_eq(
    ask(said(Host, [buyer], said(Host, [hop("team", "Team")], open))),
    Bool(true),
  )
  @debug.assert_eq(
    ask(said(Host, [buyer], Apply(Equal, [IdOf(Host), MineId]))),
    Bool(true),
  )
  @debug.assert_eq(
    ask(said(Host, [hop("agent", "User", maybe=true)], Apply(IsNone, [named]))),
    Bool(true),
  )
  assert_true(wrong(said(Host, [hop("agent", "User", maybe=true)], IdOf(Host))))
}

///|
test "whether somebody still counts" {
  let who = counted()
  @debug.assert_eq(
    ask(IsLive(who, Cell(Host, path("buyer", Id("User"))))),
    Bool(true),
  )
  @debug.assert_eq(ask(IsLive(who, IdOf(Event))), Bool(false))
  @debug.assert_eq(ask(IsLive(who, MineId)), Bool(true))
}

///|
test "which rows an expression needs" {
  let team = hop("team", "Team")
  let buyer = hop("buyer", "User")
  let agent = hop("agent", "User", maybe=true)
  let name = (hops : Array[@plan.Hop]) => {
    @plan.Ast::Cell(Host, path("name", Text(0, 99), hops~))
  }
  @debug.assert_eq(needed(name([])), [])
  // Every row on the way, each once, and both sides of a choice.
  @debug.assert_eq(
    needed(Apply(If, [Lit(Bool(true)), name([buyer, team]), name([agent])])),
    [(Host, [buyer]), (Host, [agent]), (Host, [buyer, team])],
  )
  @debug.assert_eq(needed(Apply(And, [name([buyer]), name([buyer])])), [
    (Host, [buyer]),
  ])
  let mine : @plan.Ast = Mine(path("open", Bool, hops=[team]))
  @debug.assert_eq(needed(mine), [])
  @debug.assert_eq(needed_mine(mine), [[team]])
  // The rows `is_live` asks of, told from where the id is had.
  let of = (id : @plan.Ast) => @plan.Ast::IsLive(counted(), id)
  let ref_ = (column : String, ty : @plan.TypePlan) => {
    @plan.Ast::Cell(Host, path(column, ty))
  }
  @debug.assert_eq(needed(of(ref_("buyer", Id("User")))), [
    (Host, [buyer]),
    (Host, [buyer, team]),
  ])
  @debug.assert_eq(needed(of(IdOf(Event))), [(Event, [team])])
  @debug.assert_eq(needed_mine(of(MineId)), [[team]])
  @debug.assert_eq(
    needed(
      of(
        Apply(OrElse, [
          ref_("agent", Opt(Id("User"))),
          ref_("buyer", Id("User")),
        ]),
      ),
    ),
    [
      (Host, [agent]),
      (Host, [buyer]),
      (Host, [agent, team]),
      (Host, [buyer, team]),
    ],
  )
  // Of one who acts for another, the other too.
  let staff = hop("user", "User")
  let who = {
    ..counted(layer={ through: path("user", Id("User")), as_: counted(), }),
    name: "staff",
  }
  @debug.assert_eq(needed(IsLive(who, IdOf(Event))), [
    (Event, [team]),
    (Event, [staff]),
    (Event, [staff, team]),
  ])
  // In a condition with a name from the row it is said of.
  @debug.assert_eq(
    needed(
      Held({
        name: "c",
        of: "User",
        on: Event,
        at: [buyer],
        body: of(IdOf(Host)),
      }),
    ),
    [(Event, [buyer]), (Event, [buyer, team])],
  )
}

///|
test "the order of values" {
  let texts = ["", "A", "AB", "a", "é", "\u{FF5E}", "\u{1F600}"]
  for i, a in texts {
    for j, b in texts {
      @debug.assert_eq(compare(Text(a), Text(b)).compare(0), i.compare(j))
    }
  }
  assert_true(compare(Null, Int(bottom)) < 0)
  assert_true(compare(Text(""), Null) > 0)
  @debug.assert_eq(compare(Null, Null), 0)
  assert_true(compare(Int(2L), Int(10L)) < 0)
  assert_true(compare(Bool(false), Bool(true)) < 0)
  let mixed : Result[Int32, Short] = Ok(compare(Int(1L), Text("1"))) catch {
    e => Err(e)
  }
  assert_true(mixed is Err(Wrong(_)))
}
