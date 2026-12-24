///|
fn ddl_utf8_byte_length(s : String) -> Int32 {
  let mut total : Int32 = 0
  for c in s.to_array() {
    let cp = c.to_int()
    if cp <= 0x7f {
      total = total + 1
    } else if cp <= 0x7ff {
      total = total + 2
    } else if cp <= 0xffff {
      total = total + 3
    } else {
      total = total + 4
    }
  }
  total
}

///|
fn ddl_hex_nibble(n : Int32) -> Char {
  match n {
    0 => '0'
    1 => '1'
    2 => '2'
    3 => '3'
    4 => '4'
    5 => '5'
    6 => '6'
    7 => '7'
    8 => '8'
    9 => '9'
    10 => 'a'
    11 => 'b'
    12 => 'c'
    13 => 'd'
    14 => 'e'
    _ => 'f'
  }
}

///|
fn ddl_fnv1a64_hex(input : String) -> String {
  let mut h : UInt64 = 0xcbf29ce484222325UL
  let prime : UInt64 = 0x100000001b3UL
  let feed = fn(b : Int32) -> Unit { h = (h ^ (b & 0xff).to_uint64()) * prime }
  for c in input.to_array() {
    let cp = c.to_int()
    if cp <= 0x7f {
      feed(cp)
    } else if cp <= 0x7ff {
      feed(0xc0 | (cp >> 6))
      feed(0x80 | (cp & 0x3f))
    } else if cp <= 0xffff {
      feed(0xe0 | (cp >> 12))
      feed(0x80 | ((cp >> 6) & 0x3f))
      feed(0x80 | (cp & 0x3f))
    } else {
      feed(0xf0 | (cp >> 18))
      feed(0x80 | ((cp >> 12) & 0x3f))
      feed(0x80 | ((cp >> 6) & 0x3f))
      feed(0x80 | (cp & 0x3f))
    }
  }
  let buf = StringBuilder()
  for shift = 60; shift >= 0; shift = shift - 4 {
    let nib = ((h >> shift) & 0x0fUL).to_int()
    buf.write_char(ddl_hex_nibble(nib))
  }
  buf.to_string()
}

///|
fn ddl_bounded_index_name(
  schema_dialect : @storage.SchemaDialect,
  short_prefix : String,
  raw_name : String,
) -> String {
  if !schema_dialect.enforce_max_identifier_length ||
    ddl_utf8_byte_length(raw_name) <= schema_dialect.max_identifier_length {
    raw_name
  } else if short_prefix.length() > 0 && raw_name.has_prefix(short_prefix + "_") {
    schema_dialect.readable_physical_identifier("", raw_name)
  } else {
    schema_dialect.readable_physical_identifier(short_prefix, raw_name)
  }
}

///|
fn ddl_deferred_fk_name(
  table_name : String,
  column_name : String,
  ref_table : String,
) -> String {
  let key = table_name + "\u0000" + column_name + "\u0000" + ref_table
  "axiom_fk_" + ddl_fnv1a64_hex(key)
}

///|
fn compile_migration_deferred_fk_sql(
  dialect : @driver.Dialect,
  table_name : String,
  column_name : String,
  ref_table : String,
) -> String {
  let cname = ddl_deferred_fk_name(table_name, column_name, ref_table)
  "DO $$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = '" +
  cname +
  "') THEN ALTER TABLE " +
  dialect.quote_identifier(table_name) +
  " ADD CONSTRAINT " +
  dialect.quote_identifier(cname) +
  " FOREIGN KEY (" +
  dialect.quote_identifier(column_name) +
  ") REFERENCES " +
  dialect.quote_identifier(ref_table) +
  "(" +
  dialect.quote_identifier("id") +
  "); END IF; END $$;"
}

///|
fn compile_migration_create_entity_table_sql(
  storage : @storage.ERStorage,
  mapping : @storage.EntityMapping,
  available_tables : Map[String, Bool],
  deferred_fks : Array[(String, String, String)],
) -> String raise MigrationError {
  storage.schema_dialect.validate_identifier_length("table", mapping.table_name) catch {
    err => raise MigrationError::Storage(err)
  }
  let parts : Array[String] = []
  for col in mapping.columns {
    storage.schema_dialect.validate_identifier_length("column", col.column_name) catch {
      err => raise MigrationError::Storage(err)
    }
    let qcol = storage.dialect.quote_identifier(col.column_name)
    let typ = col.column_type(storage.dialect)
    let mut def = qcol + " " + typ
    if col.is_primary_key {
      def = def + " PRIMARY KEY"
    } else if !col.nullable {
      def = def + " NOT NULL"
    }
    match col.references_table {
      Some(ref_table) => {
        let can_inline = storage.dialect == @driver.Dialect::Sqlite ||
          ref_table == mapping.table_name ||
          available_tables.contains(ref_table)
        if can_inline {
          def = def +
            " REFERENCES " +
            storage.dialect.quote_identifier(ref_table) +
            "(" +
            storage.dialect.quote_identifier("id") +
            ")"
        } else {
          deferred_fks.push((mapping.table_name, col.column_name, ref_table))
        }
      }
      None => ()
    }
    parts.push(def)
  }
  // Inline managed CHECK constraints (NonNull and CheckConstraint) on brand-new tables.
  for mc in mapping.managed_constraints {
    if mc.object_type == @storage.ManagedConstraintObjectType::Check {
      let check_clause = @storage.compile_managed_constraint_ddl(
        storage.schema_dialect,
        mc,
        mapping.column_by_property,
      ) catch {
        err => raise MigrationError::Storage(err)
      }
      parts.push(check_clause)
    }
  }
  "CREATE TABLE IF NOT EXISTS " +
  storage.dialect.quote_identifier(mapping.table_name) +
  " (" +
  parts.join(", ") +
  ")"
}

///|
fn schema_needs_outbox_table(schema : @core.Schema) -> Bool {
  schema.outboxes.length() > 0 || schema.external_processes.length() > 0
}

///|
/// Whether something `schema` declares may store a trigger. Any computation may:
/// a callback of whatever kind is given a context it can set a timer with, and a
/// migration that makes its output anew lets it do so before any engine has been
/// set up on the database.
fn schema_needs_scheduled_trigger_table(schema : @core.Schema) -> Bool {
  schema.scheduled_triggers.length() > 0 ||
  schema.external_processes.length() > 0 ||
  schema.computation_bindings.length() > 0
}

///|
fn compile_migration_managed_index_ddl(
  schema_dialect : @storage.SchemaDialect,
  spec : @storage.ManagedIndexSpec,
  col_by_prop : Map[String, @storage.ColumnMapping],
) -> String raise MigrationError {
  @storage.compile_managed_index_ddl(schema_dialect, spec, col_by_prop) catch {
    @storage.StorageError::Unsupported(reason) =>
      raise MigrationError::DialectCapability(
        dialect=schema_dialect.dialect,
        operation="create-managed-index",
        reason~,
      )
    err => raise MigrationError::Storage(err)
  }
}

///|
fn compile_migration_new_entity_pre_indexes_with_keys(
  storage : @storage.ERStorage,
  mapping : @storage.EntityMapping,
  ignore_unsupported_index_methods~ : Bool = false,
) -> Array[(String, String)] raise MigrationError {
  let ddls : Array[(String, String)] = []
  let qtable = storage.dialect.quote_identifier(mapping.table_name)
  // On brand-new tables, create EntityIdentity unique index immediately so ON CONFLICT
  // works if recomputation inserts into the new table during the same migration.
  for mc in mapping.managed_constraints {
    if mc.kind == @storage.ManagedConstraintKind::EntityIdentity {
      let idx_ddl = @storage.compile_managed_constraint_ddl(
        storage.schema_dialect,
        mc,
        mapping.column_by_property,
      ) catch {
        err => raise MigrationError::Storage(err)
      }
      ddls.push(("ident:" + mc.physical_name, idx_ddl))
    }
  }
  for pair in mapping.unique_indexes {
    let (idx_name, cols) = pair
    let safe_name = ddl_bounded_index_name(
      storage.schema_dialect,
      "uq",
      idx_name,
    )
    let qcols = cols.map(fn(c) { storage.dialect.quote_identifier(c) })
    ddls.push(
      (
        "uq:" + safe_name,
        "CREATE UNIQUE INDEX IF NOT EXISTS " +
        storage.dialect.quote_identifier(safe_name) +
        " ON " +
        qtable +
        " (" +
        qcols.join(", ") +
        ")",
      ),
    )
  }
  for pair in mapping.fk_indexes {
    let (idx_name, col_name) = pair
    let safe_name = ddl_bounded_index_name(
      storage.schema_dialect,
      "idx",
      idx_name,
    )
    ddls.push(
      (
        "fk:" + safe_name,
        "CREATE INDEX IF NOT EXISTS " +
        storage.dialect.quote_identifier(safe_name) +
        " ON " +
        qtable +
        " (" +
        storage.dialect.quote_identifier(col_name) +
        ")",
      ),
    )
  }
  let eff_ignore = ignore_unsupported_index_methods ||
    storage.ignore_unsupported_index_methods
  for idx in mapping.indexes {
    if !@storage.should_skip_managed_index(storage.dialect, idx, eff_ignore) {
      let idx_sql = compile_migration_managed_index_ddl(
        storage.schema_dialect,
        idx,
        mapping.column_by_property,
      )
      ddls.push(("managed:" + idx.physical_name, idx_sql))
    }
  }
  ddls
}

