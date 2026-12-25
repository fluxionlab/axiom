///|
/// A column of a table, as the plan declares it.
#derive(Eq, Debug)
pub struct Column {
  name : String
  ty : @plan.TypePlan
  /// The entity whose row it has the id of, when the database is to hold it to that.
  refers : String?
}

///|
/// The table of an entity.
#derive(Eq, Debug)
pub struct Table {
  name : String
  columns : Array[Column]
}

///|
/// Whether it has the mark `erased_mark` beside it.
pub fn Column::has_mark(self : Column) -> Bool {
  self.ty.personal() && self.ty.nullable()
}

///|
/// The tables of the entities in `modules`, in the order they are declared.
pub fn tables(modules : Array[@plan.ModulePlan]) -> Array[Table] {
  let out = []
  for m in modules {
    for part in m.parts {
      if part is Entity(e) {
        out.push({
          name: e.name,
          columns: e.columns.map(c => {
            name: c.name,
            ty: c.ty,
            // What is computed has the id from a row that is held to it already.
            refers: if c.how is (Derived | Tail(_, _)) {
              None
            } else {
              c.ty.points_to()
            },
          }),
        })
      }
    }
  }
  out
}

///|
pub fn Table::column(self : Table, name : String) -> Column? {
  self.columns.iter().find_first(c => c.name == name)
}

///|
/// The type of a column in the database.
///
/// What a statement compares, orders or adds up has a type of its own. A number with digits after the
/// point is kept without the point, so that both databases add it up exactly. JSON is text, as
/// `jsonb` writes numbers anew; so are lists and records, which no statement looks into.
fn sql_type(ty : @plan.TypePlan, dialect : @driver.Dialect) -> String {
  match (ty.bare(), dialect) {
    (Int | Time | Span | Decimal(_, _), Postgres) => "bigint"
    (Int | Time | Span | Decimal(_, _), Sqlite) => "INTEGER"
    (Bool, Postgres) => "boolean"
    (Bool, Sqlite) => "INTEGER"
    (Vector(n), Postgres) => "vector(\{n})"
    _ => @storage.text_column_type(dialect)
  }
}

///|
/// A statement, and the table it is about.
priv struct Statement {
  table : String
  sql : String
}

///|
/// What makes the tables in an empty database. A line has one column or one constraint, so that a
/// difference can be told by lines.
///
/// References are looked at when the transaction ends, or when it is asked for: rows that refer to
/// each other can be written in any order. Entities may refer to each other in a circle. SQLite takes
/// the name of a table that is not there yet; PostgreSQL does not, so there the references come last.
fn statements(
  tables : Array[Table],
  dialect : @driver.Dialect,
  temporary~ : Bool = false,
) -> Array[Statement] {
  let text = @storage.text_column_type(dialect)
  let (whole, flag, no) = match dialect {
    Postgres => ("bigint", "boolean", "false")
    Sqlite => ("INTEGER", "INTEGER", "0")
  }
  // Without it SQLite makes a sum that is too large a floating point number, and keeps that.
  let kind = match dialect {
    Postgres => ""
    Sqlite => " STRICT"
  }
  let make = if temporary { "CREATE TEMPORARY TABLE" } else { "CREATE TABLE" }
  let out = []
  let after = []
  for t in tables {
    let lines = [
      "\{column("id")} \{text} NOT NULL",
      "\{own(Version)} \{whole} NOT NULL",
      "\{own(LastEvent)} \{text} NOT NULL",
    ]
    let limits = [
      "CONSTRAINT \{quoted(name_within(t.name, "id"))} PRIMARY KEY (\{column("id")})",
    ]
    for c in t.columns {
      let name = column(c.name)
      // An erased value is none.
      let may_be_none = c.ty.nullable() || c.ty.personal()
      lines.push(
        "\{name} \{sql_type(c.ty, dialect)}\{if may_be_none { "" } else { " NOT NULL" }}",
      )
      if c.has_mark() {
        let mark = erased_mark(c.name)
        lines.push("\{mark} \{flag} NOT NULL DEFAULT \{no}")
        limits.push(
          "CONSTRAINT \{quoted(name_within(t.name, mark_name(c.name)))} CHECK (NOT (\{mark} AND \{name} IS NOT NULL))",
        )
      }
      if c.refers is Some(to) {
        let index = quoted(name_within(t.name, c.name))
        let held = "CONSTRAINT \{index} FOREIGN KEY (\{name}) REFERENCES \{table(to)} (\{column("id")}) DEFERRABLE INITIALLY DEFERRED"
        match dialect {
          Sqlite => limits.push(held)
          Postgres =>
            after.push({
              table: t.name,
              sql: "ALTER TABLE \{table(t.name)} ADD \{held}",
            })
        }
        after.push({
          table: t.name,
          sql: "CREATE INDEX \{index} ON \{table(t.name)} (\{name})",
        })
      }
    }
    out.push({
      table: t.name,
      sql: "\{make} \{table(t.name)} (\n\{[..lines, ..limits].join(",\n")}\n)\{kind}",
    })
  }
  [..out, ..after]
}

///|
/// What makes the tables in an empty database.
pub fn ddl(tables : Array[Table], dialect : @driver.Dialect) -> Array[String] {
  statements(tables, dialect).map(s => s.sql)
}
