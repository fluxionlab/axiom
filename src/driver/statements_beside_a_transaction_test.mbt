// A SQLite driver has one connection. A statement another task runs on the driver while a
// transaction is open is not a part of that transaction: it waits until that has ended, as a
// statement waits for a connection of a pool that has none left.

///|
async fn sbt_open() -> &@driver.DatabaseDriver {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let _ = db.execute("CREATE TABLE t (id INTEGER PRIMARY KEY, who TEXT)", [])
  db
}

///|
async fn sbt_put(db : &@driver.DatabaseDriver, who : String) -> Unit {
  let _ = db.execute("INSERT INTO t (who) VALUES (?)", [Text(who)])
}

///|
async fn sbt_put_in(tx : &@driver.TransactionConn, who : String) -> Unit {
  let _ = tx.execute("INSERT INTO t (who) VALUES (?)", [Text(who)])
}

///|
async fn sbt_who(db : &@driver.DatabaseDriver) -> Array[String] {
  db
  .query("SELECT who FROM t ORDER BY id", [])
  .map(row => row.get("who").bind(@driver.SqlValue::as_text).unwrap_or("?"))
}

///|
/// Runs `body` in a transaction that writes "inside", waits for the tasks beside it to have come
/// to their statement, and is then taken back.
async fn sbt_beside(
  db : &@driver.DatabaseDriver,
  beside : Array[async () -> Unit],
) -> Unit {
  @async.with_task_group(group => {
    let opened = Ref(false)
    group.spawn_bg(() => {
      let _ : Unit = @driver.with_transaction(@kernel.Cap::mint(), db, tx => {
        sbt_put_in(tx, "inside")
        opened.val = true
        @async.sleep(50)
        fail("taken back")
      }) catch {
        _ => ()
      }
    })
    for f in beside {
      group.spawn_bg(() => {
        while !opened.val {
          @async.sleep(1)
        }
        f()
      })
    }
  })
}

///|
async test "what another task writes on the driver outlives a transaction that is taken back" {
  let db = sbt_open()
  let told = Ref(false)
  sbt_beside(db, [
    () => {
      sbt_put(db, "beside")
      told.val = true
    },
  ])
  assert_true(told.val)
  debug_inspect(sbt_who(db), content="[\"beside\"]")
  db.close()
}

///|
async test "what another task reads on the driver has been committed" {
  let db = sbt_open()
  let seen : Array[Array[String]] = []
  sbt_beside(db, [() => seen.push(sbt_who(db))])
  debug_inspect(seen, content="[[]]")
  db.close()
}

///|
async test "a second transaction waits for the first, and all go in the order they came" {
  let db = sbt_open()
  let in_a_transaction = who => {
    async fn() {
      @driver.with_transaction(@kernel.Cap::mint(), db, tx => {
        sbt_put_in(tx, who)
        @async.sleep(5)
      })
    }
  }
  sbt_beside(db, [
    in_a_transaction("a"),
    () => sbt_put(db, "b"),
    in_a_transaction("c"),
    () => sbt_put(db, "d"),
  ])
  debug_inspect(sbt_who(db), content="[\"a\", \"b\", \"c\", \"d\"]")
  db.close()
}

///|
/// What `f` came to, and whether it took as long as the driver waits.
async fn sbt_outcome(f : async () -> Unit) -> (String, Bool) {
  let start = @async.now()
  let ended = try {
    f()
    "ran"
  } catch {
    @driver.DriverError::TransactionCapability(message) => message
    @driver.DriverError::Closed => "closed"
    err => "other: \{err}"
  }
  (ended, @async.now() - start >= 4_500L)
}

///|
async test "a statement that waits for the transaction it is run in is refused, and not run" {
  // Each way to do so has a database of its own, so that they wait at the same time.
  let ways : Array[(String, async (&@driver.DatabaseDriver) -> Unit)] = [
    ("execute", db => sbt_put(db, "refused")),
    ("query", db => ignore(sbt_who(db))),
    ("begin", db => ignore(db.begin_transaction(ReadCommitted))),
    (
      "a task of the callback",
      db => {
        @async.with_task_group(group => {
          group.spawn_bg(() => sbt_put(db, "refused"))
        })
      },
    ),
    // The clean-up of a cancelled task runs its statements shielded.
    ("shielded", db => @async.protect_from_cancel(() => sbt_put(db, "refused"))),
  ]
  @async.with_task_group(group => {
    for way in ways {
      group.spawn_bg(() => {
        let db = sbt_open()
        let (ended, waited) = @driver.with_transaction(
          @kernel.Cap::mint(),
          db,
          tx => {
            sbt_put_in(tx, "inside")
            sbt_outcome(() => (way.1)(db))
          },
        )
        assert_true(waited, msg=way.0)
        // Both reasons there can be are told.
        assert_true(ended.contains("another transaction"), msg=way.0 + ended)
        assert_true(ended.contains("inside a transaction"), msg=way.0 + ended)
        // The transaction goes on, and the driver is free after it.
        assert_eq(sbt_who(db), ["inside"], msg=way.0)
        sbt_put(db, "after")
        assert_eq(sbt_who(db), ["inside", "after"], msg=way.0)
        db.close()
      })
    }
  })
}

