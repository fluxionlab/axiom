///|
/// Why the tables of the application are not worked on in this database. Nothing was changed there.
priv suberror NotOpened {
  NotOpened(String)
}

///|
/// Tables that every database of the other engine has.
let tables_of_the_other : Array[String] = [
  "_InteractionEvent_", "_DispatchIdempotency_", "_RealDictionary_",
]

///|
/// What is taken for the time of a statement or two, by a number of its own and the schema.
priv enum Turn {
  /// Making the tables, or looking at them.
  Making
  /// The fingerprint: whoever dispatches shares it.
  Fingerprint
}

///|
async fn Turn::take(
  self : Turn,
  tx : &@driver.TransactionConn,
  shared~ : Bool = false,
) -> Unit raise @driver.DriverError {
  // On SQLite one transaction that writes comes after the other anyway.
  if tx.dialect() is Postgres {
    let number = match self {
      Making => 1635279213
      Fingerprint => 1635279214
    }
    let kind = if shared { "_shared" } else { "" }
    let _ = tx.query(
      "SELECT pg_advisory_xact_lock\{kind}(\{number}, (SELECT oid FROM pg_namespace WHERE nspname = current_schema())::int)",
      [],
    )
  }
}

///|
/// `Tables::open`, without all that an application is opened with.
async fn Tables::open_in(
  self : Tables,
  cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  take_back : Bool,
  for_tests~ : Bool = false,
  keys~ : Map[String, Json] = Map([]),
) -> Unit raise @run.Stop {
  let alike = self.names_alike()
  if !alike.is_empty() {
    raise Broken(alike.join("\n"))
  }
  @driver.with_transaction(cap, driver, async fn(tx) {
    if self.make_or_look(tx) {
      stamped_alike(tx, for_tests)
      self.meant_alike(tx)
      same_keys(tx, keys)
    }
    self.take_over(tx, take_back, for_tests, keys)
  }) catch {
    NotOpened::NotOpened(why) => raise Broken(why)
    @driver.DriverError::RetryableConflict(..)
    | @driver.DriverError::ConnectionBusy(_)
    | @driver.DriverError::ConnectionFailed(_)
    | @driver.DriverError::Closed =>
      raise Again("the database could not be opened")
    // What the database says of a table has names in it and no values.
    @driver.DriverError::QueryFailed(message~, ..)
    | @driver.DriverError::UniqueViolation(message~, ..) =>
      raise Broken("the database could not be opened: \{message}")
    err => raise Broken("the database could not be opened: \{err}")
  }
}

///|
/// Names that differ only in small and capital letters. SQLite takes them for one, so an application
/// that has them works on one database and not on the other.
fn Tables::names_alike(self : Tables) -> Array[String] {
  let out = []
  let alike = (names : Array[String], of : String) => {
    let seen : Map[String, String] = Map([])
    for name in names {
      let small = name.to_lower()
      match seen.get(small) {
        Some(other) =>
          out.push(
            "\{of} \{other} and \{name} differ only in small and capital letters, and SQLite takes them for one",
          )
        None => seen[small] = name
      }
    }
  }
  alike(self.tables.map(t => t.name), "the entities")
  for t in self.tables {
    alike(["id", ..t.columns.map(c => c.name)], "in \{t.name} the columns")
  }
  out
}

///|
/// Whether there were tables already. Those of this application are there afterwards, and nothing
/// is changed where there were any.
async fn Tables::make_or_look(
  self : Tables,
  tx : &@driver.TransactionConn,
) -> Bool {
  if self.dialect is Postgres {
    own_schema_alone(tx, self.tables)
  }
  let live = live_lines(tx)
  for name in tables_of_the_other {
    if live.contains(name) {
      raise NotOpened(
        "the database has the table \{name} of the engine that was before this one: give this application a database of its own",
      )
    }
  }
  let known = [
    ..kernel_plans.map(p => bare(@names.kernel_table(p.table))),
    ..self.tables.map(t => t.called()),
  ]
  let ours = live
    .iter()
    .filter(x => {
      known.contains(x.0) ||
      x.1.iter().any(l => l.has_prefix(@names.own(Version)))
    })
    .map(x => x.0)
    .collect()
  if ours.is_empty() {
    self.extensions(tx)
    for s in self.statements() {
      ignore(tx.execute(s.sql, []))
    }
    return false
  }
  let found = differences(self.declared_lines(tx), live, ours)
  if !found.is_empty() {
    raise NotOpened(
      "the tables in the database are not those that are declared:\n\{found.join("\n")}",
    )
  }
  true
}

