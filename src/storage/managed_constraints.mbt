///|
/// Category of a framework-managed physical database constraint.
#derive(Eq, Debug)
pub(all) enum ManagedConstraintKind {
  Unique
  PartialUnique
  NonNull
  EntityIdentity
}

///|
/// Physical database object backing a managed constraint.
#derive(Eq, Debug)
pub(all) enum ManagedConstraintObjectType {
  Index
  Check
}

///|
/// Compiled descriptor of a single framework-managed constraint on a physical table.
#derive(Eq, Debug)
pub(all) struct ManagedConstraintSpec {
  kind : ManagedConstraintKind
  object_type : ManagedConstraintObjectType
  record_name : String
  table_name : String
  constraint_name : String
  physical_name : String
  properties : Array[String]
  columns : Array[String]
  where_clause : @core.BoolExp?
  violation_code : String?
}

///|
/// Compiled natural-key set-semantic identity descriptor for an entity table.
#derive(Eq, Debug)
pub(all) struct IdentityMapping {
  name : String
  properties : Array[String]
  columns : Array[String]
  index_name : String
}

///|
/// Deterministic physical index name for a declared `UniqueConstraint` (always <= 63 bytes).
pub fn managed_unique_index_name(
  record_name : String,
  constraint_name : String,
  columns : Array[String],
) -> String {
  let key = record_name +
    "\u0000" +
    constraint_name +
    "\u0000" +
    columns.join("\u0000")
  "uniq_" + fnv1a64_hex(key)
}

///|
/// Deterministic physical unique index name for `Entity.identity` (always <= 63 bytes).
/// Hashes `record_name` + identity property names so distinct entities may reuse local identity names.
pub fn managed_identity_index_name(
  record_name : String,
  properties : Array[String],
) -> String {
  let key = record_name + "\u0000" + properties.join("\u0000")
  "axiom_ident_" + fnv1a64_hex(key)
}

///|
/// Deterministic physical CHECK constraint name for a declared `NonNullConstraint` (always <= 63 bytes).
pub fn managed_non_null_check_name(
  record_name : String,
  constraint_name : String,
  column_name : String,
) -> String {
  let key = record_name +
    "\u0000non_null\u0000" +
    constraint_name +
    "\u0000" +
    column_name
  "axiom_nn_" + fnv1a64_hex(key)
}

///|
/// Deterministic physical constraint name for a deferred PostgreSQL cyclic foreign key.
fn managed_deferred_fk_name(
  table_name : String,
  column_name : String,
  ref_table : String,
) -> String {
  let key = table_name + "\u0000" + column_name + "\u0000" + ref_table
  "axiom_fk_" + fnv1a64_hex(key)
}

///|
/// Compiles a `ManagedConstraintSpec` into its SQL DDL statement or table-level CHECK clause.
pub fn compile_managed_constraint_ddl(
  dialect : SchemaDialect,
  spec : ManagedConstraintSpec,
  col_by_prop : Map[String, ColumnMapping],
) -> String raise StorageError {
  match spec.kind {
    ManagedConstraintKind::Unique | ManagedConstraintKind::PartialUnique => {
      if !dialect.supports_unique_constraints {
        raise StorageError::Unsupported(
          "unique constraints are not supported by dialect",
        )
      }
      if spec.where_clause is Some(_) &&
        !dialect.supports_filtered_unique_constraints {
        raise StorageError::Unsupported(
          "partial unique constraints are not supported by dialect",
        )
      }
      let if_not_exists = if dialect.supports_create_index_if_not_exists {
        " IF NOT EXISTS"
      } else {
        ""
      }
      let qcols = spec.columns.map(fn(c) { dialect.quote_identifier(c) })
      let where_sql = match spec.where_clause {
        Some(expr) =>
          " WHERE " +
          compile_constraint_bool_exp(
            dialect,
            col_by_prop,
            spec.record_name,
            expr,
          )
        None => ""
      }
      "CREATE UNIQUE INDEX" +
      if_not_exists +
      " " +
      dialect.quote_identifier(spec.physical_name) +
      " ON " +
      dialect.quote_identifier(spec.table_name) +
      " (" +
      qcols.join(", ") +
      ")" +
      where_sql
    }
    ManagedConstraintKind::EntityIdentity => {
      let if_not_exists = if dialect.supports_create_index_if_not_exists {
        " IF NOT EXISTS"
      } else {
        ""
      }
      let qcols = spec.columns.map(fn(c) { dialect.quote_identifier(c) })
      "CREATE UNIQUE INDEX" +
      if_not_exists +
      " " +
      dialect.quote_identifier(spec.physical_name) +
      " ON " +
      dialect.quote_identifier(spec.table_name) +
      " (" +
      qcols.join(", ") +
      ")"
    }
    ManagedConstraintKind::NonNull => {
      if !dialect.supports_non_null_constraints {
        raise StorageError::Unsupported(
          "non-null constraints are not supported by dialect",
        )
      }
      if spec.columns.length() != 1 {
        raise StorageError::InvalidQuery(
          "NonNullConstraint '" +
          spec.constraint_name +
          "' must target exactly one column",
        )
      }
      "CONSTRAINT " +
      dialect.quote_identifier(spec.physical_name) +
      " CHECK (" +
      dialect.quote_identifier(spec.columns[0]) +
      " IS NOT NULL)"
    }
  }
}

