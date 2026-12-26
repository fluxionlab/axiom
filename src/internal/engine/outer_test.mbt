// The transaction around it all: what comes of it when a statement fails, when somebody gives up
// waiting, when the application passes over an error, and what is done after the commit.

///|
/// On both databases, each time with the people of the example.
async fn on_each(
  name : String,
  program : @plan.Program,
  codes : @code.Codes,
  f : async (@engine.Engine, Faulty) -> Unit,
  post_commit~ : Array[(String, async (@code.Told) -> Unit)] = [],
  clock~ : () -> Int64 = () => 1_750_000_000_000L,
) -> Unit {
  let on = async fn(under : &@driver.DatabaseDriver) {
    let faulty = Faulty::over(under)
    plainly(() => f(over(faulty, program, codes, post_commit~, clock~), faulty))
    assert_eq(faulty.open.length(), 0)
    under.close()
  }
  on(@driver.SqliteDriver::open_memory()) catch {
    error => fail("on SQLite: \{error}")
  }
  @trial.on_postgres(name, async fn(url) {
    on(@driver.PostgresDriver::open(url, max_connections=3))
  }) catch {
    error => fail("on PostgreSQL: \{error}")
  }
}

///|
/// What comes of a transaction of the application, in a word.
async fn ends(f : async () -> Unit) -> String {
  f() catch {
    @run.Stop::Refused(plan, ..) => return plan.code
    @run.Stop::Broken(why) => return "broken: \{why}"
    @run.Stop::Again(why) => return "again: \{why}"
    Failure::Failure(_) => return "its own"
    error => raise error
  }
  "done"
}

///|
async fn count(engine : @engine.Engine, entity : String) -> Int32 {
  rows(engine, entity).length()
}

///|
/// How many events there are, the seeds left out.
async fn events(engine : @engine.Engine) -> Int32 {
  let found = engine.env.driver.query(
    "SELECT payload_digest FROM \{@names.kernel_table(Event)} WHERE payload_digest IS NOT NULL",
    [],
  )
  found.length()
}

///|
async test "two dispatches in one transaction: the second sees the first, nobody else does, and both stay" {
  let mut now = 1_750_000_000_000L
  let told : Array[(Int64, Int32)] = []
  let after : async (@code.Told) -> Unit = async fn(one) {
    told.push((one.at, (one.changes)().length()))
  }
  on_each(
    "outer_two",
    payments,
    payments_codes,
    post_commit=[("tells", after)],
    clock=() => now,
    async fn(engine, _) {
      told.clear()
      let start = now
      let both = @engine.together(engine, within=60_000L, async fn(run) {
        let one = @engine.step(run, paying("ann", "o1", 60L, "k1"))
        // More than there is left after the first.
        if engine.env.driver.dialect() is Postgres {
          assert_eq(count(engine, "Payout"), 0)
        }
        now += 3_600_000L
        let two = @engine.step(run, paying("ann", "o1", 40L, "k2"))
        assert_eq(told, [])
        (one, two)
      })
      assert_eq(both.0.event == both.1.event, false)
      assert_eq(count(engine, "Payout"), 2)
      assert_eq(events(engine), 2)
      assert_eq(rows(engine, "Order")[0].cells.get("paid_out"), Some(Int(100L)))
      // Each has its own moment.
      assert_eq(told.map(t => t.0), [start, start + 3_600_000L])
      assert_eq(
        ends(() => {
          @engine.together(engine, within=60_000L, async fn(run) {
            ignore(@engine.step(run, paying("ann", "o1", 1L, "k3")))
          })
        }),
        "more_than_there_is",
      )
    },
  )
}

