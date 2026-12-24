///|
/// Compiles a parameterized `SELECT` statement for `entity_name` (including view predicates,
/// `HierarchyMatch` CTEs, `Modifier` sorting / `OrderByExpr::Distance`, pagination, and row locks)
/// without executing it. Useful for static plan inspection and dialect SQL verification.
pub fn ERStorage::compile_find_sql(
  self : ERStorage,
  entity_name : String,
  match_exp~ : MatchExp = MatchExp::All,
  query~ : AttributeQuery = AttributeQuery::All,
  limit~ : Int32? = None,
  modifier~ : Modifier? = None,
  for_update~ : Bool = false,
  lock_mode~ : RowLockMode? = None,
  include_distance_as~ : String? = None,
  iterative_scan~ : HnswIterativeScan? = None,
) -> (String, Array[@driver.SqlValue]) raise StorageError {
  let _ = iterative_scan
  self.compile_find_sql_internal(
    entity_name, match_exp, query, limit, modifier, for_update, lock_mode, include_distance_as,
  ) catch {
    err => raise sanitize_storage_error(err, [])
  }
}

///|
fn ERStorage::compile_find_sql_internal(
  self : ERStorage,
  entity_name : String,
  match_exp : MatchExp,
  query : AttributeQuery,
  limit : Int32?,
  modifier : Modifier?,
  for_update : Bool,
  lock_mode : RowLockMode?,
  include_distance_as : String?,
) -> (String, Array[@driver.SqlValue]) raise StorageError {
  let (mapping, view_match_opt) = self.resolve_entity_target(entity_name)
  let effective_match = match view_match_opt {
    Some(vm) => MatchExp::And(vm, match_exp)
    None => match_exp
  }
  let visible_props : Array[String] = match query {
    AttributeQuery::All => expand_field_list(mapping, ["*"], "AttributeQuery")
    AttributeQuery::Fields(fields) =>
      expand_field_list(mapping, fields, "AttributeQuery::Fields")
    AttributeQuery::Tree(fields~, ..) =>
      expand_field_list(mapping, fields, "AttributeQuery::Tree.fields")
  }
  self.build_select_sql_for_props(
    mapping,
    visible_props,
    effective_match,
    limit~,
    modifier~,
    for_update~,
    lock_mode~,
    include_distance_as~,
  )
}

///|
fn parse_int64_from_sql_value(
  val : @driver.SqlValue,
  context : String,
) -> Int64 raise StorageError {
  match val {
    @driver.SqlValue::Int(i) => i
    @driver.SqlValue::Decimal(d) => {
      let norm = d.normalize()
      if norm.scale != 0 {
        raise StorageError::InvalidRecord(
          context + " expected integer value, got decimal " + d.to_string(),
        )
      }
      bigint_to_int64_checked(norm.unscaled)
    }
    @driver.SqlValue::Text(s) => {
      let trimmed = s.trim().to_owned()
      let d = @core.DecimalValue::from_string(trimmed) catch {
        _ =>
          raise StorageError::InvalidRecord(
            context + " failed to parse integer from '" + s + "'",
          )
      }
      let norm = d.normalize()
      if norm.scale != 0 {
        raise StorageError::InvalidRecord(
          context + " expected integer value, got '" + s + "'",
        )
      }
      bigint_to_int64_checked(norm.unscaled)
    }
    _ => raise StorageError::InvalidRecord(context + " expected integer value")
  }
}

///|
fn parse_double_from_sql_value(
  val : @driver.SqlValue,
  context : String,
) -> Double raise StorageError {
  match val {
    @driver.SqlValue::Float(f) => f
    @driver.SqlValue::Int(i) => i.to_double()
    @driver.SqlValue::Decimal(d) => {
      let parsed = @text.parse_json(d.to_string()) catch {
        _ =>
          raise StorageError::InvalidRecord(
            context + " failed to parse double from decimal " + d.to_string(),
          )
      }
      match parsed {
        Number(n, ..) => n
        _ =>
          raise StorageError::InvalidRecord(
            context + " failed to parse double from decimal " + d.to_string(),
          )
      }
    }
    @driver.SqlValue::Text(s) => {
      let parsed = @text.parse_json(s.trim().to_owned()) catch {
        _ =>
          raise StorageError::InvalidRecord(
            context + " failed to parse double from '" + s + "'",
          )
      }
      match parsed {
        Number(n, ..) => n
        _ =>
          raise StorageError::InvalidRecord(
            context + " failed to parse double from '" + s + "'",
          )
      }
    }
    _ => raise StorageError::InvalidRecord(context + " expected numeric value")
  }
}

///|
fn decode_decimal_aggregate_result(
  dialect : @driver.Dialect,
  val : @driver.SqlValue,
  scale : Int32,
) -> @driver.SqlValue raise StorageError {
  if val.is_null() {
    return @driver.SqlValue::Null
  }
  match (dialect, val) {
    (@driver.Dialect::Sqlite, @driver.SqlValue::Int(unscaled)) => {
      let dec = @core.DecimalValue::from_unscaled_int64(unscaled, scale) catch {
        err => raise decimal_from_decimal_err(err)
      }
      @driver.SqlValue::Decimal(dec)
    }
    (@driver.Dialect::Sqlite, @driver.SqlValue::Decimal(d)) => {
      let rescaled = d.normalize().rescale(scale) catch {
          err => raise decimal_from_decimal_err(err)
        }
      @driver.SqlValue::Decimal(rescaled)
    }
    (@driver.Dialect::Postgres, @driver.SqlValue::Decimal(d)) => {
      let norm = d.normalize()
      let target_scale = if norm.scale > scale { norm.scale } else { scale }
      let rescaled = norm.rescale(target_scale) catch {
        err => raise decimal_from_decimal_err(err)
      }
      @driver.SqlValue::Decimal(rescaled)
    }
    (@driver.Dialect::Postgres, @driver.SqlValue::Text(s)) => {
      let parsed = @core.DecimalValue::from_string(s) catch {
        err => raise decimal_from_decimal_err(err)
      }
      let norm = parsed.normalize()
      let target_scale = if norm.scale > scale { norm.scale } else { scale }
      let rescaled = norm.rescale(target_scale) catch {
        err => raise decimal_from_decimal_err(err)
      }
      @driver.SqlValue::Decimal(rescaled)
    }
    (@driver.Dialect::Postgres, @driver.SqlValue::Int(i)) => {
      let dec = @core.DecimalValue::from_int64(i, scale~) catch {
        err => raise decimal_from_decimal_err(err)
      }
      @driver.SqlValue::Decimal(dec)
    }
    _ =>
      raise StorageError::InvalidRecord(
        "unexpected physical aggregate value for Decimal column (scale=" +
        scale.to_string() +
        ")",
      )
  }
}

///|
fn encode_decimal_for_aggregate_compare(
  dialect : @driver.Dialect,
  val : @driver.SqlValue,
  precision : Int32,
  scale : Int32,
) -> @driver.SqlValue raise StorageError {
  if val.is_null() {
    return @driver.SqlValue::Null
  }
  check_decimal_dialect_support(dialect, precision, scale)
  let d = decimal_from_sql_value(val)
  match dialect {
    @driver.Dialect::Sqlite =>
      @driver.SqlValue::Int(decimal_to_scaled_int64(d, scale))
    @driver.Dialect::Postgres => {
      let norm = d.normalize()
      let target_scale = if norm.scale > scale { norm.scale } else { scale }
      let rescaled = norm.rescale(target_scale) catch {
        err => raise decimal_from_decimal_err(err)
      }
      @driver.SqlValue::Decimal(rescaled)
    }
  }
}

