///|
/// Dedicated system table holding SQLite persistent migration lease rows.
pub let migration_lock_table_name : String = "_MigrationLock_"

///|
/// Deterministic global 64-bit advisory lock key protecting online schema migrations
/// (`ASCII "AXIOM_MI"` = `0x4158_494F_4D5F_4D49`). On PostgreSQL it is that of an application in the
/// schema `public`; one in another schema has a key made of this one and the name of its schema.
pub let migration_advisory_lock_key : Int64 = 4708594013561376073L

///|
/// Default SQLite migration lease TTL in milliseconds (30 seconds).
pub let default_migration_lock_lease_ttl_ms : Int64 = 30000L

///|
/// Monotonic counter used to construct unique lock owner IDs when none is explicitly provided.
let migration_lock_owner_seq : Ref[Int64] = Ref(0L)

///|
/// Persisted lease row in `_MigrationLock_` (used by SQLite's dual-layer migration lock).
#derive(Eq, Debug)
pub(all) struct MigrationLockLease {
  lock_key : Int64
  owner_id : String
  acquired_at : Int64
  heartbeat_at : Int64
  expires_at : Int64
}

///|
fn compile_migration_lock_table_ddl(dialect : @driver.Dialect) -> String {
  let ts_ty = match dialect {
    @driver.Dialect::Sqlite => "INTEGER"
    @driver.Dialect::Postgres => "BIGINT"
  }
  let text = @storage.text_column_type(dialect)
  "CREATE TABLE IF NOT EXISTS " +
  dialect.quote_identifier(migration_lock_table_name) +
  " (" +
  dialect.quote_identifier("lock_key") +
  " " +
  ts_ty +
  " PRIMARY KEY, " +
  dialect.quote_identifier("owner_id") +
  " \{text} NOT NULL, " +
  dialect.quote_identifier("acquired_at") +
  " " +
  ts_ty +
  " NOT NULL, " +
  dialect.quote_identifier("heartbeat_at") +
  " " +
  ts_ty +
  " NOT NULL, " +
  dialect.quote_identifier("expires_at") +
  " " +
  ts_ty +
  " NOT NULL)"
}

///|
fn decode_migration_lock_lease_row(
  row : @driver.SqlRow,
) -> MigrationLockLease raise MigrationError {
  let lock_key = match row.get("lock_key") {
    Some(v) => sql_value_to_int64(v)
    None =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationLock_ row missing lock_key",
      )
  }
  let owner_id = match row.get("owner_id") {
    Some(@driver.SqlValue::Text(s)) => s
    _ =>
      raise MigrationError::ManifestCorrupted(
        message="_MigrationLock_ row missing owner_id",
      )
  }
  let acquired_at = match row.get("acquired_at") {
    Some(v) => sql_value_to_int64(v)
    None => 0L
  }
  let heartbeat_at = match row.get("heartbeat_at") {
    Some(v) => sql_value_to_int64(v)
    None => 0L
  }
  let expires_at = match row.get("expires_at") {
    Some(v) => sql_value_to_int64(v)
    None => 0L
  }
  { lock_key, owner_id, acquired_at, heartbeat_at, expires_at, }
}

///|
/// Loads the currently persisted `_MigrationLock_` lease row for `lock_key`, if the table
/// and row exist.
pub async fn load_migration_lock_lease(
  driver : &@driver.DatabaseDriver,
  lock_key~ : Int64 = migration_advisory_lock_key,
) -> MigrationLockLease? raise MigrationError {
  let catalog = introspect_database_catalog(driver)
  if !catalog.tables.contains(migration_lock_table_name) {
    return None
  }
  let d = driver.dialect()
  let sql = "SELECT " +
    d.quote_identifier("lock_key") +
    ", " +
    d.quote_identifier("owner_id") +
    ", " +
    d.quote_identifier("acquired_at") +
    ", " +
    d.quote_identifier("heartbeat_at") +
    ", " +
    d.quote_identifier("expires_at") +
    " FROM " +
    d.quote_identifier(migration_lock_table_name) +
    " WHERE " +
    d.quote_identifier("lock_key") +
    " = " +
    d.placeholder(1)
  let rows = driver.query(sql, [@driver.SqlValue::Int(lock_key)]) catch {
    err => raise MigrationError::Driver(err)
  }
  if rows.length() == 0 {
    None
  } else {
    Some(decode_migration_lock_lease_row(rows[0]))
  }
}

