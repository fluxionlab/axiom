///|
/// Options controlling `MigrationEngine::migrate`.
pub(all) struct MigrationOptions {
  approved_diff : MigrationDiff?
  handlers : MigrationHandlers
  dry_run : Bool
  fault_injector : MigrationFaultInjector?
  lock_lease_ttl_ms : Int64
  lock_owner_id : String?
  batch_size : Int32?
}

///|
pub fn MigrationOptions::default() -> MigrationOptions {
  {
    approved_diff: None,
    handlers: MigrationHandlers::empty(),
    dry_run: false,
    fault_injector: None,
    lock_lease_ttl_ms: default_migration_lock_lease_ttl_ms,
    lock_owner_id: None,
    batch_size: None,
  }
}

///|
pub fn MigrationOptions::new(
  approved_diff~ : MigrationDiff? = None,
  handlers~ : MigrationHandlers = MigrationHandlers::empty(),
  dry_run~ : Bool = false,
  fault_injector~ : MigrationFaultInjector? = None,
  lock_lease_ttl_ms~ : Int64 = default_migration_lock_lease_ttl_ms,
  lock_owner_id~ : String? = None,
  batch_size~ : Int32? = None,
) -> MigrationOptions {
  {
    approved_diff,
    handlers,
    dry_run,
    fault_injector,
    lock_lease_ttl_ms,
    lock_owner_id,
    batch_size,
  }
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
  /// What was done with unfinished work the schema has no declaration for. None on
  /// a dry run, and none where the run had only its last mark to make: the log of
  /// the run says it too.
  unfinished_work : Array[SettledUnfinishedWork]
  /// What was done with links the schema has no relation for, likewise.
  unclaimed_links : Array[SettledUnclaimedLinks]
  execution_stats : MigrationExecutionStats
}

///|
fn check_fault_opt(
  injector : MigrationFaultInjector?,
  point : MigrationFaultPoint,
) -> Unit raise MigrationError {
  match injector {
    Some(inj) => inj.check(point)
    None => ()
  }
}

///|
/// The `ConnectionBusy` that `err` is, through the layers it has come: a statement was not run, and
/// nothing is wrong with it.
fn connection_busy(err : Error) -> @driver.DriverError? {
  match err {
    @driver.DriverError::ConnectionBusy(_) as busy => Some(busy)
    @storage.StorageError::Driver(err) => connection_busy(err)
    @runtime.RuntimeError::Driver(err) => connection_busy(err)
    @runtime.RuntimeError::Storage(err) => connection_busy(err)
    MigrationError::Driver(err) => connection_busy(err)
    MigrationError::Storage(err) => connection_busy(err)
    MigrationError::Runtime(err) => connection_busy(err)
    _ => None
  }
}

