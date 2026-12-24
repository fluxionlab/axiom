// Statements outside a transaction that have to be one whole on SQLite: the connection is kept for
// them, so that nothing of another task comes in between, and given back however they end.

///|
async fn hct_open() -> &@driver.DatabaseDriver {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let _ = db.execute("CREATE TABLE t (id INTEGER PRIMARY KEY, who TEXT)", [])
  let _ = db.execute(
    "CREATE TABLE c (t INTEGER REFERENCES t (id) DEFERRABLE INITIALLY DEFERRED)",
    [],
  )
  db
}

///|
async fn hct_put(db : &@driver.DatabaseDriver, who : String) -> Unit {
  let _ = db.execute("INSERT INTO t (who) VALUES (?)", [Text(who)])
}

///|
async fn hct_who(db : &@driver.DatabaseDriver) -> String {
  db
  .query("SELECT who FROM t ORDER BY id", [])
  .map(row => row.get("who").bind(@driver.SqlValue::as_text).unwrap_or("?"))
  .join(" ")
}

///|
async fn hct_in_tx(
  db : &@driver.DatabaseDriver,
  body : async (&@driver.TransactionConn) -> Unit,
) -> Unit {
  @driver.with_transaction(@kernel.Cap::mint(), db, body)
}

///|
async fn hct_held(
  db : &@driver.DatabaseDriver,
  f : async (&@driver.DatabaseDriver) -> Unit,
) -> Unit {
  @driver.with_connection_held(@kernel.Cap::mint(), db, f)
}

///|
/// What `f` came to; `late` when it took as long as a statement waits.
async fn hct_outcome(f : async () -> Unit) -> String {
  let start = @async.now()
  let ended = try {
    f()
    "ran"
  } catch {
    @driver.DriverError::ConnectionBusy(_) => "busy"
    @driver.DriverError::TransactionCapability(_) => "refused"
    @driver.DriverError::Closed => "closed"
    _ => "failed"
  }
  if @async.now() - start >= 4_500L {
    ended + ", late"
  } else {
    ended
  }
}

///|
async test "nothing of another task comes between the statements the connection is held for" {
  let db = hct_open()
  let during : Array[String] = []
  @async.with_task_group(group => {
    let begun = Ref(false)
    group.spawn_bg(() => {
      hct_held(db, held => {
        begun.val = true
        hct_put(held, "1")
        @async.sleep(10)
        during.push(hct_who(held))
        hct_in_tx(held, tx => {
          let _ = tx.execute("INSERT INTO t (who) VALUES ('2')", [])
          @async.sleep(10)
        })
        // Within, one can be held for a part of it.
        hct_held(held, within => {
          hct_put(within, "3")
          @async.sleep(10)
          hct_in_tx(within, tx => {
            ignore(tx.execute("INSERT INTO t (who) VALUES ('4')", []))
          })
        })
        @async.sleep(10)
        hct_put(held, "5")
        during.push(hct_who(held))
      })
    })
    while !begun.val {
      @async.sleep(1)
    }
    group.spawn_bg(() => hct_put(db, "statement"))
    group.spawn_bg(() => {
      hct_in_tx(db, tx => {
        ignore(tx.execute("INSERT INTO t (who) VALUES ('transaction')", []))
      })
    })
  })
  assert_eq(during, ["1", "1 2 3 4 5"])
  assert_eq(hct_who(db), "1 2 3 4 5 statement transaction")
  db.close()
}