///|
fn compile_migration_new_entity_pre_indexes_sql(
  storage : @storage.ERStorage,
  mapping : @storage.EntityMapping,
  ignore_unsupported_index_methods~ : Bool = false,
) -> Array[String] raise MigrationError {
  compile_migration_new_entity_pre_indexes_with_keys(
    storage,
    mapping,
    ignore_unsupported_index_methods~,
  ).map(fn(pair) { pair.1 })
}

///|
fn compile_migration_join_table_sql(
  storage : @storage.ERStorage,
  rel : @storage.RelationMapping,
  ignore_unsupported_index_methods~ : Bool = false,
) -> Array[String] raise MigrationError {
  match rel.layout {
    @storage.RelationLayout::InlineForeignKey(..) => []
    @storage.RelationLayout::JoinTable(
      table_name~,
      source_column~,
      target_column~,
    ) => {
      storage.schema_dialect.validate_identifier_length(
        "join table", table_name,
      ) catch {
        err => raise MigrationError::Storage(err)
      }
      let parts : Array[String] = []
      for col in rel.columns {
        storage.schema_dialect.validate_identifier_length(
          "column",
          col.column_name,
        ) catch {
          err => raise MigrationError::Storage(err)
        }
        let qcol = storage.dialect.quote_identifier(col.column_name)
        let typ = col.column_type(storage.dialect)
        let mut def = qcol + " " + typ
        if col.is_primary_key {
          def = def + " PRIMARY KEY"
        } else if !col.nullable {
          def = def + " NOT NULL"
        }
        match col.references_table {
          Some(ref_table) =>
            def = def +
              " REFERENCES " +
              storage.dialect.quote_identifier(ref_table) +
              "(" +
              storage.dialect.quote_identifier("id") +
              ")"
          None => ()
        }
        parts.push(def)
      }
      if rel.has_discriminator {
        parts.push(
          "UNIQUE (" +
          storage.dialect.quote_identifier(@storage.merged_type_column_name) +
          ", " +
          storage.dialect.quote_identifier(source_column) +
          ", " +
          storage.dialect.quote_identifier(target_column) +
          ")",
        )
      } else {
        parts.push(
          "UNIQUE (" +
          storage.dialect.quote_identifier(source_column) +
          ", " +
          storage.dialect.quote_identifier(target_column) +
          ")",
        )
      }
      for mc in rel.managed_constraints {
        if mc.object_type == @storage.ManagedConstraintObjectType::Check {
          let check_clause = @storage.compile_managed_constraint_ddl(
            storage.schema_dialect,
            mc,
            rel.column_by_property,
          ) catch {
            err => raise MigrationError::Storage(err)
          }
          parts.push(check_clause)
        }
      }
      let qtable = storage.dialect.quote_identifier(table_name)
      let create_sql = "CREATE TABLE IF NOT EXISTS " +
        qtable +
        " (" +
        parts.join(", ") +
        ")"
      let src_unique = rel.cardinality == @core.Cardinality::OneToOne ||
        rel.cardinality == @core.Cardinality::ManyToOne
      let tgt_unique = rel.cardinality == @core.Cardinality::OneToOne ||
        rel.cardinality == @core.Cardinality::OneToMany
      let src_idx_name = ddl_bounded_index_name(
        storage.schema_dialect,
        if src_unique {
          "uq"
        } else {
          "idx"
        },
        table_name + "_src_idx",
      )
      let tgt_idx_name = ddl_bounded_index_name(
        storage.schema_dialect,
        if tgt_unique {
          "uq"
        } else {
          "idx"
        },
        table_name + "_tgt_idx",
      )
      let src_kind = if src_unique {
        "CREATE UNIQUE INDEX"
      } else {
        "CREATE INDEX"
      }
      let tgt_kind = if tgt_unique {
        "CREATE UNIQUE INDEX"
      } else {
        "CREATE INDEX"
      }
      let ddls : Array[String] = [
        create_sql,
        src_kind +
        " IF NOT EXISTS " +
        storage.dialect.quote_identifier(src_idx_name) +
        " ON " +
        qtable +
        " (" +
        storage.dialect.quote_identifier(source_column) +
        ")",
        tgt_kind +
        " IF NOT EXISTS " +
        storage.dialect.quote_identifier(tgt_idx_name) +
        " ON " +
        qtable +
        " (" +
        storage.dialect.quote_identifier(target_column) +
        ")",
      ]
      let eff_ignore = ignore_unsupported_index_methods ||
        storage.ignore_unsupported_index_methods
      for idx in rel.indexes {
        if !@storage.should_skip_managed_index(storage.dialect, idx, eff_ignore) {
          ddls.push(
            compile_migration_managed_index_ddl(
              storage.schema_dialect,
              idx,
              rel.column_by_property,
            ),
          )
        }
      }
      ddls
    }
  }
}

///|
fn find_entity_mapping_by_table(
  table_map : @storage.EntityToTableMap,
  table_name : String,
) -> @storage.EntityMapping? {
  for ename in table_map.entity_order {
    match table_map.entities.get(ename) {
      Some(m) if m.table_name == table_name => return Some(m)
      _ => ()
    }
  }
  None
}

///|
fn find_join_relation_mapping_by_table(
  table_map : @storage.EntityToTableMap,
  table_name : String,
) -> @storage.RelationMapping? {
  for rname in table_map.relation_order {
    match table_map.relations.get(rname) {
      Some(r) =>
        match r.layout {
          @storage.RelationLayout::JoinTable(table_name=jt, ..) if jt ==
            table_name => return Some(r)
          _ => ()
        }
      None => ()
    }
  }
  None
}

///|
fn find_column_mapping_on_table(
  table_map : @storage.EntityToTableMap,
  table_name : String,
  column_name : String,
) -> @storage.ColumnMapping? {
  match find_entity_mapping_by_table(table_map, table_name) {
    Some(em) =>
      for c in em.columns {
        if c.column_name == column_name {
          return Some(c)
        }
      }
    None => ()
  }
  match find_join_relation_mapping_by_table(table_map, table_name) {
    Some(rm) =>
      for c in rm.columns {
        if c.column_name == column_name {
          return Some(c)
        }
      }
    None => ()
  }
  None
}

///|
/// Collects physical table names scheduled for approved `EmptyFactRecordRemoval` (`DROP TABLE`).
fn collect_approved_dropped_tables(
  approved_diff : MigrationDiff,
) -> Map[String, Bool] {
  let out : Map[String, Bool] = Map([])
  for dec in approved_diff.decisions {
    match dec {
      MigrationDecision::EmptyFactRecordRemoval(table_name~, ..) =>
        out.set(table_name, true)
      _ => ()
    }
  }
  out
}