///|
async fn ERStorage::count_with_query_fn(
  self : ERStorage,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
  entity_name : String,
  match_exp : MatchExp,
) -> Int64 raise StorageError {
  let (mapping, view_match_opt) = self.resolve_entity_target(entity_name)
  let effective_match = match view_match_opt {
    Some(vm) => MatchExp::And(vm, match_exp)
    None => match_exp
  }
  let root_alias = "t0"
  let params : Array[@driver.SqlValue] = []
  let (where_sql, _) = self.compile_match_exp_with_alias(
    mapping, effective_match, root_alias, params, 1,
  )
  let sql = "SELECT COUNT(*) AS " +
    self.dialect.quote_identifier("__cnt") +
    " FROM " +
    self.dialect.quote_identifier(mapping.table_name) +
    " AS " +
    self.dialect.quote_identifier(root_alias) +
    " WHERE " +
    where_sql
  let rows = self.checked_run_query(run_query, sql, params)
  if rows.length() == 0 || rows[0].values.length() == 0 {
    return 0L
  }
  parse_int64_from_sql_value(rows[0].values[0], "ERStorage::count")
}

///|
/// Counts records matching `match_exp` inside an active transaction via pure SQL `SELECT COUNT(*)`.
pub async fn ERStorage::count_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp~ : MatchExp = MatchExp::All,
) -> Int64 raise StorageError {
  self.count_with_query_fn(
    async fn(sql, params) { tx.query(sql, params) },
    entity_name,
    match_exp,
  ) catch {
    err => raise sanitize_storage_error(err, [])
  }
}

///|
/// Counts records matching `match_exp` directly on `driver` via pure SQL `SELECT COUNT(*)`.
pub async fn ERStorage::count(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  match_exp~ : MatchExp = MatchExp::All,
) -> Int64 raise StorageError {
  self.count_with_query_fn(
    async fn(sql, params) { driver.query(sql, params) },
    entity_name,
    match_exp,
  ) catch {
    err => raise sanitize_storage_error(err, [])
  }
}

///|
priv enum CompiledAggResultKind {
  IntCount
  IntSum
  FloatMetric
  DecimalDirect(precision~ : Int32, scale~ : Int32)
  DecimalAvg(precision~ : Int32, scale~ : Int32)
  ColumnTyped(ColumnMapping)
}

///|
priv struct CompiledAggMetricInfo {
  alias_name : String
  sql_expr : String
  kind : CompiledAggResultKind
  // Column indices in the returned SQL row:
  // For DecimalAvg: (sum_col_idx, cnt_col_idx); otherwise (val_col_idx, -1)
  col_idx_a : Int32
  col_idx_b : Int32
}

///|
fn ERStorage::compile_having_exp(
  self : ERStorage,
  mapping : EntityMapping,
  root_alias : String,
  group_col_map : Map[String, ColumnMapping],
  metric_map : Map[String, CompiledAggMetricInfo],
  exp : HavingExp,
  params : Array[@driver.SqlValue],
) -> String raise StorageError {
  let resolve_ref = fn(
    name : String,
  ) -> (String, CompiledAggResultKind) raise StorageError {
    match metric_map.get(name) {
      Some(info) => (info.sql_expr, info.kind)
      None =>
        match group_col_map.get(name) {
          Some(col) =>
            (
              self.qualified_col(root_alias, col.column_name),
              CompiledAggResultKind::ColumnTyped(col),
            )
          None =>
            raise StorageError::InvalidQuery(
              "HAVING references unknown metric alias or grouped property '" +
              name +
              "' on " +
              mapping.entity_name,
            )
        }
    }
  }
  let encode_having_val = fn(
    kind : CompiledAggResultKind,
    val : @driver.SqlValue,
  ) -> @driver.SqlValue raise StorageError {
    match kind {
      CompiledAggResultKind::IntCount | CompiledAggResultKind::IntSum =>
        match val {
          @driver.SqlValue::Int(_) | @driver.SqlValue::Float(_) => val
          _ => @driver.SqlValue::Int(parse_int64_from_sql_value(val, "HAVING"))
        }
      CompiledAggResultKind::FloatMetric =>
        match val {
          @driver.SqlValue::Float(_) => val
          @driver.SqlValue::Int(i) => @driver.SqlValue::Float(i.to_double())
          _ =>
            @driver.SqlValue::Float(parse_double_from_sql_value(val, "HAVING"))
        }
      CompiledAggResultKind::DecimalDirect(precision~, scale~)
      | CompiledAggResultKind::DecimalAvg(precision~, scale~) =>
        encode_decimal_for_aggregate_compare(
          self.dialect,
          val,
          precision,
          scale,
        )
      CompiledAggResultKind::ColumnTyped(col) =>
        self.encode_match_value_for_column(col, val)
    }
  }
  let wrap_collated = fn(
    expr : String,
    kind : CompiledAggResultKind,
  ) -> String {
    match kind {
      CompiledAggResultKind::ColumnTyped(col) =>
        self.collated_order_expr(expr, col)
      _ => expr
    }
  }
  match exp {
    HavingExp::IsNull(name) => {
      let (expr, _) = resolve_ref(name)
      "(" + expr + " IS NULL)"
    }
    HavingExp::IsNotNull(name) => {
      let (expr, _) = resolve_ref(name)
      "(" + expr + " IS NOT NULL)"
    }
    HavingExp::Eq(name, val) => {
      let (expr, kind) = resolve_ref(name)
      if val.is_null() {
        "(" + expr + " IS NULL)"
      } else {
        params.push(encode_having_val(kind, val))
        "(" + expr + " = " + self.dialect.placeholder(params.length()) + ")"
      }
    }
    HavingExp::Ne(name, val) => {
      let (expr, kind) = resolve_ref(name)
      if val.is_null() {
        "(" + expr + " IS NOT NULL)"
      } else {
        params.push(encode_having_val(kind, val))
        "(" + expr + " <> " + self.dialect.placeholder(params.length()) + ")"
      }
    }
    HavingExp::Gt(name, val) => {
      let (expr, kind) = resolve_ref(name)
      if val.is_null() {
        raise StorageError::InvalidQuery("HAVING Gt does not accept Null")
      }
      params.push(encode_having_val(kind, val))
      "(" +
      wrap_collated(expr, kind) +
      " > " +
      self.dialect.placeholder(params.length()) +
      ")"
    }
    HavingExp::Gte(name, val) => {
      let (expr, kind) = resolve_ref(name)
      if val.is_null() {
        raise StorageError::InvalidQuery("HAVING Gte does not accept Null")
      }
      params.push(encode_having_val(kind, val))
      "(" +
      wrap_collated(expr, kind) +
      " >= " +
      self.dialect.placeholder(params.length()) +
      ")"
    }
    HavingExp::Lt(name, val) => {
      let (expr, kind) = resolve_ref(name)
      if val.is_null() {
        raise StorageError::InvalidQuery("HAVING Lt does not accept Null")
      }
      params.push(encode_having_val(kind, val))
      "(" +
      wrap_collated(expr, kind) +
      " < " +
      self.dialect.placeholder(params.length()) +
      ")"
    }
    HavingExp::Lte(name, val) => {
      let (expr, kind) = resolve_ref(name)
      if val.is_null() {
        raise StorageError::InvalidQuery("HAVING Lte does not accept Null")
      }
      params.push(encode_having_val(kind, val))
      "(" +
      wrap_collated(expr, kind) +
      " <= " +
      self.dialect.placeholder(params.length()) +
      ")"
    }
    HavingExp::And(l, r) => {
      let ls = self.compile_having_exp(
        mapping, root_alias, group_col_map, metric_map, l, params,
      )
      let rs = self.compile_having_exp(
        mapping, root_alias, group_col_map, metric_map, r, params,
      )
      "(" + ls + " AND " + rs + ")"
    }
    HavingExp::Or(l, r) => {
      let ls = self.compile_having_exp(
        mapping, root_alias, group_col_map, metric_map, l, params,
      )
      let rs = self.compile_having_exp(
        mapping, root_alias, group_col_map, metric_map, r, params,
      )
      "(" + ls + " OR " + rs + ")"
    }
    HavingExp::Not(inner) => {
      let s = self.compile_having_exp(
        mapping, root_alias, group_col_map, metric_map, inner, params,
      )
      "(NOT (" + s + "))"
    }
  }
}

