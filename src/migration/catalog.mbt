///|
/// Live catalog metadata for a single column in SQLite or PostgreSQL.
#derive(Eq, Debug)
pub(all) struct CatalogColumn {
  name : String
  raw_type : String
  normalized_type : String
  not_null : Bool
}

///|
/// Live catalog metadata for a single index in SQLite or PostgreSQL.
#derive(Eq, Debug)
pub(all) struct CatalogIndex {
  name : String
  table_name : String
  definition : String
  is_unique : Bool
}

///|
/// Live catalog metadata for a single table-level CHECK constraint.
#derive(Eq, Debug)
pub(all) struct CatalogCheckConstraint {
  name : String
  table_name : String
  definition : String
}

///|
/// Live catalog metadata for a single physical table.
#derive(Eq, Debug)
pub(all) struct CatalogTable {
  name : String
  columns : Map[String, CatalogColumn]
  column_order : Array[String]
  indexes : Map[String, CatalogIndex]
  checks : Map[String, CatalogCheckConstraint]
  raw_sql : String?
}

///|
/// Snapshot of all user/framework tables, columns, indexes, and CHECK constraints
/// introspected from the live SQLite or PostgreSQL database catalog.
#derive(Eq, Debug)
pub(all) struct DatabaseCatalog {
  dialect : @driver.Dialect
  tables : Map[String, CatalogTable]
  table_names : Array[String]
}