///|
fn normalize_migration_error(
  err : Error,
  phase_label : String,
) -> MigrationError {
  match err {
    MigrationError::Driver(derr) =>
      match extract_fault_injected_driver_error(derr) {
        Some((ci, msg)) =>
          MigrationError::FaultInjected(
            phase=phase_label,
            call_index=ci,
            message=msg,
          )
        None => MigrationError::Driver(derr)
      }
    MigrationError::Storage(@storage.StorageError::Driver(derr)) =>
      match extract_fault_injected_driver_error(derr) {
        Some((ci, msg)) =>
          MigrationError::FaultInjected(
            phase=phase_label,
            call_index=ci,
            message=msg,
          )
        None => MigrationError::Storage(@storage.StorageError::Driver(derr))
      }
    MigrationError::Runtime(@runtime.RuntimeError::Driver(derr)) =>
      match extract_fault_injected_driver_error(derr) {
        Some((ci, msg)) =>
          MigrationError::FaultInjected(
            phase=phase_label,
            call_index=ci,
            message=msg,
          )
        None => MigrationError::Runtime(@runtime.RuntimeError::Driver(derr))
      }
    MigrationError::Runtime(
      @runtime.RuntimeError::Storage(@storage.StorageError::Driver(derr)),
    ) =>
      match extract_fault_injected_driver_error(derr) {
        Some((ci, msg)) =>
          MigrationError::FaultInjected(
            phase=phase_label,
            call_index=ci,
            message=msg,
          )
        None =>
          MigrationError::Runtime(
            @runtime.RuntimeError::Storage(@storage.StorageError::Driver(derr)),
          )
      }
    MigrationError::MigrationBaseline(message~) =>
      MigrationError::MigrationBaseline(message~)
    MigrationError::InstallFailed(phase~, message~) =>
      MigrationError::InstallFailed(phase~, message~)
    MigrationError::ManifestMismatch(
      database_model_hash~,
      declared_model_hash~,
      compatible_from~,
      accept_model_hashes~,
      incompatibility_reasons~,
      message~,
    ) =>
      MigrationError::ManifestMismatch(
        database_model_hash~,
        declared_model_hash~,
        compatible_from~,
        accept_model_hashes~,
        incompatibility_reasons~,
        message~,
      )
    MigrationError::UnsupportedGeneratorVersion(expected~, actual~, message~) =>
      MigrationError::UnsupportedGeneratorVersion(expected~, actual~, message~)
    MigrationError::InvalidSetupOptions(message~) =>
      MigrationError::InvalidSetupOptions(message~)
    MigrationError::SchemaSuperset(
      declared_model_hash~,
      accepted_model_hash~,
      manifest_mode~,
      violations~,
      message~,
    ) =>
      MigrationError::SchemaSuperset(
        declared_model_hash~,
        accepted_model_hash~,
        manifest_mode~,
        violations~,
        message~,
      )
    MigrationError::InvalidApprovedDiff(message~) =>
      MigrationError::InvalidApprovedDiff(message~)
    MigrationError::PhysicalLayoutChange(
      logical_path~,
      old_physical_path~,
      new_physical_path~,
      reason~,
    ) =>
      MigrationError::PhysicalLayoutChange(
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
      MigrationError::UnrebuildableComputation(
        data_context~,
        computation_id~,
        reason~,
      )
    MigrationError::AsyncMigrationComputation(
      data_context~,
      computation_id~,
      reason~,
    ) =>
      MigrationError::AsyncMigrationComputation(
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
      MigrationError::DestructiveComputedOutput(
        data_context~,
        record_name~,
        unexpected_ids~,
        missing_ids~,
        reason~,
      )
    MigrationError::DialectCapability(dialect~, operation~, reason~) =>
      MigrationError::DialectCapability(dialect~, operation~, reason~)
    MigrationError::InvalidPersistedState(
      data_context~,
      host_id~,
      persisted_state~,
      allowed_states~,
      message~,
    ) =>
      MigrationError::InvalidPersistedState(
        data_context~,
        host_id~,
        persisted_state~,
        allowed_states~,
        message~,
      )
    MigrationError::FaultInjected(phase~, call_index~, message~) =>
      MigrationError::FaultInjected(phase~, call_index~, message~)
    MigrationError::MigrationRunConflict(
      active_run_id~,
      active_target_model_hash~,
      active_phase~,
      requested_target_model_hash~,
      message~,
    ) =>
      MigrationError::MigrationRunConflict(
        active_run_id~,
        active_target_model_hash~,
        active_phase~,
        requested_target_model_hash~,
        message~,
      )
    MigrationError::UnfinishedMigration(..) as err => err
    MigrationError::DuplicateRelationLinks(..) as err => err
    MigrationError::RowsAgainstSchema(..) as err => err
    MigrationError::UnfinishedWork(..) as err => err
    MigrationError::UnclaimedLinks(..) as err => err
    MigrationError::MigrationLockBusy(lock_key~, holder_id~, message~) =>
      MigrationError::MigrationLockBusy(lock_key~, holder_id~, message~)
    MigrationError::ManifestCorrupted(message~) =>
      MigrationError::ManifestCorrupted(message~)
    MigrationError::Runtime(e) => MigrationError::Runtime(e)
    MigrationError::Storage(e) => MigrationError::Storage(e)
    @driver.DriverError::_ as err =>
      normalize_migration_error(MigrationError::Driver(err), phase_label)
    @storage.StorageError::_ as err =>
      normalize_migration_error(MigrationError::Storage(err), phase_label)
    @runtime.RuntimeError::_ as err =>
      normalize_migration_error(MigrationError::Runtime(err), phase_label)
    other =>
      MigrationError::Driver(
        @driver.DriverError::QueryFailed(
          sqlstate=None,
          message=@debug.to_string(other),
        ),
      )
  }
}

///|
fn validate_post_commit_resume_diff(
  approved_diff_opt : MigrationDiff?,
  run : MigrationRunState,
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
) -> MigrationDiff raise MigrationError {
  let d = match approved_diff_opt {
    Some(diff) => diff
    None =>
      raise MigrationError::InvalidApprovedDiff(
        message="Migration requires an approved diff to finalize unfinished manifest-written run '" +
          run.id +
          "'.",
      )
  }
  if d.version != 2 {
    raise MigrationError::InvalidApprovedDiff(
      message="Invalid migration approved_diff version: expected 2, got " +
        d.version.to_string(),
    )
  }
  if d.generator_version != migration_manifest_generator_version {
    raise MigrationError::UnsupportedGeneratorVersion(
      expected=migration_manifest_generator_version,
      actual=d.generator_version,
      message="approved_diff generator_version mismatch",
    )
  }
  if d.status != MigrationDiffStatus::Approved {
    raise MigrationError::InvalidApprovedDiff(
      message="Migration approved_diff must have status Approved (got " +
        d.status.as_str() +
        ")",
    )
  }
  if d.to_model_hash != next_manifest.model_hash {
    raise MigrationError::InvalidApprovedDiff(
      message="Migration approved_diff to_model_hash '" +
        d.to_model_hash +
        "' does not match target modelHash '" +
        next_manifest.model_hash +
        "'",
    )
  }
  let recomputed = compute_migration_diff_hash(d)
  if d.diff_hash != recomputed {
    raise MigrationError::InvalidApprovedDiff(
      message="Migration approved_diff diff_hash mismatch: diff was tampered with after generation",
    )
  }
  if d.diff_hash != run.approved_diff_hash &&
    d.from_model_hash != previous_manifest.model_hash {
    raise MigrationError::InvalidApprovedDiff(
      message="Migration approved_diff does not match unfinished manifest-written run '" +
        run.id +
        "' (expected diff_hash '" +
        run.approved_diff_hash +
        "' or from_model_hash '" +
        previous_manifest.model_hash +
        "')",
    )
  }
  d
}

///|
/// Executes an approved two-phase online schema migration against `controller`'s live
/// SQLite or PostgreSQL database with phased `_MigrationRunState_` / `_MigrationOpLog_`
/// persistence and full kill-resume idempotency:
/// 1. Checks for any unfinished `_MigrationRunState_` (rejecting target-model switches with
///    `MigrationError::MigrationRunConflict`, and cleanly finalizing already-committed
///    `manifest-written` runs);
/// 2. Re-validates `approved_diff` against live manifest, catalog, row counts, and handlers;
/// 3. Enforces explicit dialect capabilities (e.g. rejects in-place SQLite `NonNullConstraint`
///    add/drop/redefine on existing tables with `MigrationError::DialectCapability`);
/// 4. If `dry_run == true`, returns the validated `MigrationPlan` without mutating the database;
/// 5. Tears down live scheduler listeners, records/resumes `_MigrationRunState_`, and executes
///    idempotent pre-recompute additive DDL guarded by BOTH `_MigrationOpLog_` and live catalog
///    existence checks before advancing `phase` to `schema-applied`;
/// 6. Inside a single `SERIALIZABLE` transaction, atomically executes:
///    - pre-recompute managed constraint cleanup;
///    - new fact property default backfill (`Literal`/`NowMs`/backfill generator);
///    - `FilteredEntity`/`FilteredRelation` membership diff event generation;
///    - live `computation-takeover` count verification;
///    - topological computation recomputation (incl. takeover discard-and-rebuild & transactional
///      pre-rebuild async task invalidation) + bidirectional deletion audit;
///    - `ScopedSequence` seeding (`Max`/`Replace`) and `no-seed` zero-host assertion;
///    - `phase -> computation-applied`;
///    - approved empty fact table re-verification and `DROP TABLE`;
///    - post-recompute managed constraint reconciliation & catalog verification;
///    - `phase -> constraints-applied`;
///    - `_MigrationManifest_` atomic update (guarded by `_MigrationOpLog_`) with single-hop
///      `compatible_from` + `phase -> manifest-written`;
/// 7. Commits `_MigrationRunState_` to `succeeded` and re-initializes the controller's in-memory
///    scheduler so subsequent writes propagate live.
pub async fn MigrationEngine::migrate(
  self : MigrationEngine,
  controller : @runtime.Controller,
  options~ : MigrationOptions = MigrationOptions::default(),
) -> MigrationPlan raise MigrationError {
  self.run_migrate(controller, options) catch {
    err => raise whole_migration_error(err)
  }
}

///|
async fn MigrationEngine::run_migrate(
  self : MigrationEngine,
  controller : @runtime.Controller,
  options : MigrationOptions,
) -> MigrationPlan raise MigrationError {
  // The application can keep the diff it approved and the maps of its handlers.
  // What it hands over here is what is validated, executed and recorded.
  let options = {
    ..options,
    approved_diff: options.approved_diff.map(d => d.handed_over()),
    handlers: {
      event_rebuild: options.handlers.event_rebuild.copy(),
      async_completion: options.handlers.async_completion.copy(),
      default_generators: options.handlers.default_generators.copy(),
      state_values: options.handlers.state_values.copy(),
    },
  }
  match options.batch_size {
    Some(bs) if bs <= 0 =>
      raise MigrationError::InvalidSetupOptions(
        message="MigrationOptions.batch_size must be positive (got " +
          bs.to_string() +
          ")",
      )
    _ => ()
  }
  require_distinct_physical_names(controller.storage(@kernel.Cap::mint()))
  let driver = controller.driver(@kernel.Cap::mint())
  // Before the lock, which makes its table.
  refuse_database_of_others(driver, new=false, phase="pre-run")
  if options.dry_run {
    return self.migrate_with_lock(controller, options, None)
  }
  controller.require_registered(@kernel.Cap::mint(), "migrate", Rebuild) catch {
    err => raise MigrationError::Runtime(err)
  }
  let lock_guard = acquire_migration_lock(
    driver,
    lease_ttl_ms=options.lock_lease_ttl_ms,
    owner_id=options.lock_owner_id,
  ) catch {
    err => raise normalize_migration_error(err, "lock-acquire")
  }
  errdefer (@async.protect_from_cancel(async fn() { lock_guard.release(driver) }) catch {
    _ => ()
  })
  let plan = self.migrate_with_lock(controller, options, Some(lock_guard))
  lock_guard.release(driver)
  plan
}

///|
async fn heartbeat_lock_opt(
  lock_guard : MigrationLockGuard?,
  driver : &@driver.DatabaseDriver,
) -> Unit raise MigrationError {
  match lock_guard {
    Some(guard_handle) => guard_handle.heartbeat(driver)
    None => ()
  }
}

///|
/// Refuses where a table that the version before has is gone from the own schema and one of its name is
/// in another one: the rows would be taken from there. What the version before may not have is made.
async fn refuse_to_migrate_tables_elsewhere(
  driver : &@driver.DatabaseDriver,
  previous : MigrationManifest,
) -> Unit raise MigrationError {
  guard driver.dialect() is Postgres else { return }
  let found = @own_schema.found_elsewhere(
    (sql, params) => driver.query(sql, params),
    previous.storage.tables.map(table => table.table_name),
  ) catch {
    err =>
      raise normalize_migration_error(MigrationError::Driver(err), "pre-run")
  }
  if !found.is_empty() {
    raise MigrationError::Storage(
      Unsupported(
        "Cannot migrate: the schema of this application has not all the tables of the model it was set up with, and a schema further on in the search_path has some of the same name, which are another application's: \{found.map(t => "'\{t.0}' in '\{t.1}'").join(", ")}. Restore those that are gone",
      ),
    )
  }
}

///|
async fn MigrationEngine::migrate_with_lock(
  self : MigrationEngine,
  controller : @runtime.Controller,
  options : MigrationOptions,
  lock_guard : MigrationLockGuard?,
) -> MigrationPlan raise MigrationError {
  let driver = controller.driver(@kernel.Cap::mint())
  let previous_manifest = match
    (load_migration_manifest(driver) catch {
      err => raise normalize_migration_error(err, "pre-run")
    }) {
    Some(m) => m
    None => refuse_without_manifest(driver, "Cannot migrate")
  }
  refuse_to_migrate_tables_elsewhere(driver, previous_manifest)
  let next_manifest = self.build_manifest(controller.schema)

  // Check for unfinished migration run BEFORE diff validation so target-model switch
  // conflicts and post-commit `manifest-written` finalizations are handled deterministically.
  let unfinished_opt = load_unfinished_migration_run(driver) catch {
    err => raise normalize_migration_error(err, "pre-run")
  }
  match unfinished_opt {
    Some(existing_run) =>
      if existing_run.target_model_hash != next_manifest.model_hash {
        if !options.dry_run {
          raise run_of_other_target(existing_run, next_manifest.model_hash)
        }
      } else if existing_run.phase == MigrationPhase::ManifestWritten &&
        previous_manifest.model_hash == next_manifest.model_hash {
        // Main SERIALIZABLE transaction already committed `_MigrationManifest_` = target,
        // and the prior attempt crashed before marking `_MigrationRunState_` as `succeeded`.
        let verified_d = validate_post_commit_resume_diff(
          options.approved_diff,
          existing_run,
          previous_manifest,
          next_manifest,
        )
        let compat = match previous_manifest.compatibility {
          Some(c) => c
          None =>
            {
              from_model_hash: verified_d.from_model_hash,
              compatible: true,
              reasons: [],
            }
        }
        let empty_schema_plan : MigrationSchemaPlan = {
          pre_recompute_ddl: [],
          text_collations: [],
          column_promotions: [],
          constraint_changes: [],
          relation_index_changes: [],
          blocking_changes: [],
          fact_property_backfills: [],
        }
        if options.dry_run {
          return {
            dry_run: true,
            from_model_hash: verified_d.from_model_hash,
            to_model_hash: next_manifest.model_hash,
            approved_diff_hash: verified_d.diff_hash,
            schema_plan: empty_schema_plan,
            rebuild_plan: [],
            fact_property_backfills: [],
            compatibility: compat,
            deletion_scope: [],
            dropped_empty_tables: [],
            invalidated_async_task_count: 0L,
            seeded_sequence_scopes: 0,
            unfinished_work: [],
            unclaimed_links: [],
            execution_stats: MigrationExecutionStats::empty(),
          }
        }
        controller.reset_scheduler()
        let own = claim_unfinished_run(
          driver,
          lock_guard,
          existing_run,
          previous_manifest.model_hash,
        )
        let finish_ts = {
          let now = controller.now_ms()
          if now > own.run.updated_at {
            now
          } else {
            own.run.updated_at + 1L
          }
        }
        try {
          check_fault_opt(
            options.fault_injector,
            MigrationFaultPoint::AfterManifestWrittenPostCommit,
          )
          own.succeed(finish_ts)
        } catch {
          err => {
            let norm = normalize_migration_error(
              err,
              MigrationPhase::ManifestWritten.as_str(),
            )
            own.record_failure(
              finish_ts + 1L,
              stored_migration_failure(controller.schema, norm),
            ) catch {
              _ => ()
            }
            raise norm
          }
        }
        let _ = controller.initialize_scheduler_only() catch {
          err => raise MigrationError::Runtime(err)
        }
        return {
          dry_run: false,
          from_model_hash: verified_d.from_model_hash,
          to_model_hash: next_manifest.model_hash,
          approved_diff_hash: verified_d.diff_hash,
          schema_plan: empty_schema_plan,
          rebuild_plan: [],
          fact_property_backfills: [],
          compatibility: compat,
          deletion_scope: [],
          dropped_empty_tables: [],
          invalidated_async_task_count: 0L,
          seeded_sequence_scopes: 0,
          unfinished_work: [],
          unclaimed_links: [],
          execution_stats: MigrationExecutionStats::empty(),
        }
      }
    None => ()
  }
  let claimed = match unfinished_opt {
    Some(run) if !options.dry_run =>
      Some(
        claim_unfinished_run(
          driver,
          lock_guard,
          run,
          previous_manifest.model_hash,
        ),
      )
    _ => None
  }

  let pre_catalog = introspect_database_catalog(driver) catch {
    err => raise normalize_migration_error(err, "pre-run")
  }

  // Two-phase approval validation against live catalog, counts, fingerprints & handlers
  let validated = self.validate_approved_diff(
    controller,
    options.approved_diff,
    handlers=options.handlers,
  ) catch {
    err => raise normalize_migration_error(err, "pre-run")
  }
  let approved_diff = validated.diff
  let approved_diff_hash = compute_migration_diff_hash(approved_diff)
  let dropped_tables = collect_approved_dropped_tables(
    approved_diff, previous_manifest, next_manifest,
  )

  // Fail fast before any DDL if target dialect cannot safely execute planned constraint/index changes
  assert_dialect_capabilities_for_schema_plan(
    controller.dialect(),
    validated.schema_plan,
    pre_catalog,
    dropped_tables~,
    next_storage=Some(controller.storage(@kernel.Cap::mint())),
    ignore_unsupported_index_methods=self.ignore_unsupported_index_methods,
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
      unfinished_work: [],
      unclaimed_links: [],
      execution_stats: MigrationExecutionStats::empty(),
    }
  }

  // Suspend live reactive listeners during controlled migration recomputation
  controller.reset_scheduler()

  check_fault_opt(options.fault_injector, MigrationFaultPoint::BeforePending)

  let own = match claimed {
    Some(own) => {
      own.go_on(approved_diff_hash, controller.now_ms())
      own
    }
    None =>
      begin_migration_run(
        driver,
        lock_guard,
        previous_manifest.model_hash,
        next_manifest.model_hash,
        approved_diff_hash,
        controller.now_ms(),
      ) catch {
        err =>
          raise normalize_migration_error(err, MigrationPhase::Pending.as_str())
      }
  }
  let run = own.run

  let updated_manifest = declare_migration_compatibility(
    next_manifest,
    previous_manifest,
    validated.final_compatibility,
  )

  let mut current_phase = run.phase
  let mut monotonic_ts = run.updated_at
  let next_ts = fn() -> Int64 {
    let now = controller.now_ms()
    monotonic_ts = if now > monotonic_ts { now } else { monotonic_ts + 1L }
    monotonic_ts
  }

  let stats_tracker = ExecutionStatsTracker::new()
  let mut settled_work : Array[SettledUnfinishedWork] = []
  let mut settled_links : Array[SettledUnclaimedLinks] = []
  let lock_work = async fn(
    tx : &@driver.TransactionConn,
  ) -> Unit raise @driver.DriverError {
    lock_unfinished_work_in_tx(
      tx, pre_catalog, previous_manifest, next_manifest, approved_diff,
    )
    lock_links_in_tx(tx, pre_catalog, previous_manifest, next_manifest)
  }
  let (
    dropped_empty_tables,
    invalidated_async_task_count,
    seeded_sequence_scopes,
  ) = try {
    // Phase 1: pending -> schema-applied (pre-recompute additive DDL guarded by
    // BOTH `_MigrationOpLog_` and live catalog existence checks, outside main tx).
    heartbeat_lock_opt(lock_guard, driver)
    check_fault_opt(options.fault_injector, MigrationFaultPoint::AfterPending)
    validate_takeover_preserve_checks_before_phase1(
      controller,
      validated.schema_plan,
      pre_catalog,
      next_manifest,
      approved_diff,
    )

    apply_pre_recompute_ddl_with_op_log(
      controller.storage(@kernel.Cap::mint()),
      own,
      previous_manifest,
      next_manifest,
      validated.schema_plan,
      next_ts(),
      ignore_unsupported_index_methods=self.ignore_unsupported_index_methods,
    )

    heartbeat_lock_opt(lock_guard, driver)
    check_fault_opt(
      options.fault_injector,
      MigrationFaultPoint::BeforeSchemaApplied,
    )
    if !current_phase.reached(MigrationPhase::SchemaApplied) {
      own.step("pending", async fn(tx, run) -> Unit {
        update_migration_run_phase_in_tx(
          tx,
          run.id,
          MigrationPhase::SchemaApplied,
          MigrationRunStatus::Running,
          next_ts(),
        )
      })
      current_phase = MigrationPhase::SchemaApplied
    }
    heartbeat_lock_opt(lock_guard, driver)
    check_fault_opt(
      options.fault_injector,
      MigrationFaultPoint::AfterSchemaApplied,
    )

    // Determine Phase 2..4 execution mode:
    // - Non-coupled plans with explicit `options.batch_size` (or resuming an in-flight
    //   checkpointed run) run in Keyset batched short-transaction mode (`ReadCommitted`
    //   batches persisting `_MigrationRunState_.checkpoint_json` on every batch).
    // - Coupled plans (destructive deletion audit / DestructiveScope / _isDeleted_ /
    //   Transform / Entity / Relation outputs / retained-table constraint tightening) or
    //   default `options.batch_size == None` keep Phase 2..4 inside a single atomic
    //   `SERIALIZABLE` transaction while still paginating every host scan via Keyset cursors.
    let effective_batch_size = options.batch_size.unwrap_or(
      default_migration_keyset_batch_size,
    )
    let atomic_coupled = has_atomic_rollback_coupling(
      previous_manifest.with_live_managed_indexes(
        controller.storage(@kernel.Cap::mint()),
        pre_catalog,
        ignore_unsupported_index_methods=self.ignore_unsupported_index_methods,
      ),
      next_manifest,
      validated.schema_plan,
      validated.rebuild_plan,
      approved_diff,
      validated.deletion_scope,
      dropped_tables,
      controller.storage(@kernel.Cap::mint()),
    )
    let use_batched_short_tx = !atomic_coupled &&
      (options.batch_size is Some(_) || run.checkpoint_json is Some(_))

    let tx_out = if use_batched_short_tx {
      let (inv_cnt, seeded) = if !current_phase.reached(
          MigrationPhase::ComputationApplied,
        ) {
        let done = run_batched_short_tx_phase2(
          controller,
          driver,
          lock_guard,
          own,
          previous_manifest,
          next_manifest,
          approved_diff,
          validated.schema_plan,
          validated.rebuild_plan,
          options.handlers,
          effective_batch_size,
          options.fault_injector,
          stats_tracker,
          next_ts,
        )
        current_phase = MigrationPhase::ComputationApplied
        done
      } else {
        stats_tracker.mark_batched_short_tx()
        (0L, 0)
      }

      // Phase 3..4 finalization tx: drop empty fact tables, reconcile constraints & indexes,
      // switch `_MigrationManifest_`, and advance durable phase -> `manifest-written`.
      heartbeat_lock_opt(lock_guard, driver)
      let dropped = own.in_transaction(
        async fn(f) {
          @driver.with_transaction(
            @kernel.Cap::mint(),
            driver,
            isolation=@driver.IsolationLevel::Serializable,
            async fn(tx) {
              lock_work(tx)
              f(tx)
            },
          )
        },
        async fn(tx, _) {
          settled_work = settle_unfinished_work_in_tx(
            tx,
            run.id,
            previous_manifest,
            next_manifest,
            approved_diff,
            next_ts(),
          )
          settled_links = settle_links_in_tx(
            tx,
            controller.storage(@kernel.Cap::mint()),
            previous_manifest,
            next_manifest,
            approved_diff,
          )
          let dropped_tbls = settle_schema_in_tx(
            controller.storage(@kernel.Cap::mint()),
            tx,
            previous_manifest,
            approved_diff,
            ignore_unsupported_index_methods=self.ignore_unsupported_index_methods,
          )
          check_fault_opt(
            options.fault_injector,
            MigrationFaultPoint::BeforeConstraintsApplied,
          )
          update_migration_run_phase_in_tx(
            tx,
            run.id,
            MigrationPhase::ConstraintsApplied,
            MigrationRunStatus::Running,
            next_ts(),
          )
          current_phase = MigrationPhase::ConstraintsApplied
          check_fault_opt(
            options.fault_injector,
            MigrationFaultPoint::AfterConstraintsApplied,
          )
          check_fault_opt(
            options.fault_injector,
            MigrationFaultPoint::BeforeManifestWritten,
          )
          let manifest_op_key = "manifest:current:" +
            next_manifest.model_hash +
            ":" +
            approved_diff_hash
          if !is_migration_op_complete_in_tx(tx, run.id, manifest_op_key) {
            ensure_migration_manifest_table_in_tx(tx)
            refuse_references_left_behind_in_tx(
              controller.storage(@kernel.Cap::mint()),
              tx,
              previous_manifest,
              next_manifest,
            )
            save_migration_manifest_in_tx(tx, updated_manifest, next_ts())
            settle_what_discarded_runs_made_in_tx(tx, next_manifest)
            mark_migration_op_complete_in_tx(
              tx,
              run.id,
              manifest_op_key,
              next_ts(),
            )
          }
          update_migration_run_phase_in_tx(
            tx,
            run.id,
            MigrationPhase::ManifestWritten,
            MigrationRunStatus::Running,
            next_ts(),
          )
          current_phase = MigrationPhase::ManifestWritten
          check_fault_opt(
            options.fault_injector,
            MigrationFaultPoint::AfterManifestWrittenInTx,
          )
          dropped_tbls
        },
      )
      (dropped, inv_cnt, seeded)
    } else {
      // Phase 2..4: computation-applied -> constraints-applied -> manifest-written
      // atomically inside a single SERIALIZABLE transaction (with Keyset cursor pagination).
      // The conversion of columns is in it: to the version before, the numbers would be wrong.
      own.in_transaction(
        async fn(f) {
          with_table_evolutions_tx(
            driver,
            previous_manifest,
            validated.schema_plan,
            dropped_tables,
            async fn(tx) {
              lock_work(tx)
              f(tx)
            },
          )
        },
        async fn(tx, _) {
          // The transaction's clock reading for the rows the rebuild inserts.
          let tx_now_ms = controller.now_ms()
          settled_work = settle_unfinished_work_in_tx(
            tx,
            run.id,
            previous_manifest,
            next_manifest,
            approved_diff,
            next_ts(),
          )
          settled_links = settle_links_in_tx(
            tx,
            controller.storage(@kernel.Cap::mint()),
            previous_manifest,
            next_manifest,
            approved_diff,
          )
          // 0. Convert columns, and make tables of SQLite anew for their checks
          apply_table_evolutions_in_tx(
            controller.storage(@kernel.Cap::mint()),
            tx,
            previous_manifest,
            validated.schema_plan,
            introspect_database_catalog_in_tx(tx),
            dropped_tables,
            columns_written_by_plan(
              controller.storage(@kernel.Cap::mint()),
              next_manifest,
              validated.rebuild_plan,
              validated.schema_plan.fact_property_backfills,
            ),
          )

          // 1. Pre-recompute managed constraint cleanup (drop removed/redefined constraints)
          drop_relation_indexes_in_tx(
            tx,
            validated.schema_plan.relation_index_changes,
          )
          apply_pre_recompute_constraint_cleanup_in_tx(
            tx,
            validated.schema_plan,
            dropped_tables~,
          )

          // 2. Backfill declared default values on newly added fact properties
          backfill_new_fact_property_defaults_in_tx(
            controller,
            tx,
            validated.schema_plan.fact_property_backfills,
            options.handlers,
            stats=Some(stats_tracker),
            batch_size=effective_batch_size,
          )

          // 4. Re-verify computation-takeover live counts inside transaction
          assert_computation_takeover_in_tx(
            controller.storage(@kernel.Cap::mint()),
            tx,
            previous_manifest,
            next_manifest,
            approved_diff,
          )

          // 4b. No row where the approved diff says a sequence starts without any
          assert_unseeded_sequence_hosts_empty_in_tx(
            controller, tx, approved_diff,
          )

          // 5. Execute topological recomputation of affected computations with bidirectional deletion audit
          let enforce_audit = MigrationDeletionAudit::new(
            MigrationAuditMode::Enforce,
          )
          let recompute_out = run_migration_recomputations_in_tx(
            controller,
            tx,
            tx_now_ms,
            previous_manifest,
            next_manifest,
            approved_diff,
            validated.rebuild_plan,
            options.handlers,
            audit=Some(enforce_audit),
            stats=Some(stats_tracker),
            batch_size=effective_batch_size,
          )

          // 5b. Bidirectional execution-time deletion audit before commit
          assert_executed_deletions_approved(approved_diff, enforce_audit)

          check_fault_opt(
            options.fault_injector,
            MigrationFaultPoint::BeforeComputationApplied,
          )
          update_migration_run_phase_in_tx(
            tx,
            run.id,
            MigrationPhase::ComputationApplied,
            MigrationRunStatus::Running,
            next_ts(),
          )
          current_phase = MigrationPhase::ComputationApplied
          check_fault_opt(
            options.fault_injector,
            MigrationFaultPoint::AfterComputationApplied,
          )

          // 7. Drop approved empty fact tables, and make the indexes and constraints as declared
          let dropped = settle_schema_in_tx(
            controller.storage(@kernel.Cap::mint()),
            tx,
            previous_manifest,
            approved_diff,
            ignore_unsupported_index_methods=self.ignore_unsupported_index_methods,
          )

          check_fault_opt(
            options.fault_injector,
            MigrationFaultPoint::BeforeConstraintsApplied,
          )
          update_migration_run_phase_in_tx(
            tx,
            run.id,
            MigrationPhase::ConstraintsApplied,
            MigrationRunStatus::Running,
            next_ts(),
          )
          current_phase = MigrationPhase::ConstraintsApplied
          check_fault_opt(
            options.fault_injector,
            MigrationFaultPoint::AfterConstraintsApplied,
          )

          // 9. Atomically switch _MigrationManifest_ (guarded by `_MigrationOpLog_`)
          check_fault_opt(
            options.fault_injector,
            MigrationFaultPoint::BeforeManifestWritten,
          )
          let manifest_op_key = "manifest:current:" +
            next_manifest.model_hash +
            ":" +
            approved_diff_hash
          if !is_migration_op_complete_in_tx(tx, run.id, manifest_op_key) {
            ensure_migration_manifest_table_in_tx(tx)
            refuse_references_left_behind_in_tx(
              controller.storage(@kernel.Cap::mint()),
              tx,
              previous_manifest,
              next_manifest,
            )
            save_migration_manifest_in_tx(tx, updated_manifest, next_ts())
            settle_what_discarded_runs_made_in_tx(tx, next_manifest)
            mark_migration_op_complete_in_tx(
              tx,
              run.id,
              manifest_op_key,
              next_ts(),
            )
          }
          update_migration_run_phase_in_tx(
            tx,
            run.id,
            MigrationPhase::ManifestWritten,
            MigrationRunStatus::Running,
            next_ts(),
          )
          current_phase = MigrationPhase::ManifestWritten
          check_fault_opt(
            options.fault_injector,
            MigrationFaultPoint::AfterManifestWrittenInTx,
          )

          (
            dropped,
            recompute_out.invalidated_async_task_count,
            recompute_out.seeded_sequence_scopes,
          )
        },
      )
    }

    own.model_hash = next_manifest.model_hash

    // Phase 5: main tx has committed (`manifest-written`); finalize `_MigrationRunState_` to `succeeded`.
    heartbeat_lock_opt(lock_guard, driver)
    check_fault_opt(
      options.fault_injector,
      MigrationFaultPoint::AfterManifestWrittenPostCommit,
    )
    own.succeed(next_ts())
    current_phase = MigrationPhase::Succeeded
    tx_out
  } catch {
    err => {
      let norm = normalize_migration_error(err, current_phase.as_str())
      match norm {
        MigrationError::MigrationLockBusy(..) => raise norm
        _ => ()
      }
      own.record_failure(
        next_ts(),
        stored_migration_failure(controller.schema, norm),
      ) catch {
        _ => ()
      }
      raise norm
    }
  }

  // Activate in-memory reactive scheduler AFTER run is finalized as `succeeded`
  // so subsequent writes propagate live and scheduler failure never contradicts committed state.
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
    unfinished_work: settled_work,
    unclaimed_links: settled_links,
    execution_stats: stats_tracker.snapshot(),
  }
}
