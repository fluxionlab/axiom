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
  /// The database is between two versions: the unfinished run `migration_id` has
  /// changed what the earlier version wrote. `setup` does not attach to it, and
  /// the run cannot be discarded. `changed` says what it has changed.
  UnfinishedMigration(
    migration_id~ : String,
    target_model_hash~ : String,
    phase~ : String,
    changed~ : Array[String],
    message~ : String,
  )
  /// The database has links that a relation as declared does not allow.
  DuplicateRelationLinks(found~ : Array[RelationDuplicates], message~ : String)
  /// Rows in the database, or as the migration computes them, break rules of the
  /// schema. Raised with nothing of them changed.
  RowsAgainstSchema(found~ : Array[RowsAgainstRule], message~ : String)
  /// Entries of the outbox, timers or attempts of external processes are not finished,
  /// and the schema has no declaration that would take them up. Raised with nothing
  /// of them changed.
  UnfinishedWork(found~ : Array[UnfinishedWork], message~ : String)
  /// The database has links, or rows of an input of a merged entity, that nothing of the
  /// schema reads: what they are of has another name in it, or is gone. Raised with
  /// nothing of them changed.
  UnclaimedLinks(found~ : Array[UnclaimedLinks], message~ : String)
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
    MigrationError::UnfinishedMigration(message~, ..) => message
    MigrationError::DuplicateRelationLinks(message~, ..) => message
    MigrationError::RowsAgainstSchema(message~, ..) => message
    MigrationError::UnfinishedWork(message~, ..) => message
    MigrationError::UnclaimedLinks(message~, ..) => message
    MigrationError::MigrationLockBusy(message~, ..) => message
    MigrationError::ManifestCorrupted(message~) => message
    MigrationError::Runtime(e) => @debug.to_string(e)
    MigrationError::Storage(e) => @debug.to_string(e)
    MigrationError::Driver(e) => @debug.to_string(e)
  }
}

