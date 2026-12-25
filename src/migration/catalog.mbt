///|
/// Live catalog metadata for a single column in SQLite or PostgreSQL.
#derive(Eq, Debug)
pub(all) struct CatalogColumn {
  name : String
  raw_type : String
  normalized_type : String
  not_null : Bool
  /// Of a column for text of PostgreSQL that has another than the database.
  collation : String?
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
  /// Whether a name without a table here may be found in another schema: `@own_schema.goes_on`.
  priv goes_on : Bool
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
  /// Whether it is there for this connection only.
  temporary : Bool
}

///|
fn CatalogDependent::described(self : CatalogDependent) -> String {
  "the \{if self.temporary { "temporary " } else { "" }}\{self.kind} '\{self.name}'"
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
/// The tokens of the type a column definition (without its name) begins with.
fn column_type_tokens(
  field_type : String,
  dialect : @driver.Dialect,
) -> Array[SqlToken] {
  guard sql_tokens(field_type.to_array(), dialect~) is Some(tokens) else {
    return []
  }
  match sql_find_keyword(tokens, sql_column_constraint_words, from=1) {
    Some(end) => tokens[:end].to_owned()
    None => tokens
  }
}

///|
/// A SQLite column type for comparison: in upper case, with one space between
/// words and none beside parentheses and commas.
fn canonical_sqlite_column_type(field_type : String) -> String {
  let chars = field_type.to_array()
  let out = StringBuilder()
  let mut after_symbol = true
  for token in column_type_tokens(field_type, Sqlite) {
    let symbol = token.kind is Symbol(_)
    if !symbol && !after_symbol {
      out.write_char(' ')
    }
    out.write_string(ascii_to_upper(sql_text(chars[token.start:token.end])))
    after_symbol = symbol
  }
  out.to_string()
}

///|
/// Maps PostgreSQL DDL type fragments (including serial pseudo-types) to a lookup name
/// suitable for server-side resolution via `pg_type` / `to_regtype($1)`.
fn postgres_type_lookup_name(field_type : String) -> String {
  let tokens = column_type_tokens(field_type, Postgres)
  let type_name = if tokens.is_empty() {
    ""
  } else {
    let chars = field_type.to_array()
    collapse_whitespace(
      sql_text(chars[tokens[0].start:tokens[tokens.length() - 1].end]),
    )
  }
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
  match column_type_tokens(field_type, Postgres).map(token => token.kind) {
    [
      Word(name),
      Symbol('('),
      Word(precision),
      Symbol(','),
      Word(scale),
      Symbol(')'),
    ] if ascii_to_lower(name) is ("numeric" | "decimal") =>
      match
        (
          parse_positive_int32_ascii(precision),
          parse_positive_int32_ascii(scale),
        ) {
        (Some(p), Some(s)) => Some((p, s))
        _ => None
      }
    [Word(name), Symbol('('), Word(precision), Symbol(')')] if ascii_to_lower(
        name,
      )
      is ("numeric" | "decimal") =>
      parse_positive_int32_ascii(precision).map(p => (p, 0))
    _ => None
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
/// The CHECK constraints with a name in the statement that made a SQLite table.
fn parse_sqlite_check_constraints(
  table_name : String,
  create_sql : String,
) -> Map[String, CatalogCheckConstraint] {
  let out : Map[String, CatalogCheckConstraint] = Map([])
  let chars = create_sql.to_array()
  guard sql_tokens(chars) is Some(tokens) else { return out }
  for i in 0..<tokens.length() {
    if tokens[i].is_keyword(["CONSTRAINT"]) &&
      i + 3 < tokens.length() &&
      tokens[i + 1].kind is (Word(name) | Quoted(name) | Literal(name)) &&
      tokens[i + 2].is_keyword(["CHECK"]) &&
      sql_group_end(tokens, i + 3) is Some(end) {
      let body = sql_text(chars[tokens[i + 3].start:tokens[end].end])
      out[name] = { name, table_name, definition: "CHECK " + body, }
    }
  }
  out
}

///|
async fn introspect_catalog_with_query(
  dialect : @driver.Dialect,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
) -> DatabaseCatalog raise MigrationError {
  let tables : Map[String, CatalogTable] = Map([])
  let table_names : Array[String] = []
  let sqlite_dependents : Array[CatalogDependent] = []
  match dialect {
    @driver.Dialect::Sqlite => {
      // One statement: between two of them another task could rebuild a table, and it would be
      // found without its columns. The tables come first, each with a row for every column, and
      // the triggers and views last, in the order they were made.
      let rows = run_query(
        "SELECT m.type AS kind, m.name AS name, m.tbl_name AS tbl_name, m.sql AS sql, " +
        "m.temporary AS temporary, " +
        "c.name AS column_name, c.type AS column_type, c.\"notnull\" AS not_null " +
        "FROM (SELECT type, name, tbl_name, sql, 0 AS temporary, rowid AS nr FROM sqlite_master " +
        "UNION ALL SELECT type, name, tbl_name, sql, 1, rowid FROM sqlite_temp_master " +
        "WHERE type IN ('trigger', 'view')) AS m " +
        "LEFT JOIN pragma_table_info(CASE m.type WHEN 'table' THEN m.name END, 'main') AS c " +
        "WHERE m.sql IS NOT NULL AND (m.type <> 'table' OR m.name NOT LIKE 'sqlite_%') " +
        "ORDER BY CASE m.type WHEN 'table' THEN 0 WHEN 'index' THEN 1 ELSE 2 END, m.temporary, " +
        "CASE WHEN m.type IN ('trigger', 'view') THEN m.nr END, m.name, c.cid",
        [],
      ) catch {
        err => raise lift_catalog_error(err)
      }
      let text = (row : @driver.SqlRow, column : String) => {
        row.get(column).bind(@driver.SqlValue::as_text)
      }
      for row in rows {
        guard text(row, "name") is Some(name) else { continue }
        let sql = text(row, "sql")
        if text(row, "kind") is Some("trigger" | "view" as kind) {
          if sql is Some(definition) &&
            text(row, "tbl_name") is Some(table_name) {
            sqlite_dependents.push({
              kind,
              name,
              table_name,
              definition,
              temporary: !(row.get("temporary") is Some(Int(0L))),
            })
          }
          continue
        }
        if text(row, "kind") == Some("index") {
          if sql is Some(definition) &&
            text(row, "tbl_name") is Some(table_name) &&
            tables.get(table_name) is Some(table) {
            table.indexes.set(name, {
              name,
              table_name,
              definition,
              is_unique: sql_index_is_unique(definition, dialect),
            })
          }
          continue
        }
        let table = match tables.get(name) {
          Some(table) => table
          None => {
            table_names.push(name)
            let table : CatalogTable = {
              name,
              columns: Map([]),
              column_order: [],
              indexes: Map([]),
              checks: sql.map_or(Map([]), sql => {
                parse_sqlite_check_constraints(name, sql)
              }),
              raw_sql: sql,
            }
            tables.set(name, table)
            table
          }
        }
        if text(row, "column_name") is Some(column) {
          let raw_type = text(row, "column_type").unwrap_or("")
          table.column_order.push(column)
          table.columns.set(column, {
            name: column,
            raw_type,
            normalized_type: canonical_sqlite_column_type(raw_type),
            collation: None,
            not_null: match row.get("not_null") {
              Some(@driver.SqlValue::Int(n)) => n != 0L
              Some(@driver.SqlValue::Bool(b)) => b
              _ => false
            },
          })
        }
      }
    }
    @driver.Dialect::Postgres => {
      let tbl_rows = run_query(
        "SELECT table_name FROM information_schema.tables WHERE table_schema = current_schema() AND table_type = 'BASE TABLE' ORDER BY table_name",
        [],
      ) catch {
        err => raise lift_catalog_error(err)
      }
      if tbl_rows.is_empty() {
        // Without a schema of its own the database would look as if it were empty.
        ignore(@own_schema.own_schema(run_query)) catch {
          err => raise lift_catalog_error(err)
        }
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
        "SELECT table_name, column_name, udt_name, data_type, is_nullable, numeric_precision, numeric_scale, collation_name FROM information_schema.columns WHERE table_schema = current_schema() ORDER BY table_name, ordinal_position",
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
              collation: crow
              .get("collation_name")
              .bind(@driver.SqlValue::as_text),
            })
          }
          None => ()
        }
      }
      let idx_rows = run_query(
        "SELECT tablename, indexname, indexdef FROM pg_indexes WHERE schemaname = current_schema() ORDER BY tablename, indexname",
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
        let is_unique = sql_index_is_unique(def, dialect)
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
        "SELECT c.relname AS table_name, con.conname AS constraint_name, pg_get_constraintdef(con.oid) AS definition FROM pg_constraint con JOIN pg_class c ON c.oid = con.conrelid JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = current_schema() AND con.contype = 'c' ORDER BY c.relname, con.conname",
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
  let goes_on = if dialect is Postgres {
    @own_schema.goes_on(run_query) catch {
      err => raise lift_catalog_error(err)
    }
  } else {
    false
  }
  { dialect, tables, table_names, goes_on, sqlite_dependents, }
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
    @driver.DriverError::ConnectionBusy(s) =>
      MigrationError::Driver(@driver.DriverError::ConnectionBusy(s))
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
  introspect_catalog_with_query(driver.dialect(), (sql, params) => {
    driver.query(sql, params)
  })
}

///|
/// Introspects the live SQLite or PostgreSQL database catalog inside an active transaction `tx`.
async fn introspect_database_catalog_in_tx(
  tx : &@driver.TransactionConn,
) -> DatabaseCatalog raise MigrationError {
  introspect_catalog_with_query(tx.dialect(), (sql, params) => {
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
  dialect : @driver.Dialect,
) -> @storage.ManagedConstraintKind? {
  if index_name.has_prefix("axiom_ident_") {
    Some(@storage.ManagedConstraintKind::EntityIdentity)
  } else if index_name.has_prefix("uniq_") {
    if parse_index_columns_and_where(definition, dialect).1 is Some(_) {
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
/// The columns of an index, each with what follows its name in lower case, and the
/// condition, from the statement that makes it.
fn parse_index_columns_and_where(
  def : String,
  dialect : @driver.Dialect,
) -> (Array[String], String?) {
  let chars = def.to_array()
  guard sql_tokens(chars, dialect~) is Some(tokens) &&
    (0).until(tokens.length()).find_first(i => tokens[i].kind is Symbol('('))
    is Some(open) &&
    sql_group_end(tokens, open) is Some(close) else {
    return ([], None)
  }
  let columns = sql_split_at_commas(tokens[open + 1:close]).map(entry => {
    let words : Array[String] = []
    for i, token in entry {
      words.push(
        match token.kind {
          Word(name) | Quoted(name) if i == 0 => name
          _ => ascii_to_lower(sql_text(chars[token.start:token.end]))
        },
      )
    }
    words.join(" ")
  })
  let condition = sql_find_keyword(tokens, ["WHERE"], from=close).map(at => {
    sql_text(chars[tokens[at].end:]).trim().to_owned()
  })
  (columns, condition)
}

///|
/// The access method of an index in lower case (`btree`, `gin`, `hnsw`, ...) from
/// the statement that makes it; `btree` if it names none.
fn parse_index_method(def : String, dialect : @driver.Dialect) -> String {
  guard sql_tokens(def.to_array(), dialect~) is Some(tokens) &&
    sql_find_keyword(tokens, ["USING"]) is Some(at) &&
    at + 1 < tokens.length() &&
    tokens[at + 1].name() is Some(methd) else {
    return "btree"
  }
  methd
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
fn tokenize_sql_predicate(
  raw : String,
  dialect : @driver.Dialect,
) -> Array[PredToken] {
  // What cannot be read is like nothing but itself.
  guard sql_tokens(raw.to_array(), dialect~) is Some(tokens) else {
    return [Op(raw)]
  }
  let n = tokens.length()
  let out : Array[PredToken] = []
  // The symbol at `at`, if nothing is between it and what is before.
  let next_symbol = (at : Int32) => {
    if at < n &&
      tokens[at].start == tokens[at - 1].end &&
      tokens[at].kind is Symbol(c) {
      Some(c)
    } else {
      None
    }
  }
  let digits = (at : Int32) => {
    if at < n &&
      tokens[at].kind is Word(word) &&
      is_digit_char(word.to_array()[0]) {
      Some(word)
    } else {
      None
    }
  }
  // The number without a sign that starts at `at`, and the last token of it: `1.5e-7` is five.
  let number = (at : Int32) => {
    guard digits(at) is Some(whole) else { return None }
    let mut text = whole
    let mut last = at
    if next_symbol(last + 1) is Some('.') &&
      digits(last + 2) is Some(rest) &&
      tokens[last + 2].start == tokens[last + 1].end {
      text = text + "." + rest
      last = last + 2
    }
    if (text.has_suffix("e") || text.has_suffix("E")) &&
      next_symbol(last + 1) is Some('+' | '-' as sign) &&
      digits(last + 2) is Some(exponent) &&
      tokens[last + 2].start == tokens[last + 1].end &&
      @text.split_written_number("\{text}\{sign}\{exponent}") is Some(_) {
      text = "\{text}\{sign}\{exponent}"
      last = last + 2
    }
    Some((text, last))
  }
  let mut i = 0
  while i < n {
    let token = tokens[i]
    match token.kind {
      Literal(text) => out.push(Str(text))
      Quoted(name) => out.push(Ident(name))
      Word(_) =>
        match number(i) {
          Some((text, last)) => {
            out.push(Num(text))
            i = last
          }
          None => if token.kind is Word(name) { out.push(Ident(name)) }
        }
      Symbol('(') => out.push(LParen)
      Symbol(')') => out.push(RParen)
      Symbol('[') => out.push(LBracket)
      Symbol(']') => out.push(RBracket)
      Symbol(',') => out.push(Comma)
      // A PostgreSQL cast: `::type`, with a second word, a size or `[]`.
      Symbol(':') if next_symbol(i + 1) is Some(':') => {
        i = i + 2
        let mut cast_name = if i < n {
          tokens[i].name().unwrap_or("")
        } else {
          ""
        }
        if i + 1 < n &&
          tokens[i + 1].is_keyword(["PRECISION", "VARYING"]) &&
          tokens[i + 1].name() is Some(second) {
          cast_name = cast_name + " " + second
          i = i + 1
        }
        if next_symbol(i + 1) is Some('(') &&
          sql_group_end(tokens, i + 1) is Some(end) {
          i = end
        }
        while next_symbol(i + 1) is Some('[') && next_symbol(i + 2) is Some(']') {
          i = i + 2
        }
        // PostgreSQL writes a negative number as `'-5'::integer`.
        if is_pg_numeric_cast_type(cast_name) &&
          out.last() is Some(Str(text)) &&
          @text.split_written_number(text) is Some(_) {
          out[out.length() - 1] = Num(text)
        }
      }
      Symbol('-') if number(i + 1) is Some((text, last)) &&
        tokens[i + 1].start == token.end => {
        out.push(Num("-" + text))
        i = last
      }
      Symbol(c) => {
        let (operator, length) = match (c, next_symbol(i + 1)) {
          ('!', Some('~')) if next_symbol(i + 2) is Some('~') => ("!~~", 3)
          ('~', Some('~')) => ("~~", 2)
          ('<', Some('>')) | ('!', Some('=')) => ("<>", 2)
          ('<', Some('=')) => ("<=", 2)
          ('>', Some('=')) => (">=", 2)
          _ => (c.to_string(), 1)
        }
        out.push(Op(operator))
        i = i + length - 1
      }
    }
    i = i + 1
  }
  out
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
/// The same text for every way to write a number: a declaration has `1e-7`, and PostgreSQL
/// gives back `0.0000001`.
fn canonical_num_token(raw : String) -> String {
  guard @text.split_written_number(raw) is Some((negative, digits, places)) else {
    return raw
  }
  let sign = if negative { "-" } else { "" }
  let digits = digits.trim_start(chars="0")
  let significant = digits.trim_end(chars="0")
  let places = places + (digits.length() - significant.length()).to_int64()
  if significant.length() == 0 {
    "0"
  } else if places == 0L {
    "\{sign}\{significant}"
  } else {
    "\{sign}\{significant}e\{places}"
  }
}

///|
fn PredParser::parse_scalar_atom(self : PredParser) -> String {
  if self.consume_lparen() {
    let inner = self.parse_or()
    let _ = self.consume_rparen()
    return inner.text()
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
/// A condition, or several that are joined by `word`. How those were put in
/// parentheses does not count: a database writes them in its own way, and a
/// long list is declared in another shape than it was by earlier versions.
priv struct JoinedPreds {
  word : String
  terms : Array[String]
}

///|
fn JoinedPreds::one(term : String) -> JoinedPreds {
  { word: "", terms: [term], }
}

///|
/// All of `parts`, joined by `word`.
fn JoinedPreds::of(word : String, parts : Array[JoinedPreds]) -> JoinedPreds {
  if parts is [part] {
    return part
  }
  let terms = []
  for part in parts {
    if part.word == word {
      terms.append(part.terms)
    } else {
      terms.push(part.text())
    }
  }
  { word, terms, }
}

///|
/// Each in parentheses with those before it.
fn JoinedPreds::text(self : JoinedPreds) -> String {
  let out = StringBuilder()
  for _ in 1..<self.terms.length() {
    out.write_char('(')
  }
  for i, term in self.terms {
    if i > 0 {
      out.write_string(" ")
      out.write_string(self.word)
      out.write_string(" ")
    }
    out.write_string(term)
    if i > 0 {
      out.write_char(')')
    }
  }
  out.to_string()
}

///|
fn PredParser::parse_primary(self : PredParser) -> JoinedPreds {
  if self.consume_lparen() {
    let inner = self.parse_or()
    let _ = self.consume_rparen()
    if self.next_starts_comparison() {
      return JoinedPreds::one(self.parse_comparison_tail(inner.text()))
    }
    return inner
  }
  let lhs = self.parse_scalar_value()
  JoinedPreds::one(
    if self.next_starts_comparison() {
      self.parse_comparison_tail(lhs)
    } else {
      lhs
    },
  )
}

///|
fn PredParser::parse_not(self : PredParser) -> JoinedPreds {
  if self.consume_kw("NOT") {
    JoinedPreds::one("(NOT " + self.parse_not().text() + ")")
  } else {
    self.parse_primary()
  }
}

///|
fn PredParser::parse_and(self : PredParser) -> JoinedPreds {
  let parts = [self.parse_not()]
  while self.consume_kw("AND") {
    parts.push(self.parse_not())
  }
  JoinedPreds::of("AND", parts)
}

///|
fn PredParser::parse_or(self : PredParser) -> JoinedPreds {
  let parts = [self.parse_and()]
  while self.consume_kw("OR") {
    parts.push(self.parse_and())
  }
  JoinedPreds::of("OR", parts)
}

///|
/// Parses and canonicalizes a SQL boolean predicate (index `WHERE` or table `CHECK` clause)
/// across SQLite and PostgreSQL catalog formatting differences while strictly preserving
/// boolean operator precedence (`NOT` > `AND` > `OR`).
/// Rewrites PostgreSQL catalog deparsings (`= ANY (ARRAY[...])`, `<> ALL (ARRAY[...])`,
/// `~~ like_escape(pat, esc)`, `'-5'::integer`, `(1.5)::double precision`, single-element `IN`/`NOT IN`)
/// to a single canonical form without stripping semantically meaningful parentheses.
fn normalize_sql_predicate(raw : String, dialect~ : @driver.Dialect) -> String {
  let tokens = tokenize_sql_predicate(raw, dialect)
  if tokens.length() == 0 {
    return ""
  }
  let parser : PredParser = { tokens, pos: 0, }
  let _ = parser.consume_kw("CHECK")
  let parsed = parser.parse_or().text()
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
  let dialect = schema_dialect.dialect
  if !actual.is_unique {
    return false
  }
  let expected_ddl = @storage.compile_managed_constraint_ddl(
    schema_dialect, spec, col_by_prop,
  ) catch {
    err => raise MigrationError::Storage(err)
  }
  let (exp_cols, exp_where) = parse_index_columns_and_where(
    expected_ddl, dialect,
  )
  let (act_cols, act_where) = parse_index_columns_and_where(
    actual.definition,
    dialect,
  )
  if exp_cols != act_cols {
    return false
  }
  match (exp_where, act_where) {
    (None, None) => true
    (Some(ew), Some(aw)) =>
      normalize_sql_predicate(ew, dialect~) ==
      normalize_sql_predicate(aw, dialect~)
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
  let dialect = schema_dialect.dialect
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
  let exp_method = parse_index_method(expected_ddl, dialect)
  let act_method = parse_index_method(actual.definition, dialect)
  if exp_method != act_method {
    return false
  }
  let (exp_cols, exp_where) = parse_index_columns_and_where(
    expected_ddl, dialect,
  )
  let (act_cols, act_where) = parse_index_columns_and_where(
    actual.definition,
    dialect,
  )
  if exp_cols != act_cols {
    return false
  }
  match (exp_where, act_where) {
    (None, None) => true
    (Some(ew), Some(aw)) =>
      normalize_sql_predicate(ew, dialect~) ==
      normalize_sql_predicate(aw, dialect~)
    _ => false
  }
}

///|
fn extract_check_clause_body(
  constraint_ddl : String,
  dialect : @driver.Dialect,
) -> String {
  let chars = constraint_ddl.to_array()
  guard sql_tokens(chars, dialect~) is Some(tokens) &&
    sql_find_keyword(tokens, ["CHECK"]) is Some(at) else {
    return constraint_ddl
  }
  sql_text(chars[tokens[at].start:])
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
  let dialect = schema_dialect.dialect
  match spec.kind {
    @storage.ManagedConstraintKind::NonNull => {
      if spec.columns.length() != 1 {
        return false
      }
      let expected = normalize_sql_predicate(
        "CHECK (" + spec.columns[0] + " IS NOT NULL)",
        dialect~,
      )
      let got = normalize_sql_predicate(actual.definition, dialect~)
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
        extract_check_clause_body(expected_ddl, dialect),
        dialect~,
      )
      let got = normalize_sql_predicate(actual.definition, dialect~)
      expected == got
    }
    _ => false
  }
}
