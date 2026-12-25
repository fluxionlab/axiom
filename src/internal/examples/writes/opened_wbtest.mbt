// The same declarations, opened and used from outside as an application does it: nothing here knows
// anything of what is under `internal/`.

///|
struct Mine_ {
  id : @m.Field[Mine_, @m.Id[Order], @m.Shown]
  amount : @m.Field[Mine_, @m.Decimal, @m.Shown]
  received : @m.Field[Mine_, @m.Decimal, @m.Shown]
  state : @m.Field[Mine_, OrderState, @m.Shown]
}

///|
let order_own : @m.Grant[Order] = @m.grant(
  "order_own",
  of=order,
  to=me,
  allows=(o, me) => o[order.f.buyer].equals(me.id()),
  shows=o => {
    [
      order.f.offer.see(),
      o.amount.see(),
      o.received.see(),
      o.state.see(),
      o.buyer.see(),
    ]
  },
)

///|
let my_orders : @m.Query[Mine_] = @m.query(
  "my_orders",
  of=order,
  under=[order_own],
  at_most=2,
  q => {
    id: q.id(),
    amount: q.shows("amount", order.f.amount),
    received: q.shows("received", order.f.received),
    state: q.shows("state", order.f.state),
  },
)

///|
let start : @m.Time = @m.at_ms(1_750_000_000_000L)

///|
/// On both databases, each time new. PostgreSQL only where the address of one is given.
async fn on_each(name : String, f : async (@trial.Trial) -> Unit) -> Unit {
  let on = async fn(store : @app.Store) {
    let trial = @trial.Trial::open(both, store~, starts_at=start)
    f(trial)
    trial.close()
  }
  on(@app.sqlite(":memory:")) catch {
    error => fail("on SQLite: \{told_of(error)}")
  }
  @bench.on_postgres(name, async fn(url) { on(@app.postgres(url)) }) catch {
    error => fail("on PostgreSQL: \{told_of(error)}")
  }
}

///|
fn told_of(error : Error) -> String {
  match error {
    @app.Rejected(found) => found.map(f => "\{f}").join("\n")
    @app.Broken(why) => "broken: \{why}"
    @m.Refused(code~, ..) => code
    error => "\{error}"
  }
}

///|
let both : Array[@m.Module] = [
  bookings,
  orders,
  @m.module_("asked", [my_orders.part()]),
]

///|
/// The code it is refused with.
async fn code(f : async () -> Unit) -> String {
  f() catch {
    error => return told_of(error)
  }
  "done"
}

///|
async fn a_member(
  t : @trial.Trial,
  name : String,
) -> (@m.Id[User], @m.By[User]) {
  let id = t.seed(user, [@trial.holds(user.f.name, @m.Personal::of(name))])
  (id, t.door().signed_in(me, id, until=start.plus(@m.days(30))))
}

///|
fn money_of(units : Int64) -> @m.Decimal {
  @m.units(units, scale=2)
}

///|
async test "an application compiled from its declarations dispatches and asks" {
  on_each("opened_orders", async fn(t) {
    let app = t.app()
    let (_, ann) = a_member(t, "Ann")
    let (_, ben) = a_member(t, "Ben")
    let made = app.dispatch(make_offer, by=ann, [
      make_offer.f.title.to("a lamp"),
      make_offer.f.price.to(money_of(1250L)),
    ])
    guard made.born(offer) is [lamp] else { fail("no offer") }
    assert_true(made.changed)
    let ordering = (no : String, count : Int64) => {
      [
        place_order.f.offer.to(lamp),
        place_order.f.no.to(no),
        place_order.f.count.to(count),
      ]
    }
    let placed = app.dispatch(place_order, by=ben, ordering("1", 2L))
    assert_true(placed.result is Unpaid)
    guard placed.born(order) is [first] else { fail("no order") }
    // The same again is the same order, and another content under the same number is not.
    let again = app.dispatch(place_order, by=ben, ordering("1", 2L))
    assert_true(again.replayed)
    assert_eq(
      code(() => ignore(app.dispatch(place_order, by=ben, ordering("1", 3L)))),
      "replay_mismatch",
    )
    assert_eq(
      code(() => ignore(app.dispatch(place_order, by=ben, ordering("2", 0L)))),
      "bad_offer",
    )
    ignore(app.dispatch(place_order, by=ben, ordering("3", 1L)))
    ignore(app.dispatch(place_order, by=ben, ordering("4", 1L)))
    // Page by page, and only his own.
    let page = app.ask(my_orders, by=ben, [])
    assert_eq(page.rows.length(), 2)
    let rest = app.ask(my_orders, by=ben, [], after=page.next.unwrap())
    assert_eq(rest.rows.length(), 1)
    assert_true(rest.next is None)
    assert_eq(app.count(my_orders, by=ben, []), 3)
    assert_eq(app.count(my_orders, by=ann, []), 0)
    // What another system reports is counted, and pays the order when it is all there.
    let system = t.door().system("the bank")
    let paid = (no : String, units : Int64) => {
      [
        money_in.f.order.to(first),
        money_in.f.no.to(no),
        money_in.f.amount.to(money_of(units)),
      ]
    }
    assert_true(
      app.dispatch(money_in, by=system, paid("a", 1000L)).result is Counted,
    )
    assert_true(
      app.dispatch(money_in, by=system, paid("a", 1000L)).result is Counted,
    )
    assert_true(
      app.dispatch(money_in, by=system, paid("b", 1500L)).result is Counted,
    )
    let rows = [..page.rows, ..rest.rows]
    ignore(rows)
    let mut seen = false
    for row in app.ask(my_orders, by=ben, []).rows {
      if row[my_orders.f.id] == first {
        seen = true
        assert_true(row[my_orders.f.state] is Paid)
        assert_eq(row[my_orders.f.received].units(), 2500L)
      }
    }
    for row in rest.rows {
      seen = seen || row[my_orders.f.id] == first
    }
    assert_true(seen)
  })
}

