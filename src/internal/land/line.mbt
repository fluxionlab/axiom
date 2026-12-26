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
/// The first so many of the line, the ids last of all, as `@derive.pick` goes.
pub async fn Tables::first_in_line(
  self : Tables,
  tx : &@driver.TransactionConn,
  d : @plan.DerivedPlan,
  host : String,
  many : Int32,
) -> Array[@plan.Stored] raise @run.Stop {
  guard line_in_sql(d) is Some((by, conds)) else {
    raise Broken(
      "\{d.entity}.\{d.column} is not taken by an order the database knows",
    )
  }
  let sent : Array[@driver.SqlValue] = [Text(host)]
  let marks = () => self.dialect.placeholder(sent.length())
  let mut where_ = "t.\{@names.column(d.by)} = \{marks()} AND t.\{@names.column(by)} IS NOT NULL"
  for one in conds {
    let these = []
    for x in one.1 {
      guard x is Lit(Of(_, Text(text)) | Text(text)) else { continue }
      sent.push(Text(text))
      these.push(marks())
    }
    where_ += " AND t.\{@names.column(one.0)} IN (\{these.join(", ")})"
  }
  let way = if d.formula is Latest(..) { "DESC" } else { "ASC" }
  let of_id = match self.dialect {
    Postgres => " COLLATE \"C\""
    Sqlite => ""
  }
  let rows = tx.query(
    "SELECT \{self.columns(d.source, "t")} FROM \{@names.table(d.source)} t WHERE \{where_} ORDER BY t.\{@names.column(by)} \{way}, t.\{@names.column("id")}\{of_id} \{way} LIMIT \{many}",
    sent,
  ) catch {
    error => raise self.stop_of(error)
  }
  let out = []
  for row in rows {
    out.push(self.read(d.source, row))
  }
  out
}