///|
/// Enforces explicit dialect capabilities before mutating the database.
/// On SQLite, adding, removing, or redefining a `NonNullConstraint` CHECK constraint on a
/// retained already-existing table is explicitly rejected with `MigrationError::DialectCapability`
/// (brand-new tables inline the CHECK in `CREATE TABLE`, unchanged CHECK constraints are skipped,
/// and removed CHECK constraints on tables scheduled for approved `DROP TABLE` are destroyed with the table).
fn assert_dialect_capabilities_for_schema_plan(
  dialect : @driver.Dialect,
  schema_plan : MigrationSchemaPlan,
  pre_catalog : DatabaseCatalog,
  dropped_tables~ : Map[String, Bool] = Map([]),
  next_storage~ : @storage.ERStorage? = None,
  ignore_unsupported_index_methods~ : Bool = false,
) -> Unit raise MigrationError {
  if dialect != @driver.Dialect::Sqlite {
    return
  }
  match next_storage {
    Some(st) => {
      for ename in st.table_map(@kernel.Cap::mint()).entity_order {
        match st.table_map(@kernel.Cap::mint()).entities.get(ename) {
          Some(em) =>
            for col in em.columns {
              match col.logical_kind {
                @storage.ColumnLogicalKind::Decimal(precision~, scale~) =>
                  @storage.check_decimal_dialect_support(
                    @driver.Dialect::Sqlite,
                    precision,
                    scale,
                  ) catch {
                    @storage.StorageError::Unsupported(reason) =>
                      raise MigrationError::DialectCapability(
                        dialect=@driver.Dialect::Sqlite,
                        operation="promote-column-decimal",
                        reason="SQLite Decimal column '" +
                          em.table_name +
                          "." +
                          col.column_name +
                          "': " +
                          reason,
                      )
                    err => raise MigrationError::Storage(err)
                  }
                _ => ()
              }
            }
          None => ()
        }
      }
      for rname in st.table_map(@kernel.Cap::mint()).relation_order {
        match st.table_map(@kernel.Cap::mint()).relations.get(rname) {
          Some(rm) =>
            for col in rm.columns {
              match col.logical_kind {
                @storage.ColumnLogicalKind::Decimal(precision~, scale~) =>
                  @storage.check_decimal_dialect_support(
                    @driver.Dialect::Sqlite,
                    precision,
                    scale,
                  ) catch {
                    @storage.StorageError::Unsupported(reason) =>
                      raise MigrationError::DialectCapability(
                        dialect=@driver.Dialect::Sqlite,
                        operation="promote-column-decimal",
                        reason="SQLite Decimal column '" +
                          rname +
                          "." +
                          col.column_name +
                          "': " +
                          reason,
                      )
                    err => raise MigrationError::Storage(err)
                  }
                _ => ()
              }
            }
          None => ()
        }
      }
      let eff_ignore = ignore_unsupported_index_methods ||
        st.ignore_unsupported_index_methods
      for idx in st.table_map(@kernel.Cap::mint()).managed_indexes() {
        if @storage.should_skip_managed_index(
            @driver.Dialect::Sqlite,
            idx,
            eff_ignore,
          ) {
          continue
        }
        match idx.index_method {
          @core.IndexMethod::Gin =>
            raise MigrationError::DialectCapability(
              dialect=@driver.Dialect::Sqlite,
              operation="create-managed-index",
              reason="SQLite does not support GIN index '" +
                idx.index_name +
                "' on '" +
                idx.table_name +
                "'",
            )
          @core.IndexMethod::Hnsw(..) =>
            raise MigrationError::DialectCapability(
              dialect=@driver.Dialect::Sqlite,
              operation="create-managed-index",
              reason="SQLite does not support HNSW vector index '" +
                idx.index_name +
                "' on '" +
                idx.table_name +
                "'",
            )
          @core.IndexMethod::BTree => ()
        }
      }
    }
    None => ()
  }
  for op in schema_plan.column_promotions {
    match op.evolution_kind {
      ColumnEvolutionKind::IntToDecimal(precision~, scale~)
      | ColumnEvolutionKind::DecimalWidening(
        to_precision=precision,
        to_scale=scale,
        ..
      ) =>
        @storage.check_decimal_dialect_support(
          @driver.Dialect::Sqlite,
          precision,
          scale,
        ) catch {
          @storage.StorageError::Unsupported(reason) =>
            raise MigrationError::DialectCapability(
              dialect=@driver.Dialect::Sqlite,
              operation="promote-column-decimal",
              reason="SQLite column promotion on '" +
                op.table_name +
                "." +
                op.column_name +
                "': " +
                reason,
            )
          err => raise MigrationError::Storage(err)
        }
      _ => ()
    }
  }
  for ch in schema_plan.constraint_changes {
    if ch.constraint_kind == @storage.ManagedConstraintKind::NonNull &&
      pre_catalog.tables.contains(ch.table_name) {
      if ch.change_type == ChangeType::Removed &&
        dropped_tables.contains(ch.table_name) {
        continue
      }
      let op = match ch.change_type {
        ChangeType::Added => "add-non-null-constraint"
        ChangeType::Removed => "drop-non-null-constraint"
        ChangeType::Changed => "redefine-non-null-constraint"
        ChangeType::Blocked => "alter-non-null-constraint"
      }
      raise MigrationError::DialectCapability(
        dialect=@driver.Dialect::Sqlite,
        operation=op,
        reason="SQLite does not support in-place ALTER TABLE ADD/DROP CONSTRAINT for NonNullConstraint '" +
          ch.physical_name +
          "' on existing table '" +
          ch.table_name +
          "' (foreign_keys=ON prevents unsafe table rebuild). Use PostgreSQL or recreate the table in a new entity.",
      )
    }
  }
}

///|
/// Raises when an asynchronous task table the migration engine would create or
/// clear for `schema` may be another declared table of `schema`'s database.
/// Names are compared by `@core.table_name_key`. The task tables
/// are those `schema` declares and, with `previous`, those the previous
/// `_MigrationManifest_` records, whose unapplied tasks a migration to `schema`
/// clears when `schema` no longer uses them. Each of them must be distinct from
/// - every entity table, relation join table, framework table and transient
///   migration table (`@async_computations.task_table_collision`), and
/// - the task table `schema` declares for an asynchronous computation on
///   another target.
/// One that `schema` declares must also not have the name of something else in
/// events (`@async_computations.task_table_event_name_collision`). One that only
/// the manifest records may: clearing it emits no event, and this is how a
/// database that has such a table gets rid of it.
/// Called by the engine's entry points that write, before any DDL, and by
/// `plan_migration_schema`, which every migration (and its dry run and diff)
/// plans with before any statement.
fn require_distinct_async_task_tables(
  schema : @core.Schema,
  previous? : MigrationManifest,
) -> Unit raise MigrationError {
  let table_map = @storage.EntityToTableMap::from_schema(schema)
  // (description, target key, task table name)
  let task_tables : Array[(String, String, String)] = []
  // `@core.table_name_key` of each task table `schema` declares -> the target
  // declaring it. `collect_schema_async_task_targets` lists a target once.
  let declared_by_key : Map[String, String] = Map([])
  for pair in collect_schema_async_task_targets(schema) {
    let (target, task_table) = pair
    let target_key = target.source_key()
    let subject = "async task table '" +
      task_table +
      "' of the asynchronous computation on '" +
      target_key +
      "'"
    match
      @async_computations.task_table_event_name_collision(
        @kernel.Cap::mint(),
        schema,
        task_table,
      ) {
      // The name of a table is reported as such, below.
      Some(other) if @async_computations.task_table_collision(
          table_map, task_table,
        )
        is None =>
        raise MigrationError::Runtime(
          @runtime.RuntimeError::Unsupported(
            subject + " is also the name events have for " + other,
          ),
        )
      _ => ()
    }
    task_tables.push((subject, target_key, task_table))
    let key = @core.table_name_key(task_table)
    match declared_by_key.get(key) {
      Some(other_target) =>
        raise MigrationError::Runtime(
          @runtime.RuntimeError::Unsupported(
            subject +
            " is also the task table of the asynchronous computation the schema declares on '" +
            other_target +
            "'",
          ),
        )
      None => declared_by_key.set(key, target_key)
    }
  }
  if previous is Some(manifest) {
    for c in manifest.computations {
      if extract_manifest_async_task_table(c) is Some(task_table) {
        task_tables.push(
          (
            "async task table '" +
            task_table +
            "' of computation '" +
            c.data_context +
            "' recorded in the previous _MigrationManifest_",
            computation_target_from_manifest(c).source_key(),
            task_table,
          ),
        )
      }
    }
  }
  for entry in task_tables {
    let (subject, target_key, task_table) = entry
    match @async_computations.task_table_collision(table_map, task_table) {
      Some(other) =>
        raise MigrationError::Runtime(
          @runtime.RuntimeError::Unsupported(
            subject + " is also the physical name of " + other,
          ),
        )
      None => ()
    }
    match declared_by_key.get(@core.table_name_key(task_table)) {
      Some(other_target) if other_target != target_key =>
        raise MigrationError::Runtime(
          @runtime.RuntimeError::Unsupported(
            subject +
            " is also the task table of the asynchronous computation the schema declares on '" +
            other_target +
            "'",
          ),
        )
      _ => ()
    }
  }
}

///|
/// The asynchronous computations `schema` declares, each target once, with the
/// task table its binding names. A computation is reached twice below (through
/// `resolved_bindings` and again as an inline computation), so targets already
/// listed are skipped; two different targets naming one task table are both
/// listed, and `require_distinct_async_task_tables` refuses them.
fn collect_schema_async_task_targets(
  schema : @core.Schema,
) -> Array[(@runtime.ComputationTarget, String)] {
  let out : Array[(@runtime.ComputationTarget, String)] = []
  let seen : Map[String, Bool] = Map([])
  let try_add = fn(
    target : @runtime.ComputationTarget,
    spec_opt : @core.ComputationSpec?,
  ) -> Unit {
    match spec_opt {
      Some(spec) =>
        match spec.async_config() {
          Some(ac) => {
            let target_key = target.source_key()
            if !seen.contains(target_key) {
              seen.set(target_key, true)
              out.push(
                (
                  target,
                  @async_computations.resolve_task_table_name(target, ac),
                ),
              )
            }
          }
          None => ()
        }
      None => ()
    }
  }
  for b in schema.resolved_bindings() {
    let target : @runtime.ComputationTarget = match b.target {
      @core.BindingTarget::Global(name) =>
        @runtime.ComputationTarget::Global(name)
      @core.BindingTarget::Entity(name) =>
        @runtime.ComputationTarget::Entity(name)
      @core.BindingTarget::Relation(name) =>
        @runtime.ComputationTarget::Relation(name)
      @core.BindingTarget::Property(record~, property~) =>
        @runtime.ComputationTarget::Property(entity=record, property~)
      @core.BindingTarget::Properties(record~, properties~) =>
        @runtime.ComputationTarget::Properties(record~, properties~)
    }
    try_add(target, Some(b.spec))
  }
  for d in schema.dictionaries {
    try_add(@runtime.ComputationTarget::Global(d.name), d.computation)
  }
  for e in schema.entities {
    try_add(@runtime.ComputationTarget::Entity(e.name), e.computation)
    for p in e.declared_properties() {
      try_add(
        @runtime.ComputationTarget::Property(entity=e.name, property=p.name),
        p.computation,
      )
    }
  }
  for r in schema.relations {
    try_add(@runtime.ComputationTarget::Relation(r.name), r.computation)
    for p in r.declared_properties() {
      try_add(
        @runtime.ComputationTarget::Property(entity=r.name, property=p.name),
        p.computation,
      )
    }
  }
  out
}

