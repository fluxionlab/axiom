///|
fn col_type_for_dialect(
  col : ColumnMapping,
  dialect : @driver.Dialect,
) -> String {
  match dialect {
    @driver.Dialect::Sqlite => col.sqlite_type
    @driver.Dialect::Postgres => col.postgres_type
  }
}

///|
/// Normalizes a `SqlValue` according to the logical column kind so that
/// SQLite `0`/`1` integers and `Bool` values compare and decode consistently.
fn normalize_value_for_column(
  col : ColumnMapping,
  val : @driver.SqlValue,
) -> @driver.SqlValue {
  match (col.logical_kind, val) {
    (_, @driver.SqlValue::Null) => @driver.SqlValue::Null
    (ColumnLogicalKind::Bool, @driver.SqlValue::Int(0L)) =>
      @driver.SqlValue::Bool(false)
    (ColumnLogicalKind::Bool, @driver.SqlValue::Int(1L)) =>
      @driver.SqlValue::Bool(true)
    (ColumnLogicalKind::Bool, @driver.SqlValue::Bool(b)) =>
      @driver.SqlValue::Bool(b)
    (ColumnLogicalKind::Float, @driver.SqlValue::Int(i)) =>
      @driver.SqlValue::Float(i.to_double())
    _ => val
  }
}

///|
/// Decodes a driver `SqlRow` into a normalized field map keyed by logical property name.
fn decode_row_to_fields(
  col_by_prop : Map[String, ColumnMapping],
  row : @driver.SqlRow,
) -> Map[String, @driver.SqlValue] {
  let fields : Map[String, @driver.SqlValue] = Map([])
  for i = 0; i < row.columns.length(); i = i + 1 {
    if i < row.values.length() {
      let prop_name = row.columns[i]
      let raw = row.values[i]
      let normalized = match col_by_prop.get(prop_name) {
        Some(col) => normalize_value_for_column(col, raw)
        None => raw
      }
      fields.set(prop_name, normalized)
    }
  }
  fields
}

///|
fn is_fk_on_outer(rel : RelationMapping, direction : RelationDirection) -> Bool {
  match (rel.cardinality, direction) {
    (@core.Cardinality::ManyToOne, RelationDirection::SourceToTarget)
    | (@core.Cardinality::OneToOne, RelationDirection::SourceToTarget)
    | (@core.Cardinality::OneToMany, RelationDirection::TargetToSource) => true
    _ => false
  }
}

///|
/// Returns physical entity names sorted in deterministic foreign-key topological order
/// (referenced parent tables before referencing child tables). Self-references are permitted
/// inline; any remaining mutual FK cycle members are appended in declaration order and
/// resolved via deferred PostgreSQL `ALTER TABLE ... ADD CONSTRAINT ... FOREIGN KEY` statements.
pub fn ERStorage::entity_creation_order(self : ERStorage) -> Array[String] {
  let order = self.table_map.entity_order
  let n = order.length()
  let idx_by_table : Map[String, Int32] = Map([])
  for i = 0; i < n; i = i + 1 {
    match self.table_map.entities.get(order[i]) {
      Some(m) => idx_by_table.set(m.table_name, i)
      None => ()
    }
  }
  let dependents : Array[Array[Int32]] = []
  let in_degree : Array[Int32] = Array::make(n, 0)
  for _i = 0; _i < n; _i = _i + 1 {
    dependents.push([])
  }
  for i = 0; i < n; i = i + 1 {
    match self.table_map.entities.get(order[i]) {
      Some(m) => {
        let seen_parents : Map[Int32, Bool] = Map([])
        for col in m.columns {
          match col.references_table {
            Some(ref_table) if ref_table != m.table_name =>
              match idx_by_table.get(ref_table) {
                Some(p_idx) if !seen_parents.contains(p_idx) => {
                  seen_parents.set(p_idx, true)
                  dependents[p_idx].push(i)
                  in_degree[i] = in_degree[i] + 1
                }
                _ => ()
              }
            _ => ()
          }
        }
      }
      None => ()
    }
  }
  // Deterministic Kahn sort: always pick the ready node with smallest original index
  let placed : Array[Bool] = Array::make(n, false)
  let out : Array[String] = []
  let mut progress = true
  while progress {
    progress = false
    for i = 0; i < n; i = i + 1 {
      if !placed[i] && in_degree[i] == 0 {
        placed[i] = true
        out.push(order[i])
        for child in dependents[i] {
          in_degree[child] = in_degree[child] - 1
        }
        progress = true
        break
      }
    }
  }
  // Append any remaining mutual FK cycle nodes in declaration order
  for i = 0; i < n; i = i + 1 {
    if !placed[i] {
      out.push(order[i])
    }
  }
  out
}

