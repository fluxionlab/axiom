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
  @m.module_("asked", [
    my_orders.part(),
    paid_back.part(),
    settled.part(),
    picture.part(),
    hang.part(),
    pictures.part(),
  ]),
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
struct Paid_back {
  refund : @m.Field[Paid_back, @m.Id[Refund], @m.Given]
  id : @m.Field[Paid_back, @m.Id[Refund], @m.Shown]
  reference : @m.Field[Paid_back, String?, @m.Shown]
  state : @m.Field[Paid_back, RefundState, @m.Shown]
}

///|
let refund_own : @m.Grant[Refund] = @m.grant(
  "refund_own",
  of=refund,
  to=me,
  allows=(r, me) => {
    r[refund.f.receipt.then(receipt.f.order).then(order.f.buyer)].equals(
      me.id(),
    )
  },
  shows=r => [r.reference.see(), r.state.see()],
)

///|
let paid_back : @m.Query[Paid_back] = @m.query(
  "paid_back",
  of=refund,
  under=[refund_own],
  at_most=1,
  q => {
    refund: q.arg_id("refund", refund.name),
    id: q.id(),
    reference: q.shows("reference", refund.f.reference),
    state: q.shows("state", refund.f.state),
  },
  where_=(r, q, f) => r.id().equals(q[f.refund]),
)

///|
let settled : @m.Wait[Paid_back] = @m.wait("settled", on=paid_back, until=r => {
  r[paid_back.f.state].among([Sent, Refused])
})

///|
struct Picture {
  whose : @m.Field[Picture, @m.Id[User], @m.Stamped]
  file : @m.Field[Picture, @m.Blob, @m.Fixed]
}

///|
let picture_pen : @m.Pen[Picture] = @m.pen(@m.name("Picture"), c => {
  whose: c.caller("whose", user.name),
  file: c.col("file", public_(@m.blob)),
})

///|
let picture : @m.Entity[Picture] = picture_pen.entity()

///|
struct Hang {
  file : @m.Field[Hang, @m.Blob, @m.Told]
  pictures : @m.Appends[Hang, Picture]
}

///|
let hang : @m.Interaction[Hang, Unit, User] = @m.interaction(
  "Hang",
  who=me,
  outcome=@m.done(),
  i => { file: i.arg("file", @m.blob), pictures: i.appends(picture), },
  decide=(_, args, i) => {
    [picture_pen.row(i.pictures, [picture.f.file.to(args[i.file])])]
  },
)

///|
struct Pictures {
  id : @m.Field[Pictures, @m.Id[Picture], @m.Shown]
  file : @m.Field[Pictures, @m.Blob, @m.Shown]
}

///|
let pictures : @m.Query[Pictures] = @m.query(
  "pictures",
  of=picture,
  under=[
    @m.grant(
      "picture_own",
      of=picture,
      to=me,
      allows=(p, me) => p[picture.f.whose].equals(me.id()),
      shows=p => [p.file.see()],
    ),
  ],
  at_most=1,
  q => { id: q.id(), file: q.shows("file", picture.f.file), },
)

///|
async test "the loops send what is to be sent, and whoever waits is told" {
  on_each("opened_loops", async fn(t) {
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
    t.pass(@m.hours(25))
    let sent : Array[(String, Int32, Json)] = []
    let handler = send_refund.handled_by(
      fn(sending) {
        sent.push((sending.key, sending.attempt, sending.content))
        Completed([send_refund.f.reference.to("ref-1")])
      },
      look_up=fn(_) { Accepted },
    )
    let none = code(() => app.run_loops(name="none", halt=@app.Halt::new()))
    assert_true(none.contains("there is no handler for SendRefund"), msg=none)
    let halt = @app.Halt::new()
    @async.with_task_group(async fn(group) {
      group.spawn_bg(() => app.run_loops(name="one", handlers=[handler], halt~))
      defer halt.ask()
      let late = app
        .dispatch(money_in, by=t.door().system("the bank"), [
          money_in.f.order.to(placed),
          money_in.f.no.to("a"),
          money_in.f.amount.to(money_of(1250L)),
        ])
        .born(refund)[0]
      let args = [paid_back.f.refund.to(late)]
      guard app.wait(settled, by=ben, args, within_ms=20_000L) is Ready(row) else {
        fail("nobody was told")
      }
      assert_true(row[paid_back.f.state] is Sent)
      assert_eq(row[paid_back.f.reference], Some("ref-1"))
      // It is none of hers.
      assert_true(app.wait(settled, by=ann, args, within_ms=50L) is NotThere)
    })
    guard sent is [(_, 1, content)] else { fail("sent \{sent.length()} times") }
    @debug.assert_eq(content, { "amount": "12.50", "to": "Ben" })
  })
}

