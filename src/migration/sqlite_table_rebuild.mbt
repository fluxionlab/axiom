// SQLite cannot change the type, the nullability or a CHECK of a column in
// place, so the migration engine makes the table anew and copies the rows. The
// new table has the definition the database keeps, word for word, but for what
// the migration changes: the type and the `NOT NULL` of the columns it
// converts, and the CHECK constraints the framework writes. A definition that is
// not understood in full, and anything outside the schema that would mean
// something else for the converted columns, stops the migration before it begins.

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
/// The tokens of a statement; comments are between them. `None` if a quotation or
/// a comment does not end.
fn sql_tokens(chars : Array[Char]) -> Array[SqlToken]? {
  let n = chars.length()
  let out : Array[SqlToken] = []
  let is_word = c => is_ident_char(c) || c == '$' || c.to_int() >= 0x80
  let mut i = 0
  while i < n {
    let c = chars[i]
    let start = i
    if c is (' ' | '\t' | '\n' | '\r' | '\u{0C}') {
      i = i + 1
    } else if c == '-' && i + 1 < n && chars[i + 1] == '-' {
      while i < n && chars[i] != '\n' {
        i = i + 1
      }
    } else if c == '/' && i + 1 < n && chars[i + 1] == '*' {
      i = i + 2
      while i + 1 < n && !(chars[i] == '*' && chars[i + 1] == '/') {
        i = i + 1
      }
      guard i + 1 < n else { return None }
      i = i + 2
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
      guard i < n else { return None }
      i = i + 1
      let text = text.to_string()
      let kind = if c == '\'' { Literal(text) } else { Quoted(text) }
      out.push({ kind, start, end: i, })
    } else if is_word(c) {
      while i < n && is_word(chars[i]) {
        i = i + 1
      }
      out.push({ kind: Word(sql_text(chars[start:i])), start, end: i, })
    } else {
      i = i + 1
      out.push({ kind: Symbol(c), start, end: i, })
    }
  }
  Some(out)
}

///|
fn SqlToken::is_keyword(self : SqlToken, keywords : Array[String]) -> Bool {
  self.kind is Word(word) && keywords.contains(ascii_to_upper(word))
}

///|
/// The name a token can be, in lower case: SQLite does not tell names apart by
/// the case of ASCII letters, and takes text in single quotes for a name in some
/// places.
fn SqlToken::name(self : SqlToken) -> String? {
  match self.kind {
    Word(name) | Quoted(name) | Literal(name) => Some(ascii_to_lower(name))
    Symbol(_) => None
  }
}

///|
/// Whether one of `names`, in lower case, is among `tokens`.
fn sql_mentions(tokens : ArrayView[SqlToken], names : Array[String]) -> Bool {
  tokens.iter().any(token => token.name() is Some(name) && names.contains(name))
}

///|
/// Whether `tokens` are the keywords `words` and nothing else.
fn sql_is_keywords(tokens : ArrayView[SqlToken], words : Array[String]) -> Bool {
  tokens.length() == words.length() &&
  (0).until(words.length()).all(i => tokens[i].is_keyword([words[i]]))
}

///|
/// A part of a `CREATE TABLE` statement: a column or a table constraint.
priv struct SqlitePart {
  /// The name of the column as SQLite has it; `None` for a constraint.
  column : String?
  /// The comma before it, unless it is the first.
  comma : Int32?
  tokens : Array[SqlToken]
}

///|
/// A `CREATE TABLE` statement and where its parts are.
priv struct SqliteTableDefinition {
  chars : Array[Char]
  parts : Array[SqlitePart]
  without_rowid : Bool
}

