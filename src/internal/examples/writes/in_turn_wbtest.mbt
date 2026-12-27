// Who comes first is said by whoever owns the row they meet in, and goes along with what he lets others
// do to it. Nobody who binds it to a cause can say it, or has to know that it is said.

///|
struct Keg {
  left : @m.Field[Keg, Int64, @m.Mutable]
  most : @m.Field[Keg, Int64, @m.Fixed]
  given : @m.Field[Keg, Int64, @m.Derived]
  called : @m.Field[Keg, Int64, @m.Derived]
}

///|
let keg_pen : @m.Pen[Keg] = @m.pen(@m.name("Keg"), c => {
  left: c.mutable("left", @m.int),
  most: c.col("most", @m.int),
  given: c.derived("given", @m.int),
  called: c.derived("called", @m.int),
})

///|
let keg : @m.Entity[Keg] = keg_pen.entity()

///|
let no_keg : @m.Refusal = @m.refusal("no_keg")

///|
let not_so_much : @m.Refusal = @m.refusal("not_so_much")

///|
/// Filled as far as it goes, before anybody is served.
fn[V] filled_up(
  k : @m.Host[Keg, V],
  n : @m.Expr[Keg, V, Int64],
) -> @m.Cases[Keg, V] {
  let { left, most, .. } = keg.f
  keg_pen.in_turn(
    place=1,
    @m.when(
      (k[left] + n).at_most(k[most]),
      keg_pen.apply(k.set(left, k[left] + n)),
    ).otherwise(keg_pen.apply(k.set(left, k[most]))),
  )
}

///|
/// Whoever wants the most is served first, and who wants more than there is left gets nothing.
fn[V] serves(
  k : @m.Host[Keg, V],
  n : @m.Expr[Keg, V, Int64],
) -> @m.Cases[Keg, V] {
  let { left, .. } = keg.f
  keg_pen.in_turn(
    place=2,
    by=[n.first_greatest()],
    @m.when(k[left].at_least(n), keg_pen.apply(k.set(left, k[left] - n))).otherwise(
      @m.skip(why="there is not so much left"),
    ),
  )
}

///|
/// A gift and a call are rows of two owners, and what they move are totals of the keg: which goes first is
/// for neither of them to say. The keg does, for whatever is done under these two.
fn[H, V] before_calls(cases : @m.Cases[H, V]) -> @m.Cases[H, V] {
  keg_pen.in_turn(cases, place=1)
}

///|
fn[H, V] after_gifts(cases : @m.Cases[H, V]) -> @m.Cases[H, V] {
  keg_pen.in_turn(cases, place=2)
}

///|
struct Gift {
  keg : @m.Field[Gift, @m.Id[Keg], @m.Link]
  n : @m.Field[Gift, Int64, @m.Fixed]
}

///|
let gift_pen : @m.Pen[Gift] = @m.pen(@m.name("Gift"), c => {
  keg: c.refers("keg_id", keg.name),
  n: c.col("n", @m.int),
})

///|
let gift : @m.Entity[Gift] = gift_pen.entity()

///|
struct Call {
  keg : @m.Field[Call, @m.Id[Keg], @m.Link]
  n : @m.Field[Call, Int64, @m.Fixed]
}

///|
let call_pen : @m.Pen[Call] = @m.pen(@m.name("Call"), c => {
  keg: c.refers("keg_id", keg.name),
  n: c.col("n", @m.int),
})

///|
let call : @m.Entity[Call] = call_pen.entity()

///|
struct Thirsty {
  keg : @m.Field[Thirsty, @m.Id[Keg], @m.Link]
  /// Where he stood in the list that was handed in.
  nth : @m.Field[Thirsty, Int64, @m.Fixed]
  thirst : @m.Field[Thirsty, Int64, @m.Fixed]
}

