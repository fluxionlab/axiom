///|
fn item(
  name : String,
  ty : @plan.TypePlan,
  whose : @plan.WhosePlan?,
  repeats~ : Bool = false,
) -> @plan.ItemPlan {
  {
    name,
    ty,
    whose,
    seen: false,
    missing: None,
    repeats,
    only_noted: false,
    holder: None,
    owners: [],
  }
}

///|
fn whose_of(
  to : String,
  by : @plan.PickPlan,
  also~ : Array[@plan.AlsoPlan] = [],
) -> @plan.WhosePlan? {
  Some({ to, by, also, on_its_own: None, })
}

///|
fn record(who : @plan.WhoPlan, items : Array[@plan.ItemPlan]) -> @plan.TypePlan {
  Record({ who, items, checks: [], unfit: [], })
}

///|
fn asking(who : @plan.WhoPlan, items : Array[@plan.ItemPlan]) -> @plan.AskPlan {
  {
    name: "Cancel",
    who,
    items,
    checks: [],
    needs: [],
    once: None,
    outcome: Done(ignoring=[]),
    appends: [],
    ones: [],
    reads: [],
    rewrites: [],
    refuses: [],
    digests: [],
    steps: [],
    decides: false,
  }
}

///|
/// A way as it is declared: the same as `allows` of a policy.
fn[E, U] way(
  name : String,
  of~ : @m.Entity[E],
  to~ : @m.Who[U],
  cond : (@m.Line[E, @m.Reader], @m.Me[@m.Reader, U]) -> @m.Expr[
    E,
    @m.Reader,
    Bool,
  ],
) -> (String, @plan.Ast) {
  let plan = @m.grant(name, of~, to~, allows=cond, shows=_ => []).plan(cap)
  (name, plan.where_)
}

///|
let by_guest : (String, @plan.Ast) = way("guest", of=booking, to=someone, (
  b,
  me,
) => b[booking.f.guest].equals(me.id()))

///|
/// One of the hall, without coming as one: he is found by the hall and by who he is.
let by_member : (String, @plan.Ast) = way("member", of=booking, to=someone, (
  b,
  me,
) => {
  b.has(of_hall, m => {
    m[of_hall.f.hall].equals(b[booking.f.slot.then(slot.f.hall)]) &
    m[of_hall.f.person].equals(me.id()) &
    m[of_hall.f.here].equals(@m.lit(true))
  })
})

///|
let by_host : (String, @plan.Ast) = way("", of=booking, to=host, (b, me) => {
  b[booking.f.slot.then(slot.f.hall)].equals(me[of_hall.f.hall])
})

///|
/// The guest himself still counts.
let while_guest_counts : (String, @plan.Ast) = way(
  "guest_counts",
  of=booking,
  to=someone,
  (b, _) => someone.is_live(b[booking.f.guest]),
)

///|
let cancel : @plan.AskPlan = asking(plan_of(someone), [
  item(
    "booking",
    Id("Booking"),
    whose_of("Booking", His([by_guest, by_member])),
  ),
])

///|
async fn[U] Halls::named(
  self : Halls,
  by : @m.By[U],
  ask : @plan.AskPlan,
  cells : @plan.Cells,
) -> Array[Named] {
  self.within(tx => {
    whose(
      tx,
      self.env,
      self.tables,
      by.plan(cap),
      ask,
      cells,
      now=(self.env.clock)(),
    )
  })
}

///|
fn one(id : String) -> @plan.Cells {
  { "booking": Text(id) }
}

///|
fn key(entity : String, id : String) -> @plan.RowKey {
  { entity, id, }
}

///|
async fn which_way_it_is_his(h : Halls) -> Unit {
  @debug.assert_eq(h.named(signed_in("ann"), cancel, one("b1")), [
    {
      item: "booking",
      at: "booking",
      row: key("Booking", "b1"),
      way: Some("guest"),
      over: [],
    },
  ])
  // The member, the slot: what his answer hangs on.
  @debug.assert_eq(h.named(signed_in("ben"), cancel, one("b1")), [
    {
      item: "booking",
      at: "booking",
      row: key("Booking", "b1"),
      way: Some("member"),
      over: [key("Member", "m1"), key("Slot", "s1")],
    },
  ])
  // Both ways are his: the first that is written.
  h.joins("m3", "h2", "ben", true)
  @debug.assert_eq(h.named(signed_in("ben"), cancel, one("b2")), [
    {
      item: "booking",
      at: "booking",
      row: key("Booking", "b2"),
      way: Some("guest"),
      over: [],
    },
  ])
}

