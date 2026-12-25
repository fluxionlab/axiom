// The statements of the framework name a table and not its schema, and PostgreSQL looks for it along
// the `search_path`. As long as the own schema has the table, that is the one. Where it has not, and a
// schema further on has one of that name, it would be another application's that is read and written.

///|
/// The tables that an application with the model of `storage` works on, or may: those of the framework,
/// the queues included that the model declares nothing for, as a worker looks into them all the same;
/// and those of the model, which no statement is given for.
fn tables_by_name(
  storage : @storage.ERStorage,
) -> Array[@storage.FrameworkTable] {
  let tables = @storage.framework_tables(storage.dialect)
  tables.append(queues(storage.schema_dialect))
  let map = storage.table_map(@kernel.Cap::mint())
  for _, entity in map.entities {
    tables.push(@storage.FrameworkTable::new(entity.table_name, []))
  }
  for _, relation in map.relations {
    if relation.layout is JoinTable(table_name~, ..) {
      tables.push(@storage.FrameworkTable::new(table_name, []))
    }
  }
  tables
}

///|
/// Why an application with the model of `storage` cannot work in the sessions that `query` asks, if one
/// of its tables would be found in a schema that is not its own: which they are, and what makes them.
/// `tasks` are those of its asynchronous computations.
pub async fn refused_for_tables_elsewhere(
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  storage : @storage.ERStorage,
  tasks~ : Array[@storage.FrameworkTable],
) -> String? raise @driver.DriverError {
  guard storage.dialect is Postgres else { return None }
  let tables : Map[String, @storage.FrameworkTable] = Map([])
  for table in tables_by_name(storage)..append(tasks) {
    tables[table.name] = table
  }
  let found = @own_schema.found_elsewhere(query, tables.keys().collect())
  if found.is_empty() {
    return None
  }
  let own = @own_schema.own_schema(query)
  let of_model = []
  let of_framework = []
  let statements = []
  for table in found {
    let (name, schema) = table
    let told = "'\{name}' (in '\{schema}')"
    match tables.get(name) {
      Some(table) if !table.statements.is_empty() => {
        of_framework.push(told)
        statements.append([..table.statements])
      }
      _ => of_model.push(told)
    }
  }
  let parts = [
    "The schema '\{own}' of this application has not all the tables that it works on, and a schema further on in the search_path has some of that name. They are another application's, and would be read and written. Let the search_path of all connections name '\{own}' alone, besides schemas without an application, or see to the tables.",
  ]
  if !of_model.is_empty() {
    parts.push(
      "Of the model: \{of_model.join(", ")}. One that was there is to be restored; one that the model has anew is made by a setup that does not only attach, or by a migration.",
    )
  }
  if !of_framework.is_empty() {
    parts.push(
      "Of the framework: \{of_framework.join(", ")}. To make them: \{statements.join("; ")}",
    )
  }
  Some(parts.join(" "))
}
