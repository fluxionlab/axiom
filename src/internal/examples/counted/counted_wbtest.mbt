// How many statements a dispatch sends does not go by how many rows it is about: it goes by the layers and
// the rules. What is compared is the same thing done for one row, for ten and for a hundred, kind by
// kind; how many there are is not said here, so that it may become less without a test being changed.

///|
let amounts : Array[Int32] = [1, 10, 100]

///|
test "nothing is wrong with what is declared" {
  let cap = @kernel.Cap::mint()
  for module_ in [counted, many_ways] {
    @debug.assert_eq(
      @check.findings([module_.plan(cap)]).map(f => {
        "\{f.check} \{f.at}: \{f.what}"
      }),
      [],
    )
  }
}

///|
/// Tells where one amount takes another number of statements of some kind than the first does.
fn told_apart(all : Array[(Int32, Array[Sent])]) -> String? {
  let show = (sent : Array[Sent]) => {
    let counts = by_kind(sent)
    all_kinds.mapi((i, kind) => "\{kind.name()} \{counts[i]}").join(", ")
  }
  guard all is [first, .. rest] else { return None }
  let (one, sent) = first
  for other in rest {
    if show(other.1) != show(sent) {
      return Some(
        "\{one}: \{show(sent)}; \{other.0}: \{show(other.1)}. More than once: \{more_often(sent, other.1)}",
      )
    }
  }
  None
}

///|
/// The statements that were sent more often the second time.
fn more_often(few : Array[Sent], many : Array[Sent]) -> String {
  let count = (all : Array[Sent]) => {
    let out : Map[String, Int32] = Map([])
    for one in all {
      // However many values stand in a list, it is the same statement.
      let sql = one.sql.split("(").next().unwrap_or("").to_owned() +
        (if one.sql.split(" FROM ").to_array() is [_, from, ..] {
          " FROM \{from.split(" ").next().unwrap_or("")}"
        } else {
          ""
        })
      out[sql] = out.get(sql).unwrap_or(0) + 1
    }
    out
  }
  let had = count(few)
  let out = []
  for sql, n in count(many) {
    if n > had.get(sql).unwrap_or(0) {
      out.push("\{n - had.get(sql).unwrap_or(0)} x \{sql}")
    }
  }
  out.join(" | ")
}

///|
/// Does it in a yard of its own on each of the databases.
async fn on_both(
  open : async (&@driver.DatabaseDriver) -> Yard,
  f : async (Yard) -> Unit,
) -> Unit {
  let on = async fn(name : String, under : &@driver.DatabaseDriver) {
    f(open(under)) catch {
      @run.Stop::Broken(why) | @run.Stop::Again(why) =>
        fail("on \{name}: \{why}")
      error => fail("on \{name}: \{error}")
    }
    under.close()
  }
  on("SQLite", @driver.SqliteDriver::open_memory())
  @bench.on_postgres("counted", async fn(url) {
    on("PostgreSQL", @driver.PostgresDriver::open(url, max_connections=4))
  })
}

///|
/// Done for one, for ten and for a hundred, it comes to what it should and takes the same statements.
/// `each`: what one of them came to, by the amount, stands in what is said of it.
async fn takes_the_same(
  yard : Yard,
  does : async (Int32) -> (Array[Sent], String),
  each : (Int32) -> Array[String],
) -> Unit {
  let all = []
  for many in amounts {
    let (sent, says) = does(many)
    for one in each(many) {
      assert_true(says.contains(one), msg="\{many}: not \{one}, but \{says}")
    }
    assert_false(yard.watched.watching)
    all.push((many, sent))
  }
  if told_apart(all) is Some(why) {
    fail(why)
  }
}

///|
async fn act_takes_the_same(act : Act, each : (Int32) -> Array[String]) -> Unit {
  on_both(Yard::of_acts, async fn(yard) {
    takes_the_same(yard, many => yard.act(act, many), each)
  })
}

///|
async test "somebody books" {
  act_takes_the_same(Books, n => ["taken \{n + 1} open"])
}

///|
async test "a slot is closed, and all that was booked in it ends" {
  act_takes_the_same(Closes, n => ["open 0, done 0, ended \{n}"])
}

