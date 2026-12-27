// What a rule about many rows finds, by what is stored, by what is computed and along a reference: when
// somebody else changes it meanwhile, and in one dispatch.

///|
struct Yard {
  round : @m.Field[Yard, Int64, @m.Mutable]
}

///|
let yard_pen : @m.Pen[Yard] = @m.pen(@m.name("Yard"), c => {
  round: c.mutable("round", @m.int),
})

///|
let yard : @m.Entity[Yard] = yard_pen.entity()

///|
struct Crew {
  on : @m.Field[Crew, Int64, @m.Mutable]
}

///|
let crew_pen : @m.Pen[Crew] = @m.pen(@m.name("Crew"), c => {
  on: c.mutable("on", @m.int),
})

///|
let crew : @m.Entity[Crew] = crew_pen.entity()

///|
struct Cart {
  yard : @m.Field[Cart, @m.Id[Yard], @m.Link]
  crew : @m.Field[Cart, @m.Id[Crew], @m.Link]
  /// How often whoever goes through the yard has done something to it.
  swept : @m.Field[Cart, Int64, @m.Mutable]
  mark : @m.Field[Cart, Int64, @m.Mutable]
  loads : @m.Field[Cart, Int64, @m.Derived]
  manned : @m.Field[Cart, Int64, @m.Derived]
}

///|
let cart_ : @m.Pen[Cart] = @m.pen(@m.name("Cart"), c => {
  yard: c.refers("yard_id", yard.name),
  crew: c.refers("crew_id", crew.name),
  swept: c.mutable("swept", @m.int),
  mark: c.mutable("mark", @m.int),
  loads: c.derived("loads", @m.int),
  manned: c.derived("manned", @m.int),
})

///|
let cart : @m.Entity[Cart] = cart_.entity()

///|
/// A load on a cart; whoever put it there tells how often another cart had been swept by then.
struct Load {
  cart : @m.Field[Load, @m.Id[Cart], @m.Link]
  saw : @m.Field[Load, Int64, @m.Fixed]
}

///|
let load_ : @m.Pen[Load] = @m.pen(@m.name("Load"), c => {
  cart: c.refers("cart_id", cart.name),
  saw: c.col("saw", @m.int),
})

///|
let load : @m.Entity[Load] = load_.entity()

///|
/// Which carts are gone through.
enum Which {
  /// All of the yard, and the yard is changed as well.
  Whole
  /// Those with a load, by a count that is kept.
  Loaded
  /// Those with somebody on them, by a value looked up at the crew.
  Manned
  /// The same, by a condition that goes to the crew itself.
  AlongCrew
  /// Those with a mark, which is stored.
  Marked
}

///|
fn Which::condition(self : Which) -> @m.Condition[Cart] {
  match self {
    Whole => @m.condition("any", of=cart, _ => @m.lit(true))
    Loaded =>
      @m.condition("loaded", of=cart, c => c[cart.f.loads].more(@m.lit(0)))
    Manned =>
      @m.condition("manned", of=cart, c => c[cart.f.manned].more(@m.lit(0)))
    AlongCrew =>
      @m.condition("along_crew", of=cart, c => {
        c[cart.f.crew.then(crew.f.on)].more(@m.lit(0))
      })
    Marked =>
      @m.condition("marked", of=cart, c => c[cart.f.mark].more(@m.lit(0)))
  }
}

///|
/// Those that make a cart another in the same layer come after it, and it goes by what was before them.
fn[V] go_through(
  which : Which,
  of : (@m.Event[Cart, V]) -> @m.Expr[Cart, V, @m.Id[Yard]],
) -> @m.Step[V] {
  @m.each(
    cart,
    within=cart.f.yard,
    of~,
    where_=(c, _) => c.holds(which.condition()),
    through=@m.any_order(why="each by itself"),
    (c, _) => {
      cart_.in_turn(
        place=0,
        crew_pen.in_turn(
          place=0,
          @m.always(cart_.apply(c.set(cart.f.swept, @m.lit(1)))),
        ),
      )
    },
  )
}

///|
/// Where a decision waits once all it goes by is held.
struct Gate {
  mut times : Int32
  mut then : (async () -> Unit)?
}

