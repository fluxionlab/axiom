///|
let all : Array[@m.Module] = [bookings, check_ins, orders, pairings]

///|
fn plans(modules : Array[@m.Module]) -> Array[@plan.ModulePlan] {
  let cap = @kernel.Cap::mint()
  modules.map(m => m.plan(cap))
}

///|
test "nothing is wrong with these declarations" {
  @debug.assert_eq(@app.check_all(all), [])
}

///|
/// What an application with these modules is refused with, but for the one sentence every one is.
async fn refused(modules : Array[@m.Module]) -> Array[String] {
  try @app.App::open(modules, store=@app.sqlite(":memory:")) catch {
    Rejected(found) => found.filter(f => f.at != "App::open").map(f => "\{f}")
  } noraise {
    _ => ["opened"]
  }
}

///|
async test "what is declared and cannot be done yet is refused, each by its name" {
  let said = refused(all)
  inspect(
    said.join("\n"),
    content=(
      #|open Booking: this version of the framework cannot do this yet: a key that holds in some states only (while_=)
      #|open Booking: this version of the framework cannot do this yet: what has to hold when a row comes into a state (gates=)
      #|open Join: this version of the framework cannot do this yet: a decision (decide=)
      #|open AddSlots: this version of the framework cannot do this yet: what its decision refuses with (refuses)
      #|open AddSlots: this version of the framework cannot do this yet: a decision (decide=)
      #|open EditSlot: this version of the framework cannot do this yet: rules (does=)
      #|open Book: this version of the framework cannot do this yet: what the caller is told (outcome=)
      #|open Book: this version of the framework cannot do this yet: rules (does=)
      #|open CloseSlot: this version of the framework cannot do this yet: rules (does=)
      #|open Slot.taken: this version of the framework cannot do this yet: how a derived column is computed (compute)
      #|open IssuePass: this version of the framework cannot do this yet: a decision (decide=)
      #|open ShowPass: this version of the framework cannot do this yet: what the caller is told (outcome=)
      #|open ShowPass: this version of the framework cannot do this yet: rules (does=)
      #|open MakeOffer: this version of the framework cannot do this yet: a decision (decide=)
      #|open EditOffer.offer_id: this version of the framework cannot do this yet: the version the caller has looked at (seen=)
      #|open EditOffer: this version of the framework cannot do this yet: a row written as a whole (rewrites)
      #|open EditOffer: this version of the framework cannot do this yet: what its decision refuses with (refuses)
      #|open EditOffer: this version of the framework cannot do this yet: a decision (decide=)
      #|open EditOffer: this version of the framework cannot do this yet: rules (does=)
      #|open PlaceOrder: this version of the framework cannot do this yet: that the same thing is done once (once=)
      #|open PlaceOrder: this version of the framework cannot do this yet: what the caller is told (outcome=)
      #|open PlaceOrder: this version of the framework cannot do this yet: rules (does=)
      #|open MoneyIn: this version of the framework cannot do this yet: what holds among what is given (checks=)
      #|open MoneyIn: this version of the framework cannot do this yet: that the same thing is done once (once=)
      #|open MoneyIn: this version of the framework cannot do this yet: what the caller is told (outcome=)
      #|open MoneyIn: this version of the framework cannot do this yet: rules (does=)
      #|open SendRefund: this version of the framework cannot do this yet: a process
      #|open OrderLapses: this version of the framework cannot do this yet: a timer
      #|open Hire: this version of the framework cannot do this yet: a decision (decide=)
      #|open orders: this version of the framework cannot do this yet: where goes what could not be done (unfinished_..)
      #|open orders: this version of the framework cannot do this yet: rules wired to what happens to a row (on)
      #|open Order.received: this version of the framework cannot do this yet: how a derived column is computed (compute)
      #|open orders: this version of the framework cannot do this yet: the record of every dispatch (each_dispatch)
      #|open Pairing.no: this version of the framework cannot do this yet: a number counted within a group (sequence)
      #|open Pairing: this version of the framework cannot do this yet: a key by which a row is handed back (replays=)
      #|open Pairing: this version of the framework cannot do this yet: columns that are handed back (gives_back=)
      #|open Pairing: this version of the framework cannot do this yet: a key of two columns in any order (pair_key)
      #|open Pairing: this version of the framework cannot do this yet: what holds among its columns (checks=)
      #|open Pairing: this version of the framework cannot do this yet: rows removed with the one they refer to (on_remove=)
      #|open Pair.slot_id: this version of the framework cannot do this yet: the version the caller has looked at (seen=)
      #|open Pair.screen: this version of the framework cannot do this yet: an item that is only noted (only_noted=)
      #|open Pair.leg: this version of the framework cannot do this yet: what holds among the items of a record (checks=)
      #|open Pair: this version of the framework cannot do this yet: what has to hold before anything is done (needs=)
      #|open Pair: this version of the framework cannot do this yet: what the caller is told (outcome=)
      #|open Pair: this version of the framework cannot do this yet: rows its decision reads (protects)
      #|open Pair: this version of the framework cannot do this yet: what its decision refuses with (refuses)
      #|open Pair: this version of the framework cannot do this yet: digests its decision makes (digests)
      #|open Pair: this version of the framework cannot do this yet: a decision (decide=)
      #|open Pair: this version of the framework cannot do this yet: rules (does=)
      #|open most_games: this version of the framework cannot do this yet: a setting
    ),
  )
}

