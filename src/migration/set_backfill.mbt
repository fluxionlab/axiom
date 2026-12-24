///|
/// White-box execution statistics returned inside `MigrationPlan` to prove set-based SQL
/// backfill pushdown and Keyset batching invariants.
#derive(Eq, Debug)
pub(all) struct MigrationExecutionStats {
  set_based_sql_backfills : Int32
  keyset_batches_executed : Int32
  max_batch_rows_read : Int32
  used_batched_short_tx : Bool
}

///|
pub fn MigrationExecutionStats::empty() -> MigrationExecutionStats {
  {
    set_based_sql_backfills: 0,
    keyset_batches_executed: 0,
    max_batch_rows_read: 0,
    used_batched_short_tx: false,
  }
}

///|
priv struct ExecutionStatsTracker {
  mut set_based_sql_backfills : Int32
  mut keyset_batches_executed : Int32
  mut max_batch_rows_read : Int32
  mut used_batched_short_tx : Bool
}

///|
fn ExecutionStatsTracker::new() -> ExecutionStatsTracker {
  {
    set_based_sql_backfills: 0,
    keyset_batches_executed: 0,
    max_batch_rows_read: 0,
    used_batched_short_tx: false,
  }
}

///|
fn ExecutionStatsTracker::record_set_based_sql_backfill(
  self : ExecutionStatsTracker,
) -> Unit {
  self.set_based_sql_backfills = self.set_based_sql_backfills + 1
}

///|
fn ExecutionStatsTracker::record_keyset_batch(
  self : ExecutionStatsTracker,
  rows_read : Int32,
) -> Unit {
  if rows_read > 0 {
    self.keyset_batches_executed = self.keyset_batches_executed + 1
    if rows_read > self.max_batch_rows_read {
      self.max_batch_rows_read = rows_read
    }
  }
}

///|
fn ExecutionStatsTracker::mark_batched_short_tx(
  self : ExecutionStatsTracker,
) -> Unit {
  self.used_batched_short_tx = true
}

///|
fn ExecutionStatsTracker::snapshot(
  self : ExecutionStatsTracker,
) -> MigrationExecutionStats {
  {
    set_based_sql_backfills: self.set_based_sql_backfills,
    keyset_batches_executed: self.keyset_batches_executed,
    max_batch_rows_read: self.max_batch_rows_read,
    used_batched_short_tx: self.used_batched_short_tx,
  }
}

///|
fn record_set_based_sql_backfill_opt(stats : ExecutionStatsTracker?) -> Unit {
  match stats {
    Some(s) => s.record_set_based_sql_backfill()
    None => ()
  }
}

///|
fn record_keyset_batch_opt(
  stats : ExecutionStatsTracker?,
  rows_read : Int32,
) -> Unit {
  match stats {
    Some(s) => s.record_keyset_batch(rows_read)
    None => ()
  }
}

///|
/// Maximum signed 64-bit integer value (`2^63 - 1`).
let set_backfill_max_i64 : Int64 = 9223372036854775807L

///|
fn is_inline_builtin_property(
  schema : @core.Schema,
  record_name : String,
  property_name : String,
  col : @storage.ColumnMapping,
) -> Bool {
  match col.logical_kind {
    @storage.ColumnLogicalKind::Custom(_) => return false
    _ => ()
  }
  match find_schema_property_def(schema, record_name, property_name) {
    Some(prop) => prop.storage_mode == @core.StorageMode::Inline
    None => true
  }
}

///|
fn typed_placeholder_sql(
  dialect : @driver.Dialect,
  param_index : Int32,
  logical_kind : @storage.ColumnLogicalKind,
) -> String {
  let ph = dialect.placeholder(param_index)
  match dialect {
    @driver.Dialect::Sqlite => ph
    @driver.Dialect::Postgres =>
      match logical_kind {
        @storage.ColumnLogicalKind::Decimal(precision~, scale~) =>
          "CAST(" +
          ph +
          " AS NUMERIC(" +
          precision.to_string() +
          ", " +
          scale.to_string() +
          "))"
        @storage.ColumnLogicalKind::Int => "CAST(" + ph + " AS BIGINT)"
        @storage.ColumnLogicalKind::Float =>
          "CAST(" + ph + " AS DOUBLE PRECISION)"
        @storage.ColumnLogicalKind::Bool => "CAST(" + ph + " AS BOOLEAN)"
        @storage.ColumnLogicalKind::Text => "CAST(" + ph + " AS TEXT)"
        @storage.ColumnLogicalKind::Json => "CAST(" + ph + " AS JSONB)"
        @storage.ColumnLogicalKind::Bytes => "CAST(" + ph + " AS BYTEA)"
        @storage.ColumnLogicalKind::Custom(_) => ph
      }
  }
}

///|
fn typed_comparison_placeholder_sql(
  dialect : @driver.Dialect,
  param_index : Int32,
  logical_kind : @storage.ColumnLogicalKind,
) -> String {
  let ph = dialect.placeholder(param_index)
  match dialect {
    @driver.Dialect::Sqlite => ph
    @driver.Dialect::Postgres =>
      match logical_kind {
        @storage.ColumnLogicalKind::Decimal(..) => "CAST(" + ph + " AS NUMERIC)"
        @storage.ColumnLogicalKind::Int => "CAST(" + ph + " AS BIGINT)"
        @storage.ColumnLogicalKind::Float =>
          "CAST(" + ph + " AS DOUBLE PRECISION)"
        @storage.ColumnLogicalKind::Bool => "CAST(" + ph + " AS BOOLEAN)"
        @storage.ColumnLogicalKind::Text => "CAST(" + ph + " AS TEXT)"
        @storage.ColumnLogicalKind::Json => "CAST(" + ph + " AS JSONB)"
        @storage.ColumnLogicalKind::Bytes => "CAST(" + ph + " AS BYTEA)"
        @storage.ColumnLogicalKind::Custom(_) => ph
      }
  }
}

///|
fn collated_column_expr(
  dialect : @driver.Dialect,
  alias_name : String,
  col : @storage.ColumnMapping,
) -> String {
  let base = alias_name + "." + dialect.quote_identifier(col.column_name)
  match (dialect, col.logical_kind) {
    (@driver.Dialect::Postgres, @storage.ColumnLogicalKind::Text) =>
      base + " COLLATE \"C\""
    _ => base
  }
}

///|
fn collated_id_expr(dialect : @driver.Dialect, alias_name : String) -> String {
  let base = alias_name + "." + dialect.quote_identifier("id")
  match dialect {
    @driver.Dialect::Postgres => base + " COLLATE \"C\""
    @driver.Dialect::Sqlite => base
  }
}

///|
fn encode_param_for_column_opt(
  dialect : @driver.Dialect,
  col : @storage.ColumnMapping,
  val : @driver.SqlValue,
) -> @driver.SqlValue? {
  if val.is_null() {
    return Some(@driver.SqlValue::Null)
  }
  match col.logical_kind {
    @storage.ColumnLogicalKind::Decimal(precision~, scale~) =>
      Some(
        @storage.encode_decimal_for_column(dialect, val, precision, scale) catch {
          _ => return None
        },
      )
    @storage.ColumnLogicalKind::Int =>
      match val {
        @driver.SqlValue::Int(i) => Some(@driver.SqlValue::Int(i))
        @driver.SqlValue::Float(f) => {
          let i = f.to_int64()
          if i.to_double() == f {
            Some(@driver.SqlValue::Int(i))
          } else {
            None
          }
        }
        @driver.SqlValue::Bool(b) =>
          Some(@driver.SqlValue::Int(if b { 1L } else { 0L }))
        _ => None
      }
    @storage.ColumnLogicalKind::Float =>
      match val {
        @driver.SqlValue::Float(f) =>
          if f.is_nan() || f.is_inf() {
            None
          } else {
            Some(@driver.SqlValue::Float(f))
          }
        @driver.SqlValue::Int(i) => Some(@driver.SqlValue::Float(i.to_double()))
        _ => None
      }
    @storage.ColumnLogicalKind::Bool =>
      match val {
        @driver.SqlValue::Bool(b) => Some(@driver.SqlValue::Bool(b))
        @driver.SqlValue::Int(0L) => Some(@driver.SqlValue::Bool(false))
        @driver.SqlValue::Int(1L) => Some(@driver.SqlValue::Bool(true))
        _ => None
      }
    @storage.ColumnLogicalKind::Text =>
      match val {
        @driver.SqlValue::Text(s) => Some(@driver.SqlValue::Text(s))
        _ => None
      }
    @storage.ColumnLogicalKind::Json =>
      match val {
        @driver.SqlValue::Text(s) => Some(@driver.SqlValue::Text(s))
        _ => None
      }
    @storage.ColumnLogicalKind::Bytes =>
      match val {
        @driver.SqlValue::Bytes(bs) => Some(@driver.SqlValue::Bytes(bs))
        _ => None
      }
    @storage.ColumnLogicalKind::Custom(_) => None
  }
}

///|
/// Converts a `LookupProjectionField.default_value` JSON value into a normalized `SqlValue`
/// matching `LookupHandle` (`src/computations/lookup.mbt`).
fn lookup_default_json_to_sql_value_opt(
  j : Json,
  logical_kind : @storage.ColumnLogicalKind,
) -> @driver.SqlValue? {
  match j {
    Null => Some(@driver.SqlValue::Null)
    True =>
      match logical_kind {
        @storage.ColumnLogicalKind::Bool => Some(@driver.SqlValue::Bool(true))
        @storage.ColumnLogicalKind::Json => Some(@driver.SqlValue::Text("true"))
        _ => None
      }
    False =>
      match logical_kind {
        @storage.ColumnLogicalKind::Bool => Some(@driver.SqlValue::Bool(false))
        @storage.ColumnLogicalKind::Json =>
          Some(@driver.SqlValue::Text("false"))
        _ => None
      }
    String(s) =>
      match logical_kind {
        @storage.ColumnLogicalKind::Decimal(precision~, scale~) => {
          let parsed = @core.DecimalValue::from_string(s) catch {
            _ => return None
          }
          let rescaled = parsed.normalize().rescale(scale) catch {
              _ => return None
            }
          if !rescaled.fits_precision(precision, scale) {
            return None
          }
          Some(@driver.SqlValue::Decimal(rescaled))
        }
        @storage.ColumnLogicalKind::Text => Some(@driver.SqlValue::Text(s))
        @storage.ColumnLogicalKind::Json =>
          Some(@driver.SqlValue::Text(@text.json_text(j)))
        _ => None
      }
    Number(n, repr~) =>
      match logical_kind {
        @storage.ColumnLogicalKind::Int => {
          let i = n.to_int64()
          if i.to_double() == n {
            Some(@driver.SqlValue::Int(i))
          } else {
            None
          }
        }
        @storage.ColumnLogicalKind::Float =>
          if n.is_nan() || n.is_inf() {
            None
          } else {
            Some(@driver.SqlValue::Float(if n == 0.0 { 0.0 } else { n }))
          }
        @storage.ColumnLogicalKind::Decimal(precision~, scale~) => {
          let raw = match repr {
            Some(r) if r.length() > 0 => r
            _ => n.to_string()
          }
          let parsed = @core.DecimalValue::from_string(raw) catch {
            _ => return None
          }
          let rescaled = parsed.normalize().rescale(scale) catch {
              _ => return None
            }
          if !rescaled.fits_precision(precision, scale) {
            return None
          }
          Some(@driver.SqlValue::Decimal(rescaled))
        }
        @storage.ColumnLogicalKind::Json =>
          Some(@driver.SqlValue::Text(@text.json_text(j)))
        _ => None
      }
    Array(_) | Object(_) =>
      match logical_kind {
        @storage.ColumnLogicalKind::Json | @storage.ColumnLogicalKind::Text =>
          Some(@driver.SqlValue::Text(@text.json_text(j)))
        _ => None
      }
  }
}

