// SQLite cannot change the type, the nullability or a CHECK of a column in
// place, so the migration engine makes the table anew and copies the rows. The
// declared columns and the constraints the framework manages come from the
// schema. Everything else the table has (columns, constraints and options of its
// definition, triggers) is nobody's to drop: it is taken over from the
// definition the database keeps, word for word, or the migration is refused
// before it begins.

///|
/// A lexical unit of a SQL statement: characters `start` to `end` of its text.
priv struct SqlToken {
  kind : SqlTokenKind
  start : Int32
  end : Int32
}

///|
priv enum SqlTokenKind {
  /// Letters, digits, `_`, `$` and whatever is not ASCII: a keyword, a name or a
  /// number.
  Word(String)
  /// A name in double quotes, backquotes or brackets, without them.
  Quoted(String)
  /// Text in single quotes, without them.
  Literal(String)
  Symbol(Char)
}

///|
fn sql_text(chars : ArrayView[Char]) -> String {
  let out = StringBuilder()
  for c in chars {
    out.write_char(c)
  }
  out.to_string()
}

///|
/// The characters of `sql` with a space in place of each comment, so that a part
/// of it can be put before other text.
fn sql_without_comments(sql : String) -> Array[Char] {
  let chars = sql.to_array()
  let n = chars.length()
  let out : Array[Char] = []
  let mut i = 0
  while i < n {
    let c = chars[i]
    if c is ('\'' | '"' | '`' | '[') {
      let close = if c == '[' { ']' } else { c }
      out.push(c)
      i = i + 1
      // A doubled quote ends one quotation and begins the next.
      while i < n && chars[i] != close {
        out.push(chars[i])
        i = i + 1
      }
      if i < n {
        out.push(close)
        i = i + 1
      }
    } else if c == '-' && i + 1 < n && chars[i + 1] == '-' {
      while i < n && chars[i] != '\n' {
        i = i + 1
      }
      out.push(' ')
    } else if c == '/' && i + 1 < n && chars[i + 1] == '*' {
      i = i + 2
      while i < n && !(chars[i] == '*' && i + 1 < n && chars[i + 1] == '/') {
        i = i + 1
      }
      i = i + 2
      out.push(' ')
    } else {
      out.push(c)
      i = i + 1
    }
  }
  out
}

///|
/// The tokens of a statement without comments.
fn sql_tokens(chars : Array[Char]) -> Array[SqlToken] {
  let n = chars.length()
  let out : Array[SqlToken] = []
  let mut i = 0
  while i < n {
    let c = chars[i]
    let start = i
    if c is (' ' | '\t' | '\n' | '\r' | '\u{0C}') {
      i = i + 1
    } else if c is ('\'' | '"' | '`' | '[') {
      let close = if c == '[' { ']' } else { c }
      let text = StringBuilder()
      i = i + 1
      while i < n {
        if chars[i] == close {
          if close != ']' && i + 1 < n && chars[i + 1] == close {
            i = i + 1
          } else {
            break
          }
        }
        text.write_char(chars[i])
        i = i + 1
      }
      i = i + 1
      out.push({
        kind: if c == '\'' {
          Literal(text.to_string())
        } else {
          Quoted(text.to_string())
        },
        start,
        end: if i > n {
          n
        } else {
          i
        },
      })
    } else if is_ident_char(c) || c == '$' || c.to_int() >= 0x80 {
      while i < n &&
            (
              is_ident_char(chars[i]) ||
              chars[i] == '$' ||
              chars[i].to_int() >= 0x80
            ) {
        i = i + 1
      }
      out.push({ kind: Word(sql_text(chars[start:i])), start, end: i, })
    } else {
      i = i + 1
      out.push({ kind: Symbol(c), start, end: i, })
    }
  }
  out
}

///|
fn SqlToken::is_keyword(self : SqlToken, keywords : Array[String]) -> Bool {
  self.kind is Word(word) && keywords.contains(ascii_to_upper(word))
}

