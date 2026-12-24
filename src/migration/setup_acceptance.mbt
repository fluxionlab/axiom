///|
/// Hard limit on `accept_model_hashes`: at most the current release and the previous one.
let max_accepted_model_hashes : Int32 = 2

///|
/// Options controlling `MigrationEngine::setup` and `MigrationSetupHook` behavior.
#derive(Eq, Debug)
pub(all) struct SetupMigrationOptions {
  install : Bool
  migrate : Bool
  accept_model_hashes : Array[String]
  require_schema_superset : Bool
}

///|
pub fn SetupMigrationOptions::default() -> SetupMigrationOptions {
  {
    install: false,
    migrate: false,
    accept_model_hashes: [],
    require_schema_superset: true,
  }
}

///|
pub fn SetupMigrationOptions::install() -> SetupMigrationOptions {
  {
    install: true,
    migrate: false,
    accept_model_hashes: [],
    require_schema_superset: true,
  }
}

///|
pub fn SetupMigrationOptions::attach(
  accept_model_hashes~ : Array[String] = [],
  require_schema_superset~ : Bool = true,
) -> SetupMigrationOptions {
  {
    install: false,
    migrate: false,
    accept_model_hashes,
    require_schema_superset,
  }
}

///|
pub fn SetupMigrationOptions::new(
  install~ : Bool = false,
  migrate~ : Bool = false,
  accept_model_hashes~ : Array[String] = [],
  require_schema_superset~ : Bool = true,
) -> SetupMigrationOptions {
  { install, migrate, accept_model_hashes, require_schema_superset, }
}

///|
/// Validated and normalized setup acceptance settings.
#derive(Eq, Debug)
pub(all) struct SetupAcceptance {
  accept_model_hashes : Array[String]
  require_schema_superset : Bool
}

///|
/// Structured outcome returned by `MigrationEngine::setup`.
#derive(Eq, Debug)
pub(all) struct SetupOutcome {
  mode : SetupManifestMode?
  installed : Bool
  model_hash : String
  database_model_hash : String
}

///|
/// Validates `SetupMigrationOptions`, rejecting >2 hashes, empty/duplicate hashes,
/// and conflicting combinations (`accept_model_hashes` with `install` or `migrate`).
fn resolve_setup_acceptance(
  options : SetupMigrationOptions,
) -> SetupAcceptance raise MigrationError {
  if options.install && options.migrate {
    raise MigrationError::InvalidSetupOptions(
      message="setup(): install and migrate cannot be combined in the same call",
    )
  }
  if options.accept_model_hashes.length() > max_accepted_model_hashes {
    raise MigrationError::InvalidSetupOptions(
      message="setup(): accept_model_hashes accepts at most " +
        max_accepted_model_hashes.to_string() +
        " hashes (current release and previous release); got " +
        options.accept_model_hashes.length().to_string(),
    )
  }
  let seen : Map[String, Bool] = Map([])
  for h in options.accept_model_hashes {
    if h.length() == 0 {
      raise MigrationError::InvalidSetupOptions(
        message="setup(): accept_model_hashes entries must be non-empty strings",
      )
    }
    if seen.contains(h) {
      raise MigrationError::InvalidSetupOptions(
        message="setup(): accept_model_hashes contains duplicate hash '" +
          h +
          "'",
      )
    }
    seen.set(h, true)
  }
  if options.accept_model_hashes.length() > 0 {
    if options.install {
      raise MigrationError::InvalidSetupOptions(
        message="setup(): accept_model_hashes cannot be combined with install=true; install creates a fresh manifest and has no stored model to accept",
      )
    }
    if options.migrate {
      raise MigrationError::InvalidSetupOptions(
        message="setup(): accept_model_hashes cannot be combined with migrate=true; accept_model_hashes applies only to attaching without migration",
      )
    }
  }
  {
    accept_model_hashes: options.accept_model_hashes.copy(),
    require_schema_superset: options.require_schema_superset,
  }
}

///|
/// Single authoritative attach acceptance decision:
/// 1. `Exact` when stored `model_hash == declared_model_hash`
/// 2. `DeclaredCompatible` when stored `compatible_from` contains `declared_model_hash`
/// 3. `Accepted` when `accept_model_hashes` contains stored `model_hash`
/// Otherwise raises `MigrationError::ManifestMismatch`.
fn resolve_manifest_mode(
  database_manifest : MigrationManifest,
  declared_model_hash : String,
  accept_model_hashes : Array[String],
) -> SetupManifestMode raise MigrationError {
  if database_manifest.model_hash == declared_model_hash {
    return SetupManifestMode::Exact
  }
  match database_manifest.compatible_from {
    Some(cf) =>
      if cf.contains(declared_model_hash) {
        return SetupManifestMode::DeclaredCompatible
      }
    None => ()
  }
  if accept_model_hashes.contains(database_manifest.model_hash) {
    return SetupManifestMode::Accepted
  }
  let reasons = match database_manifest.compatibility {
    Some(comp) if !comp.compatible => comp.reasons.copy()
    _ => []
  }
  let mut msg = "Model manifest mismatch (database modelHash=" +
    database_manifest.model_hash +
    ", declared modelHash=" +
    declared_model_hash +
    "). Call generate_migration_diff(), review it, then call migrate(approved_diff)."
  match database_manifest.compatible_from {
    Some(cf) => msg = msg + " compatibleFrom=[" + cf.join(", ") + "]."
    None => ()
  }
  if accept_model_hashes.length() > 0 {
    msg = msg + " acceptModelHashes=[" + accept_model_hashes.join(", ") + "]."
  }
  if reasons.length() > 0 {
    msg = msg + " Incompatibility reasons: " + reasons.join("; ") + "."
  }
  raise MigrationError::ManifestMismatch(
    database_model_hash=database_manifest.model_hash,
    declared_model_hash~,
    compatible_from=database_manifest.compatible_from,
    accept_model_hashes=accept_model_hashes.copy(),
    incompatibility_reasons=reasons,
    message=msg,
  )
}