///|
fn ERStorage::compile_deferred_fk_sql(
  self : ERStorage,
  table_name : String,
  column_name : String,
  ref_table : String,
) -> String {
  let con_name = managed_deferred_fk_name(table_name, column_name, ref_table)
  let lit_name = "'" + con_name.replace_all(old="'", new="''") + "'"
  "DO $$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = " +
  lit_name +
  ") THEN ALTER TABLE " +
  self.dialect.quote_identifier(table_name) +
  " ADD CONSTRAINT " +
  self.dialect.quote_identifier(con_name) +
  " FOREIGN KEY (" +
  self.dialect.quote_identifier(column_name) +
  ") REFERENCES " +
  self.dialect.quote_identifier(ref_table) +
  "(" +
  self.dialect.quote_identifier("id") +
  "); END IF; END $$;"
}

///|
fn ERStorage::compile_create_table_sql(
  self : ERStorage,
  mapping : EntityMapping,
  created_tables : Map[String, Bool],
  deferred_fks : Array[(String, String, String)],
) -> String raise StorageError {
  self.schema_dialect.validate_identifier_length("table", mapping.table_name)
  let parts : Array[String] = []
  for col in mapping.columns {
    self.schema_dialect.validate_identifier_length("column", col.column_name)
    let qcol = self.dialect.quote_identifier(col.column_name)
    let typ = col_type_for_dialect(col, self.dialect)
    let mut def = qcol + " " + typ
    if col.is_primary_key {
      def = def + " PRIMARY KEY"
    } else if !col.nullable {
      def = def + " NOT NULL"
    }
    match col.references_table {
      Some(ref_table) => {
        let can_inline = self.dialect == @driver.Dialect::Sqlite ||
          ref_table == mapping.table_name ||
          created_tables.contains(ref_table)
        if can_inline {
          def = def +
            " REFERENCES " +
            self.dialect.quote_identifier(ref_table) +
            "(" +
            self.dialect.quote_identifier("id") +
            ")"
        } else {
          deferred_fks.push((mapping.table_name, col.column_name, ref_table))
        }
      }
      None => ()
    }
    parts.push(def)
  }
  for mc in mapping.managed_constraints {
    if mc.kind == ManagedConstraintKind::NonNull {
      let check_clause = compile_managed_constraint_ddl(
        self.schema_dialect,
        mc,
        mapping.column_by_property,
      )
      parts.push(check_clause)
    }
  }
  "CREATE TABLE IF NOT EXISTS " +
  self.dialect.quote_identifier(mapping.table_name) +
  " (" +
  parts.join(", ") +
  ")"
}

///|
fn ERStorage::compile_entity_indexes_sql(
  self : ERStorage,
  mapping : EntityMapping,
) -> Array[String] raise StorageError {
  let ddls : Array[String] = []
  let qtable = self.dialect.quote_identifier(mapping.table_name)
  for mc in mapping.managed_constraints {
    if mc.object_type == ManagedConstraintObjectType::Index {
      ddls.push(
        compile_managed_constraint_ddl(
          self.schema_dialect,
          mc,
          mapping.column_by_property,
        ),
      )
    }
  }
  for pair in mapping.unique_indexes {
    let (idx_name, cols) = pair
    let safe_name = self.schema_dialect.bounded_index_name("uq", idx_name)
    let qcols = cols.map(fn(c) { self.dialect.quote_identifier(c) })
    ddls.push(
      "CREATE UNIQUE INDEX IF NOT EXISTS " +
      self.dialect.quote_identifier(safe_name) +
      " ON " +
      qtable +
      " (" +
      qcols.join(", ") +
      ")",
    )
  }
  for pair in mapping.fk_indexes {
    let (idx_name, col_name) = pair
    let safe_name = self.schema_dialect.bounded_index_name("idx", idx_name)
    ddls.push(
      "CREATE INDEX IF NOT EXISTS " +
      self.dialect.quote_identifier(safe_name) +
      " ON " +
      qtable +
      " (" +
      self.dialect.quote_identifier(col_name) +
      ")",
    )
  }
  ddls
}

