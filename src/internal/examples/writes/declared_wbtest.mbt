///|
let all : Array[@m.Module] = [bookings, check_ins, orders, pairings]

///|
fn plans(modules : Array[@m.Module]) -> Array[@plan.ModulePlan] {
  let cap = @kernel.Cap::mint()
  @m.plans_of_modules(modules, cap)
}

///|
test "nothing is wrong with these declarations" {
  @debug.assert_eq(@app.check_all(all), [])
}

///|
/// What the listing says is declared, and it does not tell how.
fn left_out(modules : Array[@m.Module]) -> Array[String] {
  let lines = @app.listing(modules).split("\n").map(l => l.to_owned()).collect()
  guard lines.search("== declared, and NOT TOLD HERE YET") is Some(at) else {
    return []
  }
  lines[at + 1:].iter().filter(l => l != "").collect()
}

///|
test "what is declared and the listing does not tell yet is named there, each by its name" {
  inspect(
    left_out(all).join("\n"),
    content=(
      #|AddSlots: a decision (decide=)
      #|AddSlots: what its decision refuses with (refuses)
      #|Board.no: a number counted within a group (sequence)
      #|Board: a key by which a row is handed back (replays=)
      #|Board: a key of two columns in any order (pair_key)
      #|Board: columns that are handed back (gives_back=)
      #|Board: rows removed with the one they refer to (on_remove=)
      #|Book: rules (does=)
      #|Book: what the caller is told (outcome=)
      #|Booking: a key that holds in some states only (while_=)
      #|Booking: what has to hold when a row comes into a state (gates=)
      #|CloseSlot: rules (does=)
      #|EditOffer.offer_id: the version the caller has looked at (seen=)
      #|EditOffer: a decision (decide=)
      #|EditOffer: a row written as a whole (rewrites)
      #|EditOffer: rules (does=)
      #|EditOffer: what its decision refuses with (refuses)
      #|EditSlot: rules (does=)
      #|Hire: a decision (decide=)
      #|IssuePass: a decision (decide=)
      #|Join: a decision (decide=)
      #|MakeOffer: a decision (decide=)
      #|MoneyIn: rules (does=)
      #|MoneyIn: that the same thing is done once (once=)
      #|MoneyIn: what holds among what is given (checks=)
      #|MoneyIn: what the caller is told (outcome=)
      #|Order.received: how a derived column is computed (compute)
      #|OrderLapses: a timer
      #|Pair.leg: what holds among the items of a record (checks=)
      #|Pair.screen: an item that is only noted (only_noted=)
      #|Pair.slot_id: the version the caller has looked at (seen=)
      #|Pair: a decision (decide=)
      #|Pair: digests its decision makes (digests)
      #|Pair: rows its decision reads (protects)
      #|Pair: rules (does=)
      #|Pair: what has to hold before anything is done (needs=)
      #|Pair: what its decision refuses with (refuses)
      #|Pair: what the caller is told (outcome=)
      #|Pairing.no: a number counted within a group (sequence)
      #|Pairing: a key by which a row is handed back (replays=)
      #|Pairing: a key of two columns in any order (pair_key)
      #|Pairing: columns that are handed back (gives_back=)
      #|Pairing: rows removed with the one they refer to (on_remove=)
      #|Pairing: what holds among its columns (checks=)
      #|PlaceOrder: rules (does=)
      #|PlaceOrder: that the same thing is done once (once=)
      #|PlaceOrder: what the caller is told (outcome=)
      #|SendRefund: a process
      #|ShowPass: rules (does=)
      #|ShowPass: what the caller is told (outcome=)
      #|Slot.taken: how a derived column is computed (compute)
      #|most_games: a setting
      #|orders: rules wired to what happens to a row (on)
      #|orders: where goes what could not be done (unfinished_..)
    ),
  )
}

///|
async test "none of what the listing leaves out keeps an application from being opened" {
  let trial = @trial.Trial::open(
    all,
    store=@app.sqlite(":memory:"),
    starts_at=start,
    settings=[most_games.set_to(3L)],
  )
  trial.close()
  // Put into service it has to be given what it asks for, and says so.
  assert_eq(
    opened(all),
    "open App::open: not given: setting most_games, digest key hints",
  )
}