///|
async test "whatever the application makes of an error, nothing of that transaction stays" {
  on_each("outer_caught", payments, payments_codes, async fn(engine, faulty) {
    let mut n = 0
    let first = async fn(run) {
      n += 1
      ignore(@engine.step(run, paying("ann", "o1", 1L, "first\{n}")))
    }
    let says = async fn(f : async (@engine.Run) -> Unit) -> String {
      let had = (count(engine, "Payout"), events(engine))
      let how = ends(() => @engine.together(engine, within=60_000L, f))
      assert_eq((count(engine, "Payout"), events(engine)), had)
      assert_eq(faulty.open.length(), 0)
      how
    }
    let too_much = paying("ann", "o1", 1000L, "too much")
    let spent = "broken: a dispatch in this transaction was refused or broke, so none of it can stay"
    // It raises an error of its own.
    assert_eq(
      says(async fn(run) {
        first(run)
        fail("of the application")
      }),
      "its own",
    )
    // It catches the refusal, and returns.
    assert_eq(
      says(async fn(run) {
        first(run)
        ignore(@engine.step(run, too_much)) catch {
          _ => ()
        }
      }),
      spent,
    )
    // It answers it with one of its own.
    assert_eq(
      says(async fn(run) {
        ignore(@engine.step(run, too_much)) catch {
          _ => fail("of the application")
        }
      }),
      "its own",
    )
    // Refused before the database was asked anything.
    assert_eq(
      says(async fn(run) {
        first(run)
        ignore(@engine.step(run, paying("ann", "o1", 0L, "nothing"))) catch {
          _ => ()
        }
      }),
      spent,
    )
    // It goes on after a refusal.
    assert_eq(
      says(async fn(run) {
        ignore(@engine.step(run, too_much)) catch {
          _ => ()
        }
        first(run)
      }),
      "broken: a dispatch in this transaction was refused or broke, and nothing more is done in it",
    )
    // An error of the engine cannot be answered with another.
    let unknown = @run.Cause::Asked(
      interaction="Nothing",
      by=by_user("ann"),
      cells=Map([]),
      seen=Map([]),
    )
    assert_eq(
      says(async fn(run) {
        ignore(@engine.step(run, unknown)) catch {
          _ => fail("of the application")
        }
      }),
      "broken: there is no interaction Nothing",
    )
    // What another system reports has a transaction of its own.
    assert_eq(
      says(async fn(run) {
        first(run)
        let reported = @run.Cause::Reported(
          received="r",
          interaction="PayOut",
          by=by_user("ann"),
          cells=Map([]),
        )
        ignore(@engine.step(run, reported)) catch {
          _ => ()
        }
      }),
      "broken: what another system reports is done by itself, not in a transaction of the application",
    )
    // It gives up waiting for a dispatch, and goes on as if nothing were.
    let slow = async fn(run : @engine.Run) {
      first(run)
      let mut stands = false
      faulty.at = async fn(_) {
        stands = true
        @async.sleep(60_000)
      }
      defer {
        faulty.at = _ => ()
      }
      @async.with_task_group(async fn(group) {
        let step = group.spawn(allow_failure=true, async fn() {
          ignore(@engine.step(run, paying("ann", "o1", 1L, "slow")))
        })
        while !stands {
          @async.pause()
        }
        step.cancel()
      })
    }
    assert_eq(says(slow), "broken: a dispatch in this transaction was cut off")
    // It takes longer than it said: between two dispatches, or in the middle of one. How far it has
    // come by then makes no difference to what is said.
    for stands_still in [false, true] {
      let how = ends(() => {
        @engine.together(engine, within=50L, async fn(run) {
          if stands_still {
            faulty.at = async fn(_) { @async.sleep(60_000) }
          }
          first(run)
          @async.sleep(60_000)
        })
      })
      faulty.at = _ => ()
      assert_eq(
        how, "broken: a transaction of the application took longer than it said it would",
      )
      assert_eq(count(engine, "Payout"), 0)
    }
    // And after all that it goes through.
    @engine.together(engine, within=60_000L, first)
    assert_eq(count(engine, "Payout"), 1)
  })
}

