// A decision goes by what is left of something, and what follows from it changes that. Where the rule
// takes away from what is there the decision has gone by a number that counts no more: the dispatch stops,
// unless it is asked again or said why it is right.
//
// Where a rule says outright what it is from now on, whatever it was, it is done. "Whatever it was" is
// meant of a value that owes nothing to what stood there: one that is written in the rule, one that was
// given, one of another column, or one the decision itself has worked out and nothing else changes. That
// it was added to before in the same dispatch makes no difference to them.

///|
enum PurseState {
  InUse
  PutAway
}

///|
impl @m.Choice for PurseState with fn text(self) {
  match self {
    InUse => "in_use"
    PutAway => "put_away"
  }
}

///|
impl @m.State for PurseState with fn next(self) {
  match self {
    InUse => [PutAway]
    PutAway => []
  }
}

///|
struct Purse {
  left : @m.Field[Purse, Int64, @m.Mutable]
  usual : @m.Field[Purse, Int64, @m.Fixed]
  state : @m.Field[Purse, PurseState, @m.Staged]
}

///|
let purse_pen : @m.Pen[Purse] = @m.pen(@m.name("Purse"), c => {
  left: c.mutable("left", @m.int),
  usual: c.col("usual", @m.int),
  state: c.state("state", all=[InUse, PutAway], born=[InUse]),
})

///|
let purse : @m.Entity[Purse] = purse_pen.entity()

///|
struct Spent {
  purse : @m.Field[Spent, @m.Id[Purse], @m.Link]
  amount : @m.Field[Spent, Int64, @m.Fixed]
  leaves : @m.Field[Spent, Int64, @m.Fixed]
}

///|
let spent_pen : @m.Pen[Spent] = @m.pen(@m.name("Spent"), c => {
  purse: c.refers("purse_id", purse.name),
  amount: c.col("amount", @m.int),
  leaves: c.col("leaves", @m.int),
})

///|
let spent : @m.Entity[Spent] = spent_pen.entity()

///|
let empty_ : @m.Refusal = @m.refusal("empty", status=409)

///|
struct Spend {
  purse : @m.Field[Spend, @m.Id[Purse], @m.Told]
  amount : @m.Field[Spend, Int64, @m.Told]
  purses : @m.Protects[Spend, Purse]
  rows : @m.Appends[Spend, Spent]
  empty : @m.Refuses[Spend]
}

///|
/// It asks only whether anything is left, and not whether it is enough.
let spend : @m.Interaction[Spend, Unit, @m.System] = @m.interaction(
  "Spend",
  who=@m.system,
  outcome=@m.done(),
  i => {
    purse: i.arg_id("purse_id", purse.name, @m.anyones()),
    amount: i.arg("amount", @m.int),
    purses: i.protects(purse, p => [p.left.col()]),
    rows: i.appends_one(spent),
    empty: i.refuses(empty_),
  },
  decide=(ctx, args, i) => {
    guard ctx.one(i.purses, args[i.purse]) is Some(row) &&
      row[purse.f.left] > 0L else {
      raise ctx.refuse(i.empty)
    }
    [
      spent_pen.row(i.rows, [
        spent.f.purse.to(args[i.purse]),
        spent.f.amount.to(args[i.amount]),
        spent.f.leaves.to(row[purse.f.left] - args[i.amount]),
      ]),
    ]
  },
)

///|
/// The purse of what was spent, and what becomes of it.
fn to_purse(
  does : (@m.Host[Purse, Spent], @m.Event[Purse, Spent]) -> @m.Effect[
    Purse,
    Spent,
  ],
) -> @m.Step[Spent] {
  @m.at(purse, e => @m.by_id(e[spent.f.purse]), (p, e) => {
    @m.always(purse_pen.apply(does(p, e)))
  })
}

///|
fn purses(wires : (@m.Wiring) -> Unit) -> Array[@m.Module] {
  [
    @m.module_(
      "purses",
      [purse.part(), spent.part(), spend.part(), put_away.part()],
      wires=w => {
        w.when_asked(put_away, put_away_rules)
        wires(w)
      },
    ),
  ]
}

///|
struct Away {
  purse : @m.Field[Away, @m.Id[Purse], @m.Told]
  amount : @m.Field[Away, Int64, @m.Told]
}

///|
/// One last time something is taken away, and then the purse is put away.
let put_away : @m.Interaction[Away, Unit, @m.System] = @m.interaction(
  "PutAwayPurse",
  who=@m.system,
  outcome=@m.done(),
  i => {
    purse: i.arg_id("purse_id", purse.name, @m.anyones()),
    amount: i.arg("amount", @m.int),
  },
)

///|
fn put_away_rules(i : Away, _ : @m.Me[Away, @m.System]) -> Array[@m.Step[Away]] {
  [
    @m.at(purse, e => @m.by_id(e[i.purse], missing=@m.refuse(empty_)), (p, e) => {
      @m.always(
        purse_pen.apply(p.set(purse.f.left, p[purse.f.left] - e[i.amount]), more=[
          p.moves(purse.f.state, from=[InUse], to=PutAway, or_refuse=empty_),
        ]),
      )
    }),
  ]
}

