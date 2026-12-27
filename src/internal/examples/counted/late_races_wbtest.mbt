// Two at once, where a rule looks for a row by a number that others before it have written: what is held only then
// is enough, and nobody waits for the other for ever.

///|
/// All the pots and crumbs of a kitchen: tag less `from`, what it has heard, what it has said.
async fn stands_there(under : &@driver.DatabaseDriver, from : Int64) -> String {
  let rows = under.query(
    "SELECT 'pot ' || (\"tag\" - \{from}) || ' ' || \"said\", 0, \"tag\" FROM \"Pot\" UNION ALL SELECT 'crumb ' || (\"tag\" - \{from}), 1, \"tag\" FROM \"Crumb\" ORDER BY 2, 3",
    [],
  )
  rows.map(r => if r.get_at(0) is Some(Text(s)) { s } else { "?" }).join(", ")
}

///|
/// Whoever is asked for the same as `Yard::does`, by this engine.
async fn[I] Yard::does_by(
  self : Yard,
  engine : @engine.Engine,
  what : @m.Interaction[I, Unit, @m.System],
  cells : Array[@m.Cell[@m.Plain, @m.Plain, I]],
) -> @run.Outcome {
  @engine.dispatch(
    engine,
    Asked(
      interaction=what.name,
      by=self.door.system("the yard").plan(self.cap),
      cells=what.payload(cells, self.cap),
      seen=Map([]),
    ),
  )
}

///|
/// Pots by their tags, each with what its stove has heard; and the first stove and hob of these.
async fn Then_::laid(
  self : Then_,
  yard : Yard,
  pots : Array[(Int64, Int64)],
) -> (Array[@m.Id[Pot]], @m.Id[Stove], @m.Id[Hob]) {
  let born = yard.does(cooks, yard.door.system("the yard"), [
      cooks.f.tags.to(pots.map(p => p.0)),
      cooks.f.one.to(self is OneStove),
      cooks.f.heard.to(pots.map(p => p.1)),
    ]).born
  let of = (name : String) => {
    born.iter().filter(r => r.entity == name).map(r => r.id).collect()
  }
  (
    of("Pot").map(id => @m.Id::parse(id)),
    @m.Id::parse(of("Stove")[0]),
    @m.Id::parse(of("Hob")[0]),
  )
}

///|
/// The places in the plan of what is held by which the third rule looks for a row of this entity.
fn looks_for(engine : @engine.Engine, entity : String) -> Array[@plan.Spot] {
  let out : Array[@plan.Spot] = []
  for root in engine.env.program.roots {
    if root.root == Asked("Visits") {
      for i, line in root.keys {
        if line.why is LookedFor &&
          line.key is Of(entity=e, key=_, _) &&
          e == entity {
          out.push(Key(root.root, i))
        }
      }
    }
  }
  out
}

///|
async fn Then_::races(self : Then_, f : async (Yard) -> Unit) -> Unit {
  let name = @debug.to_string(self)
  @bench.on_postgres("late_\{name.to_lower()}", async fn(url) {
    let yard = Yard::open(
      @driver.PostgresDriver::open(url, max_connections=6),
      self.kitchen(),
      [],
      in_test=true,
    )
    // The engine itself ends whoever waits too long. This is only for where it does not; how long all of it takes is up
    // to what else this process has to do.
    @async.with_timeout(900_000, () => f(yard)) catch {
      @run.Stop::Broken(why) | @run.Stop::Again(why) => fail("\{name}: \{why}")
      @run.Stop::Refused(why, at~, ..) =>
        fail("\{name}: refused, \{why.code} at \{at}")
      error => fail("\{name}: \{error}")
    }
    yard.watched.under.close()
  })
}

///|
/// The one finds no pot under the number it has come to look for, makes a crumb instead, and is about to make the
/// trivet that goes with it. The other puts a pot under that number where there is no trivet. With the number held one of
/// them waits or begins again, and finds what the other has made. With that one place taken out of the plan neither knows
/// of the other and all three are there, which cannot come of the two one after the other: that is what the place is for.
async test "the number a rule comes to look for is held once it is looked for" {
  Then_::Instead.races(async fn(yard) {
    for held in [true, false] {
      let from = if held { 0L } else { 10_000L }
      let (pots, _, _) = Then_::Instead.laid(yard, [(from, from + 999L)])
      // It stands on a stove of its own, or that would be what they wait for.
      let (_, on, above) = Then_::Instead.laid(yard, [(from + 5000L, 0L)])
      let without = if held { [] } else { looks_for(yard.engine, "Pot") }
      assert_true(held || !without.is_empty())
      // Before it began another number stood there, and the plan had it held from the start for that one.
      let mut all = false
      let mut met = false
      let stops = @bench.Stops::new(point => {
        if point is Held {
          all = true
        }
        if all &&
          !met &&
          point is BeforeKey(name, _) &&
          name.has_prefix("Trivet") {
          met = true
          true
        } else {
          false
        }
      })
      let mut waited = false
      @async.with_task_group(async fn(group) {
        let visiting = group.spawn(() => {
          yard.does_by(
            yard.engine.probed(stops.probe(without~, unchecked=!held)),
            visits,
            [visits.f.pots.to(pots)],
          )
        })
        ignore(stops.reached())
        let mut done = false
        let filling = group.spawn(async fn() {
          ignore(
            yard.does_by(yard.engine, fills, [
              fills.f.tag.to(from + 1000L),
              fills.f.stove.to(on),
              fills.f.hob.to(above),
            ]),
          )
          done = true
        })
        if held {
          // Time enough to stand before the number.
          @async.sleep(400)
          waited = !done
        } else {
          filling.wait()
        }
        stops.let_go()
        ignore(visiting.wait())
        filling.wait()
      })
      assert_eq(waited, held)
      let there = stands_there(yard.watched.under, from)
      let both = there.contains("crumb 1000") && there.contains("pot 1000")
      assert_eq((held, both, there), (held, !held, there))
    }
  })
}