///|
async test "a dispatch nobody waits for, two at once, and one after the end" {
  on_each("outer_loose", payments, payments_codes, async fn(engine, faulty) {
    let mut kept : @engine.Run? = None
    let mut late = ""
    // It returns while a dispatch it has begun is still under way.
    faulty.at = async fn(_) { @async.sleep(5) }
    let how = ends(async fn() {
      @async.with_task_group(async fn(group) {
        @engine.together(engine, within=60_000L, async fn(run) {
          kept = Some(run)
          group.spawn_bg(async fn() {
            late = ends(() => {
              ignore(@engine.step(run, paying("ann", "o1", 1L, "k1")))
            })
          })
          @async.pause()
        })
      })
    })
    assert_eq(
      how, "broken: the transaction of the application ends while something in it is still under way: wait for all it has begun",
    )
    faulty.at = _ => ()
    assert_true(late != "done")
    assert_eq(count(engine, "Payout"), 0)
    // And while the statement of that dispatch waits in the database for somebody else.
    let env = engine.env
    if env.driver.dialect() is Postgres {
      late = ""
      let how = ends(async fn() {
        @async.with_task_group(async fn(group) {
          let locked = @async.Cond()
          group.spawn_bg(async fn() {
            @driver.with_transaction(env.cap, env.driver, async fn(tx) {
              ignore(
                tx.query("SELECT id FROM \{@names.table("Order")} FOR UPDATE", []),
              )
              locked.broadcast()
              @async.sleep(400)
            })
          })
          locked.wait()
          @engine.together(engine, within=60_000L, async fn(run) {
            group.spawn_bg(async fn() {
              late = ends(() => {
                ignore(@engine.step(run, paying("ann", "o1", 1L, "k1")))
              })
            })
            @async.sleep(150)
          })
        })
      })
      assert_true(how.contains("ends while something in it is still under way"))
      assert_true(late.has_prefix("broken: "))
      assert_eq(count(engine, "Payout"), 0)
    }
    // Two at once: one after the other.
    faulty.at = async fn(_) { @async.sleep(1) }
    let how = ends(async fn() {
      @engine.together(engine, within=60_000L, async fn(run) {
        let hows = @async.all([
          () => {
            ends(() => ignore(@engine.step(run, paying("ann", "o1", 1L, "k2"))))
          },
          () => {
            ends(() => ignore(@engine.step(run, paying("ann", "o1", 2L, "k3"))))
          },
        ])
        assert_eq(hows, ["done", "done"])
      })
    })
    assert_eq((how, count(engine, "Payout")), ("done", 2))
    // Where one of the two is refused, the other is not told that it is there.
    let how = ends(async fn() {
      @engine.together(engine, within=60_000L, async fn(run) {
        let hows = @async.all([
          () => {
            ends(() => ignore(@engine.step(run, paying("ann", "o1", 0L, "k4"))))
          },
          () => {
            ends(() => ignore(@engine.step(run, paying("ann", "o1", 2L, "k5"))))
          },
        ])
        assert_eq(hows.filter(h => h == "done").length(), 0)
      })
    })
    faulty.at = _ => ()
    assert_eq(
      how, "broken: a dispatch in this transaction was refused or broke, so none of it can stay",
    )
    assert_eq(count(engine, "Payout"), 2)
    // The application itself is asked within its transaction, and waits for that very transaction.
    if engine.env.driver.dialect() is Sqlite {
      let how = ends(async fn() {
        @engine.together(engine, within=60_000L, async fn(_) {
          ignore(@engine.dispatch(engine, paying("ann", "o1", 1L, "k6")))
        })
      })
      assert_true(how.contains("only the transaction may be asked"))
    }
    // It is over.
    guard kept is Some(run) else { fail("it was not kept") }
    let over = "broken: the transaction of the application is over, and something still uses it"
    assert_eq(
      ends(() => ignore(@engine.step(run, paying("ann", "o1", 1L, "k4")))),
      over,
    )
    assert_eq(
      ends(() => ignore(@engine.ask(run, by_user("ann"), all_payouts, Map([])))),
      over,
    )
    assert_eq(ends(() => run.after_commit(async fn() {  })), over)
    assert_eq(count(engine, "Payout"), 2)
  })
}

///|
/// Everybody sees all of them, and each one shown is put on record.
let all_payouts : @plan.QueryPlan = {
  name: "all_payouts",
  entity: "Payout",
  under: [
    {
      name: "anybody",
      entity: "Payout",
      who: anybody,
      where_: Lit(Bool(true)),
      shows: [
        {
          path: { from: "Payout", hops: [], column: "amount", ty: Int, },
          even_if_hidden: None,
        },
      ],
      only_by: [],
      only_to_exclude: false,
    },
  ],
  args: [],
  shows: [{ name: "id", what: Id, }],
  where_: Lit(Bool(true)),
  order: Sorted([]),
  at_most: 10,
  on_record: true,
}

