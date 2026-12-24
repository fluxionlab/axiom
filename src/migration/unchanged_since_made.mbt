// Whether a table or a column that a discarded migration made is still what its
// statements make, or somebody has changed it since.

///|
/// The parts of the table `live` that are not as `statements`, the first of which
/// made it, would make them. An index that is gone, or a reference that a later
/// statement would add, is made again and does not count.
async fn changed_since_made(
  driver : &@driver.DatabaseDriver,
  catalog : DatabaseCatalog,
  live : CatalogTable,
  statements : Array[String],
) -> Array[String] raise MigrationError {
  let out : Array[String] = []
  if driver.dialect() is Sqlite {
    let kept = statements.map(
      // SQLite keeps the statement without this.
      sql => sql.replace(old=" IF NOT EXISTS", new=""),
    )
    if live.raw_sql != Some(kept[0]) {
      out.push("its definition")
    }
    for name, index in live.indexes {
      if !kept.contains(index.definition) {
        out.push("the index '\{name}'")
      }
    }
    for dependent in catalog.sqlite_dependents {
      if dependent.kind == "trigger" &&
        ascii_to_lower(dependent.table_name) == ascii_to_lower(live.name) {
        out.push(dependent.described())
      }
    }
    return out
  }
  let expected = postgres_table_as_made(statements)
  let there = postgres_table_as_is(driver, live.name)
  for name, column in there.columns {
    if expected.columns.get(name) != Some(column) {
      out.push("the column '\{name}'")
    }
  }
  for constraint in there.constraints {
    if !expected.constraints.contains(constraint) &&
      !expected.later.contains(constraint) {
      out.push(constraint.described())
    }
  }
  for constraint in expected.constraints {
    if !there.constraints.contains(constraint) {
      out.push(constraint.described())
    }
  }
  for name, index in live.indexes {
    guard !there.names.contains(name) else { continue }
    let as_made = statements
      .iter()
      .any(sql => {
        guard sql_tokens(sql.to_array(), dialect=Postgres) is Some(tokens) &&
          sql_find_keyword(tokens, ["ON"]) is Some(on) &&
          on > 0 &&
          tokens[on - 1].kind is Quoted(made) else {
          false
        }
        made == name &&
        (sql_find_keyword(tokens, ["UNIQUE"]) is Some(_)) == index.is_unique &&
        parse_index_method(sql, Postgres) ==
        parse_index_method(index.definition, Postgres) &&
        ({
          let (columns, condition) = parse_index_columns_and_where(
            sql,
            Postgres,
          )
          let (columns_there, condition_there) = parse_index_columns_and_where(
            index.definition,
            Postgres,
          )
          let normal = (condition : String?) => {
            condition.map(c => normalize_sql_predicate(c, dialect=Postgres))
          }
          columns == columns_there &&
          normal(condition) == normal(condition_there)
        })
      })
    if !as_made {
      out.push("the index '\{name}'")
    }
  }
  for trigger in there.triggers {
    out.push("the trigger '\{trigger}'")
  }
  out
}

///|
/// Whether the column `name` of `live` is not as the statement `add` makes it.
async fn column_changed_since_added(
  driver : &@driver.DatabaseDriver,
  live : CatalogTable,
  name : String,
  add : String,
) -> Bool raise MigrationError {
  let dialect = driver.dialect()
  let chars = add.to_array()
  // `ALTER TABLE "t" ADD COLUMN "c" ...`
  guard sql_tokens(chars, dialect~) is Some(tokens) && tokens.length() > 5 else {
    return true
  }
  if dialect is Sqlite {
    guard read_sqlite_table_definition(live) is Ok(definition) &&
      definition.parts.iter().find_first(p => p.column == Some(name))
      is Some(part) else {
      return true
    }
    return definition.text(part.tokens) != sql_text(chars[tokens[5].start:])
  }
  let expected = postgres_parts_as_made(sql_table_parts(tokens[5:]), chars)
  let there = postgres_table_as_is(driver, live.name)
  there.columns.get(name) != expected.columns.get(name) ||
  there.constraints
  .iter()
  .any(c => c.columns.contains(name) && !expected.constraints.contains(c)) ||
  expected.constraints.iter().any(c => !there.constraints.contains(c))
}

