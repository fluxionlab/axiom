///|
/// What is noted of `err` with the run that failed by it: which error it was, and its code where the
/// framework, the database or `schema` has set that. The text goes to who runs the migration.
fn stored_migration_failure(
  schema : @core.Schema,
  err : MigrationError,
) -> @async_computations.StoredFailure {
  let named = @async_computations.StoredFailure::named
  match err {
    Runtime(err) => @async_computations.StoredFailure::of(schema, err)
    Storage(err) => @async_computations.StoredFailure::of(schema, err)
    Driver(err) => @async_computations.StoredFailure::of(schema, err)
    MigrationBaseline(..) => named("MigrationBaseline")
    InstallFailed(..) => named("InstallFailed")
    ManifestMismatch(..) => named("ManifestMismatch")
    UnsupportedGeneratorVersion(..) => named("UnsupportedGeneratorVersion")
    InvalidSetupOptions(..) => named("InvalidSetupOptions")
    SchemaSuperset(..) => named("SchemaSuperset")
    InvalidApprovedDiff(..) => named("InvalidApprovedDiff")
    PhysicalLayoutChange(..) => named("PhysicalLayoutChange")
    UnrebuildableComputation(..) => named("UnrebuildableComputation")
    AsyncMigrationComputation(..) => named("AsyncMigrationComputation")
    DestructiveComputedOutput(..) => named("DestructiveComputedOutput")
    DialectCapability(..) => named("DialectCapability")
    InvalidPersistedState(..) => named("InvalidPersistedState")
    FaultInjected(..) => named("FaultInjected")
    MigrationRunConflict(..) => named("MigrationRunConflict")
    UnfinishedMigration(..) => named("UnfinishedMigration")
    DuplicateRelationLinks(..) => named("DuplicateRelationLinks")
    RowsAgainstSchema(..) => named("RowsAgainstSchema")
    UnfinishedWork(..) => named("UnfinishedWork")
    UnclaimedLinks(..) => named("UnclaimedLinks")
    MigrationLockBusy(..) => named("MigrationLockBusy")
    ManifestCorrupted(..) => named("ManifestCorrupted")
  }
}

///|
/// Refuses a value from the application for column `property` of `record` that is not one of the
/// column. SQLite would keep it as it is; PostgreSQL would refuse it, and repeat it in the error.
fn refuse_value_of_other_kind(
  table_map : @storage.EntityToTableMap,
  record : String,
  property : String,
  value : @driver.SqlValue,
) -> Unit raise MigrationError {
  let reads = (read : () -> Unit raise) => {
    try {
      read()
      true
    } catch {
      _ => false
    }
  }
  let is_integer = (text : String) => {
    try @string.parse_int64(text).to_string() == text catch {
      _ => false
    }
  }
  let (holds, fits) = match
    find_column_logical_kind(table_map, record, property) {
    Int =>
      (
        "integers",
        match value {
          Null | Int(_) => true
          Text(text) => is_integer(text)
          Decimal(number) => is_integer(number.to_string())
          Float(number) => is_integer(number.to_string())
          Bool(_) | Bytes(_) => false
        },
      )
    Float =>
      (
        "numbers",
        match value {
          Null | Int(_) | Float(_) | Decimal(_) => true
          Text(text) =>
            reads(() => ignore(@core.DecimalValue::from_string(text)))
          Bool(_) | Bytes(_) => false
        },
      )
    Decimal(..) =>
      (
        "decimal numbers",
        match value {
          Null | Int(_) | Float(_) | Decimal(_) => true
          Text(text) =>
            reads(() => ignore(@core.DecimalValue::from_string(text)))
          Bool(_) | Bytes(_) => false
        },
      )
    Bool => ("truth values", value is (Null | Bool(_) | Int(_)))
    Bytes => ("bytes", value is (Null | Bytes(_)))
    Json =>
      (
        "JSON",
        match value {
          Text(text) => reads(() => ignore(@text.parse_json(text)))
          Bytes(_) => false
          _ => true
        },
      )
    Text => ("text", !(value is Bytes(_)))
    Custom(_) => ("", true)
  }
  if !fits {
    raise MigrationError::Storage(
      InvalidRecord(
        "column '\{record}.\{property}' holds \{holds}, and the value it was given is not of that kind",
      ),
    )
  }
}