///|
async test "a large object is handed in, put into a payload and asked for" {
  on_each("opened_blobs", async fn(t) {
    let app = t.app()
    let (_, ann) = a_member(t, "Ann")
    let (_, ben) = a_member(t, "Ben")
    let file = app.put(by=ann, b"a lamp", media_type="image/png")
    assert_eq(file.size, 6L)
    assert_eq(
      code(() => ignore(app.dispatch(hang, by=ben, [hang.f.file.to(file)]))),
      "bad_value",
    )
    ignore(app.dispatch(hang, by=ann, [hang.f.file.to(file)]))
    @debug.assert_eq(
      app.content(pictures, by=ann, [], pictures.f.file),
      Bytes(b"a lamp"),
    )
    @debug.assert_eq(app.content(pictures, by=ben, [], pictures.f.file), NoRow)
  })
}

///|
async test "what came to nothing waits for somebody, and he closes it" {
  on_each("opened_unfinished", async fn(t) {
    let app = t.app()
    let id = t.seed(clerk, [@trial.holds(clerk.f.name, @m.Personal::of("Cleo"))])
    let cleo = t.door().signed_in(staff, id, until=start.plus(@m.days(30)))
    let refused = code(async fn() {
      ignore(
        app.dispatch(money_in, by=t.door().system("the bank"), [
          money_in.f.order.to(@m.Id::parse("none")),
          money_in.f.no.to("a"),
          money_in.f.amount.to(money_of(1250L)),
        ]),
      )
    })
    assert_eq(refused, "order_not_found")
    guard app.unfinished(by=cleo) is [one] else { fail("nobody would know") }
    assert_eq(one.at, "MoneyIn")
    assert_eq(code(() => app.try_again(by=cleo, one)), "order_not_found")
    app.close_leftover(by=cleo, one, why="there was never such an order")
    assert_eq(app.unfinished(by=cleo).length(), 0)
  })
}

///|
async test "nothing is asked, done or answered but what the application was opened with, by whom it let in" {
  let ours = @trial.Trial::open(
    [bookings],
    store=@app.sqlite(":memory:"),
    starts_at=start,
  )
  let other = @trial.Trial::open(
    both,
    store=@app.sqlite(":memory:"),
    starts_at=start,
  )
  let (id, ann) = a_member(ours, "Ann")
  let elsewhere = other.door().signed_in(me, id, until=start.plus(@m.days(1)))
  let offering = [
    make_offer.f.title.to("a lamp"),
    make_offer.f.price.to(money_of(1250L)),
  ]
  inspect(
    [
      code(() => ignore(ours.app().dispatch(make_offer, by=ann, offering))),
      code(() => ignore(ours.app().ask(my_orders, by=ann, []))),
      code(() => {
        ours
        .app()
        .answered(
          send_refund,
          by=ours.door().system("the bank"),
          key="",
          Accepted,
        )
      }),
      code(() => ignore(ours.app().count(my_orders, by=elsewhere, []))),
      code(() => ignore(ours.app().dispatch(add_slots, by=elsewhere, []))),
    ].join("\n"),
    content=(
      #|broken: MakeOffer is not among the interactions the application was opened with
      #|broken: my_orders: not a query this application was opened with
      #|broken: SendRefund is not among the processes the application was opened with
      #|broken: this caller came in by the door of another application
      #|broken: this caller came in by the door of another application
    ),
  )
  ours.close()
  other.close()
}

///|
async test "a database for tests is none for service, and the other way round" {
  // Both need a database that outlives the one that opens it.
  @bench.on_postgres("opened_stamp", async fn(url) {
    let store = @app.postgres(url)
    @trial.Trial::open(both, store~, starts_at=start).close()
    let served = code(async fn() {
      let (app, _) = @app.App::open([bookings], store~)
      app.close()
    })
    assert_true(served.contains("open App::open: "), msg=served)
  })
  @bench.on_postgres("opened_stamp_2", async fn(url) {
    let store = @app.postgres(url)
    let (app, _) = @app.App::open([bookings], store~)
    app.close()
    let tried = code(async fn() {
      @trial.Trial::open(both, store~, starts_at=start).close()
    })
    assert_true(tried.contains("open App::open: "), msg=tried)
  })
}