///|
/// What makes the table of the tasks on `target`, and notes in the database where they refer to
/// contents outside it.
fn migration_async_task_table_statements(
  storage : @storage.ERStorage,
  target : @runtime.ComputationTarget,
  task_table_name : String,
) -> Array[String] raise MigrationError {
  [
    ..compile_migration_async_task_table_ddl(
      storage.schema_dialect,
      storage.dialect,
      target,
      task_table_name,
    ),
    ..@async_computations.async_task_note_statements(
      storage.dialect,
      task_table_name,
    ),
  ]
}

///|
/// Compiles idempotent `CREATE TABLE IF NOT EXISTS` and `CREATE INDEX IF NOT EXISTS` DDL
/// for an async computation task table, matching `src/async_computations/ddl.mbt` verbatim.
fn compile_migration_async_task_table_ddl(
  schema_dialect : @storage.SchemaDialect,
  dialect : @driver.Dialect,
  target : @runtime.ComputationTarget,
  task_table_name : String,
) -> Array[String] raise MigrationError {
  schema_dialect.validate_identifier_length("async task table", task_table_name) catch {
    err => raise MigrationError::Storage(err)
  }
  let qtable = dialect.quote_identifier(task_table_name)
  let id_col_ddl = match dialect {
    @driver.Dialect::Sqlite =>
      dialect.quote_identifier("id") + " INTEGER PRIMARY KEY AUTOINCREMENT"
    @driver.Dialect::Postgres =>
      dialect.quote_identifier("id") + " BIGSERIAL PRIMARY KEY"
  }
  let text = @storage.text_column_type(dialect)
  let scope_col_ddl = match target {
    @runtime.ComputationTarget::Property(..)
    | @runtime.ComputationTarget::Properties(..) =>
      dialect.quote_identifier("host_record_id") + " \{text}"
    @runtime.ComputationTarget::Global(_) =>
      dialect.quote_identifier("global_key") + " \{text} NOT NULL"
    @runtime.ComputationTarget::Entity(_) =>
      dialect.quote_identifier("entity_name") + " \{text} NOT NULL"
    @runtime.ComputationTarget::Relation(_) =>
      dialect.quote_identifier("relation_name") + " \{text} NOT NULL"
  }
  let create_sql = "CREATE TABLE IF NOT EXISTS " +
    qtable +
    " (" +
    id_col_ddl +
    ", " +
    dialect.quote_identifier("status") +
    " \{text} NOT NULL, " +
    dialect.quote_identifier("args") +
    " \{text} NOT NULL, " +
    dialect.quote_identifier("result") +
    " \{text}, " +
    dialect.quote_identifier("freshness_key") +
    " \{text} NOT NULL, " +
    scope_col_ddl +
    ")"
  let ddls : Array[String] = [create_sql]

  let freshness_idx = @async_computations.bounded_async_index_name(
    schema_dialect,
    "idx_atf",
    "idx_" + task_table_name + "_freshness_id",
  )
  schema_dialect.validate_identifier_length("async task index", freshness_idx) catch {
    err => raise MigrationError::Storage(err)
  }
  ddls.push(
    "CREATE INDEX IF NOT EXISTS " +
    dialect.quote_identifier(freshness_idx) +
    " ON " +
    qtable +
    " (" +
    dialect.quote_identifier("freshness_key") +
    ", " +
    dialect.quote_identifier("id") +
    " DESC)",
  )

  let status_idx = @async_computations.bounded_async_index_name(
    schema_dialect,
    "idx_ats",
    "idx_" + task_table_name + "_status_fk",
  )
  schema_dialect.validate_identifier_length("async task index", status_idx) catch {
    err => raise MigrationError::Storage(err)
  }
  ddls.push(
    "CREATE INDEX IF NOT EXISTS " +
    dialect.quote_identifier(status_idx) +
    " ON " +
    qtable +
    " (" +
    dialect.quote_identifier("status") +
    ", " +
    dialect.quote_identifier("freshness_key") +
    ")",
  )

  match target {
    @runtime.ComputationTarget::Property(..) => {
      let host_idx = @async_computations.bounded_async_index_name(
        schema_dialect,
        "idx_ath",
        "idx_" + task_table_name + "_host_status",
      )
      schema_dialect.validate_identifier_length("async task index", host_idx) catch {
        err => raise MigrationError::Storage(err)
      }
      ddls.push(
        "CREATE INDEX IF NOT EXISTS " +
        dialect.quote_identifier(host_idx) +
        " ON " +
        qtable +
        " (" +
        dialect.quote_identifier("host_record_id") +
        ", " +
        dialect.quote_identifier("status") +
        ")",
      )
    }
    _ => ()
  }
  ddls
}

///|
async fn execute_ddl_stmt(
  exec : async (String) -> Unit raise MigrationError,
  sql : String,
) -> Unit raise MigrationError {
  exec(sql)
}

