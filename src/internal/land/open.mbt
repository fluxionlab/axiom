///|
/// Why the tables of the application are not worked on in this database. Nothing was changed there.
priv suberror NotOpened {
  /// The tables are not those that are declared: what differs, a line for each.
  Differs(Array[String])
  /// It has the tables of the other engine. One database is of one engine, as neither knows what the
  /// other writes.
  OfTheOtherEngine(table~ : String)
  /// PostgreSQL has no schema to make tables in, or it is not told which is meant.
  WhichSchema(String)
}

///|
impl Show for NotOpened with fn output(self, logger) {
  logger.write_string(
    match self {
      Differs(lines) =>
        "the tables in the database are not those that are declared:\n\{lines.join("\n")}"
      OfTheOtherEngine(table~) =>
        "the database has the table \{table} of the engine that was before this one: give this application a database of its own"
      WhichSchema(why) => why
    },
  )
}

///|
/// Tables that every database of the other engine has.
let tables_of_the_other : Array[String] = [
  "_InteractionEvent_", "_DispatchIdempotency_", "_RealDictionary_",
]

///|
/// Makes the tables in an empty database. In one that has them it looks whether they are as they are
/// declared, and changes nothing: a difference raises `NotOpened`.
async fn open_tables(
  driver : &@driver.DatabaseDriver,
  tables : Array[Table],
) -> Unit {
  let cap = @kernel.Cap::mint()
  let dialect = driver.dialect()
  @driver.with_transaction(cap, driver, async fn(tx) {
    if dialect is Postgres {
      own_schema_alone(tx, tables)
    }
    let live = live_lines(tx)
    for name in tables_of_the_other {
      if live.contains(name) {
        raise OfTheOtherEngine(table=name)
      }
    }
    let ours = live
      .iter()
      .filter(x => {
        tables.iter().any(t => t.name == x.0) ||
        x.1.iter().any(l => l.has_prefix(@names.own(Version)))
      })
      .map(x => x.0)
      .collect()
    if ours.is_empty() {
      for s in statements(tables, dialect) {
        ignore(tx.execute(s.sql, []))
      }
      return
    }
    let found = differences(declared_lines(tx, tables), live, ours)
    if !found.is_empty() {
      raise NotOpened::Differs(found)
    }
  })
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
    raise WhichSchema(
      "the database does not tell which schema its sessions have",
    )
  }
  guard row.get_at(0) is Some(Text(own)) else {
    raise WhichSchema(
      "none of the schemas of the search_path (\{path}) is there, or may be used by this user: make it, or set the search_path of all connections to one that is there",
    )
  }
  // Whoever waits here sees what the other has made.
  ignore(
    tx.query(
      "SELECT pg_advisory_xact_lock(1635279213, (SELECT oid FROM pg_namespace WHERE nspname = current_schema())::int)",
      [],
    ),
  )
  // The default search_path begins with the name of the user: it is enough that somebody makes a
  // schema of that name, and the application would begin anew in it.
  if row.get_at(2).bind(v => v.as_bool()) is Some(true) && !tables.is_empty() {
    let names = tables.map(t => "'\{t.name}'").join(", ")
    let elsewhere = tx.query(
      "SELECT n.nspname::text FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE c.relkind IN ('r', 'p') AND c.relname IN (\{names}) AND n.nspname = ANY (current_schemas(false)) ORDER BY n.nspname = current_schema() DESC, n.nspname LIMIT 1",
      [],
    )
    if elsewhere is [other, ..] &&
      other.get_at(0) is Some(Text(there)) &&
      there != own {
      raise WhichSchema(
        "the sessions have the schema \{own} for their own, as it is named like the user, and the tables are in \{there}: write the schema that is meant out in the search_path of all connections",
      )
    }
  }
}

///|
/// What there is of each table: a line for each column, constraint and index.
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
async fn declared_lines(
  tx : &@driver.TransactionConn,
  tables : Array[Table],
) -> Map[String, Array[String]] {
  let dialect = tx.dialect()
  match dialect {
    Sqlite => {
      let out : Map[String, Array[String]] = Map([])
      for s in statements(tables, dialect) {
        out.set(s.table, [..out.get(s.table).unwrap_or([]), ..lines_of(s.sql)])
      }
      out
    }
    Postgres => {
      tx.savepoint("axiom_declared")
      for s in statements(tables, dialect, temporary=true) {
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