///|
async fn whose_it_is_not(h : Halls) -> Unit {
  let ask = (who, id) => answer(() => h.named(signed_in(who), cancel, one(id)))
  // Somebody else's, and none at all: he cannot tell them apart.
  inspect(ask("cat", "b1"), content="not_found 404")
  inspect(ask("cat", "b9"), content="not_found 404")
  inspect(ask("ann", "b2"), content="not_found 404")
  // Of another hall; and of this one, when he has left it.
  inspect(ask("dan", "b1"), content="not_found 404")
  h.set("Member", "m1", "here", Bool(false))
  inspect(ask("ben", "b1"), content="not_found 404")
  h.set("Member", "m1", "here", Bool(true))
  inspect(ask("ben", "b1"), content="not refused")
}

///|
/// Another row has come in the place of the one that was found: the same answer, and not the same
/// rows.
async fn another_row_does_it(h : Halls) -> Unit {
  let ben = signed_in("ben")
  let before = h.named(ben, cancel, one("b1"))
  h.remove("Member", "m1")
  h.joins("m0", "h1", "ben", true)
  let after = h.named(ben, cancel, one("b1"))
  assert_true(before != after)
  @debug.assert_eq(after[0].over, [key("Member", "m0"), key("Slot", "s1")])
}

///|
async fn as_one_who_acts(h : Halls) -> Unit {
  let turn_away = asking(plan_of(host), [
    item("booking", Id("Booking"), whose_of("Booking", His([by_host]))),
  ])
  @debug.assert_eq(h.named(member_as("ben", "m1"), turn_away, one("b1")), [
    {
      item: "booking",
      at: "booking",
      row: key("Booking", "b1"),
      way: Some(""),
      over: [key("Slot", "s1")],
    },
  ])
  inspect(
    answer(() => h.named(member_as("dan", "m2"), turn_away, one("b1"))),
    content="not_found 404",
  )
  // Not acting for anybody, he has no hall the row could be of.
  inspect(
    answer(() => h.named(signed_in("ben"), turn_away, one("b1"))),
    content="not_allowed 403",
  )
}

///|
/// What is walked to from the caller, and not from the row, is told as well.
async fn walked_from_the_caller(h : Halls) -> Unit {
  let by_name = way("", of=booking, to=host, (_, me) => {
    me[of_hall.f.hall.then(hall.f.name)].equals(@m.lit("the old hall"))
  })
  let ask = asking(plan_of(host), [
    item("booking", Id("Booking"), whose_of("Booking", His([by_name]))),
  ])
  let ben = member_as("ben", "m1")
  @debug.assert_eq(h.named(ben, ask, one("b2"))[0].over, [key("Hall", "h1")])
  h.put("Hall", "h3", [("name", Text("the old hall"))])
  h.set("Member", "m1", "hall", Text("h3"))
  @debug.assert_eq(h.named(ben, ask, one("b2"))[0].over, [key("Hall", "h3")])
}

///|
async fn whether_somebody_counts(h : Halls) -> Unit {
  let remind = asking(plan_of(someone), [
    item(
      "booking",
      Id("Booking"),
      whose_of("Booking", His([while_guest_counts])),
    ),
  ])
  let cat = signed_in("cat")
  @debug.assert_eq(h.named(cat, remind, one("b1"))[0].over, [
    key("Person", "ann"),
  ])
  h.set("Person", "ann", "standing", Text("suspended"))
  inspect(
    answer(() => h.named(cat, remind, one("b1"))),
    content="not_found 404",
  )
}