///|
async fn ERStorage::aggregate_with_query_fn(
  self : ERStorage,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
  entity_name : String,
  request : AggregateRequest,
) -> Array[AggregateRow] raise StorageError {
  if request.metrics.length() == 0 && request.group_by.length() == 0 {
    raise StorageError::InvalidQuery(
      "AggregateRequest must specify at least one metric or group_by property",
    )
  }
  let (mapping, view_match_opt) = self.resolve_entity_target(entity_name)
  let effective_match = match view_match_opt {
    Some(vm) => MatchExp::And(vm, request.match_exp)
    None => request.match_exp
  }
  let root_alias = "t0"
  let select_parts : Array[String] = []
  let group_sql_parts : Array[String] = []
  let group_cols : Array[(String, ColumnMapping, Int32)] = []
  let group_col_map : Map[String, ColumnMapping] = Map([])
  let mut col_cursor = 0

  for prop in request.group_by {
    if group_col_map.contains(prop) {
      continue
    }
    let col = require_column(mapping, prop)
    let qexpr = self.qualified_col(root_alias, col.column_name)
    select_parts.push(
      qexpr + " AS " + self.dialect.quote_identifier("__g_" + prop),
    )
    group_sql_parts.push(qexpr)
    group_cols.push((prop, col, col_cursor))
    group_col_map.set(prop, col)
    col_cursor = col_cursor + 1
  }

  let compiled_metrics : Array[CompiledAggMetricInfo] = []
  let metric_map : Map[String, CompiledAggMetricInfo] = Map([])
  for m_idx = 0; m_idx < request.metrics.length(); m_idx = m_idx + 1 {
    let metric = request.metrics[m_idx]
    if metric.alias_name.length() == 0 {
      raise StorageError::InvalidQuery(
        "AggregateMetric alias_name must not be empty",
      )
    }
    if metric_map.contains(metric.alias_name) {
      raise StorageError::InvalidQuery(
        "Duplicate AggregateMetric alias_name '" + metric.alias_name + "'",
      )
    }
    let out_alias = "__m_" + m_idx.to_string()
    match metric.op {
      AggregateOp::CountAll => {
        let expr = "COUNT(*)"
        select_parts.push(
          expr + " AS " + self.dialect.quote_identifier(out_alias),
        )
        let info : CompiledAggMetricInfo = {
          alias_name: metric.alias_name,
          sql_expr: expr,
          kind: CompiledAggResultKind::IntCount,
          col_idx_a: col_cursor,
          col_idx_b: -1,
        }
        compiled_metrics.push(info)
        metric_map.set(metric.alias_name, info)
        col_cursor = col_cursor + 1
      }
      AggregateOp::Count(prop) => {
        let col = require_column(mapping, prop)
        let expr = "COUNT(" +
          self.qualified_col(root_alias, col.column_name) +
          ")"
        select_parts.push(
          expr + " AS " + self.dialect.quote_identifier(out_alias),
        )
        let info : CompiledAggMetricInfo = {
          alias_name: metric.alias_name,
          sql_expr: expr,
          kind: CompiledAggResultKind::IntCount,
          col_idx_a: col_cursor,
          col_idx_b: -1,
        }
        compiled_metrics.push(info)
        metric_map.set(metric.alias_name, info)
        col_cursor = col_cursor + 1
      }
      AggregateOp::CountDistinct(prop) => {
        let col = require_column(mapping, prop)
        let expr = "COUNT(DISTINCT " +
          self.qualified_col(root_alias, col.column_name) +
          ")"
        select_parts.push(
          expr + " AS " + self.dialect.quote_identifier(out_alias),
        )
        let info : CompiledAggMetricInfo = {
          alias_name: metric.alias_name,
          sql_expr: expr,
          kind: CompiledAggResultKind::IntCount,
          col_idx_a: col_cursor,
          col_idx_b: -1,
        }
        compiled_metrics.push(info)
        metric_map.set(metric.alias_name, info)
        col_cursor = col_cursor + 1
      }
      AggregateOp::Sum(prop) => {
        let col = require_column(mapping, prop)
        let qcol = self.qualified_col(root_alias, col.column_name)
        let expr = "SUM(" + qcol + ")"
        let kind = match col.logical_kind {
          ColumnLogicalKind::Int => CompiledAggResultKind::IntSum
          ColumnLogicalKind::Float => CompiledAggResultKind::FloatMetric
          ColumnLogicalKind::Decimal(precision~, scale~) => {
            check_decimal_dialect_support(self.dialect, precision, scale)
            CompiledAggResultKind::DecimalDirect(precision~, scale~)
          }
          _ =>
            raise StorageError::InvalidQuery(
              "SUM is only supported on numeric columns, got " +
              entity_name +
              "." +
              prop,
            )
        }
        select_parts.push(
          expr + " AS " + self.dialect.quote_identifier(out_alias),
        )
        let info : CompiledAggMetricInfo = {
          alias_name: metric.alias_name,
          sql_expr: expr,
          kind,
          col_idx_a: col_cursor,
          col_idx_b: -1,
        }
        compiled_metrics.push(info)
        metric_map.set(metric.alias_name, info)
        col_cursor = col_cursor + 1
      }
      AggregateOp::Min(prop) => {
        let col = require_column(mapping, prop)
        let qcol = self.collated_order_expr(
          self.qualified_col(root_alias, col.column_name),
          col,
        )
        let expr = "MIN(" + qcol + ")"
        let kind = match col.logical_kind {
          ColumnLogicalKind::Decimal(precision~, scale~) => {
            check_decimal_dialect_support(self.dialect, precision, scale)
            CompiledAggResultKind::DecimalDirect(precision~, scale~)
          }
          _ => CompiledAggResultKind::ColumnTyped(col)
        }
        select_parts.push(
          expr + " AS " + self.dialect.quote_identifier(out_alias),
        )
        let info : CompiledAggMetricInfo = {
          alias_name: metric.alias_name,
          sql_expr: expr,
          kind,
          col_idx_a: col_cursor,
          col_idx_b: -1,
        }
        compiled_metrics.push(info)
        metric_map.set(metric.alias_name, info)
        col_cursor = col_cursor + 1
      }
      AggregateOp::Max(prop) => {
        let col = require_column(mapping, prop)
        let qcol = self.collated_order_expr(
          self.qualified_col(root_alias, col.column_name),
          col,
        )
        let expr = "MAX(" + qcol + ")"
        let kind = match col.logical_kind {
          ColumnLogicalKind::Decimal(precision~, scale~) => {
            check_decimal_dialect_support(self.dialect, precision, scale)
            CompiledAggResultKind::DecimalDirect(precision~, scale~)
          }
          _ => CompiledAggResultKind::ColumnTyped(col)
        }
        select_parts.push(
          expr + " AS " + self.dialect.quote_identifier(out_alias),
        )
        let info : CompiledAggMetricInfo = {
          alias_name: metric.alias_name,
          sql_expr: expr,
          kind,
          col_idx_a: col_cursor,
          col_idx_b: -1,
        }
        compiled_metrics.push(info)
        metric_map.set(metric.alias_name, info)
        col_cursor = col_cursor + 1
      }
      AggregateOp::Avg(prop) => {
        let col = require_column(mapping, prop)
        let qcol = self.qualified_col(root_alias, col.column_name)
        match col.logical_kind {
          ColumnLogicalKind::Int | ColumnLogicalKind::Float => {
            let expr = "AVG(" + qcol + ")"
            select_parts.push(
              expr + " AS " + self.dialect.quote_identifier(out_alias),
            )
            let info : CompiledAggMetricInfo = {
              alias_name: metric.alias_name,
              sql_expr: expr,
              kind: CompiledAggResultKind::FloatMetric,
              col_idx_a: col_cursor,
              col_idx_b: -1,
            }
            compiled_metrics.push(info)
            metric_map.set(metric.alias_name, info)
            col_cursor = col_cursor + 1
          }
          ColumnLogicalKind::Decimal(precision~, scale~) => {
            check_decimal_dialect_support(self.dialect, precision, scale)
            // Project SUM and COUNT so both SQLite and PostgreSQL divide via exact
            // `@core.DecimalValue::div_trunc(..., scale)` with zero IEEE-754 float drift.
            let sum_alias = out_alias + "_sum"
            let cnt_alias = out_alias + "_cnt"
            select_parts.push(
              "SUM(" + qcol + ") AS " + self.dialect.quote_identifier(sum_alias),
            )
            select_parts.push(
              "COUNT(" +
              qcol +
              ") AS " +
              self.dialect.quote_identifier(cnt_alias),
            )
            let info : CompiledAggMetricInfo = {
              alias_name: metric.alias_name,
              sql_expr: "AVG(" + qcol + ")",
              kind: CompiledAggResultKind::DecimalAvg(precision~, scale~),
              col_idx_a: col_cursor,
              col_idx_b: col_cursor + 1,
            }
            compiled_metrics.push(info)
            metric_map.set(metric.alias_name, info)
            col_cursor = col_cursor + 2
          }
          _ =>
            raise StorageError::InvalidQuery(
              "AVG is only supported on numeric columns, got " +
              entity_name +
              "." +
              prop,
            )
        }
      }
    }
  }

  let params : Array[@driver.SqlValue] = []
  let (where_sql, _) = self.compile_match_exp_with_alias(
    mapping, effective_match, root_alias, params, 1,
  )
  let group_clause = if group_sql_parts.length() > 0 {
    " GROUP BY " + group_sql_parts.join(", ")
  } else {
    ""
  }
  let having_clause = match request.having {
    Some(h) =>
      " HAVING " +
      self.compile_having_exp(
        mapping, root_alias, group_col_map, metric_map, h, params,
      )
    None => ""
  }

  let order_clauses : Array[String] = []
  let ordered_group_props : Map[String, Bool] = Map([])
  for ob in request.order_by {
    let ob_name = match ob.expr {
      OrderByExpr::Property(p) => p
      OrderByExpr::Distance(..) =>
        raise StorageError::Unsupported(
          "OrderByExpr::Distance is not supported in AggregateRequest",
        )
    }
    match metric_map.get(ob_name) {
      Some(info) => {
        let ob_expr = match info.kind {
          CompiledAggResultKind::ColumnTyped(col) =>
            self.collated_order_expr(info.sql_expr, col)
          _ => info.sql_expr
        }
        order_clauses.push(ob_expr + " " + order_by_direction_and_nulls_sql(ob))
      }
      None =>
        match group_col_map.get(ob_name) {
          Some(col) => {
            ordered_group_props.set(ob_name, true)
            let qcol = self.collated_order_expr(
              self.qualified_col(root_alias, col.column_name),
              col,
            )
            order_clauses.push(
              qcol + " " + order_by_direction_and_nulls_sql(ob),
            )
          }
          None =>
            raise StorageError::InvalidQuery(
              "AggregateRequest order_by references unknown metric alias or grouped property '" +
              ob_name +
              "'",
            )
        }
    }
  }
  // Deterministic tie-breaker across grouped rows
  for g in group_cols {
    let (prop, col, _) = g
    if !ordered_group_props.contains(prop) {
      let qcol = self.collated_order_expr(
        self.qualified_col(root_alias, col.column_name),
        col,
      )
      order_clauses.push(qcol + " ASC NULLS LAST")
    }
  }
  let order_clause = if order_clauses.length() > 0 {
    " ORDER BY " + order_clauses.join(", ")
  } else {
    ""
  }
  let limit_offset_clause = self.compile_limit_offset_sql(
    request.limit,
    request.offset,
  )
  let sql = "SELECT " +
    select_parts.join(", ") +
    " FROM " +
    self.dialect.quote_identifier(mapping.table_name) +
    " AS " +
    self.dialect.quote_identifier(root_alias) +
    " WHERE " +
    where_sql +
    group_clause +
    having_clause +
    order_clause +
    limit_offset_clause
  let rows = self.checked_run_query(run_query, sql, params)
  let out : Array[AggregateRow] = []
  for row in rows {
    let gmap : Map[String, @driver.SqlValue] = Map([])
    for g in group_cols {
      let (prop, col, idx) = g
      let raw = if idx < row.values.length() {
        row.values[idx]
      } else {
        @driver.SqlValue::Null
      }
      gmap.set(prop, self.decode_value_for_column(col, raw))
    }
    let mmap : Map[String, @driver.SqlValue] = Map([])
    for info in compiled_metrics {
      let raw_a = if info.col_idx_a >= 0 && info.col_idx_a < row.values.length() {
        row.values[info.col_idx_a]
      } else {
        @driver.SqlValue::Null
      }
      let decoded = match info.kind {
        CompiledAggResultKind::IntCount =>
          if raw_a.is_null() {
            @driver.SqlValue::Int(0L)
          } else {
            @driver.SqlValue::Int(
              parse_int64_from_sql_value(raw_a, "aggregate count"),
            )
          }
        CompiledAggResultKind::IntSum =>
          if raw_a.is_null() {
            @driver.SqlValue::Null
          } else {
            @driver.SqlValue::Int(
              parse_int64_from_sql_value(raw_a, "aggregate sum"),
            )
          }
        CompiledAggResultKind::FloatMetric =>
          if raw_a.is_null() {
            @driver.SqlValue::Null
          } else {
            @driver.SqlValue::Float(
              parse_double_from_sql_value(raw_a, "aggregate float"),
            )
          }
        CompiledAggResultKind::DecimalDirect(scale~, ..) =>
          decode_decimal_aggregate_result(self.dialect, raw_a, scale)
        CompiledAggResultKind::DecimalAvg(scale~, ..) => {
          let raw_b = if info.col_idx_b >= 0 &&
            info.col_idx_b < row.values.length() {
            row.values[info.col_idx_b]
          } else {
            @driver.SqlValue::Int(0L)
          }
          let cnt = if raw_b.is_null() {
            0L
          } else {
            parse_int64_from_sql_value(raw_b, "aggregate decimal avg count")
          }
          if cnt == 0L || raw_a.is_null() {
            @driver.SqlValue::Null
          } else {
            let sum_val = decode_decimal_aggregate_result(
              self.dialect,
              raw_a,
              scale,
            )
            match sum_val {
              @driver.SqlValue::Decimal(sum_dec) => {
                let cnt_dec = @core.DecimalValue::from_int64(cnt, scale=0) catch {
                  err => raise decimal_from_decimal_err(err)
                }
                let avg_dec = sum_dec.div_trunc(cnt_dec, scale) catch {
                  err => raise decimal_from_decimal_err(err)
                }
                @driver.SqlValue::Decimal(avg_dec)
              }
              _ => @driver.SqlValue::Null
            }
          }
        }
        CompiledAggResultKind::ColumnTyped(col) =>
          self.decode_value_for_column(col, raw_a)
      }
      mmap.set(info.alias_name, decoded)
    }
    out.push({ group_keys: gmap, metrics: mmap, })
  }
  out
}