///|
fn ERStorage::compile_join_table_sql(
  self : ERStorage,
  rel : RelationMapping,
) -> Array[String] raise StorageError {
  match rel.layout {
    RelationLayout::InlineForeignKey(..) => []
    RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
      self.schema_dialect.validate_identifier_length("join table", table_name)
      let parts : Array[String] = []
      for col in rel.columns {
        self.schema_dialect.validate_identifier_length(
          "column",
          col.column_name,
        )
        let qcol = self.dialect.quote_identifier(col.column_name)
        let typ = col_type_for_dialect(col, self.dialect)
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
              self.dialect.quote_identifier(ref_table) +
              "(" +
              self.dialect.quote_identifier("id") +
              ")"
          None => ()
        }
        parts.push(def)
      }
      parts.push(
        "UNIQUE (" +
        self.dialect.quote_identifier(source_column) +
        ", " +
        self.dialect.quote_identifier(target_column) +
        ")",
      )
      let qtable = self.dialect.quote_identifier(table_name)
      let create_sql = "CREATE TABLE IF NOT EXISTS " +
        qtable +
        " (" +
        parts.join(", ") +
        ")"
      let src_unique = rel.cardinality == @core.Cardinality::OneToOne ||
        rel.cardinality == @core.Cardinality::ManyToOne
      let tgt_unique = rel.cardinality == @core.Cardinality::OneToOne ||
        rel.cardinality == @core.Cardinality::OneToMany
      let src_idx_name = self.schema_dialect.bounded_index_name(
        if src_unique {
          "uq"
        } else {
          "idx"
        },
        (if src_unique { "uq_" } else { "idx_" }) + table_name + "_source",
      )
      let tgt_idx_name = self.schema_dialect.bounded_index_name(
        if tgt_unique {
          "uq"
        } else {
          "idx"
        },
        (if tgt_unique { "uq_" } else { "idx_" }) + table_name + "_target",
      )
      let idx_src = (if src_unique {
          "CREATE UNIQUE INDEX IF NOT EXISTS "
        } else {
          "CREATE INDEX IF NOT EXISTS "
        }) +
        self.dialect.quote_identifier(src_idx_name) +
        " ON " +
        qtable +
        " (" +
        self.dialect.quote_identifier(source_column) +
        ")"
      let idx_tgt = (if tgt_unique {
          "CREATE UNIQUE INDEX IF NOT EXISTS "
        } else {
          "CREATE INDEX IF NOT EXISTS "
        }) +
        self.dialect.quote_identifier(tgt_idx_name) +
        " ON " +
        qtable +
        " (" +
        self.dialect.quote_identifier(target_column) +
        ")"
      let out : Array[String] = [create_sql, idx_src, idx_tgt]
      if rel.is_symmetric && rel.source_entity == rel.target_entity {
        let sym_idx_name = self.schema_dialect.bounded_index_name(
          "uq_sym",
          "uq_sym_" + table_name,
        )
        let qsrc = self.dialect.quote_identifier(source_column)
        let qtgt = self.dialect.quote_identifier(target_column)
        let sym_expr = match self.dialect {
          @driver.Dialect::Sqlite =>
            "min(" + qsrc + ", " + qtgt + "), max(" + qsrc + ", " + qtgt + ")"
          @driver.Dialect::Postgres =>
            "LEAST(" +
            qsrc +
            ", " +
            qtgt +
            "), GREATEST(" +
            qsrc +
            ", " +
            qtgt +
            ")"
        }
        out.push(
          "CREATE UNIQUE INDEX IF NOT EXISTS " +
          self.dialect.quote_identifier(sym_idx_name) +
          " ON " +
          qtable +
          " (" +
          sym_expr +
          ")",
        )
      }
      for mc in rel.managed_constraints {
        if mc.object_type == ManagedConstraintObjectType::Index {
          out.push(
            compile_managed_constraint_ddl(
              self.schema_dialect,
              mc,
              rel.column_by_property,
            ),
          )
        }
      }
      out
    }
  }
}