///|
async fn apply_pre_recompute_ddl_with_exec(
  storage : @storage.ERStorage,
  schema_plan : MigrationSchemaPlan,
  pre_catalog : DatabaseCatalog,
  exec : async (String) -> Unit raise MigrationError,
) -> Unit raise MigrationError {
  let available_tables : Map[String, Bool] = Map([])
  for tname in pre_catalog.table_names {
    available_tables.set(tname, true)
  }

  let new_table_set : Map[String, Bool] = Map([])
  for op in schema_plan.pre_recompute_ddl {
    match op {
      AdditiveDDLOp::CreateTable(table_name~, ..) =>
        if !pre_catalog.tables.contains(table_name) {
          new_table_set.set(table_name, true)
        }
      AdditiveDDLOp::AddColumn(..) => ()
    }
  }

  // 1. Create new entity tables in foreign-key topological order
  let deferred_fks : Array[(String, String, String)] = []
  let created_entity_mappings : Array[@storage.EntityMapping] = []
  for ename in storage.entity_creation_order() {
    match storage.table_map(@kernel.Cap::mint()).entities.get(ename) {
      Some(m) =>
        if new_table_set.contains(m.table_name) &&
          !available_tables.contains(m.table_name) {
          let sql = compile_migration_create_entity_table_sql(
            storage, m, available_tables, deferred_fks,
          )
          execute_ddl_stmt(exec, sql)
          available_tables.set(m.table_name, true)
          created_entity_mappings.push(m)
        }
      None => ()
    }
  }
  for fk in deferred_fks {
    let (table_name, col_name, ref_table) = fk
    let fk_sql = compile_migration_deferred_fk_sql(
      storage.dialect,
      table_name,
      col_name,
      ref_table,
    )
    execute_ddl_stmt(exec, fk_sql)
  }
  for m in created_entity_mappings {
    for idx_sql in compile_migration_new_entity_pre_indexes_sql(storage, m) {
      execute_ddl_stmt(exec, idx_sql)
    }
  }

  // 2. Create new join tables
  for rname in storage.table_map(@kernel.Cap::mint()).relation_order {
    match storage.table_map(@kernel.Cap::mint()).relations.get(rname) {
      Some(r) =>
        match r.layout {
          @storage.RelationLayout::JoinTable(table_name~, ..) =>
            if new_table_set.contains(table_name) &&
              !available_tables.contains(table_name) {
              for ddl in compile_migration_join_table_sql(storage, r) {
                execute_ddl_stmt(exec, ddl)
              }
              available_tables.set(table_name, true)
            }
          @storage.RelationLayout::InlineForeignKey(..) => ()
        }
      None => ()
    }
  }

  // 3. Add new columns to already-existing tables (idempotent against pre_catalog)
  for op in schema_plan.pre_recompute_ddl {
    match op {
      AdditiveDDLOp::CreateTable(..) => ()
      AdditiveDDLOp::AddColumn(
        table_name~,
        column_name~,
        sqlite_type~,
        postgres_type~,
        ..
      ) => {
        let already_exists = match pre_catalog.tables.get(table_name) {
          Some(cat_tbl) => cat_tbl.columns.contains(column_name)
          None => false
        }
        if already_exists {
          continue
        }
        storage.schema_dialect.validate_identifier_length("column", column_name) catch {
          err => raise MigrationError::Storage(err)
        }
        let col_opt = find_column_mapping_on_table(
          storage.table_map(@kernel.Cap::mint()),
          table_name,
          column_name,
        )
        let col_type = match (col_opt, storage.dialect) {
          (Some(col), dialect) => col.column_type(dialect)
          (None, Sqlite) => sqlite_type
          (None, Postgres) => postgres_type
        }
        let ref_clause = match col_opt {
          Some(cm) =>
            match cm.references_table {
              Some(ref_table) =>
                " REFERENCES " +
                storage.dialect.quote_identifier(ref_table) +
                "(" +
                storage.dialect.quote_identifier("id") +
                ")"
              None => ""
            }
          None => ""
        }
        let add_sql = "ALTER TABLE " +
          storage.dialect.quote_identifier(table_name) +
          " ADD COLUMN " +
          storage.dialect.quote_identifier(column_name) +
          " " +
          col_type +
          ref_clause
        execute_ddl_stmt(exec, add_sql)

        // Create any FK or structural unique index associated with the newly added column
        match
          find_entity_mapping_by_table(
            storage.table_map(@kernel.Cap::mint()),
            table_name,
          ) {
          Some(em) => {
            let qtable = storage.dialect.quote_identifier(table_name)
            for pair in em.fk_indexes {
              let (idx_name, fk_col) = pair
              if fk_col == column_name {
                let safe_name = ddl_bounded_index_name(
                  storage.schema_dialect,
                  "idx",
                  idx_name,
                )
                execute_ddl_stmt(
                  exec,
                  "CREATE INDEX IF NOT EXISTS " +
                  storage.dialect.quote_identifier(safe_name) +
                  " ON " +
                  qtable +
                  " (" +
                  storage.dialect.quote_identifier(fk_col) +
                  ")",
                )
              }
            }
            for pair in em.unique_indexes {
              let (idx_name, cols) = pair
              if cols.contains(column_name) {
                let safe_name = ddl_bounded_index_name(
                  storage.schema_dialect,
                  "uq",
                  idx_name,
                )
                let qcols = cols.map(fn(c) {
                  storage.dialect.quote_identifier(c)
                })
                execute_ddl_stmt(
                  exec,
                  "CREATE UNIQUE INDEX IF NOT EXISTS " +
                  storage.dialect.quote_identifier(safe_name) +
                  " ON " +
                  qtable +
                  " (" +
                  qcols.join(", ") +
                  ")",
                )
              }
            }
          }
          None => ()
        }
      }
    }
  }

  // 4. Ensure framework system tables & PG auto-ID sequence exist idempotently
  let qdict = storage.dialect.quote_identifier(
    @storage.real_dictionary_table_name,
  )
  let text = @storage.text_column_type(storage.dialect)
  let dict_sql = "CREATE TABLE IF NOT EXISTS " +
    qdict +
    " (" +
    storage.dialect.quote_identifier("key") +
    " \{text} PRIMARY KEY, " +
    storage.dialect.quote_identifier("value_type") +
    " \{text} NOT NULL, " +
    storage.dialect.quote_identifier("value_text") +
    " \{text})"
  execute_ddl_stmt(exec, dict_sql)

  if storage.dialect == @driver.Dialect::Postgres {
    let seq_sql = "CREATE SEQUENCE IF NOT EXISTS " +
      storage.dialect.quote_identifier(@storage.postgres_id_sequence_name) +
      " START WITH 1 INCREMENT BY 1"
    execute_ddl_stmt(exec, seq_sql)
  }

  // 5. Ensure all declared async computation task tables & indexes exist idempotently
  for pair in collect_schema_async_task_targets(storage.schema) {
    let (target, task_table_name) = pair
    for
      ddl in migration_async_task_table_statements(
        storage, target, task_table_name,
      ) {
      execute_ddl_stmt(exec, ddl)
    }
  }

  // 6. Ensure declared v2 `_Outbox_` & `_ScheduledTrigger_` system tables exist idempotently
  // by directly reusing `@async_computations` DDL compilers.
  if schema_needs_outbox_table(storage.schema) {
    for
      ddl in @async_computations.outbox_setup_statements(storage.schema_dialect) {
      execute_ddl_stmt(exec, ddl)
    }
  }
  if schema_needs_scheduled_trigger_table(storage.schema) {
    for
      ddl in @async_computations.scheduled_trigger_setup_statements(
        storage.schema_dialect,
      ) {
      execute_ddl_stmt(exec, ddl)
    }
  }
}

///|
/// The statements that make the table of a new entity.
priv struct NewEntityTable {
  mapping : @storage.EntityMapping
  create : String
  /// Each with a tag that tells it from the others.
  indexes : Array[(String, String)]
  /// All of them, the references that wait included.
  statements : Array[String]
  op_key : String
}

///|
/// The tables of the new entities, each after those it refers to, and the foreign
/// keys (table, column, table referred to) that have to wait until all are there.
/// It is the same however far a run has got: which tables count as there is taken
/// from `previous`.
fn compile_new_entity_tables(
  storage : @storage.ERStorage,
  previous : MigrationManifest,
  catalog : DatabaseCatalog,
  ignore_unsupported_index_methods~ : Bool,
) -> (Array[NewEntityTable], Array[(String, String, String)]) raise MigrationError {
  let available : Map[String, Bool] = Map([])
  for t in previous.storage.tables {
    available.set(t.table_name, true)
  }
  let recorded = available.copy()
  let seen : Map[String, Bool] = Map([])
  let tables : Array[NewEntityTable] = []
  let deferred_fks : Array[(String, String, String)] = []
  let entities = storage.table_map(@kernel.Cap::mint()).entities
  for name in storage.entity_creation_order() {
    guard entities.get(name) is Some(mapping) &&
      !seen.contains(mapping.table_name) &&
      !(recorded.contains(mapping.table_name) &&
      catalog.tables.contains(mapping.table_name)) else {
      continue
    }
    seen.set(mapping.table_name, true)
    let deferred_before = deferred_fks.length()
    let create = compile_migration_create_entity_table_sql(
      storage, mapping, available, deferred_fks,
    )
    let references = deferred_fks[deferred_before:].map(fk => {
      compile_migration_deferred_fk_sql(storage.dialect, fk.0, fk.1, fk.2)
    })
    available.set(mapping.table_name, true)
    let indexes = compile_migration_new_entity_pre_indexes_with_keys(
      storage,
      mapping,
      ignore_unsupported_index_methods~,
    )
    let statements = [create, ..references, ..indexes.map(index => index.1)]
    tables.push({
      mapping,
      create,
      indexes,
      statements,
      op_key: create_table_op_key(mapping.table_name, statements),
    })
  }
  (tables, deferred_fks)
}

///|
/// The statements that add a column to a table that is there.
priv struct AddedColumn {
  add : String
  /// The indexes that have the column, each with the key of its operation.
  indexes : Array[(String, String)]
  op_key : String
}

///|
fn compile_added_column(
  storage : @storage.ERStorage,
  table : String,
  column : String,
  column_type : String,
) -> AddedColumn {
  let quote = name => storage.dialect.quote_identifier(name)
  let table_map = storage.table_map(@kernel.Cap::mint())
  let mapping = find_column_mapping_on_table(table_map, table, column)
  let column_type = match mapping {
    Some(mapping) => mapping.column_type(storage.dialect)
    None => column_type
  }
  let refers = match mapping {
    Some({ references_table: Some(other), .. }) =>
      " REFERENCES \{quote(other)}(\{quote("id")})"
    _ => ""
  }
  let add = "ALTER TABLE \{quote(table)} ADD COLUMN \{quote(column)} \{column_type}\{refers}"
  let indexes : Array[(String, String)] = []
  if find_entity_mapping_by_table(table_map, table) is Some(entity) {
    for index in entity.fk_indexes {
      let (name, on) = index
      if on == column {
        let name = ddl_bounded_index_name(storage.schema_dialect, "idx", name)
        indexes.push(
          (
            "pre-ddl:col-fk-index:\{table}:\{name}",
            "CREATE INDEX IF NOT EXISTS \{quote(name)} ON \{quote(table)} (\{quote(on)})",
          ),
        )
      }
    }
    for index in entity.unique_indexes {
      let (name, on) = index
      if on.contains(column) {
        let name = ddl_bounded_index_name(storage.schema_dialect, "uq", name)
        indexes.push(
          (
            "pre-ddl:col-uq-index:\{table}:\{name}",
            "CREATE UNIQUE INDEX IF NOT EXISTS \{quote(name)} ON \{quote(table)} (\{on.map(quote).join(", ")})",
          ),
        )
      }
    }
  }
  {
    add,
    indexes,
    op_key: add_column_op_key(
      table,
      column,
      [add, ..indexes.map(index => index.1)],
    ),
  }
}