///|
fn parse_sqlite_constraint_columns(raw : String) -> Array[String] {
  let out : Array[String] = []
  let parts = raw.split(",")
  for part in parts {
    let trimmed = part.trim().to_owned()
    if trimmed.length() == 0 {
      continue
    }
    // Strip optional "TableName." prefix
    let chars = trimmed.to_array()
    let mut dot_idx : Int32 = -1
    for i = 0; i < chars.length(); i = i + 1 {
      if chars[i] == '.' {
        dot_idx = i
      }
    }
    if dot_idx >= 0 && dot_idx + 1 < chars.length() {
      out.push(trimmed[dot_idx + 1:].to_owned())
    } else {
      out.push(trimmed)
    }
  }
  out
}

///|
fn strip_table_prefix(raw : String) -> String {
  let chars = raw.to_array()
  let mut dot_idx : Int32 = -1
  for i = 0; i < chars.length(); i = i + 1 {
    if chars[i] == '.' {
      dot_idx = i
    }
  }
  if dot_idx >= 0 && dot_idx + 1 < chars.length() {
    raw[dot_idx + 1:].to_owned()
  } else {
    raw
  }
}

///|
fn string_arrays_equal(a : Array[String], b : Array[String]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i = 0; i < a.length(); i = i + 1 {
    if a[i] != b[i] {
      return false
    }
  }
  true
}

