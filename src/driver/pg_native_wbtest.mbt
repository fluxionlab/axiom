///|
extern "C" fn c_pg_count_open_fds() -> Int32 = "axiom_pg_count_open_fds"

///|
async test "whitebox native: zero fd leak across 30 rounds of open, concurrent queries, advisory locks, SQL errors, connect errors, cancellation, and close" {
  with_fd_inspection_turn(() => {
    let _ : Unit = with_isolated_pg_db("fd_leak_native", max_connections=2, async fn(
      anchor_pg,
    ) {
      let db_url = anchor_pg.url()

      // Warmup round to initialize lazy kernel reactor (kqueue/epoll + control pipe)
      // and runtime event-loop state before capturing the exact FD baseline.
      {
        let warm = PostgresDriver::open(db_url, max_connections=2)
        let warm_db : &DatabaseDriver = warm
        let _ = warm_db.query("SELECT pg_sleep(0.005), 1 AS v", [])
        match warm_db.try_acquire_advisory_lock(991001L) {
          Some(lock) => lock.release()
          None => assert_true(false)
        }
        warm_db.close()
      }

      let baseline_fds = c_pg_count_open_fds()
      let rounds = 30
      for round = 0; round < rounds; round = round + 1 {
        let pg = PostgresDriver::open(db_url, max_connections=2)
        let db : &DatabaseDriver = pg

        // Exercise concurrent pool connections and kernel reactor event wait path.
        @async.with_task_group(fn(group) {
          for q = 0; q < 4; q = q + 1 {
            let qid = (round * 10 + q).to_int64()
            group.spawn_bg(async fn() {
              let rows = db.query("SELECT pg_sleep(0.005), $1::bigint AS qid", [
                SqlValue::Int(qid),
              ])
              assert_eq(rows.length(), 1)
              assert_eq(rows[0].get("qid"), Some(SqlValue::Int(qid)))
            })
          }
        })

        // Exercise out-of-pool advisory lock acquire, contention rejection, and release.
        let lock_key = 880000L + round.to_int64()
        let held = db.try_acquire_advisory_lock(lock_key)
        match held {
          Some(lock) => {
            assert_true(lock.is_held())
            let second = db.try_acquire_advisory_lock(lock_key)
            assert_true(second is None)
            lock.release()
            assert_false(lock.is_held())
          }
          None => assert_true(false)
        }

        // Trigger intentional SQL error and confirm connection remains healthy.
        let mut saw_sql_err = false
        try {
          let _ = db.query("SELECT 1 / 0", [])
        } catch {
          DriverError::QueryFailed(sqlstate=Some("22012"), ..) =>
            saw_sql_err = true
          _ => ()
        }
        assert_true(saw_sql_err)

        let check_rows = db.query("SELECT 77 AS ok", [])
        assert_eq(check_rows[0].get("ok"), Some(SqlValue::Int(77L)))

        // Trigger failed connection attempt to verify failed handshake leaks zero fds.
        let mut saw_conn_err = false
        try {
          let _ = PostgresDriver::open(
            "postgresql://axiom:axiom@127.0.0.1:1/axiom_default",
            max_connections=1,
          )
        } catch {
          DriverError::ConnectionFailed(_) => saw_conn_err = true
          _ => ()
        }
        assert_true(saw_conn_err)

        db.close()
      }

      let after_rounds_fds = c_pg_count_open_fds()
      assert_eq(after_rounds_fds, baseline_fds)

      // Phase 2: Cancelling an in-flight pg_sleep query disarms kernel reactor,
      // destroys the broken slot, wakes queued pool waiters via Cond, and leaks zero fds.
      for cancel_round = 0; cancel_round < 5; cancel_round = cancel_round + 1 {
        let pg = PostgresDriver::open(db_url, max_connections=1)
        let db : &DatabaseDriver = pg

        let mut timed_out = false
        let mut queued_ok = false
        @async.with_task_group(fn(group) {
          group.spawn_bg(async fn() {
            @async.with_timeout(25, async fn() {
              let _ = db.query("SELECT pg_sleep(2.0)", [])
            }) catch {
              _ => timed_out = true
            }
          })
          group.spawn_bg(async fn() {
            @async.sleep(10)
            let rows = db.query("SELECT 123 AS recovered", [])
            if rows.length() == 1 &&
              rows[0].get("recovered") == Some(SqlValue::Int(123L)) {
              queued_ok = true
            }
          })
        })

        assert_true(timed_out)
        assert_true(queued_ok)
        assert_eq(pg.in_flight_count(), 0)
        db.close()
      }

      let after_cancel_fds = c_pg_count_open_fds()
      assert_eq(after_cancel_fds, baseline_fds)
    })
  })
}