///|
/// What a PostgreSQL table is beside the types of its columns and its indexes.
priv struct PostgresTable {
  columns : Map[String, PostgresColumn]
  constraints : Array[PostgresConstraint]
  /// The constraints that statements after the first add.
  later : Array[PostgresConstraint]
  /// The names of the constraints, which their indexes have too.
  names : Array[String]
  triggers : Array[String]
}

///|
#derive(Eq)
priv struct PostgresColumn {
  not_null : Bool
  /// Whether the database gives it a value.
  given : Bool
}

///|
priv struct PostgresConstraint {
  /// `PRIMARY KEY`, `UNIQUE`, `FOREIGN KEY` or `CHECK`.
  kind : String
  columns : Array[String]
  /// What it refers to, or the name and the condition of a CHECK.
  what : String
}

///|
/// The columns of a CHECK are in its condition.
impl Eq for PostgresConstraint with fn equal(self, other) {
  self.kind == other.kind &&
  self.what == other.what &&
  (self.kind == "CHECK" || self.columns == other.columns)
}

///|
fn PostgresConstraint::described(self : PostgresConstraint) -> String {
  "the constraint \{self.kind} (\{self.columns.join(", ")}) \{self.what}"
  .trim_end()
  .to_owned()
}

///|
fn postgres_table_as_made(statements : Array[String]) -> PostgresTable {
  let chars = statements[0].to_array()
  let made = match sql_tokens(chars, dialect=Postgres) {
    Some(tokens) =>
      match
        (0)
        .until(tokens.length())
        .find_first(i => tokens[i].kind is Symbol('(')) {
        Some(open) =>
          match sql_group_end(tokens, open) {
            Some(close) =>
              postgres_parts_as_made(
                sql_table_parts(tokens[open + 1:close]),
                chars,
              )
            None => postgres_parts_as_made([], chars)
          }
        None => postgres_parts_as_made([], chars)
      }
    None => postgres_parts_as_made([], chars)
  }
  for sql in statements[1:] {
    guard sql_tokens(sql.to_array(), dialect=Postgres) is Some(tokens) &&
      sql_find_keyword(tokens, ["FOREIGN"]) is Some(at) &&
      at + 6 < tokens.length() &&
      tokens[at + 3].kind is Quoted(column) &&
      tokens[at + 6].kind is Quoted(table) else {
      continue
    }
    made.later.push({ kind: "FOREIGN KEY", columns: [column], what: table, })
  }
  made
}

///|
fn postgres_parts_as_made(
  parts : Array[SqlitePart],
  chars : Array[Char],
) -> PostgresTable {
  let columns : Map[String, PostgresColumn] = Map([])
  let constraints : Array[PostgresConstraint] = []
  for part in parts {
    let tokens = part.tokens
    let has = (words : Array[String]) => sql_find_keyword(tokens, words)
    match part.column {
      Some(name) => {
        let key = has(["PRIMARY"]) is Some(_)
        columns[name] = {
          not_null: key ||
          (0)
          .until(tokens.length() - 1)
          .any(i => sql_is_keywords(tokens[i:i + 2], ["NOT", "NULL"])),
          given: has([
            "DEFAULT", "GENERATED", "SERIAL", "BIGSERIAL", "SMALLSERIAL",
          ])
          is Some(_),
        }
        if key {
          constraints.push({ kind: "PRIMARY KEY", columns: [name], what: "", })
        }
        if has(["REFERENCES"]) is Some(at) &&
          at + 1 < tokens.length() &&
          tokens[at + 1].kind is (Quoted(table) | Word(table)) {
          constraints.push({
            kind: "FOREIGN KEY",
            columns: [name],
            what: table,
          })
        }
      }
      None =>
        if has(["CHECK"]) is Some(at) && tokens[1].kind is Quoted(name) {
          let body = sql_text(
            chars[tokens[at].start:tokens[tokens.length() - 1].end],
          )
          constraints.push(postgres_check(name, body))
        } else if has(["UNIQUE"]) is Some(at) {
          constraints.push({
            kind: "UNIQUE",
            columns: tokens[at + 1:]
            .iter()
            .filter_map(t => {
              if t.kind is Quoted(name) {
                Some(name)
              } else {
                None
              }
            })
            .collect(),
            what: "",
          })
        }
    }
  }
  { columns, constraints, later: [], names: [], triggers: [], }
}