///|
/// A part of a `CREATE TABLE` statement: a column or a table constraint.
priv struct SqlitePart {
  /// The name of the column, or of the constraint if it has one.
  name : String?
  text : String
  tokens : Array[SqlToken]
}

///|
/// A `CREATE TABLE` statement in its parts, as they are written.
priv struct SqliteTableDefinition {
  columns : Array[SqlitePart]
  constraints : Array[SqlitePart]
  /// What follows the closing parenthesis, such as `STRICT`.
  options : String
}

///|
/// `None` if `sql` has no list of columns.
fn parse_sqlite_table_definition(sql : String) -> SqliteTableDefinition? {
  let chars = sql_without_comments(sql)
  let tokens = sql_tokens(chars)
  let columns : Array[SqlitePart] = []
  let constraints : Array[SqlitePart] = []
  let mut depth = 0
  let mut part : Array[SqlToken] = []
  let finish = fn(tokens : Array[SqlToken]) {
    guard !tokens.is_empty() else { return }
    let text = sql_text(chars[tokens[0].start:tokens[tokens.length() - 1].end])
    let name_of = fn(token : SqlToken) -> String? {
      match token.kind {
        Word(name) | Quoted(name) | Literal(name) => Some(name)
        Symbol(_) => None
      }
    }
    if tokens[0].is_keyword(["CONSTRAINT"]) && tokens.length() > 1 {
      constraints.push({ name: name_of(tokens[1]), text, tokens, })
    } else if tokens[0].is_keyword(["PRIMARY", "UNIQUE", "CHECK", "FOREIGN"]) {
      constraints.push({ name: None, text, tokens, })
    } else {
      columns.push({ name: name_of(tokens[0]), text, tokens, })
    }
  }
  for token in tokens {
    match token.kind {
      Symbol('(') => {
        depth = depth + 1
        if depth > 1 {
          part.push(token)
        }
      }
      Symbol(')') => {
        depth = depth - 1
        if depth == 0 {
          finish(part)
          return Some({
            columns,
            constraints,
            options: sql_text(chars[token.end:]).trim().to_owned(),
          })
        }
        part.push(token)
      }
      Symbol(',') if depth == 1 => {
        finish(part)
        part = []
      }
      _ => if depth > 0 { part.push(token) }
    }
  }
  None
}

///|
/// Whether one of `names`, in lower case, is among `tokens`. SQLite takes text in
/// single quotes for a name in some places, so that counts too.
fn sql_mentions(tokens : ArrayView[SqlToken], names : Array[String]) -> Bool {
  tokens
  .iter()
  .any(token => {
    match token.kind {
      Word(name) | Quoted(name) | Literal(name) =>
        names.contains(ascii_to_lower(name))
      Symbol(_) => false
    }
  })
}

///|
fn sql_statement_mentions(sql : String, names : Array[String]) -> Bool {
  sql_mentions(sql_tokens(sql_without_comments(sql)), names)
}

///|
/// The words of a constraint, for comparison: names in lower case and unquoted.
fn sql_normal_form(tokens : ArrayView[SqlToken]) -> String {
  let out : Array[String] = []
  for token in tokens {
    out.push(
      match token.kind {
        Word(name) | Quoted(name) => ascii_to_lower(name)
        Literal(text) => "'\{text}'"
        Symbol(c) => c.to_string()
      },
    )
  }
  out.join(" ")
}

///|
/// What of a table the schema does not declare and a rebuild takes over.
priv struct UndeclaredParts {
  columns : Array[SqlitePart]
  constraints : Array[SqlitePart]
  options : String
}

///|
/// A column whose value is computed from others has none to copy.
fn SqlitePart::is_generated_column(self : SqlitePart) -> Bool {
  let mut depth = 0
  for token in self.tokens {
    match token.kind {
      Symbol('(') => depth = depth + 1
      Symbol(')') => depth = depth - 1
      _ => if depth == 0 && token.is_keyword(["AS"]) { return true }
    }
  }
  false
}