///|
/// How it goes when these are opened with nothing besides.
async fn opened(modules : Array[@m.Module]) -> String {
  let (app, _) = @app.App::open(modules, store=@app.sqlite(":memory:")) catch {
    error => return told_of(error)
  }
  app.close()
  "opened"
}

///|
test "every rule has a name of its own, and every function is found by it" {
  let program = @check.program(plans(all))
  let names : Array[String] = []
  let judged = []
  program.steps(s => {
    names.push(s.name)
    for arm in s.arms {
      if arm.if_ is Judged(key, _, _, called~) {
        judged.push((key, called))
      }
    }
  })
  names.sort()
  inspect(
    names.join("\n"),
    content=(
      #|Book#1
      #|Pair#1
      #|Pair#2
      #|MoneyIn#1
      #|EditSlot#1
      #|ShowPass#1
      #|CloseSlot#1
      #|CloseSlot#2
      #|EditOffer#1
      #|PlaceOrder#1
      #|SendRefund failed#1
      #|SendRefund completed#1
      #|orders: OrderLapses due#1
      #|orders: Receipt.state enters late#1
    ),
  )
  @debug.debug_inspect(
    judged,
    content=(
      #|[(Judge("ShowPass#1", 1), "digest_matches")]
    ),
  )
  let cap = @kernel.Cap::mint()
  let codes = []
  for m in all {
    for key, code in m.codes(cap) {
      let fits = match (key, code) {
        (Decide(_), Decide(_)) | (Judge(_, _), Judge(_)) => true
        _ => false
      }
      assert_true(fits)
      codes.push(@debug.to_string(key))
    }
  }
  codes.sort()
  inspect(
    codes.join("\n"),
    content=(
      #|Decide("Hire")
      #|Decide("Join")
      #|Decide("Pair")
      #|Decide("AddSlots")
      #|Decide("EditOffer")
      #|Decide("IssuePass")
      #|Decide("MakeOffer")
      #|Judge("ShowPass#1", 1)
    ),
  )
}

///|
fn fingerprint(modules : Array[@m.Module]) -> String {
  @check.program(plans(modules)).fingerprint
}

///|
priv struct Big {
  n : @m.Field[Big, Int64, @m.Kept]
}

///|
fn big(starts : Int64, over~ : Int64 = 0) -> Array[@m.Module] {
  let big_pen : @m.Pen[Big] = @m.pen(
    @m.name("Big"),
    c => { n: c.kept("n", @m.int, starts~), },
    checks=b => {
      [@m.check(x => x[b.n].at_least(@m.lit(over)), or_refuse=too_late)]
    },
  )
  let big : @m.Entity[Big] = big_pen.entity()
  [@m.module_("big", [big.part()])]
}

///|
test "two applications have one fingerprint only where they say the same" {
  assert_eq(fingerprint(all), fingerprint(all))
  assert_not_eq(fingerprint(all), fingerprint([bookings, check_ins, orders]))
  // On js two that no `Double` can tell apart.
  assert_not_eq(
    fingerprint(big(9007199254740992)),
    fingerprint(big(9007199254740993)),
  )
  assert_not_eq(
    fingerprint(big(0, over=9007199254740992)),
    fingerprint(big(0, over=9007199254740993)),
  )
  assert_eq(fingerprint(big(1)).length(), 64)
}

///|
/// Hands out what a test put there, and writes down what it was asked.
priv struct Rows {
  asked : Array[String]
  slot : @plan.Stored?
  held : @plan.Stored?
  others : Array[@plan.Stored]
}

///|
fn stored(entity : String, id : String, cells : @plan.Cells) -> @plan.Stored {
  { key: { entity, id, }, cells, version: 1, event: "e", }
}

///|
impl @code.Port for Rows with fn one(self, place, id) {
  self.asked.push("one \{place} \{id}")
  self.slot
}

///|
impl @code.Port for Rows with fn one_by(self, place, cells) {
  let cells = cells.iter().map(c => "\{c.0}=\{@debug.to_string(c.1)}").collect()
  self.asked.push("one_by \{place} \{cells.join(" ")}")
  self.held
}