///|
/// Attaches single-hop, non-chaining read-compatibility metadata to `next_manifest`.
/// When `previous_manifest.model_hash == next_manifest.model_hash` (e.g. pure constraint
/// reconciliation with unchanged model), preserves the existing declaration.
pub fn declare_migration_compatibility(
  next_manifest : MigrationManifest,
  previous_manifest : MigrationManifest,
  compatibility : MigrationCompatibility,
) -> MigrationManifest {
  if previous_manifest.model_hash == next_manifest.model_hash {
    return {
      ..next_manifest,
      compatible_from: previous_manifest.compatible_from,
      compatibility: previous_manifest.compatibility,
    }
  }
  let cf : Array[String] = if compatibility.compatible {
    [previous_manifest.model_hash]
  } else {
    []
  }
  {
    ..next_manifest,
    compatible_from: Some(cf),
    compatibility: Some(compatibility),
  }
}

///|
/// Logical model superset check between `declared_manifest` (the code starting up)
/// and `database_manifest` (the schema persisted in the database). Detects removed records,
/// removed attributes, physical table/layout moves, computed attribute physical path moves,
/// and column type changes.
fn find_model_superset_violations(
  declared_manifest : MigrationManifest,
  database_manifest : MigrationManifest,
) -> Array[SchemaSupersetViolation] {
  let violations : Array[SchemaSupersetViolation] = []
  let db_records : Map[String, StorageRecordManifest] = Map([])
  for r in database_manifest.storage.records {
    db_records.set(r.record_name, r)
  }
  for rec in declared_manifest.storage.records {
    if rec.is_synthetic {
      continue
    }
    match db_records.get(rec.record_name) {
      None =>
        violations.push(
          SchemaSupersetViolation::model_difference(
            rec.record_name,
            "removed-record",
            "declared record '" +
            rec.record_name +
            "' is absent from the database model",
            declared_physical_path=rec.table_name,
            database_physical_path=None,
          ),
        )
      Some(db_rec) => {
        if rec.table_name != db_rec.table_name {
          violations.push(
            SchemaSupersetViolation::model_difference(
              rec.record_name,
              "physical-path-move",
              "record '" +
              rec.record_name +
              "' is stored in a different physical table in the database model",
              declared_physical_path=rec.table_name,
              database_physical_path=db_rec.table_name,
            ),
          )
        }
        if rec.layout_kind != db_rec.layout_kind ||
          rec.layout_signature != db_rec.layout_signature {
          violations.push(
            SchemaSupersetViolation::model_difference(
              rec.record_name,
              "physical-path-move",
              "relation '" +
              rec.record_name +
              "' changed physical layout in the database model",
              declared_physical_path=rec.layout_signature,
              database_physical_path=db_rec.layout_signature,
            ),
          )
        }
        let db_attrs : Map[String, StorageAttributeManifest] = Map([])
        for a in db_rec.attributes {
          db_attrs.set(a.name, a)
        }
        for attr in rec.attributes {
          let lpath = rec.record_name + "." + attr.name
          let decl_phys = attr.table_name + "." + attr.column_name
          match db_attrs.get(attr.name) {
            None =>
              violations.push(
                SchemaSupersetViolation::model_difference(
                  lpath,
                  "removed-property",
                  "declared attribute '" +
                  lpath +
                  "' is absent from the database model",
                  declared_physical_path=Some(decl_phys),
                  database_physical_path=None,
                ),
              )
            Some(db_attr) => {
              let db_phys = db_attr.table_name + "." + db_attr.column_name
              if decl_phys != db_phys {
                let change_kind = if attr.computed {
                  "computed-physical-path-move"
                } else {
                  "physical-path-move"
                }
                let reason = if attr.computed {
                  "computed attribute '" +
                  lpath +
                  "' moved to a different physical column in the database model; current code would read a stale column"
                } else {
                  "attribute '" +
                  lpath +
                  "' moved to a different physical column in the database model"
                }
                violations.push(
                  SchemaSupersetViolation::model_difference(
                    lpath,
                    change_kind,
                    reason,
                    declared_physical_path=Some(decl_phys),
                    database_physical_path=Some(db_phys),
                  ),
                )
              } else if attr.sqlite_type != db_attr.sqlite_type ||
                attr.postgres_type != db_attr.postgres_type ||
                attr.logical_kind != db_attr.logical_kind {
                violations.push(
                  SchemaSupersetViolation::model_difference(
                    lpath,
                    "column-type-change",
                    "attribute '" +
                    lpath +
                    "' changed declared column type in the database model (declared sqlite=" +
                    attr.sqlite_type +
                    "/pg=" +
                    attr.postgres_type +
                    ", database sqlite=" +
                    db_attr.sqlite_type +
                    "/pg=" +
                    db_attr.postgres_type +
                    ")",
                    declared_physical_path=Some(decl_phys),
                    database_physical_path=Some(db_phys),
                  ),
                )
              }
            }
          }
        }
      }
    }
  }
  violations
}

///|
fn resolve_column_map_for_constraint(
  table_map : @storage.EntityToTableMap,
  spec : @storage.ManagedConstraintSpec,
) -> Map[String, @storage.ColumnMapping] {
  match table_map.get_entity(spec.record_name) {
    Some(m) => m.column_by_property
    None =>
      match table_map.get_relation(spec.record_name) {
        Some(r) => r.column_by_property
        None => {
          // Fallback: search by physical table name
          let mut found : Map[String, @storage.ColumnMapping] = Map([])
          table_map.entities.each(fn(_k, m) {
            if m.table_name == spec.table_name {
              found = m.column_by_property
            }
          })
          table_map.relations.each(fn(_k, r) {
            match r.layout {
              @storage.RelationLayout::JoinTable(table_name~, ..) if table_name ==
                spec.table_name => found = r.column_by_property
              _ => ()
            }
          })
          found
        }
      }
  }
}

///|
fn resolve_column_map_for_managed_index(
  table_map : @storage.EntityToTableMap,
  spec : @storage.ManagedIndexSpec,
) -> Map[String, @storage.ColumnMapping] {
  match table_map.get_entity(spec.record_name) {
    Some(m) => m.column_by_property
    None =>
      match table_map.get_relation(spec.record_name) {
        Some(r) => r.column_by_property
        None => {
          let mut found : Map[String, @storage.ColumnMapping] = Map([])
          table_map.entities.each(fn(_k, m) {
            if m.table_name == spec.table_name {
              found = m.column_by_property
            }
          })
          table_map.relations.each(fn(_k, r) {
            match r.layout {
              @storage.RelationLayout::JoinTable(table_name~, ..) if table_name ==
                spec.table_name => found = r.column_by_property
              _ => ()
            }
          })
          found
        }
      }
  }
}

