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
    (ColumnLogicalKind::Bool, @driver.SqlValue::Int(n)) =>
      @driver.SqlValue::Bool(n != 0L)
    (ColumnLogicalKind::Bool, @driver.SqlValue::Bool(b)) =>
      @driver.SqlValue::Bool(b)
    (ColumnLogicalKind::Float, @driver.SqlValue::Int(i)) =>
      @driver.SqlValue::Float(i.to_double())
    _ => val
  }
}

///|
/// Encodes a logical `SqlValue` into its physical database representation,
/// invoking any registered custom `PropertyTypeCodec.to_db` for custom columns.
/// `of` and `id` are the row the value is for, to be told if it cannot be kept;
/// `id` is empty if it is not known.
fn ERStorage::encode_value_for_column(
  self : ERStorage,
  col : ColumnMapping,
  val : @driver.SqlValue,
  of~ : String,
  id~ : String,
) -> @driver.SqlValue raise StorageError {
  match col.logical_kind {
    ColumnLogicalKind::Decimal(precision~, scale~) =>
      encode_decimal_for_column(self.dialect, val, precision, scale)
    ColumnLogicalKind::Custom(type_name) =>
      if val.is_null() {
        @driver.SqlValue::Null
      } else {
        match self.property_types.get(type_name) {
          Some(codec) =>
            match codec.to_db {
              Some(to_db_fn) => to_db_fn(val, self.dialect)
              None => val
            }
          None => val
        }
      }
    ColumnLogicalKind::Json => {
      // Read back, it would not be taken for JSON.
      if val is Text(text) && @text.json_text_is_too_deep(text) {
        raise StorageError::InvalidRecord(
          "the JSON given for '\{col.property_name}' of \{row_named(of, id)} \{@text.too_deep}",
        )
      }
      val
    }
    _ => normalize_value_for_column(col, val)
  }
}

///|
fn row_named(of : String, id : String) -> String {
  if id == "" {
    "a row of '\{of}'"
  } else {
    "the row '\{id}' of '\{of}'"
  }
}

///|
/// The id of the one row `match_exp` is for, if it says so itself.
fn id_asked_for(match_exp : MatchExp) -> String {
  match match_exp {
    Eq("id", Text(id)) => id
    And(_, _) => {
      for term in match_exp.terms() {
        if term is Eq("id", Text(id)) {
          return id
        }
      }
      ""
    }
    _ => ""
  }
}

///|
/// Decodes a physical database `SqlValue` into its logical representation,
/// invoking any registered custom `PropertyTypeCodec.from_db` for custom columns.
fn ERStorage::decode_value_for_column(
  self : ERStorage,
  col : ColumnMapping,
  val : @driver.SqlValue,
) -> @driver.SqlValue raise StorageError {
  match col.logical_kind {
    ColumnLogicalKind::Decimal(precision~, scale~) =>
      decode_decimal_for_column(self.dialect, val, precision, scale)
    ColumnLogicalKind::Custom(type_name) =>
      if val.is_null() {
        @driver.SqlValue::Null
      } else {
        match self.property_types.get(type_name) {
          Some(codec) =>
            match codec.from_db {
              Some(from_db_fn) => from_db_fn(val, self.dialect)
              None => val
            }
          None => val
        }
      }
    _ => normalize_value_for_column(col, val)
  }
}

///|
/// Encodes a query filter literal for binding against `col`, scaling `Decimal` parameters on SQLite.
fn ERStorage::encode_match_value_for_column(
  self : ERStorage,
  col : ColumnMapping,
  val : @driver.SqlValue,
) -> @driver.SqlValue raise StorageError {
  match col.logical_kind {
    ColumnLogicalKind::Decimal(precision~, scale~) =>
      encode_decimal_for_column(self.dialect, val, precision, scale)
    // A number that no `Float` is, asked of a column of them.
    ColumnLogicalKind::Float if val is Decimal(_) =>
      @driver.SqlValue::Float(parse_double_from_sql_value(val, "Float column"))
    _ => normalize_value_for_column(col, val)
  }
}

///|
fn find_column_by_physical_name(
  col_by_prop : Map[String, ColumnMapping],
  physical_col_name : String,
) -> ColumnMapping? {
  let mut matched : ColumnMapping? = None
  col_by_prop.each(fn(_prop, col) {
    if matched is None && col.column_name == physical_col_name {
      matched = Some(col)
    }
  })
  matched
}