///|
impl @code.Port for Rows with fn many(_, _, ids) {
  ids.map(_ => None)
}

///|
impl @code.Port for Rows with fn all(self, place, anchor, except~) {
  self.asked.push("all \{place} \{anchor} but \{@debug.to_string(except)}")
  self.others
}

///|
impl @code.Port for Rows with fn peek(_, _, _) {
  None
}

///|
impl @code.Port for Rows with fn old(_, _, _) {
  None
}

///|
impl @code.Port for Rows with fn caller(_, entity) {
  "the \{entity}"
}

///|
impl @code.Port for Rows with fn took(self, item) {
  self.asked.push("took \{item}")
}

///|
impl @code.Port for Rows with fn now(_) {
  1000
}

///|
impl @code.Port for Rows with fn received(_) {
  900
}

///|
impl @code.Port for Rows with fn digest(_, key, text) {
  "\{key}(\{text})"
}

///|
impl @code.Port for Rows with fn setting(_, _) {
  Int(2)
}

///|
impl @code.Port for Rows with fn number(_, entity) {
  "new \{entity}"
}

///|
impl @code.Port for Rows with fn random_code(_, length~, among~) {
  ignore(among)
  "7".repeat(length)
}

///|
/// Runs the decision of `Pair` and tells what it handed over, or why it did not.
async fn decided(rows : Rows, as_ : Doing) -> String {
  let codes = pairings.codes(@kernel.Cap::mint())
  guard codes.get(Decide("Pair")) is Some(Decide(run)) else { fail("no code") }
  doing.val = as_
  let said = try
    run(rows, {
      "slot_id": Text("s1"),
      "other": Text("u2"),
      "hint": Text("knights"),
      "screen": Text("small"),
      "leg": One({ "minutes": Int(5) }),
    })
  catch {
    @code.Declined(why) => "refused: \{why.code}"
    @code.Misused(why) => "misused: \{why}"
    e => raise e
  } noraise {
    given => @debug.to_string(given)
  }
  doing.val = AsItShould
  said
}

///|
fn rows(others~ : Int32 = 0, slot~ : Bool = true) -> Rows {
  {
    asked: [],
    slot: if slot {
      Some(stored("Slot", "s1", { "capacity": Int(9) }))
    } else {
      None
    },
    held: Some(stored("Booking", "b1", { "state": Text("held") })),
    others: Array::make(others, stored("Pairing", "p", { "hint": Text("") })),
  }
}

///|
async test "a decision reads what it declared and hands over rows" {
  let r = rows()
  inspect(
    decided(r, AsItShould),
    content=(
      #|[
      #|  Append(
      #|    entity="Pairing",
      #|    id=Some("new Pairing"),
      #|    {
      #|      "slot_id": Text("s1"),
      #|      "a": Text("the User"),
      #|      "b": Text("u2"),
      #|      "hint": Text("hints(knights)"),
      #|      "at": Int(1000),
      #|    },
      #|  ),
      #|]
    ),
  )
  inspect(
    r.asked.join("\n"),
    content=(
      #|took slot_id
      #|one 0 s1
      #|took slot_id
      #|one_by 1 slot_id=Text("s1") guest=Text("the User")
      #|took slot_id
      #|took other
      #|all 2 s1 but Some(("a", "u2"))
      #|took hint
      #|took slot_id
      #|took other
    ),
  )
}

///|
async test "a decision refuses with what it declared" {
  inspect(
    decided(rows(slot=false), AsItShould),
    content=(
      #|refused: too_late
    ),
  )
  // The setting says two.
  inspect(
    decided(rows(others=2), AsItShould),
    content=(
      #|refused: too_late
    ),
  )
}

///|
async test "a decision that does what it may not ends with the reason" {
  inspect(
    decided(rows(), ReadsMore),
    content=(
      #|misused: Slot.title is not among the columns that were declared to be read
    ),
  )
  inspect(
    decided(rows(), GivesTwice),
    content=(
      #|misused: Pairing.at is given twice
    ),
  )
  inspect(
    decided(rows(), GivesTooLong),
    content=(
      #|misused: Pairing.hint is given a value that is not text of at most 200 characters
    ),
  )
}

