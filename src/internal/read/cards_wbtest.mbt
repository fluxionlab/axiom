// The cards a hall keeps of its guests: personal data, columns that are kept on record, one that is
// secret, one shared with a sponsor, one with a picture.

///|
pub struct Card {
  person : @m.Field[Card, @m.Id[Person], @m.Link]
  sponsor : @m.Field[Card, @m.Id[Person], @m.Link]
  hall : @m.Field[Card, @m.Id[Hall], @m.Link]
  name : @m.Field[Card, @m.Personal[String], @m.Mutable]
  phone : @m.Field[Card, @m.Personal[String], @m.Mutable]
  memo : @m.Field[Card, @m.Personal[String?], @m.Mutable]
  pin : @m.Field[Card, @m.Personal[@m.Secret[String]], @m.Fixed]
  picture : @m.Field[Card, @m.Personal[@m.Blob?], @m.Mutable]
  /// By the letters `VIP` comes before `basic`, and by the rules of most languages after it.
  level : @m.Field[Card, String, @m.Mutable]
  points : @m.Field[Card, Int64, @m.Mutable]
  rate : @m.Field[Card, @m.Decimal, @m.Mutable]
  most : @m.Field[Card, @m.Decimal, @m.Mutable]
}

///|
fn word() -> @m.Type[String] {
  @m.text(least=0, most=200)
}

///|
let card : @m.Entity[Card] = @m.entity(@m.name("Card"), c => {
  let person = c.refers("person", person_name)
  let sponsor = c.refers("sponsor", person_name)
  {
    person,
    sponsor,
    hall: c.refers("hall", hall_name),
    name: c.held_by(c.mutable("name", @m.personal(word())), person),
    phone: c.shared_with(
      c.held_by(c.mutable("phone", @m.on_record(word())), person),
      sponsor,
    ),
    memo: c.held_by(c.mutable("memo", @m.personal(@m.opt(word()))), person),
    pin: c.held_by(c.col("pin", @m.personal(@m.secret(word()))), person),
    picture: c.held_by(
      c.mutable("picture", @m.personal(@m.opt(@m.blob))),
      person,
    ),
    level: c.mutable("level", said()),
    points: c.mutable("points", @m.int),
    rate: c.mutable("rate", @m.decimal(10, 2)),
    most: c.mutable("most", @m.decimal(10, 4)),
  }
})

///|
let card_own : @m.Grant[Card] = @m.grant(
  "card_own",
  of=card,
  to=someone.even_if_not_live([suspended], why="it is still his card"),
  allows=(c, me) => c[card.f.person].equals(me.id()),
  shows=c => {
    [
      c.name.see(),
      c.phone.see(),
      c.memo.see(),
      c.pin.see(),
      c.picture.see(),
      c.level.see(),
      c.points.see(),
      c.rate.see(),
      c.most.see(),
    ]
  },
)

///|
let card_host : @m.Grant[Card] = @m.grant(
  "card_host",
  of=card,
  to=host,
  allows=(c, me) => c[card.f.hall].equals(me[of_hall.f.hall]),
  shows=c => {
    [
      c.name.see(),
      c.phone.see(),
      c.pin.see(),
      c.level.see(),
      c.points.see(),
      c.rate.see(),
      c.most.see(),
    ]
  },
)

///|
let card_sponsor : @m.Grant[Card] = @m.grant(
  "card_sponsor",
  of=card,
  to=someone,
  allows=(c, me) => c[card.f.sponsor].equals(me.id()),
  shows=c => [c.name.see(), c.phone.see(), c.level.see(), c.points.see()],
)

///|
let card_by_phone : @m.Grant[Card] = @m.grant(
  "card_by_phone",
  of=card,
  to=host,
  allows=(c, me) => c[card.f.hall].equals(me[of_hall.f.hall]),
  shows=c => [c.name.see(), c.phone.see(), c.memo.see()],
  only_by=c => [c.phone.see()],
)

///|
let card_open : @m.Grant[Card] = @m.grant(
  "card_open",
  of=card,
  to=@m.anyone,
  allows=(c, _) => c[card.f.level].equals(@m.lit("VIP")),
  shows=c => [c.level.see()],
)

///|
pub(all) enum ByWhat {
  ByName
  ByPoints
  ByLevel
}

///|
pub impl @m.Choice for ByWhat with fn text(self) {
  match self {
    ByName => "name"
    ByPoints => "points"
    ByLevel => "level"
  }
}

///|
pub struct Cards {
  by : @m.Field[Cards, ByWhat, @m.Given]
  least : @m.Field[Cards, @m.Decimal?, @m.Given]
  id : @m.Field[Cards, @m.Id[Card], @m.Shown]
  name : @m.Field[Cards, @m.Personal[String], @m.Shown]
  phone : @m.Field[Cards, @m.Personal[String], @m.Shown]
  memo : @m.Field[Cards, @m.Visible[@m.Personal[String?]], @m.Shown]
  level : @m.Field[Cards, String, @m.Shown]
}

