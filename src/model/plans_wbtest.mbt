// Each function of an expression, a handle and a declaration, with what it is planned as written out:
// two parts in the wrong order, or a row taken for another, are seen here and nowhere else.

///|
priv struct Kiosk {
  open : Field[Kiosk, Bool, Mutable]
  boss : Field[Kiosk, Points[Kiosk]?, Mutable]
  parent : Field[Kiosk, Id[Kiosk]?, Link]
  owner : Field[Kiosk, Id[Kiosk], Link]
  tag : Field[Kiosk, String?, Kept]
}

///|
let kiosk_name : Name[Kiosk] = name("Kiosk")

///|
let kiosk : Entity[Kiosk] = entity(kiosk_name, c => {
  open: c.mutable("open", bool),
  boss: c.mutable("boss", opt(points_to(kiosk_name, why="for now"))),
  parent: c.refers_opt("parent", kiosk_name),
  owner: c.refers("owner", kiosk_name),
  tag: c.kept(
    "tag",
    opt(not_personal(text(least=0, most=9), why="a tag")),
    starts=None,
  ),
})

///|
fn[T] value(name : String) -> Expr[Kiosk, Plain, T] {
  { ast: at(name), }
}

///|
/// A part of an expression that is only known by its name.
fn at(name : String) -> @plan.Ast {
  Cell(Host, { from: "Kiosk", hops: [], column: name, ty: Int, })
}

///|
fn open_at(hops : Array[@plan.Hop]) -> @plan.Path {
  { from: "Kiosk", hops, column: "open", ty: Bool, }
}

///|
fn step(via : String, maybe~ : Bool = false, now~ : Bool = false) -> @plan.Hop {
  { via, to: "Kiosk", maybe, now, }
}

///|
fn[H, V, T] Expr::planned(
  self : Expr[H, V, T],
  wanted : @plan.Ast,
) -> Unit raise {
  assert_eq(self.ast, wanted)
}

///|
test "a value written into a declaration" {
  let int_ : Expr[Kiosk, Plain, Int64] = lit(3L)
  int_.planned(Lit(Int(3L)))
  let text_ : Expr[Kiosk, Plain, String] = lit("a")
  text_.planned(Lit(Text("a")))
  let bool_ : Expr[Kiosk, Plain, Bool] = lit(true)
  bool_.planned(Lit(Bool(true)))
  let span_ : Expr[Kiosk, Plain, Span] = lit(days(1L))
  span_.planned(Lit(Span(86_400_000L)))
  let decimal_ : Expr[Kiosk, Plain, Decimal] = lit(units(125L, scale=2))
  decimal_.planned(Lit(Decimal(125L, 2)))
  let time_ : Expr[Kiosk, Plain, Time] = forever()
  time_.planned(Lit(Forever))
  let none_ : Expr[Kiosk, Plain, Int64?] = none()
  none_.planned(Lit(NoValue))
  some(int_).planned(Lit(Int(3L)))
  let choice_ : Expr[Kiosk, Plain, Light] = named(Green)
  choice_.planned(Lit(Choice("green")))
}

///|
priv enum Light {
  Red
  Green
}

///|
impl Choice for Light with fn text(self) {
  match self {
    Red => "red"
    Green => "green"
  }
}

///|
test "what is reckoned" {
  let a : Expr[Kiosk, Plain, Int64] = value("a")
  let b : Expr[Kiosk, Plain, Int64] = value("b")
  let c : Expr[Kiosk, Plain, Int64] = value("c")
  (a + b).planned(Apply(Add, [at("a"), at("b")]))
  (a - b).planned(Apply(Sub, [at("a"), at("b")]))
  a.times(b).planned(Apply(Times, [at("a"), at("b")]))
  a
  .over(b, round=Down, if_zero=c)
  .planned(Apply(Over(Down), [at("a"), at("b"), at("c")]))
  a
  .over(b, round=Up, if_zero=c)
  .planned(Apply(Over(Up), [at("a"), at("b"), at("c")]))
  let from : Expr[Kiosk, Plain, Time] = value("a")
  let until : Expr[Kiosk, Plain, Time] = value("b")
  from.plus(value("c")).planned(Apply(Later, [at("a"), at("c")]))
  // From the second to the first.
  until.since(from).planned(Apply(Since, [at("b"), at("a")]))
}