///|
/// Compiles a local-only `@storage.MatchExp` (verified by `@storage.is_local_only_match_exp`)
/// into exact cross-dialect parameterized SQL preserving SQL 3VL, `Decimal` scaling,
/// PostgreSQL C-collation text ordering, and case-sensitive string matching.
fn compile_local_match_exp_sql(
  dialect : @driver.Dialect,
  col_by_prop : Map[String, @storage.ColumnMapping],
  alias_name : String,
  exp : @storage.MatchExp,
  params : Array[@driver.SqlValue],
) -> String? {
  let get_col = fn(prop : String) -> @storage.ColumnMapping? {
    let clean = if prop.has_prefix("record.") {
      prop[7:].to_owned()
    } else {
      prop
    }
    match col_by_prop.get(clean) {
      Some(cm) =>
        match cm.logical_kind {
          @storage.ColumnLogicalKind::Custom(_) => None
          _ => Some(cm)
        }
      None => None
    }
  }
  let qcol = fn(cm : @storage.ColumnMapping) -> String {
    alias_name + "." + dialect.quote_identifier(cm.column_name)
  }
  match exp {
    @storage.MatchExp::All => Some("1 = 1")
    @storage.MatchExp::Eq(field, val) => {
      let col = match get_col(field) {
        Some(c) => c
        None => return None
      }
      if val.is_null() {
        Some(qcol(col) + " IS NULL")
      } else {
        let enc = match encode_param_for_column_opt(dialect, col, val) {
          Some(v) => v
          None => return None
        }
        params.push(enc)
        Some(
          qcol(col) +
          " = " +
          typed_comparison_placeholder_sql(
            dialect,
            params.length(),
            col.logical_kind,
          ),
        )
      }
    }
    @storage.MatchExp::Ne(field, val) => {
      let col = match get_col(field) {
        Some(c) => c
        None => return None
      }
      if val.is_null() {
        Some(qcol(col) + " IS NOT NULL")
      } else {
        let enc = match encode_param_for_column_opt(dialect, col, val) {
          Some(v) => v
          None => return None
        }
        params.push(enc)
        Some(
          qcol(col) +
          " <> " +
          typed_comparison_placeholder_sql(
            dialect,
            params.length(),
            col.logical_kind,
          ),
        )
      }
    }
    @storage.MatchExp::Gt(field, val)
    | @storage.MatchExp::Gte(field, val)
    | @storage.MatchExp::Lt(field, val)
    | @storage.MatchExp::Lte(field, val) => {
      if val.is_null() {
        return None
      }
      let col = match get_col(field) {
        Some(c) => c
        None => return None
      }
      let enc = match encode_param_for_column_opt(dialect, col, val) {
        Some(v) => v
        None => return None
      }
      let op = match exp {
        @storage.MatchExp::Gt(_, _) => ">"
        @storage.MatchExp::Gte(_, _) => ">="
        @storage.MatchExp::Lt(_, _) => "<"
        _ => "<="
      }
      params.push(enc)
      let lhs = collated_column_expr(dialect, alias_name, col)
      Some(
        lhs +
        " " +
        op +
        " " +
        typed_comparison_placeholder_sql(
          dialect,
          params.length(),
          col.logical_kind,
        ),
      )
    }
    @storage.MatchExp::IsNull(field) => {
      let col = match get_col(field) {
        Some(c) => c
        None => return None
      }
      Some(qcol(col) + " IS NULL")
    }
    @storage.MatchExp::IsNotNull(field) => {
      let col = match get_col(field) {
        Some(c) => c
        None => return None
      }
      Some(qcol(col) + " IS NOT NULL")
    }
    @storage.MatchExp::In(field, vals) => {
      let col = match get_col(field) {
        Some(c) => c
        None => return None
      }
      if vals.length() == 0 {
        return Some("1 = 0")
      }
      let phs : Array[String] = []
      for v in vals {
        if v.is_null() {
          return None
        }
        let enc = match encode_param_for_column_opt(dialect, col, v) {
          Some(ev) => ev
          None => return None
        }
        params.push(enc)
        phs.push(
          typed_comparison_placeholder_sql(
            dialect,
            params.length(),
            col.logical_kind,
          ),
        )
      }
      Some(qcol(col) + " IN (" + phs.join(", ") + ")")
    }
    @storage.MatchExp::NotIn(field, vals) => {
      let col = match get_col(field) {
        Some(c) => c
        None => return None
      }
      if vals.length() == 0 {
        return Some("1 = 1")
      }
      let phs : Array[String] = []
      for v in vals {
        if v.is_null() {
          return None
        }
        let enc = match encode_param_for_column_opt(dialect, col, v) {
          Some(ev) => ev
          None => return None
        }
        params.push(enc)
        phs.push(
          typed_comparison_placeholder_sql(
            dialect,
            params.length(),
            col.logical_kind,
          ),
        )
      }
      Some(qcol(col) + " NOT IN (" + phs.join(", ") + ")")
    }
    @storage.MatchExp::Contains(field, needle) => {
      let col = match get_col(field) {
        Some(c) => c
        None => return None
      }
      if col.logical_kind != @storage.ColumnLogicalKind::Text {
        return None
      }
      match dialect {
        @driver.Dialect::Sqlite => {
          params.push(@driver.SqlValue::Text(needle))
          Some(
            "INSTR(" +
            qcol(col) +
            ", " +
            dialect.placeholder(params.length()) +
            ") > 0",
          )
        }
        @driver.Dialect::Postgres => {
          params.push(
            @driver.SqlValue::Text("%" + escape_sql_like_literal(needle) + "%"),
          )
          Some(
            qcol(col) +
            " LIKE CAST(" +
            dialect.placeholder(params.length()) +
            " AS TEXT) ESCAPE '\\'",
          )
        }
      }
    }
    @storage.MatchExp::StartsWith(field, prefix) => {
      let col = match get_col(field) {
        Some(c) => c
        None => return None
      }
      if col.logical_kind != @storage.ColumnLogicalKind::Text {
        return None
      }
      match dialect {
        @driver.Dialect::Sqlite => {
          params.push(@driver.SqlValue::Text(prefix))
          let p1 = dialect.placeholder(params.length())
          params.push(@driver.SqlValue::Text(prefix))
          let p2 = dialect.placeholder(params.length())
          Some("SUBSTR(" + qcol(col) + ", 1, LENGTH(" + p1 + ")) = " + p2)
        }
        @driver.Dialect::Postgres => {
          params.push(
            @driver.SqlValue::Text(escape_sql_like_literal(prefix) + "%"),
          )
          Some(
            qcol(col) +
            " LIKE CAST(" +
            dialect.placeholder(params.length()) +
            " AS TEXT) ESCAPE '\\'",
          )
        }
      }
    }
    @storage.MatchExp::EndsWith(field, suffix) => {
      let col = match get_col(field) {
        Some(c) => c
        None => return None
      }
      if col.logical_kind != @storage.ColumnLogicalKind::Text {
        return None
      }
      match dialect {
        @driver.Dialect::Sqlite => {
          params.push(@driver.SqlValue::Text(suffix))
          let p1 = dialect.placeholder(params.length())
          params.push(@driver.SqlValue::Text(suffix))
          let p2 = dialect.placeholder(params.length())
          params.push(@driver.SqlValue::Text(suffix))
          let p3 = dialect.placeholder(params.length())
          Some(
            "(LENGTH(" +
            qcol(col) +
            ") >= LENGTH(" +
            p1 +
            ") AND SUBSTR(" +
            qcol(col) +
            ", LENGTH(" +
            qcol(col) +
            ") - LENGTH(" +
            p2 +
            ") + 1) = " +
            p3 +
            ")",
          )
        }
        @driver.Dialect::Postgres => {
          params.push(
            @driver.SqlValue::Text("%" + escape_sql_like_literal(suffix)),
          )
          Some(
            qcol(col) +
            " LIKE CAST(" +
            dialect.placeholder(params.length()) +
            " AS TEXT) ESCAPE '\\'",
          )
        }
      }
    }
    @storage.MatchExp::Between(field, lo, hi) => {
      if lo.is_null() || hi.is_null() {
        return None
      }
      let col = match get_col(field) {
        Some(c) => c
        None => return None
      }
      let enc_lo = match encode_param_for_column_opt(dialect, col, lo) {
        Some(v) => v
        None => return None
      }
      let enc_hi = match encode_param_for_column_opt(dialect, col, hi) {
        Some(v) => v
        None => return None
      }
      params.push(enc_lo)
      let p_lo = typed_comparison_placeholder_sql(
        dialect,
        params.length(),
        col.logical_kind,
      )
      params.push(enc_hi)
      let p_hi = typed_comparison_placeholder_sql(
        dialect,
        params.length(),
        col.logical_kind,
      )
      let lhs = collated_column_expr(dialect, alias_name, col)
      Some("(" + lhs + " >= " + p_lo + " AND " + lhs + " <= " + p_hi + ")")
    }
    @storage.MatchExp::FieldRef(lf, op, rf) => {
      let lc = match get_col(lf) {
        Some(c) => c
        None => return None
      }
      let rc = match get_col(rf) {
        Some(c) => c
        None => return None
      }
      if lc.logical_kind != rc.logical_kind {
        return None
      }
      let op_sql = match op {
        @storage.FieldRefOp::Eq => "="
        @storage.FieldRefOp::Ne => "<>"
        @storage.FieldRefOp::Gt => ">"
        @storage.FieldRefOp::Gte => ">="
        @storage.FieldRefOp::Lt => "<"
        @storage.FieldRefOp::Lte => "<="
      }
      let lhs = match op {
        @storage.FieldRefOp::Eq | @storage.FieldRefOp::Ne => qcol(lc)
        _ => collated_column_expr(dialect, alias_name, lc)
      }
      let rhs = match op {
        @storage.FieldRefOp::Eq | @storage.FieldRefOp::Ne => qcol(rc)
        _ => collated_column_expr(dialect, alias_name, rc)
      }
      Some("(" + lhs + " " + op_sql + " " + rhs + ")")
    }
    @storage.MatchExp::And(l, r) => {
      let ls = match
        compile_local_match_exp_sql(dialect, col_by_prop, alias_name, l, params) {
        Some(s) => s
        None => return None
      }
      let rs = match
        compile_local_match_exp_sql(dialect, col_by_prop, alias_name, r, params) {
        Some(s) => s
        None => return None
      }
      Some("(" + ls + " AND " + rs + ")")
    }
    @storage.MatchExp::Or(l, r) => {
      let ls = match
        compile_local_match_exp_sql(dialect, col_by_prop, alias_name, l, params) {
        Some(s) => s
        None => return None
      }
      let rs = match
        compile_local_match_exp_sql(dialect, col_by_prop, alias_name, r, params) {
        Some(s) => s
        None => return None
      }
      Some("(" + ls + " OR " + rs + ")")
    }
    @storage.MatchExp::Not(inner) => {
      let isql = match
        compile_local_match_exp_sql(
          dialect, col_by_prop, alias_name, inner, params,
        ) {
        Some(s) => s
        None => return None
      }
      Some("(NOT (" + isql + "))")
    }
    @storage.MatchExp::Like(_, _)
    | @storage.MatchExp::NotLike(_, _)
    | @storage.MatchExp::RelationMatch(_, _)
    | @storage.MatchExp::RelationLinkMatch(_, _, _)
    | @storage.MatchExp::HierarchyMatch(..)
    | @storage.MatchExp::Exists(..)
    | @storage.MatchExp::NotExists(..)
    | @storage.MatchExp::CustomOp(_, _, _) => None
  }
}

///|
/// Resolved physical table specification for a concrete entity, merged entity input,
/// local-only `FilteredEntity` / `MergedEntity` view, or `JoinTable` relation.
priv struct SetBackfillTableSpec {
  base_name : String
  table_name : String
  col_by_prop : Map[String, @storage.ColumnMapping]
  entity_mapping : @storage.EntityMapping?
  extra_match : @storage.MatchExp?
}

///|
fn resolve_set_backfill_table_spec(
  tm : @storage.EntityToTableMap,
  record_name : String,
) -> SetBackfillTableSpec? {
  if tm.is_abstract_entity(record_name) || tm.is_abstract_relation(record_name) {
    return None
  }
  // 1. Concrete merged entity input (base table + `_type_` discriminator)
  match tm.get_merged_entity_input(record_name) {
    Some(mi) =>
      match tm.get_entity(mi.physical_base_name) {
        Some(em) =>
          return Some({
            base_name: mi.physical_base_name,
            table_name: em.table_name,
            col_by_prop: em.column_by_property,
            entity_mapping: Some(em),
            extra_match: Some(
              @storage.MatchExp::Eq(
                @storage.merged_type_column_name,
                @driver.SqlValue::Text(mi.discriminator_value),
              ),
            ),
          })
        None => return None
      }
    None => ()
  }
  // 2. Entity view (`FilteredEntity` or `MergedEntity`)
  match tm.get_view(record_name) {
    Some(v) => {
      if v.base_is_relation {
        return None
      }
      let em = match tm.get_entity(v.resolved_base_name) {
        Some(m) => m
        None => return None
      }
      if !@storage.is_local_only_match_exp(em, v.resolved_match_exp) {
        return None
      }
      return Some({
        base_name: v.resolved_base_name,
        table_name: em.table_name,
        col_by_prop: em.column_by_property,
        entity_mapping: Some(em),
        extra_match: Some(v.resolved_match_exp),
      })
    }
    None => ()
  }
  // 3. Concrete entity
  match tm.get_entity(record_name) {
    Some(em) =>
      return Some({
        base_name: em.entity_name,
        table_name: em.table_name,
        col_by_prop: em.column_by_property,
        entity_mapping: Some(em),
        extra_match: None,
      })
    None => ()
  }
  // 4. Concrete JoinTable relation
  match tm.get_relation(record_name) {
    Some(rm) =>
      match rm.layout {
        @storage.RelationLayout::JoinTable(table_name~, ..) =>
          return Some({
            base_name: rm.relation_name,
            table_name,
            col_by_prop: rm.column_by_property,
            entity_mapping: None,
            extra_match: None,
          })
        _ => return None
      }
    None => None
  }
}

