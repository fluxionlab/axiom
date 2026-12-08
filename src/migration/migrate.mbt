///|
/// Options controlling `MigrationEngine::migrate`.
pub(all) struct MigrationOptions {
  approved_diff : MigrationDiff?
  handlers : MigrationHandlers
  dry_run : Bool
}

///|
pub fn MigrationOptions::default() -> MigrationOptions {
  { approved_diff: None, handlers: MigrationHandlers::empty(), dry_run: false, }
}

///|
pub fn MigrationOptions::new(
  approved_diff~ : MigrationDiff? = None,
  handlers~ : MigrationHandlers = MigrationHandlers::empty(),
  dry_run~ : Bool = false,
) -> MigrationOptions {
  { approved_diff, handlers, dry_run, }
}

///|
/// Structured execution summary returned by `MigrationEngine::migrate`.
#derive(Eq, Debug)
pub(all) struct MigrationPlan {
  dry_run : Bool
  from_model_hash : String
  to_model_hash : String
  approved_diff_hash : String
  schema_plan : MigrationSchemaPlan
  rebuild_plan : Array[ComputationRebuildItem]
  fact_property_backfills : Array[FactPropertyBackfillPlan]
  compatibility : MigrationCompatibility
  deletion_scope : Array[DestructiveScopeEntry]
  dropped_empty_tables : Array[String]
  invalidated_async_task_count : Int64
  seeded_sequence_scopes : Int32
}

