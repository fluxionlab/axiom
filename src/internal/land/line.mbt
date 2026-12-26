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
/// The first so many of the line of each of these hosts, the ids last of all, as `@derive.pick` goes.
pub async fn Tables::first_in_lines(
  self : Tables,
  tx : &@driver.TransactionConn,
  d : @plan.DerivedPlan,
  hosts : Array[String],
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
  let out : Array[Array[@plan.Stored]] = hosts.map(_ => [])
  for at, some in hosts.chunks(at_once) {
    let first = at * at_once
    let sent : Array[@driver.SqlValue] = []
    let asked = some.mapi((n, host) => {
      sent.push(Text(host))
      "(\{n}, \{writer.word(sent.length())})"
    })
    let mut where_ = "s.\{@names.column(d.by)} = k.\"host\" AND s.\{@names.column(by)} IS NOT NULL"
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
      "WITH k(\"_nth\", \"host\") AS (VALUES \{asked.join(", ")}) SELECT k.\"_nth\", \{self.columns(d.source, "t")} FROM k \{lines} ORDER BY k.\"_nth\", \{order("t")}",
      sent,
    )
    for row in rows {
      out[first + nth(row)].push(self.read(d.source, row))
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
  let table = self.table(entity)
  let these = (names : Array[Int32]) => {
    plan.columns
    .mapi((i, column) => "t.\{@names.column(column)} = k.\"c\{names[i]}\"")
    .join(" AND ")
  }
  let one_way = Array::makei(plan.columns.length(), i => i)
  let match_ = if plan.pair {
    "(\{these(one_way)} OR \{these(one_way.rev())})"
  } else {
    these(one_way)
  }
  let names = one_way.map(i => "\"c\{i}\"").join(", ")
  let writer : Writer = { tables: self, tx, }
  let out : Array[Array[@plan.Stored]] = all.map(_ => [])
  for at, some in all.chunks(at_once) {
    let first = at * at_once
    let sent : Array[@driver.SqlValue] = []
    let asked = []
    for n, cells in some {
      let one = ["\{n}"]
      for column in plan.columns {
        guard table.column(column) is Some(c) else {
          raise Broken("\{entity} has no column \{column}")
        }
        sent.push(self.bind(c.ty, cells.get(column).unwrap_or(Null)))
        one.push(self.parameter(c.ty, sent.length()))
      }
      asked.push("(\{one.join(", ")})")
    }
    let rows = writer.query(
      "WITH k(\"_nth\", \{names}) AS (VALUES \{asked.join(", ")}) SELECT k.\"_nth\", \{self.columns(entity, "t")} FROM k JOIN \{@names.table(entity)} t ON \{match_} AND \{self.key_holds(entity, key, "t")}",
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