///|
/// Conditions that were there before may ask what is new as well.
priv struct Look {
  slot : @m.Field[Look, @m.Id[Slot], @m.Told]
}

///|
priv struct Mine {
  id : @m.Field[Mine, @m.Id[Slot], @m.Shown]
}

///|
/// How it goes when an application is opened that asks this at one of the places where a statement for
/// the database is made of it: whether the caller counts, whose the row is that a payload names, what a
/// policy lets through, what a query asks for and in which order, what is waited for.
async fn asking(
  store : @app.Store,
  live~ : (@m.Me[@m.Plain, User]) -> @m.Expr[@m.Plain, @m.Plain, Bool] = x => {
    x[user.f.name].unless_erased(_ => @m.lit(true), if_erased=false)
  },
  mine~ : (@m.Line[Slot, @m.Reader]) -> @m.Expr[Slot, @m.Reader, Bool] = _ => {
    @m.lit(true)
  },
  allows~ : (@m.Line[Slot, @m.Reader]) -> @m.Expr[Slot, @m.Reader, Bool] = _ => {
    @m.lit(true)
  },
  where_~ : (@m.Line[Slot, Mine]) -> @m.Expr[Slot, Mine, Bool] = _ => {
    @m.lit(true)
  },
  order~ : (@m.Line[Slot, Mine]) -> @m.Order[Slot, Mine] = s => {
    @m.sorted([s.id().asc()])
  },
  until~ : (@m.Line[Mine, Mine]) -> @m.Expr[Mine, Mine, Bool] = _ => {
    @m.lit(true)
  },
  at_most~ : Int32 = 1,
  listed~ : (@m.Query[Mine]) -> Array[@m.Part] = q => [q.part()],
) -> String {
  let him = @m.callers("him", of=user, live=x => [(live(x), too_late)])
  let look : @m.Interaction[Look, Unit, User] = @m.interaction(
    "Look",
    who=him,
    outcome=@m.done(),
    i => {
      slot: i.arg_id(
        "slot_id",
        slot.name,
        @m.mine((s, me) => is_owner(s, me) & mine(s)),
      ),
    },
  )
  let his_own = @m.grant(
    "his_own",
    of=slot,
    to=him,
    allows=(s, me) => is_owner(s, me) & allows(s),
    shows=_ => [slot.f.title.see()],
  )
  let my_slots : @m.Query[Mine] = @m.query(
    "my_slots",
    of=slot,
    under=[his_own],
    at_most~,
    q => { id: q.id(), },
    where_=(s, _, _) => where_(s),
    order=(s, _, _) => order(s),
  )
  let come = @m.wait("come", on=my_slots, until~)
  let trial = @trial.Trial::open(
    [
      @m.module_(
        "m",
        [
          user.part(),
          slot.part(),
          booking.part(),
          look.part(),
          come.part(),
          most_games.part(),
          ..listed(my_slots),
        ],
        wires=counts_taken,
      ),
    ],
    store~,
    starts_at=start,
    settings=[most_games.set_to(3L)],
  ) catch {
    error => return told_of(error)
  }
  trial.close()
  "opened"
}

///|
/// Something of the calendar.
fn[H, V] after_noon(now : @m.Expr[H, V, @m.Time]) -> @m.Expr[H, V, Bool] {
  @m.lit(720L).less(now.minute_of_day(@m.lit(@m.zone("Asia/Tokyo"))))
}

///|
fn[H, V] by_setting() -> @m.Expr[H, V, Bool] {
  @m.lit(1L).less(most_games.now())
}

///|
priv struct Spot {
  at : @m.Field[Spot, @m.Vector, @m.Fixed]
}

///|
priv struct Near {
  id : @m.Field[Near, @m.Id[Spot], @m.Shown]
}