///|
/// Collects all structural (non-secondary) index keys `(table_name + "\0" + physical_name)`
/// generated automatically by `ERStorage` for FK columns, 1:1 unique endpoints, join tables,
/// and managed constraints, so secondary index reconciliation never misclassifies them.
fn collect_structural_index_keys(
  storage : @storage.ERStorage,
) -> Map[String, Bool] {
  let out : Map[String, Bool] = Map([])
  storage.table_map(@kernel.Cap::mint()).entities.each(fn(_k, m) {
    for pair in m.unique_indexes {
      let safe_name = ddl_bounded_index_name(
        storage.schema_dialect,
        "uq",
        pair.0,
      )
      out.set(m.table_name + "\u0000" + safe_name, true)
    }
    for pair in m.fk_indexes {
      let safe_name = ddl_bounded_index_name(
        storage.schema_dialect,
        "idx",
        pair.0,
      )
      out.set(m.table_name + "\u0000" + safe_name, true)
    }
  })
  storage.table_map(@kernel.Cap::mint()).relations.each(fn(_k, r) {
    match r.layout {
      @storage.RelationLayout::JoinTable(table_name~, ..) => {
        let src_unique = r.cardinality == @core.Cardinality::OneToOne ||
          r.cardinality == @core.Cardinality::ManyToOne
        let tgt_unique = r.cardinality == @core.Cardinality::OneToOne ||
          r.cardinality == @core.Cardinality::OneToMany
        let src_idx = ddl_bounded_index_name(
          storage.schema_dialect,
          if src_unique {
            "uq"
          } else {
            "idx"
          },
          table_name + "_src_idx",
        )
        let tgt_idx = ddl_bounded_index_name(
          storage.schema_dialect,
          if tgt_unique {
            "uq"
          } else {
            "idx"
          },
          table_name + "_tgt_idx",
        )
        out.set(table_name + "\u0000" + src_idx, true)
        out.set(table_name + "\u0000" + tgt_idx, true)
      }
      @storage.RelationLayout::InlineForeignKey(..) => ()
    }
  })
  for mc in storage.table_map(@kernel.Cap::mint()).managed_constraints() {
    if mc.object_type == @storage.ManagedConstraintObjectType::Index {
      out.set(mc.table_name + "\u0000" + mc.physical_name, true)
    }
  }
  out
}

///|
fn is_managed_secondary_index_name(index_name : String) -> Bool {
  index_name.has_prefix("idx_inf_") ||
  index_name.has_prefix("idx_kp_") ||
  index_name.has_prefix("idx_")
}

///|
fn make_managed_index_violation(
  change_kind : String,
  table_name : String,
  physical_name : String,
  logical_path : String,
  reason : String,
  record_name~ : String? = None,
) -> SchemaSupersetViolation {
  {
    kind: SchemaSupersetViolationKind::ModelDifference,
    table_name: Some(table_name),
    column_name: None,
    logical_path: Some(logical_path),
    record_names: [],
    declared_type: None,
    expected_type: None,
    actual_type: None,
    change_kind: Some(change_kind),
    declared_physical_path: Some(table_name + "." + physical_name),
    database_physical_path: Some(table_name + "." + physical_name),
    constraint_status: None,
    constraint_kind: None,
    physical_name: Some(physical_name),
    constraint_name: None,
    record_name,
    reason,
  }
}

///|
/// Reconciles declared v2 managed secondary indexes (`Explicit`, Pass 5 `Inferred`, and
/// `KeyedProjection`) against the live catalog:
/// - Every declared secondary index must exist and match unique flag, index method, columns, and WHERE clause;
/// - Extra NON-UNIQUE secondary indexes on live tables are allowed (N-1 rolling upgrade compatibility);
/// - Extra UNIQUE managed secondary indexes (`idx_kp_*` / unique `idx_*`) on live tables are rejected.
fn find_managed_index_reconciliation_violations(
  storage : @storage.ERStorage,
  catalog : DatabaseCatalog,
  ignore_unsupported_index_methods~ : Bool = false,
) -> Array[SchemaSupersetViolation] raise MigrationError {
  let violations : Array[SchemaSupersetViolation] = []
  let declared_specs = storage.table_map(@kernel.Cap::mint()).managed_indexes()
  let declared_keys : Map[String, Bool] = Map([])
  let eff_ignore = ignore_unsupported_index_methods ||
    storage.ignore_unsupported_index_methods

  for spec in declared_specs {
    if @storage.should_skip_managed_index(storage.dialect, spec, eff_ignore) {
      continue
    }
    let key = spec.table_name + "\u0000" + spec.physical_name
    declared_keys.set(key, true)
    let lpath = spec.record_name + "." + spec.index_name
    match catalog.tables.get(spec.table_name) {
      None =>
        violations.push(
          make_managed_index_violation(
            "missing-managed-index",
            spec.table_name,
            spec.physical_name,
            lpath,
            "table '" +
            spec.table_name +
            "' is missing for declared secondary index '" +
            spec.physical_name +
            "'",
            record_name=Some(spec.record_name),
          ),
        )
      Some(tbl) =>
        match tbl.indexes.get(spec.physical_name) {
          None =>
            violations.push(
              make_managed_index_violation(
                "missing-managed-index",
                spec.table_name,
                spec.physical_name,
                lpath,
                "declared secondary index '" +
                spec.physical_name +
                "' is missing from table '" +
                spec.table_name +
                "'",
                record_name=Some(spec.record_name),
              ),
            )
          Some(actual_idx) => {
            let col_map = resolve_column_map_for_managed_index(
              storage.table_map(@kernel.Cap::mint()),
              spec,
            )
            if !catalog_secondary_index_matches_spec(
                storage.schema_dialect,
                spec,
                col_map,
                actual_idx,
              ) {
              violations.push(
                make_managed_index_violation(
                  "different-managed-index",
                  spec.table_name,
                  spec.physical_name,
                  lpath,
                  "live secondary index '" +
                  spec.physical_name +
                  "' on '" +
                  spec.table_name +
                  "' has definition '" +
                  actual_idx.definition +
                  "' which differs from declared ManagedIndexSpec",
                  record_name=Some(spec.record_name),
                ),
              )
            }
          }
        }
    }
  }

  // Detect extra UNIQUE managed secondary indexes on tables used by the declared model
  // (extra non-unique secondary indexes remain allowed for N-1 rolling compatibility).
  let structural_keys = collect_structural_index_keys(storage)
  let declared_tables : Array[String] = []
  storage.table_map(@kernel.Cap::mint()).entities.each(fn(_k, m) {
    if !declared_tables.contains(m.table_name) {
      declared_tables.push(m.table_name)
    }
  })
  storage.table_map(@kernel.Cap::mint()).relations.each(fn(_k, r) {
    match r.layout {
      @storage.RelationLayout::JoinTable(table_name~, ..) =>
        if !declared_tables.contains(table_name) {
          declared_tables.push(table_name)
        }
      @storage.RelationLayout::InlineForeignKey(..) => ()
    }
  })
  declared_tables.sort()

  for tname in declared_tables {
    match catalog.tables.get(tname) {
      None => ()
      Some(tbl) => {
        let idx_names : Array[String] = []
        tbl.indexes.each(fn(k, _v) { idx_names.push(k) })
        idx_names.sort()
        for iname in idx_names {
          match tbl.indexes.get(iname) {
            Some(idx) if idx.is_unique && is_managed_secondary_index_name(iname) => {
              let key = tname + "\u0000" + iname
              if !declared_keys.contains(key) && !structural_keys.contains(key) {
                violations.push(
                  make_managed_index_violation(
                    "extra-unique-managed-index",
                    tname,
                    iname,
                    tname + "." + iname,
                    "extra unique secondary index '" +
                    iname +
                    "' on '" +
                    tname +
                    "' is present in live database but not declared by current code",
                  ),
                )
              }
            }
            _ => ()
          }
        }
      }
    }
  }
  violations
}