///|
/// Who has the lease, and the same with the time it expires for a message. Best effort: it goes
/// with an error that is raised anyway.
async fn query_sqlite_lock_holder(
  driver : &@driver.DatabaseDriver,
  lock_key : Int64,
) -> (String?, String) noraise {
  let d = @driver.Dialect::Sqlite
  let sql = "SELECT " +
    d.quote_identifier("owner_id") +
    ", " +
    d.quote_identifier("expires_at") +
    " FROM " +
    d.quote_identifier(migration_lock_table_name) +
    " WHERE " +
    d.quote_identifier("lock_key") +
    " = " +
    d.placeholder(1)
  let rows = driver.query(sql, [@driver.SqlValue::Int(lock_key)]) catch {
    _ => return (None, "")
  }
  match rows {
    [row, ..] =>
      match (row.get("owner_id"), row.get("expires_at")) {
        (Some(Text(owner)), Some(Int(expires_at))) =>
          (Some(owner), " (holder='\{owner}', lease expires at \{expires_at})")
        _ => (None, "")
      }
    [] => (None, "")
  }
}

///|
/// Active session-pinned concurrency guard for `MigrationEngine::migrate`.
/// - PostgreSQL: owns a session-pinned `&@driver.AdvisoryLockHandle` (`pg_try_advisory_lock`).
/// - SQLite: owns both the in-process `&@driver.AdvisoryLockHandle` and a fenced TTL lease row
///   in `_MigrationLock_`.
priv struct MigrationLockGuard {
  dialect : @driver.Dialect
  lock_key : Int64
  owner_id : String
  lease_ttl_ms : Int64
  advisory_handle : &@driver.AdvisoryLockHandle
  /// On PostgreSQL, the server process of the session that has the lock.
  session : Int64?
  mut released : Bool
}

///|
fn resolve_migration_lock_owner_id(
  now_ms : Int64,
  owner_id : String?,
) -> String raise MigrationError {
  match owner_id {
    Some(custom) =>
      if custom.length() == 0 {
        raise MigrationError::InvalidSetupOptions(
          message="Migration lock_owner_id must be a non-empty string when provided.",
        )
      } else {
        custom
      }
    None => {
      migration_lock_owner_seq.val = migration_lock_owner_seq.val + 1L
      "mig-" +
      now_ms.to_string() +
      "-" +
      migration_lock_owner_seq.val.to_string()
    }
  }
}

