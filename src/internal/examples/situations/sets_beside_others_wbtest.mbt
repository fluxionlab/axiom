// The rows of a set are taken by what another rule of the same layer changes, and somebody else is about them at
// the same time.

///|
/// Prunes, and somebody else writes a row the pruning goes by: he comes when that has read all and written nothing
/// yet. It ends as if one had come after the other, whichever that is, and nothing had to be held late. With the
/// grapes and their vine left out of what is held he need not wait, on PostgreSQL, and what he has done to a grape
/// that is taken is lost: so it is these that do it. The vine alone would make him wait, for what is on it is more
/// once a grape is heavier. Where the cap is changed first the grapes are taken by the new one, and where nothing is
/// said by the one that was there.
async test "rows of a set are taken, all or the first few, while another writes one of them" {
  let cap = @kernel.Cap::mint()
  let races = async fn(
    t : @trial.Trial,
    one : OldRead,
    other : Between,
    held : Bool,
  ) -> Unit {
    let what = "\{one.name}, \{@debug.to_string(other)}"
    let engine = t.under()
    // One after the other, either way round.
    let ways = []
    let without = []
    for first in [true, false] {
      let there = planted(t)
      let meets = () => {
        ignore(@engine.dispatch(engine, other.cause(there, cap)))
      }
      if !first {
        meets()
      }
      let stops = @bench.Stops::new(_ => false)
      pruned(t, cap, there, stops.probe())
      if first {
        meets()
        for point in stops.seen() {
          if point is AfterRow({ entity: "Grape" | "Vine", .. }, _, spots) {
            without.append(spots)
          }
        }
      }
      ways.push(stands(t))
    }
    assert_true(ways[0] != ways[1], msg="\{what}: it does not matter")
    let there = planted(t)
    let stops = @bench.Stops::new(point => point is BeforeLanding)
    let mut waited = false
    @async.with_task_group(async fn(group) {
      let pruning = group.spawn(() => {
        pruned(
          t,
          cap,
          there,
          stops.probe(without=if held { [] } else { without }, unchecked=!held),
        )
      })
      ignore(stops.reached())
      let mut done = false
      let meeting = group.spawn(async fn() {
        ignore(@engine.dispatch(engine, other.cause(there, cap)))
        done = true
      })
      if held {
        // Time enough to stand before the row.
        @async.sleep(200)
        waited = !done
      } else {
        meeting.wait()
      }
      stops.let_go()
      pruning.wait()
      meeting.wait()
    })
    let got = "\{stands(t)}\{held_late(t)}"
    assert_eq((what, held, waited), (what, held, held))
    assert_eq(
      (what, held, ways.contains(got)),
      (what, held, held),
      msg="\{what}, held \{held}: \{got}",
    )
  }
  let on = async fn(store : @app.Store, postgres : Bool) {
    for told in [WritesFirst, NotSaid(reads_first=false)] {
      for i, one in old_reads()[:3] {
        let t = opened_unsaid(
          [vines(as_told(told, one.writes, one.reads, one.old))],
          store,
          both_ways=false,
        ) catch {
          @app.Rejected(found) =>
            fail("not opened: \{found.map(f => "\{f}").join("; ")}")
        }
        // Another grape than that would make no difference: in the first two the one that is taken, in the third the one
        // that would be taken if it were heavier.
        let which = if (told is WritesFirst) == (i < 2) { 1 } else { 0 }
        for other in [Heaps(which), Caps(0)] {
          races(t, one, other, true)
          // A grape that is only looked at he may change behind its back: that is as if he had come later.
          if postgres && other is Heaps(1) {
            races(t, one, other, false)
          }
        }
        t.close()
      }
    }
  }
  on(@app.sqlite(":memory:"), false)
  @bench.on_postgres("situations", async fn(url) {
    on(@app.postgres(url), true)
  })
}