///|
/// Applies idempotent pre-recompute additive DDL outside the main transaction, guarding every
/// single DDL statement with BOTH `_MigrationOpLog_` and live catalog existence checks.
/// Deterministic across arbitrary mid-DDL crashes (including crashes after `CREATE TABLE` before its
/// indexes, or after `ALTER TABLE ADD COLUMN` before `_MigrationOpLog_` write).
async fn apply_pre_recompute_ddl_with_op_log(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
  previous_manifest : MigrationManifest,
  next_manifest : MigrationManifest,
  schema_plan : MigrationSchemaPlan,
  migration_id : String,
  now_ms : Int64,
  dropped_tables~ : Map[String, Bool] = Map([]),
  ignore_unsupported_index_methods~ : Bool = false,
) -> Unit raise MigrationError {
  let pre_catalog = introspect_database_catalog(driver)
  let prev_tables : Map[String, StorageTableManifest] = Map([])
  for t in previous_manifest.storage.tables {
    prev_tables.set(t.table_name, t)
  }

  let run_logged_ddl = async fn(
    op_key : String,
    already_present : Bool,
    sql : String,
  ) -> Unit raise MigrationError {
    if is_migration_op_complete(driver, migration_id, op_key) {
      return
    }
    // Together, so that a run that was interrupted knows what it made.
    @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
      if !already_present {
        let _ = tx.execute(sql, []) catch {
          err => raise MigrationError::Driver(err)
        }
      }
      mark_migration_op_complete_in_tx(tx, migration_id, op_key, now_ms)
    }) catch {
      err => raise normalize_migration_error(err, "pending")
    }
  }

  // First, so that whatever is made below refers to columns that have it. The
  // simulation leaves it out: no answer depends on it.
  for op in schema_plan.text_collations {
    run_logged_ddl(
      text_collation_op_key(op),
      false,
      @storage.text_collation_statement(op.table_name, op.columns),
    )
  }

  // 1. New entity tables in foreign-key topological order + deferred FKs + entity pre-indexes
  let (new_entity_tables, deferred_fks) = compile_new_entity_tables(
    storage,
    previous_manifest,
    pre_catalog,
    ignore_unsupported_index_methods~,
  )
  for table in new_entity_tables {
    let name = table.mapping.table_name
    run_logged_ddl(
      table.op_key,
      pre_catalog.tables.contains(name),
      table.create,
    )
  }
  for fk in deferred_fks {
    let (table_name, col_name, ref_table) = fk
    let fk_sql = compile_migration_deferred_fk_sql(
      storage.dialect,
      table_name,
      col_name,
      ref_table,
    )
    run_logged_ddl(
      "pre-ddl:deferred-fk:" + table_name + ":" + col_name + ":" + ref_table,
      false,
      fk_sql,
    )
  }
  for table in new_entity_tables {
    for pair in table.indexes {
      let (idx_tag, idx_sql) = pair
      run_logged_ddl(
        "pre-ddl:entity-index:" + table.mapping.table_name + ":" + idx_tag,
        false,
        idx_sql,
      )
    }
  }

  // 2. New join tables and their source/target indexes
  let seen_join_tables : Map[String, Bool] = Map([])
  for rname in storage.table_map(@kernel.Cap::mint()).relation_order {
    match storage.table_map(@kernel.Cap::mint()).relations.get(rname) {
      Some(r) =>
        match r.layout {
          @storage.RelationLayout::JoinTable(table_name~, ..) => {
            if seen_join_tables.contains(table_name) {
              continue
            }
            let is_new_join = !prev_tables.contains(table_name) ||
              !pre_catalog.tables.contains(table_name)
            if is_new_join {
              seen_join_tables.set(table_name, true)
              let ddls = compile_migration_join_table_sql(
                storage,
                r,
                ignore_unsupported_index_methods~,
              )
              let tbl_exists = pre_catalog.tables.contains(table_name)
              if ddls.length() > 0 {
                run_logged_ddl(
                  create_table_op_key(table_name, ddls),
                  tbl_exists,
                  ddls[0],
                )
              }
              for i = 1; i < ddls.length(); i = i + 1 {
                run_logged_ddl(
                  "pre-ddl:join-index:" + table_name + ":" + i.to_string(),
                  false,
                  ddls[i],
                )
              }
            }
          }
          @storage.RelationLayout::InlineForeignKey(..) => ()
        }
      None => ()
    }
  }

  // 3. Newly added columns on already-existing tables (union of schema_plan & manifest diff
  //    so a crash between ALTER TABLE ADD COLUMN and its FK/unique index still completes the index).
  let add_col_map : Map[String, (String, String, String, String)] = Map([])
  for op in schema_plan.pre_recompute_ddl {
    match op {
      AdditiveDDLOp::AddColumn(
        table_name~,
        column_name~,
        sqlite_type~,
        postgres_type~,
        ..
      ) =>
        add_col_map.set(
          table_name + "\u0000" + column_name,
          (table_name, column_name, sqlite_type, postgres_type),
        )
      AdditiveDDLOp::CreateTable(..) => ()
    }
  }
  for tbl in next_manifest.storage.tables {
    match prev_tables.get(tbl.table_name) {
      Some(prev_tbl) => {
        let prev_col_names : Map[String, Bool] = Map([])
        for pc in prev_tbl.columns {
          prev_col_names.set(pc.column_name, true)
        }
        for col in tbl.columns {
          if !prev_col_names.contains(col.column_name) {
            let k = tbl.table_name + "\u0000" + col.column_name
            if !add_col_map.contains(k) {
              add_col_map.set(
                k,
                (
                  tbl.table_name,
                  col.column_name,
                  col.sqlite_type,
                  col.postgres_type,
                ),
              )
            }
          }
        }
      }
      None => ()
    }
  }
  let add_col_keys : Array[String] = []
  add_col_map.each(fn(k, _v) { add_col_keys.push(k) })
  add_col_keys.sort()

  for k in add_col_keys {
    let (table_name, column_name, sqlite_type, postgres_type) = match
      add_col_map.get(k) {
      Some(v) => v
      None => continue
    }
    let col_exists = match pre_catalog.tables.get(table_name) {
      Some(cat_tbl) => cat_tbl.columns.contains(column_name)
      None => false
    }
    storage.schema_dialect.validate_identifier_length("column", column_name) catch {
      err => raise MigrationError::Storage(err)
    }
    let added = compile_added_column(
      storage,
      table_name,
      column_name,
      match storage.dialect {
        Sqlite => sqlite_type
        Postgres => postgres_type
      },
    )
    run_logged_ddl(added.op_key, col_exists, added.add)
    for index in added.indexes {
      run_logged_ddl(index.0, false, index.1)
    }
  }

  // 3b. Safe lossless column promotions & SQLite CheckConstraint atomic shadow rebuild
  apply_table_evolutions_with_op_log(
    storage, driver, previous_manifest, schema_plan, pre_catalog, dropped_tables,
    migration_id, now_ms,
  )

  // 4. Framework system tables & PG auto-ID sequence
  let qdict = storage.dialect.quote_identifier(
    @storage.real_dictionary_table_name,
  )
  let text = @storage.text_column_type(storage.dialect)
  let dict_sql = "CREATE TABLE IF NOT EXISTS " +
    qdict +
    " (" +
    storage.dialect.quote_identifier("key") +
    " \{text} PRIMARY KEY, " +
    storage.dialect.quote_identifier("value_type") +
    " \{text} NOT NULL, " +
    storage.dialect.quote_identifier("value_text") +
    " \{text})"
  run_logged_ddl(
    "pre-ddl:sys-table:" + @storage.real_dictionary_table_name,
    pre_catalog.tables.contains(@storage.real_dictionary_table_name),
    dict_sql,
  )

  if storage.dialect == @driver.Dialect::Postgres {
    let seq_sql = "CREATE SEQUENCE IF NOT EXISTS " +
      storage.dialect.quote_identifier(@storage.postgres_id_sequence_name) +
      " START WITH 1 INCREMENT BY 1"
    run_logged_ddl(
      "pre-ddl:pg-seq:" + @storage.postgres_id_sequence_name,
      false,
      seq_sql,
    )
  }

  // 5. Async computation task tables & indexes
  for pair in collect_schema_async_task_targets(storage.schema) {
    let (target, task_table_name) = pair
    let ddls = migration_async_task_table_statements(
      storage, target, task_table_name,
    )
    for i = 0; i < ddls.length(); i = i + 1 {
      let already = i == 0 && pre_catalog.tables.contains(task_table_name)
      run_logged_ddl(
        "pre-ddl:async-task:" + task_table_name + ":" + i.to_string(),
        already,
        ddls[i],
      )
    }
  }

  // 6. Declared v2 `_Outbox_` & `_ScheduledTrigger_` system tables
  if schema_needs_outbox_table(storage.schema) {
    let ddls = @async_computations.outbox_setup_statements(
      storage.schema_dialect,
    )
    for i = 0; i < ddls.length(); i = i + 1 {
      let already = i == 0 &&
        pre_catalog.tables.contains(@async_computations.outbox_table_name)
      run_logged_ddl("pre-ddl:outbox:" + i.to_string(), already, ddls[i])
    }
  }
  if schema_needs_scheduled_trigger_table(storage.schema) {
    let ddls = @async_computations.scheduled_trigger_setup_statements(
      storage.schema_dialect,
    )
    for i = 0; i < ddls.length(); i = i + 1 {
      let already = i == 0 &&
        pre_catalog.tables.contains(
          @async_computations.scheduled_trigger_table_name,
        )
      run_logged_ddl(
        "pre-ddl:scheduled-trigger:" + i.to_string(),
        already,
        ddls[i],
      )
    }
  }
}

