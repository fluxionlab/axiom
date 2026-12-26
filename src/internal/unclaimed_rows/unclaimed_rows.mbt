// Rows and links that are in the database under a name the schema does not have. They
// are not read any more, and nothing says so: a relation or an input of a merged one was
// given another name. The runtime asks here as well as the package migration, as a
// controller can be set up without that package.

///|
/// Where rows are that nothing of the schema claims.
#derive(Eq, Debug)
pub(all) enum Place {
  /// The table of a relation.
  Table(String)
  /// The column of a table that says which row each of its rows is linked to.
  Column(table~ : String, column~ : String)
  /// In the table of a merged entity or relation, under the name of the input they are of.
  Input(table~ : String, input~ : String, links~ : Bool)
  /// In a column for links that the schema has for the rows of another table than `of`.
  Elsewhere(table~ : String, column~ : String, of~ : String)
}

///|
#derive(Eq, Debug)
pub(all) struct Rows {
  place : Place
  entries : Int64
}

///|
pub fn Rows::text(self : Rows) -> String {
  let some = (one, many) => {
    "\{self.entries} \{if self.entries == 1L { one } else { many }}"
  }
  match self.place {
    Table(table) => "\{some("link", "links")} in the table '\{table}'"
    Column(table~, column~) =>
      "\{some("link", "links")} in the column '\{table}.\{column}'"
    Elsewhere(table~, column~, of~) =>
      "\{some("link", "links")} in the column '\{table}.\{column}' to rows of the table '\{of}'"
    Input(table~, input~, links=true) =>
      "\{some("link", "links")} of '\{input}' in the table '\{table}'"
    Input(table~, input~, links=false) =>
      "\{some("row", "rows")} of '\{input}' in the table '\{table}'"
  }
}

///|
/// What is refused, and the ways that are open.
pub fn message(refused : String, model : String, found : Array[Rows]) -> String {
  "\{refused}: the database has rows that nothing of \{model} claims, and that would not be read any more: \{found.map(Rows::text).join("; ")}. Nothing was changed. If a relation, an end of one or an input was given another name, or an end is another record now, declare it as it was, or migrate: record the model the database had with `create_migration_baseline`, and then `generate_migration_diff` lists them. If they are not wanted, delete them with the version that has them"
}

///|
type Query = async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError

///|
async fn names(
  query : Query,
  sql : String,
) -> Array[String] raise @driver.DriverError {
  query(sql, []).filter_map(row => row.get_at(0).bind(@driver.SqlValue::as_text))
}

///|
fn literal(name : String) -> String {
  "'\{name.replace_all(old="'", new="''")}'"
}

///|
/// The tables that have a column of this name.
async fn tables_with(
  dialect : @driver.Dialect,
  query : Query,
  column : String,
) -> Array[String] raise @driver.DriverError {
  names(
    query,
    match dialect {
      Sqlite =>
        "SELECT m.name FROM sqlite_master m JOIN pragma_table_info(m.name) c WHERE m.type = 'table' AND c.name = \{literal(column)} ORDER BY m.name"
      Postgres =>
        "SELECT CAST(c.table_name AS TEXT) FROM information_schema.columns c JOIN information_schema.tables t ON t.table_schema = c.table_schema AND t.table_name = c.table_name WHERE c.table_schema = current_schema() AND t.table_type = 'BASE TABLE' AND c.column_name = \{literal(column)} ORDER BY 1"
    },
  )
}

///|
async fn columns_of(
  dialect : @driver.Dialect,
  query : Query,
  table : String,
) -> Array[String] raise @driver.DriverError {
  names(
    query,
    match dialect {
      Sqlite =>
        "SELECT name FROM pragma_table_info(\{literal(table)}) ORDER BY cid"
      Postgres =>
        "SELECT CAST(column_name AS TEXT) FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = \{literal(table)} ORDER BY ordinal_position"
    },
  )
}

///|
/// What the columns of all tables refer to: the table, its column, and the table with the rows.
async fn references(
  dialect : @driver.Dialect,
  query : Query,
) -> Array[(String, String, String)] raise @driver.DriverError {
  query(
    match dialect {
      Sqlite =>
        "SELECT m.name, f.\"from\", f.\"table\" FROM sqlite_master m JOIN pragma_foreign_key_list(m.name) f WHERE m.type = 'table' ORDER BY m.name, f.\"from\""
      Postgres =>
        "SELECT CAST(t.relname AS TEXT), CAST(a.attname AS TEXT), CAST(o.relname AS TEXT) FROM pg_catalog.pg_constraint c JOIN pg_catalog.pg_class t ON t.oid = c.conrelid JOIN pg_catalog.pg_namespace n ON n.oid = t.relnamespace JOIN pg_catalog.pg_class o ON o.oid = c.confrelid JOIN pg_catalog.pg_attribute a ON a.attrelid = t.oid AND a.attnum = c.conkey[1] WHERE c.contype = 'f' AND n.nspname = current_schema() ORDER BY t.relname, a.attname"
    },
    [],
  ).filter_map(row => {
    match (row.get_at(0), row.get_at(1), row.get_at(2)) {
      (Some(Text(table)), Some(Text(column)), Some(Text(other))) =>
        Some((table, column, other))
      _ => None
    }
  })
}

///|
async fn count(query : Query, sql : String) -> Int64 raise @driver.DriverError {
  match query(sql, []) {
    [row, ..] if row.get("n") is Some(Int(n)) => n
    _ => 0L
  }
}