///|
/// Pages of two.
let cards : @m.Query[Cards] = @m.query(
  "cards",
  of=card,
  under=[card_own, card_host, card_sponsor],
  at_most=2,
  q => {
    by: q.arg("by", @m.one_of([ByWhat::ByName, ByPoints, ByLevel])),
    least: q.arg("least", @m.opt(@m.decimal(10, 2))),
    id: q.id(),
    name: q.shows("name", card.f.name),
    phone: q.shows("phone", card.f.phone),
    memo: q.shows_if_visible("memo", card.f.memo),
    level: q.shows("level", card.f.level),
  },
  where_=(c, q, f) => {
    q.if_given(f.least, least => c[card.f.rate].at_least(least))
  },
  order=(c, q, f) => {
    q.choose(f.by, all=[ByWhat::ByName, ByPoints, ByLevel], by => {
      match by {
        ByName => [c[card.f.name].or_erased(@m.lit("~")).asc()]
        // One goes down and the other up.
        ByPoints => [c[card.f.points].desc(), c[card.f.level].asc()]
        ByLevel => [c[card.f.level].desc()]
      }
    })
  },
)

///|
pub struct OneCard {
  card : @m.Field[OneCard, @m.Id[Card], @m.Given]
  memo : @m.Field[OneCard, @m.Visible[@m.Personal[String?]], @m.Shown]
  pin : @m.Field[OneCard, @m.Visible[@m.Personal[@m.Secret[String]]], @m.Shown]
  picture : @m.Field[OneCard, @m.Visible[@m.Personal[@m.Blob?]], @m.Shown]
}

///|
let one_card : @m.Query[OneCard] = @m.query(
  "one_card",
  of=card,
  under=[card_own, card_host],
  at_most=1,
  q => {
    card: q.arg_id("card", card.name, visible_by=[card_own, card_host]),
    memo: q.shows_if_visible("memo", card.f.memo),
    pin: q.shows_if_visible("pin", card.f.pin),
    picture: q.shows_if_visible("picture", card.f.picture),
  },
  where_=(c, q, f) => c.id().equals(q[f.card]),
)

///|
pub struct CardOf {
  phone : @m.Field[CardOf, String, @m.Given]
  id : @m.Field[CardOf, @m.Id[Card], @m.Shown]
}

///|
/// Whoever has the number may ask whose it is.
let card_of : @m.Query[CardOf] = @m.query(
  "card_of",
  of=card,
  under=[card_by_phone],
  at_most=1,
  q => { phone: q.arg("phone", word()), id: q.id(), },
  where_=(c, q, f) => {
    c[card.f.phone].unless_erased(p => p.equals(q[f.phone]), if_erased=false)
  },
)

///|
pub struct Steady {
  id : @m.Field[Steady, @m.Id[Card], @m.Shown]
}

///|
/// The two are kept with a different number of digits. Each row handed over is put on record.
let steady : @m.Query[Steady] = @m.query(
  "steady",
  of=card,
  under=[card_host],
  at_most=10,
  q => { id: q.id(), },
  where_=(c, _, _) => c[card.f.rate].equals(c[card.f.most]),
).on_record()

///|
pub struct Open {
  cards : @m.Field[Open, Array[@m.Id[Card]], @m.Given]
  id : @m.Field[Open, @m.Id[Card], @m.Shown]
}

///|
let open : @m.Query[Open] = @m.query(
  "open",
  of=card,
  under=[card_open],
  at_most=10,
  q => {
    cards: q.arg_ids("cards", card.name, visible_by=[card_open]),
    id: q.id(),
  },
)

///|
/// Acting for the hall still goes when he is suspended himself: it is said one layer below.
let old_host : @m.Who[Member] = @m.acting(
  "old_host",
  of=of_hall,
  through=of_hall.f.person,
  as_=someone.even_if_not_live([suspended], why="he may hand it over"),
  live=me => {
    [
      (
        me[of_hall.f.here].equals(@m.lit(true)),
        @m.refusal("not_a_member", status=403),
      ),
    ]
  },
)

///|
let card_old_host : @m.Grant[Card] = @m.grant(
  "card_old_host",
  of=card,
  to=old_host,
  allows=(c, me) => c[card.f.hall].equals(me[of_hall.f.hall]),
  shows=c => [c.level.see(), c.pin.see()],
)

///|
pub struct OldCard {
  level : @m.Field[OldCard, String, @m.Shown]
  pin : @m.Field[OldCard, @m.Visible[@m.Personal[@m.Secret[String]]], @m.Shown]
}

///|
let old_card : @m.Query[OldCard] = @m.query(
  "old_card",
  of=card,
  under=[card_old_host],
  at_most=10,
  q => {
    level: q.shows("level", card.f.level),
    pin: q.shows_if_visible("pin", card.f.pin),
  },
)

///|
let card_queries : Array[@plan.QueryPlan] = [
  cards.plan(cap),
  one_card.plan(cap),
  card_of.plan(cap),
  steady.plan(cap),
  open.plan(cap),
  old_card.plan(cap),
  desks.plan(cap),
  desks_where.plan(cap),
  phones.plan(cap),
]

///|
/// Ann and Cat have cards with the old hall, Dan with the new one. Cat has sponsored Ann, and Dan
/// the others.
async fn Halls::cards(self : Halls) -> Unit {
  self.card("c1", "ann", "cat", "h1", "Zoe", "100", "VIP", 5L)
  self.card("c2", "cat", "dan", "h1", "anna", "200", "basic", 7L)
  self.card("c3", "dan", "dan", "h2", "Ärmel", "300", "VIP", 7L)
}