///|
/// Set-based parameterized SQL backfill for newly added fact property defaults (`Literal` / `NowMs`).
/// Returns `true` if executed in database via single `UPDATE ... WHERE <col> IS NULL`
/// without pulling any rows into heap memory; returns `false` for a backfill generator, custom codecs,
/// or `ExternalBlobRef` so caller falls back to the storage row API.
async fn try_backfill_fact_property_set_sql_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  bf : FactPropertyBackfillPlan,
  now_ms : Int64,
  stats : ExecutionStatsTracker?,
) -> Bool raise MigrationError {
  let tm = controller
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
  let prop = match
    find_schema_property_def(
      controller.schema,
      bf.record_name,
      bf.property_name,
    ) {
    Some(p) => p
    None => return false
  }
  if prop.storage_mode != @core.StorageMode::Inline {
    return false
  }
  if prop.backfill_generator is Some(_) {
    return false
  }
  let raw_val : @driver.SqlValue = match prop.default_value {
    Some(@core.DefaultValueSpec::Literal(j)) => {
      let lk = find_column_logical_kind(tm, bf.record_name, bf.property_name)
      json_literal_to_sql_value(j.to_json(), lk)
    }
    Some(@core.DefaultValueSpec::NowMs) => @driver.SqlValue::Int(now_ms)
    None => return false
  }

  let d = tx.dialect()
  let mut table_name = ""
  let mut col_mapping_opt : @storage.ColumnMapping? = None
  let extra_where : Array[String] = []
  let where_params : Array[@driver.SqlValue] = []

  if tm.is_relation_or_relation_view(bf.record_name) {
    match tm.get_merged_relation_input(bf.record_name) {
      Some(mi) =>
        match tm.get_relation(mi.physical_base_name) {
          Some(rm) =>
            match rm.layout {
              @storage.RelationLayout::JoinTable(table_name=jt, ..) => {
                table_name = jt
                col_mapping_opt = rm.column_by_property.get(bf.property_name)
                where_params.push(
                  @driver.SqlValue::Text(mi.discriminator_value),
                )
                extra_where.push(
                  d.quote_identifier(@storage.merged_type_column_name) + " = ?",
                )
              }
              _ => return false
            }
          None => return false
        }
      None =>
        match tm.get_relation(bf.record_name) {
          Some(rm) =>
            match rm.layout {
              @storage.RelationLayout::JoinTable(table_name=jt, ..) => {
                table_name = jt
                col_mapping_opt = rm.column_by_property.get(bf.property_name)
              }
              @storage.RelationLayout::InlineForeignKey(
                host_entity~,
                fk_column~,
                ..
              ) =>
                match tm.get_entity(host_entity) {
                  Some(em) => {
                    table_name = em.table_name
                    col_mapping_opt = em.column_by_property.get(
                      bf.property_name,
                    )
                    extra_where.push(
                      d.quote_identifier(fk_column) + " IS NOT NULL",
                    )
                  }
                  None => return false
                }
            }
          None => return false
        }
    }
  } else {
    match tm.get_merged_entity_input(bf.record_name) {
      Some(mi) =>
        match tm.get_entity(mi.physical_base_name) {
          Some(em) => {
            table_name = em.table_name
            col_mapping_opt = em.column_by_property.get(bf.property_name)
            where_params.push(@driver.SqlValue::Text(mi.discriminator_value))
            extra_where.push(
              d.quote_identifier(@storage.merged_type_column_name) + " = ?",
            )
          }
          None => return false
        }
      None =>
        match tm.get_entity(bf.record_name) {
          Some(em) => {
            table_name = em.table_name
            col_mapping_opt = em.column_by_property.get(bf.property_name)
          }
          None => return false
        }
    }
  }

  let col = match col_mapping_opt {
    Some(c) => c
    None => return false
  }
  match col.logical_kind {
    @storage.ColumnLogicalKind::Custom(_) => return false
    _ => ()
  }
  let encoded_val = match encode_param_for_column_opt(d, col, raw_val) {
    Some(v) => v
    None => return false
  }

  let params : Array[@driver.SqlValue] = []
  let set_expr = if encoded_val.is_null() {
    "NULL"
  } else {
    params.push(encoded_val)
    typed_placeholder_sql(d, params.length(), col.logical_kind)
  }
  let where_clauses : Array[String] = [
    d.quote_identifier(col.column_name) + " IS NULL",
  ]
  let mut wp_idx = 0
  for ew in extra_where {
    if ew.has_suffix(" = ?") && wp_idx < where_params.length() {
      let prefix = ew[:ew.length() - 4].to_owned()
      params.push(where_params[wp_idx])
      wp_idx = wp_idx + 1
      where_clauses.push(
        prefix +
        " = " +
        typed_comparison_placeholder_sql(
          d,
          params.length(),
          @storage.ColumnLogicalKind::Text,
        ),
      )
    } else {
      where_clauses.push(ew)
    }
  }
  let sql = "UPDATE " +
    d.quote_identifier(table_name) +
    " SET " +
    d.quote_identifier(col.column_name) +
    " = " +
    set_expr +
    " WHERE " +
    where_clauses.join(" AND ")
  let _ = tx.execute(sql, params) catch {
    err => raise MigrationError::Driver(err)
  }
  record_set_based_sql_backfill_opt(stats)
  true
}

///|
priv enum SetBackfillJoinPlan {
  EquiJoin(Array[(String, String)])
  JoinTable(table_name~ : String, host_fk_col~ : String, src_fk_col~ : String)
  Unbound
}

///|
fn same_physical_table_entity(
  tm : @storage.EntityToTableMap,
  a : String,
  b : String,
) -> Bool {
  tm.resolve_base_entity_name(a) == tm.resolve_base_entity_name(b)
}

///|
fn join_columns_compatible(
  hcol : @storage.ColumnMapping,
  scol : @storage.ColumnMapping,
) -> Bool {
  match (hcol.logical_kind, scol.logical_kind) {
    (@storage.ColumnLogicalKind::Custom(_), _)
    | (_, @storage.ColumnLogicalKind::Custom(_)) => false
    (
      @storage.ColumnLogicalKind::Decimal(scale=hs, ..),
      @storage.ColumnLogicalKind::Decimal(scale=ss, ..),
    ) => hs == ss
    (a, b) => a == b
  }
}

///|
fn resolve_equi_join_columns(
  host_spec : SetBackfillTableSpec,
  src_spec : SetBackfillTableSpec,
  pairs : Array[(String, String)],
) -> Array[(String, String)]? {
  if pairs.length() == 0 {
    return None
  }
  let col_pairs : Array[(String, String)] = []
  for pair in pairs {
    let (hprop, sprop) = pair
    let hcol = match host_spec.col_by_prop.get(hprop) {
      Some(c) => c
      None => return None
    }
    let scol = match src_spec.col_by_prop.get(sprop) {
      Some(c) => c
      None => return None
    }
    if !join_columns_compatible(hcol, scol) {
      return None
    }
    let cp = (hcol.column_name, scol.column_name)
    if !col_pairs.contains(cp) {
      col_pairs.push(cp)
    }
  }
  Some(col_pairs)
}

///|
fn resolve_relation_path_join_plan(
  tm : @storage.EntityToTableMap,
  host_record : String,
  host_spec : SetBackfillTableSpec,
  src_spec : SetBackfillTableSpec,
  relation_name : String,
  direction : @core.JoinDirection,
) -> SetBackfillJoinPlan? {
  // Filtered or merged relation views fall back to handle.compute_full.
  if tm.get_view(relation_name) is Some(_) {
    return None
  }
  let rm = match tm.get_relation(relation_name) {
    Some(r) => r
    None => return None
  }
  match rm.layout {
    @storage.RelationLayout::InlineForeignKey(
      host_entity=fk_owner,
      fk_property~,
      ..
    ) => {
      // InlineFK relations have no separate join table; fall back if source is the relation itself.
      if src_spec.base_name == rm.relation_name {
        return None
      }
      let expected_other = match direction {
        @core.JoinDirection::FromSource => rm.target_entity
        @core.JoinDirection::FromTarget => rm.source_entity
      }
      if !same_physical_table_entity(tm, src_spec.base_name, expected_other) {
        return None
      }
      let host_owns_fk = match rm.cardinality {
        @core.Cardinality::OneToOne | @core.Cardinality::ManyToOne =>
          direction == @core.JoinDirection::FromSource &&
          same_physical_table_entity(tm, fk_owner, host_record)
        @core.Cardinality::OneToMany =>
          direction == @core.JoinDirection::FromTarget &&
          same_physical_table_entity(tm, fk_owner, host_record)
        @core.Cardinality::ManyToMany => false
      }
      let pairs = if host_owns_fk {
        [(fk_property, "id")]
      } else {
        if !same_physical_table_entity(tm, fk_owner, src_spec.base_name) {
          return None
        }
        [("id", fk_property)]
      }
      match resolve_equi_join_columns(host_spec, src_spec, pairs) {
        Some(cp) => Some(SetBackfillJoinPlan::EquiJoin(cp))
        None => None
      }
    }
    @storage.RelationLayout::JoinTable(
      table_name~,
      source_column~,
      target_column~,
    ) => {
      if rm.is_symmetric &&
        same_physical_table_entity(tm, rm.source_entity, rm.target_entity) {
        return None
      }
      if rm.has_discriminator {
        return None
      }
      match direction {
        @core.JoinDirection::FromSource =>
          if src_spec.base_name == rm.relation_name {
            Some(SetBackfillJoinPlan::EquiJoin([("id", source_column)]))
          } else if same_physical_table_entity(
              tm,
              src_spec.base_name,
              rm.target_entity,
            ) {
            Some(
              SetBackfillJoinPlan::JoinTable(
                table_name~,
                host_fk_col=source_column,
                src_fk_col=target_column,
              ),
            )
          } else {
            None
          }
        @core.JoinDirection::FromTarget =>
          if src_spec.base_name == rm.relation_name {
            Some(SetBackfillJoinPlan::EquiJoin([("id", target_column)]))
          } else if same_physical_table_entity(
              tm,
              src_spec.base_name,
              rm.source_entity,
            ) {
            Some(
              SetBackfillJoinPlan::JoinTable(
                table_name~,
                host_fk_col=target_column,
                src_fk_col=source_column,
              ),
            )
          } else {
            None
          }
      }
    }
  }
}

///|
fn resolve_agg_join_plan(
  tm : @storage.EntityToTableMap,
  host_record : String,
  host_spec : SetBackfillTableSpec,
  src_spec : SetBackfillTableSpec,
  property_name : String?,
  join_key : @core.JoinKeySpec?,
) -> SetBackfillJoinPlan? {
  match join_key {
    Some(@core.JoinKeySpec::KeyEquiJoin(pairs~)) => {
      let raw_pairs : Array[(String, String)] = []
      for p in pairs {
        raw_pairs.push((p.host_property, p.source_property))
      }
      match resolve_equi_join_columns(host_spec, src_spec, raw_pairs) {
        Some(cp) => Some(SetBackfillJoinPlan::EquiJoin(cp))
        None => None
      }
    }
    Some(@core.JoinKeySpec::RelationPath(relation_name~, direction~)) =>
      resolve_relation_path_join_plan(
        tm, host_record, host_spec, src_spec, relation_name, direction,
      )
    None =>
      match property_name {
        Some(rel_prop) =>
          match tm.get_relation_endpoint(host_record, rel_prop) {
            Some(ep) => {
              let dir = match ep.direction {
                @storage.RelationDirection::SourceToTarget =>
                  @core.JoinDirection::FromSource
                @storage.RelationDirection::TargetToSource =>
                  @core.JoinDirection::FromTarget
              }
              resolve_relation_path_join_plan(
                tm,
                host_record,
                host_spec,
                src_spec,
                ep.relation_name,
                dir,
              )
            }
            None => None
          }
        None => Some(SetBackfillJoinPlan::Unbound)
      }
  }
}

