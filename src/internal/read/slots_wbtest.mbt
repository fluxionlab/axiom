// The slots themselves: what is asked of the bookings they have, pages an index serves, and lists of
// ids as long as anybody sends them.

///|
/// Everybody signed in sees which slots there are.
let slot_open : @m.Grant[Slot] = @m.grant(
  "slot_open",
  of=slot,
  to=someone,
  allows=(_, _) => @m.lit(true),
  shows=s => [s.title.see()],
)

///|
let slot_host : @m.Grant[Slot] = @m.grant(
  "slot_host",
  of=slot,
  to=host,
  allows=(s, me) => s[slot.f.hall].equals(me[of_hall.f.hall]),
  shows=s => [s.title.see(), s.starts.see()],
)

///|
pub struct Slots {
  id : @m.Field[Slots, @m.Id[Slot], @m.Shown]
  title : @m.Field[Slots, String, @m.Shown]
}

///|
/// Pages of two, by the title.
let slots : @m.Query[Slots] = @m.query(
  "slots",
  of=slot,
  under=[slot_host],
  at_most=2,
  q => { id: q.id(), title: q.shows("title", slot.f.title), },
  order=(s, _, _) => @m.sorted([s[slot.f.title].asc()]),
)

///|
/// The slots of which he sees a booking.
let taken : @m.Query[Slots] = @m.query(
  "taken",
  of=slot,
  under=[slot_open],
  at_most=10,
  q => { id: q.id(), title: q.shows("title", slot.f.title), },
  where_=(s, _, _) => {
    s.has_visible([as_guest, as_host], b => b[booking.f.slot].equals(s.id()))
  },
)

///|
/// The slots of which he sees no booking, whether there is one or not.
let free : @m.Query[Slots] = @m.query(
  "free",
  of=slot,
  under=[slot_open],
  at_most=10,
  q => { id: q.id(), title: q.shows("title", slot.f.title), },
  where_=(s, _, _) => {
    s
    .count_visible([as_guest, as_host], b => b[booking.f.slot].equals(s.id()))
    .equals(@m.lit(0L))
  },
)

///|
pub struct SomeCards {
  cards : @m.Field[SomeCards, Array[@m.Id[Card]], @m.Given]
  id : @m.Field[SomeCards, @m.Id[Card], @m.Shown]
}

///|
/// Those of these cards that he sees. That the others are passed over is not told.
let some_cards : @m.Query[SomeCards] = @m.query(
  "some_cards",
  of=card,
  under=[card_host],
  at_most=10,
  q => { cards: q.arg_ids("cards", card.name), id: q.id(), },
  where_=(c, q, f) => c.id().in_list(q[f.cards]),
)

///|
/// It waits for a column of the slot, which is not the row the query is about.
let moved_late : @m.Wait[OneBooking] = @m.wait("moved_late", on=one_booking, until=b => {
  b[one_booking.f.title].equals(@m.lit("a late evening"))
})

///|
let slot_queries : Array[@plan.QueryPlan] = [
  slots.plan(cap),
  taken.plan(cap),
  free.plan(cap),
  some_cards.plan(cap),
]

///|
/// Every way there is to read, tried on rows he does not see. Ben is of the old hall, and what he may
/// know of the card and the slot of the new one is nothing, not even that they are there.
async fn no_way_in(h : Halls) -> Unit {
  h.cards()
  let ann = signed_in("ann")
  let ben = member_as("ben", "m1")
  let by = ben.plan(cap)
  let c3 : @plan.Cells = { "card": Text("c3") }
  // The rows, how many there are, and the same inside of a transaction.
  assert_eq(h.page(ben, some_cards, ids_of(["c1", "c3"])).rows.map(r => r.id), [
    "c1",
  ])
  let n = count(h.env, h.tables, by, some_cards.plan(cap), ids_of(["c1", "c3"]))
  assert_eq(n, 1)
  let (inside, _) = h.within(tx => {
    ask_in(tx, h.env, h.tables, by, some_cards.plan(cap), ids_of(["c1", "c3"]))
  })
  assert_eq(inside.rows.map(r => r.id), ["c1"])
  // Waiting for it.
  inspect(h.waits(ann, "b2", 5_000L), content="not there")
  // What is large.
  let picture = answer(() => {
    content(h.env, h.tables, by, one_card.plan(cap), c3, show="picture")
  })
  inspect(picture, content="not_found 404")
  // What is handed back for the second time.
  let again = h.within(tx => {
    gives_now(
      tx,
      h.env,
      h.tables,
      by,
      { entity: "Card", id: "c3", },
      ["name"],
      act="join",
      now=(h.env.clock)(),
    )
  })
  debug_inspect(
    again,
    content=(
      #|OnlyId(["name"])
    ),
  )
  // An argument that names it, and a payload.
  inspect(answer(() => h.page(ben, one_card, c3)), content="not_found 404")
  inspect(
    answer(() => h.named(ann, cancel, one("b2"))),
    content="not_found 404",
  )
  // Asking of a row he sees whether there is one. Of the second slot there is a booking, by Ben.
  assert_eq(h.page(ann, taken, {}).rows.map(r => r.id), ["s1"])
  assert_eq(h.page(ann, free, {}).rows.map(r => r.id), ["s2"])
  assert_eq(h.page(signed_in("ben"), free, {}).rows.map(r => r.id), ["s1"])
  // By his other policy he sees that of the first as well.
  assert_eq(h.page(ben, free, {}).rows.map(r => r.id), [])
}