///|
/// Runs a parameterized SQL `GROUP BY` / aggregate query inside an active transaction.
pub async fn ERStorage::aggregate_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  request : AggregateRequest,
) -> Array[AggregateRow] raise StorageError {
  self.aggregate_with_query_fn(
    async fn(sql, params) { tx.query(sql, params) },
    entity_name,
    request,
  ) catch {
    err => raise sanitize_storage_error(err, [])
  }
}

///|
/// Runs a parameterized SQL `GROUP BY` / aggregate query directly on `driver`.
pub async fn ERStorage::aggregate(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  request : AggregateRequest,
) -> Array[AggregateRow] raise StorageError {
  self.aggregate_with_query_fn(
    async fn(sql, params) { driver.query(sql, params) },
    entity_name,
    request,
  ) catch {
    err => raise sanitize_storage_error(err, [])
  }
}

///|
fn encode_keyset_cursor_value(val : @driver.SqlValue) -> Json {
  let obj : Map[String, Json] = Map([])
  match val {
    @driver.SqlValue::Null => obj.set("t", Json::string("null"))
    @driver.SqlValue::Int(i) => {
      obj.set("t", Json::string("int"))
      obj.set("v", Json::string(i.to_string()))
    }
    @driver.SqlValue::Float(f) => {
      obj.set("t", Json::string("float"))
      obj.set("v", Json::number(f))
    }
    @driver.SqlValue::Decimal(d) => {
      obj.set("t", Json::string("dec"))
      obj.set("v", Json::string(d.to_string()))
    }
    @driver.SqlValue::Bool(b) => {
      obj.set("t", Json::string("bool"))
      obj.set("v", Json::boolean(b))
    }
    @driver.SqlValue::Text(s) => {
      obj.set("t", Json::string("text"))
      obj.set("v", Json::string(s))
    }
    @driver.SqlValue::Bytes(bs) => {
      obj.set("t", Json::string("bytes"))
      let digits = "0123456789abcdef".to_array()
      let buf = StringBuilder()
      for i = 0; i < bs.length(); i = i + 1 {
        let b = bs[i].to_int()
        buf.write_char(digits[(b >> 4) & 0x0f])
        buf.write_char(digits[b & 0x0f])
      }
      obj.set("v", Json::string(buf.to_string()))
    }
  }
  Json::object(obj)
}