///|
/// What is declared may need an extension of PostgreSQL. It is made here, so that the same declarations open
/// on a database of either kind that nobody has prepared.
async fn Tables::extensions(
  self : Tables,
  tx : &@driver.TransactionConn,
) -> Unit {
  guard self.dialect is Postgres else { return }
  if self.tables.iter().any(t => t.aparts is [_, ..]) {
    // It keeps text and numbers in a constraint against overlapping only with this one.
    extension(tx, "btree_gist", "rows that do not overlap (apart=) need")
  }
  if self.tables
    .iter()
    .any(t => t.columns.iter().any(c => c.ty.bare() is Vector(_))) {
    extension(tx, "vector", "a vector needs")
    // A type is found by its name alone only along the search_path, and there is one for all schemas.
    let elsewhere = tx.query(
      "SELECT n.nspname::text FROM pg_extension e JOIN pg_namespace n ON n.oid = e.extnamespace WHERE e.extname = 'vector' AND to_regtype('vector') IS NULL",
      [],
    )
    if elsewhere is [row, ..] && row.get_at(0) is Some(Text(schema)) {
      raise NotOpened(
        "a vector needs the extension vector, which is in the schema \{schema}, and that is not on the search_path of the connections: write it there, or have the extension moved",
      )
    }
  }
}

///|
/// Whoever makes one while another does is told that it is there already, so they take turns, whatever
/// schema each has.
async fn extension(
  tx : &@driver.TransactionConn,
  name : String,
  needed : String,
) -> Unit {
  let there = async fn() {
    tx.query("SELECT 1 FROM pg_extension WHERE extname = $1::text", [Text(name)])
    is [_, ..]
  }
  if there() {
    return
  }
  let _ = tx.query("SELECT pg_advisory_xact_lock(1635279215)", [])
  let _ = tx.execute("CREATE EXTENSION IF NOT EXISTS \{name}", []) catch {
    @driver.DriverError::QueryFailed(message~, ..) =>
      raise NotOpened(
        "\{needed} the extension \{name}, which could not be made: \{message}. Have somebody who may do so run CREATE EXTENSION \{name} in this database",
      )
    err => raise err
  }
}

///|
/// A test empties its database, and service does not work on one that a test has filled.
async fn stamped_alike(tx : &@driver.TransactionConn, for_tests : Bool) -> Unit {
  let rows = tx.query(
    "SELECT \"for_tests\" FROM \{@names.kernel_table(Engine)}",
    [],
  )
  let stamped = match rows {
    [row, ..] => row.get_at(0)
    [] => None
  }
  match (stamped, for_tests) {
    (Some(Int(1L)), true) | (Some(Int(0L)), false) => ()
    (Some(Int(1L)), false) =>
      raise NotOpened(
        "the database is one for tests: open it for a test, or give this application another",
      )
    (Some(Int(0L)), true) =>
      raise NotOpened(
        "the database is one in service: give the test one that is empty",
      )
    _ =>
      raise NotOpened("the database does not tell whether it is one for tests")
  }
}