///|
/// The definition of `live`, or why it is not understood.
fn read_sqlite_table_definition(
  live : CatalogTable,
) -> Result[SqliteTableDefinition, String] {
  guard live.raw_sql is Some(sql) else {
    return Err("the database keeps no definition of it")
  }
  let chars = sql.to_array()
  guard sql_tokens(chars) is Some(tokens) &&
    tokens.length() > 4 &&
    sql_is_keywords(tokens[:2], ["CREATE", "TABLE"]) &&
    tokens[2].name() == Some(ascii_to_lower(live.name)) &&
    tokens[3].kind is Symbol('(') else {
    return Err("its definition is not a plain CREATE TABLE")
  }
  let parts : Array[SqlitePart] = []
  let mut depth = 1
  let mut comma : Int32? = None
  let mut part : Array[SqlToken] = []
  let mut end = 4
  let finish = () => {
    guard !part.is_empty() else { return }
    let column = if part[0].is_keyword([
        "CONSTRAINT", "PRIMARY", "UNIQUE", "CHECK", "FOREIGN",
      ]) {
      None
    } else {
      match part[0].kind {
        Word(name) | Quoted(name) | Literal(name) => Some(name)
        Symbol(_) => None
      }
    }
    parts.push({ column, comma, tokens: part, })
  }
  while end < tokens.length() && depth > 0 {
    let token = tokens[end]
    match token.kind {
      Symbol('(') => depth = depth + 1
      Symbol(')') => depth = depth - 1
      _ => ()
    }
    if depth == 1 && token.kind is Symbol(',') {
      finish()
      comma = Some(token.start)
      part = []
    } else if depth > 0 {
      part.push(token)
    }
    end = end + 1
  }
  finish()
  guard depth == 0 else { return Err("its definition does not end") }
  let options = tokens[end:]
    .iter()
    .filter(t => !(t.kind is Symbol(',')))
    .collect()
  let mut without_rowid = false
  let mut at = 0
  while at < options.length() {
    if options[at].is_keyword(["STRICT"]) {
      at = at + 1
    } else if at + 1 < options.length() &&
      sql_is_keywords(options[at:at + 2], ["WITHOUT", "ROWID"]) {
      without_rowid = true
      at = at + 2
    } else {
      return Err("its options are not known")
    }
  }
  let stored = parts
    .filter(p => !p.is_generated_column())
    .filter_map(p => p.column)
  guard stored == live.column_order else {
    return Err("its columns cannot be told from its definition")
  }
  if tokens.iter().any(t => t.is_keyword(["AUTOINCREMENT"])) {
    return Err(
      "it has an AUTOINCREMENT, whose last number would have to be taken along",
    )
  }
  // The old table has another name for a while, and SQLite then looks for this
  // one in vain.
  if (1)
    .until(tokens.length())
    .any(i => {
      tokens[i].kind is Symbol('.') && tokens[i - 1].name() == tokens[2].name()
    }) {
    return Err("its definition puts its own name before a column")
  }
  Ok({ chars, parts, without_rowid, })
}