///|
/// Reconciles declared framework-managed constraints (`Unique`, `PartialUnique`,
/// `EntityIdentity`, `NonNull`) against the live database catalog for all physical tables
/// referenced by `storage`. Reports `Missing`, `Different`, and `Extra` managed objects.
fn find_constraint_reconciliation_violations(
  storage : @storage.ERStorage,
  catalog : DatabaseCatalog,
) -> Array[SchemaSupersetViolation] raise MigrationError {
  let violations : Array[SchemaSupersetViolation] = []
  let declared_specs = storage
    .table_map(@kernel.Cap::mint())
    .managed_constraints()
  let declared_index_keys : Map[String, Bool] = Map([])
  let declared_check_keys : Map[String, Bool] = Map([])

  for spec in declared_specs {
    let key = spec.table_name + "\u0000" + spec.physical_name
    match spec.object_type {
      @storage.ManagedConstraintObjectType::Index => {
        declared_index_keys.set(key, true)
        match catalog.tables.get(spec.table_name) {
          None =>
            violations.push(
              SchemaSupersetViolation::constraint_mismatch(
                ConstraintMismatchStatus::Missing,
                spec.kind,
                spec.table_name,
                spec.physical_name,
                "table '" + spec.table_name + "' is missing from live catalog",
                constraint_name=Some(spec.constraint_name),
                record_name=Some(spec.record_name),
              ),
            )
          Some(tbl) =>
            match tbl.indexes.get(spec.physical_name) {
              None =>
                violations.push(
                  SchemaSupersetViolation::constraint_mismatch(
                    ConstraintMismatchStatus::Missing,
                    spec.kind,
                    spec.table_name,
                    spec.physical_name,
                    "declared managed index '" +
                    spec.physical_name +
                    "' is missing from table '" +
                    spec.table_name +
                    "'",
                    constraint_name=Some(spec.constraint_name),
                    record_name=Some(spec.record_name),
                  ),
                )
              Some(actual_idx) => {
                let col_map = resolve_column_map_for_constraint(
                  storage.table_map(@kernel.Cap::mint()),
                  spec,
                )
                if !catalog_index_matches_spec(
                    storage.schema_dialect,
                    spec,
                    col_map,
                    actual_idx,
                  ) {
                  violations.push(
                    SchemaSupersetViolation::constraint_mismatch(
                      ConstraintMismatchStatus::Different,
                      spec.kind,
                      spec.table_name,
                      spec.physical_name,
                      "live index '" +
                      spec.physical_name +
                      "' on '" +
                      spec.table_name +
                      "' has definition '" +
                      actual_idx.definition +
                      "' which differs from the declared constraint",
                      constraint_name=Some(spec.constraint_name),
                      record_name=Some(spec.record_name),
                    ),
                  )
                }
              }
            }
        }
      }
      @storage.ManagedConstraintObjectType::Check => {
        declared_check_keys.set(key, true)
        match catalog.tables.get(spec.table_name) {
          None =>
            violations.push(
              SchemaSupersetViolation::constraint_mismatch(
                ConstraintMismatchStatus::Missing,
                spec.kind,
                spec.table_name,
                spec.physical_name,
                "table '" + spec.table_name + "' is missing from live catalog",
                constraint_name=Some(spec.constraint_name),
                record_name=Some(spec.record_name),
              ),
            )
          Some(tbl) =>
            match tbl.checks.get(spec.physical_name) {
              None =>
                violations.push(
                  SchemaSupersetViolation::constraint_mismatch(
                    ConstraintMismatchStatus::Missing,
                    spec.kind,
                    spec.table_name,
                    spec.physical_name,
                    "declared managed CHECK constraint '" +
                    spec.physical_name +
                    "' is missing from table '" +
                    spec.table_name +
                    "'",
                    constraint_name=Some(spec.constraint_name),
                    record_name=Some(spec.record_name),
                  ),
                )
              Some(actual_chk) => {
                let col_map = resolve_column_map_for_constraint(
                  storage.table_map(@kernel.Cap::mint()),
                  spec,
                )
                if !catalog_check_matches_spec(
                    storage.schema_dialect,
                    spec,
                    col_map,
                    actual_chk,
                  ) {
                  violations.push(
                    SchemaSupersetViolation::constraint_mismatch(
                      ConstraintMismatchStatus::Different,
                      spec.kind,
                      spec.table_name,
                      spec.physical_name,
                      "live CHECK constraint '" +
                      spec.physical_name +
                      "' on '" +
                      spec.table_name +
                      "' has definition '" +
                      actual_chk.definition +
                      "' which differs from declared CHECK constraint",
                      constraint_name=Some(spec.constraint_name),
                      record_name=Some(spec.record_name),
                    ),
                  )
                }
              }
            }
        }
      }
    }
  }

  // Detect extra managed constraints installed on tables used by the declared model
  let declared_tables : Array[String] = []
  storage.table_map(@kernel.Cap::mint()).entities.each(fn(_k, m) {
    if !declared_tables.contains(m.table_name) {
      declared_tables.push(m.table_name)
    }
  })
  storage.table_map(@kernel.Cap::mint()).relations.each(fn(_k, r) {
    match r.layout {
      @storage.RelationLayout::JoinTable(table_name~, ..) =>
        if !declared_tables.contains(table_name) {
          declared_tables.push(table_name)
        }
      @storage.RelationLayout::InlineForeignKey(..) => ()
    }
  })
  declared_tables.sort()

  for tname in declared_tables {
    match catalog.tables.get(tname) {
      None => ()
      Some(tbl) => {
        let idx_names : Array[String] = []
        tbl.indexes.each(fn(k, _v) { idx_names.push(k) })
        idx_names.sort()
        for iname in idx_names {
          match tbl.indexes.get(iname) {
            Some(idx) =>
              match
                classify_managed_index_name(
                  iname,
                  idx.definition,
                  catalog.dialect,
                ) {
                Some(kind) => {
                  let key = tname + "\u0000" + iname
                  if !declared_index_keys.contains(key) {
                    violations.push(
                      SchemaSupersetViolation::constraint_mismatch(
                        ConstraintMismatchStatus::Extra,
                        kind,
                        tname,
                        iname,
                        "extra managed index '" +
                        iname +
                        "' on '" +
                        tname +
                        "' is present in live database but not declared by current code",
                      ),
                    )
                  }
                }
                None => ()
              }
            None => ()
          }
        }
        let chk_names : Array[String] = []
        tbl.checks.each(fn(k, _v) { chk_names.push(k) })
        chk_names.sort()
        for cname in chk_names {
          match classify_managed_check_name(cname) {
            Some(chk_kind) => {
              let key = tname + "\u0000" + cname
              if !declared_check_keys.contains(key) {
                violations.push(
                  SchemaSupersetViolation::constraint_mismatch(
                    ConstraintMismatchStatus::Extra,
                    chk_kind,
                    tname,
                    cname,
                    "extra managed CHECK constraint '" +
                    cname +
                    "' on '" +
                    tname +
                    "' is present in live database but not declared by current code",
                  ),
                )
              }
            }
            None => ()
          }
        }
      }
    }
  }
  violations
}