///|
/// Acquires the dialect-appropriate session-pinned migration mutex:
/// - PostgreSQL: dedicated connection `pg_try_advisory_lock(lock_key)`.
/// - SQLite: Layer 1 in-process `try_acquire_advisory_lock(lock_key)` followed by Layer 2
///   atomic claim on `_MigrationLock_` (succeeding iff absent or `expires_at <= now_ms`);
///   on Layer 2 contention or error, Layer 1 is immediately released before raising.
///
/// The lease is by the time of the machine, here and in `heartbeat`, and never by the
/// `Clock` of the application, which may stand still: another process has to see when
/// this one has stopped. Only tests give `now_ms`.
async fn acquire_migration_lock(
  driver : &@driver.DatabaseDriver,
  now_ms~ : Int64 = @driver.current_time_ms(),
  lock_key~ : Int64 = migration_advisory_lock_key,
  lease_ttl_ms~ : Int64 = default_migration_lock_lease_ttl_ms,
  owner_id~ : String? = None,
) -> MigrationLockGuard raise MigrationError {
  if lease_ttl_ms <= 0L {
    raise MigrationError::InvalidSetupOptions(
      message="Migration lock_lease_ttl_ms must be > 0 (got " +
        lease_ttl_ms.to_string() +
        ").",
    )
  }
  let resolved_owner_id = resolve_migration_lock_owner_id(now_ms, owner_id)
  let dialect = driver.dialect()
  match dialect {
    @driver.Dialect::Postgres => {
      let lock_key = @own_schema.own_lock_key(
        (sql, params) => driver.query(sql, params),
        lock_key,
      ) catch {
        err => raise MigrationError::Driver(err)
      }
      let handle_opt = driver.try_acquire_advisory_lock(lock_key) catch {
        err => raise MigrationError::Driver(err)
      }
      match handle_opt {
        Some(advisory_handle) => {
          let holder = postgres_lock_holder(
            (sql, params) => driver.query(sql, params),
            lock_key,
          ) catch {
            err => {
              advisory_handle.release() catch {
                _ => ()
              }
              raise MigrationError::Driver(err)
            }
          }
          {
            dialect,
            lock_key,
            owner_id: resolved_owner_id,
            lease_ttl_ms,
            advisory_handle,
            session: holder.map(holder => holder.0),
            released: false,
          }
        }
        None => {
          // It has no time at which it expires: it is held until that session ends.
          let suffix = match
            (postgres_lock_holder(
              (sql, params) => driver.query(sql, params),
              lock_key,
            ) catch {
              _ => None
            }) {
            Some((process, "")) =>
              " (the server process \{process}, until its session ends)"
            Some((process, name)) =>
              " (the server process \{process} of '\{name}', until its session ends)"
            None => ""
          }
          raise MigrationError::MigrationLockBusy(
            lock_key~,
            holder_id=None,
            message="Migration advisory lock (key=" +
              lock_key.to_string() +
              ") is currently held by another active PostgreSQL session" +
              suffix +
              ".",
          )
        }
      }
    }
    @driver.Dialect::Sqlite => {
      // Layer 1: in-process SQLite driver advisory lock
      let handle_opt = driver.try_acquire_advisory_lock(lock_key) catch {
        err => raise MigrationError::Driver(err)
      }
      let advisory_handle = match handle_opt {
        Some(h) => h
        None => {
          let (holder_id, holder_suffix) = query_sqlite_lock_holder(
            driver, lock_key,
          )
          raise MigrationError::MigrationLockBusy(
            lock_key~,
            holder_id~,
            message="Migration advisory lock (key=" +
              lock_key.to_string() +
              ") is currently held by another active SQLite migration" +
              holder_suffix +
              ".",
          )
        }
      }
      // Guarantee Layer 1 is never leaked if Layer 2 fails or contends
      errdefer (@async.protect_from_cancel(async fn() {
        advisory_handle.release() catch {
          _ => ()
        }
      }) catch {
        _ => ()
      })

      // Layer 2: persistent `_MigrationLock_` atomic TTL lease claim
      let _ = driver.execute(compile_migration_lock_table_ddl(dialect), []) catch {
        err => raise MigrationError::Driver(err)
      }
      let expires_at = now_ms + lease_ttl_ms
      let q_tbl = dialect.quote_identifier(migration_lock_table_name)
      let q_key = dialect.quote_identifier("lock_key")
      let q_owner = dialect.quote_identifier("owner_id")
      let q_acq = dialect.quote_identifier("acquired_at")
      let q_hb = dialect.quote_identifier("heartbeat_at")
      let q_exp = dialect.quote_identifier("expires_at")
      let upsert_sql = "INSERT INTO " +
        q_tbl +
        " (" +
        q_key +
        ", " +
        q_owner +
        ", " +
        q_acq +
        ", " +
        q_hb +
        ", " +
        q_exp +
        ") VALUES (" +
        dialect.placeholder(1) +
        ", " +
        dialect.placeholder(2) +
        ", " +
        dialect.placeholder(3) +
        ", " +
        dialect.placeholder(4) +
        ", " +
        dialect.placeholder(5) +
        ") ON CONFLICT(" +
        q_key +
        ") DO UPDATE SET " +
        q_owner +
        " = excluded." +
        q_owner +
        ", " +
        q_acq +
        " = excluded." +
        q_acq +
        ", " +
        q_hb +
        " = excluded." +
        q_hb +
        ", " +
        q_exp +
        " = excluded." +
        q_exp +
        " WHERE " +
        q_tbl +
        "." +
        q_exp +
        " <= " +
        dialect.placeholder(6)
      let res = driver.execute(upsert_sql, [
        @driver.SqlValue::Int(lock_key),
        @driver.SqlValue::Text(resolved_owner_id),
        @driver.SqlValue::Int(now_ms),
        @driver.SqlValue::Int(now_ms),
        @driver.SqlValue::Int(expires_at),
        @driver.SqlValue::Int(now_ms),
      ]) catch {
        err => raise MigrationError::Driver(err)
      }
      if res.rows_affected == 0L {
        let (holder_id, holder_suffix) = query_sqlite_lock_holder(
          driver, lock_key,
        )
        raise MigrationError::MigrationLockBusy(
          lock_key~,
          holder_id~,
          message="SQLite migration lease (key=" +
            lock_key.to_string() +
            ") is currently held and unexpired" +
            holder_suffix +
            ".",
        )
      }
      // The one row this statement writes is ours: that it wrote it is all there is to know.
      {
        dialect,
        lock_key,
        owner_id: resolved_owner_id,
        lease_ttl_ms,
        advisory_handle,
        session: None,
        released: false,
      }
    }
  }
}