///|
fn ids_of(ids : Array[String]) -> @plan.Cells {
  { "cards": Many(ids.map(id => Text(id))) }
}

///|
/// The query is about the booking, and what it waits for stands in the slot.
async fn a_ring_for_the_row_above(h : Halls) -> Unit {
  h.pause.on_sleep = n => {
    if n == 2 {
      h.set("Slot", "s1", "title", Text("a late evening"))
      h.bells.ring(["Slot"])
    }
  }
  let came = wait_with(
    h.pause.pause(),
    h.env,
    h.tables,
    h.bells,
    signed_in("ann").plan(cap),
    moved_late.plan(cap),
    booking_arg("b1"),
    within=60_000L,
  )
  assert_true(came is Ready(_))
  // In the middle of the second pause, not when he would have looked by himself.
  @debug.assert_eq(h.pause.slept, [100L, 200L])
}

///|
/// And it does not wait for the pause to be over.
async fn that_ring_cuts_the_pause_short(h : Halls) -> Unit {
  h.pause.on_sleep = _ => {
    h.set("Slot", "s1", "title", Text("a late evening"))
    h.bells.ring(["Slot"])
    @async.sleep(600_000)
  }
  let came = @async.with_timeout(20_000, () => {
    wait_with(
      h.pause.pause(),
      h.env,
      h.tables,
      h.bells,
      signed_in("ann").plan(cap),
      moved_late.plan(cap),
      booking_arg("b1"),
      within=60_000L,
    )
  })
  assert_true(came is Ready(_))
}

///|
/// Another row like this one, by the transaction itself.
async fn a_copy(
  tx : &@driver.TransactionConn,
  h : Halls,
  entity : String,
  from : String,
  others : Map[String, String],
) -> Unit {
  let plan = h.env.program.entity(entity).unwrap()
  let names = [@names.column("id"), @names.own(Version), @names.own(LastEvent)]
  for c in plan.columns {
    names.push(@names.column(c.name))
    if h.tables.has_mark(entity, c.name) {
      names.push(@names.erased_mark(c.name))
    }
  }
  let values = names.map(n => {
    others
    .iter()
    .find_first(o => @names.column(o.0) == n)
    .map_or("r.\{n}", o => o.1)
  })
  let table = @names.table(entity)
  tx.execute(
    "INSERT INTO \{table} (\{names.join(", ")})\nWITH RECURSIVE n (i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < \{others.get("how many").unwrap_or("1")})\nSELECT \{values.join(", ")} FROM n CROSS JOIN \{table} r WHERE r.\{@names.column("id")} = '\{from}'",
    [],
  )
  |> ignore
}

///|
/// A row the transaction has just made is there for it, and for nobody else once it has been undone;
/// that it was looked at has happened all the same.
async fn what_the_transaction_has_made(h : Halls) -> Unit {
  h.cards()
  let ben = member_as("ben", "m1").plan(cap)
  let of_the_new : @plan.Cells = { "phone": Text("900") }
  let looked = []
  h.within(tx => {
    a_copy(tx, h, "Card", "c1", { "id": "'c9'", "phone": "'900'" })
    let (page, looks) = ask_in(
      tx,
      h.env,
      h.tables,
      ben,
      card_of.plan(cap),
      of_the_new,
    )
    assert_eq(page.rows.map(r => r.id), ["c9"])
    looked.append(looks)
    raise Undone
  }) catch {
    Undone => ()
    e => raise e
  }
  h.within(tx => keep_looks(tx, h.tables, looked))
  debug_inspect(
    h.looks(),
    content=(
      #|["[[\"Person\",\"ben\"],[\"Member\",\"m1\"]] card_of {\"column\":\"phone\",\"row\":[\"Card\",\"c9\"],\"through\":[\"Card\",\"c9\"],\"owner\":[\"Person\",\"ann\"],\"found\":true}"]
    ),
  )
  let after = ask(
    h.env,
    h.tables,
    ben,
    card_of.plan(cap),
    of_the_new,
    after=None,
  )
  assert_eq(after.rows.length(), 0)
}