///|
fn SqliteTableDefinition::text(
  self : SqliteTableDefinition,
  tokens : ArrayView[SqlToken],
) -> String {
  if tokens.is_empty() {
    ""
  } else {
    sql_text(self.chars[tokens[0].start:tokens[tokens.length() - 1].end])
  }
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
/// Whether `tokens`, from `(` on, end where that parenthesis closes.
fn sql_is_one_group(tokens : ArrayView[SqlToken]) -> Bool {
  guard !tokens.is_empty() && tokens[0].kind is Symbol('(') else {
    return false
  }
  let mut depth = 0
  for i, token in tokens {
    match token.kind {
      Symbol('(') => depth = depth + 1
      Symbol(')') => depth = depth - 1
      _ => ()
    }
    if depth == 0 {
      return i == tokens.length() - 1
    }
  }
  false
}

///|
/// Whether a token has the name of a CHECK constraint the framework writes for a
/// declared one.
fn SqlToken::names_managed_check(self : SqlToken) -> Bool {
  self.name() is Some(name) && classify_managed_check_name(name) is Some(Check)
}

///|
/// A CHECK constraint the framework wrote for a declared one, whole.
fn SqlitePart::is_managed_check(self : SqlitePart) -> Bool {
  let tokens = self.tokens
  tokens.length() > 3 &&
  tokens[0].is_keyword(["CONSTRAINT"]) &&
  tokens[1].names_managed_check() &&
  tokens[2].is_keyword(["CHECK"]) &&
  sql_is_one_group(tokens[3:])
}

///|
/// `CHECK (column IS NOT NULL)`, with or without a name: the same whatever number
/// the column holds.
fn SqlitePart::is_not_null_check(self : SqlitePart) -> Bool {
  let tokens = if self.tokens.length() > 2 &&
    self.tokens[0].is_keyword(["CONSTRAINT"]) {
    self.tokens[2:]
  } else {
    self.tokens[:]
  }
  tokens.length() == 7 &&
  tokens[0].is_keyword(["CHECK"]) &&
  tokens[1].kind is Symbol('(') &&
  tokens[2].name() is Some(_) &&
  sql_is_keywords(tokens[3:6], ["IS", "NOT", "NULL"]) &&
  tokens[6].kind is Symbol(')')
}

///|
/// The parts of a column definition the framework may have written: a type, `NOT
/// NULL`, and what the column refers to.
priv struct PlainColumn {
  type_tokens : ArrayView[SqlToken]
  not_null : ArrayView[SqlToken]?
}

///|
/// The words that end the type of a column: each begins a constraint of it.
let sqlite_column_constraint_words : Array[String] = [
  "CONSTRAINT", "DEFAULT", "NULL", "NOT", "PRIMARY", "UNIQUE", "CHECK", "REFERENCES",
  "DEFERRABLE", "COLLATE", "GENERATED", "AS",
]

///|
/// `None` if the definition has anything else.
fn SqlitePart::plain_column(self : SqlitePart) -> PlainColumn? {
  let tokens = self.tokens
  let n = tokens.length()
  let mut at = 1
  while at < n &&
        tokens[at].kind is Word(_) &&
        !tokens[at].is_keyword(sqlite_column_constraint_words) {
    at = at + 1
  }
  if at < n && at > 1 && tokens[at].kind is Symbol('(') {
    while at < n && !(tokens[at].kind is Symbol(')')) {
      at = at + 1
    }
    guard at < n else { return None }
    at = at + 1
  }
  let type_tokens = tokens[1:at]
  let mut not_null : ArrayView[SqlToken]? = None
  let mut refers = false
  while at < n {
    if not_null is None &&
      at + 2 <= n &&
      sql_is_keywords(tokens[at:at + 2], ["NOT", "NULL"]) {
      not_null = Some(tokens[at:at + 2])
      at = at + 2
    } else if !refers &&
      at + 5 <= n &&
      tokens[at].is_keyword(["REFERENCES"]) &&
      tokens[at + 1].name() is Some(_) &&
      tokens[at + 2].kind is Symbol('(') &&
      tokens[at + 3].name() is Some(_) &&
      tokens[at + 4].kind is Symbol(')') {
      refers = true
      at = at + 5
    } else {
      return None
    }
  }
  guard !type_tokens.is_empty() else { return None }
  Some({ type_tokens, not_null, })
}

///|
fn refuse_sqlite_rebuild(
  tables : Array[(String, Array[String])],
) -> MigrationError {
  let reasons = tables.map(table => "'\{table.0}' (" + table.1.join("; ") + ")")
  MigrationError::DialectCapability(
    dialect=Sqlite,
    operation="rebuild-table",
    reason="SQLite has to make these tables anew for this migration, and what they have beyond the schema would not come out the same: " +
      reasons.join(", ") +
      ". Take that out before the migration, and put back afterwards what is still wanted, written for the converted columns",
  )
}

///|
/// Whether a trigger or a view that uses one of `tables` may use a converted
/// column: by its name, or without one, by `*`, by a natural join, or by an
/// insertion that does not list its columns. Names are in lower case.
fn sql_may_use_columns(
  tokens : Array[SqlToken],
  tables : Array[String],
  columns : Array[String],
) -> Bool {
  if sql_mentions(tokens, columns) {
    return true
  }
  for i, token in tokens {
    if token.is_keyword(["NATURAL"]) {
      return true
    }
    if i == 0 {
      continue
    }
    let before = tokens[i - 1]
    if token.kind is Symbol('*') &&
      (
        before.kind is (Symbol(',') | Symbol('.')) ||
        before.is_keyword(["SELECT", "DISTINCT", "ALL"])
      ) {
      return true
    }
    if before.is_keyword(["INTO"]) &&
      token.name() is Some(name) &&
      tables.contains(name) &&
      !(i + 1 < tokens.length() && tokens[i + 1].kind is Symbol('(')) {
      return true
    }
  }
  false
}

///|
/// What outside the definition of the table `live` depends on the `converted`
/// columns, whose values will be others. `managed` are the indexes the framework
/// writes; those follow the columns.
fn dependents_on_converted_columns(
  live : CatalogTable,
  catalog : DatabaseCatalog,
  converted : Array[String],
  managed : Array[String],
) -> Array[String] {
  let out : Array[String] = []
  let table = ascii_to_lower(live.name)
  let index_names = live.indexes.keys().collect()
  index_names.sort()
  for name in index_names {
    guard !managed.contains(name) && live.indexes.get(name) is Some(index) else {
      continue
    }
    let uses = match sql_tokens(index.definition.to_array()) {
      Some(tokens) =>
        match tokens.iter().find_first(t => t.kind is Symbol('(')) {
          Some(open) =>
            sql_mentions(tokens.filter(t => t.start > open.start), converted)
          None => true
        }
      None => true
    }
    if uses {
      out.push("the index '\{name}'")
    }
  }
  for name in catalog.table_names {
    guard ascii_to_lower(name) != table &&
      catalog.tables.get(name) is Some({ raw_sql: Some(sql), .. }) else {
      continue
    }
    let uses = match sql_tokens(sql.to_array()) {
      Some(tokens) =>
        if tokens.length() > 1 && tokens[1].is_keyword(["VIRTUAL"]) {
          sql_mentions(tokens, [table]) && sql_mentions(tokens, converted)
        } else {
          (0)
          .until(tokens.length())
          .any(i => {
            tokens[i].is_keyword(["REFERENCES"]) &&
            i + 2 < tokens.length() &&
            tokens[i + 1].name() == Some(table) &&
            tokens[i + 2].kind is Symbol('(') &&
            sql_mentions(
              tokens[i + 3:]
              .iter()
              .take_while(t => !(t.kind is Symbol(')')))
              .collect(),
              converted,
            )
          })
        }
      None => true
    }
    if uses {
      out.push("the table '\{name}'")
    }
  }
  // Views of views: what may give a converted column is as the table itself.
  let sources = [table]
  let found : Array[String] = []
  let mut more = true
  while more {
    more = false
    for dependent in catalog.sqlite_dependents {
      let what = "the \{dependent.kind} '\{dependent.name}'"
      guard !found.contains(what) else { continue }
      let uses = match sql_tokens(dependent.definition.to_array()) {
        Some(tokens) =>
          sql_mentions(tokens, sources) &&
          sql_may_use_columns(tokens, sources, converted)
        None => true
      }
      if uses {
        found.push(what)
        if dependent.kind == "view" {
          sources.push(ascii_to_lower(dependent.name))
          more = true
        }
      }
    }
  }
  out.append(found)
  out
}

///|
fn migration_scaling_factor(kind : ColumnEvolutionKind) -> Int64 {
  match kind {
    IntToDecimal(scale~, ..) => migration_pow10_i64(scale)
    DecimalWidening(from_scale~, to_scale~, ..) =>
      migration_pow10_i64(to_scale - from_scale)
    _ => 1L
  }
}

///|
/// How to make the table `live` anew for `ops`, with `checks` as the CHECK
/// constraints of the framework; or everything that stands in the way.
fn plan_sqlite_rebuild(
  live : CatalogTable,
  catalog : DatabaseCatalog,
  schema_plan : MigrationSchemaPlan,
  ops : Array[ColumnPromotionOp],
  checks : Array[String],
  managed_indexes : Array[String],
) -> Result[SqliteRebuildPlan, Array[String]] {
  let quote = name => @driver.Dialect::Sqlite.quote_identifier(name)
  let in_the_way : Array[String] = []
  let shadow = migration_shadow_table_prefix + live.name
  let shadow_key = ascii_to_lower(shadow)
  if catalog.table_names.iter().any(n => ascii_to_lower(n) == shadow_key) ||
    catalog.sqlite_dependents
    .iter()
    .any(d => d.kind == "view" && ascii_to_lower(d.name) == shadow_key) ||
    catalog.tables
    .values()
    .any(t => t.indexes.keys().any(n => ascii_to_lower(n) == shadow_key)) {
    in_the_way.push(
      "the old table would be '\{shadow}' meanwhile, a name something in the database has already",
    )
  }
  let converted = ops
    .filter(op => {
      op.evolution_kind is IntToFloat ||
      migration_scaling_factor(op.evolution_kind) > 1L
    })
    .map(op => ascii_to_lower(op.column_name))
  if !converted.is_empty() {
    in_the_way.append(
      dependents_on_converted_columns(live, catalog, converted, managed_indexes),
    )
  }
  let definition = match read_sqlite_table_definition(live) {
    Ok(definition) => definition
    Err(why) => {
      in_the_way.push(why)
      return Err(in_the_way)
    }
  }
  // What to put in place of which characters, in order.
  let edits : Array[(Int32, Int32, String)] = []
  let copied : Array[(String, String)] = []
  let mut last = 0
  for part in definition.parts {
    let tokens = part.tokens
    let end = tokens[tokens.length() - 1].end
    last = end
    if part.is_managed_check() && part.comma is Some(comma) {
      edits.push((comma, end, ""))
      continue
    }
    if (1)
      .until(tokens.length())
      .any(i => {
        tokens[i - 1].is_keyword(["CONSTRAINT"]) &&
        tokens[i].names_managed_check()
      }) {
      in_the_way.push(
        "a constraint has a name of the framework: \{definition.text(tokens)}",
      )
    }
    guard part.column is Some(name) else {
      if sql_mentions(tokens, converted) && !part.is_not_null_check() {
        in_the_way.push("the constraint \{definition.text(tokens)}")
      }
      continue
    }
    let op = ops
      .iter()
      .find_first(op => ascii_to_lower(op.column_name) == ascii_to_lower(name))
    guard op is Some(op) else {
      if sql_mentions(tokens[1:], converted) {
        in_the_way.push("the column '\{name}'")
      }
      if !part.is_generated_column() {
        copied.push((quote(name), quote(name)))
      }
      continue
    }
    let types = [op.old_sqlite_type, op.new_sqlite_type].map(
      canonical_sqlite_column_type,
    )
    guard part.plain_column() is Some({ type_tokens, not_null, }) &&
      canonical_sqlite_column_type(definition.text(type_tokens)) is live_type &&
      types.contains(live_type) else {
      in_the_way.push(
        "the column '\{name}' is not as the framework writes it: \{definition.text(tokens)}",
      )
      continue
    }
    let type_end = type_tokens[type_tokens.length() - 1].end
    if live_type != types[1] {
      edits.push((type_tokens[0].start, type_end, op.new_sqlite_type))
    }
    match not_null {
      Some(words) if op.new_nullable && !op.old_nullable =>
        edits.push(
          (
            tokens
            .iter()
            .filter(t => t.end <= words[0].start)
            .last()
            .map_or(words[0].start, t => t.end),
            words[1].end,
            "",
          ),
        )
      None if !op.new_nullable && op.old_nullable =>
        edits.push((type_end, type_end, " NOT NULL"))
      _ => ()
    }
    let column = quote(name)
    let factor = migration_scaling_factor(op.evolution_kind)
    copied.push(
      (
        column,
        if op.evolution_kind is IntToFloat {
          "CAST(\{column} AS REAL)"
        } else if factor > 1L {
          "\{column} * \{factor}"
        } else {
          column
        },
      ),
    )
  }
  // A row keeps the number SQLite has given it; a full-text index, for one,
  // goes by that.
  if !definition.without_rowid {
    let names = definition.parts.filter_map(p => p.column).map(ascii_to_lower)
    match
      ["rowid", "_rowid_", "oid"].iter().find_first(n => !names.contains(n)) {
      Some(rowid) => copied.push((rowid, rowid))
      None =>
        in_the_way.push(
          "its columns have all the names SQLite has for the number of a row",
        )
    }
  }
  if !in_the_way.is_empty() {
    return Err(in_the_way)
  }
  if !checks.is_empty() {
    edits.push((last, last, checks.map(check => ", " + check).join("")))
  }
  edits.sort_by_key(edit => edit.0)
  let create = StringBuilder()
  let mut at = 0
  for edit in edits {
    let (start, end, text) = edit
    create.write_string(sql_text(definition.chars[at:start]))
    create.write_string(text)
    at = end
  }
  create.write_string(sql_text(definition.chars[at:]))
  let table = quote(live.name)
  // `OR ABORT`, whatever a constraint of the table says of a conflict: no row
  // may be left out.
  let copy = "INSERT OR ABORT INTO " +
    table +
    " (" +
    copied.map(c => c.0).join(", ") +
    ") SELECT " +
    copied.map(c => c.1).join(", ") +
    " FROM " +
    quote(shadow)
  let triggers = catalog.sqlite_dependents
    .filter(d => {
      d.kind == "trigger" &&
      ascii_to_lower(d.table_name) == ascii_to_lower(live.name)
    })
    .map(d => d.definition)
  Ok({
    table: live.name,
    shadow,
    create: create.to_string(),
    copy,
    afterwards: [
      ..compile_sqlite_preserved_indexes_for_table(live, schema_plan, ops),
      ..triggers,
    ],
  })
}

///|
/// `plan_sqlite_rebuild` for the table named `table` of `catalog`.
fn plan_sqlite_rebuild_of(
  storage : @storage.ERStorage,
  previous : MigrationManifest,
  schema_plan : MigrationSchemaPlan,
  catalog : DatabaseCatalog,
  table : String,
) -> Result[SqliteRebuildPlan, Array[String]] raise MigrationError {
  guard catalog.tables.get(table) is Some(live) else {
    return Err(["it is not in the database"])
  }
  let table_map = storage.table_map(@kernel.Cap::mint())
  let checks = compile_declared_check_ddls_for_table(storage, table) catch {
    // A number SQLite does not have, which is refused where it is looked at.
    MigrationError::Storage(Unsupported(_)) => []
    err => raise err
  }
  let managed : Array[String] = []
  for constraint in previous.storage.managed_constraints {
    if constraint.table_name == table {
      managed.push(constraint.physical_name)
    }
  }
  for index in previous.storage.managed_indexes {
    if index.table_name == table {
      managed.push(index.physical_name)
    }
  }
  for constraint in table_map.managed_constraints() {
    if constraint.table_name == table {
      managed.push(constraint.physical_name)
    }
  }
  for index in table_map.managed_indexes() {
    if index.table_name == table {
      managed.push(index.physical_name)
    }
  }
  plan_sqlite_rebuild(
    live,
    catalog,
    schema_plan,
    schema_plan.column_promotions.filter(op => op.table_name == table),
    checks,
    managed,
  )
}

///|
/// Refuses, before anything is changed, the rebuilds that could not leave
/// everything outside the schema as it is, all at once. A table the schema has no
/// more is left out: it is dropped or kept, not made anew.
fn require_sqlite_rebuild_keeps_undeclared_parts(
  storage : @storage.ERStorage,
  previous : MigrationManifest,
  schema_plan : MigrationSchemaPlan,
  catalog : DatabaseCatalog,
) -> Unit raise MigrationError {
  let table_map = storage.table_map(@kernel.Cap::mint())
  let refused : Array[(String, Array[String])] = []
  for
    table in collect_evolution_tables_for_dialect(
      Sqlite,
      previous,
      schema_plan,
      catalog,
      Map([]),
    ) {
    if find_entity_mapping_by_table(table_map, table) is None &&
      find_join_relation_mapping_by_table(table_map, table) is None {
      continue
    }
    if plan_sqlite_rebuild_of(storage, previous, schema_plan, catalog, table)
      is Err(in_the_way) {
      refused.push((table, in_the_way))
    }
  }
  if !refused.is_empty() {
    raise refuse_sqlite_rebuild(refused)
  }
}

///|
/// The rows that refer to something that is not there, as SQLite reports them.
async fn sqlite_dangling_references(
  tx : &@driver.TransactionConn,
) -> Array[String] raise MigrationError {
  let rows = tx.query("PRAGMA foreign_key_check", []) catch {
    err => raise MigrationError::Driver(err)
  }
  rows.map(row => {
    [0, 1, 2, 3].map(i => @debug.to_string(row.get_at(i))).join(" ")
  })
}

///|
/// Makes `table` anew in a transaction for which foreign keys are off, from the
/// definition it has by then: the columns the migration adds are in it.
async fn rebuild_sqlite_table_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  previous : MigrationManifest,
  schema_plan : MigrationSchemaPlan,
  table : String,
) -> Unit raise MigrationError {
  let catalog = introspect_database_catalog_in_tx(tx)
  match plan_sqlite_rebuild_of(storage, previous, schema_plan, catalog, table) {
    Ok(plan) => {
      // With foreign keys off the database may have had such rows before.
      let before = sqlite_dangling_references(tx)
      plan.run_in_tx(tx)
      let added = sqlite_dangling_references(tx).filter(row => {
        !before.contains(row)
      })
      if !added.is_empty() {
        raise MigrationError::Driver(
          ForeignKeyViolation(
            message="SQLite PRAGMA foreign_key_check reported \{added.length()} new violation(s) after rebuilding table '\{table}'",
          ),
        )
      }
    }
    Err(in_the_way) => raise refuse_sqlite_rebuild([(table, in_the_way)])
  }
}

///|
/// The statements that make a table anew.
priv struct SqliteRebuildPlan {
  table : String
  /// The name of the old table meanwhile.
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
  // The old table gives up its name first, so that the new one has the
  // definition under the name it speaks of. The setting keeps SQLite from changing the name
  // also in the views, triggers and foreign keys that mean the table. The
  // connection is the application's too, so it is put back.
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
    run("ALTER TABLE " + table + " RENAME TO " + shadow)
  }
  if put_back {
    run("PRAGMA legacy_alter_table = OFF")
  }
  run(self.create)
  run(self.copy)
  run("DROP TABLE " + shadow)
  for sql in self.afterwards {
    run(sql)
  }
}