///|
fn ascii_to_upper(s : String) -> String {
  let buf = StringBuilder()
  for c in s.to_array() {
    if c >= 'a' && c <= 'z' {
      buf.write_char((c.to_int() - 32).unsafe_to_char())
    } else {
      buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
fn ascii_to_lower(s : String) -> String {
  let buf = StringBuilder()
  for c in s.to_array() {
    if c >= 'A' && c <= 'Z' {
      buf.write_char((c.to_int() + 32).unsafe_to_char())
    } else {
      buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
fn collapse_whitespace(s : String) -> String {
  let buf = StringBuilder()
  let mut in_space = true
  for c in s.to_array() {
    if c == ' ' || c == '\t' || c == '\n' || c == '\r' {
      if !in_space {
        buf.write_char(' ')
        in_space = true
      }
    } else {
      buf.write_char(c)
      in_space = false
    }
  }
  buf.to_string().trim().to_owned()
}

///|
fn is_ident_char(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') ||
  (c >= 'A' && c <= 'Z') ||
  (c >= '0' && c <= '9') ||
  c == '_'
}

///|
fn find_word_outside_parens(text_upper : String, word : String) -> Int32 {
  let chars = text_upper.to_array()
  let wchars = word.to_array()
  let n = chars.length()
  let m = wchars.length()
  if m == 0 || m > n {
    return -1
  }
  let mut depth = 0
  let mut in_single = false
  let mut in_double = false
  let mut i = 0
  while i <= n - m {
    let c = chars[i]
    if in_single {
      if c == '\'' {
        if i + 1 < n && chars[i + 1] == '\'' {
          i = i + 2
          continue
        }
        in_single = false
      }
      i = i + 1
      continue
    }
    if in_double {
      if c == '\u{22}' {
        if i + 1 < n && chars[i + 1] == '\u{22}' {
          i = i + 2
          continue
        }
        in_double = false
      }
      i = i + 1
      continue
    }
    if c == '\'' {
      in_single = true
      i = i + 1
      continue
    }
    if c == '\u{22}' {
      in_double = true
      i = i + 1
      continue
    }
    if c == '(' {
      depth = depth + 1
      i = i + 1
      continue
    }
    if c == ')' {
      if depth > 0 {
        depth = depth - 1
      }
      i = i + 1
      continue
    }
    if depth == 0 {
      let left_ok = i == 0 || !is_ident_char(chars[i - 1])
      let right_ok = i + m == n || !is_ident_char(chars[i + m])
      if left_ok && right_ok {
        let mut matched = true
        for j = 0; j < m; j = j + 1 {
          if chars[i + j] != wchars[j] {
            matched = false
            break
          }
        }
        if matched {
          return i
        }
      }
    }
    i = i + 1
  }
  -1
}

///|
/// Strips trailing SQL column constraint clauses (PRIMARY KEY, NOT NULL, DEFAULT, REFERENCES, etc.)
/// leaving only the base column type DDL fragment.
pub fn strip_column_constraint_clauses(field_type : String) -> String {
  let trimmed = collapse_whitespace(field_type)
  let upper = ascii_to_upper(trimmed)
  let keywords = [
    "PRIMARY KEY", "GENERATED", "NOT NULL", "NULL", "DEFAULT", "UNIQUE", "REFERENCES",
    "CHECK", "COLLATE", "AUTO_INCREMENT", "AUTOINCREMENT", "CONSTRAINT",
  ]
  let mut cut = trimmed.length()
  for kw in keywords {
    let idx = find_word_outside_parens(upper, kw)
    if idx > 0 && idx < cut {
      cut = idx
    }
  }
  trimmed[:cut].to_owned().trim().to_owned()
}

///|
/// Normalizes a SQLite column type string for catalog comparison.
pub fn canonical_sqlite_column_type(field_type : String) -> String {
  let base = ascii_to_upper(strip_column_constraint_clauses(field_type))
  let chars = base.to_array()
  let buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c == '(' {
      // trim space before '('
      let cur = buf.to_string()
      if cur.has_suffix(" ") {
        let trimmed = cur[:cur.length() - 1].to_owned()
        let next_buf = StringBuilder()
        next_buf.write_string(trimmed)
        next_buf.write_char('(')
        let _ = next_buf
      }
      buf.write_char('(')
      i = i + 1
      while i < chars.length() && chars[i] == ' ' {
        i = i + 1
      }
      continue
    }
    if c == ')' || c == ',' {
      buf.write_char(c)
      i = i + 1
      while i < chars.length() && chars[i] == ' ' {
        i = i + 1
      }
      continue
    }
    buf.write_char(c)
    i = i + 1
  }
  // Remove spaces immediately before '(', ')', ','
  let s = buf.to_string()
  let out = StringBuilder()
  let sc = s.to_array()
  for j = 0; j < sc.length(); j = j + 1 {
    if sc[j] == ' ' &&
      j + 1 < sc.length() &&
      (sc[j + 1] == '(' || sc[j + 1] == ')' || sc[j + 1] == ',') {
      continue
    }
    out.write_char(sc[j])
  }
  out.to_string()
}

///|
/// Maps PostgreSQL DDL type fragments (including serial pseudo-types) to a lookup name
/// suitable for server-side resolution via `pg_type` / `to_regtype($1)`.
pub fn postgres_type_lookup_name(field_type : String) -> String {
  let type_name = strip_column_constraint_clauses(field_type)
  let lower = ascii_to_lower(type_name)
  match lower {
    "serial" | "serial4" => "integer"
    "bigserial" | "serial8" => "bigint"
    "smallserial" | "serial2" => "smallint"
    _ => type_name
  }
}

///|
/// Resolves a PostgreSQL column type DDL fragment to its canonical `pg_type.typname`
/// (matching `information_schema.columns.udt_name`) using PostgreSQL's own `to_regtype`.
pub async fn resolve_pg_regtype(
  driver : &@driver.DatabaseDriver,
  declared_type : String,
) -> String raise MigrationError {
  let lookup = postgres_type_lookup_name(declared_type)
  let rows = driver.query(
    "SELECT typname FROM pg_type WHERE oid = to_regtype($1)",
    [@driver.SqlValue::Text(lookup)],
  ) catch {
    err => raise MigrationError::Driver(err)
  }
  if rows.length() > 0 {
    match rows[0].get_at(0) {
      Some(@driver.SqlValue::Text(s)) => return s
      _ => ()
    }
  }
  ascii_to_lower(lookup)
}

///|
/// Parses named table-level `CONSTRAINT "<name>" CHECK (<expr>)` clauses from SQLite `CREATE TABLE` SQL.
fn parse_sqlite_check_constraints(
  table_name : String,
  create_sql : String,
) -> Map[String, CatalogCheckConstraint] {
  let out : Map[String, CatalogCheckConstraint] = Map([])
  let chars = create_sql.to_array()
  let upper_chars = ascii_to_upper(create_sql).to_array()
  let n = chars.length()
  let kw_constraint = "CONSTRAINT".to_array()
  let kw_check = "CHECK".to_array()

  let matches_kw = fn(pos : Int32, kw : Array[Char]) -> Bool {
    if pos + kw.length() > n {
      return false
    }
    let left_ok = pos == 0 || !is_ident_char(upper_chars[pos - 1])
    let right_ok = pos + kw.length() == n ||
      !is_ident_char(upper_chars[pos + kw.length()])
    if !left_ok || !right_ok {
      return false
    }
    for j = 0; j < kw.length(); j = j + 1 {
      if upper_chars[pos + j] != kw[j] {
        return false
      }
    }
    true
  }

  let skip_ws = fn(start : Int32) -> Int32 {
    let mut p = start
    while p < n &&
          (
            chars[p] == ' ' ||
            chars[p] == '\t' ||
            chars[p] == '\n' ||
            chars[p] == '\r'
          ) {
      p = p + 1
    }
    p
  }

  let mut i = 0
  let mut in_single = false
  let mut in_double = false
  while i < n {
    let c = chars[i]
    if in_single {
      if c == '\'' {
        if i + 1 < n && chars[i + 1] == '\'' {
          i = i + 2
          continue
        }
        in_single = false
      }
      i = i + 1
      continue
    }
    if in_double {
      if c == '\u{22}' {
        if i + 1 < n && chars[i + 1] == '\u{22}' {
          i = i + 2
          continue
        }
        in_double = false
      }
      i = i + 1
      continue
    }
    if c == '\'' {
      in_single = true
      i = i + 1
      continue
    }
    if c == '\u{22}' {
      in_double = true
      i = i + 1
      continue
    }
    if matches_kw(i, kw_constraint) {
      let p1 = skip_ws(i + kw_constraint.length())
      if p1 >= n {
        break
      }
      let (con_name, p2) = if chars[p1] == '\u{22}' {
        let buf = StringBuilder()
        let mut q = p1 + 1
        while q < n {
          if chars[q] == '\u{22}' {
            if q + 1 < n && chars[q + 1] == '\u{22}' {
              buf.write_char('\u{22}')
              q = q + 2
              continue
            }
            q = q + 1
            break
          }
          buf.write_char(chars[q])
          q = q + 1
        }
        (buf.to_string(), q)
      } else {
        let buf = StringBuilder()
        let mut q = p1
        while q < n && is_ident_char(chars[q]) {
          buf.write_char(chars[q])
          q = q + 1
        }
        (buf.to_string(), q)
      }
      let p3 = skip_ws(p2)
      if matches_kw(p3, kw_check) {
        let p4 = skip_ws(p3 + kw_check.length())
        if p4 < n && chars[p4] == '(' {
          let mut depth = 0
          let mut q = p4
          let mut s_in_single = false
          let mut s_in_double = false
          while q < n {
            let ch = chars[q]
            if s_in_single {
              if ch == '\'' {
                if q + 1 < n && chars[q + 1] == '\'' {
                  q = q + 2
                  continue
                }
                s_in_single = false
              }
              q = q + 1
              continue
            }
            if s_in_double {
              if ch == '\u{22}' {
                if q + 1 < n && chars[q + 1] == '\u{22}' {
                  q = q + 2
                  continue
                }
                s_in_double = false
              }
              q = q + 1
              continue
            }
            if ch == '\'' {
              s_in_single = true
            } else if ch == '\u{22}' {
              s_in_double = true
            } else if ch == '(' {
              depth = depth + 1
            } else if ch == ')' {
              depth = depth - 1
              if depth == 0 {
                q = q + 1
                break
              }
            }
            q = q + 1
          }
          let expr = create_sql[p4:q].to_owned()
          out.set(con_name, {
            name: con_name,
            table_name,
            definition: "CHECK " + expr,
          })
          i = q
          continue
        }
      }
    }
    i = i + 1
  }
  out
}

///|
async fn introspect_catalog_with_query(
  dialect : @driver.Dialect,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
) -> DatabaseCatalog raise MigrationError {
  let tables : Map[String, CatalogTable] = Map([])
  let table_names : Array[String] = []
  match dialect {
    @driver.Dialect::Sqlite => {
      let tbl_rows = run_query(
        "SELECT name, sql FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
        [],
      ) catch {
        err => raise lift_catalog_error(err)
      }
      for row in tbl_rows {
        let tname = match row.get("name") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => continue
        }
        let raw_sql = match row.get("sql") {
          Some(@driver.SqlValue::Text(s)) => Some(s)
          _ => None
        }
        table_names.push(tname)
        let cols : Map[String, CatalogColumn] = Map([])
        let col_order : Array[String] = []
        let escaped = tname.replace_all(old="\"", new="\"\"")
        let col_rows = run_query("PRAGMA table_info(\"" + escaped + "\")", []) catch {
          err => raise lift_catalog_error(err)
        }
        for crow in col_rows {
          let cname = match crow.get("name") {
            Some(@driver.SqlValue::Text(s)) => s
            _ => continue
          }
          let raw_type = match crow.get("type") {
            Some(@driver.SqlValue::Text(s)) => s
            _ => ""
          }
          let not_null = match crow.get("notnull") {
            Some(@driver.SqlValue::Int(n)) => n != 0L
            Some(@driver.SqlValue::Bool(b)) => b
            _ => false
          }
          col_order.push(cname)
          cols.set(cname, {
            name: cname,
            raw_type,
            normalized_type: canonical_sqlite_column_type(raw_type),
            not_null,
          })
        }
        let checks = match raw_sql {
          Some(sql) => parse_sqlite_check_constraints(tname, sql)
          None => Map([])
        }
        tables.set(tname, {
          name: tname,
          columns: cols,
          column_order: col_order,
          indexes: Map([]),
          checks,
          raw_sql,
        })
      }
      let idx_rows = run_query(
        "SELECT name, tbl_name, sql FROM sqlite_master WHERE type = 'index' AND sql IS NOT NULL ORDER BY name",
        [],
      ) catch {
        err => raise lift_catalog_error(err)
      }
      for irow in idx_rows {
        let iname = match irow.get("name") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => continue
        }
        let tname = match irow.get("tbl_name") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => continue
        }
        let def = match irow.get("sql") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => continue
        }
        let is_unique = ascii_to_upper(def.trim().to_owned()).has_prefix(
          "CREATE UNIQUE INDEX",
        )
        match tables.get(tname) {
          Some(tbl) =>
            tbl.indexes.set(iname, {
              name: iname,
              table_name: tname,
              definition: def,
              is_unique,
            })
          None => ()
        }
      }
    }
    @driver.Dialect::Postgres => {
      let tbl_rows = run_query(
        "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE' ORDER BY table_name",
        [],
      ) catch {
        err => raise lift_catalog_error(err)
      }
      for row in tbl_rows {
        let tname = match row.get("table_name") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => continue
        }
        table_names.push(tname)
        tables.set(tname, {
          name: tname,
          columns: Map([]),
          column_order: [],
          indexes: Map([]),
          checks: Map([]),
          raw_sql: None,
        })
      }
      let col_rows = run_query(
        "SELECT table_name, column_name, udt_name, data_type, is_nullable FROM information_schema.columns WHERE table_schema = 'public' ORDER BY table_name, ordinal_position",
        [],
      ) catch {
        err => raise lift_catalog_error(err)
      }
      for crow in col_rows {
        let tname = match crow.get("table_name") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => continue
        }
        let cname = match crow.get("column_name") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => continue
        }
        let udt = match crow.get("udt_name") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        let raw_dt = match crow.get("data_type") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => udt
        }
        let not_null = match crow.get("is_nullable") {
          Some(@driver.SqlValue::Text("NO")) => true
          _ => false
        }
        match tables.get(tname) {
          Some(tbl) => {
            tbl.column_order.push(cname)
            tbl.columns.set(cname, {
              name: cname,
              raw_type: raw_dt,
              normalized_type: udt,
              not_null,
            })
          }
          None => ()
        }
      }
      let idx_rows = run_query(
        "SELECT tablename, indexname, indexdef FROM pg_indexes WHERE schemaname = 'public' ORDER BY tablename, indexname",
        [],
      ) catch {
        err => raise lift_catalog_error(err)
      }
      for irow in idx_rows {
        let tname = match irow.get("tablename") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => continue
        }
        let iname = match irow.get("indexname") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => continue
        }
        let def = match irow.get("indexdef") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => continue
        }
        let is_unique = ascii_to_upper(def.trim().to_owned()).has_prefix(
          "CREATE UNIQUE INDEX",
        )
        match tables.get(tname) {
          Some(tbl) =>
            tbl.indexes.set(iname, {
              name: iname,
              table_name: tname,
              definition: def,
              is_unique,
            })
          None => ()
        }
      }
      let chk_rows = run_query(
        "SELECT c.relname AS table_name, con.conname AS constraint_name, pg_get_constraintdef(con.oid) AS definition FROM pg_constraint con JOIN pg_class c ON c.oid = con.conrelid JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND con.contype = 'c' ORDER BY c.relname, con.conname",
        [],
      ) catch {
        err => raise lift_catalog_error(err)
      }
      for crow in chk_rows {
        let tname = match crow.get("table_name") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => continue
        }
        let con_name = match crow.get("constraint_name") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => continue
        }
        let def = match crow.get("definition") {
          Some(@driver.SqlValue::Text(s)) => s
          _ => continue
        }
        match tables.get(tname) {
          Some(tbl) =>
            tbl.checks.set(con_name, {
              name: con_name,
              table_name: tname,
              definition: def,
            })
          None => ()
        }
      }
    }
  }
  { dialect, tables, table_names, }
}

