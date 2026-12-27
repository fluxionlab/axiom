// A rule of an interaction goes by the row of whoever has asked for it, and by a column of that row which may
// change. It is read like anything else a rule goes by.

///|
struct Whistle {
  bus : @m.Field[Whistle, @m.Id[Bus], @m.Told]
}

///|
/// Somebody else is changing his rank, over a connection of his own, and has not committed yet: the rule
/// waits for him, and goes by the new one.
async test "postgres: what a rule asks of the caller's own row is held" {
  let passenger = @m.callers(
    "passenger",
    of=rider,
    never_stops="for this example",
  )
  let whistle : @m.Interaction[Whistle, Unit, Rider] = @m.interaction(
    "Whistle",
    who=passenger,
    outcome=@m.done(),
    i => { bus: i.arg_id("bus_id", bus.name, @m.anyones()), },
  )
  let whistles = @m.module_(
    "whistles",
    [rider.part(), bus.part(), whistle.part()],
    wires=w => {
      w.when_asked(whistle, (i, me) => {
        [
          @m.at(bus, e => @m.by_id(e[i.bus]), (b, _) => {
            @m.always(bus_pen.apply(b.set(bus.f.last, me[rider.f.rank])))
          }),
        ]
      })
    },
  )
  @bench.on_postgres("own_row", async fn(url) {
    let t = @trial.Trial::open(
      [whistles],
      store=@app.postgres(url),
      starts_at=start,
    )
    let it = t.seed(bus, [@trial.holds(bus.f.last, 0L)])
    let one = t.seed(rider, [
      @trial.holds(rider.f.k, 1L),
      @trial.holds(rider.f.rank, 1L),
    ])
    let by = t.door().signed_in(passenger, one, until=start.plus(@m.days(1)))
    let env = t.under().env
    let mut got = ""
    let mut before = ""
    @async.with_task_group(async fn(group) {
      @driver.with_transaction(env.cap, env.driver, async fn(tx) {
        ignore(
          tx.execute("UPDATE \{@names.table("Rider")} SET \"rank\" = 9", []),
        )
        group.spawn_bg(async fn() {
          got = outcome(
            t,
            () => ignore(t.app().dispatch(whistle, by~, [whistle.f.bus.to(it)])),
            () => found(t, "SELECT \"last\" FROM \{@names.table("Bus")}"),
          )
        })
        // Long enough for it to be through, if it does not wait.
        for _ in 0..<30 {
          @async.sleep(10)
        }
        before = got
      })
    })
    t.close()
    assert_eq((before, got), ("", "9"))
  })
}
