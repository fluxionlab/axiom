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
  /// The triggers and views of a SQLite database, oldest first.
  priv sqlite_dependents : Array[CatalogDependent]
}

///|
/// A trigger or a view of a SQLite database, with the statement that made it.
#derive(Eq, Debug)
priv struct CatalogDependent {
  /// `trigger` or `view`.
  kind : String
  name : String
  /// The table or view a trigger is on; a view's own name.
  table_name : String
  definition : String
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
fn strip_column_constraint_clauses(field_type : String) -> String {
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
fn canonical_sqlite_column_type(field_type : String) -> String {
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
fn postgres_type_lookup_name(field_type : String) -> String {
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
fn parse_positive_int32_ascii(s : String) -> Int32? {
  let trimmed = s.trim().to_owned()
  let chars = trimmed.to_array()
  if chars.length() == 0 {
    return None
  }
  let mut acc : Int64 = 0L
  for c in chars {
    if c < '0' || c > '9' {
      return None
    }
    acc = acc * 10L + (c.to_int() - '0'.to_int()).to_int64()
    if acc > 100000L {
      return None
    }
  }
  Some(acc.to_int())
}

///|
/// Extracts `(precision, scale)` from a SQL `NUMERIC(p, s)` or `DECIMAL(p, s)` type string.
fn parse_numeric_precision_scale(field_type : String) -> (Int32, Int32)? {
  let base = ascii_to_lower(strip_column_constraint_clauses(field_type))
  let lp = match base.find("(") {
    Some(i) => i
    None => return None
  }
  let head = base[:lp].to_owned().trim().to_owned()
  if head != "numeric" && head != "decimal" {
    return None
  }
  let rp = match base.find(")") {
    Some(i) if i > lp => i
    _ => return None
  }
  let inner = base[lp + 1:rp].to_owned()
  let parts = inner.split(",").collect()
  if parts.length() == 2 {
    match
      (
        parse_positive_int32_ascii(parts[0].to_owned()),
        parse_positive_int32_ascii(parts[1].to_owned()),
      ) {
      (Some(p), Some(s)) => Some((p, s))
      _ => None
    }
  } else if parts.length() == 1 {
    match parse_positive_int32_ascii(parts[0].to_owned()) {
      Some(p) => Some((p, 0))
      None => None
    }
  } else {
    None
  }
}

///|
fn sql_value_opt_int32(val : @driver.SqlValue?) -> Int32? {
  match val {
    Some(@driver.SqlValue::Int(n)) => Some(n.to_int())
    Some(@driver.SqlValue::Text(s)) => parse_positive_int32_ascii(s)
    _ => None
  }
}

///|
/// Resolves a PostgreSQL column type DDL fragment to its canonical catalog type:
/// `pg_type.typname` (matching `information_schema.columns.udt_name`), preserving
/// explicit `numeric(p,s)` precision and scale for `Decimal(p, s)` columns.
async fn resolve_pg_regtype(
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
      Some(@driver.SqlValue::Text(s)) => {
        if s == "numeric" {
          match parse_numeric_precision_scale(declared_type) {
            Some((p, sc)) =>
              return "numeric(" + p.to_string() + "," + sc.to_string() + ")"
            None => ()
          }
        }
        return s
      }
      _ => ()
    }
  }
  match parse_numeric_precision_scale(declared_type) {
    Some((p, sc)) => "numeric(" + p.to_string() + "," + sc.to_string() + ")"
    None => ascii_to_lower(lookup)
  }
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
  let sqlite_dependents : Array[CatalogDependent] = []
  match dialect {
    @driver.Dialect::Sqlite => {
      let dependent_rows = run_query(
        "SELECT type, name, tbl_name, sql FROM sqlite_master WHERE type IN ('trigger', 'view') ORDER BY rowid",
        [],
      ) catch {
        err => raise lift_catalog_error(err)
      }
      for row in dependent_rows {
        if (
            row.get("type"),
            row.get("name"),
            row.get("tbl_name"),
            row.get("sql"),
          )
          is (
            Some(Text(kind)),
            Some(Text(name)),
            Some(Text(table_name)),
            Some(Text(definition)),
          ) {
          sqlite_dependents.push({ kind, name, table_name, definition, })
        }
      }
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
        "SELECT table_name, column_name, udt_name, data_type, is_nullable, numeric_precision, numeric_scale FROM information_schema.columns WHERE table_schema = 'public' ORDER BY table_name, ordinal_position",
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
        let normalized_type = if udt == "numeric" {
          match
            (
              sql_value_opt_int32(crow.get("numeric_precision")),
              sql_value_opt_int32(crow.get("numeric_scale")),
            ) {
            (Some(p), Some(s)) =>
              "numeric(" + p.to_string() + "," + s.to_string() + ")"
            _ => udt
          }
        } else {
          udt
        }
        match tables.get(tname) {
          Some(tbl) => {
            tbl.column_order.push(cname)
            tbl.columns.set(cname, {
              name: cname,
              raw_type: raw_dt,
              normalized_type,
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
  { dialect, tables, table_names, sqlite_dependents, }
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
    @driver.DriverError::CheckViolation(constraint~, message~) =>
      MigrationError::Driver(
        @driver.DriverError::CheckViolation(constraint~, message~),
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
async fn introspect_database_catalog_in_tx(
  tx : &@driver.TransactionConn,
) -> DatabaseCatalog raise MigrationError {
  introspect_catalog_with_query(tx.dialect(), async fn(sql, params) {
    tx.query(sql, params)
  })
}

///|
/// Returns true if the catalog contains any non-migration-control table (indicating an
/// already-initialized or legacy database rather than a fresh empty database).
fn has_existing_database_state(catalog : DatabaseCatalog) -> Bool {
  for tname in catalog.table_names {
    if tname != migration_manifest_table_name &&
      tname != "_MigrationRunState_" &&
      tname != "_MigrationOpLog_" &&
      tname != migration_lock_table_name {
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
fn classify_managed_index_name(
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
/// Returns the managed constraint kind for a physical catalog CHECK constraint name,
/// or `None` for non-managed CHECK constraints.
fn classify_managed_check_name(
  check_name : String,
) -> @storage.ManagedConstraintKind? {
  if check_name.has_prefix("axiom_nn_") {
    Some(@storage.ManagedConstraintKind::NonNull)
  } else if check_name.has_prefix("axiom_chk_") {
    Some(@storage.ManagedConstraintKind::Check)
  } else {
    None
  }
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
  let mut tail = def[rparen + 1:].to_owned().trim().to_owned()
  let tail_upper_init = ascii_to_upper(tail)
  // Skip optional PostgreSQL index storage options `WITH (...)` before `WHERE ...` (e.g. HNSW)
  if tail_upper_init.has_prefix("WITH ") || tail_upper_init.has_prefix("WITH(") {
    let tchars = tail.to_array()
    let mut k = 4
    while k < tchars.length() && tchars[k] != '(' {
      k = k + 1
    }
    if k < tchars.length() && tchars[k] == '(' {
      let mut wdepth = 0
      while k < tchars.length() {
        if tchars[k] == '(' {
          wdepth = wdepth + 1
        } else if tchars[k] == ')' {
          wdepth = wdepth - 1
          if wdepth == 0 {
            k = k + 1
            break
          }
        }
        k = k + 1
      }
      tail = tail[k:].to_owned().trim().to_owned()
    }
  }
  let tail_upper = ascii_to_upper(tail)
  let where_opt : String? = if tail_upper.has_prefix("WHERE ") {
    Some(tail[6:].to_owned().trim().to_owned())
  } else {
    None
  }
  (cols, where_opt)
}

///|
/// Extracts the lowercase index access method (`"btree"`, `"gin"`, `"hnsw"`, ...)
/// from a `CREATE [UNIQUE] INDEX ... [USING <method>] (...)` DDL or `pg_indexes.indexdef`.
/// Defaults to `"btree"` when omitted (SQLite).
fn parse_index_method(def : String) -> String {
  let chars = def.to_array()
  let n = chars.length()
  let mut lparen = n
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
  let prefix = def[:lparen].to_owned()
  let upper = ascii_to_upper(prefix)
  let using_pos = find_word_outside_parens(upper, "USING")
  if using_pos < 0 {
    return "btree"
  }
  let after = prefix[using_pos + 5:].to_owned().trim().to_owned()
  let achars = after.to_array()
  let buf = StringBuilder()
  for c in achars {
    if is_ident_char(c) {
      buf.write_char(c)
    } else {
      break
    }
  }
  let m = ascii_to_lower(buf.to_string())
  if m.length() == 0 {
    "btree"
  } else {
    m
  }
}

///|
/// Normalizes a single index column entry (handles `"col"`, `"col" opclass`, `col opclass`)
/// for cross-dialect secondary index comparison.
fn normalize_index_col_entry(raw : String) -> String {
  let trimmed = collapse_whitespace(raw)
  let chars = trimmed.to_array()
  let n = chars.length()
  if n == 0 {
    return ""
  }
  if chars[0] == '\u{22}' {
    let buf = StringBuilder()
    let mut i = 1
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
    let rest = trimmed[i:].to_owned().trim().to_owned()
    if rest.length() > 0 {
      buf.to_string() + " " + ascii_to_lower(rest)
    } else {
      buf.to_string()
    }
  } else {
    let parts = trimmed.split(" ").collect()
    if parts.length() <= 1 {
      trimmed
    } else {
      let rest_parts : Array[String] = []
      for idx = 1; idx < parts.length(); idx = idx + 1 {
        let p = parts[idx].to_owned()
        if p.length() > 0 {
          rest_parts.push(ascii_to_lower(p))
        }
      }
      parts[0].to_owned() + " " + rest_parts.join(" ")
    }
  }
}

///|
priv enum PredToken {
  LParen
  RParen
  LBracket
  RBracket
  Comma
  Ident(String)
  Str(String)
  Num(String)
  Op(String)
}

///|
fn is_digit_char(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
fn is_numeric_literal_str(s : String) -> Bool {
  let chars = s.to_array()
  let n = chars.length()
  if n == 0 {
    return false
  }
  let mut i = 0
  if chars[0] == '-' || chars[0] == '+' {
    i = 1
    if i >= n {
      return false
    }
  }
  let mut digits = 0
  let mut saw_dot = false
  while i < n {
    let c = chars[i]
    if is_digit_char(c) {
      digits = digits + 1
    } else if c == '.' && !saw_dot {
      saw_dot = true
    } else {
      return false
    }
    i = i + 1
  }
  digits > 0
}

///|
fn is_pg_numeric_cast_type(cast_lower : String) -> Bool {
  match cast_lower {
    "integer"
    | "int"
    | "int2"
    | "int4"
    | "int8"
    | "bigint"
    | "smallint"
    | "numeric"
    | "decimal"
    | "real"
    | "double precision"
    | "float4"
    | "float8" => true
    _ => false
  }
}

///|
fn format_sql_str_literal(val : String) -> String {
  "'" + val.replace_all(old="'", new="''") + "'"
}

///|
fn tokenize_sql_predicate(raw : String) -> Array[PredToken] {
  let chars = raw.to_array()
  let n = chars.length()
  let tokens : Array[PredToken] = []
  let mut i = 0
  while i < n {
    let c = chars[i]
    if c == ' ' || c == '\t' || c == '\n' || c == '\r' {
      i = i + 1
      continue
    }
    // PostgreSQL type cast: ::type [precision|varying] [(...)] [[]]
    if c == ':' && i + 1 < n && chars[i + 1] == ':' {
      i = i + 2
      while i < n && (chars[i] == ' ' || chars[i] == '\t') {
        i = i + 1
      }
      let type_start = i
      while i < n && is_ident_char(chars[i]) {
        i = i + 1
      }
      let mut cast_name = ascii_to_lower(raw[type_start:i].to_owned())
      // Check two-word PG type names ("double precision", "character varying")
      let mut peek = i
      while peek < n && chars[peek] == ' ' {
        peek = peek + 1
      }
      let w2_start = peek
      while peek < n && is_ident_char(chars[peek]) {
        peek = peek + 1
      }
      let w2 = ascii_to_lower(raw[w2_start:peek].to_owned())
      if w2 == "precision" || w2 == "varying" {
        cast_name = cast_name + " " + w2
        i = peek
      }
      // Optional type modifier (...)
      if i < n && chars[i] == '(' {
        let mut depth = 0
        while i < n {
          if chars[i] == '(' {
            depth = depth + 1
          } else if chars[i] == ')' {
            depth = depth - 1
            if depth == 0 {
              i = i + 1
              break
            }
          }
          i = i + 1
        }
      }
      // Optional array brackets []
      while i + 1 < n && chars[i] == '[' && chars[i + 1] == ']' {
        i = i + 2
      }
      // If PG encoded a negative/typed numeric literal as '-5'::integer, upgrade Str to Num
      if is_pg_numeric_cast_type(cast_name) && tokens.length() > 0 {
        let last_idx = tokens.length() - 1
        match tokens[last_idx] {
          PredToken::Str(s) if is_numeric_literal_str(s) =>
            tokens[last_idx] = PredToken::Num(s)
          _ => ()
        }
      }
      continue
    }
    // PostgreSQL E'...' escape string literal
    if (c == 'E' || c == 'e') && i + 1 < n && chars[i + 1] == '\'' {
      i = i + 2
      let buf = StringBuilder()
      while i < n {
        let ch = chars[i]
        if ch == '\\' && i + 1 < n {
          let next_ch = chars[i + 1]
          match next_ch {
            '\\' => buf.write_char('\\')
            '\'' => buf.write_char('\'')
            'n' => buf.write_char('\n')
            'r' => buf.write_char('\r')
            't' => buf.write_char('\t')
            _ => buf.write_char(next_ch)
          }
          i = i + 2
          continue
        }
        if ch == '\'' {
          if i + 1 < n && chars[i + 1] == '\'' {
            buf.write_char('\'')
            i = i + 2
            continue
          }
          i = i + 1
          break
        }
        buf.write_char(ch)
        i = i + 1
      }
      tokens.push(PredToken::Str(buf.to_string()))
      continue
    }
    // Standard SQL single-quoted string literal
    if c == '\'' {
      i = i + 1
      let buf = StringBuilder()
      while i < n {
        let ch = chars[i]
        if ch == '\'' {
          if i + 1 < n && chars[i + 1] == '\'' {
            buf.write_char('\'')
            i = i + 2
            continue
          }
          i = i + 1
          break
        }
        buf.write_char(ch)
        i = i + 1
      }
      tokens.push(PredToken::Str(buf.to_string()))
      continue
    }
    // Double-quoted SQL identifier
    if c == '\u{22}' {
      i = i + 1
      let buf = StringBuilder()
      while i < n {
        let ch = chars[i]
        if ch == '\u{22}' {
          if i + 1 < n && chars[i + 1] == '\u{22}' {
            buf.write_char('\u{22}')
            i = i + 2
            continue
          }
          i = i + 1
          break
        }
        buf.write_char(ch)
        i = i + 1
      }
      tokens.push(PredToken::Ident(buf.to_string()))
      continue
    }
    if c == '(' {
      tokens.push(PredToken::LParen)
      i = i + 1
      continue
    }
    if c == ')' {
      tokens.push(PredToken::RParen)
      i = i + 1
      continue
    }
    if c == '[' {
      tokens.push(PredToken::LBracket)
      i = i + 1
      continue
    }
    if c == ']' {
      tokens.push(PredToken::RBracket)
      i = i + 1
      continue
    }
    if c == ',' {
      tokens.push(PredToken::Comma)
      i = i + 1
      continue
    }
    // Multi-char operators: !~~, ~~, <>, !=, <=, >=
    if c == '!' && i + 2 < n && chars[i + 1] == '~' && chars[i + 2] == '~' {
      tokens.push(PredToken::Op("!~~"))
      i = i + 3
      continue
    }
    if c == '~' && i + 1 < n && chars[i + 1] == '~' {
      tokens.push(PredToken::Op("~~"))
      i = i + 2
      continue
    }
    if (c == '<' && i + 1 < n && chars[i + 1] == '>') ||
      (c == '!' && i + 1 < n && chars[i + 1] == '=') {
      tokens.push(PredToken::Op("<>"))
      i = i + 2
      continue
    }
    if c == '<' && i + 1 < n && chars[i + 1] == '=' {
      tokens.push(PredToken::Op("<="))
      i = i + 2
      continue
    }
    if c == '>' && i + 1 < n && chars[i + 1] == '=' {
      tokens.push(PredToken::Op(">="))
      i = i + 2
      continue
    }
    if c == '=' || c == '<' || c == '>' {
      tokens.push(PredToken::Op(raw[i:i + 1].to_owned()))
      i = i + 1
      continue
    }
    // Numeric literal (including optional leading '-' when unary)
    if is_digit_char(c) ||
      (c == '-' && i + 1 < n && is_digit_char(chars[i + 1])) {
      let start = i
      if c == '-' {
        i = i + 1
      }
      while i < n && is_digit_char(chars[i]) {
        i = i + 1
      }
      if i < n && chars[i] == '.' && i + 1 < n && is_digit_char(chars[i + 1]) {
        i = i + 1
        while i < n && is_digit_char(chars[i]) {
          i = i + 1
        }
      }
      tokens.push(PredToken::Num(raw[start:i].to_owned()))
      continue
    }
    // Unquoted identifier or keyword
    if is_ident_char(c) {
      let start = i
      while i < n && is_ident_char(chars[i]) {
        i = i + 1
      }
      tokens.push(PredToken::Ident(raw[start:i].to_owned()))
      continue
    }
    // Preserve any unexpected character as a distinct operator token so unknown syntax never collides
    tokens.push(PredToken::Op(raw[i:i + 1].to_owned()))
    i = i + 1
  }
  tokens
}

///|
priv struct PredParser {
  tokens : Array[PredToken]
  mut pos : Int32
}

///|
fn PredParser::peek(self : PredParser) -> PredToken? {
  if self.pos < self.tokens.length() {
    Some(self.tokens[self.pos])
  } else {
    None
  }
}

///|
fn PredParser::peek_at(self : PredParser, offset : Int32) -> PredToken? {
  let idx = self.pos + offset
  if idx >= 0 && idx < self.tokens.length() {
    Some(self.tokens[idx])
  } else {
    None
  }
}

///|
fn PredParser::advance(self : PredParser) -> PredToken? {
  if self.pos < self.tokens.length() {
    let t = self.tokens[self.pos]
    self.pos = self.pos + 1
    Some(t)
  } else {
    None
  }
}

///|
fn PredParser::is_kw(self : PredParser, kw_upper : String) -> Bool {
  match self.peek() {
    Some(PredToken::Ident(s)) => ascii_to_upper(s) == kw_upper
    _ => false
  }
}

///|
fn PredParser::consume_kw(self : PredParser, kw_upper : String) -> Bool {
  if self.is_kw(kw_upper) {
    self.pos = self.pos + 1
    true
  } else {
    false
  }
}

///|
fn PredParser::consume_lparen(self : PredParser) -> Bool {
  match self.peek() {
    Some(PredToken::LParen) => {
      self.pos = self.pos + 1
      true
    }
    _ => false
  }
}

///|
fn PredParser::consume_rparen(self : PredParser) -> Bool {
  match self.peek() {
    Some(PredToken::RParen) => {
      self.pos = self.pos + 1
      true
    }
    _ => false
  }
}

///|
fn PredParser::consume_comma(self : PredParser) -> Bool {
  match self.peek() {
    Some(PredToken::Comma) => {
      self.pos = self.pos + 1
      true
    }
    _ => false
  }
}

///|
fn PredParser::next_starts_comparison(self : PredParser) -> Bool {
  match self.peek() {
    Some(PredToken::Op(_)) => true
    Some(PredToken::Ident(s)) => {
      let u = ascii_to_upper(s)
      if u == "IS" || u == "IN" || u == "LIKE" {
        true
      } else if u == "NOT" {
        match self.peek_at(1) {
          Some(PredToken::Ident(s2)) => {
            let u2 = ascii_to_upper(s2)
            u2 == "IN" || u2 == "LIKE"
          }
          _ => false
        }
      } else {
        false
      }
    }
    _ => false
  }
}

///|
fn canonical_num_token(raw : String) -> String {
  if !raw.contains(".") {
    return raw
  }
  let chars = raw.to_array()
  let mut end = chars.length()
  while end > 0 && chars[end - 1] == '0' {
    end = end - 1
  }
  if end > 0 && chars[end - 1] == '.' {
    end = end - 1
  }
  if end == 0 {
    "0"
  } else {
    raw[0:end].to_owned()
  }
}

///|
fn PredParser::parse_scalar_atom(self : PredParser) -> String {
  if self.consume_lparen() {
    let inner = self.parse_or()
    let _ = self.consume_rparen()
    return inner
  }
  match self.advance() {
    Some(PredToken::Str(s)) => format_sql_str_literal(s)
    Some(PredToken::Num(num)) => canonical_num_token(num)
    Some(PredToken::Ident(id)) => {
      let u = ascii_to_upper(id)
      match self.peek() {
        Some(PredToken::LParen) => {
          let _ = self.consume_lparen()
          let args : Array[String] = []
          while self.pos < self.tokens.length() {
            match self.peek() {
              Some(PredToken::RParen) => {
                self.pos = self.pos + 1
                break
              }
              _ => {
                args.push(self.parse_scalar_value())
                let _ = self.consume_comma()
              }
            }
          }
          u + "(" + args.join(", ") + ")"
        }
        _ =>
          match u {
            "TRUE" | "FALSE" | "NULL" => u
            _ => id
          }
      }
    }
    Some(PredToken::Op("-")) => {
      let operand = self.parse_scalar_atom()
      "(-" + operand + ")"
    }
    Some(PredToken::Op(op)) => op
    Some(PredToken::LParen) => "("
    Some(PredToken::RParen) => ")"
    Some(PredToken::LBracket) => "["
    Some(PredToken::RBracket) => "]"
    Some(PredToken::Comma) => ","
    None => ""
  }
}

///|
fn PredParser::parse_scalar_value(self : PredParser) -> String {
  let mut lhs = self.parse_scalar_atom()
  while self.pos < self.tokens.length() {
    match self.peek() {
      Some(PredToken::Op(op)) if op == "+" ||
        op == "-" ||
        op == "*" ||
        op == "/" ||
        op == "%" => {
        self.pos = self.pos + 1
        let rhs = self.parse_scalar_atom()
        lhs = "(" + lhs + " " + op + " " + rhs + ")"
      }
      _ => break
    }
  }
  lhs
}

///|
fn PredParser::parse_paren_value_list(self : PredParser) -> Array[String] {
  let vals : Array[String] = []
  let _ = self.consume_lparen()
  while self.pos < self.tokens.length() {
    match self.peek() {
      Some(PredToken::RParen) => {
        self.pos = self.pos + 1
        break
      }
      _ => {
        vals.push(self.parse_scalar_value())
        let _ = self.consume_comma()
      }
    }
  }
  vals
}

///|
fn PredParser::parse_pg_array_values(self : PredParser) -> Array[String] {
  let vals : Array[String] = []
  let _ = self.consume_lparen()
  let _ = self.consume_kw("ARRAY")
  match self.peek() {
    Some(PredToken::LBracket) => self.pos = self.pos + 1
    _ => ()
  }
  while self.pos < self.tokens.length() {
    match self.peek() {
      Some(PredToken::RBracket) => {
        self.pos = self.pos + 1
        break
      }
      _ => {
        vals.push(self.parse_scalar_value())
        let _ = self.consume_comma()
      }
    }
  }
  let _ = self.consume_rparen()
  vals
}

///|
fn PredParser::parse_comparison_tail(self : PredParser, lhs : String) -> String {
  if self.consume_kw("IS") {
    if self.consume_kw("NOT") {
      let _ = self.consume_kw("NULL")
      return lhs + " IS NOT NULL"
    }
    let _ = self.consume_kw("NULL")
    return lhs + " IS NULL"
  }
  if self.consume_kw("IN") {
    let vals = self.parse_paren_value_list()
    if vals.length() == 1 {
      return lhs + " = " + vals[0]
    }
    return lhs + " IN (" + vals.join(", ") + ")"
  }
  if self.is_kw("NOT") {
    match self.peek_at(1) {
      Some(PredToken::Ident(s2)) => {
        let u2 = ascii_to_upper(s2)
        if u2 == "IN" {
          self.pos = self.pos + 2
          let vals = self.parse_paren_value_list()
          if vals.length() == 1 {
            return lhs + " <> " + vals[0]
          }
          return lhs + " NOT IN (" + vals.join(", ") + ")"
        } else if u2 == "LIKE" {
          self.pos = self.pos + 2
          let pat = self.parse_scalar_value()
          if self.consume_kw("ESCAPE") {
            let esc = self.parse_scalar_value()
            return lhs + " NOT LIKE " + pat + " ESCAPE " + esc
          }
          return lhs + " NOT LIKE " + pat
        }
      }
      _ => ()
    }
  }
  if self.consume_kw("LIKE") {
    let pat = self.parse_scalar_value()
    if self.consume_kw("ESCAPE") {
      let esc = self.parse_scalar_value()
      return lhs + " LIKE " + pat + " ESCAPE " + esc
    }
    return lhs + " LIKE " + pat
  }
  match self.peek() {
    Some(PredToken::Op("~~")) => {
      self.pos = self.pos + 1
      if self.consume_kw("LIKE_ESCAPE") {
        let _ = self.consume_lparen()
        let pat = self.parse_scalar_value()
        let _ = self.consume_comma()
        let esc = self.parse_scalar_value()
        let _ = self.consume_rparen()
        return lhs + " LIKE " + pat + " ESCAPE " + esc
      }
      let pat = self.parse_scalar_value()
      lhs + " LIKE " + pat
    }
    Some(PredToken::Op("!~~")) => {
      self.pos = self.pos + 1
      if self.consume_kw("LIKE_ESCAPE") {
        let _ = self.consume_lparen()
        let pat = self.parse_scalar_value()
        let _ = self.consume_comma()
        let esc = self.parse_scalar_value()
        let _ = self.consume_rparen()
        return lhs + " NOT LIKE " + pat + " ESCAPE " + esc
      }
      let pat = self.parse_scalar_value()
      lhs + " NOT LIKE " + pat
    }
    Some(PredToken::Op("=")) => {
      self.pos = self.pos + 1
      if self.consume_kw("ANY") {
        let vals = self.parse_pg_array_values()
        if vals.length() == 1 {
          return lhs + " = " + vals[0]
        }
        return lhs + " IN (" + vals.join(", ") + ")"
      }
      let rhs = self.parse_scalar_value()
      lhs + " = " + rhs
    }
    Some(PredToken::Op("<>")) => {
      self.pos = self.pos + 1
      if self.consume_kw("ALL") {
        let vals = self.parse_pg_array_values()
        if vals.length() == 1 {
          return lhs + " <> " + vals[0]
        }
        return lhs + " NOT IN (" + vals.join(", ") + ")"
      }
      let rhs = self.parse_scalar_value()
      lhs + " <> " + rhs
    }
    Some(PredToken::Op(op)) => {
      self.pos = self.pos + 1
      let rhs = self.parse_scalar_value()
      lhs + " " + op + " " + rhs
    }
    _ => lhs
  }
}

///|
fn PredParser::parse_primary(self : PredParser) -> String {
  if self.consume_lparen() {
    let inner = self.parse_or()
    let _ = self.consume_rparen()
    if self.next_starts_comparison() {
      return self.parse_comparison_tail(inner)
    }
    return inner
  }
  let lhs = self.parse_scalar_value()
  if self.next_starts_comparison() {
    self.parse_comparison_tail(lhs)
  } else {
    lhs
  }
}

///|
fn PredParser::parse_not(self : PredParser) -> String {
  if self.consume_kw("NOT") {
    let inner = self.parse_not()
    "(NOT " + inner + ")"
  } else {
    self.parse_primary()
  }
}

///|
fn PredParser::parse_and(self : PredParser) -> String {
  let mut left = self.parse_not()
  while self.consume_kw("AND") {
    let right = self.parse_not()
    left = "(" + left + " AND " + right + ")"
  }
  left
}

///|
fn PredParser::parse_or(self : PredParser) -> String {
  let mut left = self.parse_and()
  while self.consume_kw("OR") {
    let right = self.parse_and()
    left = "(" + left + " OR " + right + ")"
  }
  left
}

///|
/// Parses and canonicalizes a SQL boolean predicate (index `WHERE` or table `CHECK` clause)
/// across SQLite and PostgreSQL catalog formatting differences while strictly preserving
/// boolean operator precedence (`NOT` > `AND` > `OR`).
/// Rewrites PostgreSQL catalog deparsings (`= ANY (ARRAY[...])`, `<> ALL (ARRAY[...])`,
/// `~~ like_escape(pat, esc)`, `'-5'::integer`, `(1.5)::double precision`, single-element `IN`/`NOT IN`)
/// to a single canonical form without stripping semantically meaningful parentheses.
fn normalize_sql_predicate(raw : String) -> String {
  let tokens = tokenize_sql_predicate(raw)
  if tokens.length() == 0 {
    return ""
  }
  let parser : PredParser = { tokens, pos: 0, }
  let _ = parser.consume_kw("CHECK")
  let parsed = parser.parse_or()
  // Preserve any trailing unconsumed tokens so malformed/unknown syntax never falsely matches
  if parser.pos < parser.tokens.length() {
    let extra : Array[String] = [parsed]
    while parser.pos < parser.tokens.length() {
      extra.push(parser.parse_scalar_value())
    }
    return extra.join(" ")
  }
  parsed
}

///|
/// Checks whether a live catalog index matches a declared `ManagedConstraintSpec`
/// (exact unique flag, ordered columns, and normalized WHERE predicate).
fn catalog_index_matches_spec(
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
/// Checks whether a live catalog index matches a declared `ManagedIndexSpec`
/// (exact unique flag, access method `btree`/`gin`/`hnsw`, ordered columns, and normalized WHERE predicate).
fn catalog_secondary_index_matches_spec(
  schema_dialect : @storage.SchemaDialect,
  spec : @storage.ManagedIndexSpec,
  col_by_prop : Map[String, @storage.ColumnMapping],
  actual : CatalogIndex,
) -> Bool raise MigrationError {
  if actual.is_unique != spec.unique {
    return false
  }
  let expected_ddl = @storage.compile_managed_index_ddl(
    schema_dialect, spec, col_by_prop,
  ) catch {
    @storage.StorageError::Unsupported(reason) =>
      raise MigrationError::DialectCapability(
        dialect=schema_dialect.dialect,
        operation="create-managed-index",
        reason~,
      )
    err => raise MigrationError::Storage(err)
  }
  let exp_method = parse_index_method(expected_ddl)
  let act_method = parse_index_method(actual.definition)
  if exp_method != act_method {
    return false
  }
  let (exp_cols_raw, exp_where) = parse_index_columns_and_where(expected_ddl)
  let (act_cols_raw, act_where) = parse_index_columns_and_where(
    actual.definition,
  )
  let exp_cols = exp_cols_raw.map(normalize_index_col_entry)
  let act_cols = act_cols_raw.map(normalize_index_col_entry)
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
fn extract_check_clause_body(constraint_ddl : String) -> String {
  let upper = ascii_to_upper(constraint_ddl)
  let pos = find_word_outside_parens(upper, "CHECK")
  if pos >= 0 {
    constraint_ddl[pos:].to_owned().trim().to_owned()
  } else {
    constraint_ddl
  }
}

///|
/// Checks whether a live catalog CHECK constraint matches a declared `NonNullConstraint`
/// or `CheckConstraint` spec.
fn catalog_check_matches_spec(
  schema_dialect : @storage.SchemaDialect,
  spec : @storage.ManagedConstraintSpec,
  col_by_prop : Map[String, @storage.ColumnMapping],
  actual : CatalogCheckConstraint,
) -> Bool raise MigrationError {
  match spec.kind {
    @storage.ManagedConstraintKind::NonNull => {
      if spec.columns.length() != 1 {
        return false
      }
      let expected = normalize_sql_predicate(
        "CHECK (" + spec.columns[0] + " IS NOT NULL)",
      )
      let got = normalize_sql_predicate(actual.definition)
      expected == got
    }
    @storage.ManagedConstraintKind::Check => {
      let expected_ddl = @storage.compile_managed_constraint_ddl(
        schema_dialect, spec, col_by_prop,
      ) catch {
        @storage.StorageError::Unsupported(_) => return false
        err => raise MigrationError::Storage(err)
      }
      let expected = normalize_sql_predicate(
        extract_check_clause_body(expected_ddl),
      )
      let got = normalize_sql_predicate(actual.definition)
      expected == got
    }
    _ => false
  }
}