///|
/// Tables that look alike may have been written by a version that meant something else by a column.
async fn Tables::meant_alike(
  self : Tables,
  tx : &@driver.TransactionConn,
) -> Unit {
  let rows = tx.query(
    "SELECT \"meanings\" FROM \{@names.kernel_table(Engine)} WHERE \"current\" = 1",
    [],
  )
  guard rows is [row] && row.get_at(0) is Some(Text(before)) else {
    raise NotOpened(
      "the database does not tell which version of the application it is for",
    )
  }
  let otherwise = meant_otherwise(@text.parse_json(before), self.meanings())
  if !otherwise.is_empty() {
    raise NotOpened(
      "the tables in the database are not those that are declared:\n\{otherwise.join("\n")}",
    )
  }
}

///|
/// No version there has been had another key of one of these names.
async fn same_keys(
  tx : &@driver.TransactionConn,
  keys : Map[String, Json],
) -> Unit {
  let others : Map[String, Unit] = Map([])
  for
    row in tx.query(
      "SELECT \"digest_keys\" FROM \{@names.kernel_table(Engine)}",
      [],
    ) {
    guard row.get_at(0) is Some(Text(text)) &&
      @text.parse_json(text) is Object(before) else {
      raise NotOpened("the database does not tell its digest keys")
    }
    for name, made in keys {
      if before.get(name) is Some(then) && then != made {
        others[name] = ()
      }
    }
  }
  if !others.is_empty() {
    raise NotOpened(
      "not the digest keys the database was worked on with: \{others.keys().collect().join(", ")}. With another key a request that comes again is not known, and is done twice",
    )
  }
}

///|
/// Makes this fingerprint the current one, unless another has already taken its place.
async fn Tables::take_over(
  self : Tables,
  tx : &@driver.TransactionConn,
  take_back : Bool,
  for_tests : Bool,
  keys : Map[String, Json],
) -> Unit {
  let engine = @names.kernel_table(Engine)
  let mine = self.program.fingerprint
  let first = self.dialect.placeholder(1)
  let there = tx.query(
    "SELECT \"current\" FROM \{engine} WHERE \"fingerprint\" = \{first}",
    [Text(mine)],
  )
  match there {
    [row, ..] if row.get_at(0) is Some(Int(1L)) || !take_back => return
    _ => ()
  }
  // The dispatches under way have it shared, so they are over then.
  Turn::Fingerprint.take(tx)
  let _ = tx.execute(
    "UPDATE \{engine} SET \"current\" = 0 WHERE \"current\" = 1",
    [],
  )
  let _ = tx.execute(
    "INSERT INTO \{engine} (\"fingerprint\", \"current\", \"for_tests\", \"meanings\", \"digest_keys\") VALUES (\{first}, 1, \{if for_tests { 1 } else { 0 }}, \{self.dialect.placeholder(2)}, \{self.dialect.placeholder(3)}) ON CONFLICT (\"fingerprint\") DO UPDATE SET \"current\" = 1",
    [
      Text(mine),
      Text(@text.json_text(self.meanings())),
      Text(@text.json_text(Json::object(keys))),
    ],
  )
}

///|
/// `Tables::still_current`.
async fn Tables::current_in(
  self : Tables,
  tx : &@driver.TransactionConn,
  locked~ : Bool = false,
) -> Unit raise @run.Stop {
  let current = try {
    if !locked {
      Turn::Fingerprint.take(tx, shared=true)
    }
    // A statement of its own, so that it sees what was written before the lock was given.
    tx.query(
      "SELECT \"fingerprint\" FROM \{@names.kernel_table(Engine)} WHERE \"current\" = 1",
      [],
    )
  } catch {
    err => raise self.stop_of(err)
  }
  guard current is [row] && row.get_at(0) is Some(Text(now)) else {
    raise Broken(
      "the database does not tell which version of the application it is for",
    )
  }
  if now != self.program.fingerprint {
    raise Outdated
  }
}