///|
fn lift_catalog_error(err : Error) -> MigrationError {
  match err {
    MigrationError::Driver(d) => MigrationError::Driver(d)
    @driver.DriverError::ConnectionFailed(s) =>
      MigrationError::Driver(@driver.DriverError::ConnectionFailed(s))
    @driver.DriverError::QueryFailed(sqlstate~, message~) =>
      MigrationError::Driver(
        @driver.DriverError::QueryFailed(sqlstate~, message~),
      )
    @driver.DriverError::UniqueViolation(constraint~, message~) =>
      MigrationError::Driver(
        @driver.DriverError::UniqueViolation(constraint~, message~),
      )
    @driver.DriverError::ForeignKeyViolation(message~) =>
      MigrationError::Driver(@driver.DriverError::ForeignKeyViolation(message~))
    @driver.DriverError::NotNullViolation(column~, message~) =>
      MigrationError::Driver(
        @driver.DriverError::NotNullViolation(column~, message~),
      )
    @driver.DriverError::RetryableConflict(sqlstate~, message~) =>
      MigrationError::Driver(
        @driver.DriverError::RetryableConflict(sqlstate~, message~),
      )
    @driver.DriverError::TransactionCapability(s) =>
      MigrationError::Driver(@driver.DriverError::TransactionCapability(s))
    @driver.DriverError::Closed =>
      MigrationError::Driver(@driver.DriverError::Closed)
    @driver.DriverError::Unsupported(s) =>
      MigrationError::Driver(@driver.DriverError::Unsupported(s))
    other =>
      MigrationError::Driver(
        @driver.DriverError::QueryFailed(
          sqlstate=None,
          message=other.to_string(),
        ),
      )
  }
}