///|
/// Ids in a list, in records, in lists of records; some left out, some anybody's.
async fn wherever_it_stands(h : Halls) -> Unit {
  h.booking("b3", "s1", "ann")
  let mine = whose_of("Booking", His([by_guest, by_member]))
  let line = [
    item("booking", Id("Booking"), mine),
    item("note", Text(0, 9), None),
  ]
  let many = asking(plan_of(someone), [
    item("all", List(Id("Booking")), mine),
    item("maybe", Opt(Id("Booking")), mine),
    item("slot", Id("Slot"), whose_of("Slot", Anyones)),
    item("first", record(plan_of(someone), line), None),
    item("lines", List(record(plan_of(someone), line)), None),
  ])
  let record = (id : String) => {
    @plan.Value::One({ "booking": Text(id), "note": Text("") })
  }
  let cells = (all : Array[@plan.Value], last : String) => {
    let out : @plan.Cells = {
      "all": Many(all),
      "maybe": Null,
      "slot": Text("s9"),
      "first": record("b1"),
      "lines": Many([record("b3"), record(last)]),
    }
    out
  }
  let ann = signed_in("ann")
  let ids = [@plan.Value::Text("b3"), Text("b1")]
  @debug.assert_eq(
    h.named(ann, many, cells(ids, "b1")).map(n => (n.item, n.row.id)),
    [
      ("all.0", "b3"),
      ("all.1", "b1"),
      ("first.booking", "b1"),
      ("lines.0.booking", "b3"),
      ("lines.1.booking", "b1"),
    ],
  )
  // One of them is not his, wherever it is: nothing is done.
  inspect(
    answer(() => h.named(ann, many, cells(ids, "b2"))),
    content="not_found 404",
  )
  inspect(
    answer(() => h.named(ann, many, cells([Text("b1"), Text("b2")], "b1"))),
    content="not_found 404",
  )
  inspect(
    answer(() => h.named(ann, many, cells([Text("b1"), Text("b1")], "b1"))),
    content="bad_value 400",
  )
}

///|
async fn not_his_own(h : Halls) -> Unit {
  let judge = asking(plan_of(someone), [
    item(
      "booking",
      Id("Booking"),
      whose_of("Booking", Anyones, also=[
        Never(Apply(Or, [by_guest.1, by_member.1])),
      ]),
    ),
  ])
  let told = (who, id) => answer(() => h.named(signed_in(who), judge, one(id)))
  // A guest of it, and one of the hall.
  inspect(told("ann", "b1"), content="not_found 404")
  inspect(told("ben", "b1"), content="not_found 404")
  inspect(told("cat", "b1"), content="not refused")
  inspect(told("cat", "b9"), content="not_found 404")
  // The slot tells which hall it would be of, so it hangs on that.
  @debug.assert_eq(h.named(signed_in("cat"), judge, one("b1")), [
    {
      item: "booking",
      at: "booking",
      row: key("Booking", "b1"),
      way: Some("anyones"),
      over: [key("Slot", "s1")],
    },
  ])
}

///|
/// Whoever has the code may, and need not say who he is.
async fn who_knows_the_code(h : Halls) -> Unit {
  let code : @plan.PickPlan = Code(
    { from: "Pass", hops: [], column: "code", ty: Secret(Text(0, 200)), },
    "code",
    Text(0, 200),
  )
  let line = [
    item("pass", Id("Pass"), whose_of("Pass", code)),
    item("code", Text(0, 200), None),
  ]
  let enter = asking(plan_of(@m.anyone), line)
  let shown = (id : String, code : @plan.Value) => {
    answer(() => {
      h.named(@m.not_signed_in, enter, { "pass": Text(id), "code": code })
    })
  }
  inspect(shown("p1", Text("one")), content="not refused")
  inspect(shown("p1", Text("two")), content="not_found 404")
  inspect(shown("p1", Null), content="not_found 404")
  inspect(shown("p9", Text("one")), content="not_found 404")
  // In a list of records each goes with the code beside it.
  let all = asking(plan_of(@m.anyone), [
    item("all", List(record(plan_of(@m.anyone), line)), None),
  ])
  let many = (each : Array[(String, String)]) => {
    let cells : @plan.Cells = {
      "all": Many(each.map(e => One({ "pass": Text(e.0), "code": Text(e.1) }))),
    }
    answer(() => {
      let named = h.named(@m.not_signed_in, all, cells)
      @debug.assert_eq(named.map(n => (n.item, n.row.id)), [
        ("all.0.pass", "p1"),
        ("all.1.pass", "p2"),
      ])
    })
  }
  inspect(many([("p1", "one"), ("p2", "two")]), content="not refused")
  inspect(many([("p1", "two"), ("p2", "one")]), content="not_found 404")
  inspect(many([("p1", "one"), ("p2", "one")]), content="not_found 404")
  // The same pass twice, once with the right code and once not.
  inspect(many([("p1", "one"), ("p1", "two")]), content="not_found 404")
  inspect(many([("p1", "two"), ("p1", "one")]), content="not_found 404")
}

