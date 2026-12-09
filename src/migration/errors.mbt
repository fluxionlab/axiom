///|
/// How `setup` admitted a stored `_MigrationManifest_` during attach:
/// - `Exact`: stored `model_hash == declared.model_hash`
/// - `DeclaredCompatible`: stored `compatible_from` includes `declared.model_hash` (single-hop)
/// - `Accepted`: `accept_model_hashes` explicitly includes stored `model_hash`
#derive(Eq, Debug)
pub(all) enum SetupManifestMode {
  Exact
  DeclaredCompatible
  Accepted
}

///|
pub fn SetupManifestMode::as_str(self : SetupManifestMode) -> String {
  match self {
    SetupManifestMode::Exact => "exact"
    SetupManifestMode::DeclaredCompatible => "declared-compatible"
    SetupManifestMode::Accepted => "accepted"
  }
}

///|
/// Category of a schema superset violation blocking read-compatible attach.
#derive(Eq, Debug)
pub(all) enum SchemaSupersetViolationKind {
  MissingTable
  MissingColumn
  IncompatibleColumnType
  ModelDifference
  ConstraintMismatch
}

///|
/// Nature of a managed constraint mismatch between the declared model and live database catalog.
#derive(Eq, Debug)
pub(all) enum ConstraintMismatchStatus {
  Missing
  Extra
  Different
}

///|
pub fn ConstraintMismatchStatus::as_str(
  self : ConstraintMismatchStatus,
) -> String {
  match self {
    ConstraintMismatchStatus::Missing => "missing"
    ConstraintMismatchStatus::Extra => "extra"
    ConstraintMismatchStatus::Different => "different"
  }
}

///|
/// Structured violation entry attached to `MigrationError::SchemaSuperset`.
#derive(Eq, Debug)
pub(all) struct SchemaSupersetViolation {
  kind : SchemaSupersetViolationKind
  table_name : String?
  column_name : String?
  logical_path : String?
  record_names : Array[String]
  declared_type : String?
  expected_type : String?
  actual_type : String?
  change_kind : String?
  declared_physical_path : String?
  database_physical_path : String?
  constraint_status : ConstraintMismatchStatus?
  constraint_kind : @storage.ManagedConstraintKind?
  physical_name : String?
  constraint_name : String?
  record_name : String?
  reason : String
}

///|
pub fn SchemaSupersetViolation::missing_table(
  table_name : String,
  record_names : Array[String],
) -> SchemaSupersetViolation {
  let reason = if record_names.length() > 0 {
    "missing table \"" +
    table_name +
    "\" (records: " +
    record_names.join(", ") +
    ")"
  } else {
    "missing table \"" + table_name + "\" (framework-internal table)"
  }
  {
    kind: SchemaSupersetViolationKind::MissingTable,
    table_name: Some(table_name),
    column_name: None,
    logical_path: None,
    record_names,
    declared_type: None,
    expected_type: None,
    actual_type: None,
    change_kind: None,
    declared_physical_path: None,
    database_physical_path: None,
    constraint_status: None,
    constraint_kind: None,
    physical_name: None,
    constraint_name: None,
    record_name: None,
    reason,
  }
}

///|
pub fn SchemaSupersetViolation::missing_column(
  table_name : String,
  column_name : String,
  logical_path~ : String? = None,
  declared_type~ : String? = None,
) -> SchemaSupersetViolation {
  let lp = match logical_path {
    Some(p) => " (" + p + ")"
    None => ""
  }
  let dt = match declared_type {
    Some(t) => ", declared " + t
    None => ""
  }
  {
    kind: SchemaSupersetViolationKind::MissingColumn,
    table_name: Some(table_name),
    column_name: Some(column_name),
    logical_path,
    record_names: [],
    declared_type,
    expected_type: None,
    actual_type: None,
    change_kind: None,
    declared_physical_path: None,
    database_physical_path: None,
    constraint_status: None,
    constraint_kind: None,
    physical_name: None,
    constraint_name: None,
    record_name: None,
    reason: "missing column \"" +
    table_name +
    "\".\"" +
    column_name +
    "\"" +
    lp +
    dt,
  }
}

///|
pub fn SchemaSupersetViolation::incompatible_column_type(
  table_name : String,
  column_name : String,
  declared_type : String,
  expected_type : String,
  actual_type : String,
  logical_path~ : String? = None,
) -> SchemaSupersetViolation {
  let lp = match logical_path {
    Some(p) => " (" + p + ")"
    None => ""
  }
  {
    kind: SchemaSupersetViolationKind::IncompatibleColumnType,
    table_name: Some(table_name),
    column_name: Some(column_name),
    logical_path,
    record_names: [],
    declared_type: Some(declared_type),
    expected_type: Some(expected_type),
    actual_type: Some(actual_type),
    change_kind: None,
    declared_physical_path: None,
    database_physical_path: None,
    constraint_status: None,
    constraint_kind: None,
    physical_name: None,
    constraint_name: None,
    record_name: None,
    reason: "column \"" +
    table_name +
    "\".\"" +
    column_name +
    "\"" +
    lp +
    " has catalog type " +
    actual_type +
    "; declared " +
    declared_type +
    " (expected catalog form " +
    expected_type +
    ")",
  }
}

