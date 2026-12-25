///|
async fn sqlite(f : async (Stand) -> Unit) -> Unit {
  let driver = @driver.SqliteDriver::open_memory()
  defer (@async.protect_from_cancel(() => @driver.DatabaseDriver::close(driver)) catch {
    _ => ()
  })
  f(stand(driver))
}

///|
async fn Stand::one(
  self : Stand,
  by : @plan.ByPlan,
  booking : String,
) -> @m.Got[OneBooking]? {
  let looked = self.site.look(
    by,
    one_booking.plan(cap),
    booking_arg(booking),
    until=None,
  )
  match looked.rows {
    [] => None
    [row, ..] => Some(got(one_booking, row.0))
  }
}

///|
async fn who_sees_what(s : Stand) -> Unit {
  let f = one_booking.f
  let ann = signed_in("ann")
  let hers = s.one(ann.plan(cap), "b1").unwrap()
  assert_true(hers[f.state] is Paying)
  assert_eq(hers[f.price], 500L)
  assert_eq(hers[f.title], "an evening")
  assert_true(hers[f.payout] is Hidden)
  // By another policy the same row shows more.
  let ben = signed_in("ben")
  let his = s.one(ben.acting(host, @m.Id::parse("m1")).plan(cap), "b1").unwrap()
  assert_true(his[f.payout] is Visible(450L))
  // Somebody else is told there is none, and so is who asks for one that is not there.
  assert_true(s.one(signed_in("cat").plan(cap), "b1") is None)
  assert_true(s.one(ann.plan(cap), "b9") is None)
  // As himself he is not of the hall.
  assert_true(s.one(ben.plan(cap), "b1") is None)
}

///|
async fn who_is_refused(s : Stand) -> Unit {
  let ask = (by : @plan.ByPlan) => answer(() => s.one(by, "b1"))
  inspect(ask(@m.not_signed_in.plan(cap)), content="sign_in_required 401")
  inspect(ask(door.system("sweep").plan(cap)), content="not_allowed 403")
  inspect(ask(signed_in("nobody").plan(cap)), content="suspended 403")
  inspect(
    ask(signed_in("ann", until=1_000_000L).plan(cap)),
    content="sign_in_expired 401",
  )
  // The row he says he acts through is somebody else's, and not even what he sees as himself is
  // handed over.
  inspect(
    ask(signed_in("ann").acting(host, @m.Id::parse("m1")).plan(cap)),
    content="not_a_member 403",
  )
  // One who no longer counts himself does not count as a member either.
  let ben = signed_in("ben").acting(host, @m.Id::parse("m1")).plan(cap)
  set_state(s.driver, "Person", "ben", "standing", "suspended")
  inspect(ask(ben), content="suspended 403")
  set_state(s.driver, "Person", "ben", "standing", "active")
  inspect(ask(ben), content="not refused")
}

///|
async fn Stand::wait(
  self : Stand,
  by : @plan.ByPlan,
  booking : String,
  within : Int64,
) -> String {
  let waited = self.site.wait(
    self.bells,
    by,
    payment_done.plan(cap),
    booking_arg(booking),
    within~,
  )
  let state = (row : Seen) => {
    @m.Choice::text(got(one_booking, row)[one_booking.f.state])
  }
  match waited {
    Ready(row) => "ready \{state(row)}"
    NotYet(row) => "not yet \{state(row)}"
    NotThere => "not there"
  }
}

///|
/// What an engine does once it has committed.
async fn Stand::pay(self : Stand) -> Unit {
  set_state(self.driver, "Booking", "b1", "state", "held")
  self.bells.ring(["Booking"])
}

///|
async fn a_ring_wakes_him(s : Stand) -> Unit {
  let ann = signed_in("ann").plan(cap)
  // The payment comes in while he waits for the third time.
  s.clock.on_sleep = n => if n == 3 { s.pay() }
  inspect(s.wait(ann, "b1", 60_000L), content="ready held")
  // He looks again after a while of his own, and each is twice as long as the one before.
  @debug.assert_eq(s.clock.slept, [100L, 200L, 400L])
  assert_eq(s.bells.waiting(), 0)
  // What has come to it already is not waited for.
  s.clock.slept.clear()
  inspect(s.wait(ann, "b1", 60_000L), content="ready held")
  @debug.assert_eq(s.clock.slept, [])
}

///|
/// The payment is committed after the look has come back and before he begins to wait.
async fn no_ring_is_missed(s : Stand) -> Unit {
  s.driver.after_query = n => if n == 1 { s.pay() }
  inspect(
    s.wait(signed_in("ann").plan(cap), "b1", 60_000L),
    content="ready held",
  )
  @debug.assert_eq(s.clock.slept, [])
}

