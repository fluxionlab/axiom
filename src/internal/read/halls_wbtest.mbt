// Halls let their slots to people. A guest books one and pays outside of the transaction, so the page
// waits for the booking to leave `paying`. Members of the hall see the same bookings, and more of
// each.

///|
let cap : @kernel.Cap = @kernel.Cap::mint()

///|
fn said(least~ : Int32 = 0) -> @m.Type[String] {
  @m.not_personal(@m.text(least~, most=200), why="a word of the example")
}

///|
pub(all) enum Standing {
  Active
  Suspended
}

///|
pub impl @m.Choice for Standing with fn text(self) {
  match self {
    Active => "active"
    Suspended => "suspended"
  }
}

///|
pub impl @m.State for Standing with fn next(self) {
  match self {
    Active => [Suspended]
    Suspended => [Active]
  }
}

///|
pub(all) enum Booked {
  Paying
  Held
  Cancelled
}

///|
pub impl @m.Choice for Booked with fn text(self) {
  match self {
    Paying => "paying"
    Held => "held"
    Cancelled => "cancelled"
  }
}

///|
pub impl @m.State for Booked with fn next(self) {
  match self {
    Paying => [Held, Cancelled]
    Held => [Cancelled]
    Cancelled => []
  }
}

///|
pub struct Person {
  nick : @m.Field[Person, String, @m.Mutable]
  standing : @m.Field[Person, Standing, @m.Staged]
}

///|
pub struct Hall {
  name : @m.Field[Hall, String, @m.Fixed]
}

///|
pub struct Member {
  hall : @m.Field[Member, @m.Id[Hall], @m.Link]
  person : @m.Field[Member, @m.Id[Person], @m.Link]
  here : @m.Field[Member, Bool, @m.Mutable]
}

///|
pub struct Slot {
  hall : @m.Field[Slot, @m.Id[Hall], @m.Link]
  title : @m.Field[Slot, String, @m.Mutable]
  starts : @m.Field[Slot, @m.Time, @m.Fixed]
}

///|
pub struct Booking {
  slot : @m.Field[Booking, @m.Id[Slot], @m.Link]
  guest : @m.Field[Booking, @m.Id[Person], @m.Stamped]
  price : @m.Field[Booking, Int64, @m.Fixed]
  payout : @m.Field[Booking, Int64, @m.Fixed]
  note : @m.Field[Booking, String?, @m.Fixed]
  state : @m.Field[Booking, Booked, @m.Staged]
}

///|
/// Whoever has the code of a pass may use it.
pub struct Pass {
  slot : @m.Field[Pass, @m.Id[Slot], @m.Link]
  code : @m.Field[Pass, @m.Secret[String], @m.Fixed]
}

///|
let person_name : @m.Name[Person] = @m.name("Person")

///|
let hall_name : @m.Name[Hall] = @m.name("Hall")

///|
let slot_name : @m.Name[Slot] = @m.name("Slot")

///|
let person_pen : @m.Pen[Person] = @m.pen(person_name, c => {
  nick: c.mutable("nick", said()),
  standing: c.state("standing", all=[Standing::Active, Suspended], born=[Active]),
})

///|
let person : @m.Entity[Person] = person_pen.entity()

///|
let hall_pen : @m.Pen[Hall] = @m.pen(hall_name, c => {
  name: c.col("name", said()),
})

///|
let hall : @m.Entity[Hall] = hall_pen.entity()

///|
let of_hall_pen : @m.Pen[Member] = @m.pen(@m.name("Member"), c => {
  hall: c.refers("hall", hall_name),
  person: c.refers("person", person_name),
  here: c.mutable("here", @m.bool),
})

///|
let of_hall : @m.Entity[Member] = of_hall_pen.entity()

///|
let slot_pen : @m.Pen[Slot] = @m.pen(slot_name, c => {
  hall: c.refers("hall", hall_name),
  title: c.mutable("title", said()),
  starts: c.col("starts", @m.time),
})

///|
let slot : @m.Entity[Slot] = slot_pen.entity()

///|
let booking_pen : @m.Pen[Booking] = @m.pen(@m.name("Booking"), c => {
  slot: c.refers("slot", slot_name),
  guest: c.caller("guest", person_name),
  price: c.col("price", @m.int),
  payout: c.col("payout", @m.int),
  note: c.col("note", @m.opt(said())),
  state: c.state("state", all=[Booked::Paying, Held, Cancelled], born=[Paying]),
})

///|
let booking : @m.Entity[Booking] = booking_pen.entity()