///|
async test "a message comes to a thread, which shows the latest" {
  act_takes_the_same(Posts, n => ["the last word; \{n + 1}"])
}

///|
async test "tickets are opened, and numbered in their desk" {
  act_takes_the_same(Numbers, n => ["\{n + 3} numbers from 1 to \{n + 3}"])
}

///|
async test "a contest is over, and what hangs on it falls away level by level" {
  act_takes_the_same(Cascades, n => {
    [
      "Entry: open 0, done 1, ended \{n}",
      "Task: open 0, done 1, ended \{n}",
      "Fee: open 0, done 1, ended \{n}",
    ]
  })
}

///|
async test "somebody leaves, his bookings end, and what is his is erased" {
  act_takes_the_same(Leaves, n => ["ended \{n}; taken 0; personal 0"])
}

///|
async test "somebody is shut out, and what he has listed and the bids on it end" {
  act_takes_the_same(ShutsOut, n => {
    [
      "Listing: open 0, done 0, ended \{n}; bids 0; Bid: open 0, done 0, ended \{n}",
    ]
  })
}

///|
async test "a page of a list" {
  act_takes_the_same(Lists, n => ["; \{n} rows, from 120 ", "more true"])
}

///|
async test "prints are asked for" {
  act_takes_the_same(AsksPrints, n => ["asked \{n},"])
}

///|
async test "the same is asked for once more" {
  act_takes_the_same(Repeats, n => {
    ["\{n} tickets", "replayed true, the same true"]
  })
}

///|
/// The dispatches among it that were committed, each by itself.
fn dispatches(sent : Array[Sent]) -> Array[Array[Sent]] {
  let by_tx : Map[Int32, Array[Sent]] = Map([])
  for one in sent {
    by_tx.get_or_init(one.tx, () => []).push(one)
  }
  by_tx
  .values()
  .filter(all => {
    all.iter().any(s => kind_of(s.sql) is Record) &&
    !all.iter().any(s => s.sql == "ROLLBACK")
  })
  .collect()
}

///|
/// Of so many that are done each in a dispatch of its own, every one takes the same.
async fn each_takes_the_same(
  yard : Yard,
  does : async (Int32) -> (Array[Sent], String),
  each : (Int32) -> Array[String],
) -> Unit {
  let all = []
  let all_sent = []
  for many in amounts {
    let (sent, says) = does(many)
    for one in each(many) {
      assert_true(says.contains(one), msg="\{many}: not \{one}, but \{says}")
    }
    let done = dispatches(sent)
    assert_eq(done.length(), many)
    // Whatever is done beside the dispatches is no more for each of many that come at once than for one alone.
    all_sent.push(sent.length())
    let alone = all_sent[0]
    assert_true(
      sent.length() <= many * alone,
      msg="\{many} took \{sent.length()}, one alone \{alone}",
    )
    all.append(done.map(one => (many, one)))
  }
  assert_false(yard.watched.watching)
  if told_apart(all) is Some(why) {
    fail(why)
  }
}

///|
async test "each answer that comes from outside" {
  on_both(Yard::of_acts, async fn(yard) {
    each_takes_the_same(yard, many => yard.act(Prints, many), _ => ["asked 0,"])
  })
}

///|
async test "each timer that goes off" {
  on_both(Yard::of_ways, async fn(yard) {
    each_takes_the_same(yard, many => yard.lapses(many), n => {
      ["\{n} have lapsed"]
    })
  })
}

///|
async test "however many timers there are, none that goes off takes more, nor a round with nothing to do" {
  let all : Map[String, Array[(Int32, Array[Sent])]] = Map([])
  for timers in [1, 10] {
    on_both(under => Yard::with_timers(under, timers), async fn(yard) {
      let halt = @run.Halt::new()
      let worker = yard.worker
      let rounds : Array[(String, async () -> @run.Round raise @run.Stop)] = [
        ("received", () => worker.received_round(halt)),
        ("due", () => worker.due_round(halt)),
        ("deliver", () => worker.deliver_round(halt)),
      ]
      for round in rounds {
        let (name, does) = round
        let sent = yard.watched.during(() => assert_eq(does().did, 0))
        assert_true(
          sent is [{ tx: 0, .. }],
          msg="\{name}: \{sent.map(s => s.sql).join(" | ")}",
        )
      }
      let (sent, says) = yard.lapses(3)
      assert_true(says.contains("3 have lapsed"), msg=says)
      let on = "\{yard.watched.under.dialect() is Postgres}"
      all.get_or_init(on, () => []).push((timers, sent))
    })
  }
  assert_eq(all.length(), 2)
  for _, sent in all {
    if told_apart(sent) is Some(why) {
      fail(why)
    }
  }
}