///|
let thirsty_pen : @m.Pen[Thirsty] = @m.pen(@m.name("Thirsty"), c => {
  keg: c.refers("keg_id", keg.name),
  nth: c.col("nth", @m.int),
  thirst: c.col("thirst", @m.int),
})

///|
let thirsty : @m.Entity[Thirsty] = thirsty_pen.entity()

///|
struct Ticket {
  keg : @m.Field[Ticket, @m.Id[Keg], @m.Link]
  no : @m.Field[Ticket, Int64, @m.Stamped]
  thirst : @m.Field[Ticket, Int64, @m.Fixed]
}

///|
let ticket_pen : @m.Pen[Ticket] = @m.pen(@m.name("Ticket"), c => {
  let keg = c.refers("keg_id", keg.name)
  {
    keg,
    no: c.sequence("no", within=[keg.col()]),
    thirst: c.col("thirst", @m.int),
  }
})

///|
let ticket : @m.Entity[Ticket] = ticket_pen.entity()

///|
/// The numbers of one keg go by where each stood in the list.
fn ticket_as_they_stood(
  t : @m.Host[Thirsty, Thirsty],
  e : @m.Event[Thirsty, Thirsty],
) -> @m.Cases[Thirsty, Thirsty] {
  ticket_pen.in_turn(
    by=[e[thirsty.f.nth].first_least()],
    @m.always(ticket_for(t)),
  )
}

///|
fn[V] ticket_for(t : @m.Host[Thirsty, V]) -> @m.Then[Thirsty, V] {
  ticket_pen.births(_ => {
    [
      ticket.f.keg.from(t[thirsty.f.keg]),
      ticket.f.thirst.from(t[thirsty.f.thirst]),
    ]
  })
}

///|
/// Where all that wait for one keg are served at once, the most thirsty goes first: they are no rows of the
/// keg, and what they meet in is.
let most_thirsty_first : @m.Through[Thirsty] = keg_pen.rows_in_turn(by=[
  thirsty.f.thirst.falling(),
])

///|
struct Batch {
  keg : @m.Field[Batch, @m.Id[Keg], @m.Told]
  gifts : @m.Field[Batch, Array[Int64], @m.Told]
  calls : @m.Field[Batch, Array[Int64], @m.Told]
  come : @m.Field[Batch, Array[Int64], @m.Told]
  gives : @m.Appends[Batch, Gift]
  asks : @m.Appends[Batch, Call]
  thirsts : @m.Appends[Batch, Thirsty]
}

///|
/// Many at once, in whatever order they are handed over.
let batch : @m.Interaction[Batch, Unit, @m.System] = @m.interaction(
  "Batch",
  who=@m.system,
  outcome=@m.done(),
  i => {
    keg: i.arg_id("keg_id", keg.name, @m.anyones()),
    gifts: i.arg("gifts", @m.list(@m.int)),
    calls: i.arg("calls", @m.list(@m.int)),
    come: i.arg("come", @m.list(@m.int)),
    gives: i.appends(gift),
    asks: i.appends(call),
    thirsts: i.appends(thirsty),
  },
  decide=(_, args, i) => {
    let of = args[i.keg]
    let come = args[i.come]
    [
      ..args[i.calls].map(n => {
        call_pen.row(i.asks, [call.f.keg.to(of), call.f.n.to(n)])
      }),
      ..args[i.gifts].map(n => {
        gift_pen.row(i.gives, [gift.f.keg.to(of), gift.f.n.to(n)])
      }),
      // The last comes in first: it goes by what is written in the row, and not by when it was made.
      ..Array::makei(come.length(), n => {
        let nth = come.length() - 1 - n
        thirsty_pen.row(i.thirsts, [
          thirsty.f.keg.to(of),
          thirsty.f.nth.to(nth.to_int64()),
          thirsty.f.thirst.to(come[nth]),
        ])
      }),
    ]
  },
)

