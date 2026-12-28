///|
fn normalize_non_empty(opt : String?) -> String? {
  match opt {
    Some(s) => if s.length() > 0 { Some(s) } else { None }
    None => None
  }
}

///|
/// Shared PostgreSQL SQLSTATE + diagnostic field classifier used identically by native and js backends.
fn classify_postgres_error(
  sqlstate : String?,
  constraint : String?,
  column : String?,
  message : String,
) -> DriverError {
  let code = normalize_non_empty(sqlstate)
  let c_name = normalize_non_empty(constraint)
  let col_name = normalize_non_empty(column)
  match code {
    Some("40001") | Some("40P01") | Some("55P03") =>
      DriverError::RetryableConflict(sqlstate=code, message~)
    Some("23505") => DriverError::UniqueViolation(constraint=c_name, message~)
    Some("23514") => DriverError::CheckViolation(constraint=c_name, message~)
    Some("23502") => DriverError::NotNullViolation(column=col_name, message~)
    Some("23503") => DriverError::ForeignKeyViolation(message~)
    _ => DriverError::QueryFailed(sqlstate=code, message~)
  }
}

///|
/// Reclassifies a statement failure observed on a broken connection as `ConnectionFailed`
/// whenever the server did not report a genuine 5-character SQLSTATE (for example, socket
/// reset or Node.js POSIX error codes like `ECONNRESET` / `EPIPE`).
fn lost_with_connection(error : DriverError) -> DriverError {
  match error {
    QueryFailed(sqlstate=None, message~) => ConnectionFailed(message)
    QueryFailed(sqlstate=Some(code), message~) if !is_sqlstate(code) =>
      ConnectionFailed(message)
    error => error
  }
}

///|
/// Returns whether `code` is a valid 5-character PostgreSQL SQLSTATE containing at least one digit.
fn is_sqlstate(code : String) -> Bool {
  code.length() == 5 &&
  code.iter().all(c => c is ('0'..<='9' | 'A'..<='Z')) &&
  code.iter().any(c => c is ('0'..<='9'))
}

///|
/// Validates optional `hnsw.ef_search` session setting (range `1..=1000`).
fn validate_hnsw_ef_search(ef : Int32?) -> Int32? raise DriverError {
  match ef {
    None => None
    Some(v) =>
      if v < 1 || v > 1000 {
        raise DriverError::ConnectionFailed(
          "hnsw_ef_search must be in range 1..=1000, got " + v.to_string(),
        )
      } else {
        Some(v)
      }
  }
}

///|
fn is_connection_fatal_sqlstate(sqlstate : String?) -> Bool {
  match normalize_non_empty(sqlstate) {
    Some(code) =>
      code.has_prefix("08") ||
      code == "57P01" ||
      code == "57P02" ||
      code == "57P03"
    None => false
  }
}

///|
/// Raises unless `answer`, the command tag of a `COMMIT`, says that it committed. Once a statement
/// has failed, PostgreSQL answers `COMMIT` by rolling back, and reports no error. `failure` is the
/// first error of the transaction that no savepoint took back. A conflict stays one, so that the
/// transaction can be run again; anything else would fail again. No text of that error is
/// repeated here: it may hold a value the application redacts from its own errors.
fn check_commit_answer(
  answer : String,
  failure : DriverError?,
) -> Unit raise DriverError {
  if answer == "COMMIT" {
    return
  }
  let message = "PostgreSQL answered COMMIT with '" +
    answer +
    "': a statement of the transaction had failed, and nothing of it was committed"
  match failure {
    Some(RetryableConflict(sqlstate~, ..)) =>
      raise DriverError::RetryableConflict(sqlstate~, message~)
    _ => raise DriverError::QueryFailed(sqlstate=Some("25P02"), message~)
  }
}

///|
/// What in `text` a database of dialect `d` cannot hold; `None` when it holds
/// `text` as it is. PostgreSQL text has no NUL: `libpq` takes what follows one
/// as not there. Neither database holds half a surrogate pair, which has no
/// form in UTF-8.
fn unheld_in(d : Dialect, text : String) -> String? {
  if d is Postgres && text.contains("\u{0}") {
    Some("a NUL")
  } else if @text.has_half_pair(text) {
    Some("half a surrogate pair")
  } else {
    None
  }
}

