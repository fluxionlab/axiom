///|
/// A column of a table, as the plan declares it.
priv struct Column {
  name : String
  ty : @plan.TypePlan
  /// The entity whose row it has the id of, when the database is to hold it to that.
  refers : String?
  /// The kernel works it out from other rows.
  computed : Bool
  /// Nothing the kernel keeps besides the row says what is in it: it is personal, secret, or was taken out
  /// of what is personal.
  hidden : Bool
}

///|
/// The table of an entity.
priv struct Table {
  name : String
  columns : Array[Column]
  keys : Array[@plan.KeyPlan]
  timers : Array[Timer]
  /// What always holds of a row, as the database can say it, and which of the checks it is.
  checks : Array[(Int32, @plan.Ast)]
  aparts : Array[@plan.ApartPlan]
  /// Whether it is kept when a row was born.
  born : Bool
  /// The columns of which it is kept what they were then.
  born_as : Array[String]
  /// Whether it is put on record what becomes of its rows.
  recorded : Bool
  /// By what the rows of a group are found that columns of other rows are computed from: the name of the index, and
  /// the columns. Those that point at one row are found as they are for every reference; so it is where they are the
  /// same in some columns, and where they stand in a line, of which the order is the last.
  lines : Array[(String, Array[String])]
}

///|
/// A timer of the rows of a table: the column with the moment, and what holds of every row for which
/// it can go off, as far as it is said of the columns of states: the column, and the states.
priv struct Timer {
  name : String
  at : String
  states : Array[(String, Array[String])]
}

///|
/// The rows for which it has not gone off for the moment that is there now.
fn Timer::waits(self : Timer, before : String) -> String {
  let at = "\{before}\{@names.column(self.at)}"
  let fired = "\{before}\{@names.fired(self.name)}"
  let out = ["\{at} IS NOT NULL", "(\{fired} IS NULL OR \{fired} <> \{at})"]
  for one in self.states {
    out.push(among(one, before))
  }
  out.join(" AND ")
}