///|
struct GiveAndCall {
  keg : @m.Field[GiveAndCall, @m.Id[Keg], @m.Told]
  gift : @m.Field[GiveAndCall, Int64, @m.Told]
  call : @m.Field[GiveAndCall, Int64, @m.Told]
}

///|
/// Gives something and calls for something in one.
let give_and_call : @m.Interaction[GiveAndCall, Unit, @m.System] = @m.interaction(
  "GiveAndCall",
  who=@m.system,
  outcome=@m.done(),
  i => {
    keg: i.arg_id("keg_id", keg.name, @m.anyones()),
    gift: i.arg("gift", @m.int),
    call: i.arg("call", @m.int),
  },
)

///|
struct ServeAll {
  keg : @m.Field[ServeAll, @m.Id[Keg], @m.Told]
}

///|
let serve_all : @m.Interaction[ServeAll, Unit, @m.System] = @m.interaction(
  "ServeAll",
  who=@m.system,
  outcome=@m.done(),
  i => { keg: i.arg_id("keg_id", keg.name, @m.anyones()), },
)

///|
let kegs : @m.Module = @m.module_(
  "kegs",
  [
    keg.part(),
    gift.part(),
    call.part(),
    thirsty.part(),
    ticket.part(),
    batch.part(),
    give_and_call.part(),
    serve_all.part(),
    tickets_anew.part(),
  ],
  wires=w => {
    w.compute(keg.f.given, @m.sum(gift, by=gift.f.keg, value=x => x[gift.f.n]))
    w.compute(keg.f.called, @m.sum(call, by=call.f.keg, value=x => x[call.f.n]))
    w.on(gift.born(), [
      @m.at(keg, e => @m.by_id(e[gift.f.keg]), (k, e) => {
        filled_up(k, e[gift.f.n])
      }),
    ])
    w.on(thirsty.born(), [
      @m.at(thirsty, _ => @m.own_row(), ticket_as_they_stood),
    ])
    w.when_asked(give_and_call, (i, _) => {
      let the_keg = (e : @m.Event[Keg, GiveAndCall]) => {
        @m.by_id(e[i.keg], missing=@m.refuse(no_keg))
      }
      [
        @m.at(keg, the_keg, (k, e) => {
          before_calls(
            @m.always(
              gift_pen.births(_ => {
                [gift.f.keg.from(k.id()), gift.f.n.from(e[i.gift])]
              }),
            ),
          )
        }),
        @m.at(keg, the_keg, (k, e) => {
          after_gifts(
            @m.when(
              (k[keg.f.given] - k[keg.f.called]).at_least(e[i.call]),
              call_pen.births(_ => {
                [call.f.keg.from(k.id()), call.f.n.from(e[i.call])]
              }),
            ).otherwise(@m.refuse(not_so_much)),
          )
        }),
      ]
    })
    w.when_asked(tickets_anew, tickets_anew_rules(last_in_list_first))
    w.when_asked(serve_all, (i, _) => {
      let in_keg = thirsty.f.keg
      [
        @m.each(
          thirsty,
          within=in_keg,
          of=e => e[i.keg],
          missing=no_keg,
          where_=(_, _) => @m.lit(true),
          through=most_thirsty_first,
          (t, _) => {
            let unpromised = t[in_keg.then(keg.f.given)] -
              t[in_keg.then(keg.f.called)]
            @m.when(
              unpromised.at_least(t[thirsty.f.thirst]),
              call_pen.births(_ => {
                [call.f.keg.from(t[in_keg]), call.f.n.from(t[thirsty.f.thirst])]
              }),
            ).otherwise(@m.skip(why="there is not so much left"))
          },
        ),
      ]
    })
  },
)

///|
struct TicketsAnew {
  keg : @m.Field[TicketsAnew, @m.Id[Keg], @m.Told]
}