///|
/// PostgreSQL takes 65535 parameters in one statement, and SQLite half as many.
async fn seventy_thousand_ids(h : Halls) -> Unit {
  h.cards()
  let all = Array::makei(70_000, i => "x\{i + 1}")
  let ben = member_as("ben", "m1")
  assert_eq(
    h.page(ben, some_cards, ids_of([..all, "c1", "c3"])).rows.map(r => r.id),
    ["c1"],
  )
  inspect(
    answer(() => h.page(@m.not_signed_in, open, ids_of(["c1", ..all]))),
    content="not_found 404",
  )
  h.within(tx => {
    a_copy(tx, h, "Booking", "b1", {
      "id": "'x' || n.i",
      "how many": "\{all.length()}",
    })
  })
  let list = item(
    "bookings",
    List(Id("Booking")),
    whose_of("Booking", His([by_guest])),
    repeats=false,
  )
  let named = (ids : Array[String]) => {
    h.named(signed_in("ann"), asking(plan_of(someone), [list]), {
      "bookings": Many(ids.map(id => Text(id))),
    })
  }
  let hers = named(all)
  assert_eq(hers.length(), all.length())
  assert_true(
    hers[69_999] is { item: "bookings.69999", way: Some("guest"), .. },
  )
  // One among them is not hers.
  inspect(answer(() => named([..all, "b2"])), content="not_found 404")
}

///|
let of_slots : Array[(String, async (Halls) -> Unit)] = [
  ("no way to read gives him what he does not see", no_way_in),
  ("a ring for the row above wakes him", a_ring_for_the_row_above),
  (
    "a ring for the row above cuts the pause short", that_ring_cuts_the_pause_short,
  ),
  (
    "what the transaction has made it reads itself, and the look outlives it", what_the_transaction_has_made,
  ),
  ("a list of seventy thousand ids", seventy_thousand_ids),
]

///|
async test "slots" {
  for it in of_slots {
    errdefer println("for \{it.0}")
    halls(it.1)
  }
}

///|
async test "slots, on PostgreSQL" {
  for i, it in of_slots {
    errdefer println("for \{it.0}")
    halls_on_postgres("slots_\{i}", it.1)
  }
}

///|
/// The columns were told how they are ordered when they were made, and the statement says nothing of
/// it. If it did, or said something else, the index would be of no use, and every page would go
/// through all the rows.
async test "the next page is found by the index, on PostgreSQL" {
  halls_on_postgres("by_index", h => {
    h.within(tx => {
      a_copy(tx, h, "Slot", "s1", {
        "id": "'x' || n.i",
        "title": "'slot ' || (n.i * 7919 % 20011)",
        "how many": "20000",
      })
    })
    h.env.driver.execute(
      "CREATE INDEX slots_by_title ON \{@names.table("Slot")} (\{@names.column("hall")}, \{@names.column("title")}, \{@names.column("id")})",
      [],
    )
    |> ignore
    h.env.driver.execute("ANALYZE", []) |> ignore
    let ben = member_as("ben", "m1")
    let first = h.page(ben, slots, {})
    let second = h.page(ben, slots, {}, after=first.next.unwrap())
    assert_eq(second.rows.length(), 2)
    let (sql, binds) = (h.driver.asked.last().unwrap(), h.driver.binds)
    let plan = h.env.driver
      .query("EXPLAIN (COSTS OFF) \{sql}", binds)
      .map(r => if r.values[0] is Text(s) { s } else { "" })
      .join("\n")
    assert_true(
      plan.contains("Index Only Scan using slots_by_title") ||
      plan.contains("Index Scan using slots_by_title"),
      msg=plan,
    )
    // From where the page before has ended, and not from the beginning.
    assert_true(plan.contains("Index Cond: ((hall = "), msg=plan)
    assert_true(plan.contains("AND (ROW(title, id) > ROW("), msg=plan)
    // What is put in order at the end is the page alone.
    guard plan.find("Limit") is Some(at) else { fail(plan) }
    assert_false(plan[at:].contains("Sort"), msg=plan)
  })
}
