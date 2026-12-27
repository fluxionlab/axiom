// A hall is closed, and whoever is in it and has few faults is told. Nobody comes in among them from then on:
// that is asked of a guest when he is written, and by then nobody knows any more what the hall was closed with.

///|
priv struct Hall {
  over : @m.Field[Hall, Bool, @m.Mutable]
}

///|
let hall_pen : @m.Pen[Hall] = @m.pen(@m.name("Hall"), c => {
  over: c.mutable("over", @m.bool),
})

///|
let hall : @m.Entity[Hall] = hall_pen.entity()

///|
priv struct Caller {
  hall : @m.Field[Caller, @m.Id[Hall], @m.Link]
  faults : @m.Field[Caller, Int64, @m.Mutable]
  bound : @m.Field[Caller, Int64, @m.Fixed]
  told : @m.Field[Caller, Int64, @m.Mutable]
}

///|
let caller_pen : @m.Pen[Caller] = @m.pen(@m.name("Caller"), c => {
  hall: c.refers("hall_id", hall.name),
  faults: c.mutable("faults", @m.int),
  bound: c.col("bound", @m.int),
  told: c.mutable("told", @m.int),
})

///|
let caller : @m.Entity[Caller] = caller_pen.entity()

///|
let hall_over : @m.Refusal = @m.refusal("hall_over", status=409)

///|
let few_faults : @m.Who[Caller] = @m.callers("caller", of=caller, live=me => {
  [(me[caller.f.faults].less(@m.lit(3L)), hall_over)]
})

///|
priv struct Faults {
  caller : @m.Field[Faults, @m.Id[Caller], @m.Told]
  faults : @m.Field[Faults, Int64, @m.Told]
}

///|
let faults_of : @m.Interaction[Faults, Unit, @m.System] = @m.interaction(
  "Faults",
  who=@m.system,
  outcome=@m.done(),
  i => {
    caller: i.arg_id("caller_id", caller.name, @m.anyones()),
    faults: i.arg("faults", @m.int),
  },
)

///|
fn faults_of_rules(
  i : Faults,
  _ : @m.Me[Faults, @m.System],
) -> Array[@m.Step[Faults]] {
  [
    @m.at(caller, e => @m.by_id(e[i.caller]), (p, e) => {
      @m.always(caller_pen.apply(p.set(caller.f.faults, e[i.faults])))
    }),
  ]
}

///|
priv struct Closes {
  hall : @m.Field[Closes, @m.Id[Hall], @m.Told]
  most : @m.Field[Closes, Int64, @m.Told]
  one : @m.Field[Closes, @m.Id[Caller], @m.Told]
}

///|
/// Who is told.
#derive(Debug)
priv enum Picks {
  /// By a value that is written there, or by a column of his own.
  Written
  Kept
  /// The same, and only where what closes it says so.
  WhereTold
  /// What closes it says how many faults, whether everybody, or who.
  FewerThanTold
  OrEverybody
  CountsOrEverybody
  Himself
}

///|
fn Picks::of(
  self : Picks,
  g : @m.Raw[Caller, Closes],
  e : @m.Event[Caller, Closes],
  i : Closes,
) -> @m.Expr[Caller, Closes, Bool] {
  let few = g[caller.f.faults].less(@m.lit(3L))
  let told = e[i.most].less(@m.lit(100L))
  match self {
    Written => few
    Kept => g[caller.f.faults].less(g[caller.f.bound])
    WhereTold => few & told
    FewerThanTold => g[caller.f.faults].less(e[i.most])
    OrEverybody => few | told
    CountsOrEverybody => few_faults.is_live(g.id()) | told
    Himself => g.id().equals(e[i.one])
  }
}

///|
let closes : @m.Interaction[Closes, Unit, @m.System] = @m.interaction(
  "Closes",
  who=@m.system,
  outcome=@m.done(),
  i => {
    hall: i.arg_id("hall_id", hall.name, @m.anyones()),
    most: i.arg("most", @m.int),
    one: i.arg_id(
      "one_id",
      caller.name,
      @m.anyones().on_its_own(why="any of them will do"),
    ),
  },
)

///|
fn closes_rules(
  i : Closes,
  picks : Picks,
  door : @m.Shut[Caller, Hall],
) -> Array[@m.Step[Closes]] {
  [
    @m.at(hall, e => @m.by_id(e[i.hall]), (h, _) => {
      @m.always(hall_pen.apply(h.set(hall.f.over, @m.lit(true))))
    }),
    @m.each(
      caller,
      within=caller.f.hall,
      of=e => e[i.hall],
      where_=(g, e) => picks.of(g, e, i),
      through=@m.any_order(why="each by himself"),
      door~,
      (g, _) => @m.always(caller_pen.apply(g.set(caller.f.told, @m.lit(1L)))),
    ),
  ]
}