///|
#borrow(fds)
extern "C" fn c_socketpair(
  domain : Int32,
  kind : Int32,
  protocol : Int32,
  fds : FixedArray[Int32],
) -> Int32 = "socketpair"

///|
extern "C" fn c_dup2(from : Int32, to : Int32) -> Int32 = "dup2"

///|
extern "C" fn c_close_fd(fd : Int32) -> Int32 = "close"

///|
#borrow(fd)
extern "C" fn c_close_raw_fd(fd : @types.Fd) -> Int32 = "close"

///|
#borrow(fds)
extern "C" fn c_pipe(fds : FixedArray[Int32]) -> Int32 = "pipe"

///|
extern "C" fn c_dup(fd : Int32) -> Int32 = "dup"

///|
#borrow(bytes)
extern "C" fn c_write_fd(fd : Int32, bytes : Bytes, n : UInt64) -> Int64 = "write"

///|
async test "postgres native: malformed wire frame synchronization loss is classified as ConnectionFailed" {
  with_fd_inspection_turn(() => {
    with_isolated_pg_db("lost_in_step", max_connections=2, async fn(anchor) {
      let _ = DatabaseDriver::query(anchor, "SELECT 1", [])
      let before = pg_peer_sockets(anchor)
      let driver = PostgresDriver::open(anchor.url(), max_connections=1)
      let tx = DatabaseDriver::begin_transaction(driver, ReadCommitted)
      guard pg_peer_sockets(driver).filter(fd => !before.contains(fd)) is [fd] else {
        fail("expected exactly one dedicated PostgreSQL connection socket")
      }
      let pair : FixedArray[Int32] = [0, 0]
      assert_eq(c_socketpair(1, 1, 0, pair), 0)
      assert_eq(c_write_fd(pair[1], b"T\x00\x00\x00\x01", 5UL), 5L)
      assert_eq(c_dup2(pair[0], fd), fd)
      ignore(c_close_fd(pair[0]))
      let mut observed : DriverError? = None
      let _ = tx.query("SELECT 1", []) catch {
        err => {
          observed = Some(err)
          []
        }
      }
      assert_eq(error_tag(observed), "connection_lost")
      guard observed is Some(ConnectionFailed(message)) &&
        message.contains("synchronization") else {
        fail("unexpected wire synchronization error: \{error_tag(observed)}")
      }
      DatabaseDriver::rollback(driver, tx) catch {
        _ => ()
      }
      DatabaseDriver::close(driver)
      ignore(c_close_fd(pair[1]))
    })
  })
}

///|
async test "hardening e02: RawFd registration failure after connect_start leaks zero fds" {
  with_fd_inspection_turn(() => {
    with_isolated_pg_db("e02_notify_fd_fail", max_connections=2, async fn(
      anchor,
    ) {
      let db_url = anchor.url()
      // Warmup lazy kernel reactor and runtime event-loop state before baseline.
      let warm = connect_pg_nonblocking(db_url, None)
      destroy_pg_slot(warm, false)

      let baseline_fds = c_pg_count_open_fds()

      // 1a. Direct C-FFI connect_start + finish without take closes notify_read_fd on conn.
      let conn0 = c_pg_connect_start(@utf8.encode(db_url))
      assert_eq(c_pg_has_conn(conn0), 1)
      c_pg_finish(conn0)
      assert_eq(c_pg_count_open_fds(), baseline_fds)

      // 1b. Direct C-FFI atomic take transfers ownership once and clears c->notify_read_fd = -1.
      let conn = c_pg_connect_start(@utf8.encode(db_url))
      assert_eq(c_pg_has_conn(conn), 1)
      let notify_raw_fd = c_pg_take_notify_read_fd(conn)
      assert_eq(c_pg_fd_is_valid(notify_raw_fd), 1)
      let second_take = c_pg_take_notify_read_fd(conn)
      assert_eq(c_pg_fd_is_valid(second_take), 0)
      assert_eq(c_close_raw_fd(notify_raw_fd), 0)
      c_pg_finish(conn)
      assert_eq(c_pg_count_open_fds(), baseline_fds)

      // 2. Full `connect_pg_nonblocking_with_fd_ctor` path with injected RawFd failure
      //    (obeying `@raw_fd.RawFd` ownership transfer by closing `raw_fd` on error)
      //    across 5 rounds must return ConnectionFailed and leak zero fds.
      for _round = 0; _round < 5; _round = _round + 1 {
        let mut saw_err = false
        try {
          let slot = connect_pg_nonblocking_with_fd_ctor(db_url, None, raw_fd => {
            ignore(c_close_raw_fd(raw_fd))
            raise DriverError::ConnectionFailed("injected RawFd failure")
          })
          destroy_pg_slot(slot, false)
        } catch {
          DriverError::ConnectionFailed(msg) => {
            assert_true(
              msg.contains("failed to register PostgreSQL notification fd"),
            )
            saw_err = true
          }
          _ => ()
        }
        assert_true(saw_err)
      }
      let after_fds = c_pg_count_open_fds()
      assert_eq(
        after_fds,
        baseline_fds,
        msg="RawFd registration failure leaked notify_read_fd (baseline=\{baseline_fds}, after=\{after_fds})",
      )
    })
  })
}