///|
fn parse_hex_nibble(ch : Char) -> Int32? {
  let code = ch.to_int()
  if code >= '0'.to_int() && code <= '9'.to_int() {
    Some(code - '0'.to_int())
  } else if code >= 'a'.to_int() && code <= 'f'.to_int() {
    Some(10 + (code - 'a'.to_int()))
  } else if code >= 'A'.to_int() && code <= 'F'.to_int() {
    Some(10 + (code - 'A'.to_int()))
  } else {
    None
  }
}

///|
fn decode_hex_bytes(hex : String) -> Bytes raise StorageError {
  let chars = hex.to_array()
  if chars.length() % 2 != 0 {
    raise StorageError::InvalidQuery(
      "invalid odd-length hex string in bytes keyset cursor",
    )
  }
  let out : Array[Byte] = []
  let mut i = 0
  while i < chars.length() {
    let hi = match parse_hex_nibble(chars[i]) {
      Some(v) => v
      None =>
        raise StorageError::InvalidQuery(
          "invalid hex character in bytes keyset cursor",
        )
    }
    let lo = match parse_hex_nibble(chars[i + 1]) {
      Some(v) => v
      None =>
        raise StorageError::InvalidQuery(
          "invalid hex character in bytes keyset cursor",
        )
    }
    out.push(((hi << 4) | lo).to_byte())
    i = i + 2
  }
  Bytes::from_array(out)
}

///|
fn decode_keyset_cursor_value(j : Json) -> @driver.SqlValue raise StorageError {
  match j {
    Object(map) =>
      match map.get("t") {
        Some(String("null")) => @driver.SqlValue::Null
        Some(String("int")) =>
          match map.get("v") {
            Some(String(s)) => {
              let i = parse_int64_from_sql_value(
                @driver.SqlValue::Text(s),
                "keyset cursor",
              )
              @driver.SqlValue::Int(i)
            }
            Some(Number(n, repr~)) =>
              match @exact_int.from_json_number(n, repr) {
                Ok(i) => @driver.SqlValue::Int(i)
                Err(problem) =>
                  raise StorageError::InvalidQuery(
                    "invalid int in keyset cursor: " + problem,
                  )
              }
            _ =>
              raise StorageError::InvalidQuery("missing int in keyset cursor")
          }
        Some(String("float")) =>
          match map.get("v") {
            Some(Number(n, ..)) => @driver.SqlValue::Float(n)
            _ =>
              raise StorageError::InvalidQuery("missing float in keyset cursor")
          }
        Some(String("dec")) =>
          match map.get("v") {
            Some(String(s)) => {
              let d = @core.DecimalValue::from_string(s) catch {
                err => raise decimal_from_decimal_err(err)
              }
              @driver.SqlValue::Decimal(d)
            }
            _ =>
              raise StorageError::InvalidQuery("missing dec in keyset cursor")
          }
        Some(String("bool")) =>
          match map.get("v") {
            Some(True) => @driver.SqlValue::Bool(true)
            Some(False) => @driver.SqlValue::Bool(false)
            _ =>
              raise StorageError::InvalidQuery("missing bool in keyset cursor")
          }
        Some(String("text")) =>
          match map.get("v") {
            Some(String(s)) => @driver.SqlValue::Text(s)
            _ =>
              raise StorageError::InvalidQuery("missing text in keyset cursor")
          }
        Some(String("bytes")) =>
          match map.get("v") {
            Some(String(s)) => @driver.SqlValue::Bytes(decode_hex_bytes(s))
            _ =>
              raise StorageError::InvalidQuery("missing bytes in keyset cursor")
          }
        _ =>
          raise StorageError::InvalidQuery("unknown value tag in keyset cursor")
      }
    _ => raise StorageError::InvalidQuery("malformed keyset cursor element")
  }
}

///|
fn encode_keyset_cursor(values : Array[@driver.SqlValue]) -> String {
  @text.json_text(Json::array(values.map(encode_keyset_cursor_value)))
}

///|
fn decode_keyset_cursor(
  raw : String,
  expected_len : Int32,
) -> Array[@driver.SqlValue] raise StorageError {
  let parsed = @text.parse_json(raw) catch {
    _ => raise StorageError::InvalidQuery("malformed keyset cursor JSON")
  }
  match parsed {
    Array(items) => {
      if items.length() != expected_len {
        raise StorageError::InvalidQuery(
          "keyset cursor arity mismatch: expected " +
          expected_len.to_string() +
          ", got " +
          items.length().to_string(),
        )
      }
      let out : Array[@driver.SqlValue] = []
      for item in items {
        out.push(decode_keyset_cursor_value(item))
      }
      out
    }
    _ => raise StorageError::InvalidQuery("keyset cursor must be a JSON array")
  }
}

///|
fn effective_nulls_order(ob : OrderBy) -> NullsOrder {
  match ob.nulls {
    Some(n) => n
    None =>
      match ob.direction {
        SortDirection::Asc => NullsOrder::NullsLast
        SortDirection::Desc => NullsOrder::NullsFirst
      }
  }
}

///|
/// Builds the exact lexicographic keyset continuation predicate for `(order_by, cursor_values)`
/// preserving mixed `ASC`/`DESC`, `NULLS FIRST`/`NULLS LAST`, `Text` C-collation, and `Decimal` scaling.
fn ERStorage::compile_keyset_cursor_predicate(
  self : ERStorage,
  mapping : EntityMapping,
  effective_order : Array[OrderBy],
  cursor_vals : Array[@driver.SqlValue],
  root_alias : String,
  params : Array[@driver.SqlValue],
  next_alias : Int32,
) -> (String, Int32) raise StorageError {
  let branches : Array[String] = []
  let mut cur_a = next_alias
  for i = 0; i < effective_order.length(); i = i + 1 {
    let ob_i = effective_order[i]
    let val_i = cursor_vals[i]
    let nulls_i = effective_nulls_order(ob_i)
    if val_i.is_null() && nulls_i == NullsOrder::NullsLast {
      // Nothing comes strictly after NULL when NULLS LAST.
      continue
    }
    let conjuncts : Array[String] = []
    for j = 0; j < i; j = j + 1 {
      let prop_j = effective_order[j].property
      let (expr_j, col_j, na_j) = match
        self.resolve_scalar_path(mapping, prop_j, root_alias, params, cur_a) {
        ResolvedScalarPath::DirectOrToOne(sql_expr~, col~, next_alias=n, ..) =>
          (sql_expr, col, n)
        ResolvedScalarPath::ToManyChain(..) =>
          raise StorageError::InvalidQuery(
            "Keyset order_by does not support to-many path '" + prop_j + "'",
          )
      }
      cur_a = na_j
      let val_j = cursor_vals[j]
      if val_j.is_null() {
        conjuncts.push("(" + expr_j + " IS NULL)")
      } else {
        params.push(self.encode_match_value_for_column(col_j, val_j))
        conjuncts.push(
          "(" + expr_j + " = " + self.dialect.placeholder(params.length()) + ")",
        )
      }
    }
    let prop_i = ob_i.property
    let (expr_i, col_i, na_i) = match
      self.resolve_scalar_path(mapping, prop_i, root_alias, params, cur_a) {
      ResolvedScalarPath::DirectOrToOne(sql_expr~, col~, next_alias=n, ..) =>
        (sql_expr, col, n)
      ResolvedScalarPath::ToManyChain(..) =>
        raise StorageError::InvalidQuery(
          "Keyset order_by does not support to-many path '" + prop_i + "'",
        )
    }
    cur_a = na_i
    let strict_after = if val_i.is_null() {
      // nulls_i == NullsFirst: any non-null value follows NULL
      "(" + expr_i + " IS NOT NULL)"
    } else {
      let cmp_op = match ob_i.direction {
        SortDirection::Asc => ">"
        SortDirection::Desc => "<"
      }
      params.push(self.encode_match_value_for_column(col_i, val_i))
      let cmp_sql = self.collated_order_expr(expr_i, col_i) +
        " " +
        cmp_op +
        " " +
        self.dialect.placeholder(params.length())
      match nulls_i {
        NullsOrder::NullsFirst => "(" + cmp_sql + ")"
        NullsOrder::NullsLast => "(" + cmp_sql + " OR " + expr_i + " IS NULL)"
      }
    }
    conjuncts.push(strict_after)
    branches.push("(" + conjuncts.join(" AND ") + ")")
  }
  if branches.length() == 0 {
    ("1 = 0", cur_a)
  } else {
    ("(" + branches.join(" OR ") + ")", cur_a)
  }
}