///|
async test "what a query within has shown is on record, also where nothing else stays" {
  let program = { ..payments, queries: [all_payouts], }
  on_each("outer_looks", program, payments_codes, async fn(engine, _) {
    let looks = async fn() -> Int32 {
      engine.env.driver
      .query("SELECT id FROM \{@names.kernel_table(Access)}", [])
      .length()
    }
    let how = ends(() => {
      @engine.together(engine, within=60_000L, async fn(run) {
        ignore(@engine.step(run, paying("ann", "o1", 1L, "k1")))
        let page = @engine.ask(run, by_user("ann"), all_payouts, Map([]))
        assert_eq(page.rows.length(), 1)
        fail("of the application")
      })
    })
    assert_eq((how, count(engine, "Payout"), looks()), ("its own", 0, 1))
    // Begun again, it shows the same twice and is on record once.
    let mut n = 0
    @engine.together(engine, within=60_000L, async fn(run) {
      ignore(@engine.step(run, paying("ann", "o1", 1L, "k1")))
      ignore(@engine.ask(run, by_user("ann"), all_payouts, Map([])))
      n += 1
      if n < 3 {
        raise @run.Stop::Again("the test")
      }
    })
    assert_eq((n, count(engine, "Payout")), (3, 1))
    assert_true(looks() >= 2)
    // A query that breaks is not passed over either.
    let how = ends(() => {
      @engine.together(engine, within=60_000L, async fn(run) {
        ignore(@engine.step(run, paying("ann", "o1", 1L, "k2")))
        ignore(
          @engine.ask(
            run,
            by_user("ann"),
            all_payouts,
            Map([("nothing", Int(1L))]),
          ),
        ) catch {
          _ => ()
        }
      })
    })
    assert_true(how.has_prefix("broken: "))
    assert_eq(count(engine, "Payout"), 1)
  })
}

///|
/// Goes through every place where a statement begins or ends: `f` is told which it is, and does the
/// dispatch.
async fn everywhere(faulty : Faulty, f : async (Int32) -> Unit) -> Int32 {
  let mut at = 0
  let mut met = true
  while met {
    met = false
    let mut n = 0
    let hit = faulty.at
    faulty.at = async fn(moment) {
      n += 1
      if n - 1 == at {
        met = true
        hit(moment)
      }
    }
    f(at)
    faulty.at = hit
    at += 1
  }
  at - 1
}

///|
async test "a deadlock or a lost connection at any statement: done once all the same" {
  let mut told = 0
  let tell : async (@code.Told) -> Unit = async fn(_) { told += 1 }
  on_each(
    "outer_again",
    payments,
    payments_codes,
    post_commit=[("tells", tell)],
    async fn(engine, faulty) {
      for
        error in [
          @driver.DriverError::RetryableConflict(
            sqlstate=Some("40P01"),
            message="deadlock",
          ),
          ConnectionFailed("lost"),
          QueryFailed(message="of ann", sqlstate=Some("42601")),
        ] {
        let mut last = ""
        faulty.at = async fn(moment) {
          last = match moment {
            Before("COMMIT") => "before"
            After("COMMIT") => "after"
            _ => ""
          }
          raise error
        }
        let places = everywhere(faulty, async fn(at) {
          last = ""
          told = 0
          let had = (count(engine, "Payout"), events(engine))
          let key = "\{@debug.to_string(error)} \{at}"
          let how = ends(() => {
            ignore(@engine.dispatch(engine, paying("ann", "o1", 1L, key)))
          })
          let now = (count(engine, "Payout"), events(engine))
          let done = (had.0 + 1, had.1 + 1)
          assert_eq(faulty.open.length(), 0)
          if last != "" && !(error is RetryableConflict(..)) {
            // Whether it has committed cannot be known, and so it is not done again.
            assert_eq(now, if last == "after" { done } else { had })
            assert_eq(
              how, "broken: the connection was lost while the transaction was to commit, and whether it did is not known",
            )
            assert_eq(told, 0)
          } else if last == "after" {
            // No database says that of what it has committed.
            assert_eq(now, done)
          } else if error is QueryFailed(..) && how != "done" {
            assert_true(how.has_prefix("broken: the database"))
            assert_true(!how.contains("ann"))
            assert_eq((now, told), (had, 0))
          } else {
            assert_eq((how, now, told), ("done", done, 1))
          }
          // Enough is left for the next.
          faulty.at = async fn(_) {  }
          ignore(
            engine.env.driver.execute(
              "DELETE FROM \{@names.kernel_table(Trouble)}",
              [],
            ),
          )
        })
        assert_true(places > 10)
        faulty.at = _ => ()
      }
    },
  )
}