///|
async fn Halls::card(
  self : Halls,
  id : String,
  person : String,
  sponsor : String,
  hall : String,
  name : String,
  phone : String,
  level : String,
  points : Int64,
) -> Unit {
  self.put("Card", id, [
    ("person", Text(person)),
    ("sponsor", Text(sponsor)),
    ("hall", Text(hall)),
    ("name", Text(name)),
    ("phone", Text(phone)),
    ("memo", Text("memo of \{id}")),
    ("pin", Text("pin of \{id}")),
    ("picture", Null),
    ("level", Text(level)),
    ("points", Int(points)),
    ("rate", Int(150L)),
    ("most", Int(20000L)),
  ])
}

///|
/// What an erasure leaves of a column.
async fn Halls::erase(
  self : Halls,
  entity : String,
  id : String,
  column : String,
) -> Unit {
  let mark = if self.tables.has_mark(entity, column) {
    ", \{@names.erased_mark(column)} = TRUE"
  } else {
    ""
  }
  self.env.driver.execute(
    "UPDATE \{@names.table(entity)} SET \{@names.column(column)} = NULL\{mark} WHERE \{@names.column("id")} = \{self.tables.parameter(Id(entity), 1)}",
    [Text(id)],
  )
  |> ignore
}

///|
/// Somebody is being erased, and nothing of his has been taken away yet.
async fn Halls::is_erasing(self : Halls, person : String) -> Unit {
  self.env.driver.execute(
    "INSERT INTO \{@names.kernel_table(Erasing)} (\"who\", \"id\", \"event\") VALUES ('Person', '\{person}', 'e1')",
    [],
  )
  |> ignore
}

///|
/// The looks that are written down, one line each, in no order of their own.
async fn Halls::looks(self : Halls) -> Array[String] {
  let rows = self.env.driver.query(
    "SELECT \"who\", \"query\", \"found\" FROM \{@names.kernel_table(Access)}",
    [],
  )
  let out = rows.map(r => {
    r.values
    .map(v => if v is Text(s) { s } else { @debug.to_string(v) })
    .join(" ")
  })
  out.sort()
  out
}

///|
async fn Halls::forget_looks(self : Halls) -> Unit {
  self.env.driver.execute("DELETE FROM \{@names.kernel_table(Access)}", [])
  |> ignore
}

///|
fn cards_args(by : String, least? : Int64) -> @plan.Cells {
  { "by": Text(by), "least": least.map_or(Null, n => Int(n)) }
}

///|
/// Each row as the name of the show and what is there, without the id.
fn lines(q : @plan.QueryPlan, page : Page) -> Array[String] {
  page.rows.map(row => {
    let shows = []
    for i, show in q.shows {
      shows.push(
        match row.shows[i] {
          Hidden => "\{show.name}: hidden"
          Value(Gone) => "\{show.name}: gone"
          Value(Null) => "\{show.name}: none"
          Value(Text(s)) => "\{show.name}: \{s}"
          Value(v) => "\{show.name}: \{@debug.to_string(v)}"
        },
      )
    }
    shows.join(", ")
  })
}

///|
async fn[U, Q] Halls::page(
  self : Halls,
  by : @m.By[U],
  q : @m.Query[Q],
  args : @plan.Cells,
  after? : String,
) -> Page {
  ask(self.env, self.tables, by.plan(cap), q.plan(cap), args, after~)
}

///|
/// Every page, one after the other.
async fn[U] Halls::all(
  self : Halls,
  by : @m.By[U],
  args : @plan.Cells,
) -> Array[Array[String]] {
  let out = []
  let mut after = None
  for ;; {
    let page = self.page(by, cards, args, after?)
    out.push(page.rows.map(r => r.id))
    guard page.next is Some(next) else { return out }
    after = Some(next)
  }
}

///|
async fn what_is_seen_of_a_card(h : Halls) -> Unit {
  h.cards()
  let one = (by, id : String) => {
    lines(one_card.plan(cap), h.page(by, one_card, { "card": Text(id) }))
  }
  debug_inspect(
    one(signed_in("ann"), "c1"),
    content=(
      #|["memo: memo of c1, pin: pin of c1, picture: none"]
    ),
  )
  // A policy shows the pin to the hall, and it is still his alone.
  h.driver.came.clear()
  debug_inspect(
    lines(
      one_card.plan(cap),
      h.page(member_as("ben", "m1"), one_card, { "card": Text("c1") }),
    ),
    content=(
      #|["memo: hidden, pin: hidden, picture: hidden"]
    ),
  )
  // What is hidden has not even left the database.
  let came = h.driver.came.last().unwrap()
  assert_true(came.get("memo") is Some(Null))
  assert_true(came.get("pin") is Some(Null))
}

///|
async fn a_secret_is_for_who_counts(h : Halls) -> Unit {
  h.cards()
  h.card("c4", "ben", "dan", "h1", "Ben", "400", "basic", 1L)
  let pin = () => {
    h.page(member_as("ben", "m1"), one_card, { "card": Text("c4") }).rows[0].shows[1]
  }
  assert_eq(pin(), Value(Text("pin of c4")))
  // Nobody's member any more, and himself all the same.
  h.set("Member", "m1", "here", Bool(false))
  assert_eq(pin(), Value(Text("pin of c4")))
  // Suspended he still sees his card, and no secret.
  h.set("Person", "ben", "standing", Text("suspended"))
  assert_eq(pin(), Hidden)
}