///|
/// Introspects the live SQLite or PostgreSQL database catalog directly on `driver`.
pub async fn introspect_database_catalog(
  driver : &@driver.DatabaseDriver,
) -> DatabaseCatalog raise MigrationError {
  introspect_catalog_with_query(driver.dialect(), async fn(sql, params) {
    driver.query(sql, params)
  })
}

///|
/// Introspects the live SQLite or PostgreSQL database catalog inside an active transaction `tx`.
pub async fn introspect_database_catalog_in_tx(
  tx : &@driver.TransactionConn,
) -> DatabaseCatalog raise MigrationError {
  introspect_catalog_with_query(tx.dialect(), async fn(sql, params) {
    tx.query(sql, params)
  })
}

///|
/// Returns true if the catalog contains any non-migration-control table (indicating an
/// already-initialized or legacy database rather than a fresh empty database).
pub fn has_existing_database_state(catalog : DatabaseCatalog) -> Bool {
  for tname in catalog.table_names {
    if tname != migration_manifest_table_name &&
      tname != "_MigrationRunState_" &&
      tname != "_MigrationOpLog_" {
      return true
    }
  }
  false
}

// ============================================================================
// Managed Constraint Classification & Definition Comparison
// ============================================================================

///|
/// Returns the managed constraint kind for a physical catalog index name, or `None` for
/// non-managed indexes (PK, FK `idx_*`, OneToOne `uq_*`, join-table built-in `UNIQUE`).
pub fn classify_managed_index_name(
  index_name : String,
  definition : String,
) -> @storage.ManagedConstraintKind? {
  if index_name.has_prefix("axiom_ident_") {
    Some(@storage.ManagedConstraintKind::EntityIdentity)
  } else if index_name.has_prefix("uniq_") {
    let upper = ascii_to_upper(definition)
    if find_word_outside_parens(upper, "WHERE") >= 0 {
      Some(@storage.ManagedConstraintKind::PartialUnique)
    } else {
      Some(@storage.ManagedConstraintKind::Unique)
    }
  } else {
    None
  }
}

