// Whether what is sent to a database can be answered by an index. Tables in a test are small, and a database
// reads a small one whole whatever indexes it has; so it is asked how it would go about it if it had to.

///|
/// The statements that were sent, each once, however many values stood in its lists.
pub struct Paths {
  priv all : Map[String, (String, Int32)]
}

///|
pub fn Paths::new() -> Paths {
  { all: Map([]), }
}

///|
/// `values`: how many were sent with it.
pub fn Paths::sent(self : Paths, sql : String, values : Int32) -> Unit {
  let sql = sql.trim().to_owned()
  guard ["SELECT", "WITH", "UPDATE", "DELETE"]
    .iter()
    .any(word => sql.has_prefix(word)) &&
    !["pg_", "information_schema", "sqlite_master", "PRAGMA"]
    .iter()
    .any(word => sql.contains(word)) else {
    return
  }
  let shape = shape_of(sql)
  if !self.all.contains(shape) {
    self.all[shape] = (sql, values)
  }
}

///|
/// A list says the same however long it is: of what stands between two commas each is there once, and no
/// number counts.
fn shape_of(sql : String) -> String {
  let bare = StringBuilder()
  for c in sql {
    if !(c is ('0'..<='9')) {
      bare.write_char(c)
    }
  }
  let once : Map[String, Unit] = Map([])
  for piece in bare.to_string().split(",") {
    once[piece.trim().to_owned()] = ()
  }
  once.keys().collect().join(",")
}

///|
/// How many different ones there were.
pub fn Paths::length(self : Paths) -> Int32 {
  self.all.length()
}

///|
/// Those for which a table, or an index of all of it, has to be read from one end to the other, each with
/// where. An index of the kernel that has only some rows may be: it is there to have few.
pub async fn Paths::whole(
  self : Paths,
  driver : &@driver.DatabaseDriver,
) -> Array[String] {
  let out = []
  let tx = driver.begin_transaction(ReadCommitted)
  defer @async.protect_from_cancel(() => driver.rollback(tx))
  // The indexes of the kernel that have only some rows, and of the others, on PostgreSQL, the first column.
  let partial : Map[String, Unit] = Map([])
  let first : Map[String, String] = Map([])
  let word = (row : @driver.SqlRow, at : Int32) => {
    match row.get_at(at) {
      Some(Text(t)) => t
      _ => ""
    }
  }
  match driver.dialect() {
    Postgres => {
      ignore(
        tx.query(
          "SELECT set_config('plan_cache_mode', 'force_generic_plan', true), set_config('enable_seqscan', 'off', true)",
          [],
        ),
      )
      // As if there were a million rows in each: of a page or two it reads all, whatever is asked.
      as_if_there_were(tx, 1000000)
      // What was counted of the few that are there says nothing of a million.
      ignore(
        tx.query(
          "DELETE FROM pg_statistic WHERE starelid IN (SELECT oid FROM pg_class WHERE relnamespace = current_schema()::regnamespace)",
          [],
        ),
      )
      for
        row in tx.query(
          "SELECT c.relname::text, pg_get_indexdef(c.oid, 1, false), (i.indpred IS NOT NULL)::text FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid WHERE c.relnamespace = current_schema()::regnamespace",
          [],
        ) {
        if word(row, 2) == "true" && word(row, 0).has_prefix("_") {
          partial[word(row, 0)] = ()
        } else {
          first[word(row, 0)] = word(row, 1)
        }
      }
    }
    Sqlite =>
      for
        row in tx.query(
          "SELECT name FROM sqlite_master WHERE type = 'index' AND sql LIKE '% WHERE %' AND substr(name, 1, 1) = '_'",
          [],
        ) {
        partial[word(row, 0)] = ()
      }
  }
  for _, one in self.all {
    let (sql, values) = one
    let bad = match driver.dialect() {
      // Two tables put beside each other are both read whole, which is cheaper by its count. What is asked is
      // whether the one could be entered for each row of the other: one way without is enough.
      Postgres => {
        let mut told = []
        // Where nobody has counted, a value is taken to stand in one row of two hundred: of a million that is five
        // thousand for each, so that by its count what somebody has two steps away is best looked for in all of
        // them. Of ten thousand it is fifty. An index that is not there is missed whatever the number.
        for way in [("on", 1000000), ("off", 1000000), ("off", 10000)] {
          let (beside, rows) = way
          as_if_there_were(tx, rows)
          for way in ["hashjoin", "mergejoin", "material"] {
            ignore(
              tx.query(
                "SELECT set_config('enable_\{way}', '\{beside}', true)",
                [],
              ),
            )
          }
          told = whole_on_postgres(
            generic_plan(tx, sql, values).map(row => word(row, 0)),
            partial,
            first,
          )
          if told.is_empty() {
            break
          }
        }
        told
      }
      Sqlite =>
        whole_on_sqlite(
          sql,
          tx
          .query(
            "EXPLAIN QUERY PLAN \{sql}",
            Array::make(values, @driver.SqlValue::Null),
          )
          .map(row => word(row, 3)),
          partial,
        )
    }
    if bad is [_, ..] {
      out.push("\{bad.join("; ")}: \{sql}")
    }
  }
  out
}