///|
/// The same where he is let through one layer below: he sees the cards, and not his own secret.
async fn a_secret_below_who_does_not_count(h : Halls) -> Unit {
  h.card("c4", "ben", "dan", "h1", "Ben", "400", "basic", 1L)
  let by = signed_in("ben").acting(old_host, @m.Id::parse("m1"))
  let seen = () => lines(old_card.plan(cap), h.page(by, old_card, {}))
  assert_eq(seen(), ["level: basic, pin: pin of c4"])
  h.set("Person", "ben", "standing", Text("suspended"))
  assert_eq(seen(), ["level: basic, pin: hidden"])
}

///|
async fn what_was_erased(h : Halls) -> Unit {
  h.cards()
  let of = (id : String) => {
    lines(
      one_card.plan(cap),
      h.page(signed_in(if id == "c1" { "ann" } else { "cat" }), one_card, {
        "card": Text(id),
      }),
    )[0]
  }
  h.set("Card", "c2", "memo", Null)
  // That nothing was put there is not the same as that it was erased.
  inspect(of("c2"), content="memo: none, pin: pin of c2, picture: none")
  h.erase("Card", "c2", "memo")
  h.erase("Card", "c2", "pin")
  inspect(of("c2"), content="memo: gone, pin: gone, picture: none")
  // From the first moment on, and only what is hers.
  h.is_erasing("ann")
  h.driver.came.clear()
  inspect(of("c1"), content="memo: gone, pin: gone, picture: gone")
  assert_true(h.driver.came.last().unwrap().get("memo") is Some(Null))
  // Nor whether it was erased, to whom it is hidden.
  h.page(member_as("ben", "m1"), one_card, { "card": Text("c1") }) |> ignore
  assert_false(yes(h.driver.came.last().unwrap(), "memo!"))
  inspect(of("c2"), content="memo: gone, pin: gone, picture: none")
}

///|
async fn looks_are_kept(h : Halls) -> Unit {
  h.cards()
  let ask = (by : @m.By[Person]) => {
    let page = h.page(by, cards, cards_args("name"))
    (page.rows.map(r => r.id), h.looks())
  }
  // Her own, and that of the one she sponsors: neither is put on record.
  debug_inspect(
    ask(signed_in("cat")),
    content=(
      #|(["c1", "c2"], [])
    ),
  )
  // Every row handed over, by its own id and under the name of whose it is.
  let page = h.page(member_as("ben", "m1"), cards, cards_args("name"))
  debug_inspect(
    page.rows.map(r => r.id),
    content=(
      #|["c1", "c2"]
    ),
  )
  debug_inspect(
    h.looks(),
    content=(
      #|[
      #|  "[[\"Person\",\"ben\"],[\"Member\",\"m1\"]] cards {\"column\":\"phone\",\"row\":[\"Card\",\"c1\"],\"through\":[\"Card\",\"c1\"],\"owner\":[\"Person\",\"ann\"],\"found\":true}",
      #|  "[[\"Person\",\"ben\"],[\"Member\",\"m1\"]] cards {\"column\":\"phone\",\"row\":[\"Card\",\"c2\"],\"through\":[\"Card\",\"c2\"],\"owner\":[\"Person\",\"cat\"],\"found\":true}",
      #|]
    ),
  )
  h.forget_looks()
  // Of what was erased nothing was seen.
  h.erase("Card", "c1", "phone")
  h.page(member_as("ben", "m1"), cards, cards_args("name")) |> ignore
  assert_eq(h.looks().length(), 1)
}

///|
/// The page is only handed over with the looks.
async fn no_look_no_page(h : Halls) -> Unit {
  h.cards()
  h.env.driver.execute("DROP TABLE \{@names.kernel_table(Access)}", [])
  |> ignore
  let ben = member_as("ben", "m1")
  let said = answer(() => h.page(ben, cards, cards_args("name")))
  assert_true(said.has_prefix("broken: "), msg=said)
}

///|
priv suberror Undone

///|
async fn a_look_outlives_the_transaction(h : Halls) -> Unit {
  h.cards()
  let ben = member_as("ben", "m1").plan(cap)
  let looked = []
  h.within(tx => {
    let (page, looks) = ask_in(
      tx,
      h.env,
      h.tables,
      ben,
      cards.plan(cap),
      cards_args("name"),
    )
    assert_eq(page.rows.length(), 2)
    looked.append(looks)
    raise Undone
  }) catch {
    _ => ()
  }
  assert_eq(looked.length(), 2)
  assert_eq(h.looks().length(), 0)
  h.within(tx => keep_looks(tx, h.tables, looked))
  let kept = h.looks()
  assert_eq(kept.length(), 2)
  // Nobody knows whether a commit that was cut off went through, so it may be done once more.
  h.within(tx => keep_looks(tx, h.tables, looked))
  assert_eq(h.looks(), kept)
  // Where the transaction goes through they are written with it.
  h.forget_looks()
  let (_, looks) = h.within(tx => {
    ask_in(tx, h.env, h.tables, ben, cards.plan(cap), cards_args("name"))
  })
  assert_eq(h.looks().length(), looks.length())
}