///|
/// Translates driver constraint errors into typed `StorageError::UniqueConstraintViolation`
/// or `StorageError::NonNullConstraintViolation` when the failing physical constraint belongs
/// to a declared managed constraint on `record_name`. Other constraint errors (such as PK,
/// FK, OneToOne inline FK index, or join-table `(source_id, target_id)`) remain `StorageError::Driver`.
fn classify_managed_write_error(
  dialect : @driver.Dialect,
  record_name : String,
  managed_constraints : Array[ManagedConstraintSpec],
  err : @driver.DriverError,
  row_fields : Map[String, @driver.SqlValue],
) -> StorageError {
  match err {
    @driver.DriverError::UniqueViolation(constraint~, message~) => {
      // 1. Exact physical index name match (PostgreSQL reports exact index name in PG_DIAG_CONSTRAINT_NAME)
      match constraint {
        Some(phys_name) =>
          for mc in managed_constraints {
            match mc.kind {
              ManagedConstraintKind::Unique
              | ManagedConstraintKind::PartialUnique =>
                if mc.physical_name == phys_name {
                  return StorageError::UniqueConstraintViolation(
                    entity=record_name,
                    constraint=mc.constraint_name,
                    violation_code=mc.violation_code,
                    message~,
                  )
                }
              _ => ()
            }
          }
        None => ()
      }
      // 2. SQLite reports "Table.col1, Table.col2" instead of the index name
      if dialect == @driver.Dialect::Sqlite {
        let cols = match constraint {
          Some(c) => parse_sqlite_constraint_columns(c)
          None => []
        }
        if cols.length() > 0 {
          let matches : Array[ManagedConstraintSpec] = []
          for mc in managed_constraints {
            match mc.kind {
              ManagedConstraintKind::Unique
              | ManagedConstraintKind::PartialUnique =>
                if string_arrays_equal(mc.columns, cols) {
                  matches.push(mc)
                }
              _ => ()
            }
          }
          if matches.length() == 1 {
            let mc = matches[0]
            return StorageError::UniqueConstraintViolation(
              entity=record_name,
              constraint=mc.constraint_name,
              violation_code=mc.violation_code,
              message~,
            )
          } else if matches.length() > 1 {
            for mc in matches {
              match mc.where_clause {
                Some(expr) =>
                  if eval_constraint_bool_exp(expr, row_fields) {
                    return StorageError::UniqueConstraintViolation(
                      entity=record_name,
                      constraint=mc.constraint_name,
                      violation_code=mc.violation_code,
                      message~,
                    )
                  }
                None =>
                  return StorageError::UniqueConstraintViolation(
                    entity=record_name,
                    constraint=mc.constraint_name,
                    violation_code=mc.violation_code,
                    message~,
                  )
              }
            }
            let mc = matches[0]
            return StorageError::UniqueConstraintViolation(
              entity=record_name,
              constraint=mc.constraint_name,
              violation_code=mc.violation_code,
              message~,
            )
          }
        }
      }
      StorageError::Driver(err)
    }
    @driver.DriverError::NotNullViolation(column~, message~) => {
      match column {
        Some(raw_col) => {
          let bare = strip_table_prefix(raw_col)
          for mc in managed_constraints {
            if mc.kind == ManagedConstraintKind::NonNull &&
              mc.columns.length() == 1 &&
              mc.columns[0] == bare {
              let prop_name = if mc.properties.length() > 0 {
                mc.properties[0]
              } else {
                bare
              }
              return StorageError::NonNullConstraintViolation(
                entity=record_name,
                constraint=mc.constraint_name,
                property=prop_name,
                violation_code=mc.violation_code,
                message~,
              )
            }
          }
        }
        None => ()
      }
      StorageError::Driver(err)
    }
    @driver.DriverError::CheckViolation(constraint~, message~) => {
      for mc in managed_constraints {
        if mc.kind == ManagedConstraintKind::NonNull &&
          (
            constraint == Some(mc.physical_name) ||
            message.contains(mc.physical_name)
          ) {
          let prop_name = if mc.properties.length() > 0 {
            mc.properties[0]
          } else if mc.columns.length() > 0 {
            mc.columns[0]
          } else {
            ""
          }
          return StorageError::NonNullConstraintViolation(
            entity=record_name,
            constraint=mc.constraint_name,
            property=prop_name,
            violation_code=mc.violation_code,
            message~,
          )
        }
      }
      StorageError::Driver(err)
    }
    @driver.DriverError::QueryFailed(sqlstate~, message~) => {
      let is_check_err = sqlstate == Some("23514") ||
        sqlstate == Some("SQLITE_275") ||
        message.contains("CHECK constraint failed") ||
        message.contains("violates check constraint")
      if is_check_err {
        for mc in managed_constraints {
          if mc.kind == ManagedConstraintKind::NonNull &&
            message.contains(mc.physical_name) {
            let prop_name = if mc.properties.length() > 0 {
              mc.properties[0]
            } else if mc.columns.length() > 0 {
              mc.columns[0]
            } else {
              ""
            }
            return StorageError::NonNullConstraintViolation(
              entity=record_name,
              constraint=mc.constraint_name,
              property=prop_name,
              violation_code=mc.violation_code,
              message~,
            )
          }
        }
      }
      StorageError::Driver(err)
    }
    _ => StorageError::Driver(err)
  }
}
