// Many at once in one row: seats of a show are asked for by the batch, and the last one closes it.

///|
enum ShowState {
  OnSale
  SoldOut
  Off
}

///|
impl @m.Choice for ShowState with fn text(self) {
  match self {
    OnSale => "on_sale"
    SoldOut => "sold_out"
    Off => "off"
  }
}

///|
impl @m.State for ShowState with fn next(self) {
  match self {
    OnSale => [SoldOut, Off]
    SoldOut => [Off]
    Off => []
  }
}

///|
enum WishState {
  Asked
  Got
  Missed
}

///|
impl @m.Choice for WishState with fn text(self) {
  match self {
    Asked => "asked"
    Got => "got"
    Missed => "missed"
  }
}

///|
impl @m.State for WishState with fn next(self) {
  match self {
    Asked => [Got, Missed]
    Got => [Missed]
    Missed => []
  }
}

///|
struct Show {
  capacity : @m.Field[Show, Int64, @m.Fixed]
  taken : @m.Field[Show, Int64, @m.Derived]
  owed : @m.Field[Show, Int64, @m.Derived]
  state : @m.Field[Show, ShowState, @m.Staged]
}

///|
let show_pen : @m.Pen[Show] = @m.pen(
  @m.name("Show"),
  c => {
    capacity: c.col("capacity", @m.int),
    taken: c.derived("taken", @m.int),
    owed: c.derived("owed", @m.int),
    state: c.state("state", all=[OnSale, SoldOut, Off], born=[OnSale]),
  },
  checks=s => {
    [@m.check(x => x[s.taken].at_most(x[s.capacity]), or_refuse=slot_closed)]
  },
)

///|
let show : @m.Entity[Show] = show_pen.entity()

///|
struct Wish {
  show : @m.Field[Wish, @m.Id[Show], @m.Link]
  nth : @m.Field[Wish, Int64, @m.Fixed]
  state : @m.Field[Wish, WishState, @m.Staged]
}

///|
let wish_pen : @m.Pen[Wish] = @m.pen(@m.name("Wish"), c => {
  show: c.refers("show_id", show.name),
  nth: c.col("nth", @m.int),
  state: c.state("state", all=[Asked, Got, Missed], born=[Asked]),
})

///|
let wish : @m.Entity[Wish] = wish_pen.entity()

///|
/// What is paid back to whoever had a seat of a show that is off.
struct PaidBack_ {
  wish : @m.Field[PaidBack_, @m.Id[Wish], @m.Link]
  show : @m.Field[PaidBack_, @m.Id[Show], @m.Link]
}

///|
let paid_back__pen : @m.Pen[PaidBack_] = @m.pen(@m.name("PaidBackSeat"), c => {
  wish: c.refers("wish_id", wish.name),
  show: c.refers("show_id", show.name),
})

///|
let paid_back_ : @m.Entity[PaidBack_] = paid_back__pen.entity()

///|
struct PutOn {
  capacity : @m.Field[PutOn, Int64, @m.Told]
  shows : @m.Appends[PutOn, Show]
}

///|
let put_on : @m.Interaction[PutOn, Unit, @m.System] = @m.interaction(
  "PutOn",
  who=@m.system,
  outcome=@m.done(),
  i => { capacity: i.arg("capacity", @m.int), shows: i.appends(show), },
  decide=(_, args, i) => {
    [
      show_pen.row(i.shows, [
        show.f.capacity.to(args[i.capacity]),
        show.f.state.born(OnSale),
      ]),
    ]
  },
)

///|
struct AskSeats {
  show : @m.Field[AskSeats, @m.Id[Show], @m.Told]
  many : @m.Field[AskSeats, Int64, @m.Told]
  wishes : @m.Appends[AskSeats, Wish]
}

///|
let ask_seats : @m.Interaction[AskSeats, Unit, @m.System] = @m.interaction(
  "AskSeats",
  who=@m.system,
  outcome=@m.done(),
  i => {
    show: i.arg_id("show_id", show.name, @m.anyones()),
    many: i.arg("many", @m.int),
    wishes: i.appends(wish),
  },
  decide=(_, args, i) => {
    Array::makei(args[i.many].to_int(), n => {
      wish_pen.row(i.wishes, [
        wish.f.show.to(args[i.show]),
        wish.f.nth.to((args[i.many].to_int() - n).to_int64()),
        wish.f.state.born(Asked),
      ])
    })
  },
)

///|
struct CallOff {
  show : @m.Field[CallOff, @m.Id[Show], @m.Told]
}

///|
let call_off : @m.Interaction[CallOff, Unit, @m.System] = @m.interaction(
  "CallOff",
  who=@m.system,
  outcome=@m.done(),
  i => { show: i.arg_id("show_id", show.name, @m.anyones()), },
)