///|
fn build_from_and_join_where_sql(
  dialect : @driver.Dialect,
  src_spec : SetBackfillTableSpec,
  join_plan : SetBackfillJoinPlan,
  params : Array[@driver.SqlValue],
) -> (String, Array[String])? {
  let from_sql = match join_plan {
    SetBackfillJoinPlan::JoinTable(table_name=jt, src_fk_col~, ..) =>
      "FROM " +
      dialect.quote_identifier(src_spec.table_name) +
      " AS s INNER JOIN " +
      dialect.quote_identifier(jt) +
      " AS jt ON jt." +
      dialect.quote_identifier(src_fk_col) +
      " = s." +
      dialect.quote_identifier("id")
    SetBackfillJoinPlan::EquiJoin(_) | SetBackfillJoinPlan::Unbound =>
      "FROM " + dialect.quote_identifier(src_spec.table_name) + " AS s"
  }
  let where_parts : Array[String] = []
  match join_plan {
    SetBackfillJoinPlan::EquiJoin(pairs) =>
      for pair in pairs {
        where_parts.push(
          "s." +
          dialect.quote_identifier(pair.1) +
          " = h." +
          dialect.quote_identifier(pair.0),
        )
      }
    SetBackfillJoinPlan::JoinTable(host_fk_col~, ..) =>
      where_parts.push(
        "jt." +
        dialect.quote_identifier(host_fk_col) +
        " = h." +
        dialect.quote_identifier("id"),
      )
    SetBackfillJoinPlan::Unbound => ()
  }
  match src_spec.extra_match {
    Some(em) =>
      match
        compile_local_match_exp_sql(
          dialect,
          src_spec.col_by_prop,
          "s",
          em,
          params,
        ) {
        Some(s) => if s != "1 = 1" { where_parts.push(s) }
        None => return None
      }
    None => ()
  }
  Some((from_sql, where_parts))
}

///|
/// Compiles a source column expression converted to the host column's logical kind.
/// Returns `(sql_expr, sqlite_scale_factor)` where `sqlite_scale_factor > 1` indicates
/// an integer scale multiplication on SQLite requiring overflow verification.
fn compile_projected_value_expr(
  dialect : @driver.Dialect,
  src_col : @storage.ColumnMapping,
  host_col : @storage.ColumnMapping,
) -> (String, Int64)? {
  let sref = "s." + dialect.quote_identifier(src_col.column_name)
  match (src_col.logical_kind, host_col.logical_kind) {
    (@storage.ColumnLogicalKind::Custom(_), _)
    | (_, @storage.ColumnLogicalKind::Custom(_)) => None
    (
      @storage.ColumnLogicalKind::Decimal(precision=sp, scale=ss),
      @storage.ColumnLogicalKind::Decimal(precision=hp, scale=hs),
    ) => {
      if ss > hs || hp - hs < sp - ss {
        return None
      }
      match dialect {
        @driver.Dialect::Postgres =>
          Some(
            (
              "CAST(" +
              sref +
              " AS NUMERIC(" +
              hp.to_string() +
              ", " +
              hs.to_string() +
              "))",
              1L,
            ),
          )
        @driver.Dialect::Sqlite => {
          if hp > 18 {
            return None
          }
          let ds = hs - ss
          if ds == 0 {
            Some((sref, 1L))
          } else {
            let factor = migration_pow10_i64(ds)
            Some(("(" + sref + " * " + factor.to_string() + ")", factor))
          }
        }
      }
    }
    (
      @storage.ColumnLogicalKind::Int,
      @storage.ColumnLogicalKind::Decimal(precision=hp, scale=hs),
    ) =>
      match dialect {
        @driver.Dialect::Postgres =>
          Some(
            (
              "CAST(" +
              sref +
              " AS NUMERIC(" +
              hp.to_string() +
              ", " +
              hs.to_string() +
              "))",
              1L,
            ),
          )
        @driver.Dialect::Sqlite => {
          if hp > 18 {
            return None
          }
          if hs == 0 {
            Some((sref, 1L))
          } else {
            let factor = migration_pow10_i64(hs)
            Some(("(" + sref + " * " + factor.to_string() + ")", factor))
          }
        }
      }
    (@storage.ColumnLogicalKind::Int, @storage.ColumnLogicalKind::Float) =>
      match dialect {
        @driver.Dialect::Postgres =>
          Some(("CAST(" + sref + " AS DOUBLE PRECISION)", 1L))
        @driver.Dialect::Sqlite => Some(("CAST(" + sref + " AS REAL)", 1L))
      }
    (a, b) if a == b => Some((sref, 1L))
    _ => None
  }
}

///|
fn sql_value_to_int64_opt(val : @driver.SqlValue) -> Int64? {
  match val {
    @driver.SqlValue::Int(i) => Some(i)
    @driver.SqlValue::Float(f) => {
      let i = f.to_int64()
      if i.to_double() == f {
        Some(i)
      } else {
        None
      }
    }
    @driver.SqlValue::Text(s) => {
      let t = s.trim().to_owned()
      if t.length() == 0 {
        return None
      }
      let chars = t.to_array()
      let mut idx = 0
      let mut neg = false
      if chars[0] == '-' {
        neg = true
        idx = 1
      } else if chars[0] == '+' {
        idx = 1
      }
      if idx >= chars.length() {
        return None
      }
      let mut acc = 0L
      for i = idx; i < chars.length(); i = i + 1 {
        let ch = chars[i]
        if ch < '0' || ch > '9' {
          return None
        }
        acc = acc * 10L - (ch.to_int() - '0'.to_int()).to_int64()
      }
      if neg {
        Some(acc)
      } else {
        Some(-acc)
      }
    }
    _ => None
  }
}

///|
/// O(1)-memory SQLite overflow precheck ensuring `val * factor` never silently overflows
/// signed 64-bit integer into IEEE-754 REAL on SQLite.
async fn sqlite_col_scale_fits_int64_in_tx(
  tx : &@driver.TransactionConn,
  table_name : String,
  col_name : String,
  factor : Int64,
  precision_opt~ : Int32? = None,
) -> Bool raise MigrationError {
  if tx.dialect() != @driver.Dialect::Sqlite {
    return true
  }
  let mut max_abs = if factor > 1L {
    set_backfill_max_i64 / factor
  } else {
    set_backfill_max_i64
  }
  match precision_opt {
    Some(p) if p >= 1 && p <= 18 => {
      let p_bound = (migration_pow10_i64(p) - 1L) /
        (if factor > 0L { factor } else { 1L })
      if p_bound < max_abs {
        max_abs = p_bound
      }
    }
    _ => ()
  }
  let d = tx.dialect()
  let qtbl = d.quote_identifier(table_name)
  let qcol = d.quote_identifier(col_name)
  let sql = "SELECT COUNT(*) AS cnt FROM " +
    qtbl +
    " WHERE " +
    qcol +
    " IS NOT NULL AND (" +
    qcol +
    " > " +
    d.placeholder(1) +
    " OR " +
    qcol +
    " < " +
    d.placeholder(2) +
    ")"
  let rows = tx.query(sql, [
    @driver.SqlValue::Int(max_abs),
    @driver.SqlValue::Int(-max_abs),
  ]) catch {
    err => raise MigrationError::Driver(err)
  }
  if rows.length() == 0 {
    return true
  }
  match rows[0].get("cnt").bind(sql_value_to_int64_opt) {
    Some(0L) => true
    _ => false
  }
}

///|
/// Builds the exact decimal literal `"1" + "0"*scale` for PostgreSQL exact `NUMERIC`
/// scale-up prior to `DIV(...)`, avoiding PG's heuristic `rscale` rounding.
fn pg_pow10_up_literal(scale : Int32) -> String {
  let buf = StringBuilder()
  buf.write_char('1')
  for _i = 0; _i < scale; _i = _i + 1 {
    buf.write_char('0')
  }
  buf.to_string()
}

///|
/// Builds the exact decimal literal `"0." + "0"*(scale-1) + "1"` for PostgreSQL exact
/// `NUMERIC` scale-down after `DIV(...)` (exact multiplication with zero rounding).
fn pg_pow10_down_literal(scale : Int32) -> String {
  if scale <= 0 {
    return "1"
  }
  let buf = StringBuilder()
  buf.write_string("0.")
  for _i = 1; _i < scale; _i = _i + 1 {
    buf.write_char('0')
  }
  buf.write_char('1')
  buf.to_string()
}

///|
/// Queries `COUNT(*)` on an optional join table so SQLite `SUM` / `WeightedSummation` /
/// `Average` overflow bounds safely account for JoinTable fanout or duplicate edges.
async fn sqlite_join_table_row_count_in_tx(
  tx : &@driver.TransactionConn,
  join_table_opt : String?,
) -> Int64 raise MigrationError {
  match join_table_opt {
    None => 0L
    Some(jt_tbl) => {
      let d = tx.dialect()
      let rows = tx.query(
        "SELECT COUNT(*) AS cnt FROM " + d.quote_identifier(jt_tbl),
        [],
      ) catch {
        err => raise MigrationError::Driver(err)
      }
      if rows.length() == 0 {
        0L
      } else {
        rows[0].get("cnt").bind(sql_value_to_int64_opt).unwrap_or(0L)
      }
    }
  }
}

///|
/// O(1)-memory SQLite overflow precheck ensuring `SUM(col) * factor` cannot overflow
/// signed 64-bit integer (or Decimal precision `hp`).
async fn sqlite_sum_fits_int64_in_tx(
  tx : &@driver.TransactionConn,
  table_name : String,
  col_name : String,
  factor : Int64,
  precision_opt~ : Int32? = None,
  join_table_opt~ : String? = None,
) -> Bool raise MigrationError {
  if tx.dialect() != @driver.Dialect::Sqlite {
    return true
  }
  let d = tx.dialect()
  let qtbl = d.quote_identifier(table_name)
  let qcol = d.quote_identifier(col_name)
  // Avoid ABS(Int64::min) overflow by checking MAX(col) and MIN(col) directly.
  let sql = "SELECT COUNT(" +
    qcol +
    ") AS cnt, COALESCE(MAX(" +
    qcol +
    "), 0) AS mx, COALESCE(MIN(" +
    qcol +
    "), 0) AS mn FROM " +
    qtbl
  let rows = tx.query(sql, []) catch {
    err => raise MigrationError::Driver(err)
  }
  if rows.length() == 0 {
    return true
  }
  let src_cnt = rows[0].get("cnt").bind(sql_value_to_int64_opt).unwrap_or(0L)
  if src_cnt <= 0L {
    return true
  }
  let jt_cnt = sqlite_join_table_row_count_in_tx(tx, join_table_opt)
  let cnt = if jt_cnt > src_cnt { jt_cnt } else { src_cnt }
  let mx = rows[0].get("mx").bind(sql_value_to_int64_opt).unwrap_or(0L)
  let mn = rows[0].get("mn").bind(sql_value_to_int64_opt).unwrap_or(0L)
  let min_i64 = -set_backfill_max_i64 - 1L
  if mn == min_i64 {
    return false
  }
  let abs_mx = if mx < 0L { -mx } else { mx }
  let abs_mn = if mn < 0L { -mn } else { mn }
  let max_val = if abs_mx >= abs_mn { abs_mx } else { abs_mn }
  if max_val == 0L {
    return true
  }
  let mut limit = set_backfill_max_i64
  match precision_opt {
    Some(p) if p >= 1 && p <= 18 => {
      let p_bound = migration_pow10_i64(p) - 1L
      if p_bound < limit {
        limit = p_bound
      }
    }
    _ => ()
  }
  let safe_factor = if factor > 0L { factor } else { 1L }
  let per_row_limit = limit / safe_factor / cnt
  max_val <= per_row_limit
}