///|
/// One more ticket for everybody who waits for this keg.
let tickets_anew : @m.Interaction[TicketsAnew, Unit, @m.System] = @m.interaction(
  "TicketsAnew",
  who=@m.system,
  outcome=@m.done(),
  i => { keg: i.arg_id("keg_id", keg.name, @m.anyones()), },
)

///|
fn tickets_anew_rules(
  through : @m.Through[Thirsty],
) -> (TicketsAnew, @m.Me[TicketsAnew, @m.System]) -> Array[@m.Step[TicketsAnew]] {
  (i, _) => {
    [
      @m.each(
        thirsty,
        within=thirsty.f.keg,
        of=e => e[i.keg],
        missing=no_keg,
        where_=(_, _) => @m.lit(true),
        through~,
        (t, _) => @m.always(ticket_for(t)),
      ),
    ]
  }
}

///|
/// Those that stand last in the list have theirs first.
let last_in_list_first : @m.Through[Thirsty] = ticket_pen.rows_in_turn(by=[
  thirsty.f.nth.falling(),
])

///|
/// Another module, which has nothing of its own and binds what is done for a call. Where a gift and a call
/// come at once, neither module says which of the two is first, or has to know that the other is there: the
/// places are the keg's, and are in what it lets others do.
let counter : @m.Module = @m.module_("counter", [], wires=w => {
  w.on(call.born(), [
    @m.at(keg, e => @m.by_id(e[call.f.keg]), (k, e) => serves(k, e[call.f.n])),
  ])
})

///|
async fn on_kegs(
  name : String,
  f : async (@trial.Trial, @m.Id[Keg], @m.By[@m.System]) -> Unit,
) -> Unit {
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open([kegs, counter], store~, starts_at=start)
    let one = t.seed(keg, [
      @trial.holds(keg.f.left, 3L),
      @trial.holds(keg.f.most, 5L),
    ])
    f(t, one, t.door().system("the cellar"))
    t.close()
  }
  on(@app.sqlite(":memory:")) catch {
    error => fail("on SQLite: \{told_of(error)}")
  }
  @bench.on_postgres(name, async fn(url) { on(@app.postgres(url)) }) catch {
    error => fail("on PostgreSQL: \{told_of(error)}")
  }
}

///|
async fn left_in_keg(t : @trial.Trial, one : @m.Id[Keg]) -> Int64 {
  guard t.row(keg, one) is Some(row) else { fail("no keg") }
  row[keg.f.left]
}

///|
async test "two causes that come at once go by the places of whom they meet at, and those of one place by what was given" {
  on_kegs("kegs_places", async fn(t, one, by) {
    // To 5 first, then 4 are served, nobody gets 2, and the last one is served.
    ignore(
      t
      .app()
      .dispatch(batch, by~, [
        batch.f.keg.to(one),
        batch.f.gifts.to([4L]),
        batch.f.calls.to([1L, 2L, 4L]),
        batch.f.come.to([]),
      ]),
    )
    assert_eq(left_in_keg(t, one), 0L)
  })
}

///|
/// How thirsty those were who have a ticket of this keg, by the numbers of the tickets.
async fn tickets_of(t : @trial.Trial) -> Array[Int64] {
  let all = t.rows(ticket).map(one => (one[ticket.f.no], one[ticket.f.thirst]))
  all.sort()
  assert_eq(
    all.map(one => one.0),
    Array::makei(all.length(), n => n.to_int64() + 1),
  )
  all.map(one => one.1)
}

///|
async test "numbers of one group go by what is written in what caused them, or in the rows that are gone through" {
  on_kegs("kegs_numbers", async fn(t, one, by) {
    ignore(
      t
      .app()
      .dispatch(batch, by~, [
        batch.f.keg.to(one),
        batch.f.gifts.to([]),
        batch.f.calls.to([]),
        batch.f.come.to([20L, 30L, 10L]),
      ]),
    )
    assert_eq(tickets_of(t), [20L, 30L, 10L])
    ignore(t.app().dispatch(tickets_anew, by~, [tickets_anew.f.keg.to(one)]))
    assert_eq(tickets_of(t), [20L, 30L, 10L, 10L, 30L, 20L])
  })
}

