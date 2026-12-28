// Verifies that dropped PostgreSQL connections (in-flight, idle between statements, or
// during COMMIT) are classified as ConnectionFailed / lost_connection / IndeterminateCommit,
// while server-sent SQLSTATEs (such as 57P01 or 22012) are preserved accurately.

///|
/// Coordinates tests that inspect process-wide socket FDs so concurrent tests do not
/// interfere with each other's FD snapshots.
let fd_inspection_turn : @async.Mutex = @async.Mutex()

///|
async fn with_fd_inspection_turn(f : async () -> Unit) -> Unit {
  fd_inspection_turn.acquire()
  defer fd_inspection_turn.release()
  f()
}

///|
#cfg(target="native")
fn force_close_tx_socket(
  driver : PostgresDriver,
  before : Array[Int32],
) -> Unit {
  ignore(driver)
  for fd in pg_peer_sockets(driver) {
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
#cfg(target="native")
fn pg_peer_sockets(driver : PostgresDriver) -> Array[Int32] {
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
fn force_close_tx_socket(
  driver : PostgresDriver,
  before : Array[Int32],
) -> Unit {
  ignore(before)
  for _, slot in driver.active_txs {
    js_destroy_client_stream(slot.client)
  }
}

///|
#cfg(target="js")
fn pg_peer_sockets(_driver : PostgresDriver) -> Array[Int32] {
  []
}

///|
#cfg(target="js")
extern "js" fn js_destroy_client_stream(client : JsPgClient) -> Unit =
  #| (client) => { client.connection.stream.destroy(); }

///|
fn error_tag(error : DriverError?) -> String {
  match error {
    Some(ConnectionFailed(_)) => "connection_lost"
    Some(QueryFailed(sqlstate=Some(code), ..)) => code
    Some(QueryFailed(sqlstate=None, ..)) => "query_failed_no_sqlstate"
    Some(_) => "other_error"
    None => "none"
  }
}

///|
async test "postgres: dropped connection during in-flight query is classified as lost" {
  with_fd_inspection_turn(() => {
    with_isolated_pg_db("lost_under_way", max_connections=2, async fn(anchor) {
      let _ = DatabaseDriver::query(anchor, "SELECT 1", [])
      let before = pg_peer_sockets(anchor)
      let driver = PostgresDriver::open(anchor.url(), max_connections=1)
      let tx = DatabaseDriver::begin_transaction(driver, ReadCommitted)
      let mut observed : DriverError? = None
      @async.with_task_group(async fn(group) {
        group.spawn_bg(async fn() {
          let _ = tx.query("SELECT pg_sleep(20)", []) catch {
            err => {
              observed = Some(err)
              return
            }
          }
        })
        @async.sleep(200)
        force_close_tx_socket(driver, before)
      })
      DatabaseDriver::rollback(driver, tx) catch {
        _ => ()
      }
      assert_eq(error_tag(observed), "connection_lost")
      guard observed is Some(err) else { fail("expected connection error") }
      assert_true(err.lost_connection())
      assert_eq(err.classify(), DriverFailureKind::ConnectionLost)
      assert_eq(
        err.classify(during_commit=true),
        DriverFailureKind::IndeterminateCommit,
      )
      // Pool recovers with a fresh connection and preserves SQL errors.
      let refused : Ref[DriverError?] = Ref(None)
      let _ = DatabaseDriver::query(driver, "SELECT 1 / 0", []) catch {
        err => {
          refused.val = Some(err)
          []
        }
      }
      assert_eq(error_tag(refused.val), "22012")
      DatabaseDriver::close(driver)
    })
  })
}

///|
async test "postgres: server-terminated session preserves 57P01 and lost_connection" {
  with_fd_inspection_turn(() => {
    with_isolated_pg_db("lost_ended", max_connections=2, async fn(anchor) {
      let mut observed : DriverError? = None
      let _ = DatabaseDriver::query(
        anchor,
        "SELECT pg_terminate_backend(pg_backend_pid())",
        [],
      ) catch {
        err => {
          observed = Some(err)
          []
        }
      }
      assert_eq(error_tag(observed), "57P01")
      guard observed is Some(err) else { fail("expected 57P01 error") }
      assert_true(err.lost_connection())
      assert_eq(err.classify(), DriverFailureKind::ConnectionLost)
      assert_eq(
        err.classify(during_commit=true),
        DriverFailureKind::IndeterminateCommit,
      )
    })
  })
}

///|
async test "postgres: dropped connection between statements and on COMMIT is classified as lost" {
  with_fd_inspection_turn(() => {
    with_isolated_pg_db("lost_between", max_connections=2, async fn(anchor) {
      let _ = DatabaseDriver::query(anchor, "SELECT 1", [])
      let before = pg_peer_sockets(anchor)
      let driver = PostgresDriver::open(anchor.url(), max_connections=1)
      for sql in ["SELECT 1", "COMMIT"] {
        let tx = DatabaseDriver::begin_transaction(driver, ReadCommitted)
        force_close_tx_socket(driver, before)
        let mut observed : DriverError? = None
        if sql == "COMMIT" {
          DatabaseDriver::commit(driver, tx) catch {
            err => observed = Some(err)
          }
        } else {
          let _ = tx.query(sql, []) catch {
            err => {
              observed = Some(err)
              []
            }
          }
          DatabaseDriver::rollback(driver, tx) catch {
            _ => ()
          }
        }
        assert_eq((sql, error_tag(observed)), (sql, "connection_lost"))
        guard observed is Some(err) else { fail("expected error") }
        assert_eq(
          err.classify(during_commit=sql == "COMMIT"),
          if sql == "COMMIT" {
            DriverFailureKind::IndeterminateCommit
          } else {
            DriverFailureKind::ConnectionLost
          },
        )
      }
      DatabaseDriver::close(driver)
    })
  })
}

///|
test "lost_with_connection preserves valid SQLSTATEs and maps POSIX error codes to ConnectionFailed" {
  let tag_of = (code : String?) => {
    error_tag(
      Some(lost_with_connection(QueryFailed(sqlstate=code, message="m"))),
    )
  }
  for code in [None, Some("ECONNRESET"), Some("EPIPE"), Some("")] {
    assert_eq((code, tag_of(code)), (code, "connection_lost"))
  }
  for code in ["57P01", "08006", "XX000", "53300"] {
    assert_eq(tag_of(Some(code)), code)
  }
  guard lost_with_connection(UniqueViolation(constraint=None, message="m"))
    is UniqueViolation(..) else {
    fail("unique violation must not be reclassified as ConnectionFailed")
  }
}