///|
async fn who_asks_by_a_number(h : Halls) -> Unit {
  h.cards()
  let ask = (phone : String) => {
    h.page(member_as("ben", "m1"), card_of, { "phone": Text(phone) }).rows.map(r => {
      r.id
    })
  }
  assert_eq(ask("100"), ["c1"])
  // There is one with the other hall, which is the same to him as if there were none.
  assert_eq(ask("300"), [])
  assert_eq(ask("999"), [])
  let looks = h.looks()
  debug_inspect(
    looks,
    content=(
      #|[
      #|  "[[\"Person\",\"ben\"],[\"Member\",\"m1\"]] card_of {\"column\":\"phone\",\"row\":null,\"through\":null,\"owner\":null,\"found\":false}",
      #|  "[[\"Person\",\"ben\"],[\"Member\",\"m1\"]] card_of {\"column\":\"phone\",\"row\":null,\"through\":null,\"owner\":null,\"found\":false}",
      #|  "[[\"Person\",\"ben\"],[\"Member\",\"m1\"]] card_of {\"column\":\"phone\",\"row\":[\"Card\",\"c1\"],\"through\":[\"Card\",\"c1\"],\"owner\":[\"Person\",\"ann\"],\"found\":true}",
      #|]
    ),
  )
  h.forget_looks()
  let n = count(
    h.env,
    h.tables,
    member_as("ben", "m1").plan(cap),
    card_of.plan(cap),
    { "phone": Text("100") },
  )
  assert_eq(n, 1)
  assert_eq(h.looks(), [looks[2]])
}

///|
async fn a_query_that_is_on_record(h : Halls) -> Unit {
  h.cards()
  let ben = member_as("ben", "m1")
  // 1.50 and 1.5000 are the same.
  h.set("Card", "c1", "most", Int(15000L))
  assert_eq(h.page(ben, steady, {}).rows.map(r => r.id), ["c1"])
  debug_inspect(
    h.looks(),
    content=(
      #|["[[\"Person\",\"ben\"],[\"Member\",\"m1\"]] steady {\"column\":\"*\",\"row\":[\"Card\",\"c1\"],\"through\":[\"Card\",\"c1\"],\"owner\":null,\"found\":true}"]
    ),
  )
  h.forget_looks()
  let n = () => count(h.env, h.tables, ben.plan(cap), steady.plan(cap), {})
  assert_eq(n(), 1)
  h.set("Card", "c1", "most", Int(150L))
  assert_eq(n(), 0)
  debug_inspect(
    h.looks(),
    content=(
      #|[
      #|  "[[\"Person\",\"ben\"],[\"Member\",\"m1\"]] steady {\"column\":\"*\",\"row\":null,\"through\":null,\"owner\":null,\"found\":true}",
      #|  "[[\"Person\",\"ben\"],[\"Member\",\"m1\"]] steady {\"column\":\"*\",\"row\":null,\"through\":null,\"owner\":null,\"found\":false}",
      #|]
    ),
  )
}

///|
/// Dan sees all three: his own and those he has sponsored; and four more, all alike but for the id.
async fn page_after_page(h : Halls) -> Unit {
  h.cards()
  for id in ["d1", "d2", "d3", "d4"] {
    h.card(id, "ann", "dan", "h1", "b", "1", "basic", 7L)
  }
  let dan = signed_in("dan")
  debug_inspect(
    h.all(dan, cards_args("name")),
    content=(
      #|[["c2", "d1"], ["d2", "d3"], ["d4", "c3"]]
    ),
  )
  debug_inspect(
    h.all(dan, cards_args("points")),
    content=(
      #|[["c3", "c2"], ["d1", "d2"], ["d3", "d4"]]
    ),
  )
  debug_inspect(
    h.all(dan, cards_args("level")),
    content=(
      #|[["d4", "d3"], ["d2", "d1"], ["c2", "c3"]]
    ),
  )
  let few = ask(
    h.env,
    h.tables,
    dan.plan(cap),
    cards.plan(cap),
    cards_args("name"),
    after=None,
    at_most=1,
  )
  assert_eq(few.rows.map(r => r.id), ["c2"])
  assert_true(few.next is Some(_))
  let many = answer(() => {
    ask(
      h.env,
      h.tables,
      dan.plan(cap),
      cards.plan(cap),
      cards_args("name"),
      after=None,
      at_most=3,
    )
  })
  inspect(many, content="broken: cards: it gives 1 to 2 rows at once")
}

///|
async fn a_cursor_that_is_of_no_use(h : Halls) -> Unit {
  h.cards()
  h.card("d1", "ann", "dan", "h1", "b", "1", "basic", 7L)
  let dan = signed_in("dan")
  let next = (args : @plan.Cells) => h.page(dan, cards, args).next.unwrap()
  let ask = (args : @plan.Cells, after : String) => {
    answer(() => h.page(dan, cards, args, after~))
  }
  let by_name = next(cards_args("name"))
  let by_points = next(cards_args("points"))
  // Not the name of the last one, nor what was asked for.
  assert_false(by_name.contains("\"b\""), msg=by_name)
  inspect(ask(cards_args("name"), by_name), content="not refused")
  inspect(ask(cards_args("points"), by_name), content="stale_cursor 409")
  inspect(ask(cards_args("name"), "nonsense"), content="stale_cursor 409")
  inspect(
    ask(cards_args("name"), by_name.replace(old="cards", new="steady")),
    content="stale_cursor 409",
  )
  inspect(
    answer(() => {
      h.page(signed_in("dan"), open, { "cards": Many([]) }, after=by_name)
    }),
    content="stale_cursor 409",
  )
  // Whoever has got hold of it goes on with what he sees himself.
  assert_eq(
    h.page(signed_in("cat"), cards, cards_args("points"), after=by_points).rows.map(r => {
        r.id
      },
    ),
    ["c1"],
  )
  // It goes on from where the row is now.
  h.set("Card", "d1", "name", Text("0"))
  assert_eq(
    h.page(dan, cards, cards_args("name"), after=by_name).rows.map(r => r.id),
    ["c2", "c3"],
  )
  h.set("Card", "d1", "sponsor", Text("ben"))
  inspect(ask(cards_args("name"), by_name), content="cursor_expired 409")
  h.set("Card", "d1", "sponsor", Text("dan"))
  h.erase("Card", "d1", "name")
  inspect(ask(cards_args("name"), by_name), content="cursor_expired 409")
  // What was gone by then already is no reason to begin anew.
  let gone = h.page(
    dan,
    cards,
    cards_args("name"),
    after=by_name_of(h, dan, "d1"),
  )
  assert_eq(gone.rows.map(r => r.id), ["c3"])
  h.remove("Card", "d1")
  inspect(ask(cards_args("name"), by_name), content="cursor_expired 409")
}