///|
/// Refuses a statement whose text, or a text parameter of it, a database of
/// dialect `d` cannot hold, before anything of it is sent. It would otherwise
/// run with another value than it was given. The value is not repeated here.
fn refuse_unheld_text(
  d : Dialect,
  sql : String,
  params : Array[SqlValue],
) -> Unit raise DriverError {
  let refuse = fn(where_ : String, what : String) -> Unit raise DriverError {
    raise DriverError::QueryFailed(
      sqlstate=Some("22021"),
      message="\{where_} has \{what}, which the database cannot hold",
    )
  }
  if unheld_in(d, sql) is Some(what) {
    refuse("the statement", what)
  }
  for i, param in params {
    if param is Text(text) && unheld_in(d, text) is Some(what) {
      refuse("parameter \{i + 1}", what)
    }
  }
}

///|
/// PostgreSQL is told the number of parameters in 16 bits.
const MAX_PG_PARAMS = 65535

///|
/// Refuses a statement with more parameters than PostgreSQL can be told of.
/// `pg` would send the number without its upper bits, and the values after it
/// as something else. SQLite refuses too many itself.
fn refuse_too_many_pg_params(
  params : Array[SqlValue],
) -> Unit raise DriverError {
  if params.length() > MAX_PG_PARAMS {
    raise DriverError::QueryFailed(
      sqlstate=Some("54023"),
      message="the statement has \{params.length()} parameters, and PostgreSQL takes at most \{MAX_PG_PARAMS}",
    )
  }
}

///|
/// `refuse_unheld_text` for the path or address of a database: one that is
/// altered names another.
fn refuse_unheld_address(
  d : Dialect,
  address : String,
) -> Unit raise DriverError {
  if unheld_in(d, address) is Some(what) {
    let name = match d {
      Sqlite => "SQLite path"
      Postgres => "PostgreSQL URL"
    }
    raise DriverError::ConnectionFailed("the \{name} has \{what}")
  }
}

///|
fn isolation_begin_sql(isolation : IsolationLevel) -> String {
  match isolation {
    IsolationLevel::ReadCommitted => "BEGIN ISOLATION LEVEL READ COMMITTED"
    IsolationLevel::Serializable => "BEGIN ISOLATION LEVEL SERIALIZABLE"
  }
}

///|
fn hex_nibble_char(v : Int32) -> Char {
  match v {
    0 => '0'
    1 => '1'
    2 => '2'
    3 => '3'
    4 => '4'
    5 => '5'
    6 => '6'
    7 => '7'
    8 => '8'
    9 => '9'
    10 => 'a'
    11 => 'b'
    12 => 'c'
    13 => 'd'
    14 => 'e'
    _ => 'f'
  }
}

///|
fn driver_error_summary(err : DriverError) -> String {
  match err {
    DriverError::ConnectionFailed(m) => m
    DriverError::QueryFailed(message~, ..) => message
    DriverError::UniqueViolation(message~, ..) => message
    DriverError::CheckViolation(message~, ..) => message
    DriverError::ForeignKeyViolation(message~) => message
    DriverError::NotNullViolation(message~, ..) => message
    DriverError::RetryableConflict(message~, ..) => message
    DriverError::TransactionCapability(m) => m
    DriverError::ConnectionBusy(m) => m
    DriverError::Closed => "driver is closed"
    DriverError::Unsupported(m) => m
  }
}

///|
/// Decodes PostgreSQL `NUMERIC` (OID 1700) exact text representation into `SqlValue::Decimal`.
/// Falls back to `SqlValue::Text` only for non-finite PostgreSQL values (`NaN`, `Infinity`).
fn decode_pg_numeric_text(raw : String) -> SqlValue {
  SqlValue::Decimal(@core.DecimalValue::from_string(raw)) catch {
    _ => SqlValue::Text(raw)
  }
}