///|
test "what is compared" {
  let a : Expr[Kiosk, Plain, Int64] = value("a")
  let b : Expr[Kiosk, Plain, Int64] = value("b")
  a.less(b).planned(Apply(Less, [at("a"), at("b")]))
  a.more(b).planned(Apply(Less, [at("b"), at("a")]))
  a.at_most(b).planned(Apply(AtMost, [at("a"), at("b")]))
  a.at_least(b).planned(Apply(AtMost, [at("b"), at("a")]))
  a.equals(b).planned(Apply(Equal, [at("a"), at("b")]))
  let light : Expr[Kiosk, Plain, Light] = value("a")
  light.same_choice(value("b")).planned(Apply(Equal, [at("a"), at("b")]))
  light
  .among([Green, Red])
  .planned(Apply(In, [at("a"), Lit(Choice("green")), Lit(Choice("red"))]))
  let text_ : Expr[Kiosk, Plain, String] = value("a")
  text_.contains(value("b")).planned(Apply(Contains, [at("a"), at("b")]))
  let row : Expr[Kiosk, Plain, Id[Kiosk]] = value("a")
  row.pointer().planned(at("a"))
  row.pointer().points_at(value("b")).planned(Apply(Equal, [at("a"), at("b")]))
}

///|
test "what holds" {
  let a : Expr[Kiosk, Plain, Bool] = value("a")
  let b : Expr[Kiosk, Plain, Bool] = value("b")
  a.negate().planned(Apply(Not, [at("a")]))
  (a & b).planned(Apply(And, [at("a"), at("b")]))
  (a | b).planned(Apply(Or, [at("a"), at("b")]))
  let n : Expr[Kiosk, Plain, Int64] = value("n")
  choose(a, n, value("m")).planned(Apply(If, [at("a"), at("n"), at("m")]))
}

///|
test "what is not there, and what was erased" {
  let maybe : Expr[Kiosk, Plain, Int64?] = value("a")
  let b : Expr[Kiosk, Plain, Int64] = value("b")
  maybe.is_none().planned(Apply(IsNone, [at("a")]))
  maybe.or(b).planned(Apply(OrElse, [at("a"), at("b")]))
  for answer in [true, false] {
    maybe
    .known(x => x.less(b), if_none=answer)
    .planned(
      Apply(Known(answer), [
        at("a"),
        Apply(Less, [Apply(There, [at("a")]), at("b")]),
      ]),
    )
  }
  let his : Expr[Kiosk, Plain, Personal[Int64]] = value("a")
  his.or_erased(b).planned(Apply(OrErased, [at("a"), at("b")]))
  for answer in [true, false] {
    his
    .unless_erased(x => x.less(b), if_erased=answer)
    .planned(
      Apply(UnlessErased(answer), [
        at("a"),
        Apply(Less, [Apply(Opened, [at("a")]), at("b")]),
      ]),
    )
  }
  let change : Expr[Kiosk, Plain, Edit[Int64]] = value("a")
  change.or_keep(b).planned(Apply(OrKeep, [at("a"), at("b")]))
  let phone : Expr[Kiosk, Plain, Personal[String]] = value("a")
  phone.digest(digest_key("k")).planned(Apply(Digest("k"), [at("a")]))
}

///|
test "each handle asks its own row" {
  let f = kiosk.f
  let here = open_at([])
  let host : Host[Kiosk, Plain] = { unit: (), }
  host[f.open].planned(Cell(Host, here))
  host.id().planned(IdOf(Host))
  host.now().planned(Now)
  let raw : Raw[Kiosk, Plain] = { unit: (), }
  raw[f.open].planned(Cell(Host, here))
  raw.id().planned(IdOf(Host))
  let event : Event[Seat, Kiosk] = { unit: (), }
  event[f.open].planned(Cell(Event, here))
  event.was(f.open).planned(Cell(Was, here))
  event.id().planned(IdOf(Event))
  let after : After[Kiosk, Plain] = { unit: (), }
  after[f.open].planned(Cell(After, here))
  let line : Line[Kiosk, Reader] = { unit: (), }
  line[f.open].planned(Cell(Line, here))
  line.id().planned(IdOf(Line))
  line.now().planned(Now)
  let me : Me[Plain, Kiosk] = { unit: (), }
  let mine : Expr[Seat, Plain, Bool] = me[f.open]
  mine.planned(Mine(here))
  let my_now : Expr[Seat, Plain, Time] = me.now()
  my_now.planned(Now)
  let my_id : Expr[Seat, Plain, Id[Kiosk]] = me.id()
  my_id.planned(MineId)
}