///|
async fn Gate::pass(self : Gate) -> Unit {
  // A decision is tried before anything is held, and then again.
  self.times += 1
  if self.times == 2 && self.then is Some(then) {
    self.then = None
    then()
  }
}

///|
struct Tour {
  yard : @m.Field[Tour, @m.Id[Yard], @m.Told]
}

///|
/// Whether more may come in later is not said.
fn tour(gate : Gate) -> @m.Interaction[Tour, Unit, @m.System] {
  @m.interaction(
    "Tour",
    who=@m.system,
    outcome=@m.done(),
    i => { yard: i.arg_id("yard_id", yard.name, @m.anyones()), },
    decide=(_, _, _) => {
      gate.pass()
      []
    },
  )
}

///|
fn tour_rules(i : Tour, which : Which) -> Array[@m.Step[Tour]] {
  let out = [go_through(which, e => e[i.yard])]
  if which is Whole {
    out.push(
      @m.at(yard, e => @m.by_id(e[i.yard]), (y, _) => {
        @m.always(yard_pen.apply(y.set(yard.f.round, @m.lit(1))))
      }),
    )
  }
  out
}

///|
struct Come {
  yard : @m.Field[Come, @m.Id[Yard], @m.Told]
  crew : @m.Field[Come, @m.Id[Crew], @m.Told]
  other : @m.Field[Come, @m.Id[Cart], @m.Told]
  look : @m.Field[Come, @m.Id[Cart], @m.Told]
  looks : @m.Protects[Come, Cart]
  carts : @m.Appends[Come, Cart]
  loads : @m.Appends[Come, Load]
}

///|
/// Brings about that one more cart is among those gone through, having seen how often `look` was swept.
fn come(gate : Gate, which : Which) -> @m.Interaction[Come, Unit, @m.System] {
  let apart = "each is another row"
  @m.interaction(
    "Come",
    who=@m.system,
    outcome=@m.done(),
    i => {
      yard: i.arg_id("yard_id", yard.name, @m.anyones().on_its_own(why=apart)),
      crew: i.arg_id("crew_id", crew.name, @m.anyones().on_its_own(why=apart)),
      other: i.arg_id("other_id", cart.name, @m.anyones().on_its_own(why=apart)),
      look: i.arg_id("look_id", cart.name, @m.anyones().on_its_own(why=apart)),
      looks: i.protects(cart, c => [c.swept.col()]),
      carts: i.appends(cart),
      loads: i.appends(load),
    },
    decide=(ctx, args, i) => {
      let saw = ctx.one(i.looks, args[i.look]).unwrap()[cart.f.swept]
      gate.pass()
      let out = [
        load_.row(i.loads, [load.f.cart.to(args[i.other]), load.f.saw.to(saw)]),
      ]
      if which is Whole {
        out.push(
          cart_.row(i.carts, [
            cart.f.yard.to(args[i.yard]),
            cart.f.crew.to(args[i.crew]),
            cart.f.swept.to(0),
            cart.f.mark.to(9),
          ]),
        )
      }
      out
    },
  )
}

///|
fn come_rules(i : Come, which : Which) -> Array[@m.Step[Come]] {
  if which is (Manned | AlongCrew) {
    [
      @m.at(crew, e => @m.by_id(e[i.crew]), (c, _) => {
        @m.always(crew_pen.apply(c.set(crew.f.on, @m.lit(1))))
      }),
    ]
  } else {
    []
  }
}

///|
fn keeps_count(w : @m.Wiring) -> Unit {
  w.compute(cart.f.loads, @m.count(load, by=load.f.cart))
  w.compute(cart.f.manned, @m.lookup(cart.f.crew.then(crew.f.on)))
}

///|
priv struct Ground {
  yard : @m.Id[Yard]
  idle : @m.Id[Crew]
  /// It has a load, a mark and somebody on it.
  look : @m.Id[Cart]
  /// It has none of them.
  other : @m.Id[Cart]
}