///|
let suspended : @m.Refusal = @m.refusal("suspended", status=403)

///|
let someone : @m.Who[Person] = @m.callers("someone", of=person, live=me => {
  [(me[person.f.standing].among([Active]), suspended)]
})

///|
let host : @m.Who[Member] = @m.acting(
  "host",
  of=of_hall,
  through=of_hall.f.person,
  as_=someone,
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
let as_guest : @m.Grant[Booking] = @m.grant(
  "as_guest",
  of=booking,
  to=someone,
  allows=(b, me) => b[booking.f.guest].equals(me.id()),
  shows=b => {
    [
      b.state.see(),
      b.price.see(),
      b.slot
      .then(slot.f.title)
      .see()
      .even_if_hidden(why="who has booked knows what"),
    ]
  },
)

///|
let as_host : @m.Grant[Booking] = @m.grant(
  "as_host",
  of=booking,
  to=host,
  allows=(b, me) => {
    b[booking.f.slot.then(slot.f.hall)].equals(me[of_hall.f.hall])
  },
  shows=b => {
    [
      b.state.see(),
      b.price.see(),
      b.payout.see(),
      b.slot
      .then(slot.f.title)
      .see()
      .even_if_hidden(why="it is a slot of the hall"),
    ]
  },
)

///|
let pass_pen : @m.Pen[Pass] = @m.pen(@m.name("Pass"), c => {
  slot: c.refers("slot", slot_name),
  code: c.col("code", @m.secret(said())),
})

///|
let pass : @m.Entity[Pass] = pass_pen.entity()

///|
let entities : Array[@plan.EntityPlan] = @m.module_("halls", [
  person.part(),
  hall.part(),
  of_hall.part(),
  slot.part(),
  booking.part(),
  pass.part(),
  card.part(),
  desk.part(),
  visitor.part(),
  passer.part(),
  that_was_me.part(),
  visit.part(),
]).plan(cap).parts.filter_map(p => {
  if p is Entity(e, _) {
    Some(owned(e, "Desk", "last", by="guest", to="Person"))
  } else {
    None
  }
})

///|
pub struct OneBooking {
  booking : @m.Field[OneBooking, @m.Id[Booking], @m.Given]
  state : @m.Field[OneBooking, Booked, @m.Shown]
  price : @m.Field[OneBooking, Int64, @m.Shown]
  payout : @m.Field[OneBooking, @m.Visible[Int64], @m.Shown]
  title : @m.Field[OneBooking, String, @m.Shown]
}

///|
/// What the page of a payment asks.
let one_booking : @m.Query[OneBooking] = @m.query(
  "one_booking",
  of=booking,
  under=[as_guest, as_host],
  at_most=1,
  q => {
    booking: q.arg_id("booking", booking.name),
    state: q.shows("state", booking.f.state),
    price: q.shows("price", booking.f.price),
    payout: q.shows_if_visible("payout", booking.f.payout),
    title: q.shows("title", booking.f.slot.then(slot.f.title)),
  },
  where_=(b, q, f) => b.id().equals(q[f.booking]),
)

///|
let payment_done : @m.Wait[OneBooking] = @m.wait(
  "payment_done",
  on=one_booking,
  until=b => b[one_booking.f.state].among([Held, Cancelled]),
)

///|
let program : @plan.Program = {
  ..@plan.Program::empty(),
  entities,
  derived: [
    looks_up(desk, "name", desk.f.card.maybe_then(card.f.name).see()),
    looks_up(desk, "phone", desk.f.card.maybe_then(card.f.phone).see()),
  ],
  queries: [
    one_booking.plan(cap),
    ..card_queries,
    ..slot_queries,
    visits.plan(cap),
  ],
  contacts,
  waits: [payment_done.plan(cap), moved_late.plan(cap)],
}

///|
async fn halls(f : async (Halls) -> Unit) -> Unit {
  @trial.on_sqlite(program, Map([]), bench => f(opened(bench)))
}

///|
async fn halls_on_postgres(name : String, f : async (Halls) -> Unit) -> Unit {
  @trial.on_postgres("read_\{name}", url => {
    let bench = @trial.Bench::postgres(
      url~,
      schema="axiom_test_halls",
      max_connections=2,
      program,
      Map([]),
    )
    f(opened(bench))
    bench.close()
  })
}

///|
priv struct Halls {
  bench : @trial.Bench
  /// The same as that of the bench, over the driver that is watched.
  env : @run.Env
  tables : @land.Tables
  driver : Watched
  bells : Bells
  pause : Pausing
  shelf : Shelf
}

///|
/// Where the pictures are.
priv struct Shelf {
  mut down : Bool
  there : Map[String, Bytes]
}

///|
impl @run.BlobStore for Shelf with fn put(self, key, body) {
  self.there[key] = body
}

///|
impl @run.BlobStore for Shelf with fn get(self, key) {
  if self.down {
    fail("the store is down")
  }
  self.there.get(key)
}

///|
impl @run.BlobStore for Shelf with fn delete(self, key) {
  self.there.remove(key)
}

///|
/// Time that goes on only when somebody sleeps, by as long as he sleeps. It keeps what it was asked
/// for; `on_sleep` is what happens in the meantime. The clock of the application goes with it.
priv struct Pausing {
  clock : @trial.Dial
  mut ms : Int64
  slept : Array[Int64]
  mut on_sleep : async (Int32) -> Unit
}

///|
fn Pausing::pause(self : Pausing) -> Pause {
  {
    now: () => self.ms,
    sleep: ms => {
      self.slept.push(ms)
      (self.on_sleep)(self.slept.length())
      self.ms += ms
      self.clock.pass(ms)
    },
  }
}

///|
/// A driver that tells which statement was refused, which the application is never told, and does
/// `after_query` once a query has come back.
priv struct Watched {
  driver : &@driver.DatabaseDriver
  asked : Array[String]
  /// What the last one was asked with.
  mut binds : Array[@driver.SqlValue]
  /// The rows that have come back, outside of a transaction.
  came : Array[@driver.SqlRow]
  mut after_query : async (Int32) -> Unit
}

///|
impl @driver.DatabaseDriver for Watched with fn dialect(self) {
  self.driver.dialect()
}

///|
impl @driver.DatabaseDriver for Watched with fn capabilities(self) {
  self.driver.capabilities()
}

///|
impl @driver.DatabaseDriver for Watched with fn query(self, sql, binds) {
  errdefer println("refused: \{sql}")
  let rows = self.driver.query(sql, binds)
  self.asked.push(sql)
  self.binds = binds
  self.came.append(rows)
  (self.after_query)(self.asked.length()) catch {
    e => {
      println("after a query: \{e}")
      raise QueryFailed(sqlstate=None, message="a test has failed")
    }
  }
  rows
}

///|
impl @driver.DatabaseDriver for Watched with fn execute(self, sql, binds) {
  self.driver.execute(sql, binds)
}

///|
impl @driver.DatabaseDriver for Watched with fn begin_transaction(
  self,
  isolation,
) {
  self.driver.begin_transaction(isolation)
}

///|
impl @driver.DatabaseDriver for Watched with fn commit(self, tx) {
  self.driver.commit(tx)
}

///|
impl @driver.DatabaseDriver for Watched with fn rollback(self, tx) {
  self.driver.rollback(tx)
}

///|
impl @driver.DatabaseDriver for Watched with fn close(self) {
  self.driver.close()
}

///|
/// Ben is of the old hall and Dan of the new one. Ann has booked with the old hall, Ben with the new
/// one, Cat with none.
async fn opened(bench : @trial.Bench) -> Halls {
  let driver : Watched = {
    driver: bench.engine.env.driver,
    asked: [],
    binds: [],
    came: [],
    after_query: _ => (),
  }
  let shelf : Shelf = { down: false, there: Map([]), }
  let h : Halls = {
    bench,
    env: @run.Env::new(
      cap,
      driver,
      bench.engine.env.program,
      clock=bench.clock.clock(),
      blobs=Some(shelf),
      settings=Map([]),
      digest_keys=Map([]),
      in_test=true,
    ),
    tables: bench.engine.tables,
    driver,
    bells: Bells::new(),
    pause: { clock: bench.clock, ms: 0L, slept: [], on_sleep: _ => (), },
    shelf,
  }
  for who in ["ann", "ben", "cat", "dan"] {
    h.put("Person", who, [("nick", Text(who)), ("standing", Text("active"))])
  }
  h.put("Hall", "h1", [("name", Text("the old hall"))])
  h.put("Hall", "h2", [("name", Text("the new hall"))])
  h.joins("m1", "h1", "ben", true)
  h.joins("m2", "h2", "dan", true)
  h.put("Slot", "s1", [
    ("hall", Text("h1")),
    ("title", Text("an evening")),
    ("starts", Int(2_000_000L)),
  ])
  h.put("Slot", "s2", [
    ("hall", Text("h2")),
    ("title", Text("a morning")),
    ("starts", Int(2_000_000L)),
  ])
  h.booking("b1", "s1", "ann")
  h.booking("b2", "s2", "ben")
  h.put("Pass", "p1", [("slot", Text("s1")), ("code", Text("one"))])
  h.put("Pass", "p2", [("slot", Text("s2")), ("code", Text("two"))])
  h
}

///|
async fn Halls::joins(
  self : Halls,
  id : String,
  hall : String,
  person : String,
  here : Bool,
) -> Unit {
  self.put("Member", id, [
    ("hall", Text(hall)),
    ("person", Text(person)),
    ("here", Bool(here)),
  ])
}

///|
async fn Halls::booking(
  self : Halls,
  id : String,
  slot : String,
  guest : String,
) -> Unit {
  self.put("Booking", id, [
    ("slot", Text(slot)),
    ("guest", Text(guest)),
    ("price", Int(500L)),
    ("payout", Int(450L)),
    ("note", Null),
    ("state", Text("paying")),
  ])
}

///|
/// Puts a row there without a dispatch.
async fn Halls::put(
  self : Halls,
  entity : String,
  id : String,
  cells : Array[(String, @plan.Value)],
) -> Unit {
  put_row(self.env, self.tables, entity, id, cells)
}

///|
async fn put_row(
  env : @run.Env,
  tables : @land.Tables,
  entity : String,
  id : String,
  cells : Array[(String, @plan.Value)],
) -> Unit {
  let plan = env.program.entity(entity).unwrap()
  let names = [@names.column("id"), @names.own(Version), @names.own(LastEvent)]
  let types : Array[@plan.TypePlan] = [Id(entity), Int, Text(0, 9)]
  let values : Array[@plan.Value] = [Text(id), Int(1L), Text("e1")]
  for cell in cells {
    names.push(@names.column(cell.0))
    types.push(plan.column(cell.0).unwrap().ty)
    values.push(if cell.1 is Gone { Null } else { cell.1 })
  }
  for c in plan.columns {
    if tables.has_mark(entity, c.name) {
      names.push(@names.erased_mark(c.name))
      types.push(Bool)
      values.push(Bool(cells.iter().any(x => x.0 == c.name && x.1 is Gone)))
    }
  }
  let binds = []
  for i, v in values {
    binds.push(
      if v is Null {
        @driver.SqlValue::Null
      } else {
        tables.bind(types[i], v)
      },
    )
  }
  let at = types.mapi((i, ty) => tables.parameter(ty, i + 1))
  env.driver.execute(
    "INSERT INTO \{@names.table(entity)} (\{names.join(", ")}) VALUES (\{at.join(", ")})",
    binds,
  )
  |> ignore
}

///|
async fn Halls::set(
  self : Halls,
  entity : String,
  id : String,
  column : String,
  to : @plan.Value,
) -> Unit {
  let ty = program.entity(entity).unwrap().column(column).unwrap().ty
  self.env.driver.execute(
    "UPDATE \{@names.table(entity)} SET \{@names.column(column)} = \{self.tables.parameter(ty, 1)} WHERE \{@names.column("id")} = \{self.tables.parameter(Id(entity), 2)}",
    [self.tables.bind(ty, to), Text(id)],
  )
  |> ignore
}

///|
async fn Halls::remove(self : Halls, entity : String, id : String) -> Unit {
  self.env.driver.execute(
    "DELETE FROM \{@names.table(entity)} WHERE \{@names.column("id")} = \{self.tables.parameter(Id(entity), 1)}",
    [Text(id)],
  )
  |> ignore
}

///|
async fn[T] Halls::within(
  self : Halls,
  f : async (&@driver.TransactionConn) -> T,
) -> T {
  @driver.with_transaction(cap, self.env.driver, f)
}

///|
let door : @m.Door = @m.Door::new(cap)

///|
fn signed_in(id : String, until? : Int64) -> @m.By[Person] {
  let until = until.unwrap_or(2_000_000_000_000L)
  door.signed_in(someone, @m.Id::parse(id), until=@m.at_ms(until))
}

///|
fn member_as(person : String, id : String) -> @m.By[Member] {
  signed_in(person).acting(host, @m.Id::parse(id))
}

///|
/// The answer of a refusal, or what else came of it.
async fn[T] answer(f : async () -> T) -> String {
  try {
    let _ = f()
    "not refused"
  } catch {
    @run.Refused(plan, ..) => "\{plan.code} \{plan.status}"
    @run.Broken(why) => "broken: \{why}"
    @run.Stop::Outdated => "outdated"
    @run.Again(why) => "again: \{why}"
    e => "\{e}"
  }
}