///|
/// Performs live database catalog superset verification against `declared_manifest`
/// across tables, columns, dialect-normalized column types (SQLite canonical text /
/// PostgreSQL `to_regtype` vs `udt_name`), framework-internal tables, and managed constraints.
async fn find_catalog_superset_violations(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
  declared_manifest : MigrationManifest,
  ignore_unsupported_index_methods~ : Bool = false,
) -> Array[SchemaSupersetViolation] raise MigrationError {
  let catalog = introspect_database_catalog(driver)
  let violations : Array[SchemaSupersetViolation] = []
  let pg_type_cache : Map[String, String] = Map([])

  // 1. Verify framework-internal tables required by ERStorage, Controller & declared v2 ports
  let required_internal_tables : Array[String] = [
    @storage.real_dictionary_table_name, @storage.dispatch_idempotency_table_name,
  ]
  if declared_manifest.outboxes.length() > 0 ||
    declared_manifest.external_processes.length() > 0 {
    required_internal_tables.push(@async_computations.outbox_table_name)
  }
  if declared_manifest.scheduled_triggers.length() > 0 ||
    declared_manifest.external_processes.length() > 0 {
    required_internal_tables.push(
      @async_computations.scheduled_trigger_table_name,
    )
  }
  for internal_tbl in required_internal_tables {
    if !catalog.tables.contains(internal_tbl) {
      violations.push(SchemaSupersetViolation::missing_table(internal_tbl, []))
    }
  }

  // 2. Verify all declared physical tables, columns, and column types
  for tbl in declared_manifest.storage.tables {
    match catalog.tables.get(tbl.table_name) {
      None =>
        violations.push(
          SchemaSupersetViolation::missing_table(
            tbl.table_name,
            tbl.record_names.copy(),
          ),
        )
      Some(cat_tbl) =>
        for col in tbl.columns {
          let decl_type = match driver.dialect() {
            @driver.Dialect::Sqlite => col.sqlite_type
            @driver.Dialect::Postgres => col.postgres_type
          }
          let logical_path = if tbl.record_names.length() == 1 {
            Some(tbl.record_names[0] + "." + col.property_name)
          } else {
            Some(tbl.table_name + "." + col.property_name)
          }
          match cat_tbl.columns.get(col.column_name) {
            None =>
              violations.push(
                SchemaSupersetViolation::missing_column(
                  tbl.table_name,
                  col.column_name,
                  logical_path~,
                  declared_type=Some(decl_type),
                ),
              )
            Some(cat_col) => {
              let expected_type = match driver.dialect() {
                @driver.Dialect::Sqlite =>
                  canonical_sqlite_column_type(decl_type)
                @driver.Dialect::Postgres =>
                  match pg_type_cache.get(decl_type) {
                    Some(cached) => cached
                    None => {
                      let resolved = resolve_pg_regtype(driver, decl_type)
                      pg_type_cache.set(decl_type, resolved)
                      resolved
                    }
                  }
              }
              if cat_col.normalized_type != expected_type {
                violations.push(
                  SchemaSupersetViolation::incompatible_column_type(
                    tbl.table_name,
                    col.column_name,
                    decl_type,
                    expected_type,
                    cat_col.normalized_type,
                    logical_path~,
                  ),
                )
              }
            }
          }
        }
    }
  }

  // A column whose type is another one is told of above
  violations.append(text_collation_violations(storage, catalog))

  // 3. Reconcile managed constraints against live catalog
  let constraint_violations = find_constraint_reconciliation_violations(
    storage, catalog,
  )
  for v in constraint_violations {
    violations.push(v)
  }

  // 4. Reconcile managed secondary indexes against live catalog
  let idx_violations = find_managed_index_reconciliation_violations(
    storage,
    catalog,
    ignore_unsupported_index_methods~,
  )
  for v in idx_violations {
    violations.push(v)
  }
  violations
}