///|
/// A cursor has been in the hands of whoever it was given to. Whatever he has made of it, he is told
/// that it is of no use, or goes on from where it says; nothing breaks.
async fn a_cursor_somebody_has_altered(h : Halls) -> Unit {
  h.cards()
  h.card("d1", "ann", "dan", "h1", "b", "1", "basic", 7L)
  let dan = signed_in("dan")
  let ask = (by : String, after : String) => {
    answer(() => h.page(dan, cards, cards_args(by), after~))
  }
  for by in ["name", "points"] {
    let good = h.page(dan, cards, cards_args(by)).next.unwrap()
    let try_it = (text : String) => {
      let said = ask(by, text)
      assert_true(
        said is ("not refused" | "stale_cursor 409" | "cursor_expired 409"),
        msg="\{said}: \{text}",
      )
    }
    for i in 0..<good.length() {
      let (before, after) = (good[:i].to_owned(), good[i + 1:].to_owned())
      assert_eq(ask(by, before), "stale_cursor 409")
      for other in ["", "\"", "0", "[", "\\", "\u{0}"] {
        try_it(before + other + after)
      }
    }
  }
  let points = h.page(dan, cards, cards_args("points")).next.unwrap()
  let keys = "[{\"n\":\"7\"},\"basic\",\"c2\"]"
  assert_true(points.contains(keys), msg=points)
  let half = "\"\\ud800\""
  let deep = "[".repeat(10_000) + "]".repeat(10_000)
  for
    other in [
      "[]",
      "[{\"n\":\"7\"},\"basic\"]",
      "[{\"n\":\"7\"},\"basic\",\"c2\",\"c2\"]",
      "[\"7\",\"basic\",\"c2\"]",
      "[7,\"basic\",\"c2\"]",
      "[true,\"basic\",\"c2\"]",
      "[{\"n\":\"7\"},{\"n\":\"7\"},\"c2\"]",
      "[{\"n\":\"9223372036854775808\"},\"basic\",\"c2\"]",
      "[{\"n\":\"7\"},null,\"c2\"]",
      "[{\"n\":\"7\"},\"basic\",\{half}]",
      "[{\"n\":\"7\"},\"\\u0000\",\"c2\"]",
      deep,
    ] {
    assert_eq(
      ask("points", points.replace(old=keys, new=other)),
      "stale_cursor 409",
      msg=other[:@cmp.minimum(other.length(), 80)].to_owned(),
    )
  }
  // It was ordered by a name, and then it only says which row.
  let name = h.page(dan, cards, cards_args("name")).next.unwrap()
  let row = "\"row\":[\"d1\",false]"
  assert_true(name.contains(row), msg=name)
  for
    other in [
      "\"keys\":[\"b\",\"d1\"]",
      "\"row\":[\{half},false]",
      "\"row\":[\"\\u0000\",false]",
      "\"row\":[{\"n\":\"1\"},false]",
      "\"row\":[\"d1\",0]",
      "\"row\":[\"d1\"]",
      "\"row\":\{deep}",
    ] {
    assert_eq(
      ask("name", name.replace(old=row, new=other)),
      "stale_cursor 409",
      msg=other[:@cmp.minimum(other.length(), 80)].to_owned(),
    )
  }
  assert_eq(ask("name", deep), "stale_cursor 409")
}

///|
/// Another version of the application has taken the database over: what policies there are, and what
/// is personal data, is said there now.
async fn an_old_version(h : Halls) -> Unit {
  h.cards()
  let ann = signed_in("ann")
  inspect(h.waits(ann, "b1", 0L), content="not yet paying")
  let engine = @names.kernel_table(Engine)
  h.env.driver.execute("UPDATE \{engine} SET \"current\" = 0", []) |> ignore
  h.env.driver.execute(
    "INSERT INTO \{engine} (\"fingerprint\", \"current\", \"for_tests\", \"meanings\", \"digest_keys\") VALUES ('another', 1, 1, '', '{}')",
    [],
  )
  |> ignore
  let one : @plan.Cells = { "card": Text("c1") }
  let by = ann.plan(cap)
  let query = one_card.plan(cap)
  assert_eq(answer(() => h.page(ann, one_card, one)), "outdated")
  assert_eq(answer(() => count(h.env, h.tables, by, query, one)), "outdated")
  assert_eq(answer(() => h.waits(ann, "b1", 0L)), "outdated")
  assert_eq(
    answer(() => content(h.env, h.tables, by, query, one, show="picture")),
    "outdated",
  )
  // One whose kind of caller no policy is for is not told so either.
  assert_eq(
    answer(() => h.page(member_as("ben", "m1"), phones, {})),
    "outdated",
  )
}