///|
fn encode_bytes_pg_hex(bytes : Bytes) -> String {
  let buf = StringBuilder()
  buf.write_string("\\x")
  for i = 0; i < bytes.length(); i = i + 1 {
    let b = bytes[i].to_int()
    buf.write_char(hex_nibble_char((b >> 4) & 0x0f))
    buf.write_char(hex_nibble_char(b & 0x0f))
  }
  buf.to_string()
}

///|
fn fnv1a32_hex(input : String) -> String {
  let bytes = @utf8.encode(input)
  let mut h : UInt32 = 0x811c9dc5U
  for i = 0; i < bytes.length(); i = i + 1 {
    h = (h ^ bytes[i].to_uint()) * 0x01000193U
  }
  let buf = StringBuilder()
  for shift = 28; shift >= 0; shift = shift - 4 {
    let nib = ((h >> shift) & 0x0fU).reinterpret_as_int()
    buf.write_char(hex_nibble_char(nib))
  }
  buf.to_string()
}

///|
fn find_char_from(chars : Array[Char], target : Char, start : Int32) -> Int32? {
  for i = start; i < chars.length(); i = i + 1 {
    if chars[i] == target {
      return Some(i)
    }
  }
  None
}

///|
fn last_char_in_range(
  chars : Array[Char],
  target : Char,
  start : Int32,
  end_excl : Int32,
) -> Int32? {
  let mut found : Int32? = None
  for i = start; i < end_excl && i < chars.length(); i = i + 1 {
    if chars[i] == target {
      found = Some(i)
    }
  }
  found
}

///|
fn chars_slice_to_string(
  chars : Array[Char],
  start : Int32,
  end_excl : Int32,
) -> String {
  let buf = StringBuilder()
  for i = start; i < end_excl && i < chars.length(); i = i + 1 {
    buf.write_char(chars[i])
  }
  buf.to_string()
}

///|
fn parse_positive_int(s : String) -> Int32? {
  if s.length() == 0 {
    return None
  }
  let mut acc : Int32 = 0
  for c in s.to_array() {
    if c < '0' || c > '9' {
      return None
    }
    acc = acc * 10 + (c.to_int() - '0'.to_int())
    if acc > 65535 {
      return None
    }
  }
  if acc <= 0 {
    None
  } else {
    Some(acc)
  }
}

///|
/// Validates that a PostgreSQL test URL explicitly specifies a non-5432 port.
pub fn validate_test_pg_url(url : String) -> Unit raise DriverError {
  let scheme_len = if url.has_prefix("postgresql://") {
    13
  } else if url.has_prefix("postgres://") {
    11
  } else {
    raise DriverError::ConnectionFailed(
      "PostgreSQL URL must start with postgresql:// or postgres://",
    )
  }
  let chars = url.to_array()
  let mut auth_end = chars.length()
  for i = scheme_len; i < chars.length(); i = i + 1 {
    if chars[i] == '/' || chars[i] == '?' {
      auth_end = i
      break
    }
  }
  let host_start = match last_char_in_range(chars, '@', scheme_len, auth_end) {
    Some(at_idx) => at_idx + 1
    None => scheme_len
  }
  let host_port = chars_slice_to_string(chars, host_start, auth_end)
  let hp_chars = host_port.to_array()
  let colon_idx = if hp_chars.length() > 0 && hp_chars[0] == '[' {
    match find_char_from(hp_chars, ']', 1) {
      Some(rb) =>
        if rb + 1 < hp_chars.length() && hp_chars[rb + 1] == ':' {
          Some(rb + 1)
        } else {
          None
        }
      None => None
    }
  } else {
    last_char_in_range(hp_chars, ':', 0, hp_chars.length())
  }
  match colon_idx {
    None =>
      raise DriverError::ConnectionFailed(
        "refusing PostgreSQL test URL without explicit non-default port (default port 5432 is forbidden)",
      )
    Some(ci) => {
      let port_str = chars_slice_to_string(hp_chars, ci + 1, hp_chars.length())
      match parse_positive_int(port_str) {
        None =>
          raise DriverError::ConnectionFailed(
            "invalid PostgreSQL port in URL: " + port_str,
          )
        Some(port) =>
          if port == 5432 {
            raise DriverError::ConnectionFailed(
              "refusing forbidden host PostgreSQL port 5432; use isolated container port 55439",
            )
          }
      }
    }
  }
}