///|
/// O(1)-memory SQLite overflow precheck ensuring `SUM(w * v) * factor` cannot overflow
/// signed 64-bit integer (or Decimal precision `hp`).
async fn sqlite_weighted_sum_fits_int64_in_tx(
  tx : &@driver.TransactionConn,
  table_name : String,
  w_col : String,
  v_col : String,
  factor : Int64,
  precision_opt~ : Int32? = None,
  join_table_opt~ : String? = None,
) -> Bool raise MigrationError {
  if tx.dialect() != @driver.Dialect::Sqlite {
    return true
  }
  let d = tx.dialect()
  let qtbl = d.quote_identifier(table_name)
  let qw = d.quote_identifier(w_col)
  let qv = d.quote_identifier(v_col)
  let sql = "SELECT COUNT(*) AS cnt, COALESCE(MAX(" +
    qw +
    "), 0) AS wmx, COALESCE(MIN(" +
    qw +
    "), 0) AS wmn, COALESCE(MAX(" +
    qv +
    "), 0) AS vmx, COALESCE(MIN(" +
    qv +
    "), 0) AS vmn FROM " +
    qtbl +
    " WHERE " +
    qw +
    " IS NOT NULL AND " +
    qv +
    " IS NOT NULL"
  let rows = tx.query(sql, []) catch {
    err => raise MigrationError::Driver(err)
  }
  if rows.length() == 0 {
    return true
  }
  let src_cnt = rows[0].get("cnt").bind(sql_value_to_int64_opt).unwrap_or(0L)
  if src_cnt <= 0L {
    return true
  }
  let jt_cnt = sqlite_join_table_row_count_in_tx(tx, join_table_opt)
  let cnt = if jt_cnt > src_cnt { jt_cnt } else { src_cnt }
  let min_i64 = -set_backfill_max_i64 - 1L
  let wmx = rows[0].get("wmx").bind(sql_value_to_int64_opt).unwrap_or(0L)
  let wmn = rows[0].get("wmn").bind(sql_value_to_int64_opt).unwrap_or(0L)
  let vmx = rows[0].get("vmx").bind(sql_value_to_int64_opt).unwrap_or(0L)
  let vmn = rows[0].get("vmn").bind(sql_value_to_int64_opt).unwrap_or(0L)
  if wmn == min_i64 || vmn == min_i64 {
    return false
  }
  let max_w = {
    let a = if wmx < 0L { -wmx } else { wmx }
    let b = if wmn < 0L { -wmn } else { wmn }
    if a >= b {
      a
    } else {
      b
    }
  }
  let max_v = {
    let a = if vmx < 0L { -vmx } else { vmx }
    let b = if vmn < 0L { -vmn } else { vmn }
    if a >= b {
      a
    } else {
      b
    }
  }
  if max_w == 0L || max_v == 0L {
    return true
  }
  let mut limit = set_backfill_max_i64
  match precision_opt {
    Some(p) if p >= 1 && p <= 18 => {
      let p_bound = migration_pow10_i64(p) - 1L
      if p_bound < limit {
        limit = p_bound
      }
    }
    _ => ()
  }
  let safe_factor = if factor > 0L { factor } else { 1L }
  let per_row_prod_limit = limit / safe_factor / cnt
  max_w <= per_row_prod_limit / max_v
}

///|
fn collect_match_exp_columns(
  exp : @storage.MatchExp,
  out : Array[String],
) -> Unit {
  match exp {
    @storage.MatchExp::All => ()
    @storage.MatchExp::Eq(f, _)
    | @storage.MatchExp::Ne(f, _)
    | @storage.MatchExp::Gt(f, _)
    | @storage.MatchExp::Gte(f, _)
    | @storage.MatchExp::Lt(f, _)
    | @storage.MatchExp::Lte(f, _)
    | @storage.MatchExp::IsNull(f)
    | @storage.MatchExp::IsNotNull(f)
    | @storage.MatchExp::In(f, _)
    | @storage.MatchExp::NotIn(f, _)
    | @storage.MatchExp::Like(f, _)
    | @storage.MatchExp::NotLike(f, _)
    | @storage.MatchExp::Contains(f, _)
    | @storage.MatchExp::StartsWith(f, _)
    | @storage.MatchExp::EndsWith(f, _)
    | @storage.MatchExp::Between(f, _, _) => if !out.contains(f) { out.push(f) }
    @storage.MatchExp::FieldRef(l, _, r) => {
      if !out.contains(l) {
        out.push(l)
      }
      if !out.contains(r) {
        out.push(r)
      }
    }
    @storage.MatchExp::And(l, r) | @storage.MatchExp::Or(l, r) => {
      collect_match_exp_columns(l, out)
      collect_match_exp_columns(r, out)
    }
    @storage.MatchExp::Not(inner) => collect_match_exp_columns(inner, out)
    _ => ()
  }
}

///|
fn self_table_write_conflicts_with_reads(
  host_table : String,
  src_table : String,
  written_cols : Array[String],
  read_cols : Array[String],
) -> Bool {
  if host_table != src_table {
    return false
  }
  for wc in written_cols {
    if read_cols.contains(wc) {
      return true
    }
  }
  false
}

///|
/// Set-based parameterized SQL backfill for `LookupSpec` (both single `Property` and
/// multi-column `Properties` targets).
async fn try_recompute_lookup_set_sql_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  owner : @runtime.ComputationOwner,
  host_record : String,
  spec : @core.LookupSpec,
  binding_join_key : @core.JoinKeySpec?,
  stats : ExecutionStatsTracker?,
) -> Bool raise MigrationError {
  if spec.projections.length() == 0 {
    return false
  }
  let tm = controller
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
  let d = tx.dialect()
  let host_spec = match resolve_set_backfill_table_spec(tm, host_record) {
    Some(s) => s
    None => return false
  }
  let src_spec = match resolve_set_backfill_table_spec(tm, spec.target_entity) {
    Some(s) => s
    None => return false
  }

  // Resolve join plan matching LookupHandle::from_table_map (`src/computations/lookup.mbt:283-369`).
  let effective_jk = match spec.join_key {
    Some(jk) => Some(jk)
    None => binding_join_key
  }
  let base_pair = (spec.pointer_property, spec.target_key)
  let join_plan : SetBackfillJoinPlan = match effective_jk {
    None =>
      match resolve_equi_join_columns(host_spec, src_spec, [base_pair]) {
        Some(cp) => SetBackfillJoinPlan::EquiJoin(cp)
        None => return false
      }
    Some(@core.JoinKeySpec::KeyEquiJoin(pairs~)) => {
      let combined : Array[(String, String)] = [base_pair]
      for p in pairs {
        combined.push((p.host_property, p.source_property))
      }
      match resolve_equi_join_columns(host_spec, src_spec, combined) {
        Some(cp) => SetBackfillJoinPlan::EquiJoin(cp)
        None => return false
      }
    }
    Some(@core.JoinKeySpec::RelationPath(relation_name~, direction~)) =>
      match
        resolve_relation_path_join_plan(
          tm, host_record, host_spec, src_spec, relation_name, direction,
        ) {
        Some(jp) => jp
        None => return false
      }
  }

  // Upstream `LookupHandle::evaluate_host_lookup` picks min `other_id` from the JoinTable
  // BEFORE checking `target_entity`'s filter/discriminator (`extra_match`). Explicitly fall
  // back to `handle.compute_full` when targeting a filtered/merged view over JoinTable.
  match (join_plan, src_spec.extra_match) {
    (SetBackfillJoinPlan::JoinTable(..), Some(_)) => return false
    _ => ()
  }

  let written_cols : Array[String] = []
  let read_cols : Array[String] = ["id"]
  match join_plan {
    SetBackfillJoinPlan::EquiJoin(pairs) =>
      for p in pairs {
        read_cols.push(p.0)
        read_cols.push(p.1)
      }
    _ => ()
  }
  match src_spec.extra_match {
    Some(em) => collect_match_exp_columns(em, read_cols)
    None => ()
  }

  let params : Array[@driver.SqlValue] = []
  let set_assignments : Array[String] = []

  for proj in spec.projections {
    if proj.host_property == @core.hard_deletion_property_name {
      return false
    }
    let hcol = match host_spec.col_by_prop.get(proj.host_property) {
      Some(c) => c
      None => return false
    }
    let tcol = match src_spec.col_by_prop.get(proj.target_property) {
      Some(c) => c
      None => return false
    }
    if !is_inline_builtin_property(
        controller.schema,
        host_record,
        proj.host_property,
        hcol,
      ) ||
      !is_inline_builtin_property(
        controller.schema,
        spec.target_entity,
        proj.target_property,
        tcol,
      ) {
      return false
    }
    written_cols.push(hcol.column_name)
    read_cols.push(tcol.column_name)

    let (val_expr, scale_factor) = match
      compile_projected_value_expr(d, tcol, hcol) {
      Some(pair) => pair
      None => return false
    }
    // On SQLite, ALWAYS check Decimal(hp, hs) target precision bounds (including `scale_factor == 1L`
    // such as `Int -> Decimal(hp, 0)`) so overflowing rows fall back to `encode_decimal_output`.
    let hp_opt : Int32? = match hcol.logical_kind {
      @storage.ColumnLogicalKind::Decimal(precision~, ..) => Some(precision)
      _ => None
    }
    if scale_factor > 1L || hp_opt is Some(_) {
      if !sqlite_col_scale_fits_int64_in_tx(
          tx,
          src_spec.table_name,
          tcol.column_name,
          scale_factor,
          precision_opt=hp_opt,
        ) {
        return false
      }
    }

    let def_val : @driver.SqlValue = match proj.default_value {
      None => @driver.SqlValue::Null
      Some(j) =>
        match
          lookup_default_json_to_sql_value_opt(j.to_json(), hcol.logical_kind) {
          Some(v) => v
          None => return false
        }
    }
    let enc_def = match encode_param_for_column_opt(d, hcol, def_val) {
      Some(v) => v
      None => return false
    }

    let (from_sql, where_parts) = match
      build_from_and_join_where_sql(d, src_spec, join_plan, params) {
      Some(pair) => pair
      None => return false
    }
    let where_sql = if where_parts.length() > 0 {
      " WHERE " + where_parts.join(" AND ")
    } else {
      ""
    }
    let subq = "(SELECT " +
      val_expr +
      " " +
      from_sql +
      where_sql +
      " ORDER BY " +
      collated_id_expr(d, "s") +
      " ASC LIMIT 1)"
    let rhs = if enc_def.is_null() {
      subq
    } else {
      params.push(enc_def)
      "COALESCE(" +
      subq +
      ", " +
      typed_placeholder_sql(d, params.length(), hcol.logical_kind) +
      ")"
    }
    set_assignments.push(d.quote_identifier(hcol.column_name) + " = " + rhs)
  }

  if self_table_write_conflicts_with_reads(
      host_spec.table_name,
      src_spec.table_name,
      written_cols,
      read_cols,
    ) {
    return false
  }

  let host_where_sql = match host_spec.extra_match {
    Some(em) =>
      match
        compile_local_match_exp_sql(d, host_spec.col_by_prop, "h", em, params) {
        Some(s) => if s != "1 = 1" { " WHERE " + s } else { "" }
        None => return false
      }
    None => ""
  }

  let sql = "UPDATE " +
    d.quote_identifier(host_spec.table_name) +
    " AS h SET " +
    set_assignments.join(", ") +
    host_where_sql
  authorize_rebuild_write(
    controller.storage(@kernel.Cap::mint()),
    owner,
    RecordColumns(
      record=host_record,
      columns=[..spec.projections.map(fn(proj) { proj.host_property })],
    ),
  )
  let _ = tx.execute(sql, params) catch {
    err => raise MigrationError::Driver(err)
  }
  record_set_based_sql_backfill_opt(stats)
  true
}

///|
priv enum SetAggOpKind {
  Count
  Summation(value_field~ : String)
  WeightedSummation(weight_field~ : String, value_field~ : String)
  Average(value_field~ : String)
  Every(not_empty~ : Bool)
  Any
}

///|
fn extract_direct_source_col(
  src_spec : SetBackfillTableSpec,
  field : String,
) -> @storage.ColumnMapping? {
  let clean = if field.has_prefix("record.") {
    field[7:].to_owned()
  } else {
    field
  }
  if clean.contains(".") {
    return None
  }
  match src_spec.col_by_prop.get(clean) {
    Some(cm) =>
      match cm.logical_kind {
        @storage.ColumnLogicalKind::Custom(_) => None
        _ => Some(cm)
      }
    None => None
  }
}