///|
fn among(one : (String, Array[String]), before : String) -> String {
  let listed = one.1.map(s => "'\{s.replace_all(old="'", new="''")}'")
  "\{before}\{@names.column(one.0)} IN (\{listed.join(", ")})"
}

///|
/// What a condition says of the states of the row itself, wherever it holds.
fn states_in(
  x : @plan.Ast,
  columns : Array[String],
) -> Array[(String, Array[String])] {
  let column = (x : @plan.Ast) => {
    match x {
      Cell(Host, path) if path.hops is [] && columns.contains(path.column) =>
        Some(path.column)
      _ => None
    }
  }
  match x {
    Apply(And, parts) => parts.map(p => states_in(p, columns)).flatten()
    Held(h) if h.on is Host && h.at is [] => states_in(h.body, columns)
    Apply(Equal, [a, Lit(Choice(s))]) | Apply(Equal, [Lit(Choice(s)), a]) =>
      match column(a) {
        Some(c) => [(c, [s])]
        None => []
      }
    Apply(In, [a, .. all]) => {
      let states = []
      for one in all {
        guard one is Lit(Choice(s)) else { return [] }
        states.push(s)
      }
      match column(a) {
        Some(c) if !states.is_empty() => [(c, states)]
        _ => []
      }
    }
    _ => []
  }
}

///|
/// Whether it has the mark `erased_mark` beside it.
fn Column::has_mark(self : Column) -> Bool {
  self.ty.personal() && self.ty.nullable()
}

///|
/// The tables of the entities, in the order they are declared.
fn tables_of(program : @plan.Program) -> Array[Table] {
  let hidden = program.hidden()
  program.entities.map(e => {
    name: e.name,
    columns: e.columns
    .filter(c => !looks_up(program, e.name, c.name))
    .map(c => {
      name: c.name,
      ty: c.ty,
      // What is computed has the id from a row that is held to it already. So has a row nobody writes: it goes with
      // those it is made of, and were it held as well, whoever puts it there would have to hold that row too.
      refers: if c.how is Derived || e.projects is Some(_) {
        None
      } else {
        c.ty.points_to()
      },
      computed: c.how is Derived,
      hidden: hidden.column(e.name, c),
    }),
    keys: match program.limits_of(e.name) {
      Some(l) => l.keys
      None => []
    },
    checks: match program.limits_of(e.name) {
      Some(l) => l.checks.mapi((i, c) => (i, c.cond))
      None => []
    },
    aparts: match program.limits_of(e.name) {
      Some(l) => l.aparts
      None => []
    },
    born: keys_plan_of(program, e.name).iter().any(k => k.replays),
    born_as: if keys_plan_of(program, e.name).iter().any(k => k.replays) {
      e.columns
      .filter(c => {
        c.how is (Mutable | Kept(_) | State(_)) && !hidden.column(e.name, c)
      })
      .map(c => c.name)
    } else {
      []
    },
    recorded: !program.unrecorded.contains(e.name),
    lines: [
      ..lines_of_group(program, e.name),
      // By a reference they are looked for all the same.
      ..if e.projects is Some(_) {
        e.columns
        .filter(c => c.how is Link)
        .map(c => (@names.reference(e.name, c.name), [c.name]))
      } else {
        []
      },
    ],
    timers: {
      let states = e.columns.filter(c => c.how is State(_)).map(c => c.name)
      program.timers
      .filter(t => t.entity == e.name)
      .map(t => Timer::{
        name: t.name,
        at: t.at,
        states: states_in(t.while_, states),
      })
    },
  })
}

///|
/// Every line has one of its own. Rows that are the same in some columns and stand in no line have one for all that
/// is computed from them, unless a line begins with these columns.
fn lines_of_group(
  program : @plan.Program,
  entity : String,
) -> Array[(String, Array[String])] {
  let lines = []
  let groups = []
  for d in program.derived {
    guard d.source == entity && !(d.formula is Lookup(_)) else { continue }
    let name = @names.line_index(d.entity, d.column)
    let columns = d.by.columns()
    if line_in_sql(d) is Some((by, _)) {
      lines.push((name, [..columns, by]))
    } else if d.by is Alike(_) {
      groups.push((name, columns))
    }
  }
  for group in groups {
    if !lines
      .iter()
      .any(line => {
        line.1.length() >= group.1.length() &&
        line.1[:group.1.length()] == group.1[:]
      }) {
      lines.push(group)
    }
  }
  lines
}

///|
/// Which rows a key holds of, as the index has it. PostgreSQL uses the index for a statement only
/// when this stands in it word for word.
fn key_holds(key : @plan.KeyPlan, before : String) -> String {
  let mut out = "\{before}\{@names.own(Aside)} = 0"
  if key.while_ is Some(one) {
    out += " AND " + among(one, before)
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
/// Its name in the database, which is cut where it is too long.
fn Table::called(self : Table) -> String {
  bare(@names.table(self.name))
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
    (Int | Time | Span | Date | Decimal(_, _), Postgres) => "bigint"
    (Int | Time | Span | Date | Decimal(_, _), Sqlite) => "INTEGER"
    (Bool, Postgres) => "boolean"
    (Bool, Sqlite) => "INTEGER"
    (Vector(n), Postgres) => "vector(\{n})"
    _ => text_type(dialect)
  }
}

///|
/// The type a parameter is told to be of on PostgreSQL.
fn cast_type(ty : @plan.TypePlan) -> String {
  match ty.bare() {
    Int | Time | Span | Date | Decimal(_, _) => "bigint"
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
  let text = text_type(dialect)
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
    if t.born {
      lines.push("\{@names.own(Born)} \{whole} NOT NULL")
    }
    if !t.born_as.is_empty() {
      lines.push("\{@names.own(BornAs)} \{text} NOT NULL")
    }
    for timer in t.timers {
      lines.push("\{@names.fired(timer.name)} \{whole}")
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
              table: t.called(),
              sql: "ALTER TABLE \{@names.table(t.name)} ADD \{held}",
            })
        }
        after.push({
          table: t.called(),
          sql: "CREATE INDEX \{index} ON \{@names.table(t.name)} (\{name})",
        })
      }
    }
    for one in t.checks {
      if t.said(one.1, dialect) is Some(said) {
        limits.push(
          "CONSTRAINT \{@names.row_check(t.name, one.0)} CHECK ((\{said}) IS TRUE)",
        )
      }
    }
    for i, apart in t.aparts {
      limits.push(apart_order(t, i, apart))
      match dialect {
        Postgres => limits.push(apart_constraint(t, i, apart))
        Sqlite =>
          after.push({ table: t.called(), sql: apart_index(t, i, apart), })
      }
    }
    out.push({
      table: t.called(),
      sql: made(@names.table(t.name), [..lines, ..limits], dialect, temporary),
    })
    for i, key in t.keys {
      after.push({ table: t.called(), sql: key_index(t, i, key, dialect), })
    }
    for line in t.lines {
      after.push({
        table: t.called(),
        sql: "CREATE INDEX \{line.0} ON \{@names.table(t.name)} (\{[..line.1, "id"].map(@names.column).join(", ")})",
      })
    }
    for timer in t.timers {
      after.push({
        table: t.called(),
        sql: "CREATE INDEX \{@names.due_index(t.name, timer.name)} ON \{@names.table(t.name)} (\{@names.column(timer.at)}) WHERE \{timer.waits("")}",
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
    ..kernel_statements(
      self.dialect,
      temporary~,
      by_done=!self.program.replays_by_received().is_empty(),
    ),
    ..statements(self.tables, self.dialect, temporary~),
  ]
}

///|
fn keys_plan_of(
  program : @plan.Program,
  entity : String,
) -> Array[@plan.KeyPlan] {
  program.limits.filter(l => l.entity == entity).map(l => l.keys).flatten()
}

///|
/// The type of every column with text. On PostgreSQL it is ordered by its bytes, whatever the
/// database does with a language: so does SQLite, and so do the rules that are worked out in memory.
fn text_type(dialect : @driver.Dialect) -> String {
  match dialect {
    Sqlite => "TEXT"
    Postgres => "TEXT COLLATE \"C\""
  }
}