///|
/// So many rows in each table and index. One in which there is nothing is taken for a small one where nobody has
/// counted it.
async fn as_if_there_were(tx : &@driver.TransactionConn, rows : Int32) -> Unit {
  ignore(
    tx.query(
      "UPDATE pg_class SET reltuples = CASE WHEN pg_relation_size(oid) = 0 THEN -1 ELSE \{rows} END, relpages = CASE WHEN pg_relation_size(oid) = 0 THEN 0 ELSE 1 END WHERE relnamespace = current_schema()::regnamespace AND relkind IN ('r', 'i')",
      [],
    ),
  )
}

///|
/// The plan for whatever the values are. Were they told, it would be one for these, and nothing is equal to a
/// value that is none.
async fn generic_plan(
  tx : &@driver.TransactionConn,
  sql : String,
  values : Int32,
) -> Array[@driver.SqlRow] {
  ignore(tx.query("PREPARE looked_at AS \{sql}", []))
  let none = if values == 0 {
    ""
  } else {
    "(\{Array::make(values, "NULL").join(", ")})"
  }
  let plan = tx.query("EXPLAIN EXECUTE looked_at\{none}", [])
  ignore(tx.query("DEALLOCATE looked_at", []))
  plan
}

///|
/// Under each scan of an index stands what it is entered by, where it is entered by anything. What is said of a
/// later column only leaves the whole index to be read, where nothing is said of the first.
fn whole_on_postgres(
  lines : Array[String],
  partial : Map[String, Unit],
  first : Map[String, String],
) -> Array[String] {
  let out = []
  for i, line in lines {
    let line = line.trim().to_owned()
    if line.contains("Seq Scan on ") {
      out.push(line)
      continue
    }
    guard line.contains("Index Scan ") ||
      line.contains("Index Only Scan ") ||
      line.contains("Bitmap Index Scan ") else {
      continue
    }
    if partial.iter().any(p => names_index(line, p.0)) {
      continue
    }
    let mut by = ""
    for j in (i + 1)..<lines.length() {
      let below = lines[j].trim().to_owned()
      if below.has_prefix("->") {
        break
      }
      if below.has_prefix("Index Cond:") {
        by = below
        break
      }
    }
    if !first.iter().any(p => names_index(line, p.0) && enters_by(by, p.1)) {
      out.push("\{line} \{by}")
    }
  }
  out
}

///|
/// Whether something is said of this column.
fn enters_by(said : String, column : String) -> Bool {
  [" ", ",", ")"].iter().any(end => said.contains("(\{column}\{end}"))
}

///|
fn names_index(line : String, index : String) -> Bool {
  line.contains(" using \{index} ") ||
  line.contains(" using \"\{index}\" ") ||
  line.contains(" on \{index} ") ||
  line.contains(" on \"\{index}\" ")
}

///|
/// `SCAN` is said of what a statement has put together itself too: that has no name in quotes.
fn whole_on_sqlite(
  sql : String,
  lines : Array[String],
  partial : Map[String, Unit],
) -> Array[String] {
  let out = []
  for line in lines {
    guard line.trim().to_owned().split(" ").to_array()
      is ["SCAN", name, .. rest] else {
      continue
    }
    let is_table = [
        "\"\{name}\"",
        "\" \{name} ",
        "\" AS \{name} ",
        "\" \{name})",
      ]
      .iter()
      .any(said => sql.contains(said)) ||
      sql.has_suffix("\" \{name}")
    let few = match rest {
      ["USING", "INDEX", index, ..]
      | ["USING", "COVERING", "INDEX", index, ..] =>
        partial.contains(index.to_owned())
      _ => false
    }
    if is_table && !few {
      out.push(line.trim().to_owned())
    }
  }
  out
}