///|
/// Tickets only: for everybody who comes, and anew for all that wait.
fn tickets_only(
  ticketed : (@m.Host[Thirsty, Thirsty], @m.Event[Thirsty, Thirsty]) -> @m.Cases[
    Thirsty,
    Thirsty,
  ],
  through : @m.Through[Thirsty],
) -> Array[@m.Module] {
  [
    @m.module_(
      "tickets",
      [
        keg.part(),
        gift.part(),
        call.part(),
        thirsty.part(),
        ticket.part(),
        batch.part(),
        tickets_anew.part(),
      ],
      wires=w => {
        w.compute(
          keg.f.given,
          @m.sum(gift, by=gift.f.keg, value=x => x[gift.f.n]),
        )
        w.compute(
          keg.f.called,
          @m.sum(call, by=call.f.keg, value=x => x[call.f.n]),
        )
        w.on(thirsty.born(), [@m.at(thirsty, _ => @m.own_row(), ticketed)])
        w.when_asked(tickets_anew, tickets_anew_rules(through))
      },
    ),
  ]
}

///|
/// Some rows have nothing by which one could come before the other, and may still have to be gone through one by one.
async test "where no column is given the rows of a set go by their ids" {
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open(
      tickets_only(ticket_as_they_stood, ticket_pen.rows_in_turn()),
      store~,
      starts_at=start,
    )
    let one = t.seed(keg, [
      @trial.holds(keg.f.left, 3L),
      @trial.holds(keg.f.most, 5L),
    ])
    let cap = @kernel.Cap::mint()
    let by_id = []
    for thirst in 0L..<6L {
      let id = t.seed(thirsty, [
        @trial.holds(thirsty.f.keg, one),
        @trial.holds(thirsty.f.nth, 0L),
        @trial.holds(thirsty.f.thirst, thirst),
      ])
      by_id.push((id.text(cap), thirst))
    }
    by_id.sort()
    let by = t.door().system("the cellar")
    ignore(t.app().dispatch(tickets_anew, by~, [tickets_anew.f.keg.to(one)]))
    assert_eq(tickets_of(t), by_id.map(x => x.1))
    t.close()
  }
  on(@app.sqlite(":memory:"))
  @bench.on_postgres("kegs_by_id", async fn(url) { on(@app.postgres(url)) })
}

///|
async test "where nothing says in which order numbers of one group are given, it is not opened" {
  let opened = async fn(
    ticketed : (@m.Host[Thirsty, Thirsty], @m.Event[Thirsty, Thirsty]) -> @m.Cases[
      Thirsty,
      Thirsty,
    ],
    through : @m.Through[Thirsty],
  ) {
    let t = @trial.Trial::open(
      tickets_only(ticketed, through),
      store=@app.sqlite(":memory:"),
      starts_at=start,
    ) catch {
      @app.Rejected(found) =>
        return found.map(f => "\{f.check} \{f.at}").join("; ")
    }
    t.close()
    "opened"
  }
  let by_chance = @m.any_order(why="whoever comes first")
  inspect(opened(ticket_as_they_stood, last_in_list_first), content="opened")
  inspect(
    opened((t, _) => @m.always(ticket_for(t)), last_in_list_first),
    content=(
      #|C73.who_is_first tickets: Thirsty born#1 ; itself, for two causes
    ),
  )
  inspect(
    opened(ticket_as_they_stood, by_chance),
    content=(
      #|C73.who_is_first TicketsAnew#1 ; itself, for two rows of its set
    ),
  )
}