///|
fn call_off_rules(
  i : CallOff,
  _ : @m.Me[CallOff, @m.System],
) -> Array[@m.Step[CallOff]] {
  [
    @m.at(show, e => @m.by_id(e[i.show], missing=@m.refuse(no_slot)), (s, _) => {
      @m.always(
        show_pen.apply(
          s.moves(
            show.f.state,
            from=[OnSale, SoldOut],
            to=Off,
            or_refuse=slot_closed,
          ),
        ),
      )
    }),
  ]
}

///|
/// Whoever is served first is told by the show: by the number of the wish.
let seats : @m.Module = @m.module_(
  "seats",
  [
    show.part(),
    wish.part(),
    paid_back_.part(),
    put_on.part(),
    ask_seats.part(),
    call_off.part(),
  ],
  wires=w => {
    w.when_asked(call_off, call_off_rules)
    w.compute(
      show.f.taken,
      @m.count(wish, by=wish.f.show, where_=x => x[wish.f.state].among([Got])),
    )
    w.compute(
      show.f.owed,
      @m.count(paid_back_, by=paid_back_.f.show, where_=_ => @m.lit(true)),
    )
    w.on(wish.born(), [
      // Each gets one while there is one left.
      @m.at(wish, _ => @m.own_row(), (x, e) => {
        let { taken, capacity, state, .. } = show.f
        let has = wish.f.show.then(taken)
        wish_pen.in_turn(
          by=[e[wish.f.nth].first_least()],
          @m.when(
            x[wish.f.show.then(state)].among([OnSale]) &
            x[has].less(x[wish.f.show.then(capacity)]),
            wish_pen.apply(
              x.moves(wish.f.state, from=[Asked], to=Got, or_refuse=slot_closed),
            ),
          ).otherwise(
            wish_pen.apply(
              x.moves(
                wish.f.state,
                from=[Asked],
                to=Missed,
                or_refuse=slot_closed,
              ),
            ),
          ),
        )
      }),
    ])
    w.on(wish.f.state.enters(Got), [
      @m.at(show, e => @m.by_id(e[wish.f.show], missing=@m.refuse(no_slot)), (
        s,
        e,
      ) => {
        show_pen.in_turn(
          by=[e[wish.f.nth].first_least()],
          @m.when(
            s[show.f.taken].at_least(s[show.f.capacity]),
            show_pen.apply(
              s.moves(
                show.f.state,
                from=[OnSale],
                to=SoldOut,
                or_refuse=slot_closed,
              ),
            ),
          ).otherwise(@m.skip(why="there are some left")),
        )
      }),
    ])
    w.on(show.f.state.enters(Off), [
      @m.each(
        wish,
        within=wish.f.show,
        of=e => e.id(),
        where_=(x, _) => x[wish.f.state].among([Got]),
        rows=WithNew,
        door=@m.still_open(
          why="nobody is let in, a show that is off gives no seat",
        ),
        (x, _) => {
          @m.always(
            wish_pen.apply(
              x.moves(
                wish.f.state,
                from=[Got],
                to=Missed,
                or_refuse=slot_closed,
              ),
              more=[
                paid_back__pen.born(_ => {
                  [
                    paid_back_.f.wish.from(x.id()),
                    paid_back_.f.show.from(x[wish.f.show]),
                  ]
                }),
              ],
            ),
          )
        },
      ),
    ])
  },
)