///|
fn ERStorage::qualified_col(
  self : ERStorage,
  alias_name : String,
  column_name : String,
) -> String {
  self.dialect.quote_identifier(alias_name) +
  "." +
  self.dialect.quote_identifier(column_name)
}

///|
fn ERStorage::compile_match_exp_with_alias(
  self : ERStorage,
  mapping : EntityMapping,
  exp : MatchExp,
  alias_name : String,
  params : Array[@driver.SqlValue],
  next_alias : Int32,
) -> (String, Int32) raise StorageError {
  match exp {
    MatchExp::All => ("1 = 1", next_alias)
    MatchExp::Eq(field, val) => {
      let col = require_column(mapping, field)
      let qcol = self.qualified_col(alias_name, col.column_name)
      match val {
        @driver.SqlValue::Null => (qcol + " IS NULL", next_alias)
        _ => {
          params.push(normalize_value_for_column(col, val))
          (qcol + " = " + self.dialect.placeholder(params.length()), next_alias)
        }
      }
    }
    MatchExp::Ne(field, val) => {
      let col = require_column(mapping, field)
      let qcol = self.qualified_col(alias_name, col.column_name)
      match val {
        @driver.SqlValue::Null => (qcol + " IS NOT NULL", next_alias)
        _ => {
          params.push(normalize_value_for_column(col, val))
          (
            qcol + " <> " + self.dialect.placeholder(params.length()),
            next_alias,
          )
        }
      }
    }
    MatchExp::Gt(field, val) => {
      let col = require_column(mapping, field)
      if val.is_null() {
        raise StorageError::InvalidQuery(
          "Gt operator does not accept Null on " +
          mapping.entity_name +
          "." +
          field,
        )
      }
      params.push(normalize_value_for_column(col, val))
      (
        self.qualified_col(alias_name, col.column_name) +
        " > " +
        self.dialect.placeholder(params.length()),
        next_alias,
      )
    }
    MatchExp::Gte(field, val) => {
      let col = require_column(mapping, field)
      if val.is_null() {
        raise StorageError::InvalidQuery(
          "Gte operator does not accept Null on " +
          mapping.entity_name +
          "." +
          field,
        )
      }
      params.push(normalize_value_for_column(col, val))
      (
        self.qualified_col(alias_name, col.column_name) +
        " >= " +
        self.dialect.placeholder(params.length()),
        next_alias,
      )
    }
    MatchExp::Lt(field, val) => {
      let col = require_column(mapping, field)
      if val.is_null() {
        raise StorageError::InvalidQuery(
          "Lt operator does not accept Null on " +
          mapping.entity_name +
          "." +
          field,
        )
      }
      params.push(normalize_value_for_column(col, val))
      (
        self.qualified_col(alias_name, col.column_name) +
        " < " +
        self.dialect.placeholder(params.length()),
        next_alias,
      )
    }
    MatchExp::Lte(field, val) => {
      let col = require_column(mapping, field)
      if val.is_null() {
        raise StorageError::InvalidQuery(
          "Lte operator does not accept Null on " +
          mapping.entity_name +
          "." +
          field,
        )
      }
      params.push(normalize_value_for_column(col, val))
      (
        self.qualified_col(alias_name, col.column_name) +
        " <= " +
        self.dialect.placeholder(params.length()),
        next_alias,
      )
    }
    MatchExp::IsNull(field) => {
      let col = require_column(mapping, field)
      (self.qualified_col(alias_name, col.column_name) + " IS NULL", next_alias)
    }
    MatchExp::IsNotNull(field) => {
      let col = require_column(mapping, field)
      (
        self.qualified_col(alias_name, col.column_name) + " IS NOT NULL",
        next_alias,
      )
    }
    MatchExp::In(field, values) => {
      let col = require_column(mapping, field)
      let qcol = self.qualified_col(alias_name, col.column_name)
      if values.length() == 0 {
        return ("1 = 0", next_alias)
      }
      let non_null_placeholders : Array[String] = []
      let mut has_null = false
      for v in values {
        match v {
          @driver.SqlValue::Null => has_null = true
          _ => {
            params.push(normalize_value_for_column(col, v))
            non_null_placeholders.push(
              self.dialect.placeholder(params.length()),
            )
          }
        }
      }
      if non_null_placeholders.length() == 0 {
        (qcol + " IS NULL", next_alias)
      } else if has_null {
        (
          "((" +
          qcol +
          " IN (" +
          non_null_placeholders.join(", ") +
          ")) OR (" +
          qcol +
          " IS NULL))",
          next_alias,
        )
      } else {
        (qcol + " IN (" + non_null_placeholders.join(", ") + ")", next_alias)
      }
    }
    MatchExp::RelationMatch(rel_prop, inner_match) => {
      let endpoint = self.require_relation_endpoint(
        mapping.entity_name,
        rel_prop,
      )
      let rel_mapping = self.require_relation(endpoint.relation_name)
      let target_mapping = self.require_entity(endpoint.target_entity)
      let target_alias = "t" + next_alias.to_string()
      let (inner_sql, after_inner_alias) = self.compile_match_exp_with_alias(
        target_mapping,
        inner_match,
        target_alias,
        params,
        next_alias + 1,
      )
      match rel_mapping.layout {
        RelationLayout::InlineForeignKey(fk_column~, ..) => {
          let join_cond = if is_fk_on_outer(rel_mapping, endpoint.direction) {
            self.qualified_col(target_alias, "id") +
            " = " +
            self.qualified_col(alias_name, fk_column)
          } else {
            self.qualified_col(target_alias, fk_column) +
            " = " +
            self.qualified_col(alias_name, "id")
          }
          let sql = "EXISTS (SELECT 1 FROM " +
            self.dialect.quote_identifier(target_mapping.table_name) +
            " AS " +
            self.dialect.quote_identifier(target_alias) +
            " WHERE " +
            join_cond +
            " AND (" +
            inner_sql +
            "))"
          (sql, after_inner_alias)
        }
        RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
          let join_alias = "j" + after_inner_alias.to_string()
          let next_a = after_inner_alias + 1
          let sql = if rel_mapping.is_symmetric &&
            rel_mapping.source_entity == rel_mapping.target_entity {
            let cond_fwd = "(" +
              self.qualified_col(join_alias, source_column) +
              " = " +
              self.qualified_col(alias_name, "id") +
              " AND " +
              self.qualified_col(target_alias, "id") +
              " = " +
              self.qualified_col(join_alias, target_column) +
              ")"
            let cond_rev = "(" +
              self.qualified_col(join_alias, target_column) +
              " = " +
              self.qualified_col(alias_name, "id") +
              " AND " +
              self.qualified_col(target_alias, "id") +
              " = " +
              self.qualified_col(join_alias, source_column) +
              ")"
            "EXISTS (SELECT 1 FROM " +
            self.dialect.quote_identifier(table_name) +
            " AS " +
            self.dialect.quote_identifier(join_alias) +
            " INNER JOIN " +
            self.dialect.quote_identifier(target_mapping.table_name) +
            " AS " +
            self.dialect.quote_identifier(target_alias) +
            " ON (" +
            cond_fwd +
            " OR " +
            cond_rev +
            ") WHERE (" +
            inner_sql +
            "))"
          } else {
            let (outer_col, target_col) = match endpoint.direction {
              RelationDirection::SourceToTarget =>
                (source_column, target_column)
              RelationDirection::TargetToSource =>
                (target_column, source_column)
            }
            "EXISTS (SELECT 1 FROM " +
            self.dialect.quote_identifier(table_name) +
            " AS " +
            self.dialect.quote_identifier(join_alias) +
            " INNER JOIN " +
            self.dialect.quote_identifier(target_mapping.table_name) +
            " AS " +
            self.dialect.quote_identifier(target_alias) +
            " ON " +
            self.qualified_col(target_alias, "id") +
            " = " +
            self.qualified_col(join_alias, target_col) +
            " WHERE " +
            self.qualified_col(join_alias, outer_col) +
            " = " +
            self.qualified_col(alias_name, "id") +
            " AND (" +
            inner_sql +
            "))"
          }
          (sql, next_a)
        }
      }
    }
    MatchExp::And(left, right) => {
      let (l, n1) = self.compile_match_exp_with_alias(
        mapping, left, alias_name, params, next_alias,
      )
      let (r, n2) = self.compile_match_exp_with_alias(
        mapping, right, alias_name, params, n1,
      )
      ("(" + l + " AND " + r + ")", n2)
    }
    MatchExp::Or(left, right) => {
      let (l, n1) = self.compile_match_exp_with_alias(
        mapping, left, alias_name, params, next_alias,
      )
      let (r, n2) = self.compile_match_exp_with_alias(
        mapping, right, alias_name, params, n1,
      )
      ("(" + l + " OR " + r + ")", n2)
    }
    MatchExp::Not(inner) => {
      let (s, n1) = self.compile_match_exp_with_alias(
        mapping, inner, alias_name, params, next_alias,
      )
      ("(NOT (" + s + "))", n1)
    }
  }
}

