///|
/// A transaction as `land` writes to it: what goes wrong is told by the declarations.
priv struct Writer {
  tables : Tables
  tx : &@driver.TransactionConn
}

///|
async fn Writer::query(
  self : Writer,
  sql : String,
  sent : Array[@driver.SqlValue],
) -> Array[@driver.SqlRow] raise @run.Stop {
  self.tx.query(sql, sent) catch {
    err => raise self.tables.stop_of(err)
  }
}

///|
async fn Writer::execute(
  self : Writer,
  sql : String,
  sent : Array[@driver.SqlValue],
) -> Int64 raise @run.Stop {
  let done = self.tx.execute(sql, sent) catch {
    err => raise self.tables.stop_of(err)
  }
  done.rows_affected
}

///|
/// A parameter of the kernel's own: text or a whole number.
fn Writer::word(self : Writer, number : Int32) -> String {
  self.tables.parameter(Text(0, 0), number)
}

///|
fn Writer::whole(self : Writer, number : Int32) -> String {
  self.tables.parameter(Int, number)
}

///|
/// How many values go into one statement at most: both databases take some more.
const Most : Int32 = 5000

///|
/// The ids in parts, each with its parameters from `first` on.
fn Writer::parts(
  self : Writer,
  ids : Array[String],
  first : Int32,
) -> Array[(String, Array[@driver.SqlValue])] {
  let out = []
  for from = 0; from < ids.length(); from = from + Most {
    let to = if from + Most < ids.length() { from + Most } else { ids.length() }
    let sent : Array[@driver.SqlValue] = []
    let listed = []
    for i in from..<to {
      listed.push(self.word(first + i - from))
      sent.push(Text(ids[i]))
    }
    out.push((listed.join(", "), sent))
  }
  out
}

///|
/// One row into a table of the kernel. The values are of the types the columns have.
async fn Writer::add(
  self : Writer,
  table : @names.KernelTable,
  cells : Array[(String, @driver.SqlValue)],
  or_else~ : String = "",
) -> Int64 raise @run.Stop {
  self.add_all(table, [cells], or_else~)
}

///|
/// Several rows with the same columns, or none; no two of them have the same key. So many at once as a
/// statement takes.
async fn Writer::add_all(
  self : Writer,
  table : @names.KernelTable,
  rows : Array[Array[(String, @driver.SqlValue)]],
  or_else~ : String = "",
) -> Int64 raise @run.Stop {
  guard rows is [first, ..] else { return 0 }
  let names = first.map(c => "\"\{c.0}\"").join(", ")
  let mut done = 0L
  for some in rows.chunks(at_once) {
    let sent = []
    let lines = some.map(cells => {
      let marks = cells.map(c => {
        sent.push(c.1)
        match (c.1, self.tables.dialect) {
          (Int(_), _) => self.whole(sent.length())
          (Bytes(_), Postgres) => "$\{sent.length()}::bytea"
          _ => self.word(sent.length())
        }
      })
      "(\{marks.join(", ")})"
    })
    done += self.execute(
      "INSERT INTO \{@names.kernel_table(table)} (\{names}) VALUES \{lines.join(", ")}\{or_else}",
      sent,
    )
  }
  done
}

///|
fn maybe(text : String?) -> @driver.SqlValue {
  match text {
    Some(s) => Text(s)
    None => Null
  }
}