///|
/// The rows of two items that go together: the booking is of the hall the other item names. Printed
/// from what will be declared so.
async fn what_goes_together(h : Halls) -> Unit {
  let of_that_hall : @plan.Ast = Beside({
    asked: There,
    entity: "Hall",
    used: None,
    number: 0,
    under: None,
    at: None,
    where_: Apply(And, [
      Apply(Equal, [IdOf(Beside(0)), Arg("hall", Id("Hall"))]),
      way("", of=booking, to=someone, (b, _) => {
        b.has(hall, x => b[booking.f.slot.then(slot.f.hall)].equals(x.id()))
      }).1
      |> inside,
    ]),
  })
  let move_ = asking(plan_of(someone), [
    item(
      "lines",
      List(
        record(plan_of(someone), [
          item("hall", Opt(Id("Hall")), None),
          item(
            "booking",
            Id("Booking"),
            whose_of("Booking", Anyones, also=[Fits("hall", of_that_hall)]),
          ),
        ]),
      ),
      None,
    ),
  ])
  let told = (pairs : Array[(String, @plan.Value)]) => {
    h.named(signed_in("cat"), move_, {
      "lines": Many(pairs.map(p => One({ "hall": p.1, "booking": Text(p.0) }))),
    })
  }
  @debug.assert_eq(
    told([("b1", Text("h1")), ("b2", Text("h2"))]).map(n => n.over),
    [
      [key("Hall", "h1"), key("Slot", "s1")],
      [key("Hall", "h2"), key("Slot", "s2")],
    ],
  )
  inspect(answer(() => told([("b1", Text("h2"))])), content="not_found 404")
  inspect(
    answer(() => told([("b1", Text("h1")), ("b2", Text("h1"))])),
    content="not_found 404",
  )
  inspect(answer(() => told([("b1", Null)])), content="not_found 404")
}

///|
/// What is asked of the rows of the table beside.
fn inside(x : @plan.Ast) -> @plan.Ast {
  guard x is Beside(b) else { abort("nothing beside") }
  b.where_
}

///|
async test "by which way a row is his, and what that hangs on" {
  halls(which_way_it_is_his)
}

///|
async test "a row that is not his is not told from one that is not there" {
  halls(whose_it_is_not)
}

///|
async test "another row in the place of the one it hung on is told" {
  halls(another_row_does_it)
}

///|
async test "whose it is for one who acts for others" {
  halls(as_one_who_acts)
}

///|
async test "the rows walked to from the caller are told" {
  halls(walked_from_the_caller)
}

///|
async test "a row that may be named as long as somebody counts" {
  halls(whether_somebody_counts)
}

///|
async test "every id in the payload is asked for" {
  halls(wherever_it_stands)
}

///|
async test "a row that must not be his own" {
  halls(not_his_own)
}

///|
async test "a row that is told by what somebody knows" {
  halls(who_knows_the_code)
}

///|
async test "a row that goes with that of another item" {
  halls(what_goes_together)
}

///|
async test "whose a row is, on PostgreSQL" {
  halls_on_postgres("way", which_way_it_is_his)
  halls_on_postgres("not", whose_it_is_not)
  halls_on_postgres("another", another_row_does_it)
  halls_on_postgres("acts", as_one_who_acts)
  halls_on_postgres("caller", walked_from_the_caller)
  halls_on_postgres("counts", whether_somebody_counts)
  halls_on_postgres("not_own", not_his_own)
  halls_on_postgres("code", who_knows_the_code)
  halls_on_postgres("together", what_goes_together)
  halls_on_postgres("every", wherever_it_stands)
}