///|
/// The same of the one order that takes a column of its own kind.
async fn asking_the_nearest(store : @app.Store) -> String {
  let spot_pen : @m.Pen[Spot] = @m.pen(@m.name("Spot"), c => {
    at: c.col("at", @m.vector(2)),
  })
  let spot : @m.Entity[Spot] = spot_pen.entity()
  let seen = @m.grant("seen", of=spot, to=me, allows=(_, _) => @m.lit(true), shows=_ => {
    [spot.f.at.see()]
  })
  let near : @m.Query[Near] = @m.query(
    "near",
    of=spot,
    under=[seen],
    at_most=1,
    q => { id: q.id(), },
    order=(s, _, _) => @m.nearest(s[spot.f.at], to=s[spot.f.at]),
  )
  let trial = @trial.Trial::open(
    [@m.module_("m", [user.part(), spot.part(), near.part()])],
    store~,
    starts_at=start,
  ) catch {
    error => return told_of(error)
  }
  trial.close()
  "opened"
}

///|
priv enum Way {
  ByTitle
  ByHour
}

///|
impl @m.Choice for Way with fn text(self) {
  match self {
    ByTitle => "by_title"
    ByHour => "by_hour"
  }
}

///|
priv struct Turned {
  way : @m.Field[Turned, Way, @m.Given]
  id : @m.Field[Turned, @m.Id[Slot], @m.Shown]
}

///|
/// The same of the second of two orders he may choose from.
async fn asking_in_the_order_he_chooses(store : @app.Store) -> String {
  let seen = @m.grant(
    "seen",
    of=slot,
    to=me,
    allows=(s, me) => is_owner(s, me),
    shows=_ => [slot.f.title.see()],
  )
  let turned : @m.Query[Turned] = @m.query(
    "turned",
    of=slot,
    under=[seen],
    at_most=1,
    q => { way: q.arg("way", @m.one_of([ByTitle, ByHour])), id: q.id(), },
    order=(s, a, q) => {
      a.choose(q.way, all=[ByTitle, ByHour], way => {
        match way {
          ByTitle => [s[slot.f.title].asc()]
          ByHour => [after_noon(s.now()).asc()]
        }
      })
    },
  )
  opening(store, [turned.part()])
}

///|
/// The same of whoever looks after what was not done.
async fn asking_who_looks_after_it(store : @app.Store) -> String {
  let late_riser = @m.callers("late_riser", of=user, live=x => {
    [(after_noon(x.now()), too_late)]
  })
  opening(store, [@m.unfinished_goes_to(late_riser).part()])
}

///|
/// How it goes with these besides.
async fn opening(store : @app.Store, more : Array[@m.Part]) -> String {
  let trial = @trial.Trial::open(
    [
      @m.module_(
        "m",
        [user.part(), slot.part(), booking.part(), most_games.part(), ..more],
        wires=counts_taken,
      ),
    ],
    store~,
    starts_at=start,
    settings=[most_games.set_to(3L)],
  ) catch {
    error => return told_of(error)
  }
  trial.close()
  "opened"
}