///|
/// All knock at pots of one stove, and each goes by what that has heard in the end. What it had heard in between, when
/// only some had knocked, is no number anybody goes by: another may put a pot under it meanwhile and need not wait, and
/// what comes of the two is what comes of them one after the other.
async test "a number that was only passed by is free for others" {
  Then_::OneStove.races(async fn(yard) {
    // It begins with 1000 and 1010 and ends with 1002 and 1012. Whichever knocks second passes by 1001 or 1011.
    let (pots, _, _) = Then_::OneStove.laid(yard, [
      (0L, 1000L),
      (10L, 1000L),
      (1002L, 1000L),
      (1012L, 1000L),
    ])
    let (_, on, above) = Then_::OneStove.laid(yard, [(5000L, 0L)])
    let stops = @bench.Stops::new(p => p is BeforeCommit)
    @async.with_task_group(async fn(group) {
      let visiting = group.spawn(() => {
        yard.does_by(yard.engine.probed(stops.probe()), visits, [
          visits.f.pots.to(pots[:2].to_owned()),
        ])
      })
      ignore(stops.reached())
      for tag in [1001L, 1011L] {
        ignore(
          @async.with_timeout(30_000, () => {
            yard.does_by(yard.engine, fills, [
              fills.f.tag.to(tag),
              fills.f.stove.to(on),
              fills.f.hob.to(above),
            ])
          }),
        )
      }
      stops.let_go()
      ignore(visiting.wait())
    })
    assert_eq(
      stands_there(yard.watched.under, 0L),
      "pot 0 0, pot 10 0, pot 1001 0, pot 1002 7, pot 1011 0, pot 1012 7, pot 5000 0",
    )
  })
}

///|
/// Who knocks at three pots, and who at three others that lead to the same rows from the other end. Neither holds
/// anything the other wants until both are under way.
fn Then_::both_ends(
  self : Then_,
) -> (Array[(Int64, Int64)], Array[(Int64, Int64)]) {
  match self {
    // The first leads to the second and gives it another number, so that this one is looked for by itself: the one
    // has 30 and comes to want 1020, the other has 1020 and comes to want 30.
    Moves_ =>
      (
        [(0L, 9L), (10L, 19L), (20L, 29L)],
        [(100L, 109L), (110L, -971L), (120L, 1019L)],
      )
    // Three knocks and four, or both would begin with the same numbers.
    OneStove =>
      (
        [(0L, 997L), (10L, 997L), (20L, 997L)],
        [(150L, 876L), (140L, 876L), (130L, 876L), (120L, 876L)],
      )
    _ =>
      (
        [(0L, 999L), (10L, 1009L), (20L, 1019L)],
        [(100L, 1019L), (110L, 1009L), (120L, 999L)],
      )
  }
}

///|
/// How often at most the two of one round begin again. Twice is the most there was when this was written.
const MostAgain = 6

///|
/// So long at least this process has to be busy with something else, in milliseconds, before a wait for a lock that was
/// given up counts for nothing. The database gives it up after five seconds, also where whoever has the lock would go on
/// and does not get his turn here.
const BusyElsewhere = 2500L

///|
/// Adds up how much later than it should it gets its turn.
async fn wait_for_turns(late : Ref[Int64]) -> Unit {
  for ;; {
    let from = @async.now()
    @async.sleep(20)
    late.val += @async.now() - from - 20L
  }
}

///|
/// Neither of the two has waited for a lock until the database gave it up, nor begun again time after time: that is how
/// it looks where each waits for the other.
fn got_through(
  at : String,
  points : Array[@run.Point],
  given_up : Int32,
  late : Int64,
) -> Int32 raise {
  let why = []
  for point in points {
    if point is Again(reason) {
      why.push(reason)
    }
  }
  let told = "\{at}: \{why.join("; ")}; \{given_up} waits given up; \{late} ms late"
  assert_false(why.iter().any(w => w.contains("40P01")), msg=told)
  if late < BusyElsewhere {
    assert_eq(given_up, 0, msg=told)
  }
  assert_true(why.length() <= MostAgain, msg=told)
  why.length()
}