///|
async test "what is received is done no earlier than it was received, though the clock here is behind" {
  let start = 1_750_000_000_000L
  let told : Array[Int64] = []
  on_each(
    "outer_behind",
    payments,
    payments_codes,
    post_commit=[("tells", async fn(one) { told.push(one.at) })],
    clock=() => start,
    async fn(engine, _) {
      told.clear()
      let asked = @engine.dispatch(engine, paying("ann", "o1", 1L, "asked"))
      guard asked.result is Some((host, _)) else { fail("nothing was asked") }
      // Whoever took it has a clock that is a minute ahead.
      @driver.with_transaction(engine.env.cap, engine.env.driver, async fn(tx) {
        ignore(
          @land.keep(tx, engine.tables, {
            id: "r",
            cause: Completed("SendPayout"),
            host: Some(host),
            their_key: None,
            at: start + 60_000L,
            by: [],
            cells: Map([("reference", Text("one"))]),
          }),
        )
      })
      ignore(
        @engine.dispatch(
          engine,
          Answered(
            received=Some("r"),
            process="SendPayout",
            host~,
            against=None,
            Completed(Map([("reference", Text("one"))])),
          ),
        ),
      )
      assert_eq(told, [start, start + 60_000L])
    },
  )
}

///|
async test "a deadlock at any statement of an answer that came too late: it is ended all the same, and what the database says is told" {
  on_each("outer_late", payments, payments_codes, async fn(engine, faulty) {
    let asked = @engine.dispatch(engine, paying("ann", "o1", 1L, "asked"))
    guard asked.result is Some((host, _)) else { fail("nothing was asked") }
    let answer = (received : String?) => {
      @run.Cause::Answered(
        received~,
        process="SendPayout",
        host~,
        against=None,
        Completed(Map([("reference", Text("one"))])),
      )
    }
    ignore(@engine.dispatch(engine, answer(None)))
    // Another one of the same that nobody has looked at so far.
    let kept = async fn(id : String) {
      @driver.with_transaction(engine.env.cap, engine.env.driver, async fn(tx) {
        ignore(
          @land.keep(tx, engine.tables, {
            id,
            cause: Completed("SendPayout"),
            host: Some(host),
            their_key: None,
            at: 1L,
            by: [],
            cells: Map([("reference", Text("one"))]),
          }),
        )
      })
    }
    let ended = async fn(id : String) {
      engine.env.driver
      .query(
        "SELECT \"conclusion\" FROM \{@names.kernel_table(Received)} WHERE \"id\" = '\{id}'",
        [],
      )
      .map(row => row.get_at(0))
    }
    for
      told in [
        (
          @driver.DriverError::RetryableConflict(
            sqlstate=Some("40P01"),
            message="deadlock",
          ),
          "done",
          "",
        ),
        (
          QueryFailed(message="of ann", sqlstate=Some("42601")),
          "broken: the database",
          "broken: the connection was lost while the transaction was to commit, and whether it did is not known",
        ),
      ] {
      let (error, how, at_commit) = told
      let mut last = false
      faulty.at = async fn(moment) {
        last = moment is (Before("COMMIT") | After("COMMIT"))
        raise error
      }
      let mut hits = 0
      let places = everywhere(faulty, async fn(at) {
        let id = "\{how} \{at}"
        let hit = faulty.at
        faulty.at = _ => ()
        kept(id)
        faulty.at = hit
        last = false
        let is_ = ends(() => ignore(@engine.dispatch(engine, answer(Some(id)))))
        faulty.at = _ => ()
        if last && at_commit != "" {
          assert_eq(is_, at_commit)
        } else if is_ != "done" || how == "done" {
          assert_true(is_.has_prefix(how), msg=is_)
          assert_true(!is_.contains("ann"), msg=is_)
          hits += 1
        }
        if is_ == "done" {
          assert_eq(ended(id), [Some(Text("done"))])
        }
      })
      assert_true(places > 5 && hits > 5)
    }
    assert_eq(count(engine, "Payout"), 1)
  })
}