///|
async fn ERStorage::find_page_with_query_fn(
  self : ERStorage,
  run_query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow],
  entity_name : String,
  match_exp : MatchExp,
  query : AttributeQuery,
  order_by : Array[OrderBy],
  page : PageRequest,
  include_total : Bool,
  include_distance_as~ : String? = None,
  before_query~ : (async () -> Unit)? = None,
) -> PageResult raise StorageError {
  let (mapping, view_match_opt) = self.resolve_entity_target(entity_name)
  let effective_match = match view_match_opt {
    Some(vm) => MatchExp::And(vm, match_exp)
    None => match_exp
  }
  let (visible_props, rel_queries) : (Array[String], Array[RelationQuery]) = match
    query {
    AttributeQuery::All =>
      (expand_field_list(mapping, ["*"], "AttributeQuery"), [])
    AttributeQuery::Fields(fields) =>
      (expand_field_list(mapping, fields, "AttributeQuery::Fields"), [])
    AttributeQuery::Tree(fields~, relations~) =>
      (
        expand_field_list(mapping, fields, "AttributeQuery::Tree.fields"),
        relations,
      )
  }
  let internal_select_props : Array[String] = []
  for p in visible_props {
    internal_select_props.push(p)
  }
  if rel_queries.length() > 0 {
    append_unique_str(internal_select_props, "id")
    for rq in rel_queries {
      let endpoint = self.require_relation_endpoint(entity_name, rq.property)
      let (rel_mapping, _) = self.resolve_relation_target(
        endpoint.relation_name,
      )
      let (target_mapping, _) = self.resolve_entity_target(
        endpoint.target_entity,
      )
      let _ = expand_field_list(
        target_mapping,
        rq.fields,
        "RelationQuery.fields(" + rq.property + ")",
      )
      let dummy_params : Array[@driver.SqlValue] = []
      let _ = self.compile_match_exp_with_alias(
        target_mapping,
        rq.match_exp,
        "t0",
        dummy_params,
        1,
      )
      self.validate_modifier(target_mapping, rq.modifier)
      if rq.child_indices.length() > 0 {
        let visiting : Map[Int32, Bool] = Map([])
        let _ = self.validate_nested_query_tree(
          endpoint.target_entity,
          rq.sub_nodes,
          rq.child_indices,
          visiting,
        )
      }
      match rel_mapping.layout {
        RelationLayout::InlineForeignKey(fk_property~, ..) =>
          if is_fk_on_outer(rel_mapping, endpoint.direction) {
            append_unique_str(internal_select_props, fk_property)
          }
        RelationLayout::JoinTable(..) => ()
      }
    }
  }

  let root_alias = "t0"
  match page {
    PageRequest::Offset(limit~, offset~) => {
      if limit < 0 || offset < 0 {
        raise StorageError::InvalidQuery(
          "PageRequest::Offset limit and offset must be non-negative",
        )
      }
      if limit == 0 && include_total {
        // Validate include_distance_as and order_by upfront before short-circuiting to pure SQL COUNT(*)
        let dummy_params : Array[@driver.SqlValue] = []
        match include_distance_as {
          Some(alias_name) => {
            let _ = self.compile_distance_select_projection(
              mapping, order_by, alias_name, root_alias, dummy_params, 1,
            )
          }
          None => ()
        }
        let _ = self.compile_order_by_sql(
          mapping, order_by, root_alias, dummy_params, 1,
        )
        let tot = self.count_with_query_fn(run_query, entity_name, match_exp)
        return {
          items: [],
          total_count: Some(tot),
          next_cursor: None,
          has_more: offset.to_int64() < tot,
        }
      }
      let params : Array[@driver.SqlValue] = []
      let selected_cols : Array[String] = []
      for prop_name in internal_select_props {
        let col = require_column(mapping, prop_name)
        selected_cols.push(
          self.qualified_col(root_alias, col.column_name) +
          " AS " +
          self.dialect.quote_identifier(col.property_name),
        )
      }
      let mut cur_alias = 1
      let dist_col_idx : Int32? = match include_distance_as {
        Some(alias_name) => {
          let idx = selected_cols.length()
          let (dist_col_sql, na) = self.compile_distance_select_projection(
            mapping, order_by, alias_name, root_alias, params, cur_alias,
          )
          selected_cols.push(dist_col_sql)
          cur_alias = na
          Some(idx)
        }
        None => None
      }
      let total_col_idx = selected_cols.length()
      if include_total {
        selected_cols.push(
          "COUNT(*) OVER() AS " +
          self.dialect.quote_identifier("__axiom_total_count"),
        )
      }
      let (where_sql, after_where_alias) = self.compile_match_exp_with_alias(
        mapping, effective_match, root_alias, params, cur_alias,
      )
      let (order_sql, _) = self.compile_order_by_sql(
        mapping, order_by, root_alias, params, after_where_alias,
      )
      let fetch_limit = if include_total { limit } else { limit + 1 }
      let limit_offset_sql = self.compile_limit_offset_sql(
        Some(fetch_limit),
        Some(offset),
      )
      let sql = "SELECT " +
        selected_cols.join(", ") +
        " FROM " +
        self.dialect.quote_identifier(mapping.table_name) +
        " AS " +
        self.dialect.quote_identifier(root_alias) +
        " WHERE " +
        where_sql +
        order_sql +
        limit_offset_sql
      validate_compiled_sql(self.dialect, sql, params)
      match before_query {
        Some(f) => f() catch { err => raise lift_driver_or_storage_error(err) }
        None => ()
      }
      let rows = self.checked_run_query(run_query, sql, params)
      let total_count : Int64? = if !include_total {
        None
      } else if rows.length() > 0 {
        Some(
          parse_int64_from_sql_value(
            rows[0].values[total_col_idx],
            "find_page COUNT(*) OVER()",
          ),
        )
      } else if offset == 0 && limit > 0 {
        Some(0L)
      } else {
        Some(self.count_with_query_fn(run_query, entity_name, match_exp))
      }
      let take_len = if rows.length() > limit { limit } else { rows.length() }
      let has_more = match total_count {
        Some(tot) => offset.to_int64() + take_len.to_int64() < tot
        None => rows.length() > limit
      }
      let parent_internals : Array[Map[String, @driver.SqlValue]] = []
      let items : Array[Record] = []
      for i = 0; i < take_len; i = i + 1 {
        let row = rows[i]
        let fields : Map[String, @driver.SqlValue] = Map([])
        for c = 0; c < internal_select_props.length(); c = c + 1 {
          let prop_name = internal_select_props[c]
          let raw = row.values[c]
          let decoded = match mapping.column_by_property.get(prop_name) {
            Some(col) => self.decode_value_for_column(col, raw)
            None => raw
          }
          fields.set(prop_name, decoded)
        }
        parent_internals.push(fields)
        let visible = extract_visible_fields(fields, visible_props)
        match (include_distance_as, dist_col_idx) {
          (Some(alias_name), Some(didx)) => {
            let raw_dist = if didx < row.values.length() {
              row.values[didx]
            } else {
              @driver.SqlValue::Null
            }
            visible.set(alias_name, decode_virtual_distance_value(raw_dist))
          }
          _ => ()
        }
        items.push(Record::new(fields=visible))
      }
      for rq in rel_queries {
        self.hydrate_relation(
          run_query, entity_name, parent_internals, items, rq,
        )
      }
      { items, total_count, next_cursor: None, has_more, }
    }
    PageRequest::Keyset(limit~, cursor~) => {
      if limit <= 0 {
        raise StorageError::InvalidQuery(
          "PageRequest::Keyset limit must be positive",
        )
      }
      let effective_order : Array[OrderBy] = []
      for ob in order_by {
        match ob.expr {
          OrderByExpr::Property(_) => effective_order.push(ob)
          OrderByExpr::Distance(..) =>
            raise StorageError::InvalidQuery(
              "PageRequest::Keyset does not support OrderByExpr::Distance",
            )
        }
      }
      if include_distance_as is Some(_) {
        raise StorageError::InvalidQuery(
          "PageRequest::Keyset does not support include_distance_as",
        )
      }
      let needs_id_tie = effective_order.length() == 0 ||
        effective_order[effective_order.length() - 1].property != "id"
      if needs_id_tie {
        effective_order.push(OrderBy::asc("id"))
      }

      let cursor_vals_opt : Array[@driver.SqlValue]? = match cursor {
        Some(c) if c.length() > 0 =>
          Some(decode_keyset_cursor(c, effective_order.length()))
        _ => None
      }

      let params : Array[@driver.SqlValue] = []
      let selected_cols : Array[String] = []
      for prop_name in internal_select_props {
        let col = require_column(mapping, prop_name)
        selected_cols.push(
          self.qualified_col(root_alias, col.column_name) +
          " AS " +
          self.dialect.quote_identifier(col.property_name),
        )
      }
      let mut cur_a = 1
      let cursor_key_cols : Array[(Int32, ColumnMapping)] = []
      let ck_start_idx = internal_select_props.length()
      for k = 0; k < effective_order.length(); k = k + 1 {
        let prop_k = effective_order[k].property
        let (expr_k, col_k, na_k) = match
          self.resolve_scalar_path(mapping, prop_k, root_alias, params, cur_a) {
          ResolvedScalarPath::DirectOrToOne(sql_expr~, col~, next_alias=n, ..) =>
            (sql_expr, col, n)
          ResolvedScalarPath::ToManyChain(..) =>
            raise StorageError::InvalidQuery(
              "PageRequest::Keyset order_by does not support to-many path '" +
              prop_k +
              "'",
            )
        }
        cur_a = na_k
        selected_cols.push(
          expr_k +
          " AS " +
          self.dialect.quote_identifier("__axiom_ck_" + k.to_string()),
        )
        cursor_key_cols.push((ck_start_idx + k, col_k))
      }
      let use_window_total = include_total && cursor_vals_opt is None
      let total_col_idx = ck_start_idx + effective_order.length()
      if use_window_total {
        selected_cols.push(
          "COUNT(*) OVER() AS " +
          self.dialect.quote_identifier("__axiom_total_count"),
        )
      }
      let (base_where, after_base_alias) = self.compile_match_exp_with_alias(
        mapping, effective_match, root_alias, params, cur_a,
      )
      cur_a = after_base_alias
      let where_sql = match cursor_vals_opt {
        Some(cvals) => {
          let (cur_pred, na_cur) = self.compile_keyset_cursor_predicate(
            mapping, effective_order, cvals, root_alias, params, cur_a,
          )
          cur_a = na_cur
          "(" + base_where + ") AND (" + cur_pred + ")"
        }
        None => base_where
      }
      let (order_sql, _) = self.compile_order_by_sql(
        mapping, effective_order, root_alias, params, cur_a,
      )
      let limit_offset_sql = self.compile_limit_offset_sql(
        Some(limit + 1),
        None,
      )
      let sql = "SELECT " +
        selected_cols.join(", ") +
        " FROM " +
        self.dialect.quote_identifier(mapping.table_name) +
        " AS " +
        self.dialect.quote_identifier(root_alias) +
        " WHERE " +
        where_sql +
        order_sql +
        limit_offset_sql
      validate_compiled_sql(self.dialect, sql, params)
      match before_query {
        Some(f) => f() catch { err => raise lift_driver_or_storage_error(err) }
        None => ()
      }
      let rows = self.checked_run_query(run_query, sql, params)
      let total_count : Int64? = if !include_total {
        None
      } else if use_window_total {
        if rows.length() > 0 {
          Some(
            parse_int64_from_sql_value(
              rows[0].values[total_col_idx],
              "find_page keyset COUNT(*) OVER()",
            ),
          )
        } else {
          Some(0L)
        }
      } else {
        Some(self.count_with_query_fn(run_query, entity_name, match_exp))
      }
      let has_more = rows.length() > limit
      let take_len = if has_more { limit } else { rows.length() }
      let parent_internals : Array[Map[String, @driver.SqlValue]] = []
      let items : Array[Record] = []
      for i = 0; i < take_len; i = i + 1 {
        let row = rows[i]
        let fields : Map[String, @driver.SqlValue] = Map([])
        for c = 0; c < internal_select_props.length(); c = c + 1 {
          let prop_name = internal_select_props[c]
          let raw = row.values[c]
          let decoded = match mapping.column_by_property.get(prop_name) {
            Some(col) => self.decode_value_for_column(col, raw)
            None => raw
          }
          fields.set(prop_name, decoded)
        }
        parent_internals.push(fields)
        items.push(
          Record::new(fields=extract_visible_fields(fields, visible_props)),
        )
      }
      for rq in rel_queries {
        self.hydrate_relation(
          run_query, entity_name, parent_internals, items, rq,
        )
      }
      let next_cursor : String? = if has_more && take_len > 0 {
        let last_row = rows[take_len - 1]
        let ck_vals : Array[@driver.SqlValue] = []
        for ck in cursor_key_cols {
          let (idx, col) = ck
          let raw = last_row.values[idx]
          ck_vals.push(self.decode_value_for_column(col, raw))
        }
        Some(encode_keyset_cursor(ck_vals))
      } else {
        None
      }
      { items, total_count, next_cursor, has_more, }
    }
  }
}

