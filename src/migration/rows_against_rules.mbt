// Rows that a rule of the new schema does not allow. What can be known from the
// rows as they are is asked before a migration changes anything, with the values
// as it will convert them; what computations decide, before its transaction ends.

///|
/// A rule of the schema that rows in the database break.
#derive(Eq, Debug)
pub(all) struct RowsAgainstRule {
  table_name : String
  /// The name of the constraint or the index; of a conversion, the column.
  rule : String
  columns : Array[String]
  row_count : Int64
  /// The first of the ids.
  ids : Array[String]
  /// Finds the rows, before the migration.
  statement : String?
}

///|
/// How many ids an error names.
let named_rows : Int32 = 20

///|
/// A question to the rows of a table.
priv struct RowQuestion {
  table_name : String
  rule : String
  columns : Array[String]
  statement : String
}

///|
/// The rows of a table as the migration will have converted them.
fn converted_rows(
  dialect : @driver.Dialect,
  live : CatalogTable,
  promotions : Array[ColumnPromotionOp],
  columns : Array[@storage.ColumnMapping],
) -> String {
  let table = dialect.quote_identifier(live.name)
  let mut as_they_are = true
  let selected = columns.map(column => {
    let name = dialect.quote_identifier(column.column_name)
    if !live.columns.contains(column.column_name) {
      as_they_are = false
      return match dialect {
        Postgres => "CAST(NULL AS \{column.postgres_type}) AS \{name}"
        Sqlite => "NULL AS \{name}"
      }
    }
    let kind = promotions
      .iter()
      .find_first(op => {
        op.table_name == live.name && op.column_name == column.column_name
      })
      .map(op => op.evolution_kind)
    let value = match dialect {
      Sqlite => kind.map_or(name, k => sqlite_converted_value(k, name))
      Postgres =>
        match kind {
          Some(kind) if kind.changes_type() =>
            "CAST(\{name} AS \{column.postgres_type})"
          _ => name
        }
    }
    if value == name {
      name
    } else {
      as_they_are = false
      "\{value} AS \{name}"
    }
  })
  if as_they_are {
    return table
  }
  if !columns.iter().any(c => c.column_name == "id") {
    selected.insert(0, "\"id\"")
  }
  "(SELECT \{selected.join(", ")} FROM \{table}) AS \"rows\""
}

///|
fn quoted_columns(dialect : @driver.Dialect, columns : Array[String]) -> String {
  columns.map(c => dialect.quote_identifier(c)).join(", ")
}

///|
/// The statement that finds rows alike in `columns`, of which a unique index over
/// those with `condition` allows one.
fn alike_rows_statement(
  dialect : @driver.Dialect,
  rows : String,
  columns : Array[String],
  condition : String?,
) -> String {
  let by = quoted_columns(dialect, columns)
  let given = columns.map(c => "\{dialect.quote_identifier(c)} IS NOT NULL")
  if condition is Some(condition) {
    given.push("(\{condition})")
  }
  let given = given.join(" AND ")
  "SELECT \"id\", \{by} FROM \{rows} WHERE \{given} AND (\{by}) IN (SELECT \{by} FROM \{rows} WHERE \{given} GROUP BY \{by} HAVING COUNT(*) > 1) ORDER BY \{by}, \"id\""
}

///|
/// The condition of a partial index, as its statement has it.
fn index_condition(ddl : String) -> String? {
  let chars = ddl.to_array()
  guard sql_tokens(chars) is Some(tokens) &&
    sql_find_keyword(tokens, ["WHERE"]) is Some(at) &&
    at + 1 < tokens.length() else {
    return None
  }
  Some(sql_text(chars[tokens[at + 1].start:]))
}

///|
/// Above it a floating-point number does not have every integer.
let greatest_exact_float : Int64 = 9007199254740992L

///|
/// What to ask of the rows for the columns that are converted, or are no longer
/// to be null. That is done before anything is computed or deleted, so no row is
/// left out, but for a number that is only not kept exactly: a computed one is
/// computed anew.
fn conversion_questions(
  dialect : @driver.Dialect,
  catalog : DatabaseCatalog,
  promotions : Array[ColumnPromotionOp],
  written : (String, String) -> Bool,
) -> Array[RowQuestion] {
  let out : Array[RowQuestion] = []
  for op in promotions {
    if !catalog.tables.contains(op.table_name) {
      continue
    }
    let table = dialect.quote_identifier(op.table_name)
    let column = dialect.quote_identifier(op.column_name)
    let ask = (rule : String, condition : String) => {
      out.push({
        table_name: op.table_name,
        rule,
        columns: [op.column_name],
        statement: "SELECT \"id\", \{column} FROM \{table} WHERE \{condition} ORDER BY \"id\"",
      })
    }
    if op.old_nullable && !op.new_nullable {
      ask("'\{op.column_name}' is not null", "\{column} IS NULL")
    }
    let limit : Int64? = match (op.evolution_kind, dialect) {
      (IntToFloat, _) if !written(op.table_name, op.column_name) =>
        Some(greatest_exact_float)
      (kind, Sqlite) => sqlite_decimal_overflow_bounds(kind).map(b => b.1)
      (IntToDecimal(precision~, scale~), Postgres) if precision - scale < 19 =>
        Some(migration_pow10_i64(precision - scale) - 1L)
      _ => None
    }
    if limit is Some(limit) {
      ask(
        "'\{op.column_name}' as \{op.new_logical_kind}",
        "\{column} > \{limit} OR \{column} < -\{limit}",
      )
    }
  }
  out
}

