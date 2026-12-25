///|
fn item(
  name : String,
  ty : @plan.TypePlan,
  whose : @plan.WhosePlan,
  repeats~ : Bool = false,
  inner~ : Array[@plan.ItemPlan] = [],
) -> @plan.ItemPlan {
  {
    name,
    ty,
    whose,
    seen: false,
    missing: None,
    repeats,
    only_noted: false,
    owners: [],
    inner,
    inner_checks: [],
  }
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
) -> @plan.WayPlan {
  let plan = @m.grant(name, of~, to~, allows=cond, shows=_ => []).plan(cap)
  { name, cond: plan.where_, }
}

///|
let by_guest : @plan.WayPlan = way("guest", of=booking, to=someone, (b, me) => {
  b[booking.f.guest].equals(me.id())
})

///|
/// One of the hall, without coming as one: he is found by the hall and by who he is.
let by_member : @plan.WayPlan = way("member", of=booking, to=someone, (b, me) => {
  b.has(of_hall, m => {
    m[of_hall.f.hall].equals(b[booking.f.slot.then(slot.f.hall)]) &
    m[of_hall.f.person].equals(me.id()) &
    m[of_hall.f.here].equals(@m.lit(true))
  })
})

///|
let by_host : @plan.WayPlan = way("", of=booking, to=host, (b, me) => {
  b[booking.f.slot.then(slot.f.hall)].equals(me[of_hall.f.hall])
})

///|
/// The guest himself still counts.
let while_guest_counts : @plan.WayPlan = way(
  "guest_counts",
  of=booking,
  to=someone,
  (b, _) => someone.is_live(b[booking.f.guest]),
)

///|
let cancel : @plan.AskPlan = asking(plan_of(someone), [
  item("booking", Id("Booking"), Mine([by_guest, by_member])),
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
      row: key("Booking", "b1"),
      way: Some("guest"),
      over: [],
    },
  ])
  // The member, the slot: what his answer hangs on.
  @debug.assert_eq(h.named(signed_in("ben"), cancel, one("b1")), [
    {
      item: "booking",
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
    item("booking", Id("Booking"), Mine([by_host])),
  ])
  @debug.assert_eq(h.named(member_as("ben", "m1"), turn_away, one("b1")), [
    {
      item: "booking",
      row: key("Booking", "b1"),
      way: None,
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
    item("booking", Id("Booking"), Mine([by_name])),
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
    item("booking", Id("Booking"), Mine([while_guest_counts])),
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
  let mine : @plan.WhosePlan = Mine([by_guest, by_member])
  let line = [
    item("booking", Id("Booking"), mine),
    item("note", Text(0, 9), Unasked),
  ]
  let many = asking(plan_of(someone), [
    item("all", List(Id("Booking")), mine),
    item("maybe", Opt(Id("Booking")), mine),
    item("slot", Id("Slot"), Anyones("they are on the door")),
    item("first", Record([]), Unasked, inner=line),
    item("lines", List(Record([])), Unasked, inner=line),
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
/// Until they are written they stop the dispatch, and let nobody through.
async fn what_is_not_written(h : Halls) -> Unit {
  let ann = signed_in("ann")
  let told = (whose : @plan.WhosePlan) => {
    let one_ = asking(plan_of(someone), [item("booking", Id("Booking"), whose)])
    answer(() => h.named(ann, one_, one("b1")))
  }
  inspect(
    told(NotMine([by_guest], { code: "own", status: 409, })),
    content="broken: Cancel: booking must not be his own: not written yet",
  )
  inspect(
    told(GoesWith(item="slot", Lit(Bool(true)))),
    content="broken: Cancel: booking goes with another item: not written yet",
  )
  inspect(
    told(WhoKnows(column="note", item="note")),
    content="broken: Cancel: booking by what he knows: not written yet",
  )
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
async test "what is not written yet stops" {
  halls(what_is_not_written)
}

///|
async test "whose a row is, on PostgreSQL" {
  halls_on_postgres("way", which_way_it_is_his)
  halls_on_postgres("not", whose_it_is_not)
  halls_on_postgres("another", another_row_does_it)
  halls_on_postgres("acts", as_one_who_acts)
  halls_on_postgres("caller", walked_from_the_caller)
  halls_on_postgres("counts", whether_somebody_counts)
  halls_on_postgres("every", wherever_it_stands)
}