///|
test "a condition with a name is said of the row and of the way it is asked for" {
  let f = kiosk.f
  let is_open = condition("is_open", of=kiosk, s => s[f.open])
  let held = (on : @plan.Row, at : Array[@plan.Hop]) => {
    @plan.Ast::Held({
      name: "is_open",
      of: "Kiosk",
      on,
      at,
      body: Cell(Host, open_at([])),
    })
  }
  let host : Host[Kiosk, Plain] = { unit: (), }
  let line : Line[Kiosk, Reader] = { unit: (), }
  host.holds(is_open).planned(held(Host, []))
  line.holds(is_open).planned(held(Line, []))
  host.holds_at(f.owner, is_open).planned(held(Host, [step("owner")]))
  line
  .holds_at(f.owner.then(f.owner), is_open)
  .planned(held(Line, [step("owner"), step("owner")]))
}

///|
test "each way of walking keeps what it may meet" {
  let f = kiosk.f
  let ways = [
    f.owner.then(f.open).path().hops,
    f.parent.maybe_then(f.open).path().hops,
    f.parent.maybe_then_opt(f.tag).path().hops,
    f.boss.now_then(f.open).path().hops,
    f.owner.then(f.parent.maybe_then(f.open)).path().hops,
    f.owner.then(f.parent).present().path().hops,
    f.owner.then(f.boss).written_once().path().hops,
  ]
  assert_eq(ways, [
    [step("owner")],
    [step("parent", maybe=true)],
    [step("parent", maybe=true)],
    [step("boss", maybe=true, now=true)],
    [step("owner"), step("parent", maybe=true)],
    [step("owner")],
    [step("owner")],
  ])
  // Where a step may lead to nobody the value may be absent, and once at most.
  assert_eq(f.owner.then(f.open).path().ty, Bool)
  assert_eq(f.parent.maybe_then(f.open).path().ty, Opt(Bool))
  assert_eq(f.boss.now_then(f.open).path().ty, Opt(Bool))
  assert_eq(f.parent.maybe_then_opt(f.tag).path().ty, f.tag.path().ty)
  assert_eq(f.parent.present().path().ty, Id("Kiosk"))
}

///|
test "each way to declare a column says how it gets its value" {
  let hows : Array[@plan.How] = []
  let owners : Array[Array[@plan.OwnerPlan]] = []
  let x : Entity[Unit] = entity(name("X"), c => {
    ignore(c.col("a", int))
    ignore(c.refers("b", kiosk_name))
    ignore(c.refers_opt("c", kiosk_name))
    ignore(c.mutable("d", int))
    ignore(c.kept("e", int, starts=1L))
    ignore(c.derived("f", int))
    ignore(c.caller("g", kiosk_name))
    ignore(c.may_caller("h", kiosk_name))
    let phone = c.held_by_itself(c.col("i", personal(text(least=0, most=9))))
    ignore(c.tail("j", of=phone, keep=2))
  })
  for c in x.plan.columns {
    hows.push(c.how)
    owners.push(c.owners)
  }
  assert_eq(hows, [
    Fixed,
    Link,
    Link,
    Mutable,
    Kept(Ok(Int(1L))),
    Derived,
    Caller("Kiosk"),
    Caller("Kiosk"),
    Fixed,
    Tail("i", 2),
  ])
  assert_eq(x.plan.columns.map(c => c.ty.nullable()), [
    false, false, true, false, false, false, false, true, false, false,
  ])
  assert_eq(owners[8], [
    {
      path: { from: "X", hops: [], column: "id", ty: Id("X"), },
      to: "X",
      shared: false,
      once: false,
    },
  ])
}

///|
test "whose it is, who may see it too and whether that is written once are kept apart" {
  let x : Entity[Unit] = entity(name("X"), c => {
    let phone = c.col("phone", personal(text(least=0, most=9)))
    let by = c.caller("by", kiosk_name)
    let to = c.mutable("to", opt(points_to(kiosk_name, why="told once")))
    ignore(
      c.shared_with(c.shared_with(c.held_by(phone, by), by), to.written_once()),
    )
  })
  guard x.plan.column("phone") is Some(phone) else { fail("no phone") }
  assert_eq(phone.owners.map(o => (o.path.column, o.to, o.shared, o.once)), [
    ("by", "Kiosk", false, false),
    ("by", "Kiosk", true, false),
    ("to", "Kiosk", true, true),
  ])
}

///|
test "a claim, and whether somebody else still counts" {
  let me : Me[Plain, Kiosk] = { unit: (), }
  let shown : Expr[Kiosk, Plain, Int64?] = me.claim(claim("shown", int))
  shown.planned(Claim("shown", Int))
  let keeper = callers("keeper", of=kiosk, never_stops="a machine")
  let counts : Expr[Kiosk, Plain, Bool] = keeper.is_live(value("a"))
  counts.planned(IsLive(keeper.plan, at("a")))
}