///|
async test "phase3 r2-d02: notify_read_fd single ownership transfer prevents double-close of reused pipe fd and shields cancellation" {
  with_fd_inspection_turn(() => {
    with_isolated_pg_db("r2_d02_notify_fd", max_connections=2, async fn(
      anchor,
    ) {
      let db_url = anchor.url()
      // Warmup lazy kernel reactor and runtime event-loop state before baseline.
      let warm = connect_pg_nonblocking(db_url, None)
      destroy_pg_slot(warm, false)
      let baseline_fds = c_pg_count_open_fds()

      // 1. Double-close proof with real OS pipe reusing the exact closed notify_read_fd number.
      //    Simulates `@raw_fd.RawFd` / `IoHandle::from_fd` failing after its internal
      //    `errdefer close(fd)` already closed `raw_fd`: `errdefer c_pg_finish(conn)` must NOT
      //    close that fd number a second time and kill the newly allocated canary pipe.
      for _round = 0; _round < 5; _round = _round + 1 {
        let canary_pipe : FixedArray[Int32] = [-1, -1]
        defer {
          if canary_pipe[0] >= 0 {
            ignore(c_close_fd(canary_pipe[0]))
          }
          if canary_pipe[1] >= 0 {
            ignore(c_close_fd(canary_pipe[1]))
          }
        }
        let mut saw_err = false
        try {
          let slot = connect_pg_nonblocking_with_fd_ctor(db_url, None, raw_fd => {
            assert_eq(c_close_raw_fd(raw_fd), 0)
            assert_eq(c_pipe(canary_pipe), 0)
            raise DriverError::ConnectionFailed(
              "simulated IoHandle::from_fd failure after closing fd",
            )
          })
          destroy_pg_slot(slot, false)
        } catch {
          DriverError::ConnectionFailed(msg) => {
            assert_true(
              msg.contains("failed to register PostgreSQL notification fd"),
            )
            saw_err = true
          }
          _ => ()
        }
        assert_true(saw_err)
        // If `c_pg_finish` double-closed `notify_read_fd`, `canary_pipe[0]` (which reused that
        // fd number) is now EBADF and `dup(canary_pipe[0])` returns -1.
        let dup_fd = c_dup(canary_pipe[0])
        assert_true(
          dup_fd >= 0,
          msg="errdefer c_pg_finish double-closed notify_read_fd and killed unrelated reused pipe fd",
        )
        assert_eq(c_close_fd(dup_fd), 0)
        assert_eq(c_write_fd(canary_pipe[1], b"ok", 2UL), 2L)
        let r0 = c_close_fd(canary_pipe[0])
        canary_pipe[0] = -1
        assert_eq(r0, 0)
        let r1 = c_close_fd(canary_pipe[1])
        canary_pipe[1] = -1
        assert_eq(r1, 0)
      }
      assert_eq(
        c_pg_count_open_fds(),
        baseline_fds,
        msg="double-close regression rounds must leave zero leaked fds",
      )

      // 2. Cancellation shield proof: external cancellation arriving during `wrap_fd`'s async
      //    `kind_of_fd` window must be deferred by `@async.protect_from_cancel` so `RawFd`
      //    ownership transfer completes cleanly and `errdefer destroy_pg_slot` closes it with 0 leak.
      for _round = 0; _round < 3; _round = _round + 1 {
        let wrap_completed : Ref[Bool] = Ref(false)
        let mut timed_out = false
        @async.with_timeout(10, async fn() {
          let slot = connect_pg_nonblocking_with_fd_ctor(db_url, None, async fn(
            raw_fd,
          ) {
            @async.sleep(35)
            let wrapped = @raw_fd.RawFd(raw_fd)
            wrap_completed.val = true
            wrapped
          })
          destroy_pg_slot(slot, false)
        }) catch {
          _ => timed_out = true
        }
        assert_true(
          timed_out,
          msg="outer connect call should still honor timeout after shield",
        )
        assert_true(
          wrap_completed.val,
          msg="take_notify_read_fd + wrap_fd must be protected from cancellation during kind_of_fd",
        )
      }
      assert_eq(
        c_pg_count_open_fds(),
        baseline_fds,
        msg="cancelled connect during wrap_fd must leak zero fds",
      )
    })
  })
}