///|
/// Applies idempotent pre-recompute additive DDL inside an active transaction `tx`
/// (used for rolled-back simulation transactions and transactional migration paths).
async fn apply_pre_recompute_ddl_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  schema_plan : MigrationSchemaPlan,
  pre_catalog : DatabaseCatalog,
) -> Unit raise MigrationError {
  apply_pre_recompute_ddl_with_exec(storage, schema_plan, pre_catalog, async fn(
    sql : String,
  ) -> Unit raise MigrationError {
    let _ = tx.execute(sql, []) catch {
      err => raise MigrationError::Driver(err)
    }
  })
}

///|
/// Drops removed or redefined managed constraints INSIDE the migration transaction BEFORE
/// recomputation so relaxed/redefined constraints never block new recomputed writes.
/// Removed CHECK constraints on tables scheduled for approved `EmptyFactRecordRemoval` (`DROP TABLE`)
/// are skipped here and destroyed atomically with the table in `assert_and_drop_empty_fact_tables_in_tx`.
async fn apply_pre_recompute_constraint_cleanup_in_tx(
  tx : &@driver.TransactionConn,
  schema_plan : MigrationSchemaPlan,
  dropped_tables~ : Map[String, Bool] = Map([]),
) -> Unit raise MigrationError {
  let d = tx.dialect()
  for ch in schema_plan.constraint_changes {
    match ch.change_type {
      ChangeType::Removed | ChangeType::Changed =>
        match ch.object_type {
          @storage.ManagedConstraintObjectType::Index => {
            let sql = "DROP INDEX IF EXISTS " +
              d.quote_identifier(ch.physical_name)
            let _ = tx.execute(sql, []) catch {
              err => raise MigrationError::Driver(err)
            }
          }
          @storage.ManagedConstraintObjectType::Check => {
            if ch.change_type == ChangeType::Removed &&
              dropped_tables.contains(ch.table_name) {
              continue
            }
            match d {
              @driver.Dialect::Postgres => {
                let sql = "ALTER TABLE " +
                  d.quote_identifier(ch.table_name) +
                  " DROP CONSTRAINT IF EXISTS " +
                  d.quote_identifier(ch.physical_name)
                let _ = tx.execute(sql, []) catch {
                  err => raise MigrationError::Driver(err)
                }
              }
              @driver.Dialect::Sqlite =>
                if ch.constraint_kind == @storage.ManagedConstraintKind::Check {
                  // Reconciled atomically in Phase 1 SQLite shadow table rebuild.
                  continue
                } else {
                  raise MigrationError::DialectCapability(
                    dialect=@driver.Dialect::Sqlite,
                    operation="drop-non-null-constraint",
                    reason="SQLite does not support ALTER TABLE DROP CONSTRAINT for NonNullConstraint '" +
                      ch.physical_name +
                      "' on '" +
                      ch.table_name +
                      "'",
                  )
                }
            }
          }
        }
      ChangeType::Added | ChangeType::Blocked => ()
    }
  }
}

///|
/// Ensures the `EntityIdentity` unique index for `entity_name` exists inside `tx` so
/// `ERStorage::create_in_tx`'s `INSERT ... ON CONFLICT (<identity_cols>) DO NOTHING`
/// succeeds on both SQLite and PostgreSQL when recomputation writes into an entity
/// whose `Entity.identity` was newly added or changed in this migration.
async fn ensure_entity_identity_index_for_entity_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
) -> Unit raise MigrationError {
  let base_ent = storage
    .table_map(@kernel.Cap::mint())
    .resolve_base_entity_name(entity_name)
  let mapping = match
    storage.table_map(@kernel.Cap::mint()).get_entity(base_ent) {
    Some(m) => m
    None => return
  }
  for mc in mapping.managed_constraints {
    if mc.kind == @storage.ManagedConstraintKind::EntityIdentity {
      let create_sql = @storage.compile_managed_constraint_ddl(
        storage.schema_dialect,
        mc,
        mapping.column_by_property,
      ) catch {
        err => raise MigrationError::Storage(err)
      }
      let _ = tx.execute(create_sql, []) catch {
        err => raise MigrationError::Driver(err)
      }
    }
  }
}

///|
/// Ensures all declared `EntityIdentity` unique indexes (except those deferred for
/// `skip_entities`, such as `Entity` takeovers whose old fact rows are deleted first)
/// exist inside `tx` prior to recomputation. Ordinary `UniqueConstraint`
/// and `PartialUnique` indexes are NOT created here and remain in post-recompute reconciliation.
async fn ensure_entity_identity_indexes_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  skip_entities~ : Map[String, Bool] = Map([]),
) -> Unit raise MigrationError {
  for ename in storage.table_map(@kernel.Cap::mint()).entity_order {
    if skip_entities.contains(ename) {
      continue
    }
    match storage.table_map(@kernel.Cap::mint()).entities.get(ename) {
      Some(mapping) =>
        for mc in mapping.managed_constraints {
          if mc.kind == @storage.ManagedConstraintKind::EntityIdentity {
            let create_sql = @storage.compile_managed_constraint_ddl(
              storage.schema_dialect,
              mc,
              mapping.column_by_property,
            ) catch {
              err => raise MigrationError::Storage(err)
            }
            let _ = tx.execute(create_sql, []) catch {
              err => raise MigrationError::Driver(err)
            }
          }
        }
      None => ()
    }
  }
}

///|
/// Re-verifies inside `tx` that every approved `EmptyFactRecordRemoval` target table still has
/// 0 live rows and drops it (`DROP TABLE IF EXISTS`), rolling back if any row appeared.
async fn assert_and_drop_empty_fact_tables_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  approved_diff : MigrationDiff,
) -> Array[String] raise MigrationError {
  let d = tx.dialect()
  let catalog = introspect_database_catalog_in_tx(tx)
  let dropped : Array[String] = []
  let seen_tables : Map[String, Bool] = Map([])
  for dec in approved_diff.decisions {
    match dec {
      MigrationDecision::EmptyFactRecordRemoval(
        record_name~,
        table_name~,
        expected_count~,
        ..
      ) => {
        if expected_count != 0 {
          raise MigrationError::InvalidApprovedDiff(
            message="Empty fact record removal for '" +
              record_name +
              "' requires expected_count == 0",
          )
        }
        if !catalog.tables.contains(table_name) ||
          seen_tables.contains(table_name) {
          continue
        }
        seen_tables.set(table_name, true)
        let cnt_sql = "SELECT COUNT(*) AS \"cnt\" FROM " +
          d.quote_identifier(table_name)
        let rows = tx.query(cnt_sql, []) catch {
          err => raise MigrationError::Driver(err)
        }
        let live_cnt = if rows.length() > 0 {
          match rows[0].get_at(0) {
            Some(v) => sql_value_to_int32(v)
            None => 0
          }
        } else {
          0
        }
        if live_cnt != 0 {
          raise MigrationError::PhysicalLayoutChange(
            logical_path=record_name,
            old_physical_path=Some(table_name),
            new_physical_path=None,
            reason="Approved empty fact table '" +
              table_name +
              "' for record '" +
              record_name +
              "' is no longer empty (live row count=" +
              live_cnt.to_string() +
              "); refusing DROP TABLE",
          )
        }
        let drop_sql = "DROP TABLE IF EXISTS " + d.quote_identifier(table_name)
        let _ = tx.execute(drop_sql, []) catch {
          err => raise MigrationError::Driver(err)
        }
        storage.forget_external_blob_places_in_tx(
          @kernel.Cap::mint(),
          tx,
          table_name,
        ) catch {
          err => raise MigrationError::Storage(err)
        }
        dropped.push(table_name)
      }
      _ => ()
    }
  }
  dropped
}