///|
/// Returns true if a CHECK constraint physical name belongs to a framework-managed `NonNullConstraint`.
pub fn is_managed_check_name(check_name : String) -> Bool {
  check_name.has_prefix("axiom_nn_")
}

///|
fn unquote_ident(raw : String) -> String {
  let s = raw.trim().to_owned()
  if s.length() >= 2 && s.has_prefix("\"") && s.has_suffix("\"") {
    s[1:s.length() - 1].to_owned().replace_all(old="\"\"", new="\"")
  } else {
    s
  }
}

///|
/// Extracts the indexed column list and optional WHERE clause from a SQLite or PostgreSQL
/// `CREATE [UNIQUE] INDEX ... (...) [WHERE ...]` definition string.
fn parse_index_columns_and_where(def : String) -> (Array[String], String?) {
  let chars = def.to_array()
  let n = chars.length()
  // Find the first '(' outside quotes (start of column list)
  let mut lparen = -1
  let mut in_single = false
  let mut in_double = false
  for i = 0; i < n; i = i + 1 {
    let c = chars[i]
    if in_single {
      if c == '\'' {
        in_single = false
      }
      continue
    }
    if in_double {
      if c == '\u{22}' {
        in_double = false
      }
      continue
    }
    if c == '\'' {
      in_single = true
    } else if c == '\u{22}' {
      in_double = true
    } else if c == '(' {
      lparen = i
      break
    }
  }
  if lparen < 0 {
    return ([], None)
  }
  let mut depth = 0
  let mut rparen = -1
  in_single = false
  in_double = false
  for i = lparen; i < n; i = i + 1 {
    let c = chars[i]
    if in_single {
      if c == '\'' {
        in_single = false
      }
      continue
    }
    if in_double {
      if c == '\u{22}' {
        in_double = false
      }
      continue
    }
    if c == '\'' {
      in_single = true
    } else if c == '\u{22}' {
      in_double = true
    } else if c == '(' {
      depth = depth + 1
    } else if c == ')' {
      depth = depth - 1
      if depth == 0 {
        rparen = i
        break
      }
    }
  }
  if rparen < 0 {
    return ([], None)
  }
  let col_str = def[lparen + 1:rparen].to_owned()
  let cols : Array[String] = []
  for part in col_str.split(",") {
    let p = part.trim().to_owned()
    if p.length() > 0 {
      cols.push(unquote_ident(p))
    }
  }
  let tail = def[rparen + 1:].to_owned().trim().to_owned()
  let tail_upper = ascii_to_upper(tail)
  let where_opt : String? = if tail_upper.has_prefix("WHERE ") {
    Some(tail[6:].to_owned().trim().to_owned())
  } else {
    None
  }
  (cols, where_opt)
}