///|
async test "a statement whose task is cancelled while it waits is not run, and blocks nobody" {
  let db = sbt_open()
  @async.with_task_group(group => {
    let tx = db.begin_transaction(ReadCommitted)
    let first = group.spawn(() => sbt_put(db, "cancelled"), allow_failure=true)
    let second = group.spawn(
      () => {
        let _ = db.begin_transaction(ReadCommitted)
      },
      allow_failure=true,
    )
    let third = group.spawn(() => sbt_put(db, "kept"))
    @async.sleep(10)
    first.cancel()
    second.cancel()
    @async.sleep(10)
    db.commit(tx)
    third.wait()
  })
  debug_inspect(sbt_who(db), content="[\"kept\"]")
  db.close()
}

///|
async test "a statement whose turn has come when its task is cancelled leaves the driver free" {
  let db = sbt_open()
  @async.with_task_group(group => {
    let tx = db.begin_transaction(ReadCommitted)
    let waiting = group.spawn(() => sbt_put(db, "either"), allow_failure=true)
    @async.sleep(10)
    // Its turn comes here, and it has not gone on yet.
    db.commit(tx)
    waiting.cancel()
    @async.sleep(10)
    let (ended, waited) = sbt_outcome(() => sbt_put(db, "after"))
    assert_eq((ended, waited), ("ran", false))
  })
  assert_eq(sbt_who(db).last(), Some("after"))
  db.close()
}

///|
async test "however a transaction ends, the driver is free after it" {
  let ends : Array[(String, async (&@driver.DatabaseDriver) -> Unit)] = [
    ("commit", db => in_tx(db, _ => ())),
    ("the callback raises", db => in_tx(db, _ => fail("raised"))),
    // A deferred foreign key is looked at by COMMIT, which then leaves the transaction open.
    (
      "COMMIT fails",
      db => {
        let _ = db.execute(
          "CREATE TABLE c (t INTEGER REFERENCES t (id) DEFERRABLE INITIALLY DEFERRED)",
          [],
        )
        in_tx(db, tx => ignore(tx.execute("INSERT INTO c VALUES (99)", [])))
      },
    ),
    // There is nothing left to commit, nor to roll back.
    (
      "COMMIT and ROLLBACK fail",
      db => in_tx(db, tx => ignore(tx.execute("ROLLBACK", []))),
    ),
    (
      "ROLLBACK fails",
      db => {
        in_tx(db, tx => {
          let _ = tx.execute("ROLLBACK", [])
          fail("raised")
        })
      },
    ),
    (
      "the task is cancelled",
      db => @async.with_timeout(10, () => in_tx(db, _ => @async.sleep(60_000))),
    ),
    (
      "BEGIN fails",
      db => {
        let _ = db.execute("BEGIN", [])
        errdefer @async.protect_from_cancel(() => {
          ignore(db.execute("ROLLBACK", [])) catch {
            _ => ()
          }
        })
        in_tx(db, _ => ())
      },
    ),
  ]
  for end in ends {
    let db = sbt_open()
    let failed = try {
      (end.1)(db)
      false
    } catch {
      _ => true
    }
    assert_eq(failed, end.0 != "commit", msg=end.0)
    let (ended, waited) = sbt_outcome(() => {
      sbt_put(db, "after")
      in_tx(db, tx => sbt_put_in(tx, "again"))
    })
    assert_eq((ended, waited), ("ran", false), msg=end.0)
    assert_eq(sbt_who(db), ["after", "again"], msg=end.0)
    db.close()
  }
}

///|
async fn in_tx(
  db : &@driver.DatabaseDriver,
  body : async (&@driver.TransactionConn) -> Unit,
) -> Unit {
  @driver.with_transaction(@kernel.Cap::mint(), db, body)
}

///|
async test "closing the driver answers whoever waits" {
  let db = sbt_open()
  let answers : Array[(String, Bool)] = []
  @async.with_task_group(group => {
    let tx = db.begin_transaction(ReadCommitted)
    group.spawn_bg(() => answers.push(sbt_outcome(() => sbt_put(db, "late"))))
    group.spawn_bg(() => {
      answers.push(
        sbt_outcome(() => ignore(db.begin_transaction(ReadCommitted))),
      )
    })
    @async.sleep(10)
    db.close()
    // The owner of the transaction still ends it, as `with_transaction` does.
    assert_eq(sbt_outcome(() => db.rollback(tx)), ("closed", false))
  })
  debug_inspect(answers, content="[(\"closed\", false), (\"closed\", false)]")
}