///|
/// Refreshes the active migration lock lease heartbeat (fenced by `owner_id` on SQLite;
/// verifies session-lock liveness on PostgreSQL).
async fn MigrationLockGuard::heartbeat(
  self : MigrationLockGuard,
  driver : &@driver.DatabaseDriver,
  now_ms~ : Int64 = @driver.current_time_ms(),
) -> Unit raise MigrationError {
  if self.released {
    return
  }
  match self.dialect {
    @driver.Dialect::Postgres =>
      if !self.advisory_handle.is_held() {
        raise MigrationError::MigrationLockBusy(
          lock_key=self.lock_key,
          holder_id=None,
          message="PostgreSQL migration session advisory lock (key=" +
            self.lock_key.to_string() +
            ") was lost during migration.",
        )
      }
    @driver.Dialect::Sqlite => {
      let d = @driver.Dialect::Sqlite
      let new_expires_at = now_ms + self.lease_ttl_ms
      let sql = "UPDATE " +
        d.quote_identifier(migration_lock_table_name) +
        " SET " +
        d.quote_identifier("heartbeat_at") +
        " = " +
        d.placeholder(1) +
        ", " +
        d.quote_identifier("expires_at") +
        " = " +
        d.placeholder(2) +
        " WHERE " +
        d.quote_identifier("lock_key") +
        " = " +
        d.placeholder(3) +
        " AND " +
        d.quote_identifier("owner_id") +
        " = " +
        d.placeholder(4)
      let res = driver.execute(sql, [
        @driver.SqlValue::Int(now_ms),
        @driver.SqlValue::Int(new_expires_at),
        @driver.SqlValue::Int(self.lock_key),
        @driver.SqlValue::Text(self.owner_id),
      ]) catch {
        err => raise MigrationError::Driver(err)
      }
      if res.rows_affected == 0L {
        let (holder_id, _) = query_sqlite_lock_holder(driver, self.lock_key)
        raise MigrationError::MigrationLockBusy(
          lock_key=self.lock_key,
          holder_id~,
          message="SQLite migration lease for owner '" +
            self.owner_id +
            "' was lost or taken over during migration.",
        )
      }
    }
  }
}