///|
async test "the listing says what it leaves out" {
  let listing = @app.listing(all)
  for line in refused(all) {
    let what = line
      .replace(old="open ", new="")
      .replace(old="this version of the framework cannot do this yet: ", new="")
    assert_true(listing.contains(what), msg=what)
  }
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
      #|OrderLapses due#1
      #|SendRefund failed#1
      #|SendRefund completed#1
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
        (Decide(_), Decide(_))
        | (Judge(_, _), Judge(_))
        | (Audit(_), Audit(_)) => true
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
      #|Audit("Audit")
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
  let big : @m.Entity[Big] = @m.entity(
    @m.name("Big"),
    c => { n: c.kept("n", @m.int, starts~), },
    checks=b => {
      [@m.check(x => x[b.n].at_least(@m.lit(over)), or_refuse=too_late)]
    },
  )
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
async test "what a condition asks and nothing answers yet is refused too" {
  let asks = (
    who : @m.Who[User],
    cond : (@m.Host[Slot, @m.Named]) -> @m.Expr[Slot, @m.Named, Bool],
  ) => {
    let held = @m.condition("held", of=slot, cond)
    let look : @m.Interaction[Look, Unit, User] = @m.interaction(
      "Look",
      who~,
      outcome=@m.done(),
      i => {
        slot: i.arg_id(
          "slot_id",
          slot.name,
          @m.mine((s, me) => is_owner(s, me) & s.holds(held)),
        ),
      },
      does=(_, _) => [],
    )
    refused([
      @m.module_("m", [user.part(), look.part()]),
      @m.module_("n", [slot.part()]),
    ])
  }
  let few = @m.callers("few", of=user, live=_ => {
    [(@m.lit(1L).less(most_games.now()), too_late)]
  })
  let second = @m.day_number(1L)
  let old : (@m.Host[Slot, @m.Named]) -> @m.Expr[Slot, @m.Named, Bool] = s => {
    s[slot.f.capacity].less(@m.lit(5))
  }
  let said = [
    ..asks(me, s => s.newborn()),
    ..asks(me, s => s.received().less(s.now(even_late="so be it"))),
    ..asks(me, s => s[slot.f.capacity].less(most_games.now())),
    ..asks(few, old),
    ..asks(me, s => {
      s.now().date(@m.lit(@m.zone("Asia/Tokyo"))).less(@m.lit(second))
    }),
  ]
  inspect(
    said.join("\n"),
    content=(
      #|open Look.slot_id: this version of the framework cannot do this yet: whether a row was made in this dispatch (newborn)
      #|open Look.slot_id: this version of the framework cannot do this yet: when it was received (received)
      #|open Look.slot_id: this version of the framework cannot do this yet: the moment it is done, however late (even_late=)
      #|open Look.slot_id: this version of the framework cannot do this yet: a setting
      #|open few: this version of the framework cannot do this yet: a setting
      #|open Look.slot_id: this version of the framework cannot do this yet: the day or the time of day in a time zone (date, weekday, minute_of_day, at, plus_days)
    ),
  )
  // Nothing new in it: only the last word is left, that nothing can be dispatched yet.
  @debug.assert_eq(asks(me, old), [])
}