///|
fn extract_pg_url_database(url : String) -> String {
  let scheme_len = if url.has_prefix("postgresql://") {
    13
  } else if url.has_prefix("postgres://") {
    11
  } else {
    return ""
  }
  let chars = url.to_array()
  let mut slash_idx : Int32? = None
  for i = scheme_len; i < chars.length(); i = i + 1 {
    if chars[i] == '/' {
      slash_idx = Some(i)
      break
    }
    if chars[i] == '?' {
      break
    }
  }
  match slash_idx {
    None => ""
    Some(si) => {
      let mut end_idx = chars.length()
      for i = si + 1; i < chars.length(); i = i + 1 {
        if chars[i] == '?' {
          end_idx = i
          break
        }
      }
      chars_slice_to_string(chars, si + 1, end_idx)
    }
  }
}

///|
fn replace_pg_url_database(
  base_url : String,
  db_name : String,
) -> String raise DriverError {
  let scheme_len = if base_url.has_prefix("postgresql://") {
    13
  } else if base_url.has_prefix("postgres://") {
    11
  } else {
    raise DriverError::ConnectionFailed(
      "PostgreSQL URL must start with postgresql:// or postgres://",
    )
  }
  let chars = base_url.to_array()
  let mut slash_idx : Int32? = None
  let mut query_idx : Int32? = None
  for i = scheme_len; i < chars.length(); i = i + 1 {
    if chars[i] == '?' {
      query_idx = Some(i)
      break
    }
    if chars[i] == '/' && slash_idx is None {
      slash_idx = Some(i)
    }
  }
  let prefix_end = match slash_idx {
    Some(si) => si
    None =>
      match query_idx {
        Some(qi) => qi
        None => chars.length()
      }
  }
  let prefix = chars_slice_to_string(chars, 0, prefix_end)
  let suffix = match query_idx {
    Some(qi) => chars_slice_to_string(chars, qi, chars.length())
    None => ""
  }
  prefix + "/" + db_name + suffix
}

///|
fn sanitize_pg_suite_tag(tag : String) -> String {
  let buf = StringBuilder()
  let mut count = 0
  let mut last_was_sep = true
  for c in tag.to_array() {
    if count >= 20 {
      break
    }
    if c >= 'a' && c <= 'z' {
      buf.write_char(c)
      count = count + 1
      last_was_sep = false
    } else if c >= 'A' && c <= 'Z' {
      let lower = Int32::unsafe_to_char(
        c.to_int() - 'A'.to_int() + 'a'.to_int(),
      )
      buf.write_char(lower)
      count = count + 1
      last_was_sep = false
    } else if c >= '0' && c <= '9' {
      buf.write_char(c)
      count = count + 1
      last_was_sep = false
    } else if !last_was_sep {
      buf.write_char('_')
      count = count + 1
      last_was_sep = true
    }
  }
  let raw = buf.to_string()
  let chars = raw.to_array()
  let mut end = chars.length()
  while end > 0 && chars[end - 1] == '_' {
    end = end - 1
  }
  let trimmed = chars_slice_to_string(chars, 0, end)
  if trimmed.length() == 0 {
    "suite"
  } else {
    trimmed
  }
}

///|
/// Reads a process environment variable, returning `None` if unset or empty.
pub fn get_env(name : String) -> String? {
  // No variable has such a name, which `@utf8.encode` ends a native process on.
  if @text.has_half_pair(name) {
    return None
  }
  let raw = pg_getenv(name)
  if raw.length() > 0 {
    Some(raw)
  } else {
    None
  }
}

///|
/// Returns the 8-char lowercase FNV-1a hex hash of the canonicalized current working directory,
/// matching `reference/check_q02_gates.mjs`.
pub fn test_pg_wt_hash() -> String {
  fnv1a32_hex(pg_realpath_cwd())
}