///|
fn halls(
  picks : Picks,
  door : @m.Shut[Caller, Hall],
) -> (Array[@m.Module], @m.Interaction[Closes, Unit, @m.System]) {
  (
    [
      @m.module_(
        "halls",
        [hall.part(), caller.part(), faults_of.part(), closes.part()],
        wires=w => {
          w.when_asked(faults_of, faults_of_rules)
          w.when_asked(closes, (i, _) => closes_rules(i, picks, door))
        },
      ),
    ],
    closes,
  )
}

///|
let none_after : @m.Shut[Caller, Hall] = @m.closed(
  (h, _) => h[hall.f.over],
  or_refuse=hall_over,
)

///|
test "who is behind a door that is shut is not told by what has shut it, compared with him" {
  let told = (what : String) => {
    "C8 Closes#2: chooses the Caller it goes through by a condition that asks one thing of the Caller and of what causes the rule at once (\{what}), and shuts the door behind them. Whether one more comes in is asked when that Caller is written, and what the rule was caused by is not known then: keep what it is compared with in a column of the Caller itself, or say with door=still_open(..) that others may come in"
  }
  for
    one in (
      [
        (Written, []),
        (Kept, []),
        (WhereTold, []),
        (FewerThanTold, [told("most")]),
        (OrEverybody, [told("most")]),
        (CountsOrEverybody, [told("most")]),
        (Himself, [told("one_id")]),
      ] : Array[(Picks, Array[String])]) {
    let (picks, wanted) = one
    let found = (door : @m.Shut[Caller, Hall]) => {
      @app.check_all(halls(picks, door).0).map(f => "\{f}")
    }
    assert_eq(found(none_after), wanted)
    // Where others may come in, nothing is asked of them later.
    assert_eq(found(@m.still_open(why="they are told another day")), [])
  }
}

///|
/// The hall is closed; then somebody who had many faults has none, and so does one who is told already.
async fn after_it_is_shut(
  picks : Picks,
  most : Int64,
  store : @app.Store,
) -> String {
  let (modules, closes) = halls(picks, none_after)
  let t = @trial.Trial::open(modules, store~, starts_at=start)
  let by = t.door().system("the porter")
  let at = t.seed(hall, [@trial.holds(hall.f.over, false)])
  let comes = async fn(faults : Int64) {
    t.seed(caller, [
      @trial.holds(caller.f.hall, at),
      @trial.holds(caller.f.faults, faults),
      @trial.holds(caller.f.bound, 3L),
      @trial.holds(caller.f.told, 0L),
    ])
  }
  let (many, few) = (comes(9L), comes(1L))
  let sets = async fn(who : @m.Id[Caller], n : Int64) {
    code(() => {
      ignore(
        t
        .app()
        .dispatch(faults_of, by~, [
          faults_of.f.caller.to(who),
          faults_of.f.faults.to(n),
        ]),
      )
    })
  }
  let shut = code(() => {
    ignore(
      t
      .app()
      .dispatch(closes, by~, [
        closes.f.hall.to(at),
        closes.f.most.to(most),
        closes.f.one.to(many),
      ]),
    )
  })
  let (in_, stays) = (sets(many, 0L), sets(few, 2L))
  let looks = async fn(who : @m.Id[Caller]) {
    let row = t.row(caller, who).unwrap()
    "\{row[caller.f.faults]} faults, told \{row[caller.f.told]}"
  }
  let out = "shut: \{shut}; many: \{in_}, \{looks(many)}; few: \{stays}, \{looks(few)}"
  t.close()
  out
}

///|
async test "nobody comes in behind a door that is shut, and that what has shut it chose nobody opens it to none" {
  let on = async fn(store : () -> @app.Store) {
    for picks in ([Written, Kept, WhereTold] : Array[Picks]) {
      assert_eq(
        after_it_is_shut(picks, 5L, store()),
        "shut: done; many: hall_over, 9 faults, told 0; few: done, 2 faults, told 1",
      )
    }
    // Nobody was told, since it did not say so. The door is shut all the same, and whoever comes is refused.
    assert_eq(
      after_it_is_shut(WhereTold, 200L, store()),
      "shut: done; many: hall_over, 9 faults, told 0; few: done, 2 faults, told 0",
    )
  }
  on(() => @app.sqlite(":memory:"))
  @bench.on_postgres("behind_doors", async fn(url) {
    on(() => @app.postgres(url))
  })
}