///|
/// The cursor of the page that ends with this card, by name.
async fn by_name_of(h : Halls, by : @m.By[Person], id : String) -> String {
  let mut after = None
  for ;; {
    let page = ask(
      h.env,
      h.tables,
      by.plan(cap),
      cards.plan(cap),
      cards_args("name"),
      after~,
      at_most=1,
    )
    after = page.next
    if page.rows[0].id == id {
      return after.unwrap()
    }
  }
}

///|
/// The same order in both databases, whatever language that of the database is: by the code points.
async fn texts_in_order(h : Halls) -> Unit {
  h.cards()
  let names = ["b", "B", "a", "_", "é", "z", "中", "😀", "\u{ff0c}", ""]
  for i, name in names {
    h.card("n\{i}", "cat", "ben", "h2", name, "1", "basic", 1L)
  }
  let cat = signed_in("cat")
  let seen = []
  let mut after = None
  for ;; {
    let page = h.page(cat, cards, cards_args("name"), after?)
    for row in page.rows {
      if row.shows[1] is Value(Text(name)) {
        seen.push(name)
      }
    }
    guard page.next is Some(next) else { break }
    after = Some(next)
  }
  assert_eq(seen, [
    "", "B", "Zoe", "_", "a", "anna", "b", "z", "é", "中", "\u{ff0c}", "😀",
  ])
}

///|
async fn an_argument_for_some(h : Halls) -> Unit {
  h.cards()
  let ask = (by : @m.By[Person], least : Int64?) => {
    answer(() => h.page(by, cards, cards_args("name", least?)))
  }
  // As a sponsor she is not shown the rate. Left out, nothing is asked of it.
  inspect(ask(signed_in("cat"), None), content="not refused")
  inspect(ask(signed_in("cat"), Some(100L)), content="filter_not_allowed 403")
}

///|
async fn rows_an_argument_names(h : Halls) -> Unit {
  h.cards()
  let ask = (id : String) => {
    answer(() => h.page(signed_in("ann"), one_card, { "card": Text(id) }))
  }
  inspect(ask("c1"), content="not refused")
  inspect(ask("c3"), content="not_found 404")
  inspect(ask("c9"), content="not_found 404")
  let some = (ids : Array[@plan.Value]) => {
    answer(() => h.page(@m.not_signed_in, open, { "cards": Many(ids) }))
  }
  inspect(some([]), content="not refused")
  inspect(some([Text("c1"), Text("c3"), Text("c1")]), content="not refused")
  // One of them she does not see.
  inspect(some([Text("c1"), Text("c2")]), content="not_found 404")
}

///|
async fn how_many(h : Halls) -> Unit {
  h.cards()
  let n = (by : @plan.ByPlan) => {
    count(h.env, h.tables, by, cards.plan(cap), cards_args("name"))
  }
  // More than fit on a page.
  h.card("d1", "ann", "dan", "h1", "b", "1", "basic", 7L)
  assert_eq(n(signed_in("dan").plan(cap)), 3)
  assert_eq(n(signed_in("ben").plan(cap)), 0)
  assert_eq(h.looks().length(), 0)
  // Whoever may not ask is not told that there are none.
  inspect(
    answer(() => n(@m.not_signed_in.plan(cap))),
    content="sign_in_required 401",
  )
  inspect(
    answer(() => n(door.system("sweep").plan(cap))),
    content="not_allowed 403",
  )
}

///|
/// What it was asked with is what it goes on with.
async fn arguments_of_its_own(h : Halls) -> Unit {
  h.cards()
  let ids : Array[@plan.Value] = [Text("c1")]
  let args : @plan.Cells = { "cards": Many(ids) }
  let question = Question::new(
    h.env,
    h.tables,
    @m.not_signed_in.plan(cap),
    open.plan(cap),
    args,
  )
  ids[0] = Text("c2")
  args["cards"] = Many([Text("c2")])
  let (page, _) = question.page(Asker::alone(h.env.driver), None)
  assert_eq(page.rows.length(), 2)
}

///|
async fn a_replay(h : Halls) -> Unit {
  h.cards()
  let gives = (by : @plan.ByPlan, id : String, columns : Array[String]) => {
    h.within(tx => {
      gives_now(
        tx,
        h.env,
        h.tables,
        by,
        { entity: "Card", id, },
        columns,
        act="join",
        now=(h.env.clock)(),
      )
    })
  }
  let ann = signed_in("ann").plan(cap)
  let ben = member_as("ben", "m1").plan(cap)
  debug_inspect(
    gives(ann, "c1", ["name", "phone", "pin"]),
    content=(
      #|Given(
      #|  {
      #|    "name": Text("Zoe"),
      #|    "phone": Text("100"),
      #|    "pin": Text("pin of c1"),
      #|  },
      #|)
    ),
  )
  assert_eq(h.looks(), [])
  debug_inspect(
    gives(ben, "c1", ["name", "phone"]),
    content=(
      #|Given({ "name": Text("Zoe"), "phone": Text("100") })
    ),
  )
  debug_inspect(
    h.looks(),
    content=(
      #|["[[\"Person\",\"ben\"],[\"Member\",\"m1\"]] join {\"column\":\"phone\",\"row\":[\"Card\",\"c1\"],\"through\":[\"Card\",\"c1\"],\"owner\":[\"Person\",\"ann\"],\"found\":true}"]
    ),
  )
  h.forget_looks()
  // One of them he may not see, so he is given none, and has seen none. By her number he would see
  // the memo, and he has not come with it.
  debug_inspect(
    gives(ben, "c1", ["phone", "memo", "pin"]),
    content=(
      #|OnlyId(["memo", "pin"])
    ),
  )
  // Not his any more, or not there.
  debug_inspect(
    gives(ben, "c3", ["name"]),
    content=(
      #|OnlyId(["name"])
    ),
  )
  debug_inspect(
    gives(ben, "c9", ["name"]),
    content=(
      #|OnlyId(["name"])
    ),
  )
  debug_inspect(
    gives(door.system("sweep").plan(cap), "c2", ["name"]),
    content=(
      #|OnlyId(["name"])
    ),
  )
  // He says he acts through what is somebody else's.
  inspect(
    answer(() => gives(member_as("ann", "m1").plan(cap), "c1", ["name"])),
    content="not_a_member 403",
  )
  assert_eq(h.looks(), [])
  h.is_erasing("ann")
  debug_inspect(
    gives(ben, "c1", ["name", "phone"]),
    content=(
      #|Given({ "name": Gone, "phone": Gone })
    ),
  )
  assert_eq(h.looks(), [])
}

