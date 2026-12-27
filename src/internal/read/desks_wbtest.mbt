// The desk a hall keeps for a guest: two columns that are computed from personal data and may be of
// nobody. That there never was anything, that it was erased, and that it is not for him to see are
// three answers.

///|
pub struct Desk {
  guest : @m.Field[Desk, @m.Id[Person], @m.Link]
  hall : @m.Field[Desk, @m.Id[Hall], @m.Link]
  card : @m.Field[Desk, @m.Id[Card]?, @m.Link]
  place : @m.Field[Desk, String, @m.Mutable]
  /// The latest of something, of the guest. It is kept here.
  last : @m.Field[Desk, @m.Personal[String]?, @m.Derived]
  /// The name on the card that may lie on it, of whose card it is. It is kept there.
  name : @m.Field[Desk, @m.Personal[String]?, @m.Derived]
  /// The number on that card. Only there it is said that looks at it go on record.
  phone : @m.Field[Desk, @m.Personal[String]?, @m.Derived]
}

///|
let desk_pen : @m.Pen[Desk] = @m.pen(@m.name("Desk"), c => {
  guest: c.refers("guest", person_name),
  hall: c.refers("hall", hall_name),
  card: c.refers_opt("card", card.name),
  place: c.mutable("place", said()),
  last: c.derived("last", @m.opt(@m.on_record(word()))),
  name: c.derived("name", @m.opt(@m.personal(word()))),
  phone: c.derived("phone", @m.opt(@m.personal(word()))),
})

///|
let desk : @m.Entity[Desk] = desk_pen.entity()

///|
/// The column is personal data of whom this reference of the row points at. What is computed cannot
/// say so in words yet.
fn owned(
  e : @plan.EntityPlan,
  entity : String,
  column : String,
  by~ : String,
  to~ : String,
) -> @plan.EntityPlan {
  if e.name != entity {
    return e
  }
  let owner : @plan.OwnerPlan = {
    path: { from: entity, hops: [], column: by, ty: Id(to), },
    to,
    shared: false,
    once: false,
  }
  let columns = e.columns.map(c => {
    if c.name == column {
      { ..c, owners: [owner], }
    } else {
      c
    }
  })
  { ..e, columns, }
}

///|
let desk_own : @m.Grant[Desk] = @m.grant(
  "desk_own",
  of=desk,
  to=someone,
  allows=(d, me) => d[desk.f.guest].equals(me.id()),
  shows=d => [d.place.see(), d.last.see(), d.name.see(), d.phone.see()],
)

///|
let desk_host : @m.Grant[Desk] = @m.grant(
  "desk_host",
  of=desk,
  to=host,
  allows=(d, me) => d[desk.f.hall].equals(me[of_hall.f.hall]),
  shows=d => [d.place.see(), d.last.see(), d.name.see(), d.phone.see()],
)

///|
let desk_open : @m.Grant[Desk] = @m.grant(
  "desk_open",
  of=desk,
  to=@m.anyone,
  allows=(_, _) => @m.lit(true),
  shows=d => [d.place.see()],
)

///|
pub struct Desks {
  last : @m.Field[Desks, @m.Visible[@m.Personal[String]?], @m.Shown]
  name : @m.Field[Desks, @m.Visible[@m.Personal[String]?], @m.Shown]
}

///|
let desks : @m.Query[Desks] = @m.query(
  "desks",
  of=desk,
  under=[desk_own, desk_host, desk_open],
  at_most=10,
  q => {
    last: q.shows_if_visible("last", desk.f.last),
    name: q.shows_if_visible("name", desk.f.name),
  },
)

///|
pub struct Phones {
  phone : @m.Field[Phones, @m.Personal[String]?, @m.Shown]
}

///|
/// Nothing in it says that it goes on record.
let phones : @m.Query[Phones] = @m.query(
  "phones",
  of=desk,
  under=[desk_host],
  at_most=10,
  q => { phone: q.shows("phone", desk.f.phone), },
)

///|
pub struct DesksWhere {
  which : @m.Field[DesksWhere, WhichDesks, @m.Given]
  id : @m.Field[DesksWhere, @m.Id[Desk], @m.Shown]
}

///|
pub(all) enum WhichDesks {
  NobodyLast
  NoCard
  LastIsZoe
  CardIsAnna
}

///|
pub impl @m.Choice for WhichDesks with fn text(self) {
  match self {
    NobodyLast => "nobody"
    NoCard => "no card"
    LastIsZoe => "zoe"
    CardIsAnna => "anna"
  }
}

///|
/// The same three told apart by a condition. What was erased counts as the one that is looked for.
let desks_where : @m.Query[DesksWhere] = @m.query(
  "desks_where",
  of=desk,
  under=[desk_own, desk_host],
  at_most=10,
  q => {
    which: q.arg(
      "which",
      @m.one_of([WhichDesks::NobodyLast, NoCard, LastIsZoe, CardIsAnna]),
    ),
    id: q.id(),
  },
  where_=(d, q, f) => {
    let is_one = (
      x : @m.Expr[Desk, DesksWhere, @m.Personal[String]?],
      name : String,
    ) => {
      x.known(
        p => p.unless_erased(x => x.equals(@m.lit(name)), if_erased=true),
        if_none=false,
      )
    }
    let (last, name) = (d[desk.f.last], d[desk.f.name])
    let on = (w : WhichDesks) => q[f.which].among([w])
    (on(NobodyLast) & last.is_none()) |
    (on(NoCard) & name.is_none()) |
    (on(LastIsZoe) & is_one(last, "Zoe")) |
    (on(CardIsAnna) & is_one(name, "anna"))
  },
)