///|
async test "given up at any statement: all of it or nothing, and the next goes through" {
  on_each("outer_cut", payments, payments_codes, async fn(engine, faulty) {
    let mut task : @async.Task[Unit]? = None
    faulty.at = async fn(_) {
      if task is Some(task) {
        task.cancel()
      }
      @async.pause()
    }
    let run = async fn(f : async (Int32) -> Unit) {
      let mut finished = 0
      let places = everywhere(faulty, async fn(at) {
        let had = (count(engine, "Payout"), events(engine))
        let mut ended = false
        @async.with_task_group(async fn(group) {
          let one = group.spawn(allow_failure=true, async fn() {
            f(at)
            ended = true
          })
          task = Some(one)
          ignore(@async.handle_cancellation(() => one.wait())) catch {
            _ => ()
          }
        })
        task = None
        assert_eq(faulty.open.length(), 0)
        let now = (count(engine, "Payout"), events(engine))
        if ended {
          finished += 1
          assert_true(now.0 > had.0 && now.0 - had.0 == now.1 - had.1)
        } else {
          assert_eq(now, had)
        }
      })
      // What is given up from the commit on is told as done; and once nobody gives up.
      assert_eq(finished, 3)
      assert_true(places > 10)
    }
    run(async fn(at) {
      ignore(@engine.dispatch(engine, paying("ann", "o1", 1L, "one \{at}")))
    })
    ignore(
      engine.env.driver.execute(
        "UPDATE \{@names.table("Order")} SET amount = 1000",
        [],
      ),
    ) catch {
      _ => ()
    }
    run(async fn(at) {
      @engine.together(engine, within=60_000L, async fn(run) {
        ignore(@engine.step(run, paying("ann", "o1", 1L, "first \{at}")))
        ignore(@engine.step(run, paying("ann", "o1", 1L, "second \{at}")))
      })
    })
  })
}

///|
async test "it begins again fifteen times and no more, with the same ids and codes" {
  let drawn : Array[(String, String)] = []
  let codes = payments_codes.copy()
  codes[Decide("PayOut")] = @code.Code::Decide(async fn(port, told) {
    let id = port.number("Payout")
    drawn.push((id, port.random_code(length=12, among="abcdefgh")))
    [
      Append(
        entity="Payout",
        id=Some(id),
        Map::from_array([
          ("order", told["order"]),
          ("amount", told["amount"]),
          ("state", Text("Asking")),
        ]),
      ),
    ]
  })
  let mut after = 0
  let tell : async (@code.Told) -> Unit = async fn(_) { after += 1 }
  on_each("outer_fifteen", payments, codes, post_commit=[("tells", tell)], async fn(
    engine,
    _,
  ) {
    drawn.clear()
    after = 0
    let mut n = 0
    let mut most = 100
    let probe : @run.Probe = {
      at: async fn(point) {
        if point is BeforeCommit {
          n += 1
          if n < most {
            raise @run.Stop::Again("the test")
          }
        }
      },
      leaves_out: _ => false,
      unchecked: false,
    }
    let engine = engine.probed(probe)
    assert_eq(
      ends(() => ignore(@engine.dispatch(engine, paying("ann", "o1", 1L, "k1")))),
      "again: it had to begin again 15 times, the last time because the test",
    )
    assert_eq((n, count(engine, "Payout"), after), (15, 0, 0))
    assert_true(drawn.iter().all(d => d == drawn[0]))
    n = 0
    most = 4
    assert_eq(
      ends(() => ignore(@engine.dispatch(engine, paying("ann", "o1", 1L, "k1")))),
      "done",
    )
    assert_eq((n, count(engine, "Payout"), after), (4, 1, 1))
    // The application passes over it, and it begins again all the same.
    n = 0
    let at = engine.probed({
      ..probe,
      at: async fn(point) {
        if point is BeforeLanding {
          n += 1
          if n < 3 {
            raise @run.Stop::Again("the test")
          }
        }
      },
    })
    let caught = [async fn() {  }, async fn() { fail("of the application") }]
    for i, does in caught {
      n = 0
      let how = ends(() => {
        @engine.together(at, within=60_000L, async fn(run) {
          ignore(@engine.step(run, paying("ann", "o1", 1L, "caught \{i}"))) catch {
            _ => does()
          }
        })
      })
      assert_eq((how, n, count(engine, "Payout")), ("done", 3, 2 + i))
    }
  })
}

