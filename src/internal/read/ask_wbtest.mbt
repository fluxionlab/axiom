///|
fn booking_arg(id : String) -> @plan.Cells {
  { "booking": Text(id) }
}

///|
/// What an application has in its hands: each column by the field it was declared with.
fn[Q] got(q : @m.Query[Q], seen : Seen) -> @m.Got[Q] {
  let values : Map[String, @plan.Value] = Map([])
  for i, show in q.plan(cap).shows {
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
async fn[U] Halls::one(
  self : Halls,
  by : @m.By[U],
  booking : String,
) -> @m.Got[OneBooking]? {
  let page = ask(
    self.env,
    self.tables,
    by.plan(cap),
    one_booking.plan(cap),
    booking_arg(booking),
    after=None,
  )
  match page.rows {
    [] => None
    [row, ..] => Some(got(one_booking, row))
  }
}

///|
async fn who_sees_what(h : Halls) -> Unit {
  let f = one_booking.f
  let hers = h.one(signed_in("ann"), "b1").unwrap()
  assert_true(hers[f.state] is Paying)
  assert_eq(hers[f.price], 500L)
  assert_eq(hers[f.title], "an evening")
  assert_true(hers[f.payout] is Hidden)
  // By another policy the same row shows more.
  let his = h.one(member_as("ben", "m1"), "b1").unwrap()
  assert_true(his[f.payout] is Visible(450L))
  // Somebody else is told there is none, and so is who asks for one that is not there.
  assert_true(h.one(signed_in("cat"), "b1") is None)
  assert_true(h.one(signed_in("ann"), "b9") is None)
  // As himself he is not of the hall.
  assert_true(h.one(signed_in("ben"), "b1") is None)
}

///|
async fn who_is_refused(h : Halls) -> Unit {
  inspect(
    answer(() => h.one(@m.not_signed_in, "b1")),
    content="sign_in_required 401",
  )
  inspect(
    answer(() => h.one(door.system("sweep"), "b1")),
    content="not_allowed 403",
  )
  inspect(
    answer(() => h.one(signed_in("nobody"), "b1")),
    content="suspended 403",
  )
  inspect(
    answer(() => h.one(signed_in("ann", until=1_750_000_000_000L), "b1")),
    content="sign_in_expired 401",
  )
  // The row he says he acts through is somebody else's, and not even what he sees as himself is
  // handed over.
  inspect(
    answer(() => h.one(member_as("ann", "m1"), "b1")),
    content="not_a_member 403",
  )
  // One who no longer counts himself does not count as a member either.
  let ben = member_as("ben", "m1")
  h.set("Person", "ben", "standing", Text("suspended"))
  inspect(answer(() => h.one(ben, "b1")), content="suspended 403")
  h.set("Person", "ben", "standing", Text("active"))
  inspect(answer(() => h.one(ben, "b1")), content="not refused")
}

///|
async fn a_policy_that_is_not_for_him(h : Halls) -> Unit {
  let f = one_booking.f
  let ben = member_as("ben", "m1")
  h.booking("b3", "s1", "ben")
  assert_true(h.one(ben, "b3").unwrap()[f.payout] is Visible(450L))
  // He is a guest himself, so he is not refused when the hall has let him go: he sees what a guest
  // does, and of the bookings of others nothing.
  h.set("Member", "m1", "here", Bool(false))
  assert_true(h.one(ben, "b3").unwrap()[f.payout] is Hidden)
  assert_true(h.one(ben, "b1") is None)
}

///|
/// What was made sure of when it was opened was made sure of for what was declared then.
async fn only_what_is_declared(h : Halls) -> Unit {
  let ann = signed_in("ann").plan(cap)
  let plan = one_booking.plan(cap)
  let ask = (query : @plan.QueryPlan) => {
    answer(() => ask(h.env, h.tables, ann, query, booking_arg("b1"), after=None))
  }
  inspect(ask({ ..plan, at_most: 1, }), content="not refused")
  let not_this = "broken: one_booking: not a query this application was opened with"
  // The name is that of one that is declared, and it asks for more.
  assert_eq(ask({ ..plan, at_most: 100, }), not_this)
  assert_eq(ask({ ..plan, where_: Lit(Bool(true)), }), not_this)
  assert_eq(
    ask({
      ..plan,
      under: plan.under.map(p => { ..p, where_: Lit(Bool(true)), }),
    }),
    not_this,
  )
  inspect(
    ask({ ..plan, name: "any_booking", }),
    content="broken: any_booking: not a query this application was opened with",
  )
  let done = payment_done.plan(cap)
  let wait = (it : @plan.WaitPlan) => {
    answer(() => {
      wait(h.env, h.tables, h.bells, ann, it, booking_arg("b1"), within=0L)
    })
  }
  inspect(wait({ ..done, name: "payment_done", }), content="not refused")
  inspect(
    wait({ ..done, until: Lit(Bool(true)), }),
    content="broken: payment_done: not a wait this application was opened with",
  )
}

///|
async fn what_it_is_given(h : Halls) -> Unit {
  let ask = (args : @plan.Cells) => {
    answer(() => {
      ask(
        h.env,
        h.tables,
        signed_in("ann").plan(cap),
        one_booking.plan(cap),
        args,
        after=None,
      )
    })
  }
  inspect(
    ask({}),
    content="broken: one_booking: the argument booking is not given",
  )
  inspect(
    ask({ "booking": Null }),
    content="broken: one_booking: the argument booking cannot be left out",
  )
  inspect(
    ask({ "booking": Text("b1"), "bookin": Text("b1") }),
    content="broken: one_booking: it has no argument bookin",
  )
}

///|
async fn[U] Halls::waits(
  self : Halls,
  by : @m.By[U],
  booking : String,
  within : Int64,
) -> String {
  let state = (row : Seen) => {
    @m.Choice::text(got(one_booking, row)[one_booking.f.state])
  }
  match
    wait_with(
      self.pause.pause(),
      self.env,
      self.tables,
      self.bells,
      by.plan(cap),
      payment_done.plan(cap),
      booking_arg(booking),
      within~,
    ) {
    Ready(row) => "ready \{state(row)}"
    NotYet(row) => "not yet \{state(row)}"
    NotThere => "not there"
  }
}

///|
/// What an engine does: it rings once it has committed.
async fn Halls::pay(self : Halls) -> Unit {
  self.set("Booking", "b1", "state", Text("held"))
  self.bells.ring(["Booking"])
}

///|
async fn a_ring_wakes_him(h : Halls) -> Unit {
  let ann = signed_in("ann")
  // The payment comes in while he waits for the third time.
  h.pause.on_sleep = n => if n == 3 { h.pay() }
  inspect(h.waits(ann, "b1", 60_000L), content="ready held")
  // He looks again after a while of his own, and each is twice as long as the one before.
  @debug.assert_eq(h.pause.slept, [100L, 200L, 400L])
  assert_true(h.bells.hung.is_empty())
  // What has come to it already is not waited for.
  h.pause.slept.clear()
  inspect(h.waits(ann, "b1", 60_000L), content="ready held")
  @debug.assert_eq(h.pause.slept, [])
}

///|
/// The payment is committed after the look has come back and before he begins to wait.
async fn no_ring_is_missed(h : Halls) -> Unit {
  let before = h.driver.asked.length()
  h.driver.after_query = n => if n == before + 1 { h.pay() }
  inspect(h.waits(signed_in("ann"), "b1", 60_000L), content="ready held")
  @debug.assert_eq(h.pause.slept, [])
}

///|
async fn he_looks_by_himself(h : Halls) -> Unit {
  // Another process: it commits and nobody rings here.
  h.pause.on_sleep = n => {
    if n == 2 {
      h.set("Booking", "b1", "state", Text("cancelled"))
    }
  }
  inspect(h.waits(signed_in("ann"), "b1", 60_000L), content="ready cancelled")
  @debug.assert_eq(h.pause.slept, [100L, 200L])
}

///|
async fn how_else_it_ends(h : Halls) -> Unit {
  let ann = signed_in("ann")
  inspect(h.waits(ann, "b1", 5_000L), content="not yet paying")
  // Two seconds are the longest, and the last is no longer than what is left.
  @debug.assert_eq(h.pause.slept, [100L, 200L, 400L, 800L, 1600L, 1900L])
  h.pause.slept.clear()
  inspect(h.waits(ann, "b9", 5_000L), content="not there")
  inspect(h.waits(signed_in("cat"), "b1", 5_000L), content="not there")
  @debug.assert_eq(h.pause.slept, [])
  // His credentials run out while he waits.
  let until = (h.env.clock)() + 250L
  inspect(
    answer(() => h.waits(signed_in("ann", until~), "b1", 5_000L)),
    content="sign_in_expired 401",
  )
  // He is suspended while he waits.
  h.pause.on_sleep = n => {
    if n == 5 {
      h.set("Person", "ann", "standing", Text("suspended"))
    }
  }
  h.pause.slept.clear()
  inspect(answer(() => h.waits(ann, "b1", 60_000L)), content="suspended 403")
  assert_eq(h.pause.slept.length(), 5)
  assert_true(h.bells.hung.is_empty())
}

///|
/// The other way round than above: here the pause takes its time, and it is not waited for.
async fn a_ring_cuts_the_pause_short(h : Halls) -> Unit {
  h.pause.on_sleep = _ => @async.sleep(600_000)
  let before = h.driver.asked.length()
  let mut came = ""
  @async.with_timeout(20_000, () => {
    @async.with_task_group(group => {
      group.spawn_bg(() => {
        while h.pause.slept.is_empty() {
          @async.sleep(1)
        }
        // Of what the query does not read he hears nothing.
        h.bells.ring(["Hall", "Member"])
        @async.sleep(5)
        assert_eq(h.driver.asked.length(), before + 1)
        h.pay()
      })
      came = h.waits(signed_in("ann"), "b1", 60_000L)
    })
  })
  inspect(came, content="ready held")
  @debug.assert_eq(h.pause.slept, [100L])
}

///|
async fn who_gives_up_leaves_no_bell(h : Halls) -> Unit {
  h.pause.on_sleep = _ => @async.sleep(600_000)
  let came = @async.with_timeout_opt(50, () => {
    h.waits(signed_in("ann"), "b1", 60_000L)
  })
  @debug.assert_eq(came, None)
  @debug.assert_eq(h.pause.slept, [100L])
  assert_true(h.bells.hung.is_empty())
}

///|
/// As the application calls it, the clock of which stands still in a test: time passes all the same.
async fn time_really_passes(h : Halls) -> Unit {
  let ann = signed_in("ann").plan(cap)
  let began = @async.now()
  let waited = @async.with_timeout(20_000, () => {
    wait(
      h.env,
      h.tables,
      h.bells,
      ann,
      payment_done.plan(cap),
      booking_arg("b1"),
      within=30L,
    )
  })
  assert_true(waited is NotYet(_))
  assert_true(@async.now() - began >= 30L)
}

///|
async test "each sees of a booking what the policies for him show" {
  halls(who_sees_what)
}

///|
async test "who is not the one he says, or no longer counts, is refused with his own answer" {
  halls(who_is_refused)
}

///|
async test "a policy that is not for him any more adds no row and no column" {
  halls(a_policy_that_is_not_for_him)
}

///|
async test "only what the application was opened with is asked" {
  halls(only_what_is_declared)
}

///|
async test "every argument is given, and no other" {
  halls(what_it_is_given)
}

///|
async test "a ring wakes who waits" {
  halls(a_ring_wakes_him)
}

///|
async test "what is committed between the look and the wait is not missed" {
  halls(no_ring_is_missed)
}

///|
async test "without a ring he sees it when he looks again" {
  halls(he_looks_by_himself)
}

///|
async test "a wait ends when the time is up, when there is no row, and when he is refused" {
  halls(how_else_it_ends)
}

///|
async test "a ring cuts the pause short" {
  halls(a_ring_cuts_the_pause_short)
}

///|
async test "who gives up leaves no bell hanging" {
  halls(who_gives_up_leaves_no_bell)
}

///|
async test "a wait goes by the time that really passes" {
  halls(time_really_passes)
}

///|
async test "asking, on PostgreSQL" {
  halls_on_postgres("sees", who_sees_what)
  halls_on_postgres("refused", who_is_refused)
  halls_on_postgres("not_his", a_policy_that_is_not_for_him)
}

///|
async test "waiting, on PostgreSQL" {
  halls_on_postgres("ring", a_ring_wakes_him)
  halls_on_postgres("missed", no_ring_is_missed)
  halls_on_postgres("ends", how_else_it_ends)
}

///|
/// The other process has a driver and bells of its own. Nobody here is told, and he sees it when he
/// looks again. The pool has one connection: while he waits it is idle, in no transaction, and there
/// for others.
async test "what another process commits is seen within two seconds, on PostgreSQL" {
  @trial.on_postgres("read_other", url => {
    let bench = @trial.Bench::postgres(
      url~,
      schema="axiom_test_halls",
      max_connections=1,
      program,
      Map([]),
    )
    let h = opened(bench)
    let there : &@driver.DatabaseDriver = @driver.PostgresDriver::open(
      "\{url}?options=-csearch_path%3Daxiom_test_halls",
      max_connections=1,
    )
    let elsewhere = Bells::new()
    let ann = signed_in("ann")
    h.pause.on_sleep = n => {
      let busy = there.query(
        "SELECT count(*) AS n FROM pg_stat_activity WHERE datname = current_database() AND backend_type = 'client backend' AND pid <> pg_backend_pid() AND state <> 'idle'",
        [],
      )
      assert_eq(busy[0].get("n").unwrap().as_int(), Some(0L))
      if n == 7 {
        let tx = there.begin_transaction(ReadCommitted)
        tx.execute(
          "UPDATE \{@names.table("Booking")} SET \{@names.column("state")} = 'held'",
          [],
        )
        |> ignore
        // Before the commit nobody sees it, whoever is rung for.
        let state = h.one(ann, "b1").unwrap()[one_booking.f.state]
        assert_true(state is Paying)
        there.commit(tx)
        elsewhere.ring(["Booking"])
      }
    }
    inspect(h.waits(ann, "b1", 60_000L), content="ready held")
    // It was committed while he waited for the seventh time, and that was the last.
    @debug.assert_eq(h.pause.slept, [
      100L, 200L, 400L, 800L, 1600L, 2000L, 2000L,
    ])
    there.close()
    bench.close()
  })
}