///|
/// What the room says of itself where so many have gone this way.
fn Way::comes_to(self : Way, n : Int32) -> Array[String] {
  let here = "items gone there \{n};"
  match self {
    Idle => []
    Follows => [here, "cards ended \{n};"]
    Keys => [here, "lockers ended \{n};"]
    Makes => [here, "tallies \{n};"]
    Alike => [here, "; slips \{n};", "the last slip 1;"]
    Apart => [here, "stubs \{n};"]
    Tells => [here, "cards told \{n};"]
    Sits => [here, "seats \{n};"]
    Sends => [here, "errands \{n};", "requests \{n};"]
    Erases => [here, "guests erased \{n};"]
    Drops => [here, "pictures 0;"]
    Removes => [here, "stacks 0;", "leaves 0;"]
    Unsays => [here, "cards back to the first \{n};"]
    Labels => [here, "labels \{n};"]
    Stamps => [here, "proofs \{n};"]
    Weighs => [here, "tokens \{n};"]
  }
}

///|
async fn way_takes_the_same(
  way : Way,
  by : @m.Interaction[Turns, Unit, @m.System],
) -> Unit {
  on_both(Yard::of_ways, async fn(yard) {
    takes_the_same(yard, many => yard.goes_way(by, way, many), n => {
      way.comes_to(n)
    })
  })
}

///|
async test "the row each points at, foretold" {
  way_takes_the_same(Follows, turns_at_once)
}

///|
async test "the row each points at, not foretold" {
  way_takes_the_same(Follows, turns_by_count)
}

///|
async test "the row with the key each has, foretold" {
  way_takes_the_same(Keys, turns_at_once)
}

///|
async test "the row with the key each has, not foretold" {
  way_takes_the_same(Keys, turns_by_count)
}

///|
async test "a row for each, made where there is none, foretold" {
  way_takes_the_same(Makes, turns_at_once)
}

///|
async test "a row for each, made where there is none, not foretold" {
  way_takes_the_same(Makes, turns_by_count)
}

///|
async test "a number for each, all in one group, foretold" {
  way_takes_the_same(Alike, turns_at_once)
}

///|
async test "a number for each, all in one group, not foretold" {
  way_takes_the_same(Alike, turns_by_count)
}

///|
async test "a number for each, every one in a group of its own, foretold" {
  way_takes_the_same(Apart, turns_at_once)
}

///|
async test "a number for each, every one in a group of its own, not foretold" {
  way_takes_the_same(Apart, turns_by_count)
}

///|
async test "the latest of each, foretold" {
  way_takes_the_same(Tells, turns_at_once)
}

///|
async test "the latest of each, not foretold" {
  way_takes_the_same(Tells, turns_by_count)
}

///|
async test "a place at each, which counts them and has a gate, foretold" {
  way_takes_the_same(Sits, turns_at_once)
}

///|
async test "a place at each, which counts them and has a gate, not foretold" {
  way_takes_the_same(Sits, turns_by_count)
}

///|
async test "a request for each, foretold" {
  way_takes_the_same(Sends, turns_at_once)
}

///|
async test "a request for each, not foretold" {
  way_takes_the_same(Sends, turns_by_count)
}

///|
#skip("two who are erased in one dispatch break it")
async test "a person for each, who is erased, foretold" {
  way_takes_the_same(Erases, turns_at_once)
}

///|
#skip("two who are erased in one dispatch break it")
async test "a person for each, who is erased, not foretold" {
  way_takes_the_same(Erases, turns_by_count)
}

///|
async test "a large object let go by each, foretold" {
  way_takes_the_same(Drops, turns_at_once)
}

///|
async test "a large object let go by each, not foretold" {
  way_takes_the_same(Drops, turns_by_count)
}

///|
async test "the rows under each are removed, and those under them, foretold" {
  way_takes_the_same(Removes, turns_at_once)
}