///|
/// Twenty times for each way there is they are let go at once when both stand before the first of what they hold late,
/// or the second and so on. That way each is taken by itself; so twenty times more they just begin at once, and take
/// with one statement whatever there is to take.
async test "two who find their rows late do not wait for each other for ever" {
  for
    shape in [
      Says,
      WhereAbove,
      AsAbove,
      Makes_,
      Sure_,
      OneStove,
      Instead,
      Moves_,
    ] {
    shape.races(async fn(yard) {
      let name = @debug.to_string(shape)
      // Refused is whoever makes what is there: as it would be if they came one after the other.
      let visit = async fn(
        engine : @engine.Engine,
        pots : Array[@m.Id[Pot]],
      ) -> Bool {
        try yard.does_by(engine, visits, [visits.f.pots.to(pots)]) catch {
          @run.Stop::Refused(why, ..) if why.code == "over" => false
          error => raise error
        } noraise {
          _ => true
        }
      }
      let mut alone = ("", 0)
      let mut waited = 0
      let mut both_stood = 0
      for round in 0..<41 {
        let (one, other) = shape.both_ends()
        let there = if shape is Instead {
          []
        } else {
          [30L, 1000L, 1010L, 1020L, 1030L].map(tag => (tag, 0L))
        }
        let (some, _, _) = shape.laid(yard, one)
        let (others, _, _) = shape.laid(yard, other)
        if there is [_, ..] {
          ignore(shape.laid(yard, there))
        }
        let late_by = Ref(0L)
        let given_up = yard.watched.waited_too_long
        let points = []
        let done = if round == 0 {
          [visit(yard.engine, some), visit(yard.engine, others)]
        } else if round > 20 {
          let (a, b) = (
            @bench.Stops::new(_ => false),
            @bench.Stops::new(_ => false),
          )
          let mut out = []
          @async.with_task_group(async fn(group) {
            group.spawn_bg(no_wait=true, () => wait_for_turns(late_by))
            let first = group.spawn(() => {
              visit(yard.engine.probed(a.probe()), some)
            })
            let second = group.spawn(() => {
              visit(yard.engine.probed(b.probe()), others)
            })
            out = [first.wait(), second.wait()]
          })
          points.append(a.seen())
          points.append(b.seen())
          out
        } else {
          // Whichever of what is held late.
          let mut go = false
          let late = () => {
            let mut held = false
            let mut left = round % 4 + 1
            @bench.Stops::new(point => {
              if point is Held {
                held = true
              }
              if !go && held && point is (BeforeKey(_, _) | BeforeRow(_, _, _)) {
                left -= 1
                left == 0
              } else {
                false
              }
            })
          }
          let (a, b) = (late(), late())
          let mut out = []
          @async.with_task_group(async fn(group) {
            group.spawn_bg(no_wait=true, () => wait_for_turns(late_by))
            let first = group.spawn(() => {
              visit(yard.engine.probed(a.probe()), some)
            })
            let second = group.spawn(() => {
              visit(yard.engine.probed(b.probe()), others)
            })
            // Both come so far, however slow the machine is. One that does not is told below.
            let mut stand = 0
            for stops in [a, b] {
              if @async.with_timeout_opt(120_000, () => stops.reached())
                is Some(_) {
                stand += 1
              }
            }
            if stand == 2 {
              both_stood += 1
            }
            go = true
            a.let_go()
            b.let_go()
            out = [first.wait(), second.wait()]
          })
          points.append(a.seen())
          points.append(b.seen())
          out
        }
        let began_again = got_through(
          "\{name}, round \{round}",
          points,
          yard.watched.waited_too_long - given_up,
          late_by.val,
        )
        if round <= 20 {
          waited += began_again
        }
        let now = (
          stands_there(yard.watched.under, 0L),
          done.iter().filter(yes => yes).count(),
        )
        if round == 0 {
          alone = now
        } else {
          assert_eq((name, round, now), (name, round, alone))
        }
        for table in ["Knock", "Pot", "Crumb", "Trivet", "Stove", "Hob"] {
          ignore(yard.watched.under.execute("DELETE FROM \"\{table}\"", []))
        }
      }
      // They have crossed each time, and one of them had to begin again.
      assert_eq((name, both_stood, waited > 0), (name, 20, true))
      // A connection tells what it has counted a second later.
      @async.sleep(1_100)
      let counted = yard.watched.under.query(
        "SELECT \"deadlocks\" FROM pg_stat_database WHERE \"datname\" = current_database()",
        [],
      )
      assert_true(
        counted is [row] && row.get_at(0) is Some(Int(0)),
        msg="\{name}: there were deadlocks",
      )
    })
  }
}