///|
/// Executes an approved two-phase online schema migration against `controller`'s live
/// SQLite or PostgreSQL database (`REQ-04`, `REQ-05`, `D-05`, `D-06`):
/// 1. Re-validates `approved_diff` against live manifest, catalog, row counts, and handlers;
/// 2. Enforces explicit dialect capabilities (e.g. rejects in-place SQLite `NonNullConstraint`
///    add/drop/redefine on existing tables with `MigrationError::DialectCapability`);
/// 3. If `dry_run == true`, returns the validated `MigrationPlan` without mutating the database;
/// 4. Tears down live scheduler listeners and applies idempotent pre-recompute additive DDL;
/// 5. Inside a single `SERIALIZABLE` transaction, atomically executes:
///    - pre-recompute managed constraint cleanup;
///    - new fact property default backfill (`Literal`/`NowMs`/`NamedGenerator`);
///    - `FilteredEntity`/`FilteredRelation` membership diff event generation;
///    - live `computation-takeover` count verification;
///    - topological computation recomputation (incl. takeover discard-and-rebuild & transactional
///      pre-rebuild async task invalidation);
///    - `ScopedSequence` seeding (`Max`/`Replace`) and `no-seed` zero-host assertion;
///    - approved empty fact table re-verification and `DROP TABLE`;
///    - post-recompute managed constraint reconciliation & catalog verification;
///    - `_MigrationManifest_` atomic update with single-hop `compatible_from`;
/// 6. Re-initializes the controller's in-memory scheduler so subsequent writes propagate live.
pub async fn MigrationEngine::migrate(
  self : MigrationEngine,
  controller : @runtime.Controller,
  options~ : MigrationOptions = MigrationOptions::default(),
) -> MigrationPlan raise MigrationError {
  let driver = controller.driver()
  let previous_manifest = match load_migration_manifest(driver) {
    Some(m) => m
    None =>
      raise MigrationError::MigrationBaseline(
        message="Cannot migrate: database has no _MigrationManifest_ baseline. Run setup(install=true) or create_migration_baseline() first.",
      )
  }
  let next_manifest = self.build_manifest(controller.schema)
  let pre_catalog = introspect_database_catalog(driver)

  // Two-phase approval validation against live catalog, counts, fingerprints & handlers
  let validated = self.validate_approved_diff(
    controller,
    options.approved_diff,
    handlers=options.handlers,
  )
  let approved_diff = validated.diff
  let approved_diff_hash = compute_migration_diff_hash(approved_diff)
  let dropped_tables = collect_approved_dropped_tables(approved_diff)

  // Fail fast before any DDL if target dialect cannot safely execute planned constraint changes
  assert_dialect_capabilities_for_schema_plan(
    controller.dialect(),
    validated.schema_plan,
    pre_catalog,
    dropped_tables~,
  )

  if options.dry_run {
    return {
      dry_run: true,
      from_model_hash: previous_manifest.model_hash,
      to_model_hash: next_manifest.model_hash,
      approved_diff_hash,
      schema_plan: validated.schema_plan,
      rebuild_plan: validated.rebuild_plan,
      fact_property_backfills: validated.schema_plan.fact_property_backfills,
      compatibility: validated.final_compatibility,
      deletion_scope: validated.deletion_scope,
      dropped_empty_tables: [],
      invalidated_async_task_count: 0L,
      seeded_sequence_scopes: 0,
    }
  }

  // Suspend live reactive listeners during controlled migration recomputation
  controller.reset_scheduler()

  let updated_manifest = declare_migration_compatibility(
    next_manifest,
    previous_manifest,
    validated.final_compatibility,
  )

  let (
    dropped_empty_tables,
    invalidated_async_task_count,
    seeded_sequence_scopes,
  ) = @driver.with_transaction(
    driver,
    isolation=@driver.IsolationLevel::Serializable,
    async fn(tx) {
      // 0. Apply idempotent pre-recompute additive DDL inside the SERIALIZABLE transaction
      //    so any validation/audit/constraint/state-legality abort rolls back DDL atomically too.
      let tx_pre_catalog = introspect_database_catalog_in_tx(tx)
      apply_pre_recompute_ddl_in_tx(
        controller.storage,
        tx,
        validated.schema_plan,
        tx_pre_catalog,
      )

      // 1. Pre-recompute managed constraint cleanup (drop removed/redefined constraints)
      apply_pre_recompute_constraint_cleanup_in_tx(
        tx,
        validated.schema_plan,
        dropped_tables~,
      )

      // 2. Backfill declared default values on newly added fact properties
      let initial_events : Array[@storage.RecordMutationEvent] = []
      backfill_new_fact_property_defaults_in_tx(
        controller,
        tx,
        validated.schema_plan.fact_property_backfills,
        options.handlers,
        initial_events,
      )

      // 3. Compute FilteredEntity / FilteredRelation membership enter/leave events
      let filtered_events = recompute_filtered_memberships_in_tx(
        controller, tx, previous_manifest, next_manifest,
      )
      for fe in filtered_events {
        initial_events.push(fe)
      }

      // 4. Re-verify computation-takeover live counts inside transaction
      assert_computation_takeover_in_tx(controller.storage, tx, approved_diff)

      // 5. Execute topological recomputation of affected computations with bidirectional deletion audit
      let enforce_audit = MigrationDeletionAudit::new(
        MigrationAuditMode::Enforce,
      )
      let recompute_out = run_migration_recomputations_in_tx(
        controller,
        tx,
        previous_manifest,
        next_manifest,
        approved_diff,
        validated.rebuild_plan,
        options.handlers,
        initial_events,
        audit=Some(enforce_audit),
      )

      // 5b. Bidirectional execution-time deletion audit before commit (REQ-06, D-07)
      assert_executed_deletions_approved(approved_diff, enforce_audit)

      // 6. Seed ScopedSequence initializers (Max / Replace) and enforce no-seed assertions
      let seeded = seed_scoped_sequences_in_tx(controller, tx, approved_diff)

      // 7. Re-verify and drop approved empty fact tables
      let dropped = assert_and_drop_empty_fact_tables_in_tx(tx, approved_diff)

      // 8. Reconcile and verify all post-recompute managed constraints against live catalog
      reconcile_post_recompute_constraints_in_tx(controller.storage, tx)

      // 9. Atomically switch _MigrationManifest_ with single-hop read compatibility
      ensure_migration_manifest_table_in_tx(tx)
      save_migration_manifest_in_tx(tx, updated_manifest, controller.now_ms())

      (dropped, recompute_out.invalidated_async_task_count, seeded)
    },
  ) catch {
    MigrationError::MigrationBaseline(message~) =>
      raise MigrationError::MigrationBaseline(message~)
    MigrationError::InstallFailed(phase~, message~) =>
      raise MigrationError::InstallFailed(phase~, message~)
    MigrationError::ManifestMismatch(
      database_model_hash~,
      declared_model_hash~,
      compatible_from~,
      accept_model_hashes~,
      incompatibility_reasons~,
      message~,
    ) =>
      raise MigrationError::ManifestMismatch(
        database_model_hash~,
        declared_model_hash~,
        compatible_from~,
        accept_model_hashes~,
        incompatibility_reasons~,
        message~,
      )
    MigrationError::UnsupportedGeneratorVersion(expected~, actual~, message~) =>
      raise MigrationError::UnsupportedGeneratorVersion(
        expected~,
        actual~,
        message~,
      )
    MigrationError::InvalidSetupOptions(message~) =>
      raise MigrationError::InvalidSetupOptions(message~)
    MigrationError::SchemaSuperset(
      declared_model_hash~,
      accepted_model_hash~,
      manifest_mode~,
      violations~,
      message~,
    ) =>
      raise MigrationError::SchemaSuperset(
        declared_model_hash~,
        accepted_model_hash~,
        manifest_mode~,
        violations~,
        message~,
      )
    MigrationError::InvalidApprovedDiff(message~) =>
      raise MigrationError::InvalidApprovedDiff(message~)
    MigrationError::PhysicalLayoutChange(
      logical_path~,
      old_physical_path~,
      new_physical_path~,
      reason~,
    ) =>
      raise MigrationError::PhysicalLayoutChange(
        logical_path~,
        old_physical_path~,
        new_physical_path~,
        reason~,
      )
    MigrationError::UnrebuildableComputation(
      data_context~,
      computation_id~,
      reason~,
    ) =>
      raise MigrationError::UnrebuildableComputation(
        data_context~,
        computation_id~,
        reason~,
      )
    MigrationError::AsyncMigrationComputation(
      data_context~,
      computation_id~,
      reason~,
    ) =>
      raise MigrationError::AsyncMigrationComputation(
        data_context~,
        computation_id~,
        reason~,
      )
    MigrationError::DestructiveComputedOutput(
      data_context~,
      record_name~,
      unexpected_ids~,
      missing_ids~,
      reason~,
    ) =>
      raise MigrationError::DestructiveComputedOutput(
        data_context~,
        record_name~,
        unexpected_ids~,
        missing_ids~,
        reason~,
      )
    MigrationError::DialectCapability(dialect~, operation~, reason~) =>
      raise MigrationError::DialectCapability(dialect~, operation~, reason~)
    MigrationError::InvalidPersistedState(
      data_context~,
      host_id~,
      persisted_state~,
      allowed_states~,
      message~,
    ) =>
      raise MigrationError::InvalidPersistedState(
        data_context~,
        host_id~,
        persisted_state~,
        allowed_states~,
        message~,
      )
    MigrationError::FaultInjected(phase~, call_index~, message~) =>
      raise MigrationError::FaultInjected(phase~, call_index~, message~)
    MigrationError::ManifestCorrupted(message~) =>
      raise MigrationError::ManifestCorrupted(message~)
    MigrationError::Runtime(e) => raise MigrationError::Runtime(e)
    MigrationError::Storage(e) => raise MigrationError::Storage(e)
    MigrationError::Driver(e) => raise MigrationError::Driver(e)
    @driver.DriverError::UniqueViolation(constraint~, message~) =>
      raise MigrationError::Driver(
        @driver.DriverError::UniqueViolation(constraint~, message~),
      )
    @driver.DriverError::ForeignKeyViolation(message~) =>
      raise MigrationError::Driver(
        @driver.DriverError::ForeignKeyViolation(message~),
      )
    @driver.DriverError::NotNullViolation(column~, message~) =>
      raise MigrationError::Driver(
        @driver.DriverError::NotNullViolation(column~, message~),
      )
    @driver.DriverError::QueryFailed(sqlstate~, message~) =>
      raise MigrationError::Driver(
        @driver.DriverError::QueryFailed(sqlstate~, message~),
      )
    @driver.DriverError::RetryableConflict(sqlstate~, message~) =>
      raise MigrationError::Driver(
        @driver.DriverError::RetryableConflict(sqlstate~, message~),
      )
    other =>
      raise MigrationError::Driver(
        @driver.DriverError::QueryFailed(
          sqlstate=None,
          message=@debug.to_string(other),
        ),
      )
  }

  // Activate in-memory reactive scheduler so post-migration writes propagate normally
  let _ = controller.initialize_scheduler_only() catch {
    err => raise MigrationError::Runtime(err)
  }

  {
    dry_run: false,
    from_model_hash: previous_manifest.model_hash,
    to_model_hash: next_manifest.model_hash,
    approved_diff_hash,
    schema_plan: validated.schema_plan,
    rebuild_plan: validated.rebuild_plan,
    fact_property_backfills: validated.schema_plan.fact_property_backfills,
    compatibility: validated.final_compatibility,
    deletion_scope: validated.deletion_scope,
    dropped_empty_tables,
    invalidated_async_task_count,
    seeded_sequence_scopes,
  }
}