///|
/// Set-based parameterized SQL backfill for white-box `Keyed GroupBy` & relation-path
/// Abelian aggregations (`Count`, `Summation`, `WeightedSummation`, `Average`, `Every`, `Any`)
/// with explicit fallback safety.
async fn try_recompute_abelian_agg_set_sql_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  owner : @runtime.ComputationOwner,
  host_record : String,
  host_property : String,
  source_record : String,
  property_name : String?,
  join_key : @core.JoinKeySpec?,
  match_exp : @core.BoolExp?,
  callback_name : String?,
  op_kind : SetAggOpKind,
  stats : ExecutionStatsTracker?,
) -> Bool raise MigrationError {
  if callback_name is Some(_) ||
    host_property == @core.hard_deletion_property_name {
    return false
  }
  let tm = controller
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
  let d = tx.dialect()
  let host_spec = match resolve_set_backfill_table_spec(tm, host_record) {
    Some(s) => s
    None => return false
  }
  let src_spec = match resolve_set_backfill_table_spec(tm, source_record) {
    Some(s) => s
    None => return false
  }
  let hcol = match host_spec.col_by_prop.get(host_property) {
    Some(c) => c
    None => return false
  }
  if !is_inline_builtin_property(
      controller.schema,
      host_record,
      host_property,
      hcol,
    ) {
    return false
  }
  let join_plan = match
    resolve_agg_join_plan(
      tm, host_record, host_spec, src_spec, property_name, join_key,
    ) {
    Some(jp) => jp
    None => return false
  }

  // Validate match_exp is local-only on source entity/view
  let match_exp_storage_opt : @storage.MatchExp? = match match_exp {
    None => None
    Some(be) => {
      let me = @storage.bool_exp_to_match_exp(be)
      match src_spec.entity_mapping {
        Some(em) =>
          if !@storage.is_local_only_match_exp(em, me) {
            return false
          }
        None => ()
      }
      Some(me)
    }
  }

  let read_cols : Array[String] = []
  match join_plan {
    SetBackfillJoinPlan::EquiJoin(pairs) =>
      for p in pairs {
        read_cols.push(p.0)
        read_cols.push(p.1)
      }
    _ => ()
  }
  match src_spec.extra_match {
    Some(em) => collect_match_exp_columns(em, read_cols)
    None => ()
  }
  match match_exp_storage_opt {
    Some(me) => collect_match_exp_columns(me, read_cols)
    None => ()
  }

  let jt_table_opt : String? = match join_plan {
    SetBackfillJoinPlan::JoinTable(table_name~, ..) => Some(table_name)
    _ => None
  }

  // Build SQL clauses in strict left-to-right parameter order (`SELECT` -> `WHERE` -> outer `WHERE`)
  // so positional `?` placeholders on SQLite and `$N` placeholders on PostgreSQL always align.
  let params : Array[@driver.SqlValue] = []
  let mut where_match_exp_opt : @storage.MatchExp? = None
  let agg_select_expr : String = match op_kind {
    SetAggOpKind::Count => {
      if hcol.logical_kind != @storage.ColumnLogicalKind::Int {
        return false
      }
      where_match_exp_opt = match_exp_storage_opt
      "COUNT(*)"
    }
    SetAggOpKind::Summation(value_field~) => {
      let vcol = match extract_direct_source_col(src_spec, value_field) {
        Some(c) => c
        None => return false
      }
      read_cols.push(vcol.column_name)
      where_match_exp_opt = match_exp_storage_opt
      let sref = "s." + d.quote_identifier(vcol.column_name)
      match (vcol.logical_kind, hcol.logical_kind) {
        (@storage.ColumnLogicalKind::Int, @storage.ColumnLogicalKind::Int) => {
          if !sqlite_sum_fits_int64_in_tx(
              tx,
              src_spec.table_name,
              vcol.column_name,
              1L,
              join_table_opt=jt_table_opt,
            ) {
            return false
          }
          "COALESCE(SUM(" + sref + "), 0)"
        }
        (
          @storage.ColumnLogicalKind::Int
          | @storage.ColumnLogicalKind::Float,
          @storage.ColumnLogicalKind::Float,
        ) =>
          match d {
            @driver.Dialect::Postgres =>
              "COALESCE(SUM(CAST(" + sref + " AS DOUBLE PRECISION)), 0.0)"
            @driver.Dialect::Sqlite =>
              "COALESCE(SUM(CAST(" + sref + " AS REAL)), 0.0)"
          }
        (
          @storage.ColumnLogicalKind::Decimal(scale=ss, ..),
          @storage.ColumnLogicalKind::Decimal(precision=hp, scale=hs),
        ) => {
          if ss > hs {
            return false
          }
          match d {
            @driver.Dialect::Postgres =>
              "CAST(COALESCE(SUM(" +
              sref +
              "), 0) AS NUMERIC(" +
              hp.to_string() +
              ", " +
              hs.to_string() +
              "))"
            @driver.Dialect::Sqlite => {
              if hp > 18 {
                return false
              }
              let ds = hs - ss
              let factor = if ds == 0 { 1L } else { migration_pow10_i64(ds) }
              if !sqlite_sum_fits_int64_in_tx(
                  tx,
                  src_spec.table_name,
                  vcol.column_name,
                  factor,
                  precision_opt=Some(hp),
                  join_table_opt=jt_table_opt,
                ) {
                return false
              }
              if factor == 1L {
                "COALESCE(SUM(" + sref + "), 0)"
              } else {
                "COALESCE(SUM(" + sref + ") * " + factor.to_string() + ", 0)"
              }
            }
          }
        }
        (
          @storage.ColumnLogicalKind::Int,
          @storage.ColumnLogicalKind::Decimal(precision=hp, scale=hs),
        ) =>
          match d {
            @driver.Dialect::Postgres =>
              "CAST(COALESCE(SUM(" +
              sref +
              "), 0) AS NUMERIC(" +
              hp.to_string() +
              ", " +
              hs.to_string() +
              "))"
            @driver.Dialect::Sqlite => {
              if hp > 18 {
                return false
              }
              let factor = if hs == 0 { 1L } else { migration_pow10_i64(hs) }
              if !sqlite_sum_fits_int64_in_tx(
                  tx,
                  src_spec.table_name,
                  vcol.column_name,
                  factor,
                  precision_opt=Some(hp),
                  join_table_opt=jt_table_opt,
                ) {
                return false
              }
              if factor == 1L {
                "COALESCE(SUM(" + sref + "), 0)"
              } else {
                "COALESCE(SUM(" + sref + ") * " + factor.to_string() + ", 0)"
              }
            }
          }
        _ => return false
      }
    }
    SetAggOpKind::WeightedSummation(weight_field~, value_field~) => {
      let wcol = match extract_direct_source_col(src_spec, weight_field) {
        Some(c) => c
        None => return false
      }
      let vcol = match extract_direct_source_col(src_spec, value_field) {
        Some(c) => c
        None => return false
      }
      read_cols.push(wcol.column_name)
      read_cols.push(vcol.column_name)
      where_match_exp_opt = match_exp_storage_opt
      let wref = "s." + d.quote_identifier(wcol.column_name)
      let vref = "s." + d.quote_identifier(vcol.column_name)
      match (wcol.logical_kind, vcol.logical_kind, hcol.logical_kind) {
        (
          @storage.ColumnLogicalKind::Int,
          @storage.ColumnLogicalKind::Int,
          @storage.ColumnLogicalKind::Int,
        ) => {
          if !sqlite_weighted_sum_fits_int64_in_tx(
              tx,
              src_spec.table_name,
              wcol.column_name,
              vcol.column_name,
              1L,
              join_table_opt=jt_table_opt,
            ) {
            return false
          }
          "COALESCE(SUM(" + wref + " * " + vref + "), 0)"
        }
        (
          @storage.ColumnLogicalKind::Int
          | @storage.ColumnLogicalKind::Float,
          @storage.ColumnLogicalKind::Int
          | @storage.ColumnLogicalKind::Float,
          @storage.ColumnLogicalKind::Float,
        ) =>
          match d {
            @driver.Dialect::Postgres =>
              "COALESCE(SUM(CAST(" +
              wref +
              " AS DOUBLE PRECISION) * CAST(" +
              vref +
              " AS DOUBLE PRECISION)), 0.0)"
            @driver.Dialect::Sqlite =>
              "COALESCE(SUM(CAST(" +
              wref +
              " AS REAL) * CAST(" +
              vref +
              " AS REAL)), 0.0)"
          }
        (wlk, vlk, @storage.ColumnLogicalKind::Decimal(precision=hp, scale=hs)) => {
          let ws_opt : Int32? = match wlk {
            @storage.ColumnLogicalKind::Int => Some(0)
            @storage.ColumnLogicalKind::Decimal(scale~, ..) => Some(scale)
            _ => None
          }
          let vs_opt : Int32? = match vlk {
            @storage.ColumnLogicalKind::Int => Some(0)
            @storage.ColumnLogicalKind::Decimal(scale~, ..) => Some(scale)
            _ => None
          }
          let (ws, vs) = match (ws_opt, vs_opt) {
            (Some(a), Some(b)) => (a, b)
            _ => return false
          }
          let prod_scale = ws + vs
          if prod_scale > hs {
            return false
          }
          match d {
            @driver.Dialect::Postgres =>
              "CAST(COALESCE(SUM(CAST(" +
              wref +
              " AS NUMERIC) * CAST(" +
              vref +
              " AS NUMERIC)), 0) AS NUMERIC(" +
              hp.to_string() +
              ", " +
              hs.to_string() +
              "))"
            @driver.Dialect::Sqlite => {
              if hp > 18 {
                return false
              }
              let ds = hs - prod_scale
              let factor = if ds == 0 { 1L } else { migration_pow10_i64(ds) }
              if !sqlite_weighted_sum_fits_int64_in_tx(
                  tx,
                  src_spec.table_name,
                  wcol.column_name,
                  vcol.column_name,
                  factor,
                  precision_opt=Some(hp),
                  join_table_opt=jt_table_opt,
                ) {
                return false
              }
              if factor == 1L {
                "COALESCE(SUM(" + wref + " * " + vref + "), 0)"
              } else {
                "COALESCE(SUM(" +
                wref +
                " * " +
                vref +
                ") * " +
                factor.to_string() +
                ", 0)"
              }
            }
          }
        }
        _ => return false
      }
    }
    SetAggOpKind::Average(value_field~) => {
      let vcol = match extract_direct_source_col(src_spec, value_field) {
        Some(c) => c
        None => return false
      }
      read_cols.push(vcol.column_name)
      where_match_exp_opt = match_exp_storage_opt
      let sref = "s." + d.quote_identifier(vcol.column_name)
      // AverageHandle counts NULL values as 0 in the numerator AND includes them in COUNT(*),
      // and uses exact truncation toward zero (`div_trunc`) for Decimal targets.
      match (vcol.logical_kind, hcol.logical_kind) {
        (
          @storage.ColumnLogicalKind::Int
          | @storage.ColumnLogicalKind::Float,
          @storage.ColumnLogicalKind::Float,
        ) =>
          match d {
            @driver.Dialect::Postgres =>
              "CASE WHEN COUNT(*) = 0 THEN 0.0 ELSE CAST(COALESCE(SUM(CAST(COALESCE(" +
              sref +
              ", 0) AS DOUBLE PRECISION)), 0.0) AS DOUBLE PRECISION) / CAST(COUNT(*) AS DOUBLE PRECISION) END"
            @driver.Dialect::Sqlite =>
              "CASE WHEN COUNT(*) = 0 THEN 0.0 ELSE CAST(COALESCE(SUM(CAST(COALESCE(" +
              sref +
              ", 0) AS REAL)), 0.0) AS REAL) / CAST(COUNT(*) AS REAL) END"
          }
        (vlk, @storage.ColumnLogicalKind::Decimal(precision=hp, scale=hs)) => {
          let ss = match vlk {
            @storage.ColumnLogicalKind::Int => 0
            @storage.ColumnLogicalKind::Decimal(scale~, ..) => scale
            _ => return false
          }
          if ss > hs {
            return false
          }
          match d {
            @driver.Dialect::Postgres => {
              // Use arbitrary-precision `DIV(sum * 10^hs, COUNT(*)) * 10^-hs` so PG NEVER
              // applies heuristic `rscale` rounding before truncation.
              let sum_num = "CAST(COALESCE(SUM(COALESCE(" +
                sref +
                ", 0)), 0) AS NUMERIC)"
              let trunc_expr = if hs == 0 {
                "DIV(" + sum_num + ", CAST(COUNT(*) AS NUMERIC))"
              } else {
                "DIV(" +
                sum_num +
                " * CAST(" +
                pg_pow10_up_literal(hs) +
                " AS NUMERIC), CAST(COUNT(*) AS NUMERIC)) * CAST(" +
                pg_pow10_down_literal(hs) +
                " AS NUMERIC)"
              }
              "CASE WHEN COUNT(*) = 0 THEN CAST(0 AS NUMERIC(" +
              hp.to_string() +
              ", " +
              hs.to_string() +
              ")) ELSE CAST(" +
              trunc_expr +
              " AS NUMERIC(" +
              hp.to_string() +
              ", " +
              hs.to_string() +
              ")) END"
            }
            @driver.Dialect::Sqlite => {
              if hp > 18 {
                return false
              }
              let ds = hs - ss
              let factor = if ds == 0 { 1L } else { migration_pow10_i64(ds) }
              // Verify BOTH numerator `SUM * factor` fits Int64 AND every scaled source row
              // fits target `Decimal(hp, hs)` (`|avg| <= max_i |val_i * factor| <= 10^hp - 1`).
              if !sqlite_sum_fits_int64_in_tx(
                  tx,
                  src_spec.table_name,
                  vcol.column_name,
                  factor,
                  join_table_opt=jt_table_opt,
                ) ||
                !sqlite_col_scale_fits_int64_in_tx(
                  tx,
                  src_spec.table_name,
                  vcol.column_name,
                  factor,
                  precision_opt=Some(hp),
                ) {
                return false
              }
              let num_expr = if factor == 1L {
                "COALESCE(SUM(COALESCE(" + sref + ", 0)), 0)"
              } else {
                "(COALESCE(SUM(COALESCE(" +
                sref +
                ", 0)), 0) * " +
                factor.to_string() +
                ")"
              }
              "CASE WHEN COUNT(*) = 0 THEN 0 ELSE (" +
              num_expr +
              " / COUNT(*)) END"
            }
          }
        }
        _ => return false
      }
    }
    SetAggOpKind::Every(not_empty~) => {
      if hcol.logical_kind != @storage.ColumnLogicalKind::Bool {
        return false
      }
      let matched_expr = match match_exp_storage_opt {
        None => "COUNT(*)"
        Some(me) =>
          match
            compile_local_match_exp_sql(
              d,
              src_spec.col_by_prop,
              "s",
              me,
              params,
            ) {
            Some(ms) =>
              if ms == "1 = 1" {
                "COUNT(*)"
              } else {
                "COALESCE(SUM(CASE WHEN (" + ms + ") THEN 1 ELSE 0 END), 0)"
              }
            None => return false
          }
      }
      match d {
        @driver.Dialect::Postgres => {
          let empty_lit = if not_empty { "FALSE" } else { "TRUE" }
          "CASE WHEN COUNT(*) = 0 THEN " +
          empty_lit +
          " ELSE (" +
          matched_expr +
          " = COUNT(*)) END"
        }
        @driver.Dialect::Sqlite => {
          let empty_lit = if not_empty { "0" } else { "1" }
          "CASE WHEN COUNT(*) = 0 THEN " +
          empty_lit +
          " ELSE (CASE WHEN " +
          matched_expr +
          " = COUNT(*) THEN 1 ELSE 0 END) END"
        }
      }
    }
    SetAggOpKind::Any => {
      if hcol.logical_kind != @storage.ColumnLogicalKind::Bool {
        return false
      }
      let matched_expr = match match_exp_storage_opt {
        None => "COUNT(*)"
        Some(me) =>
          match
            compile_local_match_exp_sql(
              d,
              src_spec.col_by_prop,
              "s",
              me,
              params,
            ) {
            Some(ms) =>
              if ms == "1 = 1" {
                "COUNT(*)"
              } else {
                "COALESCE(SUM(CASE WHEN (" + ms + ") THEN 1 ELSE 0 END), 0)"
              }
            None => return false
          }
      }
      match d {
        @driver.Dialect::Postgres => "(" + matched_expr + " > 0)"
        @driver.Dialect::Sqlite =>
          "CASE WHEN " + matched_expr + " > 0 THEN 1 ELSE 0 END"
      }
    }
  }

  let (from_sql, where_parts) = match
    build_from_and_join_where_sql(d, src_spec, join_plan, params) {
    Some(pair) => pair
    None => return false
  }
  match where_match_exp_opt {
    Some(me) =>
      match
        compile_local_match_exp_sql(d, src_spec.col_by_prop, "s", me, params) {
        Some(ms) => if ms != "1 = 1" { where_parts.push(ms) }
        None => return false
      }
    None => ()
  }

  if self_table_write_conflicts_with_reads(
      host_spec.table_name,
      src_spec.table_name,
      [hcol.column_name],
      read_cols,
    ) {
    return false
  }

  let where_sql = if where_parts.length() > 0 {
    " WHERE " + where_parts.join(" AND ")
  } else {
    ""
  }
  let host_where_sql = match host_spec.extra_match {
    Some(em) =>
      match
        compile_local_match_exp_sql(d, host_spec.col_by_prop, "h", em, params) {
        Some(s) => if s != "1 = 1" { " WHERE " + s } else { "" }
        None => return false
      }
    None => ""
  }

  // For boolean aggregations (`Every` / `Any`), prepare the set-based SQL statement
  // that follows the clearing of stale `BooleanCounters` entries and upserts exact
  // `(total_count, matched_count)` dual counters into `_RealDictionary_` in the same
  // transaction so post-migration O(1) incremental updates never drift.
  let bool_dict_sync : (String, Array[@driver.SqlValue])? = match op_kind {
    SetAggOpKind::Every(..) | SetAggOpKind::Any => {
      let qdict = d.quote_identifier(@storage.real_dictionary_table_name)
      let qkey = d.quote_identifier("key")
      let qvt = d.quote_identifier("value_type")
      let qvi = d.quote_identifier("value_int")
      let qvf = d.quote_identifier("value_float")
      let qvs = d.quote_identifier("value_text")
      let qvb = d.quote_identifier("value_bytes")
      // The key of a host is this text followed by the host id.
      let pfx = @storage.internal_state_key(
        owner.id,
        BooleanCounters(host_id=Some("")),
      )
      let dict_params : Array[@driver.SqlValue] = [@driver.SqlValue::Text(pfx)]
      let pfx_expr = match d {
        @driver.Dialect::Postgres => "CAST(" + d.placeholder(1) + " AS TEXT)"
        @driver.Dialect::Sqlite => d.placeholder(1)
      }
      let dict_matched_expr = match match_exp_storage_opt {
        None => "COUNT(*)"
        Some(me) =>
          match
            compile_local_match_exp_sql(
              d,
              src_spec.col_by_prop,
              "s",
              me,
              dict_params,
            ) {
            Some(ms) =>
              if ms == "1 = 1" {
                "COUNT(*)"
              } else {
                "COALESCE(SUM(CASE WHEN (" + ms + ") THEN 1 ELSE 0 END), 0)"
              }
            None => return false
          }
      }
      let (dict_from_sql, dict_where_parts) = match
        build_from_and_join_where_sql(d, src_spec, join_plan, dict_params) {
        Some(pair) => pair
        None => return false
      }
      let dict_where_sql = if dict_where_parts.length() > 0 {
        " WHERE " + dict_where_parts.join(" AND ")
      } else {
        ""
      }
      let dict_host_where_sql = match host_spec.extra_match {
        Some(em) =>
          match
            compile_local_match_exp_sql(
              d,
              host_spec.col_by_prop,
              "h",
              em,
              dict_params,
            ) {
            Some(s) => if s != "1 = 1" { " WHERE " + s } else { " WHERE 1 = 1" }
            None => return false
          }
        None => " WHERE 1 = 1"
      }
      let dict_sql = "INSERT INTO " +
        qdict +
        " (" +
        qkey +
        ", " +
        qvt +
        ", " +
        qvi +
        ", " +
        qvf +
        ", " +
        qvs +
        ", " +
        qvb +
        ") SELECT " +
        @storage.internal_state_key_sql(
          pfx_expr,
          "CAST(h." + d.quote_identifier("id") + " AS TEXT)",
        ) +
        ", 'text', NULL, NULL, (SELECT '{\"t\":' || CAST(COUNT(*) AS TEXT) || ',\"m\":' || CAST(" +
        dict_matched_expr +
        " AS TEXT) || '}' " +
        dict_from_sql +
        dict_where_sql +
        "), NULL FROM " +
        d.quote_identifier(host_spec.table_name) +
        " AS h" +
        dict_host_where_sql +
        " ON CONFLICT (" +
        qkey +
        ") DO UPDATE SET " +
        qvt +
        " = excluded." +
        qvt +
        ", " +
        qvi +
        " = excluded." +
        qvi +
        ", " +
        qvf +
        " = excluded." +
        qvf +
        ", " +
        qvs +
        " = excluded." +
        qvs +
        ", " +
        qvb +
        " = excluded." +
        qvb
      Some((dict_sql, dict_params))
    }
    _ => None
  }

  let storage = controller.storage(@kernel.Cap::mint())
  authorize_rebuild_write(
    storage,
    owner,
    RecordColumns(record=host_record, columns=[host_property]),
  )
  // The counters come first: `false` leaves the hosts as they were.
  match bool_dict_sync {
    Some((dict_sql, dict_params)) => {
      authorize_rebuild_write(
        storage,
        owner,
        InternalState(family=BooleanCounters),
      )
      let clear_counters = async fn() raise MigrationError {
        storage.clear_internal_state_in_tx(@kernel.Cap::mint(), tx, owner.id, [
          BooleanCounters,
        ]) catch {
          err => raise MigrationError::Storage(err)
        }
      }
      clear_counters()
      let _ = tx.execute(dict_sql, dict_params) catch {
        err => raise MigrationError::Driver(err)
      }
      // A NUL in the id of a host, which only SQLite stores, stays as it is in
      // the key the statement writes. No key contains one: rebuild by rows.
      if d is Sqlite {
        let qkey = d.quote_identifier("key")
        let not_keys = tx.query(
          "SELECT 1 FROM " +
          d.quote_identifier(@storage.real_dictionary_table_name) +
          " WHERE instr(" +
          qkey +
          ", " +
          d.placeholder(1) +
          ") = 1 AND instr(CAST(" +
          qkey +
          " AS BLOB), X'00') > 0 LIMIT 1",
          [
            @driver.SqlValue::Text(
              @storage.internal_state_namespace(BooleanCounters, owner.id),
            ),
          ],
        ) catch {
          err => raise MigrationError::Driver(err)
        }
        if not_keys.length() > 0 {
          clear_counters()
          return false
        }
      }
    }
    None => ()
  }
  let sql = "UPDATE " +
    d.quote_identifier(host_spec.table_name) +
    " AS h SET " +
    d.quote_identifier(hcol.column_name) +
    " = (SELECT " +
    agg_select_expr +
    " " +
    from_sql +
    where_sql +
    ")" +
    host_where_sql
  let _ = tx.execute(sql, params) catch {
    err => raise MigrationError::Driver(err)
  }
  record_set_based_sql_backfill_opt(stats)
  true
}

