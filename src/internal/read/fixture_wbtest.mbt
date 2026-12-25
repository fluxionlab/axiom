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
let person_name : @m.Name[Person] = @m.name("Person")

///|
let hall_name : @m.Name[Hall] = @m.name("Hall")

///|
let slot_name : @m.Name[Slot] = @m.name("Slot")

///|
let person : @m.Entity[Person] = @m.entity(person_name, c => {
  nick: c.mutable("nick", said()),
  standing: c.state("standing", all=[Standing::Active, Suspended], born=[Active]),
})

///|
let hall : @m.Entity[Hall] = @m.entity(hall_name, c => {
  name: c.col("name", said()),
})

///|
let of_hall : @m.Entity[Member] = @m.entity(@m.name("Member"), c => {
  hall: c.refers("hall", hall_name),
  person: c.refers("person", person_name),
  here: c.mutable("here", @m.bool),
})

///|
let slot : @m.Entity[Slot] = @m.entity(slot_name, c => {
  hall: c.refers("hall", hall_name),
  title: c.mutable("title", said()),
  starts: c.col("starts", @m.time),
})

///|
let booking : @m.Entity[Booking] = @m.entity(@m.name("Booking"), c => {
  slot: c.refers("slot", slot_name),
  guest: c.caller("guest", person_name),
  price: c.col("price", @m.int),
  payout: c.col("payout", @m.int),
  note: c.col("note", @m.opt(said())),
  state: c.state("state", all=[Booked::Paying, Held, Cancelled], born=[Paying]),
})