///|
async fn ground(t : @trial.Trial) -> Ground {
  let yard_ = t.seed(yard, [@trial.holds(yard.f.round, 0)])
  let idle = t.seed(crew, [@trial.holds(crew.f.on, 0)])
  let busy = t.seed(crew, [@trial.holds(crew.f.on, 1)])
  let a_cart = async fn(by : @m.Id[Crew], mark : Int64) {
    t.seed(cart, [
      @trial.holds(cart.f.yard, yard_),
      @trial.holds(cart.f.crew, by),
      @trial.holds(cart.f.swept, 0),
      @trial.holds(cart.f.mark, mark),
    ])
  }
  let look = a_cart(busy, 1)
  let other = a_cart(idle, 0)
  ignore(
    t.seed(load, [@trial.holds(load.f.cart, look), @trial.holds(load.f.saw, 9)]),
  )
  { yard: yard_, idle, look, other, }
}

///|
/// Until somebody waits for a lock in this database.
async fn somebody_waits(driver : &@driver.DatabaseDriver) -> Unit {
  for _ in 0..<3000 {
    let rows = driver.query(
      "SELECT 1 FROM pg_locks l JOIN pg_stat_activity a ON a.pid = l.pid WHERE NOT l.granted AND a.datname = current_database()",
      [],
    )
    if rows is [_, ..] {
      return
    }
    @async.sleep(10)
  }
  fail("nobody waits for it")
}

///|
/// One more cart comes among them while they are gone through. Whichever of the two stands in the middle,
/// the other waits for it. Told is whether the new one was swept, and what whoever brought it saw.
async fn come_while(
  url : String,
  which : Which,
  comes_first~ : Bool,
) -> (Int64, Int64) {
  let gate = { times: 0, then: None, }
  let (come, tour) = (come(gate, which), tour(gate))
  let t = @trial.Trial::open(
    [
      @m.module_(
        "yards",
        [
          yard.part(),
          crew.part(),
          cart.part(),
          load.part(),
          come.part(),
          tour.part(),
        ],
        wires=w => {
          keeps_count(w)
          w.when_asked(come, (i, _) => come_rules(i, which))
          w.when_asked(tour, (i, _) => tour_rules(i, which))
        },
      ),
    ],
    store=@app.postgres(url),
    starts_at=start,
  )
  let g = ground(t)
  let system = t.door().system("the yard")
  let comes = async fn() {
    ignore(
      t
      .app()
      .dispatch(come, by=system, [
        come.f.yard.to(g.yard),
        come.f.crew.to(g.idle),
        come.f.other.to(g.other),
        come.f.look.to(g.look),
      ]),
    )
  }
  let goes = async fn() {
    ignore(t.app().dispatch(tour, by=system, [tour.f.yard.to(g.yard)]))
  }
  let (first, second) = if comes_first { (comes, goes) } else { (goes, comes) }
  let watching : &@driver.DatabaseDriver = @driver.PostgresDriver::open(
    url,
    max_connections=1,
  )
  @async.with_task_group(async fn(group) {
    gate.times = 0
    gate.then = Some(async fn() {
      group.spawn_bg(second)
      somebody_waits(watching)
    })
    first()
  })
  watching.close()
  let swept = if which is Whole {
    t.rows(cart).filter(c => c[cart.f.mark] == 9)[0][cart.f.swept]
  } else {
    t.row(cart, g.other).unwrap()[cart.f.swept]
  }
  let saw = t.rows(load).filter(l => l[load.f.cart] == g.other)[0][load.f.saw]
  assert_eq(t.loose_ends().unlocked, [])
  t.close()
  (swept, saw)
}

///|
/// By all of these ways the two are done one after the other: either the cart was there and was swept, and
/// whoever brought it saw nothing swept; or it came later, was not, and he did.
async test "postgres: a row that comes among those gone through was there before all of it or after all of it" {
  for
    one in [
      ("whole", Which::Whole),
      ("loaded", Loaded),
      ("manned", Manned),
      ("along_crew", AlongCrew),
    ] {
    let (at, which) = one
    @bench.on_postgres("come_first_\{at}", async fn(url) {
      assert_eq(come_while(url, which, comes_first=true), (1, 0), msg=at)
    })
    @bench.on_postgres("gone_through_first_\{at}", async fn(url) {
      assert_eq(come_while(url, which, comes_first=false), (0, 1), msg=at)
    })
  }
}

