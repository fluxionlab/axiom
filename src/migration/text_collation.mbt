///|
/// The columns of a table that a migration gives the collation of text,
/// `@storage.text_collation`: a version that did not ask for it has made them.
#derive(Eq, Debug)
pub(all) struct TextCollationOp {
  table_name : String
  columns : Array[String]
  description : String
}

///|
/// The columns for text of `catalog` that have another collation than text has,
/// of the schema of `storage` and of the framework.
fn text_columns_to_collate(
  storage : @storage.ERStorage,
  catalog : DatabaseCatalog,
) -> Array[@storage.LiveTextColumn] {
  guard storage.dialect is Postgres else { return [] }
  let live : Array[@storage.LiveTextColumn] = []
  for table_name, table in catalog.tables {
    for column_name, column in table.columns {
      if column.normalized_type == "text" {
        live.push({ table_name, column_name, collation: column.collation, })
      }
    }
  }
  storage.text_columns_of_other_collation(live)
}

///|
/// One operation for each table of `text_columns_to_collate`. It is taken from
/// the database and not from the manifests: the statements can have been run by
/// hand, and a run that goes on has done some of it.
fn plan_text_collations(
  storage : @storage.ERStorage,
  catalog : DatabaseCatalog,
) -> Array[TextCollationOp] {
  let ops : Array[TextCollationOp] = []
  for column in text_columns_to_collate(storage, catalog) {
    if ops.last() is Some(op) && op.table_name == column.table_name {
      op.columns.push(column.column_name)
    } else {
      ops.push({
        table_name: column.table_name,
        columns: [column.column_name],
        description: "",
      })
    }
  }
  ops.map(op => {
    ..op,
    description: "give the text columns \{op.columns.join(", ")} of '\{op.table_name}' the collation \"\{@storage.text_collation}\"; the table is locked while its indexes are made anew",
  })
}

///|
fn text_collation_op_key(op : TextCollationOp) -> String {
  "pre-ddl:text-collation:\{op.table_name}:\{op.columns.join(",")}"
}

///|
fn text_collation_violations(
  storage : @storage.ERStorage,
  catalog : DatabaseCatalog,
) -> Array[SchemaSupersetViolation] {
  text_columns_to_collate(storage, catalog).map(column => {
    SchemaSupersetViolation::incompatible_column_type(
      column.table_name,
      column.column_name,
      @storage.text_column_type(Postgres),
      collated_text,
      match column.collation {
        Some(other) => "text COLLATE \"\{other}\""
        None => "text"
      },
    )
  })
}

///|
/// The type of a column for text as a violation names it.
let collated_text : String = "text COLLATE \"\{@storage.text_collation}\""

///|
/// The end of the message on `violations`: the statements for those that
/// `text_collation_violations` has found.
fn text_collation_remedy(violations : Array[SchemaSupersetViolation]) -> String {
  let columns : Array[@storage.LiveTextColumn] = []
  for violation in violations {
    if violation
      is {
        expected_type: Some(expected),
        table_name: Some(table_name),
        column_name: Some(column_name),
        ..
      } &&
      expected == collated_text {
      columns.push({ table_name, column_name, collation: None, })
    }
  }
  if columns.is_empty() {
    ""
  } else {
    ". " +
    @storage.text_collation_advice(@storage.text_collation_statements(columns))
  }
}

///|
/// Refuses to attach to a database of the declared model whose text has another
/// collation, or that has not the tables of the framework, as an earlier version
/// has made it; that it is of the model says nothing of either.
async fn require_what_is_not_in_the_manifest(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
  model_hash : String,
) -> Unit raise MigrationError {
  let violations = framework_table_violations(
    storage,
    columns_found_by_name(driver),
  )
  if driver.dialect() is Postgres {
    violations.append(
      text_collation_violations(storage, introspect_database_catalog(driver)),
    )
  }
  guard !violations.is_empty() else { return }
  raise SchemaSuperset(
    declared_model_hash=model_hash,
    accepted_model_hash=model_hash,
    manifest_mode=Exact,
    violations~,
    message=format_superset_error_message(
      violations,
      model_hash,
      model_hash,
      Exact,
    ),
  )
}