///|
fn refuse_sqlite_rebuild(table : String, reason : String) -> MigrationError {
  MigrationError::DialectCapability(
    dialect=Sqlite,
    operation="rebuild-table",
    reason="SQLite has to make the table '" +
      table +
      "' anew for this migration, and " +
      reason,
  )
}

///|
/// The parts of the table `live` that are neither among the declared `columns`
/// nor a constraint of the framework. Raises for a declared column whose
/// definition has more than the framework writes: that would be lost.
fn undeclared_parts(
  live : CatalogTable,
  columns : Array[@storage.ColumnMapping],
) -> UndeclaredParts raise MigrationError {
  guard live.raw_sql.bind(parse_sqlite_table_definition) is Some(definition) else {
    raise refuse_sqlite_rebuild(
      live.name,
      "its definition in the database cannot be read",
    )
  }
  let declared = columns.map(c => ascii_to_lower(c.column_name))
  let kept : Array[SqlitePart] = []
  let changed_by_hand : Array[String] = []
  for column in definition.columns {
    guard column.name is Some(name) && declared.contains(ascii_to_lower(name)) else {
      kept.push(column)
      continue
    }
    if column.tokens[1:]
      .iter()
      .any(token => {
        token.is_keyword([
          "CHECK", "COLLATE", "DEFAULT", "UNIQUE", "GENERATED", "AS", "ON",
        ])
      }) {
      changed_by_hand.push(column.text)
    }
  }
  if !changed_by_hand.is_empty() {
    raise refuse_sqlite_rebuild(
      live.name,
      "the definitions of these declared columns were changed by hand: \{changed_by_hand.join("; ")}. Take out what the schema does not declare first",
    )
  }
  // The rows of a join table are unique by their ends, which the framework
  // writes without a name.
  let ends : Array[String] = []
  for
    list in [
      ["source_id", "target_id"],
      [@storage.merged_type_column_name, "source_id", "target_id"],
    ] {
    ends.push("unique ( " + list.join(" , ") + " )")
  }
  {
    columns: kept,
    constraints: definition.constraints.filter(constraint => {
      !(constraint.name is Some(name) &&
      classify_managed_check_name(name) is Some(_)) &&
      !ends.contains(sql_normal_form(constraint.tokens))
    }),
    options: definition.options,
  }
}

///|
/// The columns whose stored numbers a rebuild multiplies, in lower case.
fn rescaled_columns(ops : Array[ColumnPromotionOp]) -> Array[String] {
  let out : Array[String] = []
  for op in ops {
    let rescaled = match op.evolution_kind {
      IntToDecimal(scale~, ..) => scale > 0
      DecimalWidening(from_scale~, to_scale~, ..) => to_scale > from_scale
      _ => false
    }
    if rescaled {
      out.push(ascii_to_lower(op.column_name))
    }
  }
  out
}