///|
async test "after the commit: each once, one that raises stops nobody, and nothing of it is repeated" {
  let heard : Array[String] = []
  let all : Array[(String, async (@code.Told) -> Unit)] = [
    (
      "breaks",
      async fn(told) {
        let changes = (told.changes)()
        heard.push("breaks \{changes.length()}")
        for change in changes {
          change.cells.clear()
        }
        changes.clear()
        fail("pin 7319")
      },
    ),
    (
      "hears",
      async fn(told) {
        let changes = (told.changes)()
        let columns = changes.map(c => c.cells.map(c => c.column)).flatten()
        heard.push("hears \{changes.length()} \{@debug.to_string(columns)}")
      },
    ),
  ]
  on_each("outer_after", payments, payments_codes, post_commit=all, async fn(
    engine,
    faulty,
  ) {
    heard.clear()
    let ask = paying("ann", "o1", 1L, "k1")
    let done = @engine.dispatch(engine, ask)
    // Each reads the record itself, and not what the first has left of it.
    assert_eq(heard, ["breaks 2", "hears 2 [\"paid_out\"]"])
    let env = engine.env
    let troubles = async fn() {
      @driver.with_transaction(env.cap, env.driver, async fn(tx) {
        @land.troubles(tx, engine.tables, "post_commit")
      })
    }
    guard troubles() is [{ at: "breaks", .. }] else {
      fail("no trouble is noted")
    }
    assert_eq(engine.unheard(), 0)
    assert_eq(@engine.dispatch(engine, ask), {
      ..done,
      versions: Map([]),
      replayed: true,
    })
    assert_eq(heard.length(), 2)
    // Not even that can be written down: it can be counted, and the dispatch is done all the same.
    faulty.at = async fn(moment) {
      if moment is Before(sql) && sql.contains(@names.kernel_table(Trouble)) {
        raise @driver.DriverError::ConnectionFailed("lost")
      }
    }
    ignore(@engine.dispatch(engine, paying("ann", "o1", 1L, "k2")))
    faulty.at = _ => ()
    assert_eq((engine.unheard(), count(engine, "Payout")), (1, 2))
    assert_eq(heard.length(), 4)
  })
}

///|
async test "what is handed over is what it was then, whoever changes his own later" {
  let mine : Array[@plan.Cells] = []
  let codes = payments_codes.copy()
  codes[Decide("PayOut")] = @code.Code::Decide(async fn(_, told) {
    let cells = Map::from_array([
      ("order", told["order"]),
      ("amount", told["amount"]),
      ("state", @plan.Value::Text("Asking")),
    ])
    // To the payload it was given, which is only its own.
    told["amount"] = Int(7L)
    told.remove("key")
    mine.push(cells)
    [Append(entity="Payout", id=None, cells)]
  })
  on_each("outer_copy", payments, codes, async fn(engine, _) {
    let given = Map::from_array([
      ("order", @plan.Value::Text("o1")),
      ("amount", Int(5L)),
      ("key", Text("k1")),
    ])
    let mut n = 0
    let engine = engine.probed({
      at: async fn(point) {
        match point {
          // Whoever asked changes the payload, while it waits for the locks.
          Now(_) => given["amount"] = Int(9L)
          BeforeLanding => {
            for one in mine {
              one["amount"] = Int(8L)
            }
            n += 1
            if n == 1 {
              raise @run.Stop::Again("the test")
            }
          }
          _ => ()
        }
      },
      leaves_out: _ => false,
      unchecked: false,
    })
    ignore(
      @engine.dispatch(
        engine,
        Asked(
          interaction="PayOut",
          by=by_user("ann"),
          cells=given,
          seen=Map([]),
        ),
      ),
    )
    assert_eq(n, 2)
    assert_eq(rows(engine, "Payout")[0].cells.get("amount"), Some(Int(5L)))
  })
}
