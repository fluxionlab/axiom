// The record of what has changed, in `_Change_`: which dispatch, which row, which cell, what stood
// there and what does now, and which rules did it. The statement that writes the rows writes it too:
// the values go from one table to the other and are never brought here, and nobody waits for the
// database once more for it.

///|
/// What is on record only as having changed, with neither value: personal data and secrets, be they
/// only in a part of it.
fn is_hidden(ty : @plan.TypePlan) -> Bool {
  ty.any_personal() || ty.secret()
}

///|
/// The columns whose type does not say that what is in them is somebody's, and in which something is that
/// was taken out of personal data, straight or by way of another such column. In the row it goes when he is
/// erased, if it is computed, or a rule may see to it; on record it would stay. A digest is no such thing:
/// it is made to stay.
fn taken_out(program : @plan.Program) -> Map[(String, String), Unit] {
  let written : Array[((String, String), @plan.Ast)] = []
  program.steps(step => {
    for arm in step.arms {
      guard arm.then is Apply(effects) else { continue }
      for effect in effects {
        match effect {
          Set(c) | SetIfGiven(c) =>
            written.push(((step.entity, c.column), c.value))
          Born(entity~, cells) =>
            for c in cells {
              written.push(((entity, c.column), c.value))
            }
          Moves(_) | Remove | Rewrite(_) => ()
        }
      }
    }
  })
  for d in program.derived {
    let at = (d.entity, d.column)
    match d.formula {
      Sum(value) | Latest(value~, ..) | Earliest(value~, ..) =>
        written.push((at, value))
      Lookup(path) => written.push((at, Cell(Line, path)))
      Count => ()
    }
  }
  let out : Map[(String, String), Unit] = Map([])
  // Until nothing is added: one may be written with what is in another.
  let mut size = -1
  while size < out.length() {
    size = out.length()
    for one in written {
      one.1.walk(part => {
        let from_him = match part {
          Apply(OrErased, _) => true
          Cell(_, path) | Mine(path) => {
            let entity = match path.hops {
              [.., last] => last.to
              [] => path.from
            }
            out.contains((entity, path.column))
          }
          _ => false
        }
        if from_him {
          out[one.0] = ()
        }
      })
    }
  }
  out
}

///|
/// By whom a cell goes that nobody has written: he whose it is was erased.
let by_erasing : Origin = { rule: "erase", arm: 0, }

///|
let into_changes : String = "INSERT INTO \{@names.kernel_table(Change)} (\"event\", \"entity\", \"id\", \"column\", \"what\", \"was\", \"now\", \"hidden\", \"by\")"

///|
/// One column in a statement that tells of several rows at once: everything but its name is an
/// expression, over the row `t` as it is before the statement, and over `w`.
priv struct ToldCell {
  column : String
  was : String
  now : String
  hidden : Bool
  by : String
}

///|
/// The rules that have made this column something else.
fn Turned::did(self : Turned, column : String) -> Array[Origin] raise @run.Stop {
  guard self.by.cells.get(column) is Some([_, ..] as by) else {
    raise Broken(
      "\{self.key.entity}.\{column} of \{self.key.id} is written, and nobody says which rule did it",
    )
  }
  by
}

///|
fn told_by(by : Array[Origin]) -> String {
  @text.json_text(
    Json::array(
      by.map(o => {
        Json::array([Json::string(o.rule), @text.json_of_int(o.arm.to_int64())])
      }),
    ),
  )
}

///|
/// A word that stands in a statement as it is: the name of an entity or a column.
fn literal(word : String) -> String {
  "'\{word.replace_all(old="'", new="''")}'"
}

///|
/// What a statement is given: a text that is needed several times goes once.
priv struct Sent {
  writer : Writer
  values : Array[@driver.SqlValue]
  texts : Map[String, String]
}

///|
fn Sent::new(writer : Writer) -> Sent {
  { writer, values: [], texts: Map([]), }
}

///|
/// Puts it among them, and gives how it stands in the statement.
fn Sent::typed(
  self : Sent,
  ty : @plan.TypePlan,
  value : @driver.SqlValue,
) -> String {
  self.values.push(value)
  self.writer.tables.parameter(ty, self.values.length())
}

///|
fn Sent::add(self : Sent, text : @driver.SqlValue) -> String {
  self.typed(Text(0, 0), text)
}

///|
fn Sent::add_whole(self : Sent, n : Int64) -> String {
  self.typed(Int, Int(n))
}

///|
fn Sent::once(self : Sent, text : String) -> String {
  self.texts.get_or_init(text, () => self.add(Text(text)))
}

///|
/// The value as the record has it, the same on both databases.
fn Writer::as_text(self : Writer, ty : @plan.TypePlan, x : String) -> String {
  if ty.bare() is Bool {
    "CASE WHEN \{x} THEN 'true' WHEN NOT \{x} THEN 'false' END"
  } else {
    match self.tables.dialect {
      Postgres => "(\{x})::text"
      Sqlite => "CAST(\{x} AS TEXT)"
    }
  }
}