///|
/// `err` with U+FFFD for each half of a surrogate pair in its text, as every
/// error leaves the framework. A handler of the application may have raised it,
/// and one of a lower layer it raises as such.
fn whole_migration_error(err : MigrationError) -> MigrationError {
  let whole = @text.without_half_pairs
  match err {
    MigrationBaseline(message~) => MigrationBaseline(message=whole(message))
    InstallFailed(phase~, message~) =>
      InstallFailed(phase=whole(phase), message=whole(message))
    ManifestMismatch(
      database_model_hash~,
      declared_model_hash~,
      compatible_from~,
      accept_model_hashes~,
      incompatibility_reasons~,
      message~,
    ) =>
      ManifestMismatch(
        database_model_hash=whole(database_model_hash),
        declared_model_hash=whole(declared_model_hash),
        compatible_from=compatible_from.map(hashes => hashes.map(whole)),
        accept_model_hashes=accept_model_hashes.map(whole),
        incompatibility_reasons=incompatibility_reasons.map(whole),
        message=whole(message),
      )
    UnsupportedGeneratorVersion(expected~, actual~, message~) =>
      UnsupportedGeneratorVersion(
        expected=whole(expected),
        actual=whole(actual),
        message=whole(message),
      )
    InvalidSetupOptions(message~) => InvalidSetupOptions(message=whole(message))
    SchemaSuperset(
      declared_model_hash~,
      accepted_model_hash~,
      manifest_mode~,
      violations~,
      message~,
    ) =>
      SchemaSuperset(
        declared_model_hash=whole(declared_model_hash),
        accepted_model_hash=whole(accepted_model_hash),
        manifest_mode~,
        violations=violations.map(whole_violation),
        message=whole(message),
      )
    InvalidApprovedDiff(message~) => InvalidApprovedDiff(message=whole(message))
    PhysicalLayoutChange(
      logical_path~,
      old_physical_path~,
      new_physical_path~,
      reason~,
    ) =>
      PhysicalLayoutChange(
        logical_path=whole(logical_path),
        old_physical_path=old_physical_path.map(whole),
        new_physical_path=new_physical_path.map(whole),
        reason=whole(reason),
      )
    UnrebuildableComputation(data_context~, computation_id~, reason~) =>
      UnrebuildableComputation(
        data_context=whole(data_context),
        computation_id=whole(computation_id),
        reason=whole(reason),
      )
    AsyncMigrationComputation(data_context~, computation_id~, reason~) =>
      AsyncMigrationComputation(
        data_context=whole(data_context),
        computation_id=whole(computation_id),
        reason=whole(reason),
      )
    DestructiveComputedOutput(
      data_context~,
      record_name~,
      unexpected_ids~,
      missing_ids~,
      reason~,
    ) =>
      DestructiveComputedOutput(
        data_context=whole(data_context),
        record_name=record_name.map(whole),
        unexpected_ids=unexpected_ids.map(whole),
        missing_ids=missing_ids.map(whole),
        reason=whole(reason),
      )
    DialectCapability(dialect~, operation~, reason~) =>
      DialectCapability(
        dialect~,
        operation=whole(operation),
        reason=whole(reason),
      )
    InvalidPersistedState(
      data_context~,
      host_id~,
      persisted_state~,
      allowed_states~,
      message~,
    ) =>
      InvalidPersistedState(
        data_context=whole(data_context),
        host_id=whole(host_id),
        persisted_state=whole(persisted_state),
        allowed_states=allowed_states.map(whole),
        message=whole(message),
      )
    FaultInjected(phase~, call_index~, message~) =>
      FaultInjected(phase=whole(phase), call_index~, message=whole(message))
    MigrationRunConflict(
      active_run_id~,
      active_target_model_hash~,
      active_phase~,
      requested_target_model_hash~,
      message~,
    ) =>
      MigrationRunConflict(
        active_run_id=whole(active_run_id),
        active_target_model_hash=whole(active_target_model_hash),
        active_phase=whole(active_phase),
        requested_target_model_hash=whole(requested_target_model_hash),
        message=whole(message),
      )
    UnfinishedMigration(
      migration_id~,
      target_model_hash~,
      phase~,
      changed~,
      message~,
    ) =>
      UnfinishedMigration(
        migration_id=whole(migration_id),
        target_model_hash=whole(target_model_hash),
        phase=whole(phase),
        changed=changed.map(whole),
        message=whole(message),
      )
    DuplicateRelationLinks(found~, message~) =>
      DuplicateRelationLinks(
        found=found.map(d => {
          relation: whole(d.relation),
          rule: whole(d.rule),
          group_count: d.group_count,
          groups: d.groups.map(g => {
            common: g.common.map(whole),
            ids: g.ids.map(whole),
            count: g.count,
          }),
        }),
        message=whole(message),
      )
    RowsAgainstSchema(found~, message~) =>
      RowsAgainstSchema(
        found=found.map(r => {
          table_name: whole(r.table_name),
          rule: whole(r.rule),
          columns: r.columns.map(whole),
          row_count: r.row_count,
          ids: r.ids.map(whole),
          statement: r.statement.map(whole),
        }),
        message=whole(message),
      )
    UnfinishedWork(found~, message~) =>
      UnfinishedWork(
        found=found.map(w => {
          ..w,
          name: whole(w.name),
          host_record: whole(w.host_record),
          topics: w.topics.map(whole),
        }),
        message=whole(message),
      )
    UnclaimedLinks(found~, message~) =>
      UnclaimedLinks(
        found=found.map(l => {
          relation: whole(l.relation),
          place: whole(l.place),
          entries: l.entries,
        }),
        message=whole(message),
      )
    MigrationLockBusy(lock_key~, holder_id~, message~) =>
      MigrationLockBusy(
        lock_key~,
        holder_id=holder_id.map(whole),
        message=whole(message),
      )
    ManifestCorrupted(message~) => ManifestCorrupted(message=whole(message))
    Runtime(err) => Runtime(@runtime.sanitize_runtime_error(err, []))
    Storage(err) => Storage(@storage.sanitize_storage_error(err, []))
    Driver(err) => Driver(@storage.sanitize_driver_error(err, []))
  }
}

///|
fn whole_violation(
  violation : SchemaSupersetViolation,
) -> SchemaSupersetViolation {
  let whole = @text.without_half_pairs
  {
    ..violation,
    table_name: violation.table_name.map(whole),
    column_name: violation.column_name.map(whole),
    logical_path: violation.logical_path.map(whole),
    record_names: violation.record_names.map(whole),
    declared_type: violation.declared_type.map(whole),
    expected_type: violation.expected_type.map(whole),
    actual_type: violation.actual_type.map(whole),
    change_kind: violation.change_kind.map(whole),
    declared_physical_path: violation.declared_physical_path.map(whole),
    database_physical_path: violation.database_physical_path.map(whole),
    physical_name: violation.physical_name.map(whole),
    constraint_name: violation.constraint_name.map(whole),
    record_name: violation.record_name.map(whole),
    reason: whole(violation.reason),
  }
}