///|
async test "what the database cannot be asked refuses the application, wherever it is asked" {
  let newborn = @m.condition("newborn", of=slot, s => s.newborn())
  let quick = @m.condition("quick", of=slot, s => {
    s.now().since(s.received()).less(@m.lit(@m.days(1)))
  })
  let late = @m.condition("late", of=slot, s => {
    s.now(even_late="so be it").since(s.now()).less(@m.lit(@m.days(1)))
  })
  let store = @app.sqlite(":memory:")
  assert_eq(asking(store), "opened")
  assert_eq(asking(store, mine=s => s.holds(late)), "opened")
  assert_eq(asking(store, allows=s => s.holds(late)), "opened")
  assert_eq(asking(store, where_=s => s.holds(late)), "opened")
  // It is told before anything is asked of the database, so there need not be one.
  for store in [store, @app.postgres("postgresql://127.0.0.1:1/none")] {
    let told = [
      ("born, whose it is", asking(store, mine=s => s.holds(newborn))),
      ("born, a policy", asking(store, allows=s => s.holds(newborn))),
      ("born, a query", asking(store, where_=s => s.holds(newborn))),
      ("received, whose it is", asking(store, mine=s => s.holds(quick))),
      ("received, a policy", asking(store, allows=s => s.holds(quick))),
      ("received, a query", asking(store, where_=s => s.holds(quick))),
      ("setting, live", asking(store, live=_ => by_setting())),
      ("setting, whose it is", asking(store, mine=_ => by_setting())),
      ("setting, a policy", asking(store, allows=_ => by_setting())),
      ("setting, a query", asking(store, where_=_ => by_setting())),
      ("calendar, live", asking(store, live=x => after_noon(x.now()))),
      ("calendar, whose it is", asking(store, mine=s => after_noon(s.now()))),
      ("calendar, a policy", asking(store, allows=s => after_noon(s.now()))),
      ("calendar, a query", asking(store, where_=s => after_noon(s.now()))),
      (
        "calendar, an order",
        asking(store, order=s => @m.sorted([after_noon(s.now()).asc()])),
      ),
      ("calendar, a wait", asking(store, until=s => after_noon(s.now()))),
      ("the nearest", asking_the_nearest(store)),
      ("one of several orders", asking_in_the_order_he_chooses(store)),
      ("who looks after it", asking_who_looks_after_it(store)),
    ]
    inspect(
      told.map(t => "\{t.0}: \{t.1}").join("\n"),
      content=(
        #|born, whose it is: open Look.slot_id: whether a row was made in this dispatch (newborn) cannot be asked of the database yet
        #|born, a policy: open his_own: whether a row was made in this dispatch (newborn) cannot be asked of the database yet
        #|born, a query: open my_slots: whether a row was made in this dispatch (newborn) cannot be asked of the database yet
        #|received, whose it is: open Look.slot_id: when it was received (received) cannot be asked of the database yet
        #|received, a policy: open his_own: when it was received (received) cannot be asked of the database yet
        #|received, a query: open my_slots: when it was received (received) cannot be asked of the database yet
        #|setting, live: open him: the setting most_games cannot be asked of the database yet
        #|setting, whose it is: open Look.slot_id: the setting most_games cannot be asked of the database yet
        #|setting, a policy: open his_own: the setting most_games cannot be asked of the database yet
        #|setting, a query: open my_slots: the setting most_games cannot be asked of the database yet
        #|calendar, live: open him: the day or the time of day in a time zone (date, weekday, minute_of_day, at, plus_days) cannot be asked of the database yet
        #|calendar, whose it is: open Look.slot_id: the day or the time of day in a time zone (date, weekday, minute_of_day, at, plus_days) cannot be asked of the database yet
        #|calendar, a policy: open his_own: the day or the time of day in a time zone (date, weekday, minute_of_day, at, plus_days) cannot be asked of the database yet
        #|calendar, a query: open my_slots: the day or the time of day in a time zone (date, weekday, minute_of_day, at, plus_days) cannot be asked of the database yet
        #|calendar, an order: open my_slots: the day or the time of day in a time zone (date, weekday, minute_of_day, at, plus_days) cannot be asked of the database yet
        #|calendar, a wait: open come: the day or the time of day in a time zone (date, weekday, minute_of_day, at, plus_days) cannot be asked of the database yet
        #|the nearest: open near: which rows are the nearest (nearest) cannot be asked of the database yet
        #|one of several orders: open turned: the day or the time of day in a time zone (date, weekday, minute_of_day, at, plus_days) cannot be asked of the database yet
        #|who looks after it: open late_riser: the day or the time of day in a time zone (date, weekday, minute_of_day, at, plus_days) cannot be asked of the database yet
      ),
    )
  }
}

///|
/// A query that is in no module cannot be asked, so what waits on it would break off whenever it is come to.
async test "a wait that could never be waited refuses the application" {
  let store = @app.sqlite(":memory:")
  let told = [
    ("of one row, listed", asking(store)),
    ("of two rows", asking(store, at_most=2)),
    ("of one row, not listed", asking(store, listed=_ => [])),
    ("of two rows, not listed", asking(store, at_most=2, listed=_ => [])),
  ]
  inspect(
    told.map(t => "\{t.0}: \{t.1}").join("\n"),
    content=(
      #|of one row, listed: opened
      #|of two rows: open come: come: only a query of one row can be waited for
      #|of one row, not listed: open come: it waits on the query my_slots, which is in no module: list its part in one
      #|of two rows, not listed: open come: it waits on the query my_slots, which is in no module: list its part in one
    ),
  )
}