///|
/// All of them are Ann's, in the old hall. The first has never had anything, of the second both
/// were erased, and the third has both; the name there is Cat's.
async fn Halls::desks(self : Halls) -> Unit {
  self.cards()
  self.erase("Card", "c1", "name")
  let put = (id : String, card : @plan.Value, last : @plan.Value) => {
    self.put("Desk", id, [
      ("guest", Text("ann")),
      ("hall", Text("h1")),
      ("card", card),
      ("place", Text("by the door")),
      ("last", last),
    ])
  }
  put("d1", Null, Null)
  put("d2", Text("c1"), Gone)
  put("d3", Text("c2"), Text("Zoe"))
}

///|
async fn personal_data_that_may_be_of_nobody(h : Halls) -> Unit {
  h.desks()
  let ann = signed_in("ann")
  let ben = member_as("ben", "m1")
  assert_eq(lines(desks.plan(cap), h.page(ann, desks, {})), [
    "last: none, name: none", "last: gone, name: gone", "last: Zoe, name: anna",
  ])
  assert_eq(lines(desks.plan(cap), h.page(signed_in("cat"), desks, {})), [
    "last: hidden, name: hidden", "last: hidden, name: hidden", "last: hidden, name: hidden",
  ])
  assert_eq(h.looks(), [])
  // Ben sees what Ann sees, and only what was there to see is written down.
  assert_eq(h.page(ben, desks, {}), h.page(ann, desks, {}))
  let looks = h.looks()
  assert_eq(looks.length(), 1)
  assert_true(
    looks[0].contains(
      "{\"column\":\"last\",\"row\":[\"Desk\",\"d3\"],\"through\":[\"Desk\",\"d3\"],\"owner\":[\"Person\",\"ann\"],\"found\":true}",
    ),
  )
  // From the moment Ann is being erased. The name on the third is Cat's, and there still is none
  // where there never was one.
  h.is_erasing("ann")
  assert_eq(lines(desks.plan(cap), h.page(ben, desks, {})), [
    "last: none, name: none", "last: gone, name: gone", "last: gone, name: anna",
  ])
}

///|
async fn a_look_that_only_the_column_above_puts_on_record(h : Halls) -> Unit {
  h.desks()
  assert_eq(
    lines(phones.plan(cap), h.page(member_as("ben", "m1"), phones, {})),
    ["phone: none", "phone: 100", "phone: 200"],
  )
  let looks = h.looks()
  assert_eq(looks.length(), 2)
  for i, id in ["d2", "d3"] {
    assert_true(
      looks[i].contains(
        "{\"column\":\"phone\",\"row\":[\"Desk\",\"\{id}\"],\"through\":[\"Desk\",\"\{id}\"],\"owner\":[\"Person\",\"\{["ann", "cat"][i]}\"],\"found\":true}",
      ),
    )
  }
}

///|
async fn a_condition_on_what_may_be_of_nobody(h : Halls) -> Unit {
  h.desks()
  let which = (which : String) => {
    h.page(member_as("ben", "m1"), desks_where, { "which": Text(which) }).rows.map(r => {
        r.id
      },
    )
  }
  assert_eq(which("nobody"), ["d1"])
  assert_eq(which("no card"), ["d1"])
  assert_eq(which("zoe"), ["d2", "d3"])
  assert_eq(which("anna"), ["d2", "d3"])
  h.set("Desk", "d3", "last", Text("Kim"))
  h.set("Card", "c2", "name", Text("Kim"))
  assert_eq(which("zoe"), ["d2"])
  assert_eq(which("anna"), ["d2"])
  // Whoever is being erased counts as erased, and what never was does not.
  h.is_erasing("ann")
  h.is_erasing("cat")
  assert_eq(which("nobody"), ["d1"])
  assert_eq(which("no card"), ["d1"])
  assert_eq(which("zoe"), ["d2", "d3"])
  assert_eq(which("anna"), ["d2", "d3"])
}

///|
async fn a_replay_of_what_may_be_of_nobody(h : Halls) -> Unit {
  h.desks()
  let gives = (by : @plan.ByPlan, id : String) => {
    h.within(tx => {
      gives_now(
        tx,
        h.env,
        h.tables,
        by,
        { entity: "Desk", id, },
        ["last", "name"],
        act="sit",
        now=(h.env.clock)(),
      )
    })
  }
  let ann = signed_in("ann").plan(cap)
  assert_eq(gives(ann, "d1"), Given({ "last": Null, "name": Null }))
  assert_eq(gives(ann, "d2"), Given({ "last": Gone, "name": Gone }))
  assert_eq(
    gives(ann, "d3"),
    Given({ "last": Text("Zoe"), "name": Text("anna") }),
  )
  assert_eq(gives(signed_in("cat").plan(cap), "d1"), OnlyId(["last", "name"]))
}