///|
priv enum SetExtremumKind {
  Min
  Max
  LatestBy(tie_breaker_field~ : String?)
}

///|
/// Set-based parameterized SQL backfill for semilattice extremum operators
/// (`Min`, `Max`, `LatestBy`), matching exact
/// tie-breaking `(order_field ASC/DESC, [tie_breaker DESC NULLS LAST], id ASC/DESC)`,
/// UTF-8 codepoint (`COLLATE "C"`) text ordering, and empty-group vs NULL-value distinction.
async fn try_recompute_extremum_set_sql_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  owner : @runtime.ComputationOwner,
  host_record : String,
  host_property : String,
  source_record : String,
  property_name : String?,
  join_key : @core.JoinKeySpec?,
  order_field : String,
  value_field : String,
  match_exp : @core.BoolExp?,
  kind : SetExtremumKind,
  stats : ExecutionStatsTracker?,
) -> Bool raise MigrationError {
  if host_property == @core.hard_deletion_property_name {
    return false
  }
  let tm = controller
    .storage(@kernel.Cap::mint())
    .table_map(@kernel.Cap::mint())
  let d = tx.dialect()
  let host_spec = match resolve_set_backfill_table_spec(tm, host_record) {
    Some(s) => s
    None => return false
  }
  let src_spec = match resolve_set_backfill_table_spec(tm, source_record) {
    Some(s) => s
    None => return false
  }
  let hcol = match host_spec.col_by_prop.get(host_property) {
    Some(c) => c
    None => return false
  }
  if !is_inline_builtin_property(
      controller.schema,
      host_record,
      host_property,
      hcol,
    ) {
    return false
  }
  let order_col = match extract_direct_source_col(src_spec, order_field) {
    Some(c) => c
    None => return false
  }
  let val_col = match extract_direct_source_col(src_spec, value_field) {
    Some(c) => c
    None => return false
  }
  let tie_col_opt : @storage.ColumnMapping? = match kind {
    SetExtremumKind::LatestBy(tie_breaker_field=Some(tb)) =>
      match extract_direct_source_col(src_spec, tb) {
        Some(c) => Some(c)
        None => return false
      }
    _ => None
  }
  let (val_expr, scale_factor) = match
    compile_projected_value_expr(d, val_col, hcol) {
    Some(pair) => pair
    None => return false
  }
  // On SQLite, ALWAYS check Decimal(hp, hs) target precision bounds (including `scale_factor == 1L`
  // such as `Int -> Decimal(hp, 0)`) so overflowing rows fall back to `encode_decimal_output`.
  let hp_opt : Int32? = match hcol.logical_kind {
    @storage.ColumnLogicalKind::Decimal(precision~, ..) => Some(precision)
    _ => None
  }
  if scale_factor > 1L || hp_opt is Some(_) {
    if !sqlite_col_scale_fits_int64_in_tx(
        tx,
        src_spec.table_name,
        val_col.column_name,
        scale_factor,
        precision_opt=hp_opt,
      ) {
      return false
    }
  }

  let join_plan = match
    resolve_agg_join_plan(
      tm, host_record, host_spec, src_spec, property_name, join_key,
    ) {
    Some(jp) => jp
    None => return false
  }

  let match_exp_storage_opt : @storage.MatchExp? = match match_exp {
    None => None
    Some(be) => {
      let me = @storage.bool_exp_to_match_exp(be)
      match src_spec.entity_mapping {
        Some(em) =>
          if !@storage.is_local_only_match_exp(em, me) {
            return false
          }
        None => ()
      }
      Some(me)
    }
  }

  let read_cols : Array[String] = [
    "id",
    order_col.column_name,
    val_col.column_name,
  ]
  match tie_col_opt {
    Some(tc) => read_cols.push(tc.column_name)
    None => ()
  }
  match join_plan {
    SetBackfillJoinPlan::EquiJoin(pairs) =>
      for p in pairs {
        read_cols.push(p.0)
        read_cols.push(p.1)
      }
    _ => ()
  }
  match src_spec.extra_match {
    Some(em) => collect_match_exp_columns(em, read_cols)
    None => ()
  }
  match match_exp_storage_opt {
    Some(me) => collect_match_exp_columns(me, read_cols)
    None => ()
  }
  if self_table_write_conflicts_with_reads(
      host_spec.table_name,
      src_spec.table_name,
      [hcol.column_name],
      read_cols,
    ) {
    return false
  }

  let empty_val = hcol.default_value.unwrap_or(@driver.SqlValue::Null)
  let enc_empty = match encode_param_for_column_opt(d, hcol, empty_val) {
    Some(v) => v
    None => return false
  }

  let build_filtered_from_where = fn(
    params : Array[@driver.SqlValue],
  ) -> (String, String)? {
    let (from_sql, where_parts) = match
      build_from_and_join_where_sql(d, src_spec, join_plan, params) {
      Some(pair) => pair
      None => return None
    }
    where_parts.push(
      "s." + d.quote_identifier(order_col.column_name) + " IS NOT NULL",
    )
    match match_exp_storage_opt {
      Some(me) =>
        match
          compile_local_match_exp_sql(d, src_spec.col_by_prop, "s", me, params) {
          Some(ms) => if ms != "1 = 1" { where_parts.push(ms) }
          None => return None
        }
      None => ()
    }
    Some((from_sql, " WHERE " + where_parts.join(" AND ")))
  }

  let order_by_sql = match kind {
    SetExtremumKind::Min =>
      collated_column_expr(d, "s", order_col) +
      " ASC, " +
      collated_id_expr(d, "s") +
      " ASC"
    SetExtremumKind::Max =>
      collated_column_expr(d, "s", order_col) +
      " DESC, " +
      collated_id_expr(d, "s") +
      " DESC"
    SetExtremumKind::LatestBy(..) => {
      let parts : Array[String] = [
        collated_column_expr(d, "s", order_col) + " DESC",
      ]
      match tie_col_opt {
        Some(tc) =>
          parts.push(collated_column_expr(d, "s", tc) + " DESC NULLS LAST")
        None => ()
      }
      parts.push(collated_id_expr(d, "s") + " DESC")
      parts.join(", ")
    }
  }

  let params : Array[@driver.SqlValue] = []
  let rhs : String = match kind {
    SetExtremumKind::LatestBy(..) if !enc_empty.is_null() => {
      // Distinguish 0 matching rows (`empty_value`) from a winning row whose `value_field` is NULL (`NULL`).
      let (from_ex, where_ex) = match build_filtered_from_where(params) {
        Some(p) => p
        None => return false
      }
      let (from_sel, where_sel) = match build_filtered_from_where(params) {
        Some(p) => p
        None => return false
      }
      params.push(enc_empty)
      let emp_ph = typed_placeholder_sql(d, params.length(), hcol.logical_kind)
      "CASE WHEN EXISTS (SELECT 1 " +
      from_ex +
      where_ex +
      ") THEN (SELECT " +
      val_expr +
      " " +
      from_sel +
      where_sel +
      " ORDER BY " +
      order_by_sql +
      " LIMIT 1) ELSE " +
      emp_ph +
      " END"
    }
    _ => {
      let (from_sel, where_sel) = match build_filtered_from_where(params) {
        Some(p) => p
        None => return false
      }
      let subq = "(SELECT " +
        val_expr +
        " " +
        from_sel +
        where_sel +
        " ORDER BY " +
        order_by_sql +
        " LIMIT 1)"
      if enc_empty.is_null() {
        subq
      } else {
        params.push(enc_empty)
        "COALESCE(" +
        subq +
        ", " +
        typed_placeholder_sql(d, params.length(), hcol.logical_kind) +
        ")"
      }
    }
  }

  let host_where_sql = match host_spec.extra_match {
    Some(em) =>
      match
        compile_local_match_exp_sql(d, host_spec.col_by_prop, "h", em, params) {
        Some(s) => if s != "1 = 1" { " WHERE " + s } else { "" }
        None => return false
      }
    None => ""
  }

  let sql = "UPDATE " +
    d.quote_identifier(host_spec.table_name) +
    " AS h SET " +
    d.quote_identifier(hcol.column_name) +
    " = " +
    rhs +
    host_where_sql
  authorize_rebuild_write(
    controller.storage(@kernel.Cap::mint()),
    owner,
    RecordColumns(record=host_record, columns=[host_property]),
  )
  let _ = tx.execute(sql, params) catch {
    err => raise MigrationError::Driver(err)
  }
  record_set_based_sql_backfill_opt(stats)
  true
}

