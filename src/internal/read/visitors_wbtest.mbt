// Somebody who visits a hall without an account, and may later say with one that it was them. What is
// kept of the visitor is personal data of the visitor's; once the account is known it is of that too.

///|
/// They have no account.
pub struct Visitor {
  hall : @m.Field[Visitor, @m.Id[Hall], @m.Link]
}

///|
/// Another who has none, and never will.
pub struct Passer {
  hall : @m.Field[Passer, @m.Id[Hall], @m.Link]
}

///|
pub(all) enum Said {
  /// It is said, and nobody has looked into it.
  Open
  Sure
  Untrue
}

///|
pub impl @m.Choice for Said with fn text(self) {
  match self {
    Open => "open"
    Sure => "sure"
    Untrue => "untrue"
  }
}

///|
pub impl @m.State for Said with fn next(self) {
  match self {
    Open => [Sure, Untrue]
    Sure => [Untrue]
    Untrue => []
  }
}

///|
/// Somebody with an account says that they were that visitor.
pub struct ThatWasMe {
  visitor : @m.Field[ThatWasMe, @m.Id[Visitor], @m.Link]
  person : @m.Field[ThatWasMe, @m.Id[Person], @m.Link]
  state : @m.Field[ThatWasMe, Said, @m.Staged]
}

///|
pub struct Visit {
  visitor : @m.Field[Visit, @m.Id[Visitor], @m.Link]
  passer : @m.Field[Visit, @m.Id[Passer], @m.Link]
  text : @m.Field[Visit, @m.Personal[String], @m.Mutable]
  phone : @m.Field[Visit, @m.Personal[String], @m.Mutable]
  pin : @m.Field[Visit, @m.Personal[@m.Secret[String]], @m.Fixed]
  passer_pin : @m.Field[Visit, @m.Personal[@m.Secret[String]], @m.Fixed]
}

///|
let visitor_name : @m.Name[Visitor] = @m.name("Visitor")

///|
let passer_name : @m.Name[Passer] = @m.name("Passer")

///|
let visitor_pen : @m.Pen[Visitor] = @m.pen(visitor_name, c => {
  hall: c.refers("hall", hall_name),
})

///|
let visitor : @m.Entity[Visitor] = visitor_pen.entity()

///|
let passer_pen : @m.Pen[Passer] = @m.pen(passer_name, c => {
  hall: c.refers("hall", hall_name),
})

///|
let passer : @m.Entity[Passer] = passer_pen.entity()

///|
let that_was_me_pen : @m.Pen[ThatWasMe] = @m.pen(@m.name("ThatWasMe"), c => {
  visitor: c.refers("visitor", visitor_name),
  person: c.refers("person", person_name),
  state: c.state("state", all=[Said::Open, Sure, Untrue], born=[Open]),
})

///|
let that_was_me : @m.Entity[ThatWasMe] = that_was_me_pen.entity()

///|
let visit_pen : @m.Pen[Visit] = @m.pen(@m.name("Visit"), c => {
  let visitor = c.refers("visitor", visitor_name)
  let passer = c.refers("passer", passer_name)
  {
    visitor,
    passer,
    text: c.held_by(c.mutable("text", @m.personal(word())), visitor),
    phone: c.held_by(c.mutable("phone", @m.on_record(word())), visitor),
    pin: c.held_by(c.col("pin", @m.personal(@m.secret(word()))), visitor),
    passer_pin: c.held_by(
      c.col("passer_pin", @m.personal(@m.secret(word()))),
      passer,
    ),
  }
})

///|
let visit : @m.Entity[Visit] = visit_pen.entity()

///|
/// Everybody who counts sees the row, so that what stays hidden is hidden because of whose it is.
let visit_seen : @m.Grant[Visit] = @m.grant(
  "visit_seen",
  of=visit,
  to=someone,
  allows=(_, _) => @m.lit(true),
  shows=v => [v.text.see(), v.phone.see(), v.pin.see(), v.passer_pin.see()],
)

///|
pub struct Visits {
  text : @m.Field[Visits, @m.Personal[String], @m.Shown]
  phone : @m.Field[Visits, @m.Personal[String], @m.Shown]
  pin : @m.Field[Visits, @m.Visible[@m.Personal[@m.Secret[String]]], @m.Shown]
  passer_pin : @m.Field[
    Visits,
    @m.Visible[@m.Personal[@m.Secret[String]]],
    @m.Shown,
  ]
}

///|
let visits : @m.Query[Visits] = @m.query(
  "visits",
  of=visit,
  under=[visit_seen],
  at_most=10,
  q => {
    text: q.shows("text", visit.f.text),
    phone: q.shows("phone", visit.f.phone),
    pin: q.shows_if_visible("pin", visit.f.pin),
    passer_pin: q.shows_if_visible("passer_pin", visit.f.passer_pin),
  },
)

///|
let contacts : Array[@plan.ContactPlan] = [
  {
    entity: "Visitor",
    same_as: "ThatWasMe",
    contact: "visitor",
    account: "person",
    while_: Some(("state", ["sure"])),
    on_behalf: None,
    never: None,
  },
  {
    entity: "Passer",
    same_as: "",
    contact: "",
    account: "",
    while_: None,
    on_behalf: None,
    never: Some("nobody who walks by has an account"),
  },
]

