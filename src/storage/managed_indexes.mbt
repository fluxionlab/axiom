///|
/// Provenance of a compiled secondary index on a physical entity or relation table.
#derive(Eq, Debug)
pub(all) enum ManagedIndexSource {
  Explicit
  Inferred(reason~ : String)
  KeyedProjection(binding_id~ : String)
}

///|
/// Compiled descriptor of a secondary index (explicit `IndexSpec`, Pass 5 inferred index,
/// or `KeyedProjectionSpec.key_properties` automatic unique index).
#derive(Eq, Debug)
pub(all) struct ManagedIndexSpec {
  record_name : String
  table_name : String
  index_name : String
  physical_name : String
  properties : Array[String]
  columns : Array[String]
  unique : Bool
  where_clause : @core.BoolExp?
  index_method : @core.IndexMethod
  source : ManagedIndexSource
  skip_if_unsupported : Bool
}

///|
/// Returns whether `dialect` natively supports creating secondary indexes with `method_`.
pub fn is_index_method_supported(
  dialect : @driver.Dialect,
  method_ : @core.IndexMethod,
) -> Bool {
  match (dialect, method_) {
    (_, @core.IndexMethod::BTree) => true
    (@driver.Dialect::Postgres, @core.IndexMethod::Gin) => true
    (@driver.Dialect::Postgres, @core.IndexMethod::Hnsw(..)) => true
    (@driver.Dialect::Sqlite, @core.IndexMethod::Gin) => false
    (@driver.Dialect::Sqlite, @core.IndexMethod::Hnsw(..)) => false
  }
}

///|
/// Returns `true` when `spec` uses an index method unsupported by `dialect` AND
/// either per-index `spec.skip_if_unsupported` or runtime-level `ignore_unsupported_index_methods`
/// is enabled.
pub fn should_skip_managed_index(
  dialect : @driver.Dialect,
  spec : ManagedIndexSpec,
  ignore_unsupported_index_methods : Bool,
) -> Bool {
  !is_index_method_supported(dialect, spec.index_method) &&
  (spec.skip_if_unsupported || ignore_unsupported_index_methods)
}

///|
/// Deterministic, readable physical secondary index name (prefixed with `idx_`, bounded to
/// <= 63 UTF-8 bytes with readable UTF-8 prefix truncation + 12-char SHA-256 short hash).
/// Publicly exported for reuse by `fluxionlab/axiom/migration`.
pub fn managed_index_name(table_name : String, index_name : String) -> String {
  if index_name.has_prefix("idx_" + table_name + "_") ||
    index_name.has_prefix("idx_inf_" + table_name + "_") ||
    index_name.has_prefix("idx_kp_" + table_name + "_") {
    readable_physical_identifier("", index_name)
  } else if index_name.has_prefix("idx_") {
    readable_physical_identifier(
      "idx",
      table_name + "_" + index_name[4:].to_owned(),
    )
  } else {
    readable_physical_identifier("idx", table_name + "_" + index_name)
  }
}

///|
/// Deterministic, readable physical unique index name for `KeyedProjectionSpec.key_properties`
/// (prefixed with `idx_kp_`, bounded to <= 63 UTF-8 bytes).
pub fn managed_keyed_projection_index_name(
  table_name : String,
  columns : Array[String],
) -> String {
  readable_physical_identifier("idx_kp", table_name + "_" + columns.join("_"))
}

///|
fn hnsw_vector_op_class(metric : @core.VectorMetric) -> String {
  match metric {
    @core.VectorMetric::L2 => "vector_l2_ops"
    @core.VectorMetric::Cosine => "vector_cosine_ops"
    @core.VectorMetric::InnerProduct => "vector_ip_ops"
  }
}

///|
/// Compiles a `ManagedIndexSpec` into its dialect-specific `CREATE [UNIQUE] INDEX` SQL DDL.
/// - `BTree`: natively compiled on both SQLite and PostgreSQL (including `UNIQUE` and partial `WHERE`).
/// - `Gin`: natively compiled as `USING gin (...)` on PostgreSQL; raises `StorageError::Unsupported` on SQLite.
/// - `Hnsw`: compiled as `USING hnsw (<col> <op_class>) WITH (m = ..., ef_construction = ...)` on PostgreSQL;
///   raises `StorageError::Unsupported` on SQLite.
/// Publicly exported for reuse by `fluxionlab/axiom/migration`.
pub fn compile_managed_index_ddl(
  dialect : SchemaDialect,
  spec : ManagedIndexSpec,
  col_by_prop : Map[String, ColumnMapping],
) -> String raise StorageError {
  if spec.columns.length() == 0 {
    raise StorageError::InvalidQuery(
      "index '" +
      spec.index_name +
      "' on '" +
      spec.table_name +
      "' has no columns",
    )
  }
  dialect.validate_identifier_length("index", spec.physical_name)
  let if_not_exists = if dialect.supports_create_index_if_not_exists {
    " IF NOT EXISTS"
  } else {
    ""
  }
  let where_sql = match spec.where_clause {
    Some(expr) =>
      " WHERE " +
      compile_constraint_bool_exp(dialect, col_by_prop, spec.record_name, expr)
    None => ""
  }
  match spec.index_method {
    @core.IndexMethod::BTree => {
      let unique_kw = if spec.unique { "UNIQUE " } else { "" }
      let qcols = spec.columns.map(fn(c) { dialect.quote_identifier(c) })
      "CREATE " +
      unique_kw +
      "INDEX" +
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
    @core.IndexMethod::Gin =>
      match dialect.dialect {
        @driver.Dialect::Sqlite =>
          raise StorageError::Unsupported(
            "SQLite does not support GIN index '" +
            spec.index_name +
            "' on '" +
            spec.table_name +
            "'",
          )
        @driver.Dialect::Postgres => {
          if spec.unique {
            raise StorageError::InvalidQuery(
              "GIN index '" + spec.index_name + "' cannot be UNIQUE",
            )
          }
          let qcols = spec.columns.map(fn(c) { dialect.quote_identifier(c) })
          "CREATE INDEX" +
          if_not_exists +
          " " +
          dialect.quote_identifier(spec.physical_name) +
          " ON " +
          dialect.quote_identifier(spec.table_name) +
          " USING gin (" +
          qcols.join(", ") +
          ")" +
          where_sql
        }
      }
    @core.IndexMethod::Hnsw(metric~, m~, ef_construction~) =>
      match dialect.dialect {
        @driver.Dialect::Sqlite =>
          raise StorageError::Unsupported(
            "SQLite does not support HNSW vector index '" +
            spec.index_name +
            "' on '" +
            spec.table_name +
            "'",
          )
        @driver.Dialect::Postgres => {
          if spec.unique {
            raise StorageError::InvalidQuery(
              "HNSW index '" + spec.index_name + "' cannot be UNIQUE",
            )
          }
          if spec.columns.length() != 1 {
            raise StorageError::InvalidQuery(
              "HNSW index '" +
              spec.index_name +
              "' must target exactly one column",
            )
          }
          let op_class = hnsw_vector_op_class(metric)
          "CREATE INDEX" +
          if_not_exists +
          " " +
          dialect.quote_identifier(spec.physical_name) +
          " ON " +
          dialect.quote_identifier(spec.table_name) +
          " USING hnsw (" +
          dialect.quote_identifier(spec.columns[0]) +
          " " +
          op_class +
          ") WITH (m = " +
          m.to_string() +
          ", ef_construction = " +
          ef_construction.to_string() +
          ")" +
          where_sql
        }
      }
  }
}