///|
/// Sees to it that the sessions have a schema of their own, that it is the one that is meant, and
/// that nobody else makes tables there until the transaction ends.
async fn own_schema_alone(
  tx : &@driver.TransactionConn,
  tables : Array[Table],
) -> Unit {
  let rows = tx.query(
    "SELECT current_schema()::text, current_setting('search_path'), current_schema() = current_user AND strpos(current_setting('search_path'), '$user') > 0",
    [],
  )
  guard rows is [row] && row.get_at(1) is Some(Text(path)) else {
    raise NotOpened("the database does not tell which schema its sessions have")
  }
  guard row.get_at(0) is Some(Text(own)) else {
    raise NotOpened(
      "none of the schemas of the search_path (\{path}) is there, or may be used by this user: make it, or set the search_path of all connections to one that is there",
    )
  }
  // Whoever waits here sees what the other has made.
  Turn::Making.take(tx)
  // The default search_path begins with the name of the user: it is enough that somebody makes a
  // schema of that name, and the application would begin anew in it.
  if row.get_at(2).bind(v => v.as_bool()) is Some(true) && !tables.is_empty() {
    let names = tables.map(t => "'\{t.called()}'").join(", ")
    let elsewhere = tx.query(
      "SELECT n.nspname::text FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE c.relkind IN ('r', 'p') AND c.relname IN (\{names}) AND n.nspname = ANY (current_schemas(false)) ORDER BY n.nspname = current_schema() DESC, n.nspname LIMIT 1",
      [],
    )
    if elsewhere is [other, ..] &&
      other.get_at(0) is Some(Text(there)) &&
      there != own {
      raise NotOpened(
        "the sessions have the schema \{own} for their own, as it is named like the user, and the tables are in \{there}: write the schema that is meant out in the search_path of all connections",
      )
    }
  }
}

///|
/// What there is of each table: a line for each column, constraint, index, and trigger that somebody
/// has made. One of those may write something else than it was told to.
async fn live_lines(
  tx : &@driver.TransactionConn,
) -> Map[String, Array[String]] {
  match tx.dialect() {
    Postgres =>
      catalog_lines(
        tx, "(SELECT oid FROM pg_namespace WHERE nspname = current_schema())",
      )
    Sqlite => {
      let out : Map[String, Array[String]] = Map([])
      for
        row in tx.query(
          "SELECT tbl_name, sql FROM sqlite_master WHERE sql IS NOT NULL AND type IN ('table', 'index') ORDER BY type DESC, name",
          [],
        ) {
        if row.values is [Text(table), Text(sql)] {
          out.set(table, [..out.get(table).unwrap_or([]), ..lines_of(sql)])
        }
      }
      for
        row in tx.query(
          "SELECT m.name, t.name FROM sqlite_master t JOIN sqlite_master m ON m.type = 'table' AND m.name = t.tbl_name COLLATE NOCASE WHERE t.type = 'trigger' ORDER BY t.name",
          [],
        ) {
        if row.values is [Text(table), Text(name)] {
          out.set(
            table,
            [..out.get(table).unwrap_or([]), "TRIGGER \"\{name}\""],
          )
        }
      }
      out
    }
  }
}

///|
/// The same of the tables as they are declared.
///
/// SQLite keeps the statements as they were written. PostgreSQL keeps what it made of them and writes
/// that in words of its own, so there the tables are made a second time, as temporary ones, to have
/// both in the same words. The transaction is taken back to where it was.
async fn Tables::declared_lines(
  self : Tables,
  tx : &@driver.TransactionConn,
) -> Map[String, Array[String]] {
  match self.dialect {
    Sqlite => {
      let out : Map[String, Array[String]] = Map([])
      for s in self.statements() {
        out.set(s.table, [..out.get(s.table).unwrap_or([]), ..lines_of(s.sql)])
      }
      out
    }
    Postgres => {
      tx.savepoint("axiom_declared")
      self.extensions(tx)
      for s in self.statements(temporary=true) {
        ignore(tx.execute(s.sql, []))
      }
      let out = catalog_lines(tx, "pg_my_temp_schema()")
      tx.rollback_to_savepoint("axiom_declared")
      out
    }
  }
}