///|
fn format_superset_error_message(
  violations : Array[SchemaSupersetViolation],
  declared_model_hash : String,
  accepted_model_hash : String,
  manifest_mode : SetupManifestMode,
) -> String {
  let reasons = violations.map(fn(v) { v.reason })
  "Database schema is not a superset of the declared model (declared=" +
  declared_model_hash +
  ", database=" +
  accepted_model_hash +
  ", manifestMode=" +
  manifest_mode.as_str() +
  ", violations=" +
  violations.length().to_string() +
  "): " +
  reasons.join("; ") +
  text_collation_remedy(violations)
}

///|
/// High-level schema migration and setup acceptance coordinator.
pub struct MigrationEngine {
  priv function_versions : Map[String, String]
  priv ignore_unsupported_index_methods : Bool
}

///|
pub fn MigrationEngine::new(
  function_versions~ : Map[String, String] = Map([]),
  ignore_unsupported_index_methods~ : Bool = false,
) -> MigrationEngine {
  {
    function_versions: function_versions.copy(),
    ignore_unsupported_index_methods,
  }
}

///|
/// Builds the canonical `MigrationManifest` for `schema` using this engine's configured
/// per-computation function versions.
pub fn MigrationEngine::build_manifest(
  self : MigrationEngine,
  schema : @core.Schema,
) -> MigrationManifest {
  build_migration_manifest(schema, function_versions=self.function_versions)
}

///|
/// Records the current schema's `_MigrationManifest_` baseline on an already-initialized
/// database after verifying the live catalog satisfies the declared schema superset.
pub async fn MigrationEngine::create_migration_baseline(
  self : MigrationEngine,
  controller : @runtime.Controller,
) -> MigrationManifest raise MigrationError {
  self.run_create_baseline(controller) catch {
    err => raise whole_migration_error(err)
  }
}

///|
async fn MigrationEngine::run_create_baseline(
  self : MigrationEngine,
  controller : @runtime.Controller,
) -> MigrationManifest raise MigrationError {
  require_distinct_physical_names(controller.storage(@kernel.Cap::mint()))
  let declared = self.build_manifest(controller.schema)
  let catalog_violations = find_catalog_superset_violations(
    controller.storage(@kernel.Cap::mint()),
    controller.driver(@kernel.Cap::mint()),
    declared,
    ignore_unsupported_index_methods=self.ignore_unsupported_index_methods,
  )
  if catalog_violations.length() > 0 {
    raise MigrationError::SchemaSuperset(
      declared_model_hash=declared.model_hash,
      accepted_model_hash="",
      manifest_mode=SetupManifestMode::Exact,
      violations=catalog_violations,
      message=format_superset_error_message(
        catalog_violations,
        declared.model_hash,
        "<no-manifest>",
        SetupManifestMode::Exact,
      ),
    )
  }
  save_migration_manifest(
    controller.driver(@kernel.Cap::mint()),
    declared,
    controller.now_ms(),
  )
  declared
}

///|
async fn ensure_v2_port_system_tables(
  schema : @core.Schema,
  schema_dialect : @storage.SchemaDialect,
  driver : &@driver.DatabaseDriver,
) -> Unit raise MigrationError {
  if schema_needs_outbox_table(schema) {
    for sql in @async_computations.outbox_setup_statements(schema_dialect) {
      let _ = driver.execute(sql, []) catch {
        err => raise MigrationError::Driver(err)
      }
    }
  }
  if schema_needs_scheduled_trigger_table(schema) {
    for
      sql in @async_computations.scheduled_trigger_setup_statements(
        schema_dialect,
      ) {
      let _ = driver.execute(sql, []) catch {
        err => raise MigrationError::Driver(err)
      }
    }
  }
}

///|
fn[T] refuse_install_over(
  stored : MigrationManifest,
  declared : MigrationManifest,
) -> T raise MigrationError {
  let _ = resolve_manifest_mode(stored, declared.model_hash, [])
  // A model declared to be compatible with the one that is there is no reason to replace that.
  raise MigrationError::InvalidSetupOptions(
    message="install=true cannot overwrite an existing manifest with a different modelHash",
  )
}

///|
/// Writes down that `declared` is what the database has now, unless another model has been
/// installed since it was looked at: on PostgreSQL nothing keeps that from happening.
async fn save_installed_manifest(
  driver : &@driver.DatabaseDriver,
  declared : MigrationManifest,
  now_ms : Int64,
) -> Unit raise MigrationError {
  @driver.with_connection_held(@kernel.Cap::mint(), driver, async fn(held) {
    if load_migration_manifest(held) is Some(stored) &&
      stored.model_hash != declared.model_hash {
      refuse_install_over(stored, declared)
    }
    save_migration_manifest(held, declared, now_ms)
  }) catch {
    err => raise normalize_migration_error(err, "controller_setup")
  }
}

///|
async fn MigrationEngine::run_install(
  self : MigrationEngine,
  controller : @runtime.Controller,
  driver : &@driver.DatabaseDriver,
  declared : MigrationManifest,
) -> SetupOutcome raise MigrationError {
  controller.setup_on(
    @kernel.Cap::mint(),
    driver,
    @runtime.SetupMode::Install,
    ignore_unsupported_index_methods=self.ignore_unsupported_index_methods,
  ) catch {
    err if connection_busy(err) is Some(_) => raise MigrationError::Runtime(err)
    err =>
      raise MigrationError::InstallFailed(
        phase="controller_setup",
        message="Fresh install failed before _MigrationManifest_ was committed (" +
          @debug.to_string(err) +
          "). Fix the underlying error and re-run setup with install=true (do not switch to attach mode).",
      )
  }
  ensure_v2_port_system_tables(
    controller.schema,
    controller.storage(@kernel.Cap::mint()).schema_dialect,
    driver,
  )
  save_installed_manifest(driver, declared, controller.now_ms())
  {
    mode: None,
    installed: true,
    model_hash: declared.model_hash,
    database_model_hash: declared.model_hash,
  }
}