///|
/// Normalizes a SQL boolean predicate (index WHERE or CHECK clause) across SQLite and PostgreSQL
/// catalog formatting differences (stripping PG `::type` casts, identifier double-quotes,
/// redundant grouping parentheses, and normalizing whitespace and keyword casing).
pub fn normalize_sql_predicate(raw : String) -> String {
  let chars = raw.to_array()
  let n = chars.length()
  let buf = StringBuilder()
  let mut i = 0
  while i < n {
    let c = chars[i]
    // Preserve single-quoted string literals verbatim
    if c == '\'' {
      buf.write_char('\'')
      i = i + 1
      while i < n {
        let ch = chars[i]
        buf.write_char(ch)
        if ch == '\'' {
          if i + 1 < n && chars[i + 1] == '\'' {
            buf.write_char('\'')
            i = i + 2
            continue
          }
          i = i + 1
          break
        }
        i = i + 1
      }
      continue
    }
    // Strip PG explicit type casts like ::text, ::bigint, ::double precision, ::character varying
    if c == ':' && i + 1 < n && chars[i + 1] == ':' {
      i = i + 2
      while i < n &&
            (is_ident_char(chars[i]) || chars[i] == '[' || chars[i] == ']') {
        i = i + 1
      }
      // Handle two-word PG type names like "double precision" or "character varying"
      let mut peek = i
      while peek < n && chars[peek] == ' ' {
        peek = peek + 1
      }
      let word_start = peek
      while peek < n && is_ident_char(chars[peek]) {
        peek = peek + 1
      }
      let next_word = ascii_to_lower(raw[word_start:peek].to_owned())
      if next_word == "precision" || next_word == "varying" {
        i = peek
      }
      continue
    }
    // Unquote double-quoted identifiers
    if c == '\u{22}' {
      i = i + 1
      while i < n {
        if chars[i] == '\u{22}' {
          if i + 1 < n && chars[i + 1] == '\u{22}' {
            buf.write_char('\u{22}')
            i = i + 2
            continue
          }
          i = i + 1
          break
        }
        buf.write_char(chars[i])
        i = i + 1
      }
      continue
    }
    // Strip parentheses around grouping expressions (PG aggressively parenthesizes WHERE/CHECK)
    if c == '(' || c == ')' {
      buf.write_char(' ')
      i = i + 1
      continue
    }
    buf.write_char(c)
    i = i + 1
  }
  // Uppercase SQL keywords outside string literals and collapse spaces
  let cleaned = collapse_whitespace(buf.to_string())
  let c2 = cleaned.to_array()
  let m = c2.length()
  let out = StringBuilder()
  let mut j = 0
  while j < m {
    if c2[j] == '\'' {
      out.write_char('\'')
      j = j + 1
      while j < m {
        out.write_char(c2[j])
        if c2[j] == '\'' {
          if j + 1 < m && c2[j + 1] == '\'' {
            out.write_char('\'')
            j = j + 2
            continue
          }
          j = j + 1
          break
        }
        j = j + 1
      }
      continue
    }
    if is_ident_char(c2[j]) {
      let start = j
      while j < m && is_ident_char(c2[j]) {
        j = j + 1
      }
      let tok = cleaned[start:j].to_owned()
      let upper = ascii_to_upper(tok)
      match upper {
        "AND"
        | "OR"
        | "NOT"
        | "IS"
        | "NULL"
        | "IN"
        | "LIKE"
        | "TRUE"
        | "FALSE"
        | "CHECK" => out.write_string(upper)
        _ => out.write_string(tok)
      }
      continue
    }
    out.write_char(c2[j])
    j = j + 1
  }
  let res = collapse_whitespace(out.to_string())
  // Normalize PG `<>` vs `!=`
  res.replace_all(old="<>", new="!=")
}