///|
/// Decodes a driver `SqlRow` into a normalized & codec-decoded field map keyed by logical property name.
/// Resolves columns primarily by logical property alias and falls back to physical column name lookup
/// so unaliased queries or `RETURNING` projections still normalize every column's logical `SqlValue`.
fn ERStorage::decode_row_to_fields(
  self : ERStorage,
  col_by_prop : Map[String, ColumnMapping],
  row : @driver.SqlRow,
) -> Map[String, @driver.SqlValue] raise StorageError {
  let fields : Map[String, @driver.SqlValue] = Map([])
  for i = 0; i < row.columns.length(); i = i + 1 {
    if i < row.values.length() {
      let col_label = row.columns[i]
      let raw = row.values[i]
      match col_by_prop.get(col_label) {
        Some(col) =>
          fields.set(col.property_name, self.decode_value_for_column(col, raw))
        None =>
          match find_column_by_physical_name(col_by_prop, col_label) {
            Some(col) =>
              fields.set(
                col.property_name,
                self.decode_value_for_column(col, raw),
              )
            None => fields.set(col_label, raw)
          }
      }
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
    match col.logical_kind {
      ColumnLogicalKind::Decimal(precision~, scale~) =>
        check_decimal_dialect_support(self.dialect, precision, scale)
      _ => ()
    }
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
    if mc.object_type == ManagedConstraintObjectType::Check {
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
  ignore_unsupported_index_methods~ : Bool = false,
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
  let eff_ignore = self.ignore_unsupported_index_methods ||
    ignore_unsupported_index_methods
  for idx in mapping.indexes {
    if !should_skip_managed_index(self.dialect, idx, eff_ignore) {
      ddls.push(
        compile_managed_index_ddl(
          self.schema_dialect,
          idx,
          mapping.column_by_property,
        ),
      )
    }
  }
  ddls
}

///|
fn ERStorage::compile_join_table_sql(
  self : ERStorage,
  rel : RelationMapping,
  ignore_unsupported_index_methods~ : Bool = false,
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
        match col.logical_kind {
          ColumnLogicalKind::Decimal(precision~, scale~) =>
            check_decimal_dialect_support(self.dialect, precision, scale)
          _ => ()
        }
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
      if rel.has_discriminator {
        parts.push(
          "UNIQUE (" +
          self.dialect.quote_identifier(merged_type_column_name) +
          ", " +
          self.dialect.quote_identifier(source_column) +
          ", " +
          self.dialect.quote_identifier(target_column) +
          ")",
        )
      } else {
        parts.push(
          "UNIQUE (" +
          self.dialect.quote_identifier(source_column) +
          ", " +
          self.dialect.quote_identifier(target_column) +
          ")",
        )
      }
      for mc in rel.managed_constraints {
        if mc.object_type == ManagedConstraintObjectType::Check {
          let check_clause = compile_managed_constraint_ddl(
            self.schema_dialect,
            mc,
            rel.column_by_property,
          )
          parts.push(check_clause)
        }
      }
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
      let src_cols = if src_unique && rel.has_discriminator {
        self.dialect.quote_identifier(merged_type_column_name) +
        ", " +
        self.dialect.quote_identifier(source_column)
      } else {
        self.dialect.quote_identifier(source_column)
      }
      let tgt_cols = if tgt_unique && rel.has_discriminator {
        self.dialect.quote_identifier(merged_type_column_name) +
        ", " +
        self.dialect.quote_identifier(target_column)
      } else {
        self.dialect.quote_identifier(target_column)
      }
      let idx_src = (if src_unique {
          "CREATE UNIQUE INDEX IF NOT EXISTS "
        } else {
          "CREATE INDEX IF NOT EXISTS "
        }) +
        self.dialect.quote_identifier(src_idx_name) +
        " ON " +
        qtable +
        " (" +
        src_cols +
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
        tgt_cols +
        ")"
      let out : Array[String] = [create_sql, idx_src, idx_tgt]
      if rel.has_discriminator {
        let type_idx_name = self.schema_dialect.bounded_index_name(
          "idx",
          "idx_" + table_name + "_" + merged_type_column_name,
        )
        out.push(
          "CREATE INDEX IF NOT EXISTS " +
          self.dialect.quote_identifier(type_idx_name) +
          " ON " +
          qtable +
          " (" +
          self.dialect.quote_identifier(merged_type_column_name) +
          ")",
        )
      }
      if rel.is_symmetric && rel.source_entity == rel.target_entity {
        let sym_idx_name = self.schema_dialect.bounded_index_name(
          "uq_sym",
          "uq_sym_" + table_name,
        )
        let qsrc = self.dialect.quote_identifier(source_column)
        let qtgt = self.dialect.quote_identifier(target_column)
        let sym_pair = match self.dialect {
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
        let sym_expr = if rel.has_discriminator {
          self.dialect.quote_identifier(merged_type_column_name) +
          ", " +
          sym_pair
        } else {
          sym_pair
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
      let eff_ignore = self.ignore_unsupported_index_methods ||
        ignore_unsupported_index_methods
      for idx in rel.indexes {
        if !should_skip_managed_index(self.dialect, idx, eff_ignore) {
          out.push(
            compile_managed_index_ddl(
              self.schema_dialect,
              idx,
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
fn split_field_path(path : String) -> Array[String] raise StorageError {
  if path.length() == 0 {
    raise StorageError::InvalidQuery("field path must not be empty")
  }
  let parts : Array[String] = []
  for seg in path.split(".") {
    let s = seg.to_owned()
    if s.length() == 0 {
      raise StorageError::InvalidQuery(
        "field path '" + path + "' contains an empty segment",
      )
    }
    parts.push(s)
  }
  if parts.length() == 0 {
    raise StorageError::InvalidQuery("field path must not be empty")
  }
  parts
}

///|
fn escape_like_literal(s : String) -> String {
  let out = StringBuilder()
  for ch in s {
    if ch == '\\' || ch == '%' || ch == '_' {
      out.write_char('\\')
    }
    out.write_char(ch)
  }
  out.to_string()
}

///|
priv enum ResolvedScalarPath {
  DirectOrToOne(
    sql_expr~ : String,
    entity_name~ : String,
    col~ : ColumnMapping,
    next_alias~ : Int32,
  )
  ToManyChain(segments~ : Array[String], leaf_field~ : String)
}

///|
fn ERStorage::resolve_scalar_path(
  self : ERStorage,
  mapping : EntityMapping,
  field_path : String,
  alias_name : String,
  params : Array[@driver.SqlValue],
  next_alias : Int32,
) -> ResolvedScalarPath raise StorageError {
  let segs = split_field_path(field_path)
  if segs.length() == 1 {
    let col = require_column(mapping, segs[0])
    return ResolvedScalarPath::DirectOrToOne(
      sql_expr=self.qualified_col(alias_name, col.column_name),
      entity_name=mapping.entity_name,
      col~,
      next_alias~,
    )
  }
  if segs.length() > MAX_COMPILED_HOPS + 1 {
    raise StorageError::InvalidQuery(
      "a path goes from record to record more than \{MAX_COMPILED_HOPS} times",
    )
  }
  let rel_segs : Array[String] = []
  for i = 0; i < segs.length() - 1; i = i + 1 {
    rel_segs.push(segs[i])
  }
  let leaf_field = segs[segs.length() - 1]
  let hops : Array[
    (RelationEndpoint, RelationMapping, ViewMapping?, EntityMapping, MatchExp?),
  ] = []
  let mut cur_entity = mapping.entity_name
  let mut has_to_many = false
  for seg in rel_segs {
    let ep = self.require_relation_endpoint(cur_entity, seg)
    let (rel, rel_view_opt) = self.resolve_relation_target(ep.relation_name)
    let (target, target_view_match_opt) = self.resolve_entity_target(
      ep.target_entity,
    )
    if ep.is_to_many {
      has_to_many = true
    }
    hops.push((ep, rel, rel_view_opt, target, target_view_match_opt))
    cur_entity = ep.target_entity
  }
  let (final_mapping, _) = self.resolve_entity_target(cur_entity)
  let leaf_col = require_column(final_mapping, leaf_field)
  if has_to_many {
    return ResolvedScalarPath::ToManyChain(segments=rel_segs, leaf_field~)
  }
  // All hops are x:1: compile correlated scalar subquery preserving exact LEFT JOIN 3-valued NULL semantics
  // without adding JOINs to the outer FROM clause (guarantees zero duplicate root IDs).
  let mut cur_a = next_alias
  let (ep0, rel0, rel_view0, target0, target_view_match0) = hops[0]
  let t0_alias = "s" + cur_a.to_string()
  cur_a = cur_a + 1
  let where_parts : Array[String] = []
  let (from_sql, link0_alias_opt) : (String, String?) = match rel0.layout {
    RelationLayout::InlineForeignKey(fk_column~, ..) => {
      let from_s = "FROM " +
        self.dialect.quote_identifier(target0.table_name) +
        " AS " +
        self.dialect.quote_identifier(t0_alias)
      let cond_s = if is_fk_on_outer(rel0, ep0.direction) {
        self.qualified_col(t0_alias, "id") +
        " = " +
        self.qualified_col(alias_name, fk_column)
      } else {
        self.qualified_col(t0_alias, fk_column) +
        " = " +
        self.qualified_col(alias_name, "id")
      }
      where_parts.push(cond_s)
      (from_s, None)
    }
    RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
      let j0_alias = "j" + cur_a.to_string()
      cur_a = cur_a + 1
      let (outer_col, target_col) = match ep0.direction {
        RelationDirection::SourceToTarget => (source_column, target_column)
        RelationDirection::TargetToSource => (target_column, source_column)
      }
      let from_s = "FROM " +
        self.dialect.quote_identifier(table_name) +
        " AS " +
        self.dialect.quote_identifier(j0_alias) +
        " INNER JOIN " +
        self.dialect.quote_identifier(target0.table_name) +
        " AS " +
        self.dialect.quote_identifier(t0_alias) +
        " ON " +
        self.qualified_col(t0_alias, "id") +
        " = " +
        self.qualified_col(j0_alias, target_col)
      where_parts.push(
        self.qualified_col(j0_alias, outer_col) +
        " = " +
        self.qualified_col(alias_name, "id"),
      )
      (from_s, Some(j0_alias))
    }
  }
  match rel_view0 {
    Some(rv) => {
      let src_m = self.require_entity(rel0.source_entity)
      let tgt_m = self.require_entity(rel0.target_entity)
      let (src_a, tgt_a) = match ep0.direction {
        RelationDirection::SourceToTarget => (alias_name, t0_alias)
        RelationDirection::TargetToSource => (t0_alias, alias_name)
      }
      let (rv_sql, na) = self.compile_relation_match_exp_with_aliases(
        rel0,
        src_m,
        tgt_m,
        rv.resolved_match_exp,
        link0_alias_opt,
        src_a,
        tgt_a,
        params,
        cur_a,
      )
      cur_a = na
      where_parts.push("(" + rv_sql + ")")
    }
    None => ()
  }
  match target_view_match0 {
    Some(tvm) => {
      let (tv_sql, na) = self.compile_match_exp_with_alias(
        target0, tvm, t0_alias, params, cur_a,
      )
      cur_a = na
      where_parts.push("(" + tv_sql + ")")
    }
    None => ()
  }
  let mut joins_sql = ""
  let mut prev_alias = t0_alias
  for i = 1; i < hops.length(); i = i + 1 {
    let (epi, reli, rel_viewi, targeti, target_view_matchi) = hops[i]
    let ti_alias = "s" + cur_a.to_string()
    cur_a = cur_a + 1
    let linki_alias_opt : String? = match reli.layout {
      RelationLayout::InlineForeignKey(fk_column~, ..) => {
        let on_cond = if is_fk_on_outer(reli, epi.direction) {
          self.qualified_col(ti_alias, "id") +
          " = " +
          self.qualified_col(prev_alias, fk_column)
        } else {
          self.qualified_col(ti_alias, fk_column) +
          " = " +
          self.qualified_col(prev_alias, "id")
        }
        joins_sql = joins_sql +
          " INNER JOIN " +
          self.dialect.quote_identifier(targeti.table_name) +
          " AS " +
          self.dialect.quote_identifier(ti_alias) +
          " ON " +
          on_cond
        None
      }
      RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
        let ji_alias = "j" + cur_a.to_string()
        cur_a = cur_a + 1
        let (outer_col, target_col) = match epi.direction {
          RelationDirection::SourceToTarget => (source_column, target_column)
          RelationDirection::TargetToSource => (target_column, source_column)
        }
        joins_sql = joins_sql +
          " INNER JOIN " +
          self.dialect.quote_identifier(table_name) +
          " AS " +
          self.dialect.quote_identifier(ji_alias) +
          " ON " +
          self.qualified_col(ji_alias, outer_col) +
          " = " +
          self.qualified_col(prev_alias, "id") +
          " INNER JOIN " +
          self.dialect.quote_identifier(targeti.table_name) +
          " AS " +
          self.dialect.quote_identifier(ti_alias) +
          " ON " +
          self.qualified_col(ti_alias, "id") +
          " = " +
          self.qualified_col(ji_alias, target_col)
        Some(ji_alias)
      }
    }
    match rel_viewi {
      Some(rv) => {
        let src_m = self.require_entity(reli.source_entity)
        let tgt_m = self.require_entity(reli.target_entity)
        let (src_a, tgt_a) = match epi.direction {
          RelationDirection::SourceToTarget => (prev_alias, ti_alias)
          RelationDirection::TargetToSource => (ti_alias, prev_alias)
        }
        let (rv_sql, na) = self.compile_relation_match_exp_with_aliases(
          reli,
          src_m,
          tgt_m,
          rv.resolved_match_exp,
          linki_alias_opt,
          src_a,
          tgt_a,
          params,
          cur_a,
        )
        cur_a = na
        where_parts.push("(" + rv_sql + ")")
      }
      None => ()
    }
    match target_view_matchi {
      Some(tvm) => {
        let (tv_sql, na) = self.compile_match_exp_with_alias(
          targeti, tvm, ti_alias, params, cur_a,
        )
        cur_a = na
        where_parts.push("(" + tv_sql + ")")
      }
      None => ()
    }
    prev_alias = ti_alias
  }
  let scalar_sql = "(SELECT " +
    self.qualified_col(prev_alias, leaf_col.column_name) +
    " " +
    from_sql +
    joins_sql +
    " WHERE " +
    where_parts.join(" AND ") +
    " LIMIT 1)"
  ResolvedScalarPath::DirectOrToOne(
    sql_expr=scalar_sql,
    entity_name=final_mapping.entity_name,
    col=leaf_col,
    next_alias=cur_a,
  )
}

///|
fn wrap_to_many_chain(
  segments : Array[String],
  leaf_exp : MatchExp,
) -> MatchExp {
  let mut acc = leaf_exp
  for i = segments.length() - 1; i >= 0; i = i - 1 {
    acc = MatchExp::RelationMatch(segments[i], acc)
  }
  acc
}

///|
fn ERStorage::compile_custom_match_op(
  self : ERStorage,
  entity_name : String,
  col : ColumnMapping,
  type_name : String,
  column_sql : String,
  op : String,
  val : @driver.SqlValue,
  params : Array[@driver.SqlValue],
) -> String raise StorageError {
  let compiler = match self.property_types.get(type_name) {
    Some(codec) =>
      match codec.match_ops.get(op) {
        Some(f) => Some(f)
        None => {
          let lower = op.to_lower()
          if lower != op {
            codec.match_ops.get(lower)
          } else {
            None
          }
        }
      }
    None => None
  }
  match compiler {
    None =>
      raise StorageError::InvalidQuery(
        "custom property type '" +
        type_name +
        "' on " +
        entity_name +
        "." +
        col.property_name +
        " does not support match operator '" +
        op +
        "'",
      )
    Some(f) => {
      let ctx : PropertyTypeMatchContext = {
        entity_name,
        property_name: col.property_name,
        type_name,
        column_sql,
        dialect: self.dialect,
        op,
        value: val,
        first_param_index: params.length() + 1,
      }
      let compiled = f(ctx)
      if compiled.sql.trim().length() == 0 {
        raise StorageError::InvalidQuery(
          "custom property type '" +
          type_name +
          "' match operator '" +
          op +
          "' returned empty SQL",
        )
      }
      for p in compiled.params {
        params.push(p)
      }
      "(" + compiled.sql + ")"
    }
  }
}

///|
fn empty_relation_link_mapping(relation_name : String) -> EntityMapping {
  {
    entity_name: relation_name,
    table_name: relation_name,
    columns: [],
    column_by_property: Map([]),
    relation_endpoints: Map([]),
    unique_indexes: [],
    fk_indexes: [],
    identity: None,
    managed_constraints: [],
    indexes: [],
    has_discriminator: false,
    is_synthetic_base: false,
  }
}

///|
/// Compares two columns of one row. `resolve` finds what a path is, on an
/// entity or on a relation and its ends.
fn ERStorage::compile_field_ref(
  self : ERStorage,
  left_field : String,
  op : FieldRefOp,
  right_field : String,
  next_alias : Int32,
  resolve : (String, Int32) -> ResolvedScalarPath raise StorageError,
) -> (String, Int32) raise StorageError {
  let (l_sql, l_ent, l_col, na1) = match resolve(left_field, next_alias) {
    ResolvedScalarPath::DirectOrToOne(
      sql_expr~,
      entity_name~,
      col~,
      next_alias=na,
    ) => (sql_expr, entity_name, col, na)
    ResolvedScalarPath::ToManyChain(..) =>
      raise StorageError::InvalidQuery(
        "FieldRef does not support to-many relation path '" + left_field + "'",
      )
  }
  let (r_sql, r_ent, r_col, na2) = match resolve(right_field, na1) {
    ResolvedScalarPath::DirectOrToOne(
      sql_expr~,
      entity_name~,
      col~,
      next_alias=na,
    ) => (sql_expr, entity_name, col, na)
    ResolvedScalarPath::ToManyChain(..) =>
      raise StorageError::InvalidQuery(
        "FieldRef does not support to-many relation path '" + right_field + "'",
      )
  }
  match l_col.logical_kind {
    ColumnLogicalKind::Custom(type_name) =>
      raise StorageError::InvalidQuery(
        "FieldRef is not supported on custom property type '" +
        type_name +
        "' (" +
        l_ent +
        "." +
        l_col.property_name +
        ")",
      )
    _ => ()
  }
  match r_col.logical_kind {
    ColumnLogicalKind::Custom(type_name) =>
      raise StorageError::InvalidQuery(
        "FieldRef is not supported on custom property type '" +
        type_name +
        "' (" +
        r_ent +
        "." +
        r_col.property_name +
        ")",
      )
    _ => ()
  }
  let (op_str, is_range_op) = match op {
    FieldRefOp::Eq => ("=", false)
    FieldRefOp::Ne => ("<>", false)
    FieldRefOp::Gt => (">", true)
    FieldRefOp::Gte => (">=", true)
    FieldRefOp::Lt => ("<", true)
    FieldRefOp::Lte => ("<=", true)
  }
  let (lhs_cmp, rhs_cmp) = match
    (self.dialect, l_col.logical_kind, r_col.logical_kind) {
    (
      @driver.Dialect::Sqlite,
      ColumnLogicalKind::Decimal(scale=ls, ..),
      ColumnLogicalKind::Decimal(scale=rs, ..),
    ) if ls != rs =>
      if ls < rs {
        let f = int64_pow10_checked(rs - ls).to_string()
        ("(" + l_sql + " * " + f + ")", r_sql)
      } else {
        let f = int64_pow10_checked(ls - rs).to_string()
        (l_sql, "(" + r_sql + " * " + f + ")")
      }
    _ => {
      let l = if is_range_op {
        self.collated_order_expr(l_sql, l_col)
      } else {
        l_sql
      }
      let r = if is_range_op {
        self.collated_order_expr(r_sql, r_col)
      } else {
        r_sql
      }
      (l, r)
    }
  }
  ("(" + lhs_cmp + " " + op_str + " " + rhs_cmp + ")", na2)
}

///|
/// How far the compiling of conditions has gone into one another. They are those
/// of the caller with those of each view they come to, so only here are they all
/// together.
priv struct Nesting {
  mut levels : Int32
  mut hops : Int32
}

///|
/// How many conditions may be compiled in one another: a stack holds that many
/// on js, and SQLite goes no deeper than 1000 into an expression.
const MAX_COMPILED_LEVELS = 64

///|
/// How many of them may each be about other records than the one around them,
/// be it by `Exists`, a relation or a path. SQLite takes 29 `EXISTS` in one
/// another that hold nothing else, and 24 that hold a little.
const MAX_COMPILED_HOPS = 16

///|
fn Nesting::enter(self : Nesting, exp : MatchExp) -> Int32 raise StorageError {
  let hop = match exp {
    Exists(..)
    | NotExists(..)
    | RelationMatch(_, _)
    | RelationLinkMatch(_, _, _) => 1
    _ => 0
  }
  if self.levels == MAX_COMPILED_LEVELS || self.hops + hop > MAX_COMPILED_HOPS {
    raise StorageError::InvalidQuery(
      "the conditions, with those of the views they are about, are nested more than \{MAX_COMPILED_LEVELS} deep, or go from record to record more than \{MAX_COMPILED_HOPS} times",
    )
  }
  self.levels += 1
  self.hops += hop
  hop
}

///|
fn Nesting::leave(self : Nesting, hop : Int32) -> Unit {
  self.levels -= 1
  self.hops -= hop
}

///|
/// The SQL of what `exp` joins, with that of each term by `compile`, which is
/// given the number of the next alias and gives the one after its own.
fn compile_joined(
  exp : MatchExp,
  next_alias : Int32,
  compile : (MatchExp, Int32) -> (String, Int32) raise StorageError,
) -> (String, Int32) raise StorageError {
  let word = if exp is And(_, _) { " AND " } else { " OR " }
  let alias_ = Ref(next_alias)
  let sql = exp
    .leveled()
    .fold_terms(
      term => {
        let (sql, next) = compile(term, alias_.val)
        alias_.val = next
        sql
      },
      (left, right) => "(" + left + word + right + ")",
    )
  (sql, alias_.val)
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
  let hop = self.nesting.enter(exp)
  defer self.nesting.leave(hop)
  match exp {
    And(_, _) | Or(_, _) =>
      compile_joined(exp, next_alias, (term, next) => {
        self.compile_match_exp_with_alias(
          mapping, term, alias_name, params, next,
        )
      })
    Not(inner) => {
      let (sql, next) = self.compile_match_exp_with_alias(
        mapping, inner, alias_name, params, next_alias,
      )
      ("(NOT (" + sql + "))", next)
    }
    _ =>
      self.compile_match_atom_with_alias(
        mapping, exp, alias_name, params, next_alias,
      )
  }
}

///|
/// What is not made of others by `And`, `Or` and `Not`. Its frame on the stack is large.
fn ERStorage::compile_match_atom_with_alias(
  self : ERStorage,
  mapping : EntityMapping,
  exp : MatchExp,
  alias_name : String,
  params : Array[@driver.SqlValue],
  next_alias : Int32,
) -> (String, Int32) raise StorageError {
  match exp {
    MatchExp::All => ("1 = 1", next_alias)
    MatchExp::Eq(field, val) =>
      match
        self.resolve_scalar_path(mapping, field, alias_name, params, next_alias) {
        ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
          self.compile_match_exp_with_alias(
            mapping,
            wrap_to_many_chain(segments, MatchExp::Eq(leaf_field, val)),
            alias_name,
            params,
            next_alias,
          )
        ResolvedScalarPath::DirectOrToOne(
          sql_expr~,
          entity_name~,
          col~,
          next_alias=na,
        ) =>
          match val {
            @driver.SqlValue::Null => (sql_expr + " IS NULL", na)
            _ =>
              match col.logical_kind {
                ColumnLogicalKind::Custom(type_name) =>
                  (
                    self.compile_custom_match_op(
                      entity_name, col, type_name, sql_expr, "=", val, params,
                    ),
                    na,
                  )
                _ => {
                  params.push(self.encode_match_value_for_column(col, val))
                  (
                    sql_expr + " = " + self.dialect.placeholder(params.length()),
                    na,
                  )
                }
              }
          }
      }
    MatchExp::Ne(field, val) =>
      match
        self.resolve_scalar_path(mapping, field, alias_name, params, next_alias) {
        ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
          self.compile_match_exp_with_alias(
            mapping,
            wrap_to_many_chain(segments, MatchExp::Ne(leaf_field, val)),
            alias_name,
            params,
            next_alias,
          )
        ResolvedScalarPath::DirectOrToOne(
          sql_expr~,
          entity_name~,
          col~,
          next_alias=na,
        ) =>
          match val {
            @driver.SqlValue::Null => (sql_expr + " IS NOT NULL", na)
            _ =>
              match col.logical_kind {
                ColumnLogicalKind::Custom(type_name) =>
                  (
                    self.compile_custom_match_op(
                      entity_name, col, type_name, sql_expr, "!=", val, params,
                    ),
                    na,
                  )
                _ => {
                  params.push(self.encode_match_value_for_column(col, val))
                  (
                    sql_expr +
                    " <> " +
                    self.dialect.placeholder(params.length()),
                    na,
                  )
                }
              }
          }
      }
    MatchExp::Gt(field, val) =>
      match
        self.resolve_scalar_path(mapping, field, alias_name, params, next_alias) {
        ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
          self.compile_match_exp_with_alias(
            mapping,
            wrap_to_many_chain(segments, MatchExp::Gt(leaf_field, val)),
            alias_name,
            params,
            next_alias,
          )
        ResolvedScalarPath::DirectOrToOne(
          sql_expr~,
          entity_name~,
          col~,
          next_alias=na,
        ) => {
          if val.is_null() {
            raise StorageError::InvalidQuery(
              "Gt operator does not accept Null on " +
              entity_name +
              "." +
              col.property_name,
            )
          }
          match col.logical_kind {
            ColumnLogicalKind::Custom(type_name) =>
              (
                self.compile_custom_match_op(
                  entity_name, col, type_name, sql_expr, ">", val, params,
                ),
                na,
              )
            _ => {
              params.push(self.encode_match_value_for_column(col, val))
              (
                self.collated_order_expr(sql_expr, col) +
                " > " +
                self.dialect.placeholder(params.length()),
                na,
              )
            }
          }
        }
      }
    MatchExp::Gte(field, val) =>
      match
        self.resolve_scalar_path(mapping, field, alias_name, params, next_alias) {
        ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
          self.compile_match_exp_with_alias(
            mapping,
            wrap_to_many_chain(segments, MatchExp::Gte(leaf_field, val)),
            alias_name,
            params,
            next_alias,
          )
        ResolvedScalarPath::DirectOrToOne(
          sql_expr~,
          entity_name~,
          col~,
          next_alias=na,
        ) => {
          if val.is_null() {
            raise StorageError::InvalidQuery(
              "Gte operator does not accept Null on " +
              entity_name +
              "." +
              col.property_name,
            )
          }
          match col.logical_kind {
            ColumnLogicalKind::Custom(type_name) =>
              (
                self.compile_custom_match_op(
                  entity_name, col, type_name, sql_expr, ">=", val, params,
                ),
                na,
              )
            _ => {
              params.push(self.encode_match_value_for_column(col, val))
              (
                self.collated_order_expr(sql_expr, col) +
                " >= " +
                self.dialect.placeholder(params.length()),
                na,
              )
            }
          }
        }
      }
    MatchExp::Lt(field, val) =>
      match
        self.resolve_scalar_path(mapping, field, alias_name, params, next_alias) {
        ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
          self.compile_match_exp_with_alias(
            mapping,
            wrap_to_many_chain(segments, MatchExp::Lt(leaf_field, val)),
            alias_name,
            params,
            next_alias,
          )
        ResolvedScalarPath::DirectOrToOne(
          sql_expr~,
          entity_name~,
          col~,
          next_alias=na,
        ) => {
          if val.is_null() {
            raise StorageError::InvalidQuery(
              "Lt operator does not accept Null on " +
              entity_name +
              "." +
              col.property_name,
            )
          }
          match col.logical_kind {
            ColumnLogicalKind::Custom(type_name) =>
              (
                self.compile_custom_match_op(
                  entity_name, col, type_name, sql_expr, "<", val, params,
                ),
                na,
              )
            _ => {
              params.push(self.encode_match_value_for_column(col, val))
              (
                self.collated_order_expr(sql_expr, col) +
                " < " +
                self.dialect.placeholder(params.length()),
                na,
              )
            }
          }
        }
      }
    MatchExp::Lte(field, val) =>
      match
        self.resolve_scalar_path(mapping, field, alias_name, params, next_alias) {
        ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
          self.compile_match_exp_with_alias(
            mapping,
            wrap_to_many_chain(segments, MatchExp::Lte(leaf_field, val)),
            alias_name,
            params,
            next_alias,
          )
        ResolvedScalarPath::DirectOrToOne(
          sql_expr~,
          entity_name~,
          col~,
          next_alias=na,
        ) => {
          if val.is_null() {
            raise StorageError::InvalidQuery(
              "Lte operator does not accept Null on " +
              entity_name +
              "." +
              col.property_name,
            )
          }
          match col.logical_kind {
            ColumnLogicalKind::Custom(type_name) =>
              (
                self.compile_custom_match_op(
                  entity_name, col, type_name, sql_expr, "<=", val, params,
                ),
                na,
              )
            _ => {
              params.push(self.encode_match_value_for_column(col, val))
              (
                self.collated_order_expr(sql_expr, col) +
                " <= " +
                self.dialect.placeholder(params.length()),
                na,
              )
            }
          }
        }
      }
    MatchExp::IsNull(field) =>
      match
        self.resolve_scalar_path(mapping, field, alias_name, params, next_alias) {
        ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
          self.compile_match_exp_with_alias(
            mapping,
            wrap_to_many_chain(segments, MatchExp::IsNull(leaf_field)),
            alias_name,
            params,
            next_alias,
          )
        ResolvedScalarPath::DirectOrToOne(sql_expr~, next_alias=na, ..) =>
          (sql_expr + " IS NULL", na)
      }
    MatchExp::IsNotNull(field) =>
      match
        self.resolve_scalar_path(mapping, field, alias_name, params, next_alias) {
        ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
          self.compile_match_exp_with_alias(
            mapping,
            wrap_to_many_chain(segments, MatchExp::IsNotNull(leaf_field)),
            alias_name,
            params,
            next_alias,
          )
        ResolvedScalarPath::DirectOrToOne(sql_expr~, next_alias=na, ..) =>
          (sql_expr + " IS NOT NULL", na)
      }
    MatchExp::In(field, values) =>
      if values.length() == 0 {
        // Validate path, target column, and custom-type restriction without leaking
        // any correlated subquery view predicate parameters into caller `params`.
        let probe_params : Array[@driver.SqlValue] = []
        match
          self.resolve_scalar_path(
            mapping, field, alias_name, probe_params, next_alias,
          ) {
          ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
            self.compile_match_exp_with_alias(
              mapping,
              wrap_to_many_chain(segments, MatchExp::In(leaf_field, values)),
              alias_name,
              params,
              next_alias,
            )
          ResolvedScalarPath::DirectOrToOne(entity_name~, col~, ..) => {
            match col.logical_kind {
              ColumnLogicalKind::Custom(type_name) =>
                raise StorageError::InvalidQuery(
                  "custom property type '" +
                  type_name +
                  "' on " +
                  entity_name +
                  "." +
                  col.property_name +
                  " does not support match operator 'in'",
                )
              _ => ()
            }
            ("1 = 0", next_alias)
          }
        }
      } else {
        match
          self.resolve_scalar_path(
            mapping, field, alias_name, params, next_alias,
          ) {
          ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
            self.compile_match_exp_with_alias(
              mapping,
              wrap_to_many_chain(segments, MatchExp::In(leaf_field, values)),
              alias_name,
              params,
              next_alias,
            )
          ResolvedScalarPath::DirectOrToOne(
            sql_expr~,
            entity_name~,
            col~,
            next_alias=na,
          ) => {
            match col.logical_kind {
              ColumnLogicalKind::Custom(type_name) =>
                raise StorageError::InvalidQuery(
                  "custom property type '" +
                  type_name +
                  "' on " +
                  entity_name +
                  "." +
                  col.property_name +
                  " does not support match operator 'in'",
                )
              _ => ()
            }
            let items : Array[String] = []
            for v in values {
              match v {
                @driver.SqlValue::Null => items.push("NULL")
                _ => {
                  params.push(self.encode_match_value_for_column(col, v))
                  items.push(self.dialect.placeholder(params.length()))
                }
              }
            }
            (sql_expr + " IN (" + items.join(", ") + ")", na)
          }
        }
      }
    MatchExp::NotIn(field, values) =>
      if values.length() == 0 {
        // Validate path, target column, and custom-type restriction without leaking
        // any correlated subquery view predicate parameters into caller `params`.
        let probe_params : Array[@driver.SqlValue] = []
        match
          self.resolve_scalar_path(
            mapping, field, alias_name, probe_params, next_alias,
          ) {
          ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
            self.compile_match_exp_with_alias(
              mapping,
              wrap_to_many_chain(segments, MatchExp::NotIn(leaf_field, values)),
              alias_name,
              params,
              next_alias,
            )
          ResolvedScalarPath::DirectOrToOne(entity_name~, col~, ..) => {
            match col.logical_kind {
              ColumnLogicalKind::Custom(type_name) =>
                raise StorageError::InvalidQuery(
                  "custom property type '" +
                  type_name +
                  "' on " +
                  entity_name +
                  "." +
                  col.property_name +
                  " does not support match operator 'not in'",
                )
              _ => ()
            }
            ("1 = 1", next_alias)
          }
        }
      } else {
        match
          self.resolve_scalar_path(
            mapping, field, alias_name, params, next_alias,
          ) {
          ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
            self.compile_match_exp_with_alias(
              mapping,
              wrap_to_many_chain(segments, MatchExp::NotIn(leaf_field, values)),
              alias_name,
              params,
              next_alias,
            )
          ResolvedScalarPath::DirectOrToOne(
            sql_expr~,
            entity_name~,
            col~,
            next_alias=na,
          ) => {
            match col.logical_kind {
              ColumnLogicalKind::Custom(type_name) =>
                raise StorageError::InvalidQuery(
                  "custom property type '" +
                  type_name +
                  "' on " +
                  entity_name +
                  "." +
                  col.property_name +
                  " does not support match operator 'not in'",
                )
              _ => ()
            }
            let items : Array[String] = []
            for v in values {
              match v {
                @driver.SqlValue::Null => items.push("NULL")
                _ => {
                  params.push(self.encode_match_value_for_column(col, v))
                  items.push(self.dialect.placeholder(params.length()))
                }
              }
            }
            (sql_expr + " NOT IN (" + items.join(", ") + ")", na)
          }
        }
      }
    MatchExp::Like(field, pattern) =>
      match
        self.resolve_scalar_path(mapping, field, alias_name, params, next_alias) {
        ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
          self.compile_match_exp_with_alias(
            mapping,
            wrap_to_many_chain(segments, MatchExp::Like(leaf_field, pattern)),
            alias_name,
            params,
            next_alias,
          )
        ResolvedScalarPath::DirectOrToOne(
          sql_expr~,
          entity_name~,
          col~,
          next_alias=na,
        ) =>
          match col.logical_kind {
            ColumnLogicalKind::Custom(type_name) =>
              (
                self.compile_custom_match_op(
                  entity_name,
                  col,
                  type_name,
                  sql_expr,
                  "like",
                  @driver.SqlValue::Text(pattern),
                  params,
                ),
                na,
              )
            _ => {
              params.push(@driver.SqlValue::Text(pattern))
              (
                sql_expr +
                " LIKE " +
                self.dialect.placeholder(params.length()) +
                " ESCAPE '\\'",
                na,
              )
            }
          }
      }
    MatchExp::NotLike(field, pattern) =>
      match
        self.resolve_scalar_path(mapping, field, alias_name, params, next_alias) {
        ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
          self.compile_match_exp_with_alias(
            mapping,
            wrap_to_many_chain(segments, MatchExp::NotLike(leaf_field, pattern)),
            alias_name,
            params,
            next_alias,
          )
        ResolvedScalarPath::DirectOrToOne(
          sql_expr~,
          entity_name~,
          col~,
          next_alias=na,
        ) =>
          match col.logical_kind {
            ColumnLogicalKind::Custom(type_name) =>
              (
                self.compile_custom_match_op(
                  entity_name,
                  col,
                  type_name,
                  sql_expr,
                  "not like",
                  @driver.SqlValue::Text(pattern),
                  params,
                ),
                na,
              )
            _ => {
              params.push(@driver.SqlValue::Text(pattern))
              (
                sql_expr +
                " NOT LIKE " +
                self.dialect.placeholder(params.length()) +
                " ESCAPE '\\'",
                na,
              )
            }
          }
      }
    MatchExp::Contains(field, needle) =>
      match
        self.resolve_scalar_path(mapping, field, alias_name, params, next_alias) {
        ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
          self.compile_match_exp_with_alias(
            mapping,
            wrap_to_many_chain(segments, MatchExp::Contains(leaf_field, needle)),
            alias_name,
            params,
            next_alias,
          )
        ResolvedScalarPath::DirectOrToOne(
          sql_expr~,
          entity_name~,
          col~,
          next_alias=na,
        ) =>
          match col.logical_kind {
            ColumnLogicalKind::Custom(type_name) =>
              (
                self.compile_custom_match_op(
                  entity_name,
                  col,
                  type_name,
                  sql_expr,
                  "contains",
                  @driver.SqlValue::Text(needle),
                  params,
                ),
                na,
              )
            _ => {
              params.push(
                @driver.SqlValue::Text("%" + escape_like_literal(needle) + "%"),
              )
              (
                sql_expr +
                " LIKE " +
                self.dialect.placeholder(params.length()) +
                " ESCAPE '\\'",
                na,
              )
            }
          }
      }
    MatchExp::StartsWith(field, prefix) =>
      match
        self.resolve_scalar_path(mapping, field, alias_name, params, next_alias) {
        ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
          self.compile_match_exp_with_alias(
            mapping,
            wrap_to_many_chain(
              segments,
              MatchExp::StartsWith(leaf_field, prefix),
            ),
            alias_name,
            params,
            next_alias,
          )
        ResolvedScalarPath::DirectOrToOne(
          sql_expr~,
          entity_name~,
          col~,
          next_alias=na,
        ) =>
          match col.logical_kind {
            ColumnLogicalKind::Custom(type_name) =>
              (
                self.compile_custom_match_op(
                  entity_name,
                  col,
                  type_name,
                  sql_expr,
                  "starts_with",
                  @driver.SqlValue::Text(prefix),
                  params,
                ),
                na,
              )
            _ => {
              params.push(
                @driver.SqlValue::Text(escape_like_literal(prefix) + "%"),
              )
              (
                sql_expr +
                " LIKE " +
                self.dialect.placeholder(params.length()) +
                " ESCAPE '\\'",
                na,
              )
            }
          }
      }
    MatchExp::EndsWith(field, suffix) =>
      match
        self.resolve_scalar_path(mapping, field, alias_name, params, next_alias) {
        ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
          self.compile_match_exp_with_alias(
            mapping,
            wrap_to_many_chain(segments, MatchExp::EndsWith(leaf_field, suffix)),
            alias_name,
            params,
            next_alias,
          )
        ResolvedScalarPath::DirectOrToOne(
          sql_expr~,
          entity_name~,
          col~,
          next_alias=na,
        ) =>
          match col.logical_kind {
            ColumnLogicalKind::Custom(type_name) =>
              (
                self.compile_custom_match_op(
                  entity_name,
                  col,
                  type_name,
                  sql_expr,
                  "ends_with",
                  @driver.SqlValue::Text(suffix),
                  params,
                ),
                na,
              )
            _ => {
              params.push(
                @driver.SqlValue::Text("%" + escape_like_literal(suffix)),
              )
              (
                sql_expr +
                " LIKE " +
                self.dialect.placeholder(params.length()) +
                " ESCAPE '\\'",
                na,
              )
            }
          }
      }
    MatchExp::Between(field, lo, hi) =>
      match
        self.resolve_scalar_path(mapping, field, alias_name, params, next_alias) {
        ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
          self.compile_match_exp_with_alias(
            mapping,
            wrap_to_many_chain(segments, MatchExp::Between(leaf_field, lo, hi)),
            alias_name,
            params,
            next_alias,
          )
        ResolvedScalarPath::DirectOrToOne(
          sql_expr~,
          entity_name~,
          col~,
          next_alias=na,
        ) => {
          if lo.is_null() || hi.is_null() {
            raise StorageError::InvalidQuery(
              "Between operator does not accept Null bounds on " +
              entity_name +
              "." +
              col.property_name,
            )
          }
          match col.logical_kind {
            ColumnLogicalKind::Custom(type_name) =>
              raise StorageError::InvalidQuery(
                "custom property type '" +
                type_name +
                "' on " +
                entity_name +
                "." +
                col.property_name +
                " does not support match operator 'between'",
              )
            _ => ()
          }
          params.push(self.encode_match_value_for_column(col, lo))
          let p1 = self.dialect.placeholder(params.length())
          params.push(self.encode_match_value_for_column(col, hi))
          let p2 = self.dialect.placeholder(params.length())
          (
            "(" +
            self.collated_order_expr(sql_expr, col) +
            " BETWEEN " +
            p1 +
            " AND " +
            p2 +
            ")",
            na,
          )
        }
      }
    MatchExp::FieldRef(left_field, op, right_field) =>
      self.compile_field_ref(left_field, op, right_field, next_alias, (path, na) => {
        self.resolve_scalar_path(mapping, path, alias_name, params, na)
      })
    MatchExp::CustomOp(field, op_name, val) =>
      match
        self.resolve_scalar_path(mapping, field, alias_name, params, next_alias) {
        ResolvedScalarPath::ToManyChain(segments~, leaf_field~) =>
          self.compile_match_exp_with_alias(
            mapping,
            wrap_to_many_chain(
              segments,
              MatchExp::CustomOp(leaf_field, op_name, val),
            ),
            alias_name,
            params,
            next_alias,
          )
        ResolvedScalarPath::DirectOrToOne(
          sql_expr~,
          entity_name~,
          col~,
          next_alias=na,
        ) =>
          match col.logical_kind {
            ColumnLogicalKind::Custom(type_name) =>
              (
                self.compile_custom_match_op(
                  entity_name, col, type_name, sql_expr, op_name, val, params,
                ),
                na,
              )
            _ =>
              raise StorageError::InvalidQuery(
                "CustomOp '" +
                op_name +
                "' requires a custom PropertyType column, got built-in column " +
                entity_name +
                "." +
                col.property_name,
              )
          }
      }
    MatchExp::RelationMatch(rel_prop, inner_match) => {
      let segs = split_field_path(rel_prop)
      if segs.length() > 1 {
        let mut acc = inner_match
        for i = segs.length() - 1; i >= 0; i = i - 1 {
          acc = MatchExp::RelationMatch(segs[i], acc)
        }
        return self.compile_match_exp_with_alias(
          mapping, acc, alias_name, params, next_alias,
        )
      }
      let single_prop = segs[0]
      let endpoint = self.require_relation_endpoint(
        mapping.entity_name,
        single_prop,
      )
      let (rel_mapping, rel_view_opt) = self.resolve_relation_target(
        endpoint.relation_name,
      )
      let (target_mapping, target_view_match_opt) = self.resolve_entity_target(
        endpoint.target_entity,
      )
      let effective_inner = match target_view_match_opt {
        Some(tvm) => MatchExp::And(tvm, inner_match)
        None => inner_match
      }
      let target_alias = "t" + next_alias.to_string()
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
          let (view_clause, after_view_alias) = match rel_view_opt {
            Some(rv) => {
              let src_m = self.require_entity(rel_mapping.source_entity)
              let tgt_m = self.require_entity(rel_mapping.target_entity)
              let (src_a, tgt_a) = match endpoint.direction {
                RelationDirection::SourceToTarget => (alias_name, target_alias)
                RelationDirection::TargetToSource => (target_alias, alias_name)
              }
              let (rv_sql, na) = self.compile_relation_match_exp_with_aliases(
                rel_mapping,
                src_m,
                tgt_m,
                rv.resolved_match_exp,
                None,
                src_a,
                tgt_a,
                params,
                next_alias + 1,
              )
              (" AND (" + rv_sql + ")", na)
            }
            None => ("", next_alias + 1)
          }
          let (inner_sql, final_alias) = self.compile_match_exp_with_alias(
            target_mapping, effective_inner, target_alias, params, after_view_alias,
          )
          let sql = "EXISTS (SELECT 1 FROM " +
            self.dialect.quote_identifier(target_mapping.table_name) +
            " AS " +
            self.dialect.quote_identifier(target_alias) +
            " WHERE " +
            join_cond +
            view_clause +
            " AND (" +
            inner_sql +
            "))"
          (sql, final_alias)
        }
        RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
          let join_alias = "j" + (next_alias + 1).to_string()
          let mut next_a = next_alias + 2
          let sql = if rel_mapping.is_symmetric &&
            rel_mapping.source_entity == rel_mapping.target_entity {
            let mut cond_fwd = "(" +
              self.qualified_col(join_alias, source_column) +
              " = " +
              self.qualified_col(alias_name, "id") +
              " AND " +
              self.qualified_col(target_alias, "id") +
              " = " +
              self.qualified_col(join_alias, target_column) +
              ")"
            let mut cond_rev = "(" +
              self.qualified_col(join_alias, target_column) +
              " = " +
              self.qualified_col(alias_name, "id") +
              " AND " +
              self.qualified_col(target_alias, "id") +
              " = " +
              self.qualified_col(join_alias, source_column) +
              ")"
            match rel_view_opt {
              Some(rv) => {
                let src_m = self.require_entity(rel_mapping.source_entity)
                let tgt_m = self.require_entity(rel_mapping.target_entity)
                let (rv_fwd, na1) = self.compile_relation_match_exp_with_aliases(
                  rel_mapping,
                  src_m,
                  tgt_m,
                  rv.resolved_match_exp,
                  Some(join_alias),
                  alias_name,
                  target_alias,
                  params,
                  next_a,
                )
                let (rv_rev, na2) = self.compile_relation_match_exp_with_aliases(
                  rel_mapping,
                  src_m,
                  tgt_m,
                  rv.resolved_match_exp,
                  Some(join_alias),
                  target_alias,
                  alias_name,
                  params,
                  na1,
                )
                next_a = na2
                cond_fwd = "(" + cond_fwd + " AND (" + rv_fwd + "))"
                cond_rev = "(" + cond_rev + " AND (" + rv_rev + "))"
              }
              None => ()
            }
            let (inner_sql, na_inner) = self.compile_match_exp_with_alias(
              target_mapping, effective_inner, target_alias, params, next_a,
            )
            next_a = na_inner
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
            let view_clause = match rel_view_opt {
              Some(rv) => {
                let src_m = self.require_entity(rel_mapping.source_entity)
                let tgt_m = self.require_entity(rel_mapping.target_entity)
                let (src_a, tgt_a) = match endpoint.direction {
                  RelationDirection::SourceToTarget =>
                    (alias_name, target_alias)
                  RelationDirection::TargetToSource =>
                    (target_alias, alias_name)
                }
                let (rv_sql, na) = self.compile_relation_match_exp_with_aliases(
                  rel_mapping,
                  src_m,
                  tgt_m,
                  rv.resolved_match_exp,
                  Some(join_alias),
                  src_a,
                  tgt_a,
                  params,
                  next_a,
                )
                next_a = na
                " AND (" + rv_sql + ")"
              }
              None => ""
            }
            let (inner_sql, na_inner) = self.compile_match_exp_with_alias(
              target_mapping, effective_inner, target_alias, params, next_a,
            )
            next_a = na_inner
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
            view_clause +
            " AND (" +
            inner_sql +
            "))"
          }
          (sql, next_a)
        }
      }
    }
    MatchExp::RelationLinkMatch(rel_prop, link_match, target_match) => {
      let segs = split_field_path(rel_prop)
      if segs.length() > 1 {
        let mut acc = MatchExp::RelationLinkMatch(
          segs[segs.length() - 1],
          link_match,
          target_match,
        )
        for i = segs.length() - 2; i >= 0; i = i - 1 {
          acc = MatchExp::RelationMatch(segs[i], acc)
        }
        return self.compile_match_exp_with_alias(
          mapping, acc, alias_name, params, next_alias,
        )
      }
      let single_prop = segs[0]
      let endpoint = self.require_relation_endpoint(
        mapping.entity_name,
        single_prop,
      )
      let (rel_mapping, rel_view_opt) = self.resolve_relation_target(
        endpoint.relation_name,
      )
      let (target_mapping, target_view_match_opt) = self.resolve_entity_target(
        endpoint.target_entity,
      )
      let effective_target = match target_view_match_opt {
        Some(tvm) => MatchExp::And(tvm, target_match)
        None => target_match
      }
      let target_alias = "t" + next_alias.to_string()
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
          let (view_clause, after_view_alias) = match rel_view_opt {
            Some(rv) => {
              let src_m = self.require_entity(rel_mapping.source_entity)
              let tgt_m = self.require_entity(rel_mapping.target_entity)
              let (src_a, tgt_a) = match endpoint.direction {
                RelationDirection::SourceToTarget => (alias_name, target_alias)
                RelationDirection::TargetToSource => (target_alias, alias_name)
              }
              let (rv_sql, na) = self.compile_relation_match_exp_with_aliases(
                rel_mapping,
                src_m,
                tgt_m,
                rv.resolved_match_exp,
                None,
                src_a,
                tgt_a,
                params,
                next_alias + 1,
              )
              (" AND (" + rv_sql + ")", na)
            }
            None => ("", next_alias + 1)
          }
          let empty_rel = empty_relation_link_mapping(rel_mapping.relation_name)
          let (link_sql, after_link_alias) = self.compile_match_exp_with_alias(
            empty_rel, link_match, target_alias, params, after_view_alias,
          )
          let (target_sql, final_alias) = self.compile_match_exp_with_alias(
            target_mapping, effective_target, target_alias, params, after_link_alias,
          )
          let sql = "EXISTS (SELECT 1 FROM " +
            self.dialect.quote_identifier(target_mapping.table_name) +
            " AS " +
            self.dialect.quote_identifier(target_alias) +
            " WHERE " +
            join_cond +
            view_clause +
            " AND (" +
            link_sql +
            ") AND (" +
            target_sql +
            "))"
          (sql, final_alias)
        }
        RelationLayout::JoinTable(table_name~, source_column~, target_column~) => {
          let join_alias = "j" + (next_alias + 1).to_string()
          let rel_entity = match relation_as_entity_mapping(rel_mapping) {
            Some(m) => m
            None => empty_relation_link_mapping(rel_mapping.relation_name)
          }
          let mut next_a = next_alias + 2
          let sql = if rel_mapping.is_symmetric &&
            rel_mapping.source_entity == rel_mapping.target_entity {
            let mut cond_fwd = "(" +
              self.qualified_col(join_alias, source_column) +
              " = " +
              self.qualified_col(alias_name, "id") +
              " AND " +
              self.qualified_col(target_alias, "id") +
              " = " +
              self.qualified_col(join_alias, target_column) +
              ")"
            let mut cond_rev = "(" +
              self.qualified_col(join_alias, target_column) +
              " = " +
              self.qualified_col(alias_name, "id") +
              " AND " +
              self.qualified_col(target_alias, "id") +
              " = " +
              self.qualified_col(join_alias, source_column) +
              ")"
            match rel_view_opt {
              Some(rv) => {
                let src_m = self.require_entity(rel_mapping.source_entity)
                let tgt_m = self.require_entity(rel_mapping.target_entity)
                let (rv_fwd, na1) = self.compile_relation_match_exp_with_aliases(
                  rel_mapping,
                  src_m,
                  tgt_m,
                  rv.resolved_match_exp,
                  Some(join_alias),
                  alias_name,
                  target_alias,
                  params,
                  next_a,
                )
                let (rv_rev, na2) = self.compile_relation_match_exp_with_aliases(
                  rel_mapping,
                  src_m,
                  tgt_m,
                  rv.resolved_match_exp,
                  Some(join_alias),
                  target_alias,
                  alias_name,
                  params,
                  na1,
                )
                next_a = na2
                cond_fwd = "(" + cond_fwd + " AND (" + rv_fwd + "))"
                cond_rev = "(" + cond_rev + " AND (" + rv_rev + "))"
              }
              None => ()
            }
            let (link_sql, after_link_alias) = self.compile_match_exp_with_alias(
              rel_entity, link_match, join_alias, params, next_a,
            )
            let (target_sql, after_target_alias) = self.compile_match_exp_with_alias(
              target_mapping, effective_target, target_alias, params, after_link_alias,
            )
            next_a = after_target_alias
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
            link_sql +
            ") AND (" +
            target_sql +
            "))"
          } else {
            let (outer_col, target_col) = match endpoint.direction {
              RelationDirection::SourceToTarget =>
                (source_column, target_column)
              RelationDirection::TargetToSource =>
                (target_column, source_column)
            }
            let view_clause = match rel_view_opt {
              Some(rv) => {
                let src_m = self.require_entity(rel_mapping.source_entity)
                let tgt_m = self.require_entity(rel_mapping.target_entity)
                let (src_a, tgt_a) = match endpoint.direction {
                  RelationDirection::SourceToTarget =>
                    (alias_name, target_alias)
                  RelationDirection::TargetToSource =>
                    (target_alias, alias_name)
                }
                let (rv_sql, na) = self.compile_relation_match_exp_with_aliases(
                  rel_mapping,
                  src_m,
                  tgt_m,
                  rv.resolved_match_exp,
                  Some(join_alias),
                  src_a,
                  tgt_a,
                  params,
                  next_a,
                )
                next_a = na
                " AND (" + rv_sql + ")"
              }
              None => ""
            }
            let (link_sql, after_link_alias) = self.compile_match_exp_with_alias(
              rel_entity, link_match, join_alias, params, next_a,
            )
            let (target_sql, after_target_alias) = self.compile_match_exp_with_alias(
              target_mapping, effective_target, target_alias, params, after_link_alias,
            )
            next_a = after_target_alias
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
            view_clause +
            " AND (" +
            link_sql +
            ") AND (" +
            target_sql +
            "))"
          }
          (sql, next_a)
        }
      }
    }
    MatchExp::HierarchyMatch(
      parent_key~,
      root_id~,
      direction~,
      include_self~,
      max_depth~,
    ) =>
      self.compile_hierarchy_match_cte(
        mapping, parent_key, root_id, direction, include_self, max_depth, alias_name,
        params, next_alias,
      )
    MatchExp::Exists(target_entity~, join_pairs~, filter~) =>
      self.compile_exists_match_exp(
        mapping, target_entity, join_pairs, filter, false, alias_name, params, next_alias,
      )
    MatchExp::NotExists(target_entity~, join_pairs~, filter~) =>
      self.compile_exists_match_exp(
        mapping, target_entity, join_pairs, filter, true, alias_name, params, next_alias,
      )
    MatchExp::And(_, _) | MatchExp::Or(_, _) | MatchExp::Not(_) =>
      self.compile_match_exp_with_alias(
        mapping, exp, alias_name, params, next_alias,
      )
  }
}

///|
/// Compiles a relation-free cross-entity semi-join (`EXISTS`) or anti-join (`NOT EXISTS`)
/// into a single parameterized correlated subquery, resolving `FilteredEntity` / `MergedEntity`
/// target views, SQLite cross-scale `Decimal` alignment, and arbitrarily nested filters
/// (including nested `HierarchyMatch` recursive CTEs and nested `Exists`/`NotExists`).
fn ERStorage::compile_exists_match_exp(
  self : ERStorage,
  mapping : EntityMapping,
  target_entity : String,
  join_pairs : ArrayView[@core.KeyEquiJoinPair],
  filter : MatchExp,
  negated : Bool,
  alias_name : String,
  params : Array[@driver.SqlValue],
  next_alias : Int32,
) -> (String, Int32) raise StorageError {
  if join_pairs.length() == 0 {
    raise StorageError::InvalidQuery(
      "Exists/NotExists join_pairs must not be empty on " + mapping.entity_name,
    )
  }
  let (target_mapping, target_view_match_opt) = self.resolve_entity_target(
    target_entity,
  )
  let target_alias = "t" + next_alias.to_string()
  let mut cur_alias = next_alias + 1
  let join_conds : Array[String] = []
  for pair in join_pairs {
    let (outer_sql, outer_ent, outer_col, na1) = match
      self.resolve_scalar_path(
        mapping,
        pair.host_property,
        alias_name,
        params,
        cur_alias,
      ) {
      ResolvedScalarPath::DirectOrToOne(
        sql_expr~,
        entity_name~,
        col~,
        next_alias=na,
      ) => (sql_expr, entity_name, col, na)
      ResolvedScalarPath::ToManyChain(..) =>
        raise StorageError::InvalidQuery(
          "Exists/NotExists host_property does not support to-many relation path '" +
          pair.host_property +
          "'",
        )
    }
    let (target_sql, target_ent, target_col, na2) = match
      self.resolve_scalar_path(
        target_mapping,
        pair.source_property,
        target_alias,
        params,
        na1,
      ) {
      ResolvedScalarPath::DirectOrToOne(
        sql_expr~,
        entity_name~,
        col~,
        next_alias=na,
      ) => (sql_expr, entity_name, col, na)
      ResolvedScalarPath::ToManyChain(..) =>
        raise StorageError::InvalidQuery(
          "Exists/NotExists source_property does not support to-many relation path '" +
          pair.source_property +
          "'",
        )
    }
    cur_alias = na2
    match outer_col.logical_kind {
      ColumnLogicalKind::Custom(type_name) =>
        raise StorageError::InvalidQuery(
          "Exists/NotExists join_pairs does not support custom property type '" +
          type_name +
          "' (" +
          outer_ent +
          "." +
          outer_col.property_name +
          ")",
        )
      _ => ()
    }
    match target_col.logical_kind {
      ColumnLogicalKind::Custom(type_name) =>
        raise StorageError::InvalidQuery(
          "Exists/NotExists join_pairs does not support custom property type '" +
          type_name +
          "' (" +
          target_ent +
          "." +
          target_col.property_name +
          ")",
        )
      _ => ()
    }
    let (lhs_cmp, rhs_cmp) = match
      (self.dialect, outer_col.logical_kind, target_col.logical_kind) {
      (
        @driver.Dialect::Sqlite,
        ColumnLogicalKind::Decimal(scale=ls, ..),
        ColumnLogicalKind::Decimal(scale=rs, ..),
      ) if ls != rs =>
        if ls < rs {
          let f = int64_pow10_checked(rs - ls).to_string()
          ("(" + outer_sql + " * " + f + ")", target_sql)
        } else {
          let f = int64_pow10_checked(ls - rs).to_string()
          (outer_sql, "(" + target_sql + " * " + f + ")")
        }
      _ => (outer_sql, target_sql)
    }
    join_conds.push(lhs_cmp + " = " + rhs_cmp)
  }
  let effective_filter = match target_view_match_opt {
    Some(tvm) => MatchExp::And(tvm, filter)
    None => filter
  }
  let (filter_sql, final_alias) = self.compile_match_exp_with_alias(
    target_mapping, effective_filter, target_alias, params, cur_alias,
  )
  let kw = if negated { "NOT EXISTS" } else { "EXISTS" }
  let sql = kw +
    " (SELECT 1 FROM " +
    self.dialect.quote_identifier(target_mapping.table_name) +
    " AS " +
    self.dialect.quote_identifier(target_alias) +
    " WHERE " +
    join_conds.join(" AND ") +
    " AND (" +
    filter_sql +
    "))"
  (sql, final_alias)
}

///|
/// Resolves `parent_key` for `MatchExp::HierarchyMatch` to a physical column on `mapping`,
/// supporting both direct scalar FK properties and self-referential inline FK relation names.
fn ERStorage::resolve_hierarchy_parent_column(
  self : ERStorage,
  mapping : EntityMapping,
  parent_key : String,
) -> String raise StorageError {
  if parent_key.length() == 0 {
    raise StorageError::InvalidQuery(
      "HierarchyMatch parent_key must not be empty on " + mapping.entity_name,
    )
  }
  match mapping.column_by_property.get(parent_key) {
    Some(col) =>
      match col.logical_kind {
        ColumnLogicalKind::Custom(type_name) =>
          raise StorageError::InvalidQuery(
            "HierarchyMatch parent_key '" +
            parent_key +
            "' cannot be custom property type '" +
            type_name +
            "'",
          )
        _ => return col.column_name
      }
    None => ()
  }
  match mapping.relation_endpoints.get(parent_key) {
    Some(ep) => {
      let (rel_mapping, _) = self.resolve_relation_target(ep.relation_name)
      let target_base = self.table_map.resolve_base_entity_name(
        ep.target_entity,
      )
      if target_base != mapping.entity_name {
        raise StorageError::InvalidQuery(
          "HierarchyMatch parent_key '" +
          parent_key +
          "' on " +
          mapping.entity_name +
          " must reference the same entity (found target '" +
          ep.target_entity +
          "')",
        )
      }
      match rel_mapping.layout {
        RelationLayout::InlineForeignKey(host_entity~, fk_column~, ..) =>
          if host_entity == mapping.entity_name &&
            is_fk_on_outer(rel_mapping, ep.direction) {
            fk_column
          } else {
            raise StorageError::InvalidQuery(
              "HierarchyMatch parent_key '" +
              parent_key +
              "' on " +
              mapping.entity_name +
              " must point from child to parent via an inline foreign key",
            )
          }
        RelationLayout::JoinTable(..) =>
          raise StorageError::InvalidQuery(
            "HierarchyMatch parent_key '" +
            parent_key +
            "' on " +
            mapping.entity_name +
            " requires an inline foreign key column, not a join table",
          )
      }
    }
    None =>
      raise StorageError::UnknownProperty(
        entity=mapping.entity_name,
        property=parent_key,
      )
  }
}

///|
fn sqlite_hierarchy_escape_id(col_sql : String) -> String {
  "replace(replace(CAST(" + col_sql + " AS TEXT), '%', '%25'), '|', '%7C')"
}

///|
/// Compiles `MatchExp::HierarchyMatch` into a parameterized cross-dialect `WITH RECURSIVE` CTE
/// subquery with explicit `max_depth` truncation and collision-free cycle protection.
fn ERStorage::compile_hierarchy_match_cte(
  self : ERStorage,
  mapping : EntityMapping,
  parent_key : String,
  root_id : @driver.SqlValue,
  direction : @core.HierarchyDirection,
  include_self : Bool,
  max_depth : Int32,
  alias_name : String,
  params : Array[@driver.SqlValue],
  next_alias : Int32,
) -> (String, Int32) raise StorageError {
  if max_depth <= 0 {
    raise StorageError::InvalidQuery(
      "HierarchyMatch max_depth must be positive on " + mapping.entity_name,
    )
  }
  let parent_col_name = self.resolve_hierarchy_parent_column(
    mapping, parent_key,
  )
  let id_col = require_column(mapping, "id")
  if root_id.is_null() {
    return ("1 = 0", next_alias)
  }
  let normalized_root = match (id_col.logical_kind, root_id) {
    (ColumnLogicalKind::Text, @driver.SqlValue::Int(i)) =>
      @driver.SqlValue::Text(i.to_string())
    _ => self.encode_match_value_for_column(id_col, root_id)
  }
  let cte_name = "__h_" + next_alias.to_string()
  let qcte = self.dialect.quote_identifier(cte_name)
  let qtable = self.dialect.quote_identifier(mapping.table_name)
  let qid = self.dialect.quote_identifier(id_col.column_name)
  let qparent = self.dialect.quote_identifier(parent_col_name)
  let qdepth = self.dialect.quote_identifier("depth")
  let qpath = self.dialect.quote_identifier("path")
  let qnext_parent = self.dialect.quote_identifier("next_parent")
  let qb = self.dialect.quote_identifier("b")
  let qh = self.dialect.quote_identifier("h")

  let (init_path_sql, step_alias, append_path_sql, not_in_path_sql) = match
    self.dialect {
    @driver.Dialect::Sqlite => {
      let step_a = match direction {
        @core.HierarchyDirection::Descendants => "c"
        @core.HierarchyDirection::Ancestors => "p"
      }
      let qstep = self.dialect.quote_identifier(step_a)
      let init_p = "'|' || " +
        sqlite_hierarchy_escape_id(qb + "." + qid) +
        " || '|'"
      let step_esc = sqlite_hierarchy_escape_id(qstep + "." + qid)
      let app_p = qh + "." + qpath + " || " + step_esc + " || '|'"
      let not_in_p = "instr(" +
        qh +
        "." +
        qpath +
        ", '|' || " +
        step_esc +
        " || '|') = 0"
      (init_p, step_a, app_p, not_in_p)
    }
    @driver.Dialect::Postgres => {
      let step_a = match direction {
        @core.HierarchyDirection::Descendants => "c"
        @core.HierarchyDirection::Ancestors => "p"
      }
      let qstep = self.dialect.quote_identifier(step_a)
      let init_p = "ARRAY[" + qb + "." + qid + "]"
      let app_p = qh + "." + qpath + " || " + qstep + "." + qid
      let not_in_p = "NOT (" +
        qstep +
        "." +
        qid +
        " = ANY(" +
        qh +
        "." +
        qpath +
        "))"
      (init_p, step_a, app_p, not_in_p)
    }
  }
  let qstep = self.dialect.quote_identifier(step_alias)

  params.push(normalized_root)
  let p_root = self.dialect.placeholder(params.length())
  params.push(@driver.SqlValue::Int(max_depth.to_int64()))
  let p_depth = self.dialect.placeholder(params.length())

  let cte_body = match direction {
    @core.HierarchyDirection::Descendants =>
      "WITH RECURSIVE " +
      qcte +
      "(" +
      qid +
      ", " +
      qdepth +
      ", " +
      qpath +
      ") AS (" +
      "SELECT " +
      qb +
      "." +
      qid +
      ", 0, " +
      init_path_sql +
      " FROM " +
      qtable +
      " AS " +
      qb +
      " WHERE " +
      qb +
      "." +
      qid +
      " = " +
      p_root +
      " UNION ALL " +
      "SELECT " +
      qstep +
      "." +
      qid +
      ", " +
      qh +
      "." +
      qdepth +
      " + 1, " +
      append_path_sql +
      " FROM " +
      qtable +
      " AS " +
      qstep +
      " INNER JOIN " +
      qcte +
      " AS " +
      qh +
      " ON " +
      qstep +
      "." +
      qparent +
      " = " +
      qh +
      "." +
      qid +
      " WHERE " +
      qh +
      "." +
      qdepth +
      " < " +
      p_depth +
      " AND " +
      not_in_path_sql +
      ")"
    @core.HierarchyDirection::Ancestors =>
      "WITH RECURSIVE " +
      qcte +
      "(" +
      qid +
      ", " +
      qnext_parent +
      ", " +
      qdepth +
      ", " +
      qpath +
      ") AS (" +
      "SELECT " +
      qb +
      "." +
      qid +
      ", " +
      qb +
      "." +
      qparent +
      ", 0, " +
      init_path_sql +
      " FROM " +
      qtable +
      " AS " +
      qb +
      " WHERE " +
      qb +
      "." +
      qid +
      " = " +
      p_root +
      " UNION ALL " +
      "SELECT " +
      qstep +
      "." +
      qid +
      ", " +
      qstep +
      "." +
      qparent +
      ", " +
      qh +
      "." +
      qdepth +
      " + 1, " +
      append_path_sql +
      " FROM " +
      qtable +
      " AS " +
      qstep +
      " INNER JOIN " +
      qcte +
      " AS " +
      qh +
      " ON " +
      qstep +
      "." +
      qid +
      " = " +
      qh +
      "." +
      qnext_parent +
      " WHERE " +
      qh +
      "." +
      qnext_parent +
      " IS NOT NULL AND " +
      qh +
      "." +
      qdepth +
      " < " +
      p_depth +
      " AND " +
      not_in_path_sql +
      ")"
  }
  let depth_filter = if include_self { "" } else { " WHERE " + qdepth + " > 0" }
  let sql = self.qualified_col(alias_name, id_col.column_name) +
    " IN (" +
    cte_body +
    " SELECT DISTINCT " +
    qid +
    " FROM " +
    qcte +
    depth_filter +
    ")"
  (sql, next_alias + 1)
}

///|
/// Appends PostgreSQL `COLLATE "C"` when ordering or range-comparing a `Text`
/// column so PostgreSQL uses deterministic UTF-8 codepoint ordering matching
/// SQLite `BINARY` collation regardless of server `LC_COLLATE` locale.
fn ERStorage::collated_order_expr(
  self : ERStorage,
  sql_expr : String,
  col : ColumnMapping,
) -> String {
  if self.dialect == @driver.Dialect::Postgres &&
    col.logical_kind == ColumnLogicalKind::Text {
    sql_expr + " COLLATE \"C\""
  } else {
    sql_expr
  }
}

///|
fn ERStorage::collated_id_expr(self : ERStorage, alias_name : String) -> String {
  let id_sql = self.qualified_col(alias_name, "id")
  if self.dialect == @driver.Dialect::Postgres {
    id_sql + " COLLATE \"C\""
  } else {
    id_sql
  }
}

///|
fn order_by_direction_and_nulls_sql(ob : OrderBy) -> String {
  let dir_sql = match ob.direction {
    SortDirection::Asc => "ASC"
    SortDirection::Desc => "DESC"
  }
  let nulls_sql = match ob.nulls {
    Some(NullsOrder::NullsFirst) => "NULLS FIRST"
    Some(NullsOrder::NullsLast) => "NULLS LAST"
    None =>
      match ob.direction {
        SortDirection::Asc => "NULLS LAST"
        SortDirection::Desc => "NULLS FIRST"
      }
  }
  dir_sql + " " + nulls_sql
}

///|
fn format_pg_vector_literal(
  vector : Array[Double],
) -> String raise StorageError {
  if vector.length() == 0 {
    raise StorageError::InvalidQuery(
      "OrderByExpr::Distance vector must not be empty",
    )
  }
  let parts : Array[String] = []
  for v in vector {
    if v.is_nan() || v.is_inf() {
      raise StorageError::InvalidQuery(
        "OrderByExpr::Distance vector elements must be finite numbers",
      )
    }
    parts.push(v.to_string())
  }
  "[" + parts.join(",") + "]"
}

///|
fn ERStorage::compile_order_by_sql(
  self : ERStorage,
  mapping : EntityMapping,
  order_by : Array[OrderBy],
  alias_name : String,
  params : Array[@driver.SqlValue],
  next_alias : Int32,
) -> (String, Int32) raise StorageError {
  self.compile_order_by(order_by, alias_name, params, next_alias, (path, na) => {
    self.resolve_scalar_path(mapping, path, alias_name, params, na)
  })
}

///|
/// Orders rows, and those that are equal by the id of the row of `alias_name`.
/// `resolve` finds what a path is, on an entity or on a relation and its ends.
fn ERStorage::compile_order_by(
  self : ERStorage,
  order_by : Array[OrderBy],
  alias_name : String,
  params : Array[@driver.SqlValue],
  next_alias : Int32,
  resolve : (String, Int32) -> ResolvedScalarPath raise StorageError,
) -> (String, Int32) raise StorageError {
  let clauses : Array[String] = []
  let mut cur_a = next_alias
  for ob in order_by {
    match ob.expr {
      OrderByExpr::Property(prop) => {
        let (expr_sql, col, na) = match resolve(prop, cur_a) {
          ResolvedScalarPath::DirectOrToOne(sql_expr~, col~, next_alias=n, ..) =>
            (sql_expr, col, n)
          ResolvedScalarPath::ToManyChain(..) =>
            raise StorageError::InvalidQuery(
              "OrderBy does not support to-many relation path '" + prop + "'",
            )
        }
        cur_a = na
        clauses.push(
          self.collated_order_expr(expr_sql, col) +
          " " +
          order_by_direction_and_nulls_sql(ob),
        )
      }
      OrderByExpr::Distance(property~, vector~, metric~) => {
        let vec_lit = format_pg_vector_literal(vector)
        let (expr_sql, na) = match resolve(property, cur_a) {
          ResolvedScalarPath::DirectOrToOne(sql_expr~, next_alias=n, ..) =>
            (sql_expr, n)
          ResolvedScalarPath::ToManyChain(..) =>
            raise StorageError::InvalidQuery(
              "OrderByExpr::Distance does not support to-many relation path '" +
              property +
              "'",
            )
        }
        if self.dialect == @driver.Dialect::Sqlite {
          raise StorageError::Unsupported(
            "OrderByExpr::Distance is not supported on SQLite (requires PostgreSQL pgvector)",
          )
        }
        cur_a = na
        let op = match metric {
          DistanceMetric::L2 => "<->"
          DistanceMetric::Cosine => "<=>"
          DistanceMetric::InnerProduct => "<#>"
        }
        params.push(@driver.SqlValue::Text(vec_lit))
        let dist_sql = "(" +
          expr_sql +
          " " +
          op +
          " " +
          self.dialect.placeholder(params.length()) +
          "::vector)"
        clauses.push(dist_sql + " " + order_by_direction_and_nulls_sql(ob))
      }
    }
  }
  let needs_tiebreaker = order_by.length() == 0 ||
    (match order_by[order_by.length() - 1].expr {
      OrderByExpr::Property(p) => p != "id"
      _ => true
    })
  if needs_tiebreaker {
    clauses.push(self.collated_id_expr(alias_name) + " ASC")
  }
  (" ORDER BY " + clauses.join(", "), cur_a)
}

///|
fn ERStorage::compile_limit_offset_sql(
  self : ERStorage,
  limit : Int32?,
  offset : Int32?,
) -> String raise StorageError {
  match limit {
    Some(n) if n < 0 =>
      raise StorageError::InvalidQuery("query limit must be non-negative")
    _ => ()
  }
  match offset {
    Some(n) if n < 0 =>
      raise StorageError::InvalidQuery("query offset must be non-negative")
    _ => ()
  }
  match (limit, offset) {
    (Some(l), Some(o)) => " LIMIT " + l.to_string() + " OFFSET " + o.to_string()
    (Some(l), None) => " LIMIT " + l.to_string()
    (None, Some(o)) =>
      match self.dialect {
        @driver.Dialect::Sqlite => " LIMIT -1 OFFSET " + o.to_string()
        @driver.Dialect::Postgres => " OFFSET " + o.to_string()
      }
    (None, None) => ""
  }
}

///|
fn ERStorage::validate_modifier(
  self : ERStorage,
  mapping : EntityMapping,
  modifier : Modifier?,
) -> Unit raise StorageError {
  match modifier {
    None => ()
    Some(m) => {
      let _ = self.compile_limit_offset_sql(m.limit, m.offset)
      let dummy_params : Array[@driver.SqlValue] = []
      let _ = self.compile_order_by_sql(
        mapping,
        m.order_by,
        "t0",
        dummy_params,
        1,
      )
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
fn resolve_row_lock_mode(
  for_update : Bool,
  lock_mode : RowLockMode?,
) -> RowLockMode {
  match lock_mode {
    Some(m) => m
    None => if for_update { RowLockMode::ForUpdate } else { RowLockMode::None }
  }
}

///|
fn compile_row_lock_sql(
  dialect : @driver.Dialect,
  lock_mode : RowLockMode,
) -> String {
  match dialect {
    @driver.Dialect::Postgres =>
      match lock_mode {
        RowLockMode::None => ""
        RowLockMode::ForUpdate => " FOR UPDATE"
        RowLockMode::ForShare => " FOR SHARE"
        RowLockMode::ForUpdateSkipLocked => " FOR UPDATE SKIP LOCKED"
      }
    @driver.Dialect::Sqlite => ""
  }
}

///|
/// Compiles the unaliased physical `RETURNING` projection list for `mapping`
/// (`"phys_col" AS "prop_name", ...`), compatible with SQLite 3.35+ and PostgreSQL.
fn compile_returning_columns_sql(
  dialect : @driver.Dialect,
  mapping : EntityMapping,
) -> String {
  let cols : Array[String] = []
  for col in mapping.columns {
    cols.push(
      dialect.quote_identifier(col.column_name) +
      " AS " +
      dialect.quote_identifier(col.property_name),
    )
  }
  cols.join(", ")
}

///|
fn hnsw_iterative_scan_sql(mode : HnswIterativeScan) -> String {
  match mode {
    HnswIterativeScan::Off => "SET LOCAL hnsw.iterative_scan = 'off'"
    HnswIterativeScan::RelaxedOrder =>
      "SET LOCAL hnsw.iterative_scan = 'relaxed_order'"
    HnswIterativeScan::StrictOrder =>
      "SET LOCAL hnsw.iterative_scan = 'strict_order'"
  }
}

///|
fn validate_distance_alias(
  mapping : EntityMapping,
  alias_name : String,
) -> Unit raise StorageError {
  if !@core.is_valid_identifier(alias_name) {
    raise StorageError::InvalidQuery(
      "include_distance_as alias '" +
      alias_name +
      "' must be a valid identifier",
    )
  }
  if alias_name == "__axiom_total_count" || alias_name.has_prefix("__axiom_ck_") {
    raise StorageError::InvalidQuery(
      "include_distance_as alias '" +
      alias_name +
      "' conflicts with reserved internal column",
    )
  }
  if mapping.column_by_property.contains(alias_name) {
    raise StorageError::InvalidQuery(
      "include_distance_as alias '" +
      alias_name +
      "' conflicts with existing property on " +
      mapping.entity_name,
    )
  }
  for col in mapping.columns {
    if col.column_name == alias_name {
      raise StorageError::InvalidQuery(
        "include_distance_as alias '" +
        alias_name +
        "' conflicts with existing column on " +
        mapping.entity_name,
      )
    }
  }
}

///|
fn find_first_distance_order_by(
  order_by : Array[OrderBy],
) -> (String, Array[Double], DistanceMetric)? {
  for ob in order_by {
    match ob.expr {
      OrderByExpr::Distance(property~, vector~, metric~) =>
        return Some((property, vector, metric))
      _ => ()
    }
  }
  None
}

///|
fn ERStorage::compile_distance_select_projection(
  self : ERStorage,
  mapping : EntityMapping,
  order_by : Array[OrderBy],
  alias_name : String,
  root_alias : String,
  params : Array[@driver.SqlValue],
  next_alias : Int32,
) -> (String, Int32) raise StorageError {
  validate_distance_alias(mapping, alias_name)
  let (property, vector, metric) = match
    find_first_distance_order_by(order_by) {
    Some(d) => d
    None =>
      raise StorageError::InvalidQuery(
        "include_distance_as requires an OrderByExpr::Distance in order_by",
      )
  }
  let vec_lit = format_pg_vector_literal(vector)
  let (expr_sql, na) = match
    self.resolve_scalar_path(mapping, property, root_alias, params, next_alias) {
    ResolvedScalarPath::DirectOrToOne(sql_expr~, next_alias=n, ..) =>
      (sql_expr, n)
    ResolvedScalarPath::ToManyChain(..) =>
      raise StorageError::InvalidQuery(
        "OrderByExpr::Distance does not support to-many relation path '" +
        property +
        "'",
      )
  }
  if self.dialect == @driver.Dialect::Sqlite {
    raise StorageError::Unsupported(
      "OrderByExpr::Distance is not supported on SQLite (requires PostgreSQL pgvector)",
    )
  }
  let op = match metric {
    DistanceMetric::L2 => "<->"
    DistanceMetric::Cosine => "<=>"
    DistanceMetric::InnerProduct => "<#>"
  }
  params.push(@driver.SqlValue::Text(vec_lit))
  let dist_sql = "(" +
    expr_sql +
    " " +
    op +
    " " +
    self.dialect.placeholder(params.length()) +
    "::vector) AS " +
    self.dialect.quote_identifier(alias_name)
  (dist_sql, na)
}

///|
fn decode_virtual_distance_value(
  raw : @driver.SqlValue,
) -> @driver.SqlValue raise StorageError {
  if raw.is_null() {
    @driver.SqlValue::Null
  } else {
    @driver.SqlValue::Float(
      parse_double_from_sql_value(raw, "include_distance_as"),
    )
  }
}

///|
fn ERStorage::build_select_sql_for_props(
  self : ERStorage,
  mapping : EntityMapping,
  prop_names : Array[String],
  match_exp : MatchExp,
  limit~ : Int32? = None,
  modifier~ : Modifier? = None,
  for_update~ : Bool = false,
  lock_mode~ : RowLockMode? = None,
  include_distance_as~ : String? = None,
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
  let order_by = match modifier {
    Some(m) => m.order_by
    None => []
  }
  let mut cur_alias = 1
  match include_distance_as {
    Some(alias_name) => {
      let (dist_col_sql, na) = self.compile_distance_select_projection(
        mapping, order_by, alias_name, root_alias, params, cur_alias,
      )
      selected_cols.push(dist_col_sql)
      cur_alias = na
    }
    None => ()
  }
  let (where_sql, after_where_alias) = self.compile_match_exp_with_alias(
    mapping, match_exp, root_alias, params, cur_alias,
  )
  let (order_sql, _) = self.compile_order_by_sql(
    mapping, order_by, root_alias, params, after_where_alias,
  )
  let eff_limit = match modifier {
    Some(m) =>
      match m.limit {
        Some(l) => Some(l)
        None => limit
      }
    None => limit
  }
  let eff_offset = match modifier {
    Some(m) => m.offset
    None => None
  }
  let limit_offset_sql = self.compile_limit_offset_sql(eff_limit, eff_offset)
  let eff_lock = resolve_row_lock_mode(for_update, lock_mode)
  let lock_sql = compile_row_lock_sql(self.dialect, eff_lock)
  let sql = "SELECT " +
    selected_cols.join(", ") +
    " FROM " +
    self.dialect.quote_identifier(mapping.table_name) +
    " AS " +
    self.dialect.quote_identifier(root_alias) +
    " WHERE " +
    where_sql +
    order_sql +
    limit_offset_sql +
    lock_sql
  validate_compiled_sql(self.dialect, sql, params)
  (sql, params)
}

///|
/// Structural SQL/parameter consistency invariant enforced across all storage SQL builders:
/// - For SQLite (`?`): the exact count of unquoted `?` placeholders must equal `params.length()`.
/// - For PostgreSQL (`$k`): unquoted placeholders must appear in strictly sequential order
///   `$1, $2, ..., $N` where `N == params.length()`, preventing PostgreSQL's numbered placeholders
///   from masking positional parameter inversions or leaked early-return parameters.
fn validate_compiled_sql(
  dialect : @driver.Dialect,
  sql : String,
  params : Array[@driver.SqlValue],
) -> Unit raise StorageError {
  let chars = sql.to_array()
  let n = chars.length()
  let mut i = 0
  let mut in_single = false
  let mut in_double = false
  let mut expected_pg = 1
  let mut sqlite_count = 0
  while i < n {
    let ch = chars[i]
    if in_single {
      if ch == '\'' {
        if i + 1 < n && chars[i + 1] == '\'' {
          i = i + 2
          continue
        }
        in_single = false
      }
      i = i + 1
      continue
    }
    if in_double {
      if ch == '"' {
        if i + 1 < n && chars[i + 1] == '"' {
          i = i + 2
          continue
        }
        in_double = false
      }
      i = i + 1
      continue
    }
    if ch == '\'' {
      in_single = true
      i = i + 1
      continue
    }
    if ch == '"' {
      in_double = true
      i = i + 1
      continue
    }
    match dialect {
      @driver.Dialect::Sqlite =>
        if ch == '?' {
          sqlite_count = sqlite_count + 1
        }
      @driver.Dialect::Postgres =>
        if ch == '$' && i + 1 < n && chars[i + 1] >= '0' && chars[i + 1] <= '9' {
          let mut num = 0
          let mut j = i + 1
          while j < n && chars[j] >= '0' && chars[j] <= '9' {
            num = num * 10 + (chars[j].to_int() - '0'.to_int())
            j = j + 1
          }
          if num != expected_pg {
            raise StorageError::InvalidQuery(
              "SQL placeholder order mismatch (postgres): expected $" +
              expected_pg.to_string() +
              ", found $" +
              num.to_string(),
            )
          }
          expected_pg = expected_pg + 1
          i = j
          continue
        }
    }
    i = i + 1
  }
  match dialect {
    @driver.Dialect::Sqlite =>
      if sqlite_count != params.length() {
        raise StorageError::InvalidQuery(
          "SQL placeholder count mismatch (sqlite): expected " +
          params.length().to_string() +
          " params, found " +
          sqlite_count.to_string() +
          " placeholders",
        )
      }
    @driver.Dialect::Postgres =>
      if expected_pg - 1 != params.length() {
        raise StorageError::InvalidQuery(
          "SQL placeholder count mismatch (postgres): expected " +
          params.length().to_string() +
          " params, found " +
          (expected_pg - 1).to_string() +
          " placeholders",
        )
      }
  }
}

///|
async fn ERStorage::checked_query_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  sql : String,
  params : Array[@driver.SqlValue],
) -> Array[@driver.SqlRow] raise StorageError {
  validate_compiled_sql(self.dialect, sql, params)
  tx.query(sql, params) catch {
    err => raise StorageError::Driver(err)
  }
}

///|
async fn ERStorage::checked_run_query(
  self : ERStorage,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
  sql : String,
  params : Array[@driver.SqlValue],
) -> Array[@driver.SqlRow] raise StorageError {
  validate_compiled_sql(self.dialect, sql, params)
  run_query(sql, params) catch {
    err => raise lift_driver_or_storage_error(err)
  }
}