///|
/// Executes paginated SQL queries (`Offset` or `Keyset` cursor) inside an active transaction,
/// optionally returning `total_count` in a single SQL query via `COUNT(*) OVER()`,
/// projecting virtual vector distances (`include_distance_as`), and enabling PostgreSQL
/// `HnswIterativeScan` (`SET LOCAL hnsw.iterative_scan`).
pub async fn ERStorage::find_page_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  match_exp~ : MatchExp = MatchExp::All,
  query~ : AttributeQuery = AttributeQuery::All,
  order_by~ : Array[OrderBy] = [],
  page~ : PageRequest,
  include_total~ : Bool = false,
  include_distance_as~ : String? = None,
  iterative_scan~ : HnswIterativeScan? = None,
) -> PageResult raise StorageError {
  let match_exp = match_exp.detached()
  let query = query.detached()
  let order_by = order_by.map(OrderBy::detached)
  self.find_page_with_query_fn(
    async fn(sql, params) { tx.query(sql, params) },
    entity_name,
    match_exp,
    query,
    order_by,
    page,
    include_total,
    include_distance_as~,
    before_query=match (self.dialect, iterative_scan) {
      (@driver.Dialect::Postgres, Some(mode)) =>
        Some(async fn() {
          let _ = tx.execute(hnsw_iterative_scan_sql(mode), []) catch {
            err => raise StorageError::Driver(err)
          }
        })
      _ => None
    },
  ) catch {
    err => raise sanitize_storage_error(err, [])
  }
}