///|
/// It is taken away.
let taken_away : Array[@m.Module] = purses(w => {
  w.on(spent.born(), [
    to_purse((p, e) => p.set(purse.f.left, p[purse.f.left] - e[spent.f.amount])),
  ])
})

///|
/// It is said outright, whatever it was: by a value that owes nothing to what stood there.
fn said_outright(
  value : (@m.Host[Purse, Spent], @m.Event[Purse, Spent]) -> @m.Expr[
    Purse,
    Spent,
    Int64,
  ],
) -> Array[@m.Module] {
  purses(w => {
    w.on(spent.born(), [to_purse((p, e) => p.set(purse.f.left, value(p, e)))])
  })
}

///|
/// Who puts it away leaves nothing in it.
let left_empty : Array[@m.Module] = purses(w => {
  w.on(purse.f.state.enters(PutAway), [
    @m.at(purse, _ => @m.own_row(), (p, _) => {
      @m.always(purse_pen.apply(p.set(purse.f.left, @m.lit(0L))))
    }),
  ])
})

///|
/// The decision has worked it out from what it has read and holds, and nothing else changes it.
let as_decided : Array[@m.Module] = said_outright((_, e) => e[spent.f.leaves])

///|
/// With 10 left in it, where 20 is usual.
async fn a_purse(t : @trial.Trial) -> @m.Id[Purse] {
  t.seed(purse, [
    @trial.holds(purse.f.left, 10L),
    @trial.holds(purse.f.usual, 20L),
    @trial.holds(purse.f.state, InUse),
  ])
}

///|
async fn spends(t : @trial.Trial, one : @m.Id[Purse], amount : Int64) -> String {
  said_by(() => {
    ignore(
      t
      .app()
      .dispatch(spend, by=t.door().system("the till"), [
        spend.f.purse.to(one),
        spend.f.amount.to(amount),
      ]),
    )
  })
}

///|
async fn left_in(t : @trial.Trial, one : @m.Id[Purse]) -> Int64 {
  t.row(purse, one).unwrap()[purse.f.left]
}

///|
async fn on_purses(
  name : String,
  modules : Array[@m.Module],
  run : async (@trial.Trial) -> Unit,
) -> Unit {
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open(modules, store~, starts_at=start)
    run(t)
    t.close()
  }
  on(@app.sqlite(":memory:"))
  @bench.on_postgres(name, async fn(url) { on(@app.postgres(url)) })
}

///|
async test "a decision has gone by a number, and what follows takes away from it: it is told" {
  on_purses("anew_taken", taken_away, async fn(t) {
    let one = a_purse(t)
    let said = spends(t, one, 3L)
    assert_true(said.contains("it went by Purse"), msg=said)
    assert_eq(left_in(t, one), 10L)
  })
}

///|
async test "a decision has gone by a number, and a rule says what it is from now on, whatever it was" {
  let cases : Array[(String, Array[@m.Module], Int64)] = [
    ("written in the rule", said_outright((_, _) => @m.lit(1L)), 1L),
    ("given", said_outright((_, e) => e[spent.f.amount]), 3L),
    ("of another column", said_outright((p, _) => p[purse.f.usual]), 20L),
    ("worked out by the decision", as_decided, 7L),
  ]
  for i, one in cases {
    let (what, modules, left) = one
    on_purses("anew_said_\{i}", modules, async fn(t) {
      let one = a_purse(t)
      assert_eq((what, spends(t, one, 3L)), (what, "done"))
      assert_eq((what, left_in(t, one)), (what, left))
    })
  }
}

///|
async test "it is taken away from, and then set to nothing in the same dispatch" {
  on_purses("anew_nothing", left_empty, async fn(t) {
    let one = a_purse(t)
    ignore(
      t
      .app()
      .dispatch(put_away, by=t.door().system("the till"), [
        put_away.f.purse.to(one),
        put_away.f.amount.to(3L),
      ]),
    )
    assert_eq(left_in(t, one), 0L)
  })
}

///|
async test "postgres: of many whose decision says what is left none is lost, and none goes by an old number" {
  @bench.on_postgres("anew_at_once", async fn(url) {
    let t = @trial.Trial::open(
      as_decided,
      store=@app.postgres(url),
      starts_at=start,
    )
    for _ in 0..<10 {
      let one = a_purse(t)
      let said = []
      @async.with_task_group(fn(group) {
        for _ in 0..<12 {
          group.spawn_bg(async fn() { said.push(spends(t, one, 1L)) })
        }
      })
      said.sort()
      assert_eq(said, [..Array::make(10, "done"), "empty", "empty"])
      assert_eq(left_in(t, one), 0L)
      assert_eq(t.rows(spent).filter(s => s[spent.f.purse] == one).length(), 10)
    }
    t.close()
  })
}