///|
/// Executes manifest-aware `setup` (install or attach) with full compatibility acceptance
/// and dual-layer (logical model + live database catalog) schema superset verification.
pub async fn MigrationEngine::setup(
  self : MigrationEngine,
  controller : @runtime.Controller,
  options~ : SetupMigrationOptions = SetupMigrationOptions::default(),
) -> SetupOutcome raise MigrationError {
  self.run_setup(controller, options) catch {
    err => raise whole_migration_error(err)
  }
}

///|
async fn MigrationEngine::run_setup(
  self : MigrationEngine,
  controller : @runtime.Controller,
  options : SetupMigrationOptions,
) -> SetupOutcome raise MigrationError {
  let acceptance = resolve_setup_acceptance(options)
  require_distinct_physical_names(controller.storage(@kernel.Cap::mint()))
  let declared = self.build_manifest(controller.schema)
  let driver = controller.driver(@kernel.Cap::mint())
  // First without taking the connection: a database that is only attached to is not written, and
  // to take the connection is to begin a transaction that could write.
  if self.attach_or_refuse(controller, driver, declared, options, acceptance)
    is Some(outcome) {
    return outcome
  }
  // From here until the manifest is written the connection is kept: of two models installed at the
  // same time, the second finds the first there, and makes no table.
  @driver.with_connection_held(@kernel.Cap::mint(), driver, async fn(held) {
    if held.dialect() is Sqlite &&
      self.attach_or_refuse(controller, held, declared, options, acceptance)
      is Some(outcome) {
      return outcome
    }
    self.run_install(controller, held, declared)
  }) catch {
    err => raise normalize_migration_error(err, "controller_setup")
  }
}

///|
/// Attaches to the model `driver` has, or refuses to. `None`: there is none, and `declared` is to
/// be installed.
async fn MigrationEngine::attach_or_refuse(
  self : MigrationEngine,
  controller : @runtime.Controller,
  driver : &@driver.DatabaseDriver,
  declared : MigrationManifest,
  options : SetupMigrationOptions,
  acceptance : SetupAcceptance,
) -> SetupOutcome? raise MigrationError {
  let existing_manifest = load_migration_manifest(driver)

  if options.install {
    match existing_manifest {
      Some(stored) =>
        if stored.model_hash == declared.model_hash {
          require_text_collation(
            controller.storage(@kernel.Cap::mint()),
            driver,
            declared.model_hash,
          )
          let _ = controller.initialize_scheduler_only() catch {
            err => raise MigrationError::Runtime(err)
          }
          return Some({
            mode: Some(SetupManifestMode::Exact),
            installed: false,
            model_hash: declared.model_hash,
            database_model_hash: stored.model_hash,
          })
        } else {
          refuse_install_over(stored, declared)
        }
      None => return None
    }
  }

  // Attach path
  match existing_manifest {
    None => {
      let catalog = introspect_database_catalog(driver)
      if has_existing_database_state(catalog) {
        raise MigrationError::MigrationBaseline(
          message="Database already contains tables/data without a _MigrationManifest_ baseline. Call create_migration_baseline() to record the baseline, or re-run setup(install=true) if recovering from an interrupted fresh install.",
        )
      }
      if acceptance.accept_model_hashes.length() > 0 {
        raise MigrationError::MigrationBaseline(
          message="Cannot attach with accept_model_hashes on an empty database without an existing _MigrationManifest_.",
        )
      }
      None
    }
    Some(stored) => {
      let mode = resolve_manifest_mode(
        stored,
        declared.model_hash,
        acceptance.accept_model_hashes,
      )
      match mode {
        SetupManifestMode::Exact => {
          require_text_collation(
            controller.storage(@kernel.Cap::mint()),
            driver,
            declared.model_hash,
          )
          let _ = controller.initialize_scheduler_only() catch {
            err => raise MigrationError::Runtime(err)
          }
          Some({
            mode: Some(SetupManifestMode::Exact),
            installed: false,
            model_hash: declared.model_hash,
            database_model_hash: stored.model_hash,
          })
        }
        SetupManifestMode::DeclaredCompatible | SetupManifestMode::Accepted => {
          if acceptance.require_schema_superset {
            let violations = find_model_superset_violations(declared, stored)
            let cat_violations = find_catalog_superset_violations(
              controller.storage(@kernel.Cap::mint()),
              driver,
              declared,
              ignore_unsupported_index_methods=self.ignore_unsupported_index_methods,
            )
            for v in cat_violations {
              violations.push(v)
            }
            if violations.length() > 0 {
              raise MigrationError::SchemaSuperset(
                declared_model_hash=declared.model_hash,
                accepted_model_hash=stored.model_hash,
                manifest_mode=mode,
                violations~,
                message=format_superset_error_message(
                  violations,
                  declared.model_hash,
                  stored.model_hash,
                  mode,
                ),
              )
            }
          } else {
            // Even when require_schema_superset is false, attach-time constraint
            // reconciliation still runs to prevent silent write rejection by extra/drifted constraints.
            let catalog = introspect_database_catalog(driver)
            let constraint_violations = find_constraint_reconciliation_violations(
              controller.storage(@kernel.Cap::mint()),
              catalog,
            )
            constraint_violations.append(
              text_collation_violations(
                controller.storage(@kernel.Cap::mint()),
                catalog,
              ),
            )
            if constraint_violations.length() > 0 {
              raise MigrationError::SchemaSuperset(
                declared_model_hash=declared.model_hash,
                accepted_model_hash=stored.model_hash,
                manifest_mode=mode,
                violations=constraint_violations,
                message=format_superset_error_message(
                  constraint_violations,
                  declared.model_hash,
                  stored.model_hash,
                  mode,
                ),
              )
            }
          }
          let _ = controller.initialize_scheduler_only() catch {
            err => raise MigrationError::Runtime(err)
          }
          Some({
            mode: Some(mode),
            installed: false,
            model_hash: declared.model_hash,
            database_model_hash: stored.model_hash,
          })
        }
      }
    }
  }
}

///|
/// Adapter implementing `@runtime.SetupAcceptanceHook` so `Controller::setup()` and
/// `Controller::setup_with_mode(...)` directly enforce `_MigrationManifest_` acceptance.
pub struct MigrationSetupHook {
  priv function_versions : Map[String, String]
  priv ignore_unsupported_index_methods : Bool
  priv options : SetupMigrationOptions
  priv mut last_error : MigrationError?
  priv mut last_mode : SetupManifestMode?
}

