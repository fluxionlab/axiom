// The line a column is taken from, as far as the database can walk it: by an index, from its end.

///|
/// The column that gives the order, and the rows that count, where both can be asked of the database: the
/// order is a column of the row itself with a whole number, the condition names some of its states.
pub fn line_in_sql(
  d : @plan.DerivedPlan,
) -> (String, Array[(String, Array[@plan.Ast])])? {
  let by = match d.formula {
    Latest(by~, ..) | Earliest(by~, ..) => by
    _ => return None
  }
  guard by is Cell(Line, { hops: [], column, ty: Int | Time, .. }) else {
    return None
  }
  let conds = []
  fn see(x : @plan.Ast) -> Bool {
    match x {
      Lit(Bool(true)) => true
      Apply(And, all) => all.iter().all(see)
      Apply(In, [Cell(Line, { hops: [], column, .. }), .. all]) => {
        conds.push((column, all.to_owned()))
        all.iter().all(x => x is Lit(Of(_, Text(_)) | Text(_)))
      }
      _ => false
    }
  }

  if see(d.where_) {
    Some((column, conds))
  } else {
    None
  }
}

///|
/// So many keys, lines or groups are asked for in one statement at the most.
let at_once : Int32 = 200

///|
/// The first so many of the line of each of these hosts, the ids last of all, as `@derive.pick` goes. A host is told
/// by what those that belong to it have in the columns that say so.
pub async fn Tables::first_in_lines(
  self : Tables,
  tx : &@driver.TransactionConn,
  d : @plan.DerivedPlan,
  hosts : Array[@plan.Cells],
  many : Int32,
) -> Array[Array[@plan.Stored]] raise @run.Stop {
  guard line_in_sql(d) is Some((by, conds)) else {
    raise Broken(
      "\{d.entity}.\{d.column} is not taken by an order the database knows",
    )
  }
  let way = if d.formula is Latest(..) { "DESC" } else { "ASC" }
  let of_id = match self.dialect {
    Postgres => " COLLATE \"C\""
    Sqlite => ""
  }
  let from = @names.table(d.source)
  let order = (alias_ : String) => {
    "\{alias_}.\{@names.column(by)} \{way}, \{alias_}.\{@names.column("id")}\{of_id} \{way}"
  }
  let writer : Writer = { tables: self, tx, }
  let columns = d.by.columns()
  let out : Array[Array[@plan.Stored]] = hosts.map(_ => [])
  for at, some in hosts.chunks(at_once) {
    let first = at * at_once
    let sent : Array[@driver.SqlValue] = []
    let asked = self.asked_for(d.source, columns, some, sent)
    let mut where_ = "\{alike(columns, "s")} AND s.\{@names.column(by)} IS NOT NULL"
    for one in conds {
      let these = []
      for x in one.1 {
        guard x is Lit(Of(_, Text(text)) | Text(text)) else { continue }
        sent.push(Text(text))
        these.push(writer.word(sent.length()))
      }
      where_ += " AND s.\{@names.column(one.0)} IN (\{these.join(", ")})"
    }
    let line = (what : String) => {
      "SELECT \{what} FROM \{from} s WHERE \{where_} ORDER BY \{order("s")} LIMIT \{many}"
    }
    // Each line is walked by itself, from its end, and no further than that.
    let lines = match self.dialect {
      Postgres => "CROSS JOIN LATERAL (\{line("s.*")}) t"
      Sqlite => "JOIN \{from} t ON t.\"id\" IN (\{line("s.\"id\"")})"
    }
    let rows = writer.query(
      "WITH \{asked} SELECT k.\"_nth\", \{self.columns(d.source, "t")} FROM k \{lines} ORDER BY k.\"_nth\", \{order("t")}",
      sent,
    )
    for row in rows {
      out[first + nth(row)].push(self.read(d.source, row))
    }
  }
  out
}

///|
/// What is asked for, as a table `k`: which it is, `_nth`, and what each has in these columns, `c0`, `c1`, ..
fn Tables::asked_for(
  self : Tables,
  entity : String,
  columns : Array[String],
  all : ArrayView[@plan.Cells],
  sent : Array[@driver.SqlValue],
) -> String raise @run.Stop {
  let table = self.table(entity)
  let asked = []
  for n, cells in all {
    let one = ["\{n}"]
    for column in columns {
      guard table.column(column) is Some(c) else {
        raise Broken("\{entity} has no column \{column}")
      }
      sent.push(self.bind(c.ty, cells.get(column).unwrap_or(Null)))
      one.push(self.parameter(c.ty, sent.length()))
    }
    asked.push("(\{one.join(", ")})")
  }
  let names = columns.mapi((i, _) => "\"c\{i}\"").join(", ")
  "k(\"_nth\", \{names}) AS (VALUES \{asked.join(", ")})"
}

///|
/// The row has what is asked for in all of these columns.
fn alike(columns : Array[String], row : String) -> String {
  columns
  .mapi((i, column) => "\{row}.\{@names.column(column)} = k.\"c\{i}\"")
  .join(" AND ")
}

///|
/// All rows that have the same in these columns, for each of those that are asked for.
pub async fn Tables::alike(
  self : Tables,
  tx : &@driver.TransactionConn,
  entity : String,
  columns : Array[String],
  all : Array[@plan.Cells],
) -> Array[Array[@plan.Stored]] raise @run.Stop {
  let writer : Writer = { tables: self, tx, }
  let out : Array[Array[@plan.Stored]] = all.map(_ => [])
  for at, some in all.chunks(at_once) {
    let first = at * at_once
    let sent : Array[@driver.SqlValue] = []
    let asked = self.asked_for(entity, columns, some, sent)
    let rows = writer.query(
      "WITH \{asked} SELECT k.\"_nth\", \{self.columns(entity, "t")} FROM k JOIN \{@names.table(entity)} t ON \{alike(columns, "t")}",
      sent,
    )
    for row in rows {
      out[first + nth(row)].push(self.read(entity, row))
    }
  }
  out
}

///|
/// The rows that have each of these keys, whichever way round it is where the key is a pair.
pub async fn Tables::with_keys(
  self : Tables,
  tx : &@driver.TransactionConn,
  entity : String,
  key : Int32,
  all : Array[@plan.Cells],
) -> Array[Array[@plan.Stored]] raise @run.Stop {
  guard self.program.limits_of(entity) is Some(limits) &&
    limits.keys.get(key) is Some(plan) else {
    raise Broken("\{entity} has no key \{key}")
  }
  let match_ = if plan.pair {
    "(\{alike(plan.columns, "t")} OR \{alike(plan.columns.rev(), "t")})"
  } else {
    alike(plan.columns, "t")
  }
  let writer : Writer = { tables: self, tx, }
  let out : Array[Array[@plan.Stored]] = all.map(_ => [])
  for at, some in all.chunks(at_once) {
    let first = at * at_once
    let sent : Array[@driver.SqlValue] = []
    let asked = self.asked_for(entity, plan.columns, some, sent)
    let rows = writer.query(
      "WITH \{asked} SELECT k.\"_nth\", \{self.columns(entity, "t")} FROM k JOIN \{@names.table(entity)} t ON \{match_} AND \{self.key_holds(entity, key, "t")}",
      sent,
    )
    for row in rows {
      out[first + nth(row)].push(self.read(entity, row))
    }
  }
  out
}

///|
/// For which of those that were asked for the row has come.
fn nth(row : @driver.SqlRow) -> Int32 raise @run.Stop {
  guard row.get("_nth") is Some(Int(n)) else {
    raise Broken("a row has come for nobody")
  }
  n.to_int()
}