///|
async fn Halls::a_visit(self : Halls) -> Unit {
  self.put("Visitor", "v1", [("hall", Text("h1"))])
  self.put("Visitor", "v2", [("hall", Text("h1"))])
  // The number of somebody who has an account says nothing.
  self.put("Passer", "ann", [("hall", Text("h1"))])
  self.put("Visit", "w1", [
    ("visitor", Text("v1")),
    ("passer", Text("ann")),
    ("text", Text("was here")),
    ("phone", Text("100")),
    ("pin", Text("pin of v1")),
    ("passer_pin", Text("pin of a passer")),
  ])
}

///|
async fn Halls::says_it_was_them(
  self : Halls,
  id : String,
  visitor : String,
  person : String,
  state : String,
) -> Unit {
  self.put("ThatWasMe", id, [
    ("visitor", Text(visitor)),
    ("person", Text(person)),
    ("state", Text(state)),
  ])
}

///|
/// What this person sees of the visit, and as whose a look at it is written down.
async fn Halls::sees_the_visit(
  self : Halls,
  person : String,
) -> (String, Array[String]) {
  self.forget_looks()
  let page = self.page(signed_in(person), visits, {})
  let owners = self
    .looks()
    .map(look => {
      let at = look.find("\"owner\":").unwrap()
      look[at + 8:look.length() - 14].to_owned()
    })
  (lines(visits.plan(cap), page)[0], owners)
}

///|
async fn whose_a_visitor_is(h : Halls) -> Unit {
  h.a_visit()
  let nobody_knows = (
    "text: was here, phone: 100, pin: hidden, passer_pin: hidden",
    ["[\"Visitor\",\"v1\"]"],
  )
  assert_eq(h.sees_the_visit("ann"), nobody_knows)
  // Somebody was another visitor, and somebody says it and it is not sure.
  h.says_it_was_them("t0", "v2", "ann", "sure")
  h.says_it_was_them("t1", "v1", "ann", "open")
  assert_eq(h.sees_the_visit("ann"), nobody_knows)
  h.set("ThatWasMe", "t1", "state", Text("sure"))
  // It is her own now: she sees what is secret, and that she looks is not written down. What is of the
  // passer stays hidden, whose number is hers.
  assert_eq(
    h.sees_the_visit("ann"),
    ("text: was here, phone: 100, pin: pin of v1, passer_pin: hidden", []),
  )
  // To the others it is as hidden as before, and it is her they have looked at.
  assert_eq(
    h.sees_the_visit("cat"),
    (
      "text: was here, phone: 100, pin: hidden, passer_pin: hidden",
      ["[\"Person\",\"ann\"]"],
    ),
  )
  h.set("ThatWasMe", "t1", "state", Text("untrue"))
  assert_eq(h.sees_the_visit("ann"), nobody_knows)
}

///|
async fn a_visitor_is_erased(h : Halls) -> Unit {
  h.a_visit()
  h.says_it_was_them("t1", "v1", "ann", "open")
  let gone = ("text: gone, phone: gone, pin: hidden, passer_pin: hidden", [])
  let there = "text: was here, phone: 100, pin: hidden, passer_pin: hidden"
  h.is_erasing("ann")
  assert_eq(h.sees_the_visit("cat").0, there)
  // Whoever has the account is being erased, and with them what they left before they had it.
  h.set("ThatWasMe", "t1", "state", Text("sure"))
  assert_eq(h.sees_the_visit("cat"), gone)
  h.set("ThatWasMe", "t1", "state", Text("untrue"))
  assert_eq(h.sees_the_visit("cat").0, there)
  // Or the visitor themselves.
  h.env.driver.execute(
    "INSERT INTO \{@names.kernel_table(Erasing)} (\"who\", \"id\", \"event\") VALUES ('Visitor', 'v1', 'e2')",
    [],
  )
  |> ignore
  assert_eq(h.sees_the_visit("cat"), gone)
}

///|
/// The same is asked where an interaction hands back what stands in a row.
async fn a_replay_of_a_visit(h : Halls) -> Unit {
  h.a_visit()
  let gives = (person : String) => {
    h.within(tx => {
      gives_now(
        tx,
        h.env,
        h.tables,
        signed_in(person).plan(cap),
        { entity: "Visit", id: "w1", },
        ["text", "pin"],
        act="visit.write",
        now=1000L,
      )
    })
  }
  let not_his = @debug.to_string(gives("cat"))
  assert_eq(@debug.to_string(gives("ann")), not_his)
  assert_false(not_his.contains("pin of v1"), msg=not_his)
  h.says_it_was_them("t1", "v1", "ann", "sure")
  let his = @debug.to_string(gives("ann"))
  assert_true(his.contains("pin of v1"), msg=his)
  assert_eq(@debug.to_string(gives("cat")), not_his)
}

///|
let of_visitors : Array[(String, async (Halls) -> Unit)] = [
  ("whose a visitor is", whose_a_visitor_is),
  ("a visitor is erased", a_visitor_is_erased),
  ("a replay of a visit", a_replay_of_a_visit),
]

///|
async test "visitors" {
  for it in of_visitors {
    errdefer println("in: \{it.0}")
    halls(it.1)
  }
}

///|
async test "visitors, on PostgreSQL" {
  for i, it in of_visitors {
    errdefer println("in: \{it.0}")
    halls_on_postgres("visitors_\{i}", it.1)
  }
}