///|
fn postgres_check(name : String, definition : String) -> PostgresConstraint {
  {
    kind: "CHECK",
    columns: [],
    what: "'\{name}' \{normalize_sql_predicate(definition, dialect=Postgres)}",
  }
}

///|
async fn postgres_table_as_is(
  driver : &@driver.DatabaseDriver,
  table : String,
) -> PostgresTable raise MigrationError {
  let query = async fn(
    sql : String,
  ) -> Array[@driver.SqlRow] raise MigrationError {
    driver.query(sql, [Text(table)]) catch {
      err => raise MigrationError::Driver(err)
    }
  }
  let of_table = "(SELECT c.oid FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND c.relname = $1)"
  let text = (row : @driver.SqlRow, at : Int32) => {
    match row.get_at(at) {
      Some(Text(value)) => value
      _ => ""
    }
  }
  let columns : Map[String, PostgresColumn] = Map([])
  for
    row in query(
      "SELECT attname, attnotnull::text, (atthasdef OR attidentity <> '')::text FROM pg_attribute WHERE attrelid = \{of_table} AND attnum > 0 AND NOT attisdropped ORDER BY attnum",
    ) {
    columns[text(row, 0)] = {
      not_null: text(row, 1) == "true",
      given: text(row, 2) == "true",
    }
  }
  let constraints : Array[PostgresConstraint] = []
  let names : Array[String] = []
  for
    row in query(
      // A constraint for NOT NULL, `n`, is with its column.
      "SELECT con.conname, con.contype::text, pg_get_constraintdef(con.oid), (SELECT string_agg(a.attname, chr(10) ORDER BY k.nr) FROM unnest(con.conkey) WITH ORDINALITY AS k(num, nr) JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.num), f.relname FROM pg_constraint con LEFT JOIN pg_class f ON f.oid = con.confrelid WHERE con.conrelid = \{of_table} AND con.contype <> 'n' ORDER BY con.conname",
    ) {
    let definition = text(row, 2)
    let on = text(row, 3)
      .split("\n")
      .map(column => column.to_owned())
      .filter(column => column != "")
      .collect()
    // Anything after the last parenthesis is an option the framework never gives.
    let plain = definition.has_suffix(")")
    let options = if plain { "" } else { " " + definition }
    names.push(text(row, 0))
    constraints.push(
      match text(row, 1) {
        "p" => { kind: "PRIMARY KEY", columns: on, what: options, }
        "u" => { kind: "UNIQUE", columns: on, what: options, }
        "f" =>
          { kind: "FOREIGN KEY", columns: on, what: text(row, 4) + options, }
        "c" => { ..postgres_check(text(row, 0), definition), columns: on, }
        _ => { kind: definition, columns: on, what: "", }
      },
    )
  }
  let triggers = query(
    "SELECT tgname FROM pg_trigger WHERE tgrelid = \{of_table} AND NOT tgisinternal ORDER BY tgname",
  ).map(row => text(row, 0))
  { columns, constraints, later: [], names, triggers, }
}