///|
async fn he_looks_by_himself(s : Stand) -> Unit {
  // Another process: it commits and nobody rings here.
  s.clock.on_sleep = n => {
    if n == 2 {
      set_state(s.driver, "Booking", "b1", "state", "cancelled")
    }
  }
  inspect(
    s.wait(signed_in("ann").plan(cap), "b1", 60_000L),
    content="ready cancelled",
  )
  @debug.assert_eq(s.clock.slept, [100L, 200L])
}

///|
async fn how_else_it_ends(s : Stand) -> Unit {
  let ann = signed_in("ann").plan(cap)
  inspect(s.wait(ann, "b1", 5_000L), content="not yet paying")
  // Two seconds are the longest, and the last is no longer than what is left.
  @debug.assert_eq(s.clock.slept, [100L, 200L, 400L, 800L, 1600L, 1900L])
  s.clock.slept.clear()
  inspect(s.wait(ann, "b9", 5_000L), content="not there")
  inspect(s.wait(signed_in("cat").plan(cap), "b1", 5_000L), content="not there")
  @debug.assert_eq(s.clock.slept, [])
  // His credentials run out while he waits.
  let until = s.clock.ms + 250L
  inspect(
    answer(() => s.wait(signed_in("ann", until~).plan(cap), "b1", 5_000L)),
    content="sign_in_expired 401",
  )
  // He is suspended while he waits.
  s.clock.on_sleep = n => {
    if n == 5 {
      set_state(s.driver, "Person", "ann", "standing", "suspended")
    }
  }
  s.clock.slept.clear()
  inspect(answer(() => s.wait(ann, "b1", 60_000L)), content="suspended 403")
  assert_eq(s.clock.slept.length(), 5)
  assert_eq(s.bells.waiting(), 0)
}

///|
async test "each sees of a booking what the policies for him show" {
  sqlite(who_sees_what)
}

///|
async test "who is not the one he says, or no longer counts, is refused with his own answer" {
  sqlite(who_is_refused)
}

///|
async test "a ring wakes who waits" {
  sqlite(a_ring_wakes_him)
}

///|
async test "what is committed between the look and the wait is not missed" {
  sqlite(no_ring_is_missed)
}

///|
async test "without a ring he sees it when he looks again" {
  sqlite(he_looks_by_himself)
}

///|
async test "a wait ends when the time is up, when there is no row, and when he is refused" {
  sqlite(how_else_it_ends)
}

///|
async fn a_policy_that_is_not_for_him_adds_nothing(s : Stand) -> Unit {
  let f = one_booking.f
  let ben = signed_in("ben").acting(host, @m.Id::parse("m1")).plan(cap)
  s.put("Booking", "b2", [
    ("slot", Text("s1")),
    ("guest", Text("ben")),
    ("price", Int(500L)),
    ("payout", Int(450L)),
    ("note", Null),
    ("state", Text("paying")),
  ])
  assert_true(s.one(ben, "b2").unwrap()[f.payout] is Visible(450L))
  // He is a guest himself, so he is not refused when the hall has let him go: he sees what a guest
  // does, and of the bookings of others nothing.
  s.put("Member", "m1", [
    ("hall", Text("h1")),
    ("person", Text("ben")),
    ("here", Bool(false)),
  ])
  assert_true(s.one(ben, "b2").unwrap()[f.payout] is Hidden)
  assert_true(s.one(ben, "b1") is None)
}

///|
async test "a policy that is not for him any more adds no row and no column" {
  sqlite(a_policy_that_is_not_for_him_adds_nothing)
}

///|
/// The other way round than in the tests above: here the clock takes its time, and it is not waited
/// for.
async fn a_ring_cuts_the_pause_short(s : Stand) -> Unit {
  let ann = signed_in("ann").plan(cap)
  s.clock.on_sleep = _ => @async.sleep(600_000)
  let mut came = ""
  @async.with_timeout(20_000, () => {
    @async.with_task_group(group => {
      group.spawn_bg(() => {
        while s.bells.waiting() == 0 || s.clock.slept.is_empty() {
          @async.sleep(1)
        }
        // Of what the query does not read he hears nothing.
        s.bells.ring(["Hall", "Member"])
        @async.sleep(5)
        assert_eq(s.driver.asked.length(), 1)
        s.pay()
      })
      came = s.wait(ann, "b1", 60_000L)
    })
  })
  inspect(came, content="ready held")
  @debug.assert_eq(s.clock.slept, [100L])
}

///|
async fn who_gives_up_leaves_no_bell(s : Stand) -> Unit {
  let ann = signed_in("ann").plan(cap)
  s.clock.on_sleep = _ => @async.sleep(600_000)
  let came = @async.with_timeout_opt(50, () => s.wait(ann, "b1", 60_000L))
  @debug.assert_eq(came, None)
  @debug.assert_eq(s.clock.slept, [100L])
  assert_eq(s.bells.waiting(), 0)
}

///|
async test "a ring cuts the pause short" {
  sqlite(a_ring_cuts_the_pause_short)
}

///|
async test "who gives up leaves no bell hanging" {
  sqlite(who_gives_up_leaves_no_bell)
}