///|
async test "the rows under each are removed, and those under them, not foretold" {
  way_takes_the_same(Removes, turns_by_count)
}

///|
async test "the last of what each has said is taken back, foretold" {
  way_takes_the_same(Unsays, turns_at_once)
}

///|
async test "the last of what each has said is taken back, not foretold" {
  way_takes_the_same(Unsays, turns_by_count)
}

///|
async test "a key that is made of the number each was given, foretold" {
  way_takes_the_same(Labels, turns_at_once)
}

///|
async test "a key that is made of the number each was given, not foretold" {
  way_takes_the_same(Labels, turns_by_count)
}

///|
async test "what only a gate, a check and the order go by, foretold" {
  way_takes_the_same(Weighs, turns_at_once)
}

///|
async test "what only a gate, a check and the order go by, not foretold" {
  way_takes_the_same(Weighs, turns_by_count)
}

///|
/// What is locked after somebody has asked what time it is has to be locked from the start. That is found out
/// once for all layers, and not once for each.
async test "it begins again once, however many are locked too late and in however many layers" {
  on_both(Yard::of_ways, async fn(yard) {
    let on_postgres = yard.watched.under.dialect() is Postgres
    for by in [turns_at_once, turns_by_count] {
      takes_the_same(
        yard,
        async fn(many) {
          let (sent, says) = yard.goes_way(by, Stamps, many)
          assert_eq(
            sent.iter().filter(s => s.sql == "BEGIN").count(),
            if on_postgres {
              2
            } else {
              1
            },
          )
          (sent, says)
        },
        n => Way::comes_to(Stamps, n),
      )
    }
  })
}

///|
async test "seats at so many places that are named" {
  on_both(Yard::of_ways, async fn(yard) {
    takes_the_same(yard, many => yard.seated(many, again=false), n => {
      ["seats \{n};"]
    })
  })
}

///|
async test "the same seats once more" {
  on_both(Yard::of_ways, async fn(yard) {
    takes_the_same(yard, many => yard.seated(many, again=true), n => {
      ["seats \{n};"]
    })
  })
}

///|
async test "a list of what is personal is told" {
  on_both(Yard::of_ways, async fn(yard) {
    takes_the_same(yard, many => yard.is_told(many), n => ["\{n} on record"])
  })
}

///|
async test "somebody leaves of whom much was told" {
  on_both(Yard::of_ways, async fn(yard) {
    takes_the_same(yard, many => yard.quits_after(many), n => {
      ["\{n} on record, 0 left"]
    })
  })
}

///|
/// One after the other, each in a dispatch: that does go by how many there are, and is told apart.
async test "what is done one by one is told apart" {
  on_both(Yard::of_acts, async fn(yard) {
    let all = []
    for many in amounts[:2] {
      let at = yard.starts(start_one_slot, 0)[0]
      let sent = yard.watched.during(() => {
        for _ in 0..<many {
          ignore(
            yard.does(book, yard.one(yard.ann), [
              book.f.slot.to(@m.Id::parse(at)),
              book.f.note.to(@m.Personal::of("at the window")),
            ]),
          )
        }
      })
      all.push((many, sent))
    }
    assert_true(told_apart(all) is Some(_))
  })
}

///|
/// A statement takes only so many values, so that very many rows are written in parts. Every further
/// thousand takes as many more as the one before, no statement has more values for it, and that is five
/// times what a single row takes at the most: a part is two hundred rows or more.
async test "beyond a thousand every further thousand takes the same few more" {
  on_both(Yard::of_acts, async fn(yard) {
    for act in [Act::Closes, Leaves, ShutsOut] {
      let count = async fn(many : Int32) { yard.act(act, many).0 }
      let one = count(1).length()
      let all = [count(1000), count(2000), count(3000)]
      let more = all[1].length() - all[0].length()
      assert_eq(all[2].length() - all[1].length(), more)
      assert_true(more <= 5 * one, msg="\{act.name()}: \{more} more")
      let most = (sent : Array[Sent]) => {
        sent
        .iter()
        .fold(init=0, (m, s) => if s.values > m { s.values } else { m })
      }
      assert_eq(most(all[2]), most(all[0]))
    }
  })
}