///|
/// Returns the validated base PostgreSQL connection URL for isolated test databases.
/// Uses `AXIOM_PG_URL` (or `AXIOM_PG_*` defaults targeting `127.0.0.1:55439/axiom_default`)
/// and strictly refuses port `5432`.
pub fn test_pg_base_url() -> String raise DriverError {
  let env_url = pg_getenv("AXIOM_PG_URL")
  let url = if env_url.length() > 0 {
    env_url
  } else {
    let host_env = pg_getenv("AXIOM_PG_HOST")
    let port_env = pg_getenv("AXIOM_PG_PORT")
    let user_env = pg_getenv("AXIOM_PG_USER")
    let pass_env = pg_getenv("AXIOM_PG_PASSWORD")
    let db_env = pg_getenv("AXIOM_PG_DB")
    let host = if host_env.length() > 0 { host_env } else { "127.0.0.1" }
    let port = if port_env.length() > 0 { port_env } else { "55439" }
    let user = if user_env.length() > 0 { user_env } else { "axiom" }
    let pass = if pass_env.length() > 0 { pass_env } else { "axiom" }
    let db = if db_env.length() > 0 { db_env } else { "axiom_default" }
    "postgresql://" + user + ":" + pass + "@" + host + ":" + port + "/" + db
  }
  validate_test_pg_url(url)
  url
}

///|
fn is_valid_isolated_db_name(wt_hash : String, db_name : String) -> Bool {
  let prefix = "axiom_test_" + wt_hash + "_"
  if !db_name.has_prefix(prefix) || db_name.length() > 63 {
    return false
  }
  for c in db_name.to_array() {
    let ok = (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_'
    if !ok {
      return false
    }
  }
  true
}

///|
async fn drop_isolated_pg_db(
  admin : PostgresDriver,
  wt_hash : String,
  db_name : String,
) -> Unit raise DriverError {
  if !is_valid_isolated_db_name(wt_hash, db_name) {
    raise DriverError::QueryFailed(
      sqlstate=None,
      message="refusing to drop database outside worktree prefix: " + db_name,
    )
  }
  let _ = DatabaseDriver::execute(
    admin,
    "DROP DATABASE IF EXISTS " +
    Dialect::Postgres.quote_identifier(db_name) +
    " WITH (FORCE)",
    [],
  )
}

///|
/// Creates an isolated PostgreSQL test database `axiom_test_<wt_hash>_<suite_tag>_<pid>_<seq>`,
/// runs `f` against a `PostgresDriver` connected to it, and unconditionally drops only that
/// database via `DROP DATABASE ... WITH (FORCE)` upon normal completion, error, or cancellation.
pub async fn[T] with_isolated_pg_db(
  suite_tag : String,
  max_connections~ : Int32 = 8,
  f : async (PostgresDriver) -> T,
) -> T {
  let base_url = test_pg_base_url()
  let wt_hash = test_pg_wt_hash()
  let clean_tag = sanitize_pg_suite_tag(suite_tag)
  let db_name = "axiom_test_" +
    wt_hash +
    "_" +
    clean_tag +
    "_" +
    pg_getpid().to_string() +
    "_" +
    pg_next_db_seq().to_string()
  if !is_valid_isolated_db_name(wt_hash, db_name) {
    raise DriverError::QueryFailed(
      sqlstate=None,
      message="invalid isolated PostgreSQL database name: " + db_name,
    )
  }
  let db_url = replace_pg_url_database(base_url, db_name)
  let admin = PostgresDriver::open(base_url, max_connections=1)
  errdefer @async.protect_from_cancel(async fn() -> Unit noraise {
    DatabaseDriver::close(admin) catch {
      _ => ()
    }
  })
  let _ = DatabaseDriver::execute(
    admin,
    "CREATE DATABASE " + Dialect::Postgres.quote_identifier(db_name),
    [],
  )
  errdefer @async.protect_from_cancel(async fn() -> Unit noraise {
    drop_isolated_pg_db(admin, wt_hash, db_name) catch {
      _ => ()
    }
  })
  let db = PostgresDriver::open(db_url, max_connections~)
  errdefer @async.protect_from_cancel(async fn() -> Unit noraise {
    DatabaseDriver::close(db) catch {
      _ => ()
    }
  })
  let result = f(db)
  DatabaseDriver::close(db) catch {
    _ => ()
  }
  drop_isolated_pg_db(admin, wt_hash, db_name)
  DatabaseDriver::close(admin)
  result
}
