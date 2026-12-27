// A bell may ring as long as it says so itself, or the tower above it does. Whoever changes the one goes by the other,
// and each of them may be the last to say so.

///|
/// Does the first until it would write, then the second as far as that comes, and then lets both go on. With `without`
/// nothing is held at these places, and each works out everything before the other writes. Whether the second has waited.
async fn at_once(
  t : @trial.Trial,
  first : async (@engine.Engine) -> Unit,
  second : async (@engine.Engine) -> Unit,
  without~ : Array[@plan.Spot] = [],
) -> Bool {
  let unchecked = without is [_, ..]
  let one = @bench.Stops::new(p => p is BeforeLanding)
  let other = @bench.Stops::new(p => p is BeforeLanding)
  let mut waited = false
  @async.with_timeout(60_000, () => {
    @async.with_task_group(async fn(group) {
      let a = group.spawn(() => {
        first(t.under().probed(one.probe(without~, unchecked~)))
      })
      ignore(one.reached())
      let b = group.spawn(() => {
        second(t.under().probed(other.probe(without~, unchecked~)))
      })
      for ;; {
        if other.seen().iter().any(p => p is BeforeLanding) {
          break
        }
        let waiting = t.under().env.driver.query(
          "SELECT 1 FROM pg_locks l JOIN pg_stat_activity a ON a.pid = l.pid WHERE NOT l.granted AND a.datname = current_database()",
          [],
        )
        if waiting is [_, ..] {
          waited = true
          break
        }
        @async.sleep(10)
      }
      one.let_go()
      a.wait()
      if waited {
        ignore(other.reached())
      }
      other.let_go()
      b.wait()
    })
  })
  waited
}

///|
fn shuts(name : String, id : String) -> @run.Cause {
  Asked(
    interaction=name,
    by={
      kind: System,
      name: "system",
      id: "the clerk",
      claims: [],
      layers: [],
      until: None,
    },
    cells={ "row_id": Text(id), "open": Bool(false) },
    seen={},
  )
}

///|
async test "of two who say at once that a bell may not ring, in its own row and above it, the later one sees the other" {
  let may = (b : @m.Host[Bell, @m.Plain]) => {
    b[bell.f.tower.then(tower.f.open)] | b[bell.f.open]
  }
  @bench.on_postgres("bells_at_once", async fn(url) {
    let t = @trial.Trial::open(
      bells(may),
      store=@app.postgres(url),
      starts_at=start,
    )
    // Either lock is enough here: the one on the bell by whoever shuts the tower, and the one on the tower by whoever
    // shuts the bell.
    let program = t.under().env.program
    let (waits, above) = (program.rows_for(Waits), program.rows_for(DueUp))
    assert_true(waits is [_, ..] && above is [_, ..])
    let spots = [..waits, ..above]
    let by = t.door().system("the clerk")
    // How often it has rung by the end, and whether the second has waited.
    let rings = async fn(tower_first : Bool, without : Array[@plan.Spot]) {
      let w = t.seed(tower, [
        @trial.holds(
          tower.f.parish,
          t.seed(parish, [@trial.holds(parish.f.open, true)]),
        ),
        @trial.holds(tower.f.open, true),
      ])
      let b = t.seed(bell, [
        @trial.holds(bell.f.tower, w),
        @trial.holds(
          bell.f.ringer,
          t.seed(ringer, [@trial.holds(ringer.f.awake, true)]),
        ),
        @trial.holds(bell.f.open, true),
        @trial.holds(bell.f.hour, start),
        @trial.holds(bell.f.rung, 0L),
      ])
      t.pass(@m.minutes(1))
      let tower_shuts = async fn(engine : @engine.Engine) {
        ignore(@engine.dispatch(engine, shuts("TowerOpens", w.text())))
      }
      let bell_shuts = async fn(engine : @engine.Engine) {
        ignore(@engine.dispatch(engine, shuts("BellOpens", b.text())))
      }
      let waited = if tower_first {
        at_once(t, tower_shuts, bell_shuts, without~)
      } else {
        at_once(t, bell_shuts, tower_shuts, without~)
      }
      let given = [bell_opens.f.row.to(b), bell_opens.f.open.to(true)]
      ignore(t.app().dispatch(bell_opens, by~, given))
      t.pass(@m.minutes(1))
      (t.row(bell, b).unwrap()[bell.f.rung], waited)
    }
    for tower_first in [false, true] {
      assert_eq(
        (tower_first, rings(tower_first, [])),
        (tower_first, (2L, true)),
      )
      // Each has gone by what the other was about to change.
      assert_eq((tower_first, rings(tower_first, spots).0), (tower_first, 1L))
    }
    t.close()
  })
}