///|
/// Which columns no policy hands to this kind of caller is known before anybody calls.
test "what a replay may hand back" {
  let someone = card_own.plan(cap).who
  let host = card_host.plan(cap).who
  // Nothing personal stands in `sponsor`, and still no policy shows it.
  assert_eq(may_replay(program, someone, "Card", ["name", "memo", "sponsor"]), [
    "sponsor",
  ])
  assert_eq(may_replay(program, host, "Card", ["name", "memo"]), [])
  // As a member alone he does not come: below him there is always somebody. The hall itself has no
  // policy of its own.
  assert_eq(may_replay(program, host, "Hall", ["name"]), ["name"])
  assert_eq(
    may_replay(program, card_open.plan(cap).who, "Card", ["level", "name"]),
    ["name"],
  )
}

///|
async fn a_picture(h : Halls) -> Unit {
  h.cards()
  let ann = signed_in("ann").plan(cap)
  let get = (by : @plan.ByPlan, id : String) => {
    content(
      h.env,
      h.tables,
      by,
      one_card.plan(cap),
      { "card": Text(id) },
      show="picture",
    )
  }
  assert_true(get(ann, "c1") is NoContent)
  let picture = @land.put_blob(
    h.env,
    h.tables,
    by=None,
    media="image/png",
    b"a picture",
  )
  guard picture is Many([Text(key), ..]) else { fail("no key") }
  h.set("Card", "c1", "picture", picture)
  assert_true(get(ann, "c1") is Bytes(b"a picture"))
  assert_true(get(member_as("ben", "m1").plan(cap), "c1") is Hidden)
  inspect(
    answer(() => get(signed_in("cat").plan(cap), "c1")),
    content="not_found 404",
  )
  let broken = "broken: one_card: the store has not given what was put there for picture"
  // As long and not the same, and then shorter.
  h.shelf.there[key] = b"a Picture"
  assert_eq(answer(() => get(ann, "c1")), broken)
  h.shelf.there[key] = b"a pic"
  assert_eq(answer(() => get(ann, "c1")), broken)
  // The store does not answer.
  h.shelf.down = true
  inspect(
    answer(() => get(ann, "c1")),
    content="again: the store of large objects failed",
  )
  h.shelf.down = false
  // Lost is not the same as never there.
  h.shelf.there.remove(key)
  inspect(
    answer(() => get(ann, "c1")),
    content="broken: one_card: what picture points at is not in the store",
  )
  h.erase("Card", "c1", "picture")
  assert_true(get(ann, "c1") is Erased)
}

///|
let of_cards : Array[(String, async (Halls) -> Unit)] = [
  ("a cursor somebody has altered", a_cursor_somebody_has_altered),
  ("an old version of the application", an_old_version),
  ("what is seen of a card", what_is_seen_of_a_card),
  ("a secret is for who counts", a_secret_is_for_who_counts),
  ("a secret below who does not count", a_secret_below_who_does_not_count),
  ("what was erased", what_was_erased),
  ("personal data that may be of nobody", personal_data_that_may_be_of_nobody),
  ("a condition on what may be of nobody", a_condition_on_what_may_be_of_nobody),
  (
    "a look that only the column above puts on record", a_look_that_only_the_column_above_puts_on_record,
  ),
  ("a replay of what may be of nobody", a_replay_of_what_may_be_of_nobody),
  ("looks are kept", looks_are_kept),
  ("no look, no page", no_look_no_page),
  ("a look outlives the transaction", a_look_outlives_the_transaction),
  ("who asks by a number", who_asks_by_a_number),
  ("a query that is on record", a_query_that_is_on_record),
  ("page after page", page_after_page),
  ("a cursor that is of no use", a_cursor_that_is_of_no_use),
  ("texts in order", texts_in_order),
  ("an argument for some", an_argument_for_some),
  ("rows an argument names", rows_an_argument_names),
  ("how many", how_many),
  ("arguments of its own", arguments_of_its_own),
  ("a replay", a_replay),
  ("a picture", a_picture),
]

///|
async test "cards" {
  for it in of_cards {
    errdefer println("in: \{it.0}")
    halls(it.1)
  }
}

///|
async test "cards, on PostgreSQL" {
  for i, it in of_cards {
    errdefer println("in: \{it.0}")
    halls_on_postgres("cards_\{i}", it.1)
  }
}