///|
/// Reconciles and verifies all declared managed constraints against the live catalog INSIDE
/// the migration transaction AFTER recomputation:
/// - Creates missing managed indexes (`Unique`, `PartialUnique`, `EntityIdentity`) on SQLite & PG;
/// - Creates missing managed `NonNullConstraint` CHECK constraints via `ALTER TABLE ADD CONSTRAINT` on PG
///   (validating all existing rows) and verifies inline CHECK presence on SQLite;
/// - Runs `find_constraint_reconciliation_violations` on the post-reconcile catalog to assert zero drift.
async fn reconcile_post_recompute_constraints_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
) -> Unit raise MigrationError {
  let d = tx.dialect()
  let catalog = introspect_database_catalog_in_tx(tx)
  let declared_specs = storage
    .table_map(@kernel.Cap::mint())
    .managed_constraints()

  for spec in declared_specs {
    let col_map = resolve_column_map_for_constraint(
      storage.table_map(@kernel.Cap::mint()),
      spec,
    )
    let cat_tbl = match catalog.tables.get(spec.table_name) {
      Some(t) => t
      None =>
        raise MigrationError::Storage(
          @storage.StorageError::InvalidRecord(
            "Target table '" +
            spec.table_name +
            "' missing during post-recompute constraint reconciliation",
          ),
        )
    }
    match spec.object_type {
      @storage.ManagedConstraintObjectType::Index =>
        match cat_tbl.indexes.get(spec.physical_name) {
          Some(actual_idx) =>
            if !catalog_index_matches_spec(
                storage.schema_dialect,
                spec,
                col_map,
                actual_idx,
              ) {
              let drop_sql = "DROP INDEX IF EXISTS " +
                d.quote_identifier(spec.physical_name)
              let _ = tx.execute(drop_sql, []) catch {
                err => raise MigrationError::Driver(err)
              }
              let create_sql = @storage.compile_managed_constraint_ddl(
                storage.schema_dialect,
                spec,
                col_map,
              ) catch {
                err => raise MigrationError::Storage(err)
              }
              let _ = tx.execute(create_sql, []) catch {
                err => raise MigrationError::Driver(err)
              }
            }
          None => {
            let create_sql = @storage.compile_managed_constraint_ddl(
              storage.schema_dialect,
              spec,
              col_map,
            ) catch {
              err => raise MigrationError::Storage(err)
            }
            let _ = tx.execute(create_sql, []) catch {
              err => raise MigrationError::Driver(err)
            }
          }
        }
      @storage.ManagedConstraintObjectType::Check =>
        match cat_tbl.checks.get(spec.physical_name) {
          Some(actual_chk) =>
            if !catalog_check_matches_spec(
                storage.schema_dialect,
                spec,
                col_map,
                actual_chk,
              ) {
              match d {
                @driver.Dialect::Postgres => {
                  let drop_sql = "ALTER TABLE " +
                    d.quote_identifier(spec.table_name) +
                    " DROP CONSTRAINT IF EXISTS " +
                    d.quote_identifier(spec.physical_name)
                  let _ = tx.execute(drop_sql, []) catch {
                    err => raise MigrationError::Driver(err)
                  }
                  let clause = @storage.compile_managed_constraint_ddl(
                    storage.schema_dialect,
                    spec,
                    col_map,
                  ) catch {
                    err => raise MigrationError::Storage(err)
                  }
                  let add_sql = "ALTER TABLE " +
                    d.quote_identifier(spec.table_name) +
                    " ADD " +
                    clause
                  let _ = tx.execute(add_sql, []) catch {
                    err => raise MigrationError::Driver(err)
                  }
                }
                @driver.Dialect::Sqlite =>
                  if spec.kind == @storage.ManagedConstraintKind::Check {
                    raise MigrationError::Storage(
                      @storage.StorageError::InvalidRecord(
                        "SQLite CheckConstraint '" +
                        spec.physical_name +
                        "' on '" +
                        spec.table_name +
                        "' does not match target definition after Phase 1 shadow table rebuild",
                      ),
                    )
                  } else {
                    raise MigrationError::DialectCapability(
                      dialect=@driver.Dialect::Sqlite,
                      operation="redefine-non-null-constraint",
                      reason="SQLite does not support redefining NonNullConstraint '" +
                        spec.physical_name +
                        "' on existing table '" +
                        spec.table_name +
                        "'",
                    )
                  }
              }
            }
          None =>
            match d {
              @driver.Dialect::Postgres => {
                let clause = @storage.compile_managed_constraint_ddl(
                  storage.schema_dialect,
                  spec,
                  col_map,
                ) catch {
                  err => raise MigrationError::Storage(err)
                }
                let add_sql = "ALTER TABLE " +
                  d.quote_identifier(spec.table_name) +
                  " ADD " +
                  clause
                let _ = tx.execute(add_sql, []) catch {
                  err => raise MigrationError::Driver(err)
                }
              }
              @driver.Dialect::Sqlite =>
                if spec.kind == @storage.ManagedConstraintKind::Check {
                  raise MigrationError::Storage(
                    @storage.StorageError::InvalidRecord(
                      "SQLite CheckConstraint '" +
                      spec.physical_name +
                      "' on '" +
                      spec.table_name +
                      "' is missing after Phase 1 shadow table rebuild",
                    ),
                  )
                } else {
                  raise MigrationError::DialectCapability(
                    dialect=@driver.Dialect::Sqlite,
                    operation="add-non-null-constraint",
                    reason="SQLite does not support adding NonNullConstraint '" +
                      spec.physical_name +
                      "' to existing table '" +
                      spec.table_name +
                      "'",
                  )
                }
            }
        }
    }
  }

  // Final post-reconcile catalog verification: assert zero missing/extra/different managed constraints
  let post_catalog = introspect_database_catalog_in_tx(tx)
  let violations = find_constraint_reconciliation_violations(
    storage, post_catalog,
  )
  if violations.length() > 0 {
    let reasons = violations.map(fn(v) { v.reason })
    raise MigrationError::SchemaSuperset(
      declared_model_hash="",
      accepted_model_hash="",
      manifest_mode=SetupManifestMode::Exact,
      violations~,
      message="Post-recompute constraint verification failed: " +
        reasons.join("; "),
    )
  }
}

///|
/// Reconciles all declared v2 managed secondary indexes (`Explicit`, Pass 5 `Inferred`, and
/// `KeyedProjection`) against the live catalog INSIDE the migration transaction after recomputation,
/// reusing `@storage.compile_managed_index_ddl` with zero duplicated SQL.
async fn reconcile_post_recompute_managed_indexes_in_tx(
  storage : @storage.ERStorage,
  tx : &@driver.TransactionConn,
  previous_manifest : MigrationManifest,
  ignore_unsupported_index_methods~ : Bool = false,
) -> Unit raise MigrationError {
  let d = tx.dialect()
  let catalog = introspect_database_catalog_in_tx(tx)
  let declared_indexes = storage
    .table_map(@kernel.Cap::mint())
    .managed_indexes()
  let declared_keys : Map[String, Bool] = Map([])
  let eff_ignore = ignore_unsupported_index_methods ||
    storage.ignore_unsupported_index_methods

  for spec in declared_indexes {
    if @storage.should_skip_managed_index(d, spec, eff_ignore) {
      continue
    }
    declared_keys.set(spec.table_name + "\u0000" + spec.physical_name, true)
    let col_map = resolve_column_map_for_managed_index(
      storage.table_map(@kernel.Cap::mint()),
      spec,
    )
    let cat_tbl = match catalog.tables.get(spec.table_name) {
      Some(t) => t
      None =>
        raise MigrationError::Storage(
          @storage.StorageError::InvalidRecord(
            "Target table '" +
            spec.table_name +
            "' missing during post-recompute secondary index reconciliation",
          ),
        )
    }
    match cat_tbl.indexes.get(spec.physical_name) {
      Some(actual_idx) =>
        if !catalog_secondary_index_matches_spec(
            storage.schema_dialect,
            spec,
            col_map,
            actual_idx,
          ) {
          let drop_sql = "DROP INDEX IF EXISTS " +
            d.quote_identifier(spec.physical_name)
          let _ = tx.execute(drop_sql, []) catch {
            err => raise MigrationError::Driver(err)
          }
          let create_sql = compile_migration_managed_index_ddl(
            storage.schema_dialect,
            spec,
            col_map,
          )
          let _ = tx.execute(create_sql, []) catch {
            err => raise MigrationError::Driver(err)
          }
        }
      None => {
        let create_sql = compile_migration_managed_index_ddl(
          storage.schema_dialect,
          spec,
          col_map,
        )
        let _ = tx.execute(create_sql, []) catch {
          err => raise MigrationError::Driver(err)
        }
      }
    }
  }

  // Drop previously-declared managed secondary indexes that are no longer in the target schema
  let structural_idx_keys = collect_structural_index_keys(storage)
  for prev_idx in previous_manifest.storage.managed_indexes {
    let key = prev_idx.table_name + "\u0000" + prev_idx.physical_name
    if !declared_keys.contains(key) && !structural_idx_keys.contains(key) {
      match catalog.tables.get(prev_idx.table_name) {
        Some(cat_tbl) if cat_tbl.indexes.contains(prev_idx.physical_name) => {
          let drop_sql = "DROP INDEX IF EXISTS " +
            d.quote_identifier(prev_idx.physical_name)
          let _ = tx.execute(drop_sql, []) catch {
            err => raise MigrationError::Driver(err)
          }
        }
        _ => ()
      }
    }
  }

  // Verify zero missing or drifted secondary indexes after reconciliation
  let post_catalog = introspect_database_catalog_in_tx(tx)
  let violations = find_managed_index_reconciliation_violations(
    storage,
    post_catalog,
    ignore_unsupported_index_methods=eff_ignore,
  )
  if violations.length() > 0 {
    let reasons = violations.map(fn(v) { v.reason })
    raise MigrationError::SchemaSuperset(
      declared_model_hash="",
      accepted_model_hash="",
      manifest_mode=SetupManifestMode::Exact,
      violations~,
      message="Post-recompute secondary index verification failed: " +
        reasons.join("; "),
    )
  }
}