///|
fn lines_of(sql : String) -> Array[String] {
  sql
  .split("\n")
  .map(l => l.trim_end(chars=",").to_owned())
  .filter(l => l != ")")
  .collect()
}

///|
/// What the system tables of PostgreSQL tell of the tables in a schema. Every name that is told
/// without its schema is one the sessions find.
async fn catalog_lines(
  tx : &@driver.TransactionConn,
  schema : String,
) -> Map[String, Array[String]] {
  let sql =
    $|SELECT c.relname::text, l.line FROM pg_class c CROSS JOIN LATERAL (
    $|  SELECT 1 AS part, a.attnum::bigint AS nr, '"' || a.attname || '" ' || format_type(a.atttypid, a.atttypmod)
    $|    || CASE WHEN a.attcollation <> 0 THEN ' COLLATE "' || (SELECT collname FROM pg_collation WHERE oid = a.attcollation) || '"' ELSE '' END
    $|    || CASE WHEN a.attnotnull THEN ' NOT NULL' ELSE '' END
    $|    || CASE WHEN a.attgenerated <> '' THEN ' GENERATED' WHEN a.attidentity <> '' THEN ' IDENTITY' ELSE '' END
    $|    || COALESCE((SELECT ' DEFAULT ' || pg_get_expr(d.adbin, d.adrelid) FROM pg_attrdef d WHERE d.adrelid = a.attrelid AND d.adnum = a.attnum), '') AS line
    $|  FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
    $|  UNION ALL
    $|  SELECT 2, k.oid::bigint, 'CONSTRAINT "' || k.conname || '" ' || pg_get_constraintdef(k.oid, true)
    $|  FROM pg_constraint k WHERE k.conrelid = c.oid AND k.contype <> 'n'
    $|  UNION ALL
    $|  SELECT 3, i.indexrelid::bigint, pg_get_indexdef(i.indexrelid, 0, true) || CASE WHEN i.indisvalid THEN '' ELSE ' INVALID' END
    $|  FROM pg_index i WHERE i.indrelid = c.oid
    $|  UNION ALL
    $|  SELECT 4, t.oid::bigint, 'TRIGGER "' || t.tgname || '"'
    $|  FROM pg_trigger t WHERE t.tgrelid = c.oid AND NOT t.tgisinternal AND t.tgenabled <> 'D'
    $|  UNION ALL
    $|  SELECT 5, r.oid::bigint, 'RULE "' || r.rulename || '"'
    $|  FROM pg_rewrite r WHERE r.ev_class = c.oid AND r.ev_enabled <> 'D'
    $|) l WHERE c.relnamespace = \{schema} AND c.relkind IN ('r', 'p') ORDER BY c.relname, l.part, l.nr
  let out : Map[String, Array[String]] = Map([])
  for row in tx.query(sql, []) {
    if row.values is [Text(table), Text(line)] {
      match out.get(table) {
        Some(lines) => lines.push(line)
        None => out.set(table, [line])
      }
    }
  }
  out
}

///|
/// What differs between what is declared and what there is of `ours`, the tables that are of this
/// application. An index somebody added is no difference unless it is unique: it changes nothing but
/// how fast a row is found.
fn differences(
  declared : Map[String, Array[String]],
  live : Map[String, Array[String]],
  ours : Array[String],
) -> Array[String] {
  let out = []
  for table, lines in declared {
    match live.get(table) {
      None => out.push("\{table}: is declared, and not in the database")
      Some(there) => {
        for line in lines {
          if !there.contains(line) {
            out.push("\{table}: is declared, and not in the database: \{line}")
          }
        }
        for line in there {
          if !lines.contains(line) && !line.has_prefix("CREATE INDEX ") {
            out.push("\{table}: is in the database, and not declared: \{line}")
          }
        }
      }
    }
  }
  for table in ours {
    if !declared.contains(table) {
      out.push("\{table}: is in the database, and not declared")
    }
  }
  out
}