///|
let someone : @m.Who[Person] = @m.callers("someone", of=person, live=me => {
  [(me[person.f.standing].among([Active]), @m.refusal("suspended", status=403))]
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
let entities : Array[@plan.EntityPlan] = @m.module_("halls", [
  person.part(),
  hall.part(),
  of_hall.part(),
  slot.part(),
  booking.part(),
]).plan(cap).parts.filter_map(p => if p is Entity(e) { Some(e) } else { None })

///|
/// A clock that goes on only when somebody sleeps, by as long as he sleeps, and keeps what it was
/// asked for. `on_sleep` is what happens in the meantime.
priv struct Dial {
  mut ms : Int64
  slept : Array[Int64]
  mut on_sleep : async (Int32) -> Unit
}

///|
fn dial() -> Dial {
  { ms: 1_000_000L, slept: [], on_sleep: _ => (), }
}

///|
impl @run.Clock for Dial with fn now(self) {
  self.ms
}

///|
impl @run.Clock for Dial with fn sleep(self, ms) {
  self.slept.push(ms)
  (self.on_sleep)(self.slept.length())
  self.ms += ms
}

///|
/// The driver of a test. It tells which statement was refused, which the application is never told,
/// and `after_query` is done once a query has come back.
priv struct Watched {
  driver : &@driver.DatabaseDriver
  asked : Array[String]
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
/// One database with the tables of the example and some rows.
priv struct Stand {
  driver : Watched
  clock : Dial
  bells : Bells
  site : Site
}

///|
/// The tables as `internal/land` makes them, the references and the indexes left out.
async fn make_tables(
  driver : &@driver.DatabaseDriver,
  entities : Array[@plan.EntityPlan],
) -> Unit {
  let pg = driver.dialect() is Postgres
  let text = if pg { "text COLLATE \"C\"" } else { "TEXT" }
  let whole = if pg { "bigint" } else { "INTEGER" }
  for e in entities {
    let lines = [
      "\{column("id")} \{text} NOT NULL PRIMARY KEY",
      "\{version} \{whole} NOT NULL",
    ]
    for c in e.columns {
      let ty = match c.ty.bare() {
        Int | Time | Span | Decimal(_, _) => whole
        Bool => if pg { "boolean" } else { "INTEGER" }
        _ => text
      }
      let none = c.ty.nullable() || c.ty.personal()
      lines.push(
        "\{column(c.name)} \{ty}\{if none { "" } else { " NOT NULL" }}",
      )
    }
    driver.execute(
      "CREATE TABLE \{table(e.name)} (\{lines.join(", ")})\{if pg { "" } else { " STRICT" }}",
      [],
    )
    |> ignore
  }
}

///|
async fn Stand::put(
  self : Stand,
  of : String,
  id : String,
  cells : Array[(String, @plan.Value)],
) -> Unit {
  put(self.driver, of, id, cells)
}

///|
/// Puts a row there, in the place of the one with this id.
async fn put(
  driver : &@driver.DatabaseDriver,
  of : String,
  id : String,
  cells : Array[(String, @plan.Value)],
) -> Unit {
  let e = entities.iter().find_first(e => e.name == of).unwrap()
  let dialect = driver.dialect()
  let at = (n : Int32) => dialect.placeholder(n)
  driver.execute("DELETE FROM \{table(of)} WHERE \{column("id")} = \{at(1)}", [
    Text(id),
  ])
  |> ignore
  let names = [column("id"), version]
  let values : Array[@driver.SqlValue] = [Text(id), Int(1L)]
  for c in cells {
    names.push(column(c.0))
    values.push(bound(e.column(c.0).unwrap().ty, c.1))
  }
  driver.execute(
    "INSERT INTO \{table(of)} (\{names.join(", ")}) VALUES (\{values.mapi((i, _) => at(i + 1)).join(", ")})",
    values,
  )
  |> ignore
}

///|
async fn set_state(
  driver : &@driver.DatabaseDriver,
  of : String,
  id : String,
  column_ : String,
  to : String,
) -> Unit {
  let dialect = driver.dialect()
  driver.execute(
    "UPDATE \{table(of)} SET \{column(column_)} = \{dialect.placeholder(1)}, \{version} = \{version} + 1 WHERE \{column("id")} = \{dialect.placeholder(2)}",
    [Text(to), Text(id)],
  )
  |> ignore
}

///|
async fn stand(driver : &@driver.DatabaseDriver) -> Stand {
  let driver : Watched = { driver, asked: [], after_query: _ => (), }
  let clock = dial()
  let program = { ..@plan.Program::empty(), entities, }
  make_tables(driver, entities)
  let s : Stand = {
    driver,
    clock,
    bells: Bells::new(),
    site: { driver, program, clock, },
  }
  for who in ["ann", "ben", "cat"] {
    s.put("Person", who, [("nick", Text(who)), ("standing", Text("active"))])
  }
  s.put("Hall", "h1", [("name", Text("the old hall"))])
  s.put("Hall", "h2", [("name", Text("the new hall"))])
  s.put("Member", "m1", [
    ("hall", Text("h1")),
    ("person", Text("ben")),
    ("here", Bool(true)),
  ])
  s.put("Slot", "s1", [
    ("hall", Text("h1")),
    ("title", Text("an evening")),
    ("starts", Int(2_000_000L)),
  ])
  s.put("Booking", "b1", [
    ("slot", Text("s1")),
    ("guest", Text("ann")),
    ("price", Int(500L)),
    ("payout", Int(450L)),
    ("note", Null),
    ("state", Text("paying")),
  ])
  s
}

///|
let door : @m.Door = @m.Door::new(cap)

///|
fn signed_in(id : String, until~ : Int64 = 9_000_000L) -> @m.By[Person] {
  door.signed_in(someone, @m.Id::parse(id), until=@m.at_ms(until))
}

///|
fn booking_arg(id : String) -> @plan.Cells {
  Map([("booking", Text(id))])
}

///|
/// What an application has in its hands: each column by the field it was declared with.
fn[Q] got(q : @m.Query[Q], seen : Seen) -> @m.Got[Q] {
  let plan = q.plan(cap)
  let values : Map[String, @plan.Value] = Map([])
  for i, show in plan.shows {
    let v = seen.shows[i]
    values[show.name] = if show.what is Column(_, if_visible=true) {
      match v {
        Value(v) => Many([v])
        Hidden => Many([])
      }
    } else {
      guard v is Value(v) else {
        abort("a column every policy shows is hidden")
      }
      v
    }
  }
  q.got(values, cap)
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
    e => "\{e}"
  }
}