///|
pub fn MigrationEngine::as_setup_hook(
  self : MigrationEngine,
  options~ : SetupMigrationOptions = SetupMigrationOptions::default(),
) -> MigrationSetupHook {
  {
    function_versions: self.function_versions.copy(),
    ignore_unsupported_index_methods: self.ignore_unsupported_index_methods,
    options,
    last_error: None,
    last_mode: None,
  }
}

///|
pub fn MigrationSetupHook::last_error(
  self : MigrationSetupHook,
) -> MigrationError? {
  self.last_error.map(whole_migration_error)
}

///|
pub fn MigrationSetupHook::last_mode(
  self : MigrationSetupHook,
) -> SetupManifestMode? {
  self.last_mode
}

///|
/// `err` as the controller raises it. The kind of all that is wrong with the model or the database
/// is in `last_error`; that a statement was not run is no such thing.
fn MigrationSetupHook::refused(
  self : MigrationSetupHook,
  err : MigrationError,
) -> @runtime.RuntimeError {
  self.last_error = Some(err)
  match connection_busy(err) {
    Some(busy) => @runtime.RuntimeError::Driver(busy)
    None => @runtime.RuntimeError::Unsupported(err.message())
  }
}

///|
pub impl @runtime.SetupAcceptanceHook for MigrationSetupHook with fn before_setup(
  self,
  schema,
  storage,
  driver,
  mode,
) {
  self.last_error = None
  self.last_mode = None
  let effective_opts : SetupMigrationOptions = match mode {
    @runtime.SetupMode::Install => { ..self.options, install: true, }
    @runtime.SetupMode::Attach => { ..self.options, install: false, }
    @runtime.SetupMode::Default => self.options
  }
  let acceptance = resolve_setup_acceptance(effective_opts) catch {
    err => raise self.refused(err)
  }
  let declared = build_migration_manifest(
    schema,
    function_versions=self.function_versions,
  )
  let stored_opt = load_migration_manifest(driver) catch {
    err => raise self.refused(err)
  }
  if effective_opts.install {
    match stored_opt {
      Some(stored) =>
        if stored.model_hash == declared.model_hash {
          require_text_collation(storage, driver, declared.model_hash) catch {
            err => raise self.refused(err)
          }
          self.last_mode = Some(SetupManifestMode::Exact)
          return @runtime.SetupAction::SkipInit
        } else {
          let err = MigrationError::ManifestMismatch(
            database_model_hash=stored.model_hash,
            declared_model_hash=declared.model_hash,
            compatible_from=stored.compatible_from,
            accept_model_hashes=[],
            incompatibility_reasons=[],
            message="install=true cannot overwrite an existing manifest with a different modelHash",
          )
          raise self.refused(err)
        }
      None => return @runtime.SetupAction::Proceed
    }
  }
  match stored_opt {
    None => {
      let catalog = introspect_database_catalog(driver) catch {
        err => raise self.refused(err)
      }
      if has_existing_database_state(catalog) {
        let err = MigrationError::MigrationBaseline(
          message="Database already contains tables/data without a _MigrationManifest_ baseline.",
        )
        raise self.refused(err)
      }
      if acceptance.accept_model_hashes.length() > 0 {
        let err = MigrationError::MigrationBaseline(
          message="Cannot attach with accept_model_hashes on an empty database without an existing _MigrationManifest_.",
        )
        raise self.refused(err)
      }
      @runtime.SetupAction::Proceed
    }
    Some(stored) => {
      let mmode = resolve_manifest_mode(
        stored,
        declared.model_hash,
        acceptance.accept_model_hashes,
      ) catch {
        err => raise self.refused(err)
      }
      match mmode {
        SetupManifestMode::Exact => {
          require_text_collation(storage, driver, declared.model_hash) catch {
            err => raise self.refused(err)
          }
          self.last_mode = Some(SetupManifestMode::Exact)
          @runtime.SetupAction::SkipInit
        }
        SetupManifestMode::DeclaredCompatible | SetupManifestMode::Accepted => {
          let violations : Array[SchemaSupersetViolation] = if acceptance.require_schema_superset {
            let v1 = find_model_superset_violations(declared, stored)
            let v2 = find_catalog_superset_violations(
              storage,
              driver,
              declared,
              ignore_unsupported_index_methods=self.ignore_unsupported_index_methods,
            ) catch {
              err => raise self.refused(err)
            }
            for v in v2 {
              v1.push(v)
            }
            v1
          } else {
            let catalog = introspect_database_catalog(driver) catch {
              err => raise self.refused(err)
            }
            let violations = find_constraint_reconciliation_violations(
              storage, catalog,
            ) catch {
              err => raise self.refused(err)
            }
            violations.append(text_collation_violations(storage, catalog))
            violations
          }
          if violations.length() > 0 {
            let err = MigrationError::SchemaSuperset(
              declared_model_hash=declared.model_hash,
              accepted_model_hash=stored.model_hash,
              manifest_mode=mmode,
              violations~,
              message=format_superset_error_message(
                violations,
                declared.model_hash,
                stored.model_hash,
                mmode,
              ),
            )
            raise self.refused(err)
          }
          self.last_mode = Some(mmode)
          @runtime.SetupAction::SkipInit
        }
      }
    }
  }
}

///|
/// Looks again: another task can have installed its model since `before_setup`.
pub impl @runtime.SetupAcceptanceHook for MigrationSetupHook with fn before_install(
  self,
  schema,
  storage,
  driver,
  mode,
) {
  @runtime.SetupAcceptanceHook::before_setup(
    self, schema, storage, driver, mode,
  )
}

///|
pub impl @runtime.SetupAcceptanceHook for MigrationSetupHook with fn after_setup(
  self,
  schema,
  storage,
  driver,
  _mode,
) {
  if self.last_mode is None {
    ensure_v2_port_system_tables(schema, storage.schema_dialect, driver) catch {
      err => raise self.refused(err)
    }
    let declared = build_migration_manifest(
      schema,
      function_versions=self.function_versions,
    )
    save_installed_manifest(driver, declared, @driver.current_time_ms()) catch {
      err => raise self.refused(err)
    }
  }
}
