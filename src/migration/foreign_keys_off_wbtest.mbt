// A table is rebuilt with the foreign keys off. They come on again however that ends; a connection
// on which they do not is not left to be used.

///|
/// How the rebuild ends.
priv enum FkoEnd {
  Returns
  Raises
  Cancelled
}

///|
/// What the rebuild came to, and what the driver is like after it.
async fn fko_run(end : FkoEnd, left_open~ : Bool) -> (String, String) {
  let db : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let rebuild = held => {
    with_foreign_keys_off(held, () => {
      assert_false(foreign_keys_are_on(held))
      if left_open {
        // In a transaction SQLite passes over the pragma that turns them on.
        let _ = held.execute("BEGIN", [])
      }
      match end {
        Returns => ()
        Raises => fail("the rebuild failed")
        Cancelled => @async.sleep(60_000)
      }
    })
  }
  let run = () => @driver.with_connection_held(@kernel.Cap::mint(), db, rebuild)
  let ended = try {
    if end is Cancelled {
      if @async.with_timeout_opt(10, run) is None {
        "cancelled"
      } else {
        "returned"
      }
    } else {
      run()
      "returned"
    }
  } catch {
    err =>
      if @debug.to_string(err).contains("could not be turned on again") {
        "told that they are off"
      } else {
        "raised"
      }
  }
  let after = try {
    if foreign_keys_are_on(db) {
      "on"
    } else {
      "off"
    }
  } catch {
    @driver.DriverError::Closed => "closed"
    err => @debug.to_string(err)
  }
  db.close()
  (ended, after)
}

///|
async test "the foreign keys are on again however the rebuild of a table ends" {
  assert_eq(fko_run(Returns, left_open=false), ("returned", "on"))
  assert_eq(fko_run(Raises, left_open=false), ("raised", "on"))
  assert_eq(fko_run(Cancelled, left_open=false), ("cancelled", "on"))
}

///|
async test "a driver whose foreign keys do not come on again is closed, and that is told" {
  let told = ("told that they are off", "closed")
  assert_eq(fko_run(Returns, left_open=true), told)
  assert_eq(fko_run(Raises, left_open=true), told)
  // A task that is cancelled is told nothing; whoever uses the driver next is.
  assert_eq(fko_run(Cancelled, left_open=true), ("cancelled", "closed"))
}