///|
/// Checks whether a live catalog index matches a declared `ManagedConstraintSpec`
/// (exact unique flag, ordered columns, and normalized WHERE predicate).
pub fn catalog_index_matches_spec(
  schema_dialect : @storage.SchemaDialect,
  spec : @storage.ManagedConstraintSpec,
  col_by_prop : Map[String, @storage.ColumnMapping],
  actual : CatalogIndex,
) -> Bool raise MigrationError {
  if !actual.is_unique {
    return false
  }
  let expected_ddl = @storage.compile_managed_constraint_ddl(
    schema_dialect, spec, col_by_prop,
  ) catch {
    err => raise MigrationError::Storage(err)
  }
  let (exp_cols, exp_where) = parse_index_columns_and_where(expected_ddl)
  let (act_cols, act_where) = parse_index_columns_and_where(actual.definition)
  if exp_cols != act_cols {
    return false
  }
  match (exp_where, act_where) {
    (None, None) => true
    (Some(ew), Some(aw)) =>
      normalize_sql_predicate(ew) == normalize_sql_predicate(aw)
    _ => false
  }
}

///|
/// Checks whether a live catalog CHECK constraint matches a declared `NonNullConstraint` spec.
pub fn catalog_check_matches_spec(
  spec : @storage.ManagedConstraintSpec,
  actual : CatalogCheckConstraint,
) -> Bool {
  if spec.columns.length() != 1 {
    return false
  }
  let expected = normalize_sql_predicate(
    "CHECK (" + spec.columns[0] + " IS NOT NULL)",
  )
  let got = normalize_sql_predicate(actual.definition)
  expected == got
}