///|
/// Refuses, before anything is changed, a rebuild that could not take over what
/// the schema does not declare. A `Decimal` column is stored as a whole number of
/// its smallest unit, so what an expression makes of a column that becomes one,
/// or gets more digits, would be another value afterwards. A table the schema has
/// no more is left out: it is dropped or kept, not made anew.
fn require_sqlite_rebuild_keeps_undeclared_parts(
  storage : @storage.ERStorage,
  previous : MigrationManifest,
  schema_plan : MigrationSchemaPlan,
  catalog : DatabaseCatalog,
) -> Unit raise MigrationError {
  let table_map = storage.table_map(@kernel.Cap::mint())
  for
    table in collect_evolution_tables_for_dialect(
      Sqlite,
      previous,
      schema_plan,
      catalog,
      Map([]),
    ) {
    guard catalog.tables.get(table) is Some(live) else { continue }
    let shadow = migration_shadow_table_prefix + table
    if catalog.tables.contains(shadow) {
      raise refuse_sqlite_rebuild(
        table,
        "would make it as '\{shadow}' first, a name something in the database has already. Rename or drop that",
      )
    }
    let columns = match find_entity_mapping_by_table(table_map, table) {
      Some(entity) => entity.columns
      None =>
        match find_join_relation_mapping_by_table(table_map, table) {
          Some(relation) => relation.columns
          None => continue
        }
    }
    let parts = undeclared_parts(live, columns)
    let rescaled = rescaled_columns(
      schema_plan.column_promotions.filter(op => op.table_name == table),
    )
    if rescaled.is_empty() {
      continue
    }
    let in_the_way : Array[String] = []
    for column in parts.columns {
      if sql_mentions(column.tokens[1:], rescaled) {
        in_the_way.push("the column '\{column.name.unwrap_or("")}'")
      }
    }
    for constraint in parts.constraints {
      if sql_mentions(constraint.tokens, rescaled) {
        in_the_way.push("the constraint \{constraint.text}")
      }
    }
    for name, index in live.indexes {
      if classify_managed_index_name(name, index.definition) is None &&
        !is_managed_secondary_index_name(name) &&
        parse_index_columns_and_where(index.definition).1 is Some(condition) &&
        sql_statement_mentions(condition, rescaled) {
        in_the_way.push("the condition of the index '\{name}'")
      }
    }
    for dependent in catalog.sqlite_dependents {
      if (
          dependent.table_name == table ||
          sql_statement_mentions(dependent.definition, [ascii_to_lower(table)])
        ) &&
        sql_statement_mentions(dependent.definition, rescaled) {
        in_the_way.push("the \{dependent.kind} '\{dependent.name}'")
      }
    }
    if !in_the_way.is_empty() {
      raise refuse_sqlite_rebuild(
        table,
        "these, which the schema does not declare, use a column whose stored numbers change (\{rescaled.join(", ")}): \{in_the_way.join("; ")}. Drop them before the migration, and make them again afterwards for the new numbers",
      )
    }
  }
}

///|
/// The statements that make a table anew.
priv struct SqliteRebuildPlan {
  table : String
  shadow : String
  create : String
  copy : String
  /// Indexes and triggers of the table, which go with the old one.
  afterwards : Array[String]
}

///|
/// Puts the table made by `plan` in place of the old one, in a transaction for
/// which foreign keys are off.
async fn SqliteRebuildPlan::run_in_tx(
  self : SqliteRebuildPlan,
  tx : &@driver.TransactionConn,
) -> Unit raise MigrationError {
  let run = async fn(sql : String) -> Unit raise MigrationError {
    let _ = tx.execute(sql, []) catch {
      err => raise MigrationError::Driver(err)
    }
  }
  let table = tx.dialect().quote_identifier(self.table)
  let shadow = tx.dialect().quote_identifier(self.shadow)
  run(self.create)
  run(self.copy)
  run("DROP TABLE " + table)
  // Otherwise a view or a trigger that reads the table stops the renaming: at
  // this moment there is no such table. The connection is the application's too,
  // so the setting is put back.
  let rows = tx.query("PRAGMA legacy_alter_table", []) catch {
    err => raise MigrationError::Driver(err)
  }
  let put_back = !rows.is_empty() && rows[0].get_at(0) is Some(Int(0L))
  if put_back {
    run("PRAGMA legacy_alter_table = ON")
  }
  {
    errdefer (if put_back {
      @async.protect_from_cancel(async fn() {
        try {
          let _ = tx.execute("PRAGMA legacy_alter_table = OFF", [])
        } catch {
          _ => ()
        }
      }) catch {
        _ => ()
      }
    })
    run("ALTER TABLE " + shadow + " RENAME TO " + table)
  }
  if put_back {
    run("PRAGMA legacy_alter_table = OFF")
  }
  for sql in self.afterwards {
    run(sql)
  }
}