///|
/// What to ask of the rows for the constraints and the unique indexes that the
/// database has not, or whose columns are converted. A rule over what computations
/// or a backfill will write, by `written`, is not asked for.
fn rule_questions(
  storage : @storage.ERStorage,
  catalog : DatabaseCatalog,
  promotions : Array[ColumnPromotionOp],
  written : (String, String) -> Bool,
) -> Array[RowQuestion] raise MigrationError {
  let dialect = storage.dialect
  let table_map = storage.table_map(@kernel.Cap::mint())
  let out : Array[RowQuestion] = []
  let ask = (
    table_name : String,
    rule : String,
    keys : Array[String],
    condition : String?,
    unique : Bool,
    columns : Map[String, @storage.ColumnMapping],
    there : (CatalogTable) -> Bool raise MigrationError,
  ) => {
    guard catalog.tables.get(table_name) is Some(live) else { return }
    let in_condition = condition
      .bind(text => sql_tokens(text.to_array()))
      .unwrap_or([])
      .filter_map(token => token.name())
    let mentioned = columns
      .values()
      .collect()
      .filter(c => {
        keys.contains(c.column_name) ||
        in_condition.contains(ascii_to_lower(c.column_name))
      })
    let converted = promotions
      .iter()
      .any(op => {
        op.table_name == table_name &&
        op.evolution_kind.changes_type() &&
        mentioned.iter().any(c => c.column_name == op.column_name)
      })
    if mentioned.iter().any(c => written(table_name, c.column_name)) ||
      (!converted && there(live)) {
      return
    }
    let rows = converted_rows(dialect, live, promotions, mentioned)
    let statement = if unique {
      alike_rows_statement(dialect, rows, keys, condition)
    } else {
      let shown = if mentioned.is_empty() {
        ""
      } else {
        ", " + quoted_columns(dialect, mentioned.map(c => c.column_name))
      }
      "SELECT \"id\"\{shown} FROM \{rows} WHERE NOT (\{condition.unwrap_or("TRUE")}) ORDER BY \"id\""
    }
    out.push({
      table_name,
      rule,
      columns: mentioned.map(c => c.column_name),
      statement,
    })
  }
  for spec in table_map.managed_constraints() {
    // SQLite cannot add this one to a table that is there, whatever its rows are.
    if spec.kind is NonNull && dialect is Sqlite {
      continue
    }
    let columns = resolve_column_map_for_constraint(table_map, spec)
    let ddl = @storage.compile_managed_constraint_ddl(
      storage.schema_dialect,
      spec,
      columns,
    ) catch {
      // The plan says what the database cannot do.
      Unsupported(_) => continue
      err => raise MigrationError::Storage(err)
    }
    let is_index = spec.object_type is Index
    ask(
      spec.table_name,
      "'\{spec.constraint_name}' of '\{spec.record_name}'",
      spec.columns,
      if is_index {
        index_condition(ddl)
      } else {
        check_condition(ddl, dialect)
      },
      is_index,
      columns,
      live => {
        if is_index {
          match live.indexes.get(spec.physical_name) {
            Some(index) =>
              catalog_index_matches_spec(
                storage.schema_dialect,
                spec,
                columns,
                index,
              )
            None => false
          }
        } else {
          match live.checks.get(spec.physical_name) {
            Some(check) =>
              catalog_check_matches_spec(
                storage.schema_dialect,
                spec,
                columns,
                check,
              )
            None => false
          }
        }
      },
    )
  }
  for spec in table_map.managed_indexes() {
    if !spec.unique {
      continue
    }
    let columns = resolve_column_map_for_managed_index(table_map, spec)
    let ddl = compile_migration_managed_index_ddl(
      storage.schema_dialect,
      spec,
      columns,
    )
    ask(
      spec.table_name,
      "'\{spec.index_name}' of '\{spec.record_name}'",
      spec.columns,
      index_condition(ddl),
      true,
      columns,
      live => {
        match live.indexes.get(spec.physical_name) {
          Some(index) =>
            catalog_secondary_index_matches_spec(
              storage.schema_dialect,
              spec,
              columns,
              index,
            )
          None => false
        }
      },
    )
  }
  out
}

///|
/// What a CHECK holds rows to, as its statement has it.
fn check_condition(ddl : String, dialect : @driver.Dialect) -> String? {
  let body = extract_check_clause_body(ddl, dialect).trim()
  body
  .strip_prefix("CHECK")
  .map(rest => rest.trim_end(chars=" ;").trim().to_owned())
}