///|
async test "an order lapses when its time has come, money that comes later goes back, and the bank is asked" {
  on_each("opened_process", async fn(t) {
    let app = t.app()
    let (_, ann) = a_member(t, "Ann")
    let (_, ben) = a_member(t, "Ben")
    let lamp = app
      .dispatch(make_offer, by=ann, [
        make_offer.f.title.to("a lamp"),
        make_offer.f.price.to(money_of(1250L)),
      ])
      .born(offer)[0]
    let placed = app
      .dispatch(place_order, by=ben, [
        place_order.f.offer.to(lamp),
        place_order.f.no.to("1"),
        place_order.f.count.to(1L),
      ])
      .born(order)[0]
    let state = async fn() {
      @m.Choice::text(app.ask(my_orders, by=ben, []).rows[0][my_orders.f.state])
    }
    t.pass(@m.hours(23))
    assert_eq(state(), "unpaid")
    t.pass(@m.hours(2))
    assert_eq(state(), "lapsed")
    let late = async fn(no : String) {
      let done = app.dispatch(money_in, by=t.door().system("the bank"), [
        money_in.f.order.to(placed),
        money_in.f.no.to(no),
        money_in.f.amount.to(money_of(1250L)),
      ])
      assert_true(done.result is Late)
      done.born(refund)[0]
    }
    let (first, second, third) = (late("a"), late("b"), late("c"))
    t.answers(
      send_refund,
      first,
      Completed([send_refund.f.reference.to("ref-1")]),
    )
    t.goes_silent(send_refund, second)
    // It is not known, so it is asked for by its key until somebody knows.
    t.pass(@m.minutes(20))
    t.answers(send_refund, second, Failed(code="no_account", message="gone"))
    let over = code(() => t.goes_silent(send_refund, first))
    assert_true(over.has_prefix("broken: SendRefund is not waiting"), msg=over)
    // Nobody answers this one, and its time runs out by itself.
    ignore(third)
    let (_, clerk_) = {
      let id = t.seed(clerk, [
        @trial.holds(clerk.f.name, @m.Personal::of("Cleo")),
      ])
      (id, t.door().signed_in(staff, id, until=start.plus(@m.days(30))))
    }
    assert_eq(app.unfinished(by=clerk_).length(), 0)
    let ends = t.loose_ends()
    assert_true(ends.none(), msg=[..ends.payload, ..ends.unlocked].join("\n"))
  })
}

///|
async test "several in one transaction, or none of them" {
  on_each("opened_together", async fn(t) {
    let app = t.app()
    let (_, ann) = a_member(t, "Ann")
    let offering = (title : String) => {
      [make_offer.f.title.to(title), make_offer.f.price.to(money_of(1250L))]
    }
    let ordering = (lamp : @m.Id[Offer], count : Int64) => {
      [
        place_order.f.offer.to(lamp),
        place_order.f.no.to("\{count}"),
        place_order.f.count.to(count),
      ]
    }
    let state = app.transaction(by=ann, within=@m.minutes(1), async fn(tx) {
      let lamp = tx.dispatch(make_offer, offering("a lamp")).born(offer)[0]
      let state = tx.dispatch(place_order, ordering(lamp, 1L)).result
      assert_eq(tx.ask(my_orders, []).rows.length(), 1)
      state
    })
    assert_true(state is Unpaid)
    assert_eq(app.count(my_orders, by=ann, []), 1)
    // Whatever is refused in it takes the rest along, also where the application passes over it.
    let passed_over = code(async fn() {
      app.transaction(by=ann, within=@m.minutes(1), async fn(tx) {
        let lamp = tx.dispatch(make_offer, offering("another")).born(offer)[0]
        ignore(tx.dispatch(place_order, ordering(lamp, 0L))) catch {
          @m.Refused(code~, ..) => assert_eq(code, "bad_offer")
          error => raise error
        }
      })
    })
    assert_true(passed_over.has_prefix("broken: "), msg=passed_over)
    assert_eq(app.count(my_orders, by=ann, []), 1)
  })
}

///|
async test "a database for tests is none for service, and the other way round" {
  // Both need a database that outlives the one that opens it.
  @bench.on_postgres("opened_stamp", async fn(url) {
    let store = @app.postgres(url)
    @trial.Trial::open(both, store~, starts_at=start).close()
    let served = code(async fn() {
      let (app, _) = @app.App::open(both, store~)
      app.close()
    })
    assert_true(served.contains("open App::open: "), msg=served)
  })
  @bench.on_postgres("opened_stamp_2", async fn(url) {
    let store = @app.postgres(url)
    let (app, _) = @app.App::open(both, store~)
    app.close()
    let tried = code(async fn() {
      @trial.Trial::open(both, store~, starts_at=start).close()
    })
    assert_true(tried.contains("open App::open: "), msg=tried)
  })
}