///|
struct Fit {
  yard : @m.Field[Fit, @m.Id[Yard], @m.Told]
  crew : @m.Field[Fit, @m.Id[Crew], @m.Told]
  other : @m.Field[Fit, @m.Id[Cart], @m.Told]
}

///|
let fit : @m.Interaction[Fit, Unit, @m.System] = {
  let apart = "each is another row"
  @m.interaction("Fit", who=@m.system, outcome=@m.done(), i => {
    yard: i.arg_id("yard_id", yard.name, @m.anyones().on_its_own(why=apart)),
    crew: i.arg_id("crew_id", crew.name, @m.anyones().on_its_own(why=apart)),
    other: i.arg_id("other_id", cart.name, @m.anyones().on_its_own(why=apart)),
  })
}

///|
/// Makes the other cart one of those gone through in every way there is. `at_once`: they are gone through
/// by a rule beside those that do so; else by one that the new load causes.
fn fit_rules(i : Fit, which : Which, at_once~ : Bool) -> Array[@m.Step[Fit]] {
  let out = [
    @m.at(crew, e => @m.by_id(e[i.crew]), (c, _) => {
      crew_pen.in_turn(
        place=1,
        @m.always(crew_pen.apply(c.set(crew.f.on, @m.lit(1)))),
      )
    }),
    @m.at(cart, e => @m.by_id(e[i.other]), (c, _) => {
      cart_.in_turn(
        place=1,
        @m.always(
          cart_.apply(c.set(cart.f.mark, @m.lit(1)), more=[
            load_.born(_ => {
              [load.f.cart.from(c.id()), load.f.saw.from(@m.lit(5))]
            }),
          ]),
        ),
      )
    }),
  ]
  if at_once {
    out.push(go_through(which, e => e[i.yard]))
  }
  out
}

///|
/// Whether the cart that has come to fit in the same dispatch is swept.
async fn fits_in_time(
  store : @app.Store,
  which : Which,
  at_once~ : Bool,
) -> Int64 {
  let t = @trial.Trial::open(
    [
      @m.module_(
        "yards",
        [yard.part(), crew.part(), cart.part(), load.part(), fit.part()],
        wires=w => {
          keeps_count(w)
          w.when_asked(fit, (i, _) => fit_rules(i, which, at_once~))
          if !at_once {
            w.on(load.born(), [
              go_through(which, e => e[load.f.cart.then(cart.f.yard)]),
            ])
          }
        },
      ),
    ],
    store~,
    starts_at=start,
  )
  let g = ground(t)
  ignore(
    t
    .app()
    .dispatch(fit, by=t.door().system("the yard"), [
      fit.f.yard.to(g.yard),
      fit.f.crew.to(g.idle),
      fit.f.other.to(g.other),
    ]),
  )
  assert_eq(t.row(cart, g.look).unwrap()[cart.f.swept], 1)
  let swept = t.row(cart, g.other).unwrap()[cart.f.swept]
  t.close()
  swept
}

///|
/// The rule that is said to be the first reads all rows as they were, what is computed no less than what is stored. What
/// the others cause in turn reads the latest.
async test "what is computed is read as what is stored is: as it was by the rule before the others, the latest by those that follow" {
  for
    one in [
      ("marked", Which::Marked),
      ("loaded", Loaded),
      ("manned", Manned),
      ("along_crew", AlongCrew),
    ] {
    let (at, which) = one
    let both = async fn(store : @app.Store, on : String) {
      assert_eq(
        fits_in_time(store, which, at_once=true),
        0,
        msg="\{at}, beside, \{on}",
      )
    }
    let after = async fn(store : @app.Store, on : String) {
      assert_eq(
        fits_in_time(store, which, at_once=false),
        1,
        msg="\{at}, after, \{on}",
      )
    }
    both(@app.sqlite(":memory:"), "SQLite")
    after(@app.sqlite(":memory:"), "SQLite")
    @bench.on_postgres("fits_beside_\{at}", async fn(url) {
      both(@app.postgres(url), "PostgreSQL")
    })
    @bench.on_postgres("fits_after_\{at}", async fn(url) {
      after(@app.postgres(url), "PostgreSQL")
    })
  }
}