///|
async test "however what the connection is held for ends, what it did stays and the driver is free" {
  let ends : Array[(String, String, async (&@driver.DatabaseDriver) -> Unit)] = [
    ("it returns", "ran", _ => ()),
    ("it raises", "failed", _ => fail("raised")),
    (
      "a transaction in it raises",
      "failed",
      held => {
        hct_in_tx(held, tx => {
          let _ = tx.execute("INSERT INTO t (who) VALUES ('no')", [])
          fail("raised")
        })
      },
    ),
    (
      "COMMIT fails in it",
      "failed",
      held => {
        hct_in_tx(held, tx => {
          let _ = tx.execute("INSERT INTO t (who) VALUES ('no')", [])
          let _ = tx.execute("INSERT INTO c VALUES (99)", [])
        })
      },
    ),
    (
      "COMMIT and ROLLBACK fail in it",
      "failed",
      held => hct_in_tx(held, tx => ignore(tx.execute("ROLLBACK", []))),
    ),
    (
      "a transaction is left open",
      "failed",
      held => {
        let tx = held.begin_transaction(Serializable)
        let _ = tx.execute("INSERT INTO t (who) VALUES ('no')", [])
      },
    ),
    (
      "it is cancelled",
      "failed",
      _ => @async.with_timeout(10, () => @async.sleep(60_000)),
    ),
    (
      "a transaction in it is cancelled",
      "failed",
      held => {
        @async.with_timeout(10, () => {
          hct_in_tx(held, tx => {
            let _ = tx.execute("INSERT INTO t (who) VALUES ('no')", [])
            @async.sleep(60_000)
          })
        })
      },
    ),
  ]
  for end in ends {
    let db = hct_open()
    let ended = hct_outcome(() => {
      hct_held(db, held => {
        hct_put(held, "done")
        (end.2)(held)
      })
    })
    assert_eq(ended, end.1, msg=end.0)
    let after = hct_outcome(() => {
      hct_put(db, "after")
      hct_in_tx(db, tx => {
        ignore(tx.execute("INSERT INTO t (who) VALUES ('again')", []))
      })
    })
    assert_eq(after, "ran", msg=end.0)
    assert_eq(hct_who(db), "done after again", msg=end.0)
    db.close()
  }
}

///|
async test "a task cancelled while it holds the connection gives it back" {
  let db = hct_open()
  @async.with_task_group(group => {
    let holder = group.spawn(
      () => {
        hct_held(db, held => {
          hct_put(held, "done")
          @async.sleep(60_000)
        })
      },
      allow_failure=true,
    )
    @async.sleep(10)
    holder.cancel()
    assert_eq(hct_outcome(() => hct_put(db, "after")), "ran")
  })
  assert_eq(hct_who(db), "done after")
  db.close()
}

///|
async test "a connection that is not to be had in time is not held, and nothing has begun" {
  let db = hct_open()
  let tx = db.begin_transaction(ReadCommitted)
  let begun = Ref(false)
  assert_eq(
    hct_outcome(() => hct_held(db, _ => begun.val = true)),
    "busy, late",
  )
  assert_false(begun.val)
  db.commit(tx)
  assert_eq(hct_outcome(() => hct_held(db, _ => ())), "ran")
  db.close()
}

///|
async test "what is used at the wrong time while the connection is held is refused at once" {
  let db = hct_open()
  let kept : Ref[&@driver.DatabaseDriver?] = Ref(None)
  let said : Array[String] = []
  hct_held(db, held => {
    kept.val = Some(held)
    let kept_tx : Ref[&@driver.TransactionConn?] = Ref(None)
    hct_in_tx(held, tx => {
      kept_tx.val = Some(tx)
      // It would fall into the transaction.
      said.push(hct_outcome(() => hct_put(held, "no")))
      said.push(hct_outcome(() => ignore(hct_who(held))))
      said.push(
        hct_outcome(() => ignore(held.begin_transaction(ReadCommitted))),
      )
    })
    let tx = kept_tx.val.unwrap()
    said.push(hct_outcome(() => ignore(tx.query("SELECT 1", []))))
    said.push(hct_outcome(() => ignore(tx.execute("DELETE FROM t", []))))
    said.push(hct_outcome(() => tx.savepoint("s")))
    said.push(hct_outcome(() => held.commit(tx)))
    said.push(hct_outcome(() => held.rollback(tx)))
  })
  let held = kept.val.unwrap()
  said.push(hct_outcome(() => hct_put(held, "no")))
  said.push(hct_outcome(() => ignore(held.begin_transaction(ReadCommitted))))
  assert_eq(said, Array::make(10, "refused"))
  assert_eq(hct_who(db), "")
  db.close()
}

///|
async test "a driver closed while its connection is held answers whoever waits" {
  let db = hct_open()
  let answers : Array[String] = []
  @async.with_task_group(group => {
    group.spawn_bg(() => {
      let ended = hct_outcome(() => {
        hct_held(db, held => {
          @async.sleep(20)
          held.close()
        })
      })
      answers.push(ended)
    })
    @async.sleep(5)
    group.spawn_bg(() => answers.push(hct_outcome(() => hct_put(db, "late"))))
  })
  assert_eq(answers.length(), 2)
  assert_eq(answers[1], "closed")
}