///|
/// Whether a column is one that computations or a backfill give values. Every
/// column is, of a table in which computations make or take away rows; with
/// `cascades` also of the tables of what relies on those.
fn columns_written_by(
  storage : @storage.ERStorage,
  computations : Array[ComputationManifest],
  backfills : Array[FactPropertyBackfillPlan],
  cascades~ : Bool,
) -> (String, String) -> Bool {
  let rows = written_by_rows_of(
    storage,
    computations.filter(c => c.writes_whole_rows()),
    cascades~,
  )
  let columns = rows.link_columns.copy()
  for backfill in backfills {
    columns.push((backfill.table_name, backfill.column_name))
  }
  for computation in computations {
    guard resolve_host_table_and_columns(storage, computation.target_record)
      is Some((table, by_property)) else {
      continue
    }
    let properties = computation.target_properties.copy()
    if computation.target_property is Some(property) {
      properties.push(property)
    }
    for property in properties {
      if by_property.get(property) is Some(column) {
        columns.push((table, column.column_name))
      }
    }
  }
  (table, column) => {
    rows.tables.contains(table) || columns.contains((table, column))
  }
}

///|
/// `columns_written_by` for what `plan` computes anew.
fn columns_written_by_plan(
  storage : @storage.ERStorage,
  next : MigrationManifest,
  plan : Array[ComputationRebuildItem],
  backfills : Array[FactPropertyBackfillPlan],
) -> (String, String) -> Bool {
  columns_written_by(
    storage,
    next.computations.filter(c => {
      plan
      .iter()
      .any(item => {
        item.computation_id == c.id &&
        (item.rebuild_output || item.rebuild_state)
      })
    }),
    backfills,
    // Whether any row goes is known from the trial.
    cascades=false,
  )
}

///|
/// Refuses a migration whose rows cannot be converted, before it has changed
/// anything, and gives the rows that break a rule as they are. One with a rule over
/// what the migration writes is not among them.
async fn rows_there_against_rules(
  driver : &@driver.DatabaseDriver,
  storage : @storage.ERStorage,
  catalog : DatabaseCatalog,
  schema_plan : MigrationSchemaPlan,
  dropped_tables : Map[String, Bool],
  written : (String, String) -> Bool,
) -> Array[RowsAgainstRule] raise MigrationError {
  let query = async fn(
    sql : String,
  ) -> Array[@driver.SqlRow] raise MigrationError {
    driver.query(sql, []) catch {
      err => raise MigrationError::Driver(err)
    }
  }
  // A value that cannot be converted cannot be compared as converted either.
  let unconvertible = find_rows_against(
    conversion_questions(
      storage.dialect,
      catalog,
      schema_plan.column_promotions.filter(op => {
        !dropped_tables.contains(op.table_name)
      }),
      written,
    ),
    query,
  )
  if !unconvertible.is_empty() {
    raise rows_against_schema(unconvertible, computed=false)
  }
  find_rows_against(
    rule_questions(storage, catalog, schema_plan.column_promotions, (
      table,
      column,
    ) => dropped_tables.contains(table) || written(table, column)),
    query,
  )
}

///|
async fn find_rows_against(
  questions : Array[RowQuestion],
  query : async (String) -> Array[@driver.SqlRow] raise MigrationError,
) -> Array[RowsAgainstRule] raise MigrationError {
  let found : Array[RowsAgainstRule] = []
  for question in questions {
    let rows = query("\{question.statement} LIMIT \{named_rows}")
    if rows.is_empty() {
      continue
    }
    let row_count = if rows.length() < named_rows {
      rows.length().to_int64()
    } else {
      match query("SELECT COUNT(*) FROM (\{question.statement}) AS \"found\"") {
        [row, ..] => row.get_at(0).map_or(0L, sql_value_to_int64)
        [] => 0L
      }
    }
    found.push({
      table_name: question.table_name,
      rule: question.rule,
      columns: question.columns,
      row_count,
      ids: rows.map(row => {
        row.get_at(0).bind(@driver.SqlValue::as_text).unwrap_or("")
      }),
      statement: Some(question.statement),
    })
  }
  found
}

///|
/// `computed`: the rows are as the migration would leave them, and are not in the
/// database for a statement to find.
fn rows_against_schema(
  found : Array[RowsAgainstRule],
  computed~ : Bool,
) -> MigrationError {
  let found = if computed {
    found.map(rule => { ..rule, statement: None, })
  } else {
    found
  }
  let texts = found.map(rule => {
    let more = if rule.row_count > rule.ids.length().to_int64() {
      ", ..."
    } else {
      ""
    }
    let found_by = rule.statement.map_or("", s => ". They are found by: \{s}")
    "\{rule.rule} (table '\{rule.table_name}'), broken by \{rule.row_count} row(s): \{rule.ids.join(", ")}\{more}\{found_by}"
  })
  let what = if computed {
    "with the values that the migration computes, rows would break rules of the schema"
  } else {
    "the database has rows that the schema does not allow"
  }
  let then = if computed {
    "Correct what the values are computed from, with the version of the application that is running, or the computation or the rule, and migrate then"
  } else {
    "Correct them, with the version of the application that is running, and migrate then"
  }
  RowsAgainstSchema(
    found~,
    message="\{what}: \{texts.join("; ")}. Nothing of them has been changed, and the version that is running goes on. \{then}",
  )
}
