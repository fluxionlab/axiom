///|
/// Rebuilding a table drops it, which would delete or refuse the rows that refer to it. SQLite
/// looks at no foreign key while `PRAGMA foreign_keys` is off, and passes over the pragma inside
/// a transaction without a word.
let foreign_keys_off_sql : String = "PRAGMA foreign_keys = OFF"

///|
let foreign_keys_on_sql : String = "PRAGMA foreign_keys = ON"

///|
let foreign_keys_sql : String = "PRAGMA foreign_keys"

///|
async fn foreign_keys_are_on(
  held : &@driver.DatabaseDriver,
) -> Bool raise @driver.DriverError {
  held.query(foreign_keys_sql, []) is [row, ..] &&
  row.get_at(0) is Some(@driver.SqlValue::Int(1L))
}

///|
/// Turns the foreign keys on again. Where they do not come on, the driver is closed: on a
/// connection that goes on without them, rows that refer to nothing would be accepted.
async fn turn_foreign_keys_on(
  held : &@driver.DatabaseDriver,
) -> Unit raise @driver.DriverError {
  let why = try {
    let _ = held.execute(foreign_keys_on_sql, [])
    if foreign_keys_are_on(held) {
      return
    }
    "they are still off"
  } catch {
    err => @debug.to_string(err)
  }
  held.close() catch {
    _ => ()
  }
  raise @driver.DriverError::QueryFailed(
    sqlstate=None,
    message="the foreign keys of this SQLite connection could not be turned on again, so its driver has been closed: \{why}",
  )
}

///|
/// Runs `f` with the foreign keys off, on a connection that `with_connection_held` keeps: another
/// task that wrote meanwhile would write without them. They are on again however `f` ends.
async fn[T] with_foreign_keys_off(
  held : &@driver.DatabaseDriver,
  f : async () -> T,
) -> T {
  errdefer @async.protect_from_cancel(async fn() {
    turn_foreign_keys_on(held) catch {
      _ => ()
    }
  })
  let _ = held.execute(foreign_keys_off_sql, [])
  if foreign_keys_are_on(held) {
    raise @driver.DriverError::QueryFailed(
      sqlstate=None,
      message="the foreign keys of this SQLite connection could not be turned off to rebuild a table",
    )
  }
  let result : Result[T, Error] = Ok(f()) catch { err => Err(err) }
  // That they do not come on is told also where `f` has failed.
  turn_foreign_keys_on(held)
  match result {
    Ok(value) => value
    Err(err) => raise err
  }
}