///|
/// Refuses a transaction of whoever has lost the lock: on SQLite the lease is no
/// longer theirs, on PostgreSQL the session that had the lock has ended. A lease
/// that has expired and that nobody has taken still is theirs.
///
/// Whoever takes the lock after this looks at the run, and waits for this
/// transaction to do so.
async fn MigrationLockGuard::require_held_in_tx(
  self : MigrationLockGuard,
  tx : &@driver.TransactionConn,
) -> Unit raise MigrationError {
  let holder = match self.dialect {
    Postgres => {
      let holder = postgres_lock_holder(
        (sql, params) => tx.query(sql, params),
        self.lock_key,
      ) catch {
        err => raise MigrationError::Driver(err)
      }
      let holder = holder.map(holder => holder.0)
      if self.advisory_handle.is_held() && holder == self.session {
        return
      }
      holder.map(process => "the server process \{process}")
    }
    Sqlite => {
      let rows = tx.query(
        "SELECT \"owner_id\" FROM \"\{migration_lock_table_name}\" WHERE \"lock_key\" = ?",
        [Int(self.lock_key)],
      ) catch {
        err => raise MigrationError::Driver(err)
      }
      let holder = rows
        .get(0)
        .bind(row => row.get_at(0))
        .bind(@driver.SqlValue::as_text)
      if holder == Some(self.owner_id) {
        return
      }
      holder
    }
  }
  raise MigrationError::MigrationLockBusy(
    lock_key=self.lock_key,
    holder_id=if self.dialect is Sqlite { holder } else { None },
    message="The lock of the migration (key=\{self.lock_key}) is no longer that of '\{self.owner_id}': \{holder.map(id => "'\{id}' has taken it").unwrap_or("nobody has it")}. Nothing more is changed here",
  )
}

///|
/// The server process that has the lock on PostgreSQL, and the name of its
/// application.
async fn postgres_lock_holder(
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  lock_key : Int64,
) -> (Int64, String)? raise @driver.DriverError {
  let rows = query(
    "SELECT l.pid::BIGINT, COALESCE(a.application_name, '') FROM pg_locks l LEFT JOIN pg_stat_activity a ON a.pid = l.pid WHERE l.locktype = 'advisory' AND l.granted AND l.objsubid = 1 AND l.database = (SELECT oid FROM pg_database WHERE datname = current_database()) AND ((l.classid::BIGINT << 32) | l.objid::BIGINT) = $1::BIGINT",
    [Int(lock_key)],
  )
  match rows {
    [row, ..] =>
      match (row.get_at(0), row.get_at(1)) {
        (Some(Int(process)), Some(Text(name))) => Some((process, name))
        _ => None
      }
    [] => None
  }
}

///|
/// Idempotently releases the held migration lock, also when the task is being cancelled. On
/// SQLite, deletes the `_MigrationLock_` row fenced by `(lock_key, owner_id)` BEFORE releasing the
/// Layer 1 driver lock so a stale holder can never delete a lease taken over by another owner and
/// no in-process race opens. When the row cannot be deleted, Layer 1 is released all the same; the
/// lease then keeps the next migration out until it expires, and `MigrationLockBusy` says when.
async fn MigrationLockGuard::release(
  self : MigrationLockGuard,
  driver : &@driver.DatabaseDriver,
) -> Unit noraise {
  if self.released {
    return
  }
  self.released = true
  @async.protect_from_cancel(async fn() {
    if self.dialect == @driver.Dialect::Sqlite {
      self.delete_lease(driver)
    }
    self.advisory_handle.release()
  }) catch {
    _ => ()
  }
}

///|
/// Waits for a busy connection twice, and no longer however long the lease is.
async fn MigrationLockGuard::delete_lease(
  self : MigrationLockGuard,
  driver : &@driver.DatabaseDriver,
) -> Unit noraise {
  let d = self.dialect
  let sql = "DELETE FROM " +
    d.quote_identifier(migration_lock_table_name) +
    " WHERE " +
    d.quote_identifier("lock_key") +
    " = " +
    d.placeholder(1) +
    " AND " +
    d.quote_identifier("owner_id") +
    " = " +
    d.placeholder(2)
  for _ in 0..<2 {
    let _ = driver.execute(sql, [
      @driver.SqlValue::Int(self.lock_key),
      @driver.SqlValue::Text(self.owner_id),
    ]) catch {
      @driver.DriverError::ConnectionBusy(_) => continue
      _ => return
    }
    return
  }
}