///|
/// Executes paginated SQL queries (`Offset` or `Keyset` cursor) directly on `driver`,
/// optionally returning `total_count` in a single SQL query via `COUNT(*) OVER()`,
/// projecting virtual vector distances (`include_distance_as`), and enabling PostgreSQL
/// `HnswIterativeScan` (automatically wrapped in a short transaction on PostgreSQL so
/// `SET LOCAL` does not leak across pooled connections).
pub async fn ERStorage::find_page(
  self : ERStorage,
  driver : &@driver.DatabaseDriver,
  entity_name : String,
  match_exp~ : MatchExp = MatchExp::All,
  query~ : AttributeQuery = AttributeQuery::All,
  order_by~ : Array[OrderBy] = [],
  page~ : PageRequest,
  include_total~ : Bool = false,
  include_distance_as~ : String? = None,
  iterative_scan~ : HnswIterativeScan? = None,
) -> PageResult raise StorageError {
  let match_exp = match_exp.detached()
  let query = query.detached()
  let order_by = order_by.map(OrderBy::detached)
  match (self.dialect, iterative_scan) {
    (@driver.Dialect::Postgres, Some(_)) =>
      @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
        self.find_page_in_tx(
          tx,
          entity_name,
          match_exp~,
          query~,
          order_by~,
          page~,
          include_total~,
          include_distance_as~,
          iterative_scan~,
        )
      }) catch {
        err => raise lift_driver_or_storage_error(err)
      }
    _ =>
      self.find_page_with_query_fn(
        async fn(sql, params) { driver.query(sql, params) },
        entity_name,
        match_exp,
        query,
        order_by,
        page,
        include_total,
        include_distance_as~,
      ) catch {
        err => raise sanitize_storage_error(err, [])
      }
  }
}

///|
fn ERStorage::compile_cap_window_subquery(
  self : ERStorage,
  mapping : EntityMapping,
  view_match_opt : MatchExp?,
  partition_by : Array[String],
  retain_latest : Int32,
  order_by : Array[String],
  params : Array[@driver.SqlValue],
) -> String raise StorageError {
  if retain_latest < 0 {
    raise StorageError::InvalidQuery(
      "EntityRetention::Cap retain_latest must be non-negative on " +
      mapping.entity_name,
    )
  }
  let inner_alias = "t0"
  let part_cols : Array[String] = []
  for prop in partition_by {
    let col = require_column(mapping, prop)
    part_cols.push(self.qualified_col(inner_alias, col.column_name))
  }
  let order_cols : Array[String] = []
  for prop in order_by {
    let col = require_column(mapping, prop)
    let expr = self.collated_order_expr(
      self.qualified_col(inner_alias, col.column_name),
      col,
    )
    order_cols.push(expr + " DESC NULLS LAST")
  }
  // Deterministic tie-breaker matching retention semantics: keep higher IDs on tie.
  order_cols.push(self.collated_id_expr(inner_alias) + " DESC")

  let part_sql = if part_cols.length() > 0 {
    "PARTITION BY " + part_cols.join(", ") + " "
  } else {
    ""
  }
  let where_sql = match view_match_opt {
    Some(vm) => {
      let (w, _) = self.compile_match_exp_with_alias(
        mapping, vm, inner_alias, params, 1,
      )
      " WHERE " + w
    }
    None => ""
  }
  let qid = self.dialect.quote_identifier("__id")
  let qrn = self.dialect.quote_identifier("__rn")
  let qcap = self.dialect.quote_identifier("__cap")
  params.push(@driver.SqlValue::Int(retain_latest.to_int64()))
  let p_cap = self.dialect.placeholder(params.length())
  "(SELECT " +
  self.qualified_col(inner_alias, "id") +
  " AS " +
  qid +
  ", ROW_NUMBER() OVER (" +
  part_sql +
  "ORDER BY " +
  order_cols.join(", ") +
  ") AS " +
  qrn +
  " FROM " +
  self.dialect.quote_identifier(mapping.table_name) +
  " AS " +
  self.dialect.quote_identifier(inner_alias) +
  where_sql +
  ") AS " +
  qcap +
  " WHERE " +
  qcap +
  "." +
  qrn +
  " > " +
  p_cap
}

///|
/// Executes a single SQL `ROW_NUMBER() OVER (...)` window `DELETE` for `EntityRetention::Cap`
/// (zero `SELECT` round-trips) when the entity has no downstream `Delete` subscribers or cascades.
pub async fn ERStorage::delete_beyond_cap_window_in_tx(
  self : ERStorage,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  entity_name : String,
  partition_by : Array[String],
  retain_latest : Int32,
  order_by : Array[String],
) -> Int32 raise StorageError {
  let (mapping, view_match_opt) = self.resolve_entity_target(entity_name)
  let params : Array[@driver.SqlValue] = []
  let cap_from_where = self.compile_cap_window_subquery(
    mapping, view_match_opt, partition_by, retain_latest, order_by, params,
  )
  let qid = self.dialect.quote_identifier("__id")
  let sql = "DELETE FROM " +
    self.dialect.quote_identifier(mapping.table_name) +
    " WHERE " +
    self.dialect.quote_identifier("id") +
    " IN (SELECT " +
    qid +
    " FROM " +
    cap_from_where +
    ")"
  validate_compiled_sql(self.dialect, sql, params)
  let res = tx.execute(sql, params) catch {
    err => raise StorageError::Driver(err)
  }
  res.rows_affected.to_int()
}

///|
/// Queries ONLY the excess record IDs (`ROW_NUMBER() > retain_latest`) via a SQL window function
/// for `EntityRetention::Cap` when downstream `Delete` subscribers require `delete_in_tx` +
/// `Scheduler::propagate` (zero full-table in-memory fetch or sorting).
pub async fn ERStorage::find_beyond_cap_ids_in_tx(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  partition_by : Array[String],
  retain_latest : Int32,
  order_by : Array[String],
  limit~ : Int32? = None,
) -> Array[String] raise StorageError {
  self.find_beyond_cap_ids_in_tx_internal(
    tx, entity_name, partition_by, retain_latest, order_by, limit,
  ) catch {
    err => raise sanitize_storage_error(err, [])
  }
}

///|
async fn ERStorage::find_beyond_cap_ids_in_tx_internal(
  self : ERStorage,
  tx : &@driver.TransactionConn,
  entity_name : String,
  partition_by : Array[String],
  retain_latest : Int32,
  order_by : Array[String],
  limit : Int32?,
) -> Array[String] raise StorageError {
  let (mapping, view_match_opt) = self.resolve_entity_target(entity_name)
  let params : Array[@driver.SqlValue] = []
  let cap_from_where = self.compile_cap_window_subquery(
    mapping, view_match_opt, partition_by, retain_latest, order_by, params,
  )
  let qid = self.dialect.quote_identifier("__id")
  let qrn = self.dialect.quote_identifier("__rn")
  let qcap = self.dialect.quote_identifier("__cap")
  let id_order_expr = if self.dialect == @driver.Dialect::Postgres {
    qcap + "." + qid + " COLLATE \"C\""
  } else {
    qcap + "." + qid
  }
  let limit_sql = self.compile_limit_offset_sql(limit, None)
  let sql = "SELECT " +
    qcap +
    "." +
    qid +
    " FROM " +
    cap_from_where +
    " ORDER BY " +
    qcap +
    "." +
    qrn +
    " DESC, " +
    id_order_expr +
    " ASC" +
    limit_sql
  let rows = self.checked_query_tx(tx, sql, params)
  let out : Array[String] = []
  for row in rows {
    if row.values.length() > 0 {
      match row.values[0] {
        @driver.SqlValue::Text(s) => out.push(s)
        @driver.SqlValue::Int(i) => out.push(i.to_string())
        _ => ()
      }
    }
  }
  out
}
