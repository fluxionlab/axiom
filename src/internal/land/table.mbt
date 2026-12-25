///|
/// A column of a table, as the plan declares it.
#derive(Eq, Debug)
priv struct Column {
  name : String
  ty : @plan.TypePlan
  /// The entity whose row it has the id of, when the database is to hold it to that.
  refers : String?
  /// The kernel works it out from other rows.
  computed : Bool
}

///|
/// The table of an entity.
#derive(Eq, Debug)
priv struct Table {
  name : String
  columns : Array[Column]
  keys : Array[@plan.KeyPlan]
  /// The columns in which a timer waits for a moment.
  due : Array[String]
}

///|
/// Whether it has the mark `erased_mark` beside it.
fn Column::has_mark(self : Column) -> Bool {
  self.ty.personal() && self.ty.nullable()
}

///|
/// The tables of the entities, in the order they are declared.
fn tables_of(program : @plan.Program) -> Array[Table] {
  program.entities.map(e => {
    name: e.name,
    columns: e.columns
    .filter(c => !looks_up(program, e.name, c.name))
    .map(c => {
      name: c.name,
      ty: c.ty,
      // What is computed has the id from a row that is held to it already.
      refers: if c.how is (Derived | Tail(_, _)) {
        None
      } else {
        c.ty.points_to()
      },
      computed: c.how is Derived,
    }),
    keys: match program.limits_of(e.name) {
      Some(l) => l.keys
      None => []
    },
    due: {
      let out = []
      for t in program.timers {
        if t.entity == e.name && !out.contains(t.at) {
          out.push(t.at)
        }
      }
      out
    },
  })
}

///|
/// Which rows a key holds of, as the index has it. PostgreSQL uses the index for a statement only
/// when this stands in it word for word.
fn key_holds(key : @plan.KeyPlan, before : String) -> String {
  let mut out = "\{before}\{@names.own(Aside)} = 0"
  if key.while_ is Some((state, those)) {
    let listed = those.map(s => "'\{s.replace_all(old="'", new="''")}'")
    out += " AND \{before}\{@names.column(state)} IN (\{listed.join(", ")})"
  }
  out
}

///|
/// The index of a key. A row that has aside set has given up its key for the moment, and one without
/// a value in every column has none.
fn key_index(
  t : Table,
  place : Int32,
  key : @plan.KeyPlan,
  dialect : @driver.Dialect,
) -> String {
  let columns = key.columns.map(@names.column)
  let mut where_ = key_holds(key, "")
  let listed = if key.pair && columns is [a, b] {
    // `LEAST` passes over a value that is not there, and `min` does not.
    where_ += " AND \{a} IS NOT NULL AND \{b} IS NOT NULL"
    match dialect {
      Postgres => "LEAST(\{a}, \{b}), GREATEST(\{a}, \{b})"
      Sqlite => "min(\{a}, \{b}), max(\{a}, \{b})"
    }
  } else {
    columns.join(", ")
  }
  "CREATE UNIQUE INDEX \{@names.key_index(t.name, place)} ON \{@names.table(t.name)} (\{listed}) WHERE \{where_}"
}

///|
/// Whether the column is one of the row above. It is not kept.
fn looks_up(program : @plan.Program, entity : String, column : String) -> Bool {
  program.derived
  .iter()
  .any(d => d.entity == entity && d.column == column && d.formula is Lookup(_))
}

///|
fn Table::column(self : Table, name : String) -> Column? {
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
/// The type a parameter is told to be of on PostgreSQL.
fn cast_type(ty : @plan.TypePlan) -> String {
  match ty.bare() {
    Int | Time | Span | Decimal(_, _) => "bigint"
    Bool => "boolean"
    Vector(n) => "vector(\{n})"
    _ => "text"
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
  let out = []
  let after = []
  for t in tables {
    let lines = [
      "\{@names.column("id")} \{text} NOT NULL",
      "\{@names.own(Version)} \{whole} NOT NULL",
      "\{@names.own(LastEvent)} \{text} NOT NULL",
    ]
    if !t.keys.is_empty() {
      lines.push("\{@names.own(Aside)} \{whole} NOT NULL DEFAULT 0")
    }
    let limits = [
      "CONSTRAINT \{@names.primary_key(t.name)} PRIMARY KEY (\{@names.column("id")})",
    ]
    for c in t.columns {
      let name = @names.column(c.name)
      // An erased value is none.
      let may_be_none = c.ty.nullable() || c.ty.personal()
      lines.push(
        "\{name} \{sql_type(c.ty, dialect)}\{if may_be_none { "" } else { " NOT NULL" }}",
      )
      if c.has_mark() {
        let mark = @names.erased_mark(c.name)
        lines.push("\{mark} \{flag} NOT NULL DEFAULT \{no}")
        limits.push(
          "CONSTRAINT \{@names.erased_check(t.name, c.name)} CHECK (NOT (\{mark} AND \{name} IS NOT NULL))",
        )
      }
      if c.refers is Some(to) {
        let index = @names.reference(t.name, c.name)
        let held = "CONSTRAINT \{index} FOREIGN KEY (\{name}) REFERENCES \{@names.table(to)} (\{@names.column("id")}) DEFERRABLE INITIALLY DEFERRED"
        match dialect {
          Sqlite => limits.push(held)
          Postgres =>
            after.push({
              table: t.name,
              sql: "ALTER TABLE \{@names.table(t.name)} ADD \{held}",
            })
        }
        after.push({
          table: t.name,
          sql: "CREATE INDEX \{index} ON \{@names.table(t.name)} (\{name})",
        })
      }
    }
    out.push({
      table: t.name,
      sql: made(@names.table(t.name), [..lines, ..limits], dialect, temporary),
    })
    for i, key in t.keys {
      after.push({ table: t.name, sql: key_index(t, i, key, dialect), })
    }
    for at in t.due {
      let column = @names.column(at)
      after.push({
        table: t.name,
        sql: "CREATE INDEX \{@names.due_index(t.name, at)} ON \{@names.table(t.name)} (\{column}) WHERE \{column} IS NOT NULL",
      })
    }
  }
  [..out, ..after]
}

///|
/// What makes everything in an empty database.
fn Tables::statements(
  self : Tables,
  temporary~ : Bool = false,
) -> Array[Statement] {
  [
    ..kernel_statements(self.dialect, temporary~),
    ..statements(self.tables, self.dialect, temporary~),
  ]
}