///|
pub fn SchemaSupersetViolation::model_difference(
  logical_path : String,
  change_kind : String,
  reason : String,
  declared_physical_path~ : String? = None,
  database_physical_path~ : String? = None,
) -> SchemaSupersetViolation {
  {
    kind: SchemaSupersetViolationKind::ModelDifference,
    table_name: None,
    column_name: None,
    logical_path: Some(logical_path),
    record_names: [],
    declared_type: None,
    expected_type: None,
    actual_type: None,
    change_kind: Some(change_kind),
    declared_physical_path,
    database_physical_path,
    constraint_status: None,
    constraint_kind: None,
    physical_name: None,
    constraint_name: None,
    record_name: None,
    reason,
  }
}

///|
pub fn SchemaSupersetViolation::constraint_mismatch(
  status : ConstraintMismatchStatus,
  constraint_kind : @storage.ManagedConstraintKind,
  table_name : String,
  physical_name : String,
  reason : String,
  constraint_name~ : String? = None,
  record_name~ : String? = None,
) -> SchemaSupersetViolation {
  {
    kind: SchemaSupersetViolationKind::ConstraintMismatch,
    table_name: Some(table_name),
    column_name: None,
    logical_path: None,
    record_names: [],
    declared_type: None,
    expected_type: None,
    actual_type: None,
    change_kind: None,
    declared_physical_path: None,
    database_physical_path: None,
    constraint_status: Some(status),
    constraint_kind: Some(constraint_kind),
    physical_name: Some(physical_name),
    constraint_name,
    record_name,
    reason,
  }
}

///|
/// Structured typed errors for online schema migration, manifest validation,
/// setup compatibility acceptance, diff approval, execution, and kill-resume.
#derive(Eq, Debug)
pub(all) suberror MigrationError {
  MigrationBaseline(message~ : String)
  InstallFailed(phase~ : String, message~ : String)
  ManifestMismatch(
    database_model_hash~ : String,
    declared_model_hash~ : String,
    compatible_from~ : Array[String]?,
    accept_model_hashes~ : Array[String],
    incompatibility_reasons~ : Array[String],
    message~ : String,
  )
  UnsupportedGeneratorVersion(
    expected~ : String,
    actual~ : String,
    message~ : String,
  )
  InvalidSetupOptions(message~ : String)
  SchemaSuperset(
    declared_model_hash~ : String,
    accepted_model_hash~ : String,
    manifest_mode~ : SetupManifestMode,
    violations~ : Array[SchemaSupersetViolation],
    message~ : String,
  )
  InvalidApprovedDiff(message~ : String)
  PhysicalLayoutChange(
    logical_path~ : String,
    old_physical_path~ : String?,
    new_physical_path~ : String?,
    reason~ : String,
  )
  UnrebuildableComputation(
    data_context~ : String,
    computation_id~ : String,
    reason~ : String,
  )
  AsyncMigrationComputation(
    data_context~ : String,
    computation_id~ : String,
    reason~ : String,
  )
  DestructiveComputedOutput(
    data_context~ : String,
    record_name~ : String?,
    unexpected_ids~ : Array[String],
    missing_ids~ : Array[String],
    reason~ : String,
  )
  DialectCapability(
    dialect~ : @driver.Dialect,
    operation~ : String,
    reason~ : String,
  )
  InvalidPersistedState(
    data_context~ : String,
    host_id~ : String,
    persisted_state~ : String,
    allowed_states~ : Array[String],
    message~ : String,
  )
  FaultInjected(phase~ : String, call_index~ : Int32, message~ : String)
  MigrationRunConflict(
    active_run_id~ : String,
    active_target_model_hash~ : String,
    active_phase~ : String,
    requested_target_model_hash~ : String,
    message~ : String,
  )
  MigrationLockBusy(lock_key~ : Int64, holder_id~ : String?, message~ : String)
  ManifestCorrupted(message~ : String)
  Runtime(@runtime.RuntimeError)
  Storage(@storage.StorageError)
  Driver(@driver.DriverError)
}

///|
/// Returns a human-readable diagnostic summary of a `MigrationError`.
pub fn MigrationError::message(self : MigrationError) -> String {
  match self {
    MigrationError::MigrationBaseline(message~) => message
    MigrationError::InstallFailed(message~, ..) => message
    MigrationError::ManifestMismatch(message~, ..) => message
    MigrationError::UnsupportedGeneratorVersion(message~, ..) => message
    MigrationError::InvalidSetupOptions(message~) => message
    MigrationError::SchemaSuperset(message~, ..) => message
    MigrationError::InvalidApprovedDiff(message~) => message
    MigrationError::PhysicalLayoutChange(reason~, ..) => reason
    MigrationError::UnrebuildableComputation(reason~, ..) => reason
    MigrationError::AsyncMigrationComputation(reason~, ..) => reason
    MigrationError::DestructiveComputedOutput(reason~, ..) => reason
    MigrationError::DialectCapability(reason~, ..) => reason
    MigrationError::InvalidPersistedState(message~, ..) => message
    MigrationError::FaultInjected(message~, ..) => message
    MigrationError::MigrationRunConflict(message~, ..) => message
    MigrationError::MigrationLockBusy(message~, ..) => message
    MigrationError::ManifestCorrupted(message~) => message
    MigrationError::Runtime(e) => @debug.to_string(e)
    MigrationError::Storage(e) => @debug.to_string(e)
    MigrationError::Driver(e) => @debug.to_string(e)
  }
}
