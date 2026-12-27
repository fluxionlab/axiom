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
  { ast: column_at(name), }
}

///|
/// A part of an expression that is only known by its name.
fn column_at(name : String) -> @plan.Ast {
  Cell(Host, { from: "Kiosk", hops: [], column: name, ty: Int, })
}

///|
fn open_at(hops : Array[@plan.Hop]) -> @plan.Path {
  { from: "Kiosk", hops, column: "open", ty: Bool, }
}

///|
fn hop(via : String, maybe~ : Bool = false, now~ : Bool = false) -> @plan.Hop {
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
test "a list with nothing in it, and JSON" {
  let none : Expr[Kiosk, Plain, Array[String]] = empty()
  none.planned(Lit(Empty))
  let fixed : Json = { "a": [1, null] }
  let given : Expr[Kiosk, Plain, Json] = lit(fixed)
  given.planned(Lit(Of(Json, Text("{\"a\":[1,null]}"))))
  // Told when the application is opened.
  let wrong : Expr[Kiosk, Plain, Json] = lit(Json::number(@double.not_a_number))
  wrong.planned(
    Lit(
      @plan.Lit::no_json(
        wanted="JSON without NaN and infinity",
        looks="\"NaN\"",
      ),
    ),
  )
}

///|
test "what is reckoned" {
  let a : Expr[Kiosk, Plain, Int64] = value("a")
  let b : Expr[Kiosk, Plain, Int64] = value("b")
  let c : Expr[Kiosk, Plain, Int64] = value("c")
  (a + b).planned(Apply(Add, [column_at("a"), column_at("b")]))
  (a - b).planned(Apply(Sub, [column_at("a"), column_at("b")]))
  a.times(b).planned(Apply(Times, [column_at("a"), column_at("b")]))
  a
  .over(b, round=Down, if_zero=c)
  .planned(Apply(Over(Down), [column_at("a"), column_at("b"), column_at("c")]))
  a
  .over(b, round=Up, if_zero=c)
  .planned(Apply(Over(Up), [column_at("a"), column_at("b"), column_at("c")]))
  let from : Expr[Kiosk, Plain, Time] = value("a")
  let until : Expr[Kiosk, Plain, Time] = value("b")
  from.plus(value("c")).planned(Apply(Later, [column_at("a"), column_at("c")]))
  // From the second to the first.
  until.since(from).planned(Apply(Since, [column_at("b"), column_at("a")]))
}

///|
test "what is compared" {
  let a : Expr[Kiosk, Plain, Int64] = value("a")
  let b : Expr[Kiosk, Plain, Int64] = value("b")
  a.less(b).planned(Apply(Less, [column_at("a"), column_at("b")]))
  a.more(b).planned(Apply(Less, [column_at("b"), column_at("a")]))
  a.at_most(b).planned(Apply(AtMost, [column_at("a"), column_at("b")]))
  a.at_least(b).planned(Apply(AtMost, [column_at("b"), column_at("a")]))
  a.equals(b).planned(Apply(Equal, [column_at("a"), column_at("b")]))
  let light : Expr[Kiosk, Plain, Light] = value("a")
  light
  .same_choice(value("b"))
  .planned(Apply(Equal, [column_at("a"), column_at("b")]))
  light
  .among([Green, Red])
  .planned(
    Apply(In, [column_at("a"), Lit(Choice("green")), Lit(Choice("red"))]),
  )
  let text_ : Expr[Kiosk, Plain, String] = value("a")
  text_
  .contains(value("b"))
  .planned(Apply(Contains, [column_at("a"), column_at("b")]))
  let row : Expr[Kiosk, Plain, Id[Kiosk]] = value("a")
  row.pointer().planned(column_at("a"))
  row
  .pointer()
  .points_at(value("b"))
  .planned(Apply(Equal, [column_at("a"), column_at("b")]))
}

///|
test "what holds" {
  let a : Expr[Kiosk, Plain, Bool] = value("a")
  let b : Expr[Kiosk, Plain, Bool] = value("b")
  a.negate().planned(Apply(Not, [column_at("a")]))
  (a & b).planned(Apply(And, [column_at("a"), column_at("b")]))
  (a | b).planned(Apply(Or, [column_at("a"), column_at("b")]))
  let n : Expr[Kiosk, Plain, Int64] = value("n")
  choose(a, n, value("m")).planned(
    Apply(If, [column_at("a"), column_at("n"), column_at("m")]),
  )
}

///|
test "what is not there, and what was erased" {
  let maybe : Expr[Kiosk, Plain, Int64?] = value("a")
  let b : Expr[Kiosk, Plain, Int64] = value("b")
  maybe.is_none().planned(Apply(IsNone, [column_at("a")]))
  maybe.or(b).planned(Apply(OrElse, [column_at("a"), column_at("b")]))
  for answer in [true, false] {
    maybe
    .known(x => x.less(b), if_none=answer)
    .planned(
      Apply(Known(answer), [
        column_at("a"),
        Apply(Less, [Apply(There, [column_at("a")]), column_at("b")]),
      ]),
    )
  }
  let his : Expr[Kiosk, Plain, Personal[Int64]] = value("a")
  his.or_erased(b).planned(Apply(OrErased, [column_at("a"), column_at("b")]))
  for answer in [true, false] {
    his
    .unless_erased(x => x.less(b), if_erased=answer)
    .planned(
      Apply(UnlessErased(answer), [
        column_at("a"),
        Apply(Less, [Apply(Opened, [column_at("a")]), column_at("b")]),
      ]),
    )
  }
  let change : Expr[Kiosk, Plain, Edit[Int64]] = value("a")
  change.or_keep(b).planned(Apply(OrKeep, [column_at("a"), column_at("b")]))
  let phone : Expr[Kiosk, Plain, Personal[String]] = value("a")
  let k = digest_key("k")
  phone.digest(k).planned(Apply(Digest("k"), [column_at("a")]))
  let code : Expr[Kiosk, Plain, Secret[String]?] = value("a")
  code.digest_opt(k).planned(Apply(Digest("k"), [column_at("a")]))
  // It is changed where it is, and what asks for it is told that it may be erased.
  let opened : @plan.Ast = Apply(Opened, [column_at("a")])
  his
  .inside(x => x + b)
  .planned(
    Apply(Inside, [column_at("a"), Apply(Add, [opened, column_at("b")])]),
  )
  phone.inside(x => some(x)).planned(Apply(Inside, [column_at("a"), opened]))
  let nobody : Expr[Kiosk, Plain, Personal[String?]] = none().as_personal()
  nobody.planned(Lit(NoValue))
  let id : Expr[Kiosk, Plain, Id[Kiosk]?] = value("a")
  id.pointer_opt().planned(column_at("a"))
}

///|
test "what a digest is made of" {
  let text : (Personal[String]) -> String = p => {
    match p {
      Known(s) => s
      Erased => "erased"
    }
  }
  assert_eq(text(Digested::hidden(Personal::of("a"))), "a")
  assert_eq(text(Digested::hidden(Secret::of("a"))), "a")
  assert_eq(text(Digested::hidden(Personal::of(Secret::of("a")))), "a")
  assert_eq(
    text(Digested::hidden((Personal::Erased : Personal[String]))),
    "erased",
  )
  let maybe : (Personal[String?]) -> String = p => {
    match p {
      Known(Some(s)) => s
      Known(None) => "none"
      Erased => "erased"
    }
  }
  assert_eq(maybe(DigestedOpt::hidden_opt(Personal::of(Some("a")))), "a")
  assert_eq(
    maybe(DigestedOpt::hidden_opt(Personal::of((None : Secret[String]?)))),
    "none",
  )
  assert_eq(
    maybe(DigestedOpt::hidden_opt((Personal::Erased : Personal[String?]))),
    "erased",
  )
  assert_eq(maybe(DigestedOpt::hidden_opt(Some(Secret::of("a")))), "a")
  assert_eq(maybe(DigestedOpt::hidden_opt((None : Secret[String]?))), "none")
  assert_eq(
    maybe(DigestedOpt::hidden_opt(Some((Personal::Erased : Personal[String])))),
    "erased",
  )
}

///|
test "each handle asks its own row" {
  let f = kiosk.f
  let here = open_at([])
  let host : Host[Kiosk, Plain] = { unit: (), }
  host[f.open].planned(Cell(Host, here))
  host.id().planned(IdOf(Host))
  host.now().planned(Now)
  let raw : Raw[Kiosk, Plain] = { row: Line, }
  raw[f.open].planned(Cell(Line, here))
  raw.id().planned(IdOf(Line))
  let coming : Raw[Kiosk, Plain] = { row: Host, }
  coming[f.open].planned(Cell(Host, here))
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
  host.holds_at(f.owner, is_open).planned(held(Host, [hop("owner")]))
  line
  .holds_at(f.owner.then(f.owner), is_open)
  .planned(held(Line, [hop("owner"), hop("owner")]))
}

///|
test "each way of walking keeps what it may meet" {
  let f = kiosk.f
  let ways = [
    f.owner.then(f.open).path().hops,
    f.parent.maybe_then(f.open).path().hops,
    f.parent.maybe_then_opt(f.tag).path().hops,
    f.boss.maybe_now_then(f.open).path().hops,
    f.owner.then(f.parent.maybe_then(f.open)).path().hops,
    f.owner.then(f.parent).present().path().hops,
    f.owner.then(f.boss).written_once().path().hops,
  ]
  assert_eq(ways, [
    [hop("owner")],
    [hop("parent", maybe=true)],
    [hop("parent", maybe=true)],
    [hop("boss", maybe=true, now=true)],
    [hop("owner"), hop("parent", maybe=true)],
    [hop("owner")],
    [hop("owner")],
  ])
  // Where a step may lead to nobody the value may be absent, and once at most.
  assert_eq(f.owner.then(f.open).path().ty, Bool)
  assert_eq(f.parent.maybe_then(f.open).path().ty, Opt(Bool))
  assert_eq(f.boss.maybe_now_then(f.open).path().ty, Opt(Bool))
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
    ignore(c.held_by_itself(c.col("i", personal(text(least=0, most=9)))))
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
  ])
  assert_eq(x.plan.columns.map(c => c.ty.nullable()), [
    false, false, true, false, false, false, false, true, false,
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
test "whose an item of an answer is: whom it names itself, whom the row names that was sent for, or that row" {
  let c : Columns[Unit] = Columns::new("Ask")
  let answer : Receipt[Kiosk, Unit] = { host: kiosk, columns: c, }
  let phone = personal(text(least=0, most=9))
  let some : Group[Unit] = group("some", g => ignore(g.col("phone", phone)))
  // One that is called id is still what the answer says.
  let who = answer.refers("id", kiosk_name)
  ignore(answer.held_by(answer.col("a", phone), who))
  ignore(answer.held_by(answer.col("b", phone), who.then(kiosk.f.owner)))
  ignore(answer.held_by_host(answer.col("c", phone), kiosk.f.owner))
  ignore(answer.held_by_itself(answer.col("d", phone)))
  ignore(answer.group("e", some).held_by(who))
  ignore(answer.group("f", some).held_by_itself())
  ignore(answer.group_held_by_host(answer.group("g", some), kiosk.f.owner))
  let told = c.columns.filter_map(c => {
    guard c.owners is [o] else { return None }
    let through = o.path.hops.map(h => "\{h.via}.").join("")
    Some("\{c.name}: \{o.path.from}.\{through}\{o.path.column} is a \{o.to}")
  })
  inspect(
    told.join("\n"),
    content=(
      #|a: Ask.id is a Kiosk
      #|b: Ask.id.owner is a Kiosk
      #|c: Kiosk.owner is a Kiosk
      #|d: Kiosk.id is a Kiosk
      #|e_phone: Ask.id is a Kiosk
      #|f_phone: Kiosk.id is a Kiosk
      #|g_phone: Kiosk.owner is a Kiosk
    ),
  )
}

///|
test "a claim, and whether somebody else still counts" {
  let me : Me[Plain, Kiosk] = { unit: (), }
  let shown : Expr[Kiosk, Plain, Int64?] = me.claim(claim("shown", int))
  shown.planned(Claim("shown", Int))
  let keeper = callers("keeper", of=kiosk, never_stops="a machine")
  let counts : Expr[Kiosk, Plain, Bool] = keeper.is_live(value("a"))
  counts.planned(IsLive(keeper.plan, column_at("a")))
}

///|
#warnings("-unused_field")
priv struct Pick {
  one : Field[Pick, Id[Kiosk], Told]
  other : Field[Pick, Id[Kiosk], Told]
  code : Field[Pick, String, Told]
}

///|
/// What an item of a payload is planned as, `whose` it has to be being asked of a kiosk.
fn[K] picked(
  whose : (Asks[Pick, Kiosk], Field[Pick, Id[Kiosk], Told]) -> Whose[
    Pick,
    Kiosk,
    Kiosk,
    K,
  ],
) -> @plan.WhosePlan raise {
  let i : Asks[Pick, Kiosk] = Asks::new("Pick")
  let other = i.arg_id("other", kiosk_name, anyones())
  ignore(i.arg_id("one", kiosk_name, whose(i, other)))
  guard i.takes is [_, { name: "one", whose: Some(whose), .. }] else {
    fail("two items, each with whose it is")
  }
  whose
}

///|
test "a row of another table has a number of its own" {
  let f = kiosk.f
  let line : Line[Kiosk, Reader] = { unit: (), }
  let is_open = condition("is_open", of=kiosk, s => s[f.open])
  let has = (row : Int32, cond : @plan.Ast) => {
    @plan.Ast::Beside({
      asked: There,
      entity: "Kiosk",
      used: Some(kiosk.plan),
      number: row,
      under: None,
      at: None,
      where_: cond,
    })
  }
  let beside = (n : Int32) => @plan.Row::Beside(n)
  line.has(kiosk, x => x[f.open]).planned(has(0, Cell(beside(0), open_at([]))))
  line
  .has(kiosk, x => x.id().equals(line.id()))
  .planned(has(0, Apply(Equal, [IdOf(beside(0)), IdOf(Line)])))
  let held = (at : Array[@plan.Hop]) => {
    @plan.Ast::Held({
      name: "is_open",
      of: "Kiosk",
      on: beside(0),
      at,
      body: Cell(Host, open_at([])),
    })
  }
  line.has(kiosk, x => x.holds(is_open)).planned(has(0, held([])))
  line
  .has(kiosk, x => x.holds_at(f.owner, is_open))
  .planned(has(0, held([hop("owner")])))
  // One inside another: the outer one is not taken for the inner.
  line
  .has(kiosk, x => line.has(kiosk, y => y.id().equals(x.id())) & x[f.open])
  .planned(
    has(
      1,
      Apply(And, [
        has(0, Apply(Equal, [IdOf(beside(0)), IdOf(beside(1))])),
        Cell(beside(1), open_at([])),
      ]),
    ),
  )
  // Two next to each other may share a number: neither is in the other.
  (line.has(kiosk, x => x[f.open]) & line.has(kiosk, x => x[f.open])).planned(
    Apply(And, [
      has(0, Cell(beside(0), open_at([]))),
      has(0, Cell(beside(0), open_at([]))),
    ]),
  )
}

///|
test "whose a row is, as it was chosen and in the order it was written" {
  let f = kiosk.f
  let his = (k : Line[Kiosk, Reader], me : Me[Reader, Kiosk]) => {
    k[f.owner].equals(me.id())
  }
  let is_his = @plan.Ast::Apply(Equal, [Cell(Line, f.owner.path()), MineId])
  let none : @plan.WhosePlan = {
    to: "Kiosk",
    by: Anyones,
    also: [],
    on_its_own: None,
  }
  assert_eq(picked((_, _) => anyones()), none)
  assert_eq(picked((_, _) => mine(his)), {
    ..none,
    by: His([("mine", is_his)]),
  })
  let there = (row : Int32, how : @plan.Ast) => {
    @plan.Ast::Beside({
      asked: There,
      entity: "Kiosk",
      used: None,
      number: row,
      under: None,
      at: None,
      where_: Apply(And, [
        Apply(Equal, [IdOf(Beside(row)), Arg("other", Id("Kiosk"))]),
        how,
      ]),
    })
  }
  assert_eq(
    picked((_, other) => {
      anyones()
      .fits(other, (k, x) => k[f.owner].equals(x.id()))
      .never_mine(his)
      .on_its_own(why="a try")
    }),
    {
      ..none,
      also: [
        Fits(
          "other",
          there(0, Apply(Equal, [Cell(Line, f.owner.path()), IdOf(Beside(0))])),
        ),
        Never(is_his),
      ],
      on_its_own: Some("a try"),
    },
  )
  // Inside `fits` another row can be asked for.
  assert_eq(
    picked((_, other) => {
      anyones().fits(other, (k, x) => k.has(kiosk, y => y.id().equals(x.id())))
    }).also,
    [
      Fits(
        "other",
        there(
          1,
          Beside({
            asked: There,
            entity: "Kiosk",
            used: Some(kiosk.plan),
            number: 0,
            under: None,
            at: None,
            where_: Apply(Equal, [IdOf(Beside(0)), IdOf(Beside(1))]),
          }),
        ),
      ),
    ],
  )
}

///|
priv enum Tie {
  Owned
  Run
}

///|
impl Choice for Tie with fn text(self) {
  match self {
    Owned => "owned"
    Run => "run"
  }
}

///|
test "each item of a payload as it was declared" {
  let i : Asks[Pick, Kiosk] = Asks::new("Pick")
  let ways = () => {
    mine_by([
      (Tie::Owned, (k, me) => k[kiosk.f.owner].equals(me.id())),
      (Run, (k, me) => k.id().equals(me.id())),
    ])
  }
  let gone = refusal("gone")
  let one = i.arg_id("one", kiosk_name, ways())
  let maybe = i.arg_id_opt("maybe", kiosk_name, anyones())
  let some = i.arg_ids("some", kiosk_name, anyones())
  let again = i.arg_ids("again", kiosk_name, anyones(), may_repeat=true)
  let row = i.arg_row("row", kiosk_name, missing=gone, on_its_own="a try")
  let n = i.arg("n", int)
  assert_eq(one.kept.unwrap().options.map(p => Choice::text(p)), [
    "owned", "run",
  ])
  assert_eq(
    [one.name, maybe.name, some.name, again.name, row.name, n.name],
    i.takes.map(x => x.name),
  )
  let any : @plan.WhosePlan = {
    to: "Kiosk",
    by: Anyones,
    also: [],
    on_its_own: None,
  }
  let his : @plan.WhosePlan = {
    ..any,
    by: His([
      ("owned", Apply(Equal, [Cell(Line, kiosk.f.owner.path()), MineId])),
      ("run", Apply(Equal, [IdOf(Line), MineId])),
    ]),
  }
  let item = (
    name : String,
    ty : @plan.TypePlan,
    whose : @plan.WhosePlan?,
    repeats : Bool,
  ) => @plan.ItemPlan::{
    name,
    ty,
    whose,
    repeats,
    missing: None,
    seen: false,
    only_noted: false,
    holder: None,
    owners: [],
  }
  assert_eq(i.takes, [
    item("one", Id("Kiosk"), Some(his), false),
    item("maybe", Opt(Id("Kiosk")), Some(any), false),
    item("some", List(Id("Kiosk")), Some(any), false),
    item("again", List(Id("Kiosk")), Some(any), true),
    {
      ..item(
        "row",
        Id("Kiosk"),
        Some({ ..any, on_its_own: Some("a try"), }),
        false,
      ),
      missing: Some(gone.plan),
    },
    item("n", Int, None, false),
  ])
}

///|
test "a code is a column of the row and an item of the payload" {
  let tag : Field[Kiosk, String, Fixed] = {
    of: "Kiosk",
    hops: [],
    name: "pin",
    ty: not_personal(text(least=0, most=9), why="a tag"),
    kept: None,
    once: false,
  }
  let i : Asks[Pick, Kiosk] = Asks::new("Pick")
  let code : Field[Pick, String, Told] = i.arg(
    "code",
    not_personal(text(least=0, most=9), why="a tag"),
  )
  let whose : Whose[Pick, Kiosk, Kiosk, Told] = by_code(tag, code)
  assert_eq(whose.by, Code(tag.path(), "code", code.ty.plan))
}

///|
test "a record is made and read as its items" {
  let line : Record[Pick] = record(anyone, i => {
    one: i.arg_id("one", kiosk_name, anyones()),
    other: i.arg_id("other", kiosk_name, anyones()),
    code: i.arg("code", not_personal(text(least=0, most=9), why="a tag")),
  })
  guard line.ty.plan is Record({ who, items, .. }) else { fail("a record") }
  assert_eq(who, anyone.plan)
  assert_eq(items.map(x => x.name), ["one", "other", "code"])
  let value : @plan.Value = One(Map([("code", Text("x"))]))
  assert_eq((line.ty.enc)((line.ty.dec)(value)), value)
  let said = try (line.ty.dec)(Text("x")) catch {
    BadValue(what) => what
  } noraise {
    _ => ""
  }
  assert_eq(said, "a record")
}