///|
fn expand_field_list(
  mapping : EntityMapping,
  fields : Array[String],
  label : String,
) -> Array[String] raise StorageError {
  if fields.length() == 0 {
    raise StorageError::InvalidQuery(label + " must not be empty")
  }
  let out : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  for f in fields {
    if f == "*" {
      for col in mapping.columns {
        if !seen.contains(col.property_name) {
          seen.set(col.property_name, true)
          out.push(col.property_name)
        }
      }
    } else {
      let col = require_column(mapping, f)
      if !seen.contains(col.property_name) {
        seen.set(col.property_name, true)
        out.push(col.property_name)
      }
    }
  }
  out
}

///|
fn ERStorage::build_select_sql_for_props(
  self : ERStorage,
  mapping : EntityMapping,
  prop_names : Array[String],
  match_exp : MatchExp,
  limit~ : Int32? = None,
  for_update~ : Bool = false,
) -> (String, Array[@driver.SqlValue]) raise StorageError {
  let root_alias = "t0"
  let selected_cols : Array[String] = []
  for prop_name in prop_names {
    let col = require_column(mapping, prop_name)
    selected_cols.push(
      self.qualified_col(root_alias, col.column_name) +
      " AS " +
      self.dialect.quote_identifier(col.property_name),
    )
  }
  let params : Array[@driver.SqlValue] = []
  let (where_sql, _) = self.compile_match_exp_with_alias(
    mapping, match_exp, root_alias, params, 1,
  )
  let limit_sql = match limit {
    None => ""
    Some(n) => {
      if n < 0 {
        raise StorageError::InvalidQuery("query limit must be non-negative")
      }
      " LIMIT " + n.to_string()
    }
  }
  let lock_sql = if for_update && self.dialect == @driver.Dialect::Postgres {
    " FOR UPDATE"
  } else {
    ""
  }
  let sql = "SELECT " +
    selected_cols.join(", ") +
    " FROM " +
    self.dialect.quote_identifier(mapping.table_name) +
    " AS " +
    self.dialect.quote_identifier(root_alias) +
    " WHERE " +
    where_sql +
    " ORDER BY " +
    self.qualified_col(root_alias, "id") +
    " ASC" +
    limit_sql +
    lock_sql
  (sql, params)
}
