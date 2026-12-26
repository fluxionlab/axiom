// A decision goes by what is left of something, and what follows from it changes that. Where the rule
// takes away from what is there the decision has gone by a number that counts no more: the dispatch stops,
// unless it is asked again or said why it is right. Where the rule says outright what it is from now on,
// whatever it was, it is done.

///|
struct Purse {
  left : @m.Field[Purse, Int64, @m.Mutable]
}

///|
let purse : @m.Entity[Purse] = @m.entity(@m.name("Purse"), c => {
  left: c.mutable("left", @m.int),
})

///|
struct Spent {
  purse : @m.Field[Spent, @m.Id[Purse], @m.Link]
  amount : @m.Field[Spent, Int64, @m.Fixed]
  leaves : @m.Field[Spent, Int64, @m.Fixed]
}

///|
let spent : @m.Entity[Spent] = @m.entity(@m.name("Spent"), c => {
  purse: c.refers("purse_id", purse.name),
  amount: c.col("amount", @m.int),
  leaves: c.col("leaves", @m.int),
})

///|
let empty_ : @m.Refusal = @m.refusal("empty", status=409)

///|
struct Spend {
  purse : @m.Field[Spend, @m.Id[Purse], @m.Told]
  amounts : @m.Field[Spend, Array[Int64], @m.Told]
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
    amounts: i.arg("amounts", @m.list(@m.int)),
    purses: i.protects(purse, p => [p.left.col()]),
    rows: i.appends(spent),
    empty: i.refuses(empty_),
  },
  decide=(ctx, args, i) => {
    guard ctx.one(i.purses, args[i.purse]) is Some(row) &&
      row[purse.f.left] > 0L else {
      raise ctx.refuse(i.empty)
    }
    let mut left = row[purse.f.left]
    args[i.amounts].map(amount => {
      left -= amount
      i.rows.row([
        spent.f.purse.to(args[i.purse]),
        spent.f.amount.to(amount),
        spent.f.leaves.to(left),
      ])
    })
  },
  does=(_, _) => [],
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
    @m.always(@m.apply(does(p, e)))
  })
}

///|
fn purses(wires : (@m.Wiring) -> Unit) -> Array[@m.Module] {
  [@m.module_("purses", [purse.part(), spent.part(), spend.part()], wires~)]
}

///|
/// It is taken away.
let taken_away : Array[@m.Module] = purses(w => {
  w.on(spent.born(), [
    to_purse((p, e) => p.set(purse.f.left, p[purse.f.left] - e[spent.f.amount])),
  ])
})

///|
/// The decision has said what is left.
let said_outright : Array[@m.Module] = purses(w => {
  w.on(spent.born(), [
    to_purse((p, e) => p.set(purse.f.left, e[spent.f.leaves])),
  ])
})

///|
async fn spends(
  t : @trial.Trial,
  one : @m.Id[Purse],
  amounts : Array[Int64],
) -> String {
  said_by(() => {
    ignore(
      t
      .app()
      .dispatch(spend, by=t.door().system("the till"), [
        spend.f.purse.to(one),
        spend.f.amounts.to(amounts),
      ]),
    )
  })
}

///|
async fn left_in(t : @trial.Trial, one : @m.Id[Purse]) -> Int64 {
  t.row(purse, one).unwrap()[purse.f.left]
}

///|
async test "a decision that has gone by a number is told where a rule takes away from it, and not where one says what it is" {
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open(taken_away, store~, starts_at=start)
    let one = t.seed(purse, [@trial.holds(purse.f.left, 10L)])
    let said = spends(t, one, [3L])
    assert_true(said.contains("it went by Purse"), msg=said)
    assert_eq(left_in(t, one), 10L)
    t.close()
  }
  let on_outright = async fn(store : @app.Store) {
    let t = @trial.Trial::open(said_outright, store~, starts_at=start)
    let one = t.seed(purse, [@trial.holds(purse.f.left, 10L)])
    assert_eq(spends(t, one, [3L]), "done")
    assert_eq(left_in(t, one), 7L)
    // Two that say what it is, and nothing says which of them is the last.
    let said = spends(t, one, [3L, 1L])
    assert_true(said.contains("NEEDS-ORDER"), msg=said)
    assert_eq(left_in(t, one), 7L)
    t.close()
  }
  on(@app.sqlite(":memory:"))
  on_outright(@app.sqlite(":memory:"))
  @bench.on_postgres("anew_taken", async fn(url) { on(@app.postgres(url)) })
  @bench.on_postgres("anew_said", async fn(url) {
    on_outright(@app.postgres(url))
  })
}

///|
async test "postgres: of many that say what is left none is lost, and none goes by an old number" {
  @bench.on_postgres("anew_at_once", async fn(url) {
    let t = @trial.Trial::open(
      said_outright,
      store=@app.postgres(url),
      starts_at=start,
    )
    for _ in 0..<10 {
      let one = t.seed(purse, [@trial.holds(purse.f.left, 10L)])
      let said = []
      @async.with_task_group(fn(group) {
        for _ in 0..<12 {
          group.spawn_bg(async fn() { said.push(spends(t, one, [1L])) })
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