///|
async test "the rows of a set go by what is written in each, as the owner of what they meet in says" {
  on_kegs("kegs_rows", async fn(t, one, by) {
    for thirst in [2L, 1L, 4L] {
      ignore(
        t.seed(thirsty, [
          @trial.holds(thirsty.f.keg, one),
          @trial.holds(thirsty.f.nth, 0L),
          @trial.holds(thirsty.f.thirst, thirst),
        ]),
      )
    }
    let app = t.app()
    ignore(
      app.dispatch(give_and_call, by~, [
        give_and_call.f.keg.to(one),
        give_and_call.f.gift.to(5L),
        give_and_call.f.call.to(0L),
      ]),
    )
    ignore(app.dispatch(serve_all, by~, [serve_all.f.keg.to(one)]))
    let served = t.rows(call).map(c => c[call.f.n])
    served.sort()
    assert_eq(served, [0L, 1L, 4L])
  })
}

///|
async test "rows of two owners that move totals of a third go by what the third says" {
  on_kegs("kegs_totals", async fn(t, one, by) {
    let app = t.app()
    let asks = async fn(gives : Int64, calls : Int64) {
      code(async fn() {
        ignore(
          app.dispatch(give_and_call, by~, [
            give_and_call.f.keg.to(one),
            give_and_call.f.gift.to(gives),
            give_and_call.f.call.to(calls),
          ]),
        )
      })
    }
    assert_eq(asks(3L, 3L), "done")
    assert_eq(asks(1L, 2L), "not_so_much")
    assert_eq(t.rows(call).length(), 1)
  })
}

///|
test "a rule has a turn from each pen that gave it one, and what it writes over is told" {
  let said = fn(turn : (@m.Cases[Keg, Gift]) -> @m.Cases[Keg, Gift]) raise {
    let one = @m.module_("m", [], wires=w => {
      w.on(gift.born(), [
        @m.at(keg, e => @m.by_id(e[gift.f.keg]), (k, e) => {
          let to = e[gift.f.n]
          let over = @m.over_what_came_between(why="it is weighed anew")
          turn(@m.always(keg_pen.apply(k.set(keg.f.left, to, over~))))
        }),
      ])
    })
    let plan = @m.plans_of_modules([one], @kernel.Cap::mint())[0]
    let step = plan.wires[0].steps[0]
    let turns = step.turns.map(t => "\{t.pen} \{t.line.place}")
    guard step.arms[0].then is Apply([Set({ column, over: Some(over), .. })]) else {
      fail("it is said that something is written over")
    }
    (step.name, turns, (column, over.why))
  }
  let overs = ("left", Some("it is weighed anew"))
  let rule = "m: Gift born#1"
  @debug.assert_eq(said(cases => cases), (rule, [], overs))
  @debug.assert_eq(
    said(cases => keg_pen.in_turn(cases, place=4)),
    (rule, ["Keg 4"], overs),
  )
  @debug.assert_eq(
    said(cases => ticket_pen.in_turn(place=1, keg_pen.in_turn(cases, place=4))),
    (rule, ["Keg 4", "Ticket 1"], overs),
  )
}

///|
test "whose pen gave the order of the rows of a set is told, and that nobody's did" {
  let from = (through : @m.Through[Thirsty]) => {
    let one = @m.module_("m", [], wires=w => {
      w.on(call.born(), [
        @m.each(
          thirsty,
          within=thirsty.f.keg,
          of=e => e[call.f.keg],
          where_=(_, _) => @m.lit(true),
          through~,
          (_, _) => @m.always(@m.skip(why="only the order is asked for")),
        ),
      ])
    })
    match
      @m.plans_of_modules([one], @kernel.Cap::mint())[0].wires[0].steps[0].host {
      Each(each) => each.order_from
      At(_) => Some(["no set"])
    }
  }
  assert_eq(from(most_thirsty_first), Some(["Keg"]))
  assert_eq(
    from(call_pen.also_in_turn(most_thirsty_first)),
    Some(["Keg", "Call"]),
  )
  assert_eq(from(@m.any_order(why="each by itself")), None)
}