///|
/// Rows in the table of a merged entity or relation under a name that is no input of it.
/// Reads each of these tables once.
pub async fn of_no_input(
  dialect : @driver.Dialect,
  query : Query,
  schema : @storage.EntityToTableMap,
) -> Array[Rows] raise @driver.DriverError {
  let claimed : Map[String, (Bool, Array[String])] = Map([])
  let claim = (table, links, input : @storage.MergedInputMapping) => {
    claimed.get_or_init(table, () => (links, [])).1.push(
      input.discriminator_value,
    )
  }
  for _, input in schema.merged_entity_inputs {
    if schema.get_entity(input.physical_base_name) is Some(base) {
      claim(base.table_name, false, input)
    }
  }
  for _, input in schema.merged_relation_inputs {
    if schema.get_relation(input.physical_base_name)
      is Some({ layout: JoinTable(table_name~, ..), .. }) {
      claim(table_name, true, input)
    }
  }
  let out : Array[Rows] = []
  if claimed.is_empty() {
    return out
  }
  let kind = dialect.quote_identifier(@storage.merged_type_column_name)
  for table in tables_with(dialect, query, @storage.merged_type_column_name) {
    guard claimed.get(table) is Some((links, inputs)) else { continue }
    let known = inputs.map(literal).join(", ")
    for
      row in query(
        "SELECT \{kind} AS \"input\", COUNT(*) AS \"n\" FROM \{dialect.quote_identifier(table)} WHERE \{kind} NOT IN (\{known}) GROUP BY \{kind} ORDER BY \{kind}",
        [],
      ) {
      if row.get("input") is Some(Text(input)) && row.get("n") is Some(Int(n)) {
        out.push({ place: Input(table~, input~, links~), entries: n, })
      }
    }
  }
  out
}

///|
/// All that nothing of the schema claims, as far as the database shows whose it is: a
/// table made for links, by its name and columns, and a column for links in a table of the
/// schema, or one that refers to other rows than the schema's. Links between tables that are
/// both not of the schema are those of another model that is kept beside it. A property or an entity that is gone leaves nothing that would tell it from
/// what others keep there.
pub async fn left_behind(
  dialect : @driver.Dialect,
  query : Query,
  schema : @storage.EntityToTableMap,
) -> Array[Rows] raise @driver.DriverError {
  let out = of_no_input(dialect, query, schema)
  let tables : Map[String, Array[String]] = Map([])
  let of_entities : Map[String, Bool] = Map([])
  // The tables a column of links may refer to: inputs of one are in one table.
  let refers : Map[(String, String), Array[String]] = Map([])
  let claim = (table, columns : Array[@storage.ColumnMapping]) => {
    for column in columns {
      if column.references_table is Some(other) {
        refers
        .get_or_init((@core.table_name_key(table), column.column_name), () => [])
        .push(@core.table_name_key(other))
      }
    }
  }
  for _, entity in schema.entities {
    claim(entity.table_name, entity.columns)
    tables[@core.table_name_key(entity.table_name)] = entity.columns.map(c => {
      c.column_name
    })
    of_entities[entity.table_name] = true
  }
  for _, relation in schema.relations {
    if relation.layout is JoinTable(table_name~, ..) {
      claim(table_name, relation.columns)
      tables[@core.table_name_key(table_name)] = []
    }
  }
  let there = tables_with(dialect, query, "id")
  let referring = references(dialect, query)
  for table in tables_with(dialect, query, "source_id") {
    if table.has_prefix("rel_") &&
      there.contains(table) &&
      !tables.contains(@core.table_name_key(table)) &&
      columns_of(dialect, query, table).contains("target_id") {
      let ends = referring.filter(r => r.0 == table).map(r => r.2)
      if !ends.is_empty() &&
        !ends.iter().any(end => tables.contains(@core.table_name_key(end))) {
        continue
      }
      let entries = count(
        query,
        "SELECT COUNT(*) AS \"n\" FROM \{dialect.quote_identifier(table)}",
      )
      if entries > 0L {
        out.push({ place: Table(table), entries, })
      }
    }
  }
  let seen : Map[String, Bool] = Map([])
  for reference in referring {
    let (table, column, of) = reference
    guard refers.get((@core.table_name_key(table), column)) is Some(declared) &&
      !declared.contains(@core.table_name_key(of)) &&
      !seen.contains(table) else {
      continue
    }
    let entries = count(
      query,
      "SELECT COUNT(\{dialect.quote_identifier(column)}) AS \"n\" FROM \{dialect.quote_identifier(table)}",
    )
    if entries > 0L {
      // Both ends of a link can be of others, and it is one link.
      if schema.relations
        .iter()
        .any(r => {
          r.1.layout is JoinTable(table_name~, ..) && table_name == table
        }) {
        seen[table] = true
      }
      out.push({ place: Elsewhere(table~, column~, of~), entries, })
    }
  }
  for table in there {
    guard of_entities.contains(table) &&
      tables.get(@core.table_name_key(table)) is Some(declared) else {
      continue
    }
    for column in columns_of(dialect, query, table) {
      if column.has_prefix("fk_") && !declared.contains(column) {
        let entries = count(
          query,
          "SELECT COUNT(\{dialect.quote_identifier(column)}) AS \"n\" FROM \{dialect.quote_identifier(table)}",
        )
        if entries > 0L {
          out.push({ place: Column(table~, column~), entries, })
        }
      }
    }
  }
  out
}