///|
/// Puts on record what becomes of the rows of this table that are named in `w`.
fn Writer::telling(
  self : Writer,
  table : Table,
  what : String,
  cells : Array[ToldCell],
  event : String,
) -> String {
  let from = "FROM w JOIN \{@names.table(table.name)} t ON t.\"id\" = w.\"id\""
  let head = "\{event}, \{literal(table.name)}, t.\"id\""
  let hidden = (c : ToldCell) => if c.hidden { "1" } else { "0" }
  match self.tables.dialect {
    // Goes through the rows once, however many columns there are.
    Postgres => {
      let lines = cells.map(c => {
        "(\{literal(c.column)}, \{c.was}, \{c.now}, \{hidden(c)}, \{c.by})"
      })
      "\{into_changes} SELECT \{head}, c.\"column\", '\{what}', c.\"was\", c.\"now\", c.\"hidden\", c.\"by\" \{from} CROSS JOIN LATERAL (VALUES \{lines.join(", ")}) c(\"column\", \"was\", \"now\", \"hidden\", \"by\")"
    }
    // Has no such join.
    Sqlite => {
      let lines = cells.map(c => {
        "SELECT \{head}, \{literal(c.column)}, '\{what}', \{c.was}, \{c.now}, \{hidden(c)}, \{c.by} \{from}"
      })
      "\{into_changes} \{lines.join(" UNION ALL ")}"
    }
  }
}

///|
/// Does `does`, and puts on record what that changes. `w`: the rows both go by, or nothing. On
/// PostgreSQL it is one statement, whose parts all see what was there when it began. SQLite takes none
/// that writes to two tables: there the record goes first, and no network lies between.
async fn Writer::telling_too(
  self : Writer,
  w : String,
  log : String?,
  does : String,
  sent : Array[@driver.SqlValue],
) -> Int64 raise @run.Stop {
  let with_ = (parts : Array[String], then : String) => {
    let parts = parts.filter(p => p != "")
    if parts.is_empty() {
      then
    } else {
      "WITH \{parts.join(", ")} \{then}"
    }
  }
  match (log, self.tables.dialect) {
    (None, _) => self.execute(with_([w], does), sent)
    (Some(log), Postgres) =>
      self.execute(with_([w, "log AS (\{log})"], does), sent)
    (Some(log), Sqlite) => {
      // Each has to name the last value it is given, whether it needs it or not.
      let last = "last AS (SELECT \{self.word(sent.length())})"
      let _ = self.execute(with_([w, last], log), sent)
      self.execute(with_([w, last], does), sent)
    }
  }
}

///|
/// `changes_of`.
async fn Tables::changes_of(
  self : Tables,
  driver : &@driver.DatabaseDriver,
  event : String,
) -> Array[@code.ToldChange] raise @run.Stop {
  let lines = driver.query(
    "SELECT \"entity\", \"id\", \"column\", \"what\", \"was\", \"now\", \"hidden\", \"by\" FROM \{@names.kernel_table(Change)} WHERE \"event\" = \{self.parameter(Text(0, 0), 1)} ORDER BY \"entity\", \"id\", \"column\"",
    [Text(event)],
  ) catch {
    err => raise self.stop_of(err)
  }
  let out : Array[@code.ToldChange] = []
  for line in lines {
    guard line.values
      is [
        Text(entity),
        Text(id),
        Text(column),
        Text(what),
        was,
        now,
        Int(hidden),
        Text(by),
      ] else {
      raise not_as_kept()
    }
    let row : @plan.RowKey = { entity, id, }
    let what : @code.Became = match what {
      "born" => Born
      "changed" => Changed
      "removed" => Removed
      _ => raise not_as_kept()
    }
    let by = rules_in(json_in(Some(Text(by))))
    // The line about the row itself comes before those of its cells.
    let change = match out.last() {
      Some(last) if last.row == row => last
      _ => {
        let change : @code.ToldChange = {
          row,
          what,
          by: if column == "" {
            by
          } else {
            []
          },
          cells: [],
        }
        out.push(change)
        change
      }
    }
    if column != "" {
      guard self.table(entity).column(column) is Some(c) else {
        raise not_as_kept()
      }
      change.cells.push({
        column,
        by,
        hidden: hidden != 0L,
        was: from_text(c.ty, was),
        now: from_text(c.ty, now),
      })
    }
  }
  out
}

///|
fn rules_in(json : Json) -> Array[String] raise @run.Stop {
  guard json is Array(all) else { raise not_as_kept() }
  let out = []
  for one in all {
    guard one is Array([String(rule), _]) else { raise not_as_kept() }
    if !out.contains(rule) {
      out.push(rule)
    }
  }
  out
}

///|
/// What `as_text` has made of a value.
fn from_text(
  ty : @plan.TypePlan,
  value : @driver.SqlValue,
) -> @plan.Value raise @run.Stop {
  let value : @driver.SqlValue = match (ty.bare(), value) {
    (_, Null) => return Null
    (Int | Time | Span | Date | Decimal(_, _), Text(s)) =>
      Int(@string.parse_int64(s) catch { _ => raise not_as_kept() })
    (Bool, Text(s)) => Bool(s == "true")
    (_, other) => other
  }
  from_sql(ty, value) catch {
    Unfit => raise not_as_kept()
  }
}
