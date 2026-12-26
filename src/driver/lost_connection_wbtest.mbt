// The connection goes away while a statement is under way. The server had no time to say anything, so there is
// no SQLSTATE; it is a lost connection all the same, and not a statement the database has refused.

///|
/// The tests of a package run beside each other. Here one goes by which sockets there are, and one in
/// `pg_native_wbtest.mbt` by how many: they take turns.
let turn : @async.Mutex = @async.Mutex()

///|
async fn in_turn(f : async () -> Unit) -> Unit {
  turn.acquire()
  defer turn.release()
  f()
}

///|
/// Closes the connection of the transaction that is open under this driver, as a network that fails does.
#cfg(target="native")
fn cut(driver : PostgresDriver, before : Array[Int32]) -> Unit {
  ignore(driver)
  for fd in sockets(driver) {
    if !before.contains(fd) {
      ignore(c_shutdown(fd, 2))
    }
  }
}

///|
#cfg(target="native")
extern "C" fn c_shutdown(fd : Int32, how : Int32) -> Int32 = "shutdown"

///|
#cfg(target="native")
#borrow(address, length)
extern "C" fn c_getpeername(
  fd : Int32,
  address : FixedArray[Byte],
  length : FixedArray[Int32],
) -> Int32 = "getpeername"

///|
/// The sockets of this process that go to the server the driver goes to. The port stands in the same place of the
/// address on macOS and on Linux.
#cfg(target="native")
fn sockets(driver : PostgresDriver) -> Array[Int32] {
  let out = []
  for fd in 3..<1024 {
    let address = FixedArray::make(128, b'\x00')
    if c_getpeername(fd, address, [128]) == 0 {
      let port = address[2].to_int() * 256 + address[3].to_int()
      if driver.url().contains(":\{port}/") {
        out.push(fd)
      }
    }
  }
  out
}

///|
#cfg(target="js")
fn cut(driver : PostgresDriver, before : Array[Int32]) -> Unit {
  ignore(before)
  for _, slot in driver.active_txs {
    js_cut(slot.client)
  }
}

///|
#cfg(target="js")
fn sockets(_driver : PostgresDriver) -> Array[Int32] {
  []
}

///|
#cfg(target="js")
extern "js" fn js_cut(client : JsPgClient) -> Unit =
  #| (client) => { client.connection.stream.destroy(); }

///|
/// What the error says of what has happened.
fn kind(error : DriverError?) -> String {
  match error {
    Some(ConnectionFailed(_)) => "the connection"
    Some(QueryFailed(sqlstate=Some(code), ..)) => code
    Some(QueryFailed(sqlstate=None, ..)) => "a statement, and no SQLSTATE"
    Some(_) => "something else"
    None => "nothing"
  }
}

///|
async test "postgres: a connection that goes away while a statement is under way is told as lost" {
  in_turn(() => {
    with_isolated_pg_db("lost_under_way", max_connections=2, async fn(anchor) {
      let _ = DatabaseDriver::query(anchor, "SELECT 1", [])
      let before = sockets(anchor)
      let driver = PostgresDriver::open(anchor.url(), max_connections=1)
      let tx = DatabaseDriver::begin_transaction(driver, ReadCommitted)
      let mut told : DriverError? = None
      @async.with_task_group(async fn(group) {
        group.spawn_bg(async fn() {
          let _ = tx.query("SELECT pg_sleep(20)", []) catch {
            err => {
              told = Some(err)
              return
            }
          }
        })
        @async.sleep(200)
        cut(driver, before)
      })
      DatabaseDriver::rollback(driver, tx) catch {
        _ => ()
      }
      assert_eq(kind(told), "the connection")
      // The driver goes on with another one. A statement the database refuses is told as before.
      let refused : Ref[DriverError?] = Ref(None)
      let _ = DatabaseDriver::query(driver, "SELECT 1 / 0", []) catch {
        err => {
          refused.val = Some(err)
          []
        }
      }
      assert_eq(kind(refused.val), "22012")
      DatabaseDriver::close(driver)
    })
  })
}

///|
async test "postgres: a session somebody ends says so with its SQLSTATE" {
  in_turn(() => {
    with_isolated_pg_db("lost_ended", max_connections=2, async fn(anchor) {
      let mut told : DriverError? = None
      let _ = DatabaseDriver::query(
        anchor,
        "SELECT pg_terminate_backend(pg_backend_pid())",
        [],
      ) catch {
        err => {
          told = Some(err)
          []
        }
      }
      assert_eq(kind(told), "57P01")
    })
  })
}

///|
async test "postgres: a connection that goes away between two statements is told as lost" {
  in_turn(() => {
    with_isolated_pg_db("lost_between", max_connections=2, async fn(anchor) {
      let _ = DatabaseDriver::query(anchor, "SELECT 1", [])
      let before = sockets(anchor)
      let driver = PostgresDriver::open(anchor.url(), max_connections=1)
      for sql in ["SELECT 1", "COMMIT"] {
        let tx = DatabaseDriver::begin_transaction(driver, ReadCommitted)
        cut(driver, before)
        let mut told : DriverError? = None
        if sql == "COMMIT" {
          DatabaseDriver::commit(driver, tx) catch {
            err => told = Some(err)
          }
        } else {
          let _ = tx.query(sql, []) catch {
            err => {
              told = Some(err)
              []
            }
          }
          DatabaseDriver::rollback(driver, tx) catch {
            _ => ()
          }
        }
        assert_eq((sql, kind(told)), (sql, "the connection"))
      }
      DatabaseDriver::close(driver)
    })
  })
}

///|
test "what the server has said of a lost connection stands, and what Node.js calls it is no SQLSTATE" {
  let of = (code : String?) => {
    kind(Some(lost_with_connection(QueryFailed(sqlstate=code, message="m"))))
  }
  for code in [None, Some("ECONNRESET"), Some("EPIPE"), Some("")] {
    assert_eq((code, of(code)), (code, "the connection"))
  }
  for code in ["57P01", "08006", "XX000", "53300"] {
    assert_eq(of(Some(code)), code)
  }
  guard lost_with_connection(UniqueViolation(constraint=None, message="m"))
    is UniqueViolation(..) else {
    fail("a key that is taken is no lost connection")
  }
}