///|
/// Attempts database-side set-based parameterized SQL recomputation for white-box AST
/// derived computations (`Lookup`, `Count`, `Summation`, `WeightedSummation`, `Average`,
/// `Every`, `Any`, `Min`, `Max`, `LatestBy`) targeting concrete entity/relation properties.
/// Returns `true` when executed in-DB (zero full-table heap load) and `false` whenever
/// a computation uses callbacks, non-local predicates, unsupported types, or requires
/// fallback to `handle.compute_full`.
async fn try_recompute_computation_set_sql_in_tx(
  controller : @runtime.Controller,
  tx : &@driver.TransactionConn,
  owner : @runtime.ComputationOwner,
  binding_opt : @core.ComputationBinding?,
  schema_spec_opt : @core.ComputationSpec?,
  stats : ExecutionStatsTracker?,
) -> Bool raise MigrationError {
  let spec = match schema_spec_opt {
    Some(s) => s
    None => return false
  }
  let binding_jk = match binding_opt {
    Some(b) => b.join_key
    None => None
  }
  match (owner.target, spec) {
    (
      @runtime.ComputationTarget::Property(entity=host_record, ..)
      | @runtime.ComputationTarget::Properties(record=host_record, ..),
      @core.ComputationSpec::Lookup(lspec),
    ) =>
      try_recompute_lookup_set_sql_in_tx(
        controller, tx, owner, host_record, lspec, binding_jk, stats,
      )
    (
      @runtime.ComputationTarget::Property(
        entity=host_record,
        property=host_property,
      ),
      @core.ComputationSpec::Count(cspec),
    ) =>
      try_recompute_abelian_agg_set_sql_in_tx(
        controller,
        tx,
        owner,
        host_record,
        host_property,
        cspec.record_name,
        cspec.property_name,
        binding_jk,
        cspec.match_exp,
        cspec.callback_name,
        SetAggOpKind::Count,
        stats,
      )
    (
      @runtime.ComputationTarget::Property(
        entity=host_record,
        property=host_property,
      ),
      @core.ComputationSpec::Summation(sspec),
    ) =>
      try_recompute_abelian_agg_set_sql_in_tx(
        controller,
        tx,
        owner,
        host_record,
        host_property,
        sspec.record_name,
        sspec.property_name,
        binding_jk,
        sspec.match_exp,
        sspec.callback_name,
        SetAggOpKind::Summation(value_field=sspec.value_field),
        stats,
      )
    (
      @runtime.ComputationTarget::Property(
        entity=host_record,
        property=host_property,
      ),
      @core.ComputationSpec::WeightedSummation(wspec),
    ) =>
      try_recompute_abelian_agg_set_sql_in_tx(
        controller,
        tx,
        owner,
        host_record,
        host_property,
        wspec.record_name,
        wspec.property_name,
        binding_jk,
        wspec.match_exp,
        wspec.callback_name,
        SetAggOpKind::WeightedSummation(
          weight_field=wspec.weight_field,
          value_field=wspec.value_field,
        ),
        stats,
      )
    (
      @runtime.ComputationTarget::Property(
        entity=host_record,
        property=host_property,
      ),
      @core.ComputationSpec::Average(aspec),
    ) =>
      try_recompute_abelian_agg_set_sql_in_tx(
        controller,
        tx,
        owner,
        host_record,
        host_property,
        aspec.record_name,
        aspec.property_name,
        binding_jk,
        aspec.match_exp,
        aspec.callback_name,
        SetAggOpKind::Average(value_field=aspec.value_field),
        stats,
      )
    (
      @runtime.ComputationTarget::Property(
        entity=host_record,
        property=host_property,
      ),
      @core.ComputationSpec::Every(espec),
    ) =>
      try_recompute_abelian_agg_set_sql_in_tx(
        controller,
        tx,
        owner,
        host_record,
        host_property,
        espec.record_name,
        espec.property_name,
        binding_jk,
        espec.match_exp,
        espec.callback_name,
        SetAggOpKind::Every(not_empty=espec.not_empty),
        stats,
      )
    (
      @runtime.ComputationTarget::Property(
        entity=host_record,
        property=host_property,
      ),
      @core.ComputationSpec::Any(aspec),
    ) =>
      try_recompute_abelian_agg_set_sql_in_tx(
        controller,
        tx,
        owner,
        host_record,
        host_property,
        aspec.record_name,
        aspec.property_name,
        binding_jk,
        aspec.match_exp,
        aspec.callback_name,
        SetAggOpKind::Any,
        stats,
      )
    (
      @runtime.ComputationTarget::Property(
        entity=host_record,
        property=host_property,
      ),
      @core.ComputationSpec::Min(mspec),
    ) => {
      let eff_jk = match mspec.join_key {
        Some(jk) => Some(jk)
        None => binding_jk
      }
      try_recompute_extremum_set_sql_in_tx(
        controller,
        tx,
        owner,
        host_record,
        host_property,
        mspec.record_name,
        mspec.property_name,
        eff_jk,
        mspec.value_field,
        mspec.value_field,
        mspec.match_exp,
        SetExtremumKind::Min,
        stats,
      )
    }
    (
      @runtime.ComputationTarget::Property(
        entity=host_record,
        property=host_property,
      ),
      @core.ComputationSpec::Max(mspec),
    ) => {
      let eff_jk = match mspec.join_key {
        Some(jk) => Some(jk)
        None => binding_jk
      }
      try_recompute_extremum_set_sql_in_tx(
        controller,
        tx,
        owner,
        host_record,
        host_property,
        mspec.record_name,
        mspec.property_name,
        eff_jk,
        mspec.value_field,
        mspec.value_field,
        mspec.match_exp,
        SetExtremumKind::Max,
        stats,
      )
    }
    (
      @runtime.ComputationTarget::Property(
        entity=host_record,
        property=host_property,
      ),
      @core.ComputationSpec::LatestBy(lspec),
    ) => {
      let eff_jk = match lspec.join_key {
        Some(jk) => Some(jk)
        None => binding_jk
      }
      try_recompute_extremum_set_sql_in_tx(
        controller,
        tx,
        owner,
        host_record,
        host_property,
        lspec.record_name,
        lspec.property_name,
        eff_jk,
        lspec.order_field,
        lspec.value_field,
        lspec.match_exp,
        SetExtremumKind::LatestBy(tie_breaker_field=lspec.tie_breaker_field),
        stats,
      )
    }
    _ => false
  }
}