///|
/// On one database, told by the environment: the statements are read off the log of the driver.
async fn on_seats(name : String, f : async (@trial.Trial) -> Unit) -> Unit {
  let on = async fn(store : @app.Store) {
    let trial = @trial.Trial::open([seats], store~, starts_at=start)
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
async fn states(t : @trial.Trial, entity : String) -> Array[(String, Int64)] {
  let engine = t.under()
  let out = []
  for
    row in engine.env.driver.query(
      "SELECT \{engine.tables.columns(entity, "t")} FROM \{@names.table(entity)} t",
      [],
    ) {
    let row = engine.tables.read(entity, row)
    let text = match row.cells.get("state") {
      Some(Text(x)) => x
      _ => ""
    }
    let n = match (row.cells.get("nth"), row.cells.get("taken")) {
      (Some(Int(n)), _) | (_, Some(Int(n))) => n
      _ => 0L
    }
    out.push((text, n))
  }
  out.sort_by((a, b) => a.1.compare(b.1))
  out
}

///|
async test "seats asked for by the batch: those first in line get them, and the last closes it" {
  on_seats("seats_batch", async fn(t) {
    let app = t.app()
    let system = t.door().system("the box office")
    let the_show = app
      .dispatch(put_on, by=system, [put_on.f.capacity.to(3L)])
      .born(show)[0]
    let asks = async fn(n : Int64) {
      ignore(
        app.dispatch(ask_seats, by=system, [
          ask_seats.f.show.to(the_show),
          ask_seats.f.many.to(n),
        ]),
      )
    }
    asks(2L)
    assert_eq(states(t, "Show"), [("on_sale", 2L)])
    asks(3L)
    assert_eq(states(t, "Show"), [("sold_out", 3L)])
    assert_eq(states(t, "Wish").map(x => "\{x.1} \{x.0}"), [
      "1 got", "1 got", "2 got", "2 missed", "3 missed",
    ])
    asks(1L)
    ignore(app.dispatch(call_off, by=system, [call_off.f.show.to(the_show)]))
    assert_eq(states(t, "Show"), [("off", 0L)])
    assert_eq(states(t, "PaidBackSeat").length(), 3)
    println("NOTES \{t.under().layer_notes().join(" | ")}")
  })
}

///|
async test "how many statements for one, ten and a hundred" {
  on_seats("seats_count", async fn(t) {
    let app = t.app()
    let system = t.door().system("the box office")
    for n in [1L, 10L, 100L] {
      let the_show = app
        .dispatch(put_on, by=system, [put_on.f.capacity.to(1000L)])
        .born(show)[0]
      println("MARK ask \{n}")
      ignore(
        app.dispatch(ask_seats, by=system, [
          ask_seats.f.show.to(the_show),
          ask_seats.f.many.to(n),
        ]),
      )
      println("MARK off \{n}")
      ignore(app.dispatch(call_off, by=system, [call_off.f.show.to(the_show)]))
      println("MARK end")
    }
  })
}

///|
/// Sixteen at once ask for seats of three shows, and now and then a show is called off.
async test "postgres: many ask at once and shows are called off among them" {
  for seed in 1..<9 {
    @bench.on_postgres("seats_rush", async fn(url) {
      let t = @trial.Trial::open(
        [seats],
        store=@app.postgres(url),
        starts_at=start,
      )
      let app = t.app()
      let system = t.door().system("the box office")
      let shows = []
      for n in [7L, 20L, 60L] {
        shows.push(
          app.dispatch(put_on, by=system, [put_on.f.capacity.to(n)]).born(show)[0],
        )
      }
      let said : Map[String, Int32] = Map([])
      let tell = (what : String) => said[what] = said.get(what).unwrap_or(0) + 1
      @async.with_task_group(fn(group) {
        for who in 0..<16 {
          group.spawn_bg(async fn() {
            let mut x = (seed * 7919 + who * 104729 + 1).reinterpret_as_uint()
            let next = (n : Int32) => {
              x = x * 1664525U + 1013904223U
              ((x >> 16) % n.reinterpret_as_uint()).reinterpret_as_int()
            }
            for _ in 0..<12 {
              let one = shows[next(3)]
              let off = next(24) == 0
              try {
                if off {
                  ignore(
                    app.dispatch(call_off, by=system, [call_off.f.show.to(one)]),
                  )
                } else {
                  ignore(
                    app.dispatch(ask_seats, by=system, [
                      ask_seats.f.show.to(one),
                      ask_seats.f.many.to((1 + next(5)).to_int64()),
                    ]),
                  )
                }
                tell(if off { "off" } else { "asked" })
              } catch {
                error => tell(told_of(error))
              }
            }
          })
        }
      })
      let wrong = t.under().env.driver.query(
        (
          #|SELECT s."id" FROM "Show" s
          #|LEFT JOIN LATERAL (SELECT count(*) FILTER (WHERE w."state" = 'got') AS got,
          #|  count(*) FILTER (WHERE w."state" = 'asked') AS asked, count(*) AS n
          #|  FROM "Wish" w WHERE w."show_id" = s."id") w ON true
          #|LEFT JOIN LATERAL (SELECT count(*) AS n, count(DISTINCT p."wish_id") AS different
          #|  FROM "PaidBackSeat" p WHERE p."show_id" = s."id") p ON true
          #|WHERE s."taken" <> w.got OR w.asked <> 0 OR s."taken" > s."capacity" OR s."owed" <> p.n
          #|  OR p.n <> p.different
          #|  OR (s."state" = 'on_sale' AND (w.got >= s."capacity" OR w.n <> w.got OR p.n <> 0))
          #|  OR (s."state" = 'sold_out' AND (w.got <> s."capacity" OR p.n <> 0))
          #|  OR (s."state" = 'off' AND w.got <> 0)
        ),
        [],
      )
      println(
        "RUSH \{seed} \{said.to_array().map(x => "\{x.0}=\{x.1}").join(" ")} \{states(t, "Show").map(x => x.0).join(",")} paid=\{states(t, "PaidBackSeat").length()} got=\{states(t, "Wish").filter(x => x.0 == "got").length()} wrong=\{wrong.length()}",
      )
      t.close()
      assert_eq(wrong.length(), 0)
    })
  }
}
