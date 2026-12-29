///|
/// Encodes an array of nullable `String?` values as a PostgreSQL `text[]` literal.
fn encode_pg_opt_text_array(vals : Array[String?]) -> String {
  let buf = StringBuilder()
  buf.write_char('{')
  for i = 0; i < vals.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    match vals[i] {
      None => buf.write_string("NULL")
      Some(s) => buf.write_string(pg_escape_array_elem(s))
    }
  }
  buf.write_char('}')
  buf.to_string()
}

///|
/// Encodes an array of nullable `Int64?` values as a PostgreSQL `bigint[]` literal.
fn encode_pg_opt_int64_array(vals : Array[Int64?]) -> String {
  let buf = StringBuilder()
  buf.write_char('{')
  for i = 0; i < vals.length(); i = i + 1 {
    if i > 0 {
      buf.write_char(',')
    }
    match vals[i] {
      None => buf.write_string("NULL")
      Some(n) => buf.write_string(n.to_string())
    }
  }
  buf.write_char('}')
  buf.to_string()
}

///|
fn parse_outbox_status(s : String) -> OutboxStatus {
  match s {
    "pending" => OutboxStatus::Pending
    "processing" => OutboxStatus::Processing
    "acked" => OutboxStatus::Acked
    "dead_letter" => OutboxStatus::DeadLetter
    _ => OutboxStatus::Pending
  }
}

///|
/// Converts a `SqlValue` into a canonical `@json.Json` value for outbox payload serialization.
/// Preserves exact 64-bit integer representations via `repr` and exact fixed-point decimals as strings.
fn sql_value_to_outbox_json(
  v : @driver.SqlValue,
  ty_opt : @ontology.ColumnValueType?,
) -> @json.Json {
  match v {
    @driver.SqlValue::Null => @json.Json::null()
    @driver.SqlValue::Text(s) =>
      match ty_opt {
        Some(@ontology.ColumnValueType::Json) =>
          @text.parse_json_strict(s) catch {
            _ => @json.Json::string(s)
          }
        _ => @json.Json::string(s)
      }
    @driver.SqlValue::Int(n) =>
      @json.Json::number(n.to_double(), repr=n.to_string())
    @driver.SqlValue::Bool(b) => @json.Json::boolean(b)
    @driver.SqlValue::Float(f) => @json.Json::number(f)
    @driver.SqlValue::Bytes(bs) => @json.Json::string(encode_bytes_pg_hex(bs))
    @driver.SqlValue::Decimal(_) =>
      match v.as_decimal_unscaled() {
        Some((u, sc)) =>
          @json.Json::string(decimal_unscaled_to_pg_string(u, sc))
        None => @json.Json::null()
      }
  }
}

///|
/// Strictly injective type-tagged JSON encoding for `OutboxDecl.dedup_key_cols` (`DEF-C33-04`).
/// Guarantees zero collisions across delimiter characters (e.g. `|` in `("x|y", "z")` vs `("x", "y|z")`),
/// `NULL` vs literal `"<NULL>"`, and distinct value types (exhaustive over all `SqlValue` constructors).
fn sql_value_to_dedup_json(
  v : @driver.SqlValue,
  ty_opt : @ontology.ColumnValueType?,
) -> @json.Json {
  match v {
    @driver.SqlValue::Null => @json.Json::null()
    @driver.SqlValue::Text(s) =>
      match ty_opt {
        Some(@ontology.ColumnValueType::Decimal(..)) =>
          @json.Json::array([@json.Json::string("d"), @json.Json::string(s)])
        _ => @json.Json::array([@json.Json::string("t"), @json.Json::string(s)])
      }
    @driver.SqlValue::Int(n) =>
      @json.Json::array([
        @json.Json::string("i"),
        @json.Json::string(n.to_string()),
      ])
    @driver.SqlValue::Bool(b) =>
      @json.Json::array([@json.Json::string("b"), @json.Json::boolean(b)])
    @driver.SqlValue::Float(f) =>
      @json.Json::array([
        @json.Json::string("f"),
        @json.Json::string(f.to_string()),
      ])
    @driver.SqlValue::Bytes(bs) =>
      @json.Json::array([
        @json.Json::string("y"),
        @json.Json::string(encode_bytes_pg_hex(bs)),
      ])
    @driver.SqlValue::Decimal(_) =>
      match v.as_decimal_unscaled() {
        Some((u, sc)) =>
          @json.Json::array([
            @json.Json::string("d"),
            @json.Json::string(decimal_unscaled_to_pg_string(u, sc)),
          ])
        None => @json.Json::null()
      }
  }
}

///|
/// Computes a deterministic timer `due_at_ms` from its declarative `TimerSchedule`
/// using `@calendar` TZif v2 for `CalendarDayCutover` (handling DST spring-forward gaps
/// and fall-back folds consistently).
pub fn compute_timer_due_at_ms(
  schedule : @ontology.TimerSchedule,
  source_ts_ms~ : Int64? = None,
  tz_col_val~ : String? = None,
  direct_due_ms~ : Int64? = None,
  fallback_timezone~ : String? = None,
) -> Int64? raise EngineError {
  match schedule {
    @ontology.TimerSchedule::DirectDueCol => direct_due_ms
    @ontology.TimerSchedule::DelayFromSource(delay_ms~, ..) =>
      match source_ts_ms {
        None => None
        Some(src) => Some(src + delay_ms)
      }
    @ontology.TimerSchedule::CalendarDayCutover(
      fixed_timezone~,
      timezone_col~,
      day_offset~,
      cutover_minute~,
      ..
    ) =>
      match source_ts_ms {
        None => None
        Some(src) => {
          let resolved_tz = match tz_col_val {
            Some(z) =>
              if z.length() > 0 {
                Some(z)
              } else {
                match fixed_timezone {
                  Some(fz) => Some(fz)
                  None => fallback_timezone
                }
              }
            None =>
              match fixed_timezone {
                Some(fz) => Some(fz)
                None => fallback_timezone
              }
          }
          let tz = match resolved_tz {
            Some(z) => z
            None => {
              let pname = timezone_col.unwrap_or("timezone")
              raise EngineError::InvalidParam(
                name=pname,
                reason="missing IANA timezone for CalendarDayCutover timer",
              )
            }
          }
          if !@calendar.is_valid_zone(tz) {
            let pname = timezone_col.unwrap_or("timezone")
            raise EngineError::InvalidParam(
              name=pname,
              reason="invalid IANA timezone '\{tz}'",
            )
          }
          let src_day = @calendar.epoch_day_at(src, tz) catch {
            @calendar.CalendarError(msg) =>
              raise EngineError::InvalidParam(name="source_ts", reason=msg)
          }
          let target_day = @calendar.add_days(src_day, day_offset) catch {
            @calendar.CalendarError(msg) =>
              raise EngineError::InvalidParam(name="day_offset", reason=msg)
          }
          let due_ms = @calendar.timestamp_ms_at(target_day, cutover_minute, tz) catch {
            @calendar.CalendarError(msg) =>
              raise EngineError::InvalidParam(name="cutover_minute", reason=msg)
          }
          Some(due_ms)
        }
      }
  }
}

///|
fn is_state_in_active_list(
  state_val : String?,
  active_states : ReadOnlyArray[String],
) -> Bool {
  if active_states.length() == 0 {
    return true
  }
  match state_val {
    None => false
    Some(st) => {
      for s in active_states {
        if s == st {
          return true
        }
      }
      false
    }
  }
}

///|
/// Exhaustively collects all host column names referenced by `Expr::TargetCol` on `host_entity`
/// inside an async `OutboxDecl.trigger_pred` / `ExternalProcessDecl.trigger_pred` (`F-08`).
fn collect_async_pred_host_cols(
  expr : @ontology.Expr,
  host_entity : String,
  push_col : (String) -> Unit,
) -> Unit {
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::Param(_)
    | @ontology.Expr::ArgField(_)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::TargetVersion
    | @ontology.Expr::CausePk
    | @ontology.Expr::CallerId
    | @ontology.Expr::NowMs
    | @ontology.Expr::CauseCol(..)
    | @ontology.Expr::JoinCol(..) => ()
    @ontology.Expr::TargetCol(entity~, col~) =>
      if entity == host_entity {
        push_col(col)
      }
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      collect_async_pred_host_cols(row_id_expr, host_entity, push_col)
    @ontology.Expr::Unary(_, inner) =>
      collect_async_pred_host_cols(inner, host_entity, push_col)
    @ontology.Expr::Binary(_, lhs, rhs) => {
      collect_async_pred_host_cols(lhs, host_entity, push_col)
      collect_async_pred_host_cols(rhs, host_entity, push_col)
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      collect_async_pred_host_cols(cond, host_entity, push_col)
      collect_async_pred_host_cols(then_expr, host_entity, push_col)
      collect_async_pred_host_cols(else_expr, host_entity, push_col)
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      collect_async_pred_host_cols(col_expr, host_entity, push_col)
      collect_async_pred_host_cols(fallback, host_entity, push_col)
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
      collect_async_pred_host_cols(lhs, host_entity, push_col)
      collect_async_pred_host_cols(rhs, host_entity, push_col)
    }
    @ontology.Expr::JsonObject(fields~) =>
      for kv in fields {
        collect_async_pred_host_cols(kv.1, host_entity, push_col)
      }
    @ontology.Expr::InParam(expr=inner, ..)
    | @ontology.Expr::NotInParam(expr=inner, ..) =>
      collect_async_pred_host_cols(inner, host_entity, push_col)
    @ontology.Expr::StartsWith(expr=inner, prefix~) => {
      collect_async_pred_host_cols(inner, host_entity, push_col)
      collect_async_pred_host_cols(prefix, host_entity, push_col)
    }
  }
}

///|
/// Returns the deduplicated, sorted list of pre-image watched columns declared on `entity`:
/// - Timer schedule trigger columns (`due_at_col` for `DirectDueCol`, `source_ts_col` for
///   `DelayFromSource`/`CalendarDayCutover`, and `timezone_col` when present)
/// - `OutboxDecl.trigger_pred` and `ExternalProcessDecl.trigger_pred` host columns (`F-08`)
/// Returns empty array for entities without timers or `trigger_pred` async ports (zero overhead).
fn timer_watch_cols_for_entity(
  engine : Engine,
  entity : String,
) -> Array[String] {
  let seen : Map[String, Bool] = Map([])
  let out : Array[String] = []
  fn push_col(c : String) -> Unit {
    if c.length() > 0 && c != "id" && !seen.contains(c) {
      seen[c] = true
      out.push(c)
    }
  }
  match engine.timers_by_ent.get(entity) {
    Some(tms) =>
      for tm in tms {
        match tm.schedule {
          @ontology.TimerSchedule::DirectDueCol => push_col(tm.due_at_col)
          @ontology.TimerSchedule::DelayFromSource(source_ts_col~, ..) =>
            push_col(source_ts_col)
          @ontology.TimerSchedule::CalendarDayCutover(
            source_ts_col~,
            timezone_col~,
            ..
          ) => {
            push_col(source_ts_col)
            match timezone_col {
              Some(tzc) => push_col(tzc)
              None => ()
            }
          }
        }
      }
    None => ()
  }
  match engine.outboxes_by_ent.get(entity) {
    Some(obs) =>
      for ob in obs {
        match ob.trigger_pred {
          Some(pred) => collect_async_pred_host_cols(pred, entity, push_col)
          None => ()
        }
      }
    None => ()
  }
  match engine.external_processes_by_ent.get(entity) {
    Some(eps) =>
      for ep in eps {
        match ep.trigger_pred {
          Some(pred) => collect_async_pred_host_cols(pred, entity, push_col)
          None => ()
        }
      }
    None => ()
  }
  if out.length() > 1 {
    out.sort_by(String::lexical_compare)
  }
  out
}

///|
/// Returns `(col_name, non_derived_col_index)` pairs for all non-derived timer schedule trigger
/// columns on `spec`, used by Mode C `SetUpdateWithChange` to project exact `OLD.<col>` values
/// without extra SQL statements (`DEF-C34-01`).
fn timer_non_derived_watch_col_idxs(
  engine : Engine,
  spec : @ontology.EntitySpec,
) -> Array[(String, Int32)] {
  let watch_cols = timer_watch_cols_for_entity(engine, spec.name())
  if watch_cols.length() == 0 {
    return []
  }
  let watch_set : Map[String, Bool] = Map([])
  for wc in watch_cols {
    watch_set[wc] = true
  }
  let non_derived = @sql_compiler.non_derived_columns(spec)
  let out : Array[(String, Int32)] = []
  for i = 0; i < non_derived.length(); i = i + 1 {
    if watch_set.contains(non_derived[i].name) {
      out.push((non_derived[i].name, i))
    }
  }
  out
}

///|
/// Capture-once recorder of a host row's exact pre-transaction state per `(entity, state_col, row_id)` (`R4-BLK-02`).
fn record_tx_initial_state(
  tx_initial_state : Map[(String, String, String), String?],
  entity : String,
  state_col : String,
  row_id : String,
  old_state : String?,
) -> Unit {
  if !tx_initial_state.contains((entity, state_col, row_id)) {
    tx_initial_state[(entity, state_col, row_id)] = old_state
  }
}

///|
/// Records a genuine state transition entry (`old_st != new_st`) for `(entity, state_col, row_id)` into both
/// `tx_entered_states` (for Outbox `trigger_on_enter_only`) and `tx_visited_states_by_row` (for
/// exact multi-layer active-state entry/re-entry detection in `apply_outboxes_and_timers_in_tx`).
fn record_tx_state_entry(
  tx_entered_states : Map[(String, String, String), Bool],
  tx_visited_states_by_row : Map[(String, String, String), Array[String?]],
  entity : String,
  state_col : String,
  row_id : String,
  new_state : String?,
) -> Unit {
  match new_state {
    Some(ns) =>
      if ns.length() > 0 {
        tx_entered_states[(entity, ns, row_id)] = true
      }
    None => ()
  }
  match tx_visited_states_by_row.get((entity, state_col, row_id)) {
    Some(arr) => arr.push(new_state)
    None => tx_visited_states_by_row[(entity, state_col, row_id)] = [new_state]
  }
}

///|
/// Capture-once recorder of a row column's exact pre-transaction `@driver.SqlValue` (`DEF-C34-01`).
fn record_tx_initial_col_val(
  tx_initial_col_vals : Map[(String, String, String), @driver.SqlValue],
  entity : String,
  row_id : String,
  col_name : String,
  old_val : @driver.SqlValue,
) -> Unit {
  let key = (entity, row_id, col_name)
  if !tx_initial_col_vals.contains(key) {
    tx_initial_col_vals[key] = old_val
  }
}

///|
/// Parses a PostgreSQL `numeric::text` string (e.g. `"-12.34"`, `"100.00"`, `"0"`) into an exact
/// `@driver.SqlValue::Decimal` preserving scale and arbitrary precision.
fn parse_pg_decimal_text(s : String) -> @driver.SqlValue {
  let trimmed = s.trim().to_owned()
  if trimmed.length() == 0 {
    return @driver.SqlValue::Text(s)
  }
  let mut neg = false
  let mut start = 0
  if trimmed.code_unit_at(0) == '-' {
    neg = true
    start = 1
  } else if trimmed.code_unit_at(0) == '+' {
    start = 1
  }
  let digits = StringBuilder()
  if neg {
    digits.write_char('-')
  }
  let mut seen_dot = false
  let mut scale : Int32 = 0
  let mut has_digit = false
  for i = start; i < trimmed.length(); i = i + 1 {
    let cu = trimmed.code_unit_at(i).to_int()
    if cu == 0x2E && !seen_dot {
      seen_dot = true
    } else if cu >= 0x30 && cu <= 0x39 {
      has_digit = true
      digits.write_char(Int32::unsafe_to_char(cu))
      if seen_dot {
        scale = scale + 1
      }
    } else {
      return @driver.SqlValue::Text(s)
    }
  }
  if !has_digit {
    return @driver.SqlValue::Text(s)
  }
  @driver.SqlValue::decimal_from_unscaled(
    parse_decimal_bigint(digits.to_string()),
    scale~,
  )
}

///|
/// Parses a PostgreSQL `bytea::text` hex string (`"\\x<even-hex>"`) back into `@driver.SqlValue::Bytes`.
fn parse_pg_bytea_hex_text(s : String) -> @driver.SqlValue {
  if s.length() >= 2 && s.code_unit_at(0) == '\\' && s.code_unit_at(1) == 'x' {
    let hex_len = s.length() - 2
    if hex_len % 2 == 0 {
      let arr : Array[Byte] = Array::make(hex_len / 2, b'\x00')
      for i = 0; i < hex_len; i = i + 2 {
        match
          (
            hex_nibble_decode(s.code_unit_at(2 + i)),
            hex_nibble_decode(s.code_unit_at(2 + i + 1)),
          ) {
          (Some(hi), Some(lo)) => arr[i / 2] = ((hi << 4) | lo).to_byte()
          _ => return @driver.SqlValue::Text(s)
        }
      }
      return @driver.SqlValue::Bytes(Bytes::from_array(arr))
    }
  }
  @driver.SqlValue::Text(s)
}

///|
/// Converts a PostgreSQL `OLD."col"::text` value back to its typed `@driver.SqlValue`
/// preserving exact 64-bit `Int64`, `Bool`, `Decimal`, and `Bytes` representations and
/// distinguishing SQL `NULL` from `""`.
fn parse_old_text_sql_value(
  raw : @driver.SqlValue,
  col_type : @ontology.ColumnValueType?,
) -> @driver.SqlValue {
  match raw {
    @driver.SqlValue::Null => @driver.SqlValue::Null
    @driver.SqlValue::Text(s) =>
      match col_type {
        Some(@ontology.ColumnValueType::Int64)
        | Some(@ontology.ColumnValueType::TimestampMs) =>
          @driver.SqlValue::Int(parse_int64_simple(s))
        Some(@ontology.ColumnValueType::Bool) =>
          @driver.SqlValue::Bool(s == "true" || s == "t" || s == "TRUE")
        Some(@ontology.ColumnValueType::Decimal(..)) => parse_pg_decimal_text(s)
        Some(@ontology.ColumnValueType::Bytes) => parse_pg_bytea_hex_text(s)
        _ => @driver.SqlValue::Text(s)
      }
    other => other
  }
}

///|
/// Evaluates a compiled pure host-row scalar expression directly against a materialized row map
/// (reading both base and derived host columns directly without recomputing child tables),
/// matching PostgreSQL 18 3VL semantics for `OutboxDecl`/`ExternalProcessDecl` `trigger_pred` (`F-08`).
fn eval_host_row_expr(
  rid : String,
  row : Map[String, @driver.SqlValue],
  expr : @ontology.Expr,
) -> @driver.SqlValue {
  match expr {
    @ontology.Expr::LitInt(n) => @driver.SqlValue::Int(n)
    @ontology.Expr::LitDecimal(unscaled~, scale~) =>
      @driver.SqlValue::decimal_from_unscaled(
        parse_decimal_bigint(unscaled),
        scale~,
      )
    @ontology.Expr::LitString(s) => @driver.SqlValue::Text(s)
    @ontology.Expr::LitBool(b) => @driver.SqlValue::Bool(b)
    @ontology.Expr::LitNull => @driver.SqlValue::Null
    @ontology.Expr::TargetPk => @driver.SqlValue::Text(rid)
    @ontology.Expr::TargetCol(col~, ..) =>
      if col == "id" {
        row.get("id").unwrap_or(@driver.SqlValue::Text(rid))
      } else {
        row.get(col).unwrap_or(@driver.SqlValue::Null)
      }
    @ontology.Expr::Unary(op, inner) =>
      eval_unary_op(op, eval_host_row_expr(rid, row, inner))
    @ontology.Expr::Binary(op, lhs, rhs) =>
      match op {
        @ontology.BinaryOp::And => {
          let lv = eval_host_row_expr(rid, row, lhs)
          match sql_value_as_bool(lv) {
            Some(false) => @driver.SqlValue::Bool(false)
            Some(true) =>
              match sql_value_as_bool(eval_host_row_expr(rid, row, rhs)) {
                Some(b) => @driver.SqlValue::Bool(b)
                None => @driver.SqlValue::Null
              }
            None =>
              match sql_value_as_bool(eval_host_row_expr(rid, row, rhs)) {
                Some(false) => @driver.SqlValue::Bool(false)
                _ => @driver.SqlValue::Null
              }
          }
        }
        @ontology.BinaryOp::Or => {
          let lv = eval_host_row_expr(rid, row, lhs)
          match sql_value_as_bool(lv) {
            Some(true) => @driver.SqlValue::Bool(true)
            Some(false) =>
              match sql_value_as_bool(eval_host_row_expr(rid, row, rhs)) {
                Some(b) => @driver.SqlValue::Bool(b)
                None => @driver.SqlValue::Null
              }
            None =>
              match sql_value_as_bool(eval_host_row_expr(rid, row, rhs)) {
                Some(true) => @driver.SqlValue::Bool(true)
                _ => @driver.SqlValue::Null
              }
          }
        }
        @ontology.BinaryOp::Coalesce => {
          let lv = eval_host_row_expr(rid, row, lhs)
          if !lv.is_null() {
            lv
          } else {
            eval_host_row_expr(rid, row, rhs)
          }
        }
        _ =>
          eval_binary_op(
            op,
            eval_host_row_expr(rid, row, lhs),
            eval_host_row_expr(rid, row, rhs),
          )
      }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      if sql_value_as_bool(eval_host_row_expr(rid, row, cond)) == Some(true) {
        eval_host_row_expr(rid, row, then_expr)
      } else {
        eval_host_row_expr(rid, row, else_expr)
      }
    @ontology.Expr::RoundDiv(lhs~, rhs~, rounding~, out_scale~) => {
      let lv = eval_host_row_expr(rid, row, lhs)
      let rv = eval_host_row_expr(rid, row, rhs)
      if lv.is_null() || rv.is_null() {
        @driver.SqlValue::Null
      } else {
        match (sql_value_as_decimal_pair(lv), sql_value_as_decimal_pair(rv)) {
          (Some((ua, sa)), Some((ub, sb))) =>
            decimal_div_exact(ua, sa, ub, sb, out_scale, rounding)
          _ => @driver.SqlValue::Null
        }
      }
    }
    @ontology.Expr::StartsWith(expr=inner, prefix~) => {
      let lv = eval_host_row_expr(rid, row, inner)
      let rv = eval_host_row_expr(rid, row, prefix)
      if lv.is_null() || rv.is_null() {
        @driver.SqlValue::Null
      } else {
        match (lv, rv) {
          (@driver.SqlValue::Text(s), @driver.SqlValue::Text(p)) =>
            @driver.SqlValue::Bool(s.has_prefix(p))
          _ => @driver.SqlValue::Null
        }
      }
    }
    @ontology.Expr::CauseCol(..)
    | @ontology.Expr::JoinCol(..)
    | @ontology.Expr::EntityCol(..)
    | @ontology.Expr::Param(_)
    | @ontology.Expr::ArgField(_)
    | @ontology.Expr::TargetVersion
    | @ontology.Expr::CausePk
    | @ontology.Expr::CallerId
    | @ontology.Expr::NowMs
    | @ontology.Expr::VisibleOr(..)
    | @ontology.Expr::JsonObject(..)
    | @ontology.Expr::InParam(..)
    | @ontology.Expr::NotInParam(..) => @driver.SqlValue::Null
  }
}

///|
fn eval_trigger_pred_on_row(
  rid : String,
  row : Map[String, @driver.SqlValue],
  pred : @ontology.Expr,
) -> Bool {
  eval_host_row_expr(rid, row, pred) == @driver.SqlValue::Bool(true)
}

///|
/// Reconstructs a non-born host row's exact transaction pre-image (`s0`) by overlaying captured
/// `tx_initial_state` and `tx_initial_col_vals` onto its post-transaction row map `rmap`.
fn build_pre_tx_row(
  rmap : Map[String, @driver.SqlValue],
  ent : String,
  rid : String,
  ent_state_cols : Array[String],
  pred_cols : Array[String],
  tx_initial_state : Map[(String, String, String), String?],
  tx_initial_col_vals : Map[(String, String, String), @driver.SqlValue],
) -> Map[String, @driver.SqlValue] {
  let pre : Map[String, @driver.SqlValue] = Map([])
  for k, v in rmap {
    pre[k] = v
  }
  for sc in ent_state_cols {
    match tx_initial_state.get((ent, sc, rid)) {
      Some(Some(st)) => pre[sc] = @driver.SqlValue::Text(st)
      Some(None) => pre[sc] = @driver.SqlValue::Null
      None => ()
    }
  }
  for pc in pred_cols {
    match tx_initial_col_vals.get((ent, rid, pc)) {
      Some(old_v) => pre[pc] = old_v
      None => ()
    }
  }
  pre
}

///|
/// Decodes a PostgreSQL `json_build_object(col, OLD."col"::text, ...)::text` payload using
/// `@text.parse_json_strict` and records each column's exact pre-transaction value (capture-once).
fn record_tx_initial_vals_from_json(
  engine : Engine,
  tx_initial_col_vals : Map[(String, String, String), @driver.SqlValue],
  entity : String,
  row_id : String,
  json_raw : @driver.SqlValue,
) -> Unit {
  match json_raw {
    @driver.SqlValue::Text(s) =>
      if s.length() > 0 {
        let parsed = @text.parse_json_strict(s) catch { _ => return }
        match parsed {
          @json.Json::Object(obj) =>
            for col_name, jv in obj {
              let cty = engine.col_types.get(
                @ontology.ColRef::new(entity, col_name),
              )
              let sv = match jv {
                @json.Json::Null => @driver.SqlValue::Null
                @json.Json::String(sv_str) =>
                  parse_old_text_sql_value(@driver.SqlValue::Text(sv_str), cty)
                _ => @driver.SqlValue::Null
              }
              record_tx_initial_col_val(
                tx_initial_col_vals, entity, row_id, col_name, sv,
              )
            }
          _ => ()
        }
      }
    _ => ()
  }
}

///|
/// Exact row-level SQL `IS DISTINCT FROM` value equality matching PostgreSQL semantics:
/// `NULL IS NOT DISTINCT FROM NULL`, `NULL IS DISTINCT FROM v`, and typed equality for values.
fn sql_values_distinct(
  a : @driver.SqlValue,
  b : @driver.SqlValue,
  col_type : @ontology.ColumnValueType?,
) -> Bool {
  match (a, b) {
    (@driver.SqlValue::Null, @driver.SqlValue::Null) => false
    (@driver.SqlValue::Null, _) | (_, @driver.SqlValue::Null) => true
    _ =>
      match col_type {
        Some(@ontology.ColumnValueType::Int64)
        | Some(@ontology.ColumnValueType::TimestampMs) =>
          sql_value_as_int64(a) != sql_value_as_int64(b)
        Some(@ontology.ColumnValueType::Bool) =>
          sql_value_as_bool(a) != sql_value_as_bool(b)
        Some(@ontology.ColumnValueType::Decimal(..)) =>
          sql_value_as_canonical_key_string(a, col_type) !=
          sql_value_as_canonical_key_string(b, col_type)
        _ => a != b
      }
  }
}

///|
/// Returns `true` iff `(entity, rid, col_name)` was touched in this transaction AND its final
/// value at transaction end is strictly `IS DISTINCT FROM` its captured pre-transaction value.
fn col_distinct_from_tx_initial(
  tx_initial_col_vals : Map[(String, String, String), @driver.SqlValue],
  entity : String,
  rid : String,
  col_name : String,
  final_val : @driver.SqlValue,
  col_type : @ontology.ColumnValueType?,
) -> Bool {
  match tx_initial_col_vals.get((entity, rid, col_name)) {
    None => false
    Some(init_val) => sql_values_distinct(init_val, final_val, col_type)
  }
}

///|
fn row_visited_any_inactive_state(
  visited : Array[String?],
  active_states : ReadOnlyArray[String],
) -> Bool {
  for st in visited {
    if !is_state_in_active_list(st, active_states) {
      return true
    }
  }
  false
}

///|
fn row_visited_any_active_state(
  visited : Array[String?],
  active_states : ReadOnlyArray[String],
) -> Bool {
  for st in visited {
    if is_state_in_active_list(st, active_states) {
      return true
    }
  }
  false
}

///|
/// Atomically updates column-fenced timers (`TimerRearmBatch`) and enqueues transactional
/// outbox messages (`OutboxEnqueueBatch`) inside the active business transaction `tx`.
/// Strictly `O(1)` SQL statements & bound parameter slots for `M in {1, 20, 1000}`:
/// - At most 1 batch `SELECT` per touched entity that declares outboxes or timers
/// - At most 1 `TimerRearmBatch` (`UNNEST`) per affected timer
/// - At most 1 `OutboxEnqueueBatch` (`UNNEST`) across all emitted outbox rows in the tx
async fn Engine::apply_outboxes_and_timers_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  interaction_name : String,
  now_ms : Int64,
  created_ids_by_ent : Map[String, Array[String]],
  touched_ids_by_ent : Map[String, Map[String, Bool]],
  deleted_ids_by_ent : Map[String, Map[String, Bool]],
  tx_initial_state : Map[(String, String, String), String?],
  tx_entered_states : Map[(String, String, String), Bool],
  tx_visited_states_by_row : Map[(String, String, String), Array[String?]],
  tx_initial_col_vals : Map[(String, String, String), @driver.SqlValue],
  fired_timer_disarmed : (String, String, String)?,
  skip_ep_arm~ : (String, String)? = None,
) -> Unit raise EngineError {
  if self.outboxes_by_ent.length() == 0 &&
    self.timers_by_ent.length() == 0 &&
    self.external_processes_by_ent.length() == 0 {
    return
  }

  // R3-B-01: Atomically terminate active `_ExternalProcessAttempt_` rows for any physically
  // deleted EP host rows inside the SAME transaction (via `idx__ExternalProcessAttempt__host_entity_id`,
  // `0 Seq Scan`, executed BEFORE arming any new attempts on same-tx recreated rows).
  if self.external_processes_by_ent.length() > 0 &&
    deleted_ids_by_ent.length() > 0 {
    let del_ep_ents : Array[String] = []
    for ent, dm in deleted_ids_by_ent {
      if dm.length() > 0 && self.external_processes_by_ent.contains(ent) {
        del_ep_ents.push(ent)
      }
    }
    del_ep_ents.sort_by(String::lexical_compare)
    for ent in del_ep_ents {
      let dm = deleted_ids_by_ent[ent]
      let del_ids : Array[String] = []
      for rid, _ in dm {
        del_ids.push(rid)
      }
      del_ids.sort_by(String::lexical_compare)
      let _ = tx.execute(
        "UPDATE \"_ExternalProcessAttempt_\" SET \"status\" = 'settled', \"settled_outcome\" = 'host_deleted', \"claim_lease_token\" = NULL, \"lease_owner\" = NULL, \"lease_until_ms\" = NULL, \"updated_at_ms\" = $3::bigint WHERE \"host_entity\" = $1::text AND \"host_id\" = ANY($2::text[]) AND \"status\" IN ('pending', 'processing', 'awaiting_reconciliation')",
        [
          @driver.SqlValue::Text(ent),
          @driver.SqlValue::Text(encode_pg_text_array(del_ids)),
          @driver.SqlValue::Int(now_ms),
        ],
      ) catch {
        err => raise map_tx_error(err, tx, during_commit=false)
      }
    }
  }

  // Collect deterministic sorted list of touched entities that own outboxes, timers, or external processes
  let relevant_ents : Array[String] = []
  for ent, _ in touched_ids_by_ent {
    if self.outboxes_by_ent.contains(ent) ||
      self.timers_by_ent.contains(ent) ||
      self.external_processes_by_ent.contains(ent) {
      relevant_ents.push(ent)
    }
  }
  if relevant_ents.length() == 0 {
    return
  }
  let ot_lock_ord : Map[String, Int32] = Map([])
  for pair in self.plan.table_write_graph().entity_lock_order {
    ot_lock_ord[pair.0] = pair.1
  }
  relevant_ents.sort_by(fn(a, b) {
    let oa = ot_lock_ord.get(a).unwrap_or(999999)
    let ob = ot_lock_ord.get(b).unwrap_or(999999)
    let c = oa.compare(ob)
    if c != 0 {
      c
    } else {
      a.lexical_compare(b)
    }
  })

  // Build fast lookup of born row IDs per entity
  let born_set_by_ent : Map[String, Map[String, Bool]] = Map([])
  for ent, arr in created_ids_by_ent {
    let m : Map[String, Bool] = Map([])
    for rid in arr {
      m[rid] = true
    }
    born_set_by_ent[ent] = m
  }

  // Accumulators for the single transaction-wide `OutboxEnqueueBatch`
  let ob_names : Array[String] = []
  let ob_topics : Array[String] = []
  let ob_src_ents : Array[String] = []
  let ob_src_rids : Array[String] = []
  let ob_event_kinds : Array[String] = []
  let ob_payload_jsons : Array[String] = []
  let ob_dedup_keys : Array[String?] = []
  let ob_subject_ids : Array[String?] = []
  let ob_max_attempts : Array[Int32] = []
  let ob_base_backoffs : Array[Int64] = []
  let ob_max_backoffs : Array[Int64] = []

  // Accumulators for the single transaction-wide `ExternalProcessEnqueueBatch`
  let ep_proc_names : Array[String] = []
  let ep_host_ents : Array[String] = []
  let ep_host_ids : Array[String] = []
  let ep_fences : Array[Int64] = []
  let ep_op_keys : Array[String] = []
  let ep_comp_kinds : Array[String?] = []
  let ep_src_procs : Array[String?] = []
  let ep_matched_fences : Array[Int64?] = []
  let ep_causal_roots : Array[String?] = []
  let ep_subject_ids : Array[String?] = []
  let ep_contracts : Array[String] = []
  let ep_payload_jsons : Array[String] = []
  let ep_max_attempts : Array[Int32] = []
  let ep_base_backoffs : Array[Int64] = []
  let ep_max_backoffs : Array[Int64] = []
  let ep_timeouts : Array[Int64] = []

  for ent in relevant_ents {
    let touched_map = touched_ids_by_ent.get(ent).unwrap_or(Map([]))
    let rids : Array[String] = []
    for rid, _ in touched_map {
      rids.push(rid)
    }
    if rids.length() == 0 {
      continue
    }
    rids.sort_by(String::lexical_compare)

    let ent_outboxes_all = self.outboxes_by_ent.get(ent).unwrap_or([])
    let ent_timers = self.timers_by_ent.get(ent).unwrap_or([])
    let ent_eps_all = self.external_processes_by_ent.get(ent).unwrap_or([])

    // `F-08` (`D-07.3`): Filter outboxes and external processes by `trigger_interactions`
    // before issuing any batched SELECT so non-matching interactions incur 0 SQL overhead.
    let ent_outboxes : Array[@ontology.OutboxDecl] = []
    for ob in ent_outboxes_all {
      if ob.trigger_interactions.length() == 0 ||
        ob.trigger_interactions.contains(interaction_name) {
        ent_outboxes.push(ob)
      }
    }
    let ent_eps : Array[@ontology.ExternalProcessDecl] = []
    for ep in ent_eps_all {
      if ep.trigger_interactions.length() == 0 ||
        ep.trigger_interactions.contains(interaction_name) {
        ent_eps.push(ep)
      }
    }
    if ent_outboxes.length() == 0 &&
      ent_timers.length() == 0 &&
      ent_eps.length() == 0 {
      continue
    }

    // Determine the exact minimal set of columns to read for this entity in 1 batched SELECT
    let col_seen : Map[String, Bool] = Map([("id", true)])
    let fetch_cols : Array[String] = ["id"]
    fn add_fetch_col(c : String) -> Unit {
      if c.length() > 0 && !col_seen.contains(c) {
        col_seen[c] = true
        fetch_cols.push(c)
      }
    }
    let ent_state_cols = self.entity_state_cols.get(ent).unwrap_or([])
    for sc in ent_state_cols {
      add_fetch_col(sc)
    }
    for tm in ent_timers {
      add_fetch_col(tm.due_at_col)
      match tm.schedule {
        @ontology.TimerSchedule::DirectDueCol => ()
        @ontology.TimerSchedule::DelayFromSource(source_ts_col~, ..) =>
          add_fetch_col(source_ts_col)
        @ontology.TimerSchedule::CalendarDayCutover(
          source_ts_col~,
          timezone_col~,
          ..
        ) => {
          add_fetch_col(source_ts_col)
          match timezone_col {
            Some(tzc) => add_fetch_col(tzc)
            None => ()
          }
        }
      }
    }
    for ob in ent_outboxes {
      for pc in ob.payload_cols {
        add_fetch_col(pc.col())
      }
      for dk in ob.dedup_key_cols {
        add_fetch_col(dk)
      }
      match ob.subject_id_col {
        Some(sc) => add_fetch_col(sc)
        None => ()
      }
      match ob.trigger_pred {
        Some(pred) => collect_async_pred_host_cols(pred, ent, add_fetch_col)
        None => ()
      }
    }
    for ep in ent_eps {
      for ic in ep.input_cols {
        add_fetch_col(ic.col())
      }
      match ep.causal_root_col {
        Some(rc) => add_fetch_col(rc)
        None => ()
      }
      match ep.subject_id_col {
        Some(sc) => add_fetch_col(sc)
        None => ()
      }
      match ep.trigger_pred {
        Some(pred) => collect_async_pred_host_cols(pred, ent, add_fetch_col)
        None => ()
      }
    }

    // 1 PK-indexed batched SELECT for all touched rows of `ent`
    let tbl = @sql_compiler.quote_pg_ident(ent)
    let sel_buf = StringBuilder()
    sel_buf.write_string("SELECT ")
    for i = 0; i < fetch_cols.length(); i = i + 1 {
      if i > 0 {
        sel_buf.write_string(", ")
      }
      sel_buf.write_string("t.")
      sel_buf.write_string(@sql_compiler.quote_pg_ident(fetch_cols[i]))
    }
    sel_buf.write_string(
      " FROM \{tbl} AS t WHERE t.\"id\" = ANY($1::text[]) ORDER BY t.\"id\" COLLATE \"C\" ASC",
    )
    let fetched = tx.query(sel_buf.to_string(), [
      @driver.SqlValue::Text(encode_pg_text_array(rids)),
    ]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }

    let row_maps : Array[(String, Map[String, @driver.SqlValue])] = []
    for r in fetched {
      let rmap : Map[String, @driver.SqlValue] = Map([])
      for i = 0; i < fetch_cols.length(); i = i + 1 {
        rmap[fetch_cols[i]] = r.get_at(i).unwrap_or(@driver.SqlValue::Null)
      }
      match rmap.get("id") {
        Some(@driver.SqlValue::Text(rid)) => row_maps.push((rid, rmap))
        _ => ()
      }
    }

    let born_set = born_set_by_ent.get(ent).unwrap_or(Map([]))

    // 1. Evaluate and apply per-timer arm / re-arm / disarm updates (`TimerRearmBatch`)
    for tm in ent_timers {
      let tm_state_col_opt = self.plan
        .compiled_timer(tm.name)
        .bind(fn(p) { p.state_col })
      let arm_ids : Array[String] = []
      let arm_dues : Array[Int64?] = []

      for entry in row_maps {
        let rid = entry.0
        let rmap = entry.1
        let is_born = born_set.contains(rid)
        let cur_state : String? = match tm_state_col_opt {
          Some(sc) =>
            match rmap.get(sc) {
              Some(@driver.SqlValue::Text(s)) => Some(s)
              _ => None
            }
          None => None
        }
        let cur_due : Int64? = match rmap.get(tm.due_at_col) {
          Some(v) => sql_value_as_int64(v)
          None => None
        }
        let in_active = is_state_in_active_list(cur_state, tm.active_states)
        let already_fenced = match fired_timer_disarmed {
          Some((fe, fid, ft)) => fe == ent && fid == rid && ft == tm.name
          None => false
        }
        let visited_states = match tm_state_col_opt {
          Some(sc) => tx_visited_states_by_row.get((ent, sc, rid)).unwrap_or([])
          None => []
        }
        let init_in_active = if tm.active_states.length() == 0 {
          !is_born
        } else if is_born {
          false
        } else {
          let init_st = match tm_state_col_opt {
            Some(sc) =>
              match tx_initial_state.get((ent, sc, rid)) {
                Some(s) => s
                None => cur_state
              }
            None => cur_state
          }
          is_state_in_active_list(init_st, tm.active_states)
        }
        // Exact multi-layer active-state entry/re-entry predicate (`DEF-C34-01`):
        // - When `active_states` is non-empty and row is not newly born:
        //   genuinely entered active_states iff initial tx state was outside `active_states`
        //   (covering `paused -> pending -> reminded` multi-layer cascades) OR the row visited
        //   an inactive state mid-transaction before re-entering (`active1 -> inactive -> active2`).
        // - Staying entirely inside `active_states` (`active1 -> active2` or unrelated edit)
        //   yields `freshly_entered_active = false` (zero spurious `_timer_gen` bump & zero resurrection).
        let freshly_entered_active = if tm.active_states.length() == 0 ||
          is_born {
          false
        } else {
          !init_in_active ||
          row_visited_any_inactive_state(visited_states, tm.active_states)
        }

        if in_active {
          match tm.schedule {
            @ontology.TimerSchedule::DirectDueCol => {
              let due_raw = rmap
                .get(tm.due_at_col)
                .unwrap_or(@driver.SqlValue::Null)
              let due_ty = self.col_types.get(
                @ontology.ColRef::new(ent, tm.due_at_col),
              )
              let due_changed = col_distinct_from_tx_initial(
                tx_initial_col_vals,
                ent,
                rid,
                tm.due_at_col,
                due_raw,
                due_ty,
              )
              let should_arm = if is_born {
                cur_due is Some(_)
              } else if already_fenced {
                cur_due is Some(_)
              } else if cur_due is None {
                due_changed
              } else {
                freshly_entered_active || due_changed
              }
              if should_arm {
                arm_ids.push(rid)
                arm_dues.push(cur_due)
              }
            }
            @ontology.TimerSchedule::DelayFromSource(source_ts_col~, ..) => {
              let src_raw = rmap
                .get(source_ts_col)
                .unwrap_or(@driver.SqlValue::Null)
              let src_val = sql_value_as_int64(src_raw)
              let expected_due = compute_timer_due_at_ms(
                tm.schedule,
                source_ts_ms=src_val,
                fallback_timezone=tm.timezone,
              )
              let src_ty = self.col_types.get(
                @ontology.ColRef::new(ent, source_ts_col),
              )
              let sched_changed = col_distinct_from_tx_initial(
                tx_initial_col_vals, ent, rid, source_ts_col, src_raw, src_ty,
              )
              let should_arm = if is_born {
                expected_due is Some(_)
              } else if already_fenced {
                (freshly_entered_active || sched_changed) &&
                expected_due is Some(_)
              } else if cur_due is None {
                (freshly_entered_active || sched_changed) &&
                expected_due is Some(_)
              } else {
                freshly_entered_active ||
                sched_changed ||
                expected_due != cur_due
              }
              if should_arm {
                arm_ids.push(rid)
                arm_dues.push(expected_due)
                rmap[tm.due_at_col] = match expected_due {
                  Some(d) => @driver.SqlValue::Int(d)
                  None => @driver.SqlValue::Null
                }
              }
            }
            @ontology.TimerSchedule::CalendarDayCutover(
              source_ts_col~,
              timezone_col~,
              ..
            ) => {
              let src_raw = rmap
                .get(source_ts_col)
                .unwrap_or(@driver.SqlValue::Null)
              let src_val = sql_value_as_int64(src_raw)
              let tz_raw = match timezone_col {
                Some(tzc) => rmap.get(tzc).unwrap_or(@driver.SqlValue::Null)
                None => @driver.SqlValue::Null
              }
              let tz_val : String? = match tz_raw {
                @driver.SqlValue::Text(s) => Some(s)
                _ => None
              }
              let expected_due = compute_timer_due_at_ms(
                tm.schedule,
                source_ts_ms=src_val,
                tz_col_val=tz_val,
                fallback_timezone=tm.timezone,
              )
              let src_ty = self.col_types.get(
                @ontology.ColRef::new(ent, source_ts_col),
              )
              let src_changed = col_distinct_from_tx_initial(
                tx_initial_col_vals, ent, rid, source_ts_col, src_raw, src_ty,
              )
              let tz_changed = match timezone_col {
                Some(tzc) => {
                  let tz_ty = self.col_types.get(
                    @ontology.ColRef::new(ent, tzc),
                  )
                  col_distinct_from_tx_initial(
                    tx_initial_col_vals, ent, rid, tzc, tz_raw, tz_ty,
                  )
                }
                None => false
              }
              let sched_changed = src_changed || tz_changed
              let should_arm = if is_born {
                expected_due is Some(_)
              } else if already_fenced {
                (freshly_entered_active || sched_changed) &&
                expected_due is Some(_)
              } else if cur_due is None {
                (freshly_entered_active || sched_changed) &&
                expected_due is Some(_)
              } else {
                freshly_entered_active ||
                sched_changed ||
                expected_due != cur_due
              }
              if should_arm {
                arm_ids.push(rid)
                arm_dues.push(expected_due)
                rmap[tm.due_at_col] = match expected_due {
                  Some(d) => @driver.SqlValue::Int(d)
                  None => @driver.SqlValue::Null
                }
              }
            }
          }
        } else {
          // Host row ended outside `active_states`:
          // - Always clear dangling `cur_due` (`due_at_col = NULL`) and bump `_timer_gen`.
          // - If previously active (or visited an active state mid-tx) and not already fenced
          //   by `TimerFenceLockCheck`, disarm with monotonic `_timer_gen` increment.
          // - Pure `inactive -> inactive` transitions with `cur_due == None` never bump `_timer_gen`.
          let was_active = !is_born &&
            (
              init_in_active ||
              row_visited_any_active_state(visited_states, tm.active_states)
            )
          if cur_due is Some(_) || (!already_fenced && was_active) {
            arm_ids.push(rid)
            arm_dues.push(None)
            rmap[tm.due_at_col] = @driver.SqlValue::Null
          }
        }
      }

      if arm_ids.length() > 0 {
        let op = @sql_compiler.compile_timer_rearm_batch_op(tm)
        let sql = match op {
          @sql_compiler.SqlPlanOp::TimerRearmBatch(sql~, ..) => sql
          _ => ""
        }
        let _ = tx.query(sql, [
          @driver.SqlValue::Text(encode_pg_text_array(arm_ids)),
          @driver.SqlValue::Text(encode_pg_opt_int64_array(arm_dues)),
        ]) catch {
          err => raise map_tx_error(err, tx, during_commit=false)
        }
        self.record_executed_op_tag(op.op_tag())
      }
    }

    // 2. Evaluate outbox triggers and assemble deterministic `@text` sorted-key JSON payloads
    for ob in ent_outboxes {
      let ob_state_col_opt = self.plan
        .compiled_outbox(ob.name)
        .bind(fn(p) { p.state_col })
      let ob_pred_cols : Array[String] = []
      match ob.trigger_pred {
        Some(pred) => {
          let seen_pc : Map[String, Bool] = Map([])
          collect_async_pred_host_cols(pred, ent, fn(c) {
            if !seen_pc.contains(c) {
              seen_pc[c] = true
              ob_pred_cols.push(c)
            }
          })
        }
        None => ()
      }
      for entry in row_maps {
        let rid = entry.0
        let rmap = entry.1
        let is_born = born_set.contains(rid)
        let cur_state : String? = match ob_state_col_opt {
          Some(sc) =>
            match rmap.get(sc) {
              Some(@driver.SqlValue::Text(s)) => Some(s)
              _ => None
            }
          None => None
        }

        let (born_fires, state_fires) = match ob.trigger_pred {
          None => {
            let bf = ob.trigger_on_born && is_born
            let sf = match ob.trigger_state {
              None => false
              Some(target_st) =>
                if ob.trigger_on_enter_only {
                  tx_entered_states.contains((ent, target_st, rid))
                } else {
                  cur_state == Some(target_st)
                }
            }
            (bf, sf)
          }
          Some(pred) => {
            let post_pred_ok = eval_trigger_pred_on_row(rid, rmap, pred)
            let bf = ob.trigger_on_born && is_born && post_pred_ok
            let sf = match ob.trigger_state {
              Some(target_st) => {
                let post_match = cur_state == Some(target_st) && post_pred_ok
                if !post_match {
                  false
                } else if !ob.trigger_on_enter_only || is_born {
                  true
                } else {
                  let init_st = match ob_state_col_opt {
                    Some(sc) =>
                      match tx_initial_state.get((ent, sc, rid)) {
                        Some(s) => s
                        None => cur_state
                      }
                    None => cur_state
                  }
                  let pre_row = build_pre_tx_row(
                    rmap, ent, rid, ent_state_cols, ob_pred_cols, tx_initial_state,
                    tx_initial_col_vals,
                  )
                  let pre_pred_ok = eval_trigger_pred_on_row(rid, pre_row, pred)
                  let pre_match = init_st == Some(target_st) && pre_pred_ok
                  if !pre_match {
                    true
                  } else {
                    let visited = match ob_state_col_opt {
                      Some(sc) =>
                        tx_visited_states_by_row
                        .get((ent, sc, rid))
                        .unwrap_or([])
                      None => []
                    }
                    let mut left_target = false
                    for vst in visited {
                      if vst != Some(target_st) {
                        left_target = true
                        break
                      }
                    }
                    left_target
                  }
                }
              }
              None =>
                if ob.trigger_on_born {
                  false
                } else if !post_pred_ok {
                  false
                } else if !ob.trigger_on_enter_only || is_born {
                  true
                } else {
                  let pre_row = build_pre_tx_row(
                    rmap, ent, rid, ent_state_cols, ob_pred_cols, tx_initial_state,
                    tx_initial_col_vals,
                  )
                  !eval_trigger_pred_on_row(rid, pre_row, pred)
                }
            }
            (bf, sf)
          }
        }

        if !born_fires && !state_fires {
          continue
        }

        let event_kind = if born_fires && !state_fires {
          "born"
        } else if state_fires {
          match ob.trigger_state {
            Some(st) => "entered:\{st}"
            None => if is_born { "born" } else { "pred_matched" }
          }
        } else {
          "born"
        }

        // Build deterministic JSON payload using ONLY `@text.json_text` + `@text.json_with_sorted_keys`
        let obj : Map[String, @json.Json] = Map([])
        obj["id"] = @json.Json::string(rid)
        for pcol in ob.payload_cols {
          let cname = pcol.col()
          let v = rmap.get(cname).unwrap_or(@driver.SqlValue::Null)
          let cty = self.col_types.get(@ontology.ColRef::new(ent, cname))
          obj[cname] = sql_value_to_outbox_json(v, cty)
        }
        let payload_json = @text.json_text(
          @text.json_with_sorted_keys(@json.Json::object(obj)),
        )

        // Optional strictly injective dedup key via `@text.json_text` + `@digest.sha256_hex` (`DEF-C33-04`)
        let dedup_key : String? = if ob.dedup_key_cols.length() > 0 {
          let tuple_arr : Array[@json.Json] = [@json.Json::string(ob.name)]
          for dk in ob.dedup_key_cols {
            let v = rmap.get(dk).unwrap_or(@driver.SqlValue::Null)
            let cty = self.col_types.get(@ontology.ColRef::new(ent, dk))
            tuple_arr.push(sql_value_to_dedup_json(v, cty))
          }
          let canonical = @text.json_text(@json.Json::array(tuple_arr))
          Some(@digest.sha256_hex(canonical))
        } else {
          None
        }

        // Optional subject_id for M-04 subject erasure correlation
        let subject_id : String? = match ob.subject_id_col {
          Some(scol) =>
            match rmap.get(scol) {
              Some(@driver.SqlValue::Text(s)) => Some(s)
              _ => None
            }
          None => None
        }

        ob_names.push(ob.name)
        ob_topics.push(ob.topic)
        ob_src_ents.push(ent)
        ob_src_rids.push(rid)
        ob_event_kinds.push(event_kind)
        ob_payload_jsons.push(payload_json)
        ob_dedup_keys.push(dedup_key)
        ob_subject_ids.push(subject_id)
        ob_max_attempts.push(ob.max_attempts)
        ob_base_backoffs.push(ob.base_backoff_ms)
        ob_max_backoffs.push(ob.max_backoff_ms)
      }
    }

    // 3. Evaluate and arm fenced `ExternalProcessDecl`s (`D-08.3`, `N-15` exact state entry detection, `F-08` `trigger_pred` rising edge)
    for ep in ent_eps {
      if !ep.trigger_on_born &&
        ep.trigger_state is None &&
        ep.trigger_pred is None {
        continue
      }
      let ep_state_col_opt = self.plan
        .compiled_external_process(ep.name)
        .bind(fn(p) { p.state_col })
      let ep_pred_cols : Array[String] = []
      match ep.trigger_pred {
        Some(pred) => {
          let seen_pc : Map[String, Bool] = Map([])
          collect_async_pred_host_cols(pred, ent, fn(c) {
            if !seen_pc.contains(c) {
              seen_pc[c] = true
              ep_pred_cols.push(c)
            }
          })
        }
        None => ()
      }
      let triggered_rows : Array[(String, Map[String, @driver.SqlValue])] = []
      for entry in row_maps {
        let rid = entry.0
        let rmap = entry.1
        match skip_ep_arm {
          Some((sp, shid)) => if sp == ep.name && shid == rid { continue }
          None => ()
        }
        let is_born = born_set.contains(rid)
        let cur_state : String? = match ep_state_col_opt {
          Some(sc) =>
            match rmap.get(sc) {
              Some(@driver.SqlValue::Text(s)) => Some(s)
              _ => None
            }
          None => None
        }
        let (born_fires, state_fires) = match ep.trigger_pred {
          None => {
            let bf = ep.trigger_on_born && is_born
            let sf = match ep.trigger_state {
              None => false
              Some(target_st) =>
                if cur_state != Some(target_st) {
                  false
                } else if !ep.trigger_on_enter_only || is_born {
                  true
                } else {
                  let init_st = match ep_state_col_opt {
                    Some(sc) =>
                      match tx_initial_state.get((ent, sc, rid)) {
                        Some(s) => s
                        None => cur_state
                      }
                    None => cur_state
                  }
                  if init_st != Some(target_st) {
                    true
                  } else {
                    let visited = match ep_state_col_opt {
                      Some(sc) =>
                        tx_visited_states_by_row
                        .get((ent, sc, rid))
                        .unwrap_or([])
                      None => []
                    }
                    let mut left_target = false
                    for vst in visited {
                      if vst != Some(target_st) {
                        left_target = true
                        break
                      }
                    }
                    left_target
                  }
                }
            }
            (bf, sf)
          }
          Some(pred) => {
            let post_pred_ok = eval_trigger_pred_on_row(rid, rmap, pred)
            let bf = ep.trigger_on_born && is_born && post_pred_ok
            let sf = match ep.trigger_state {
              Some(target_st) => {
                let post_match = cur_state == Some(target_st) && post_pred_ok
                if !post_match {
                  false
                } else if !ep.trigger_on_enter_only || is_born {
                  true
                } else {
                  let init_st = match ep_state_col_opt {
                    Some(sc) =>
                      match tx_initial_state.get((ent, sc, rid)) {
                        Some(s) => s
                        None => cur_state
                      }
                    None => cur_state
                  }
                  let pre_row = build_pre_tx_row(
                    rmap, ent, rid, ent_state_cols, ep_pred_cols, tx_initial_state,
                    tx_initial_col_vals,
                  )
                  let pre_pred_ok = eval_trigger_pred_on_row(rid, pre_row, pred)
                  let pre_match = init_st == Some(target_st) && pre_pred_ok
                  if !pre_match {
                    true
                  } else {
                    let visited = match ep_state_col_opt {
                      Some(sc) =>
                        tx_visited_states_by_row
                        .get((ent, sc, rid))
                        .unwrap_or([])
                      None => []
                    }
                    let mut left_target = false
                    for vst in visited {
                      if vst != Some(target_st) {
                        left_target = true
                        break
                      }
                    }
                    left_target
                  }
                }
              }
              None =>
                if ep.trigger_on_born {
                  false
                } else if !post_pred_ok {
                  false
                } else if !ep.trigger_on_enter_only || is_born {
                  true
                } else {
                  let pre_row = build_pre_tx_row(
                    rmap, ent, rid, ent_state_cols, ep_pred_cols, tx_initial_state,
                    tx_initial_col_vals,
                  )
                  !eval_trigger_pred_on_row(rid, pre_row, pred)
                }
            }
            (bf, sf)
          }
        }
        if born_fires || state_fires {
          triggered_rows.push((rid, rmap))
        }
      }

      if triggered_rows.length() > 0 {
        let bump_ids : Array[String] = []
        for tr in triggered_rows {
          bump_ids.push(tr.0)
        }
        let bump_op = @sql_compiler.compile_external_process_bump_fence_batch_op(
          ep,
        )
        let bump_sql = match bump_op {
          @sql_compiler.SqlPlanOp::ExternalProcessBumpFenceBatch(sql~, ..) =>
            sql
          _ => ""
        }
        let bumped_rows = tx.query(bump_sql, [
          @driver.SqlValue::Text(encode_pg_text_array(bump_ids)),
        ]) catch {
          err => raise map_tx_error(err, tx, during_commit=false)
        }
        self.record_executed_op_tag(bump_op.op_tag())
        let new_fence_by_id : Map[String, Int64] = Map([])
        for br in bumped_rows {
          match br.get_at(0) {
            Some(@driver.SqlValue::Text(hid)) =>
              new_fence_by_id[hid] = sql_value_as_int64(
                br.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
              ).unwrap_or(0L)
            _ => ()
          }
        }
        let contract_str = adapter_contract_to_sql(ep.idempotency_contract)
        for tr in triggered_rows {
          let rid = tr.0
          let rmap = tr.1
          let fence = match new_fence_by_id.get(rid) {
            Some(f) => f
            None => continue
          }
          let op_key = compute_external_process_op_key(ep.name, rid, fence)
          let obj : Map[String, @json.Json] = Map([])
          obj["id"] = @json.Json::string(rid)
          obj["attempt_fence"] = @json.Json::number(
            fence.to_double(),
            repr=fence.to_string(),
          )
          obj["op_idempotency_key"] = @json.Json::string(op_key)
          for icol in ep.input_cols {
            let cname = icol.col()
            let v = rmap.get(cname).unwrap_or(@driver.SqlValue::Null)
            let cty = self.col_types.get(@ontology.ColRef::new(ent, cname))
            obj[cname] = sql_value_to_outbox_json(v, cty)
          }
          let payload_json = @text.json_text(
            @text.json_with_sorted_keys(@json.Json::object(obj)),
          )
          let crk = resolve_causal_root_key_from_row(
            ent,
            rid,
            rmap,
            ep.causal_root_entity,
            ep.causal_root_col,
          )
          let subj_id : String? = match ep.subject_id_col {
            Some(scol) =>
              match rmap.get(scol) {
                Some(@driver.SqlValue::Text(s)) => Some(s)
                _ => None
              }
            None => None
          }
          ep_proc_names.push(ep.name)
          ep_host_ents.push(ent)
          ep_host_ids.push(rid)
          ep_fences.push(fence)
          ep_op_keys.push(op_key)
          ep_comp_kinds.push(None)
          ep_src_procs.push(None)
          ep_matched_fences.push(None)
          ep_causal_roots.push(crk)
          ep_subject_ids.push(subj_id)
          ep_contracts.push(contract_str)
          ep_payload_jsons.push(payload_json)
          ep_max_attempts.push(ep.max_attempts)
          ep_base_backoffs.push(ep.base_backoff_ms)
          ep_max_backoffs.push(ep.max_backoff_ms)
          ep_timeouts.push(ep.timeout_ms)
        }
      }
    }
  }

  // Execute ONE transaction-wide `O(1)` `OutboxEnqueueBatch` statement for all emitted messages
  if ob_names.length() > 0 {
    let op = @sql_compiler.compile_outbox_enqueue_batch_op()
    let sql = match op {
      @sql_compiler.SqlPlanOp::OutboxEnqueueBatch(sql~) => sql
      _ => ""
    }
    let _ = tx.execute(sql, [
      @driver.SqlValue::Int(tx.tx_id()),
      @driver.SqlValue::Text(encode_pg_text_array(ob_names)),
      @driver.SqlValue::Text(encode_pg_text_array(ob_topics)),
      @driver.SqlValue::Text(encode_pg_text_array(ob_src_ents)),
      @driver.SqlValue::Text(encode_pg_text_array(ob_src_rids)),
      @driver.SqlValue::Text(encode_pg_text_array(ob_event_kinds)),
      @driver.SqlValue::Text(encode_pg_text_array(ob_payload_jsons)),
      @driver.SqlValue::Text(encode_pg_opt_text_array(ob_dedup_keys)),
      @driver.SqlValue::Text(encode_pg_opt_text_array(ob_subject_ids)),
      @driver.SqlValue::Text(encode_pg_int32_array(ob_max_attempts)),
      @driver.SqlValue::Text(encode_pg_int64_array(ob_base_backoffs)),
      @driver.SqlValue::Text(encode_pg_int64_array(ob_max_backoffs)),
      @driver.SqlValue::Int(now_ms),
    ]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(op.op_tag())
  }

  // Execute ONE transaction-wide `O(1)` `ExternalProcessEnqueueBatch` statement for all armed attempts
  if ep_proc_names.length() > 0 {
    let ep_op = @sql_compiler.compile_external_process_enqueue_batch_op()
    let ep_sql = match ep_op {
      @sql_compiler.SqlPlanOp::ExternalProcessEnqueueBatch(sql~) => sql
      _ => ""
    }
    let _ = tx.query(ep_sql, [
      @driver.SqlValue::Int(tx.tx_id()),
      @driver.SqlValue::Text(encode_pg_text_array(ep_proc_names)),
      @driver.SqlValue::Text(encode_pg_text_array(ep_host_ents)),
      @driver.SqlValue::Text(encode_pg_text_array(ep_host_ids)),
      @driver.SqlValue::Text(encode_pg_int64_array(ep_fences)),
      @driver.SqlValue::Text(encode_pg_text_array(ep_op_keys)),
      @driver.SqlValue::Text(encode_pg_opt_text_array(ep_comp_kinds)),
      @driver.SqlValue::Text(encode_pg_opt_text_array(ep_src_procs)),
      @driver.SqlValue::Text(encode_pg_opt_int64_array(ep_matched_fences)),
      @driver.SqlValue::Text(encode_pg_opt_text_array(ep_causal_roots)),
      @driver.SqlValue::Text(encode_pg_opt_text_array(ep_subject_ids)),
      @driver.SqlValue::Text(encode_pg_text_array(ep_contracts)),
      @driver.SqlValue::Text(encode_pg_text_array(ep_payload_jsons)),
      @driver.SqlValue::Text(encode_pg_int32_array(ep_max_attempts)),
      @driver.SqlValue::Text(encode_pg_int64_array(ep_base_backoffs)),
      @driver.SqlValue::Text(encode_pg_int64_array(ep_max_backoffs)),
      @driver.SqlValue::Text(encode_pg_int64_array(ep_timeouts)),
      @driver.SqlValue::Int(now_ms),
    ]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(ep_op.op_tag())
  }
}

///|
fn row_to_outbox_message(
  r : @driver.SqlRow,
  status_override : OutboxStatus?,
) -> OutboxMessage {
  let id = match r.get_at(0) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let tx_id = sql_value_as_int64(
    r.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
  ).unwrap_or(0L)
  let outbox_name = match r.get_at(2) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let topic = match r.get_at(3) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let source_entity = match r.get_at(4) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let source_row_id = match r.get_at(5) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let event_kind = match r.get_at(6) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
  let payload_json = match r.get_at(7) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => "{}"
  }
  let dedup_key = match r.get_at(8) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let subject_id = match r.get_at(9) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let attempts = sql_value_as_int64(
      r.get_at(10).unwrap_or(@driver.SqlValue::Int(0L)),
    )
    .unwrap_or(0L)
    .to_int()
  let max_attempts = sql_value_as_int64(
      r.get_at(11).unwrap_or(@driver.SqlValue::Int(5L)),
    )
    .unwrap_or(5L)
    .to_int()
  let base_backoff_ms = sql_value_as_int64(
    r.get_at(12).unwrap_or(@driver.SqlValue::Int(1000L)),
  ).unwrap_or(1000L)
  let max_backoff_ms = sql_value_as_int64(
    r.get_at(13).unwrap_or(@driver.SqlValue::Int(60000L)),
  ).unwrap_or(60000L)
  let next_attempt_at_ms = sql_value_as_int64(
    r.get_at(14).unwrap_or(@driver.SqlValue::Int(0L)),
  ).unwrap_or(0L)
  let lease_owner = match r.get_at(15) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let lease_until_ms = match r.get_at(16) {
    Some(v) => sql_value_as_int64(v)
    None => None
  }
  let last_error = match r.get_at(17) {
    Some(@driver.SqlValue::Text(s)) => Some(s)
    _ => None
  }
  let status = match status_override {
    Some(st) => st
    None =>
      match r.get_at(18) {
        Some(@driver.SqlValue::Text(s)) => parse_outbox_status(s)
        _ => OutboxStatus::Pending
      }
  }
  {
    id,
    tx_id,
    outbox_name,
    topic,
    source_entity,
    source_row_id,
    event_kind,
    payload_json,
    dedup_key,
    subject_id,
    status,
    attempts,
    max_attempts,
    base_backoff_ms,
    max_backoff_ms,
    next_attempt_at_ms,
    lease_owner,
    lease_until_ms,
    last_error,
  }
}

///|
/// Claims up to `limit` pending outbox messages across multiple `topics` using PostgreSQL 18
/// `FOR UPDATE SKIP LOCKED` in `O(1)` SQL with zero cross-entity global queue lock (D-08.1).
pub async fn Engine::claim_outbox_batch(
  self : Engine,
  topics~ : Array[String],
  limit~ : Int32,
  lease_owner~ : String,
  now_ms~ : Int64,
  lease_duration_ms~ : Int64 = 30000L,
  reclaim_expired~ : Bool = false,
) -> Array[OutboxMessage] raise EngineError {
  if limit <= 0 {
    raise EngineError::InvalidParam(name="limit", reason="limit must be > 0")
  }
  if lease_duration_ms <= 0L {
    raise EngineError::InvalidParam(
      name="lease_duration_ms",
      reason="lease_duration_ms must be > 0",
    )
  }
  if lease_owner.length() == 0 {
    raise EngineError::InvalidParam(
      name="lease_owner",
      reason="lease_owner must not be empty",
    )
  }
  if topics.length() == 0 || self.plan.outboxes().length() == 0 {
    return []
  }

  let lease_until_ms = now_ms + lease_duration_ms
  let claim_op = @sql_compiler.compile_outbox_claim_batch_op()
  let claim_sql = match claim_op {
    @sql_compiler.SqlPlanOp::OutboxClaimBatch(sql~) => sql
    _ => ""
  }

  let tx = self.driver.begin_transaction(@driver.IsolationLevel::ReadCommitted) catch {
    err => raise map_non_tx_driver_error(err)
  }
  let res : Result[Array[OutboxMessage], EngineError] = try {
    if reclaim_expired {
      let rec_op = @sql_compiler.compile_outbox_reclaim_expired_leases_op()
      let rec_sql = match rec_op {
        @sql_compiler.SqlPlanOp::OutboxReclaimExpiredLeases(sql~) => sql
        _ => ""
      }
      let _ = tx.query(rec_sql, [
        @driver.SqlValue::Int(now_ms),
        @driver.SqlValue::Int(limit.to_int64()),
      ]) catch {
        err => raise map_tx_error(err, tx, during_commit=false)
      }
      self.record_executed_op_tag(rec_op.op_tag())
    }
    let rows = tx.query(claim_sql, [
      @driver.SqlValue::Text(encode_pg_text_array(topics)),
      @driver.SqlValue::Int(now_ms),
      @driver.SqlValue::Int(limit.to_int64()),
      @driver.SqlValue::Text(lease_owner),
      @driver.SqlValue::Int(lease_until_ms),
    ]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(claim_op.op_tag())
    let msgs : Array[OutboxMessage] = []
    for r in rows {
      msgs.push(row_to_outbox_message(r, Some(OutboxStatus::Processing)))
    }
    Ok(msgs)
  } catch {
    err => Err(err)
  }

  match res {
    Err(err) => {
      self.driver.rollback(tx) catch {
        _ => ()
      }
      raise err
    }
    Ok(msgs) => {
      self.driver.commit(tx) catch {
        err => raise map_tx_error(err, tx, during_commit=true)
      }
      msgs
    }
  }
}

///|
/// Explicitly acknowledges a batch of claimed outbox messages (owner-fenced, `O(1)` SQL).
/// Returns the count of messages transitioned from `processing` to `acked`.
pub async fn Engine::ack_outbox(
  self : Engine,
  ids~ : Array[String],
  lease_owner~ : String,
  now_ms~ : Int64,
) -> Int32 raise EngineError {
  if lease_owner.length() == 0 {
    raise EngineError::InvalidParam(
      name="lease_owner",
      reason="lease_owner must not be empty",
    )
  }
  if ids.length() == 0 || self.plan.outboxes().length() == 0 {
    return 0
  }
  let op = @sql_compiler.compile_outbox_ack_batch_op()
  let sql = match op {
    @sql_compiler.SqlPlanOp::OutboxAckBatch(sql~) => sql
    _ => ""
  }
  let tx = self.driver.begin_transaction(@driver.IsolationLevel::ReadCommitted) catch {
    err => raise map_non_tx_driver_error(err)
  }
  let res : Result[Int32, EngineError] = try {
    let rows = tx.query(sql, [
      @driver.SqlValue::Text(encode_pg_text_array(ids)),
      @driver.SqlValue::Text(lease_owner),
      @driver.SqlValue::Int(now_ms),
    ]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(op.op_tag())
    Ok(rows.length())
  } catch {
    err => Err(err)
  }
  match res {
    Err(err) => {
      self.driver.rollback(tx) catch {
        _ => ()
      }
      raise err
    }
    Ok(cnt) => {
      self.driver.commit(tx) catch {
        err => raise map_tx_error(err, tx, during_commit=true)
      }
      cnt
    }
  }
}

///|
/// Fails a batch of claimed outbox messages with exponential backoff retry and automatic
/// dead-letter transition once `attempts >= max_attempts` (`O(1)` SQL).
pub async fn Engine::fail_outbox(
  self : Engine,
  failures~ : Array[(String, String)],
  lease_owner~ : String,
  now_ms~ : Int64,
) -> Array[OutboxFailResult] raise EngineError {
  if lease_owner.length() == 0 {
    raise EngineError::InvalidParam(
      name="lease_owner",
      reason="lease_owner must not be empty",
    )
  }
  if failures.length() == 0 || self.plan.outboxes().length() == 0 {
    return []
  }
  let ids : Array[String] = []
  let errs : Array[String] = []
  for pair in failures {
    ids.push(pair.0)
    errs.push(pair.1)
  }
  let op = @sql_compiler.compile_outbox_fail_batch_op()
  let sql = match op {
    @sql_compiler.SqlPlanOp::OutboxFailBatch(sql~) => sql
    _ => ""
  }
  let tx = self.driver.begin_transaction(@driver.IsolationLevel::ReadCommitted) catch {
    err => raise map_non_tx_driver_error(err)
  }
  let res : Result[Array[OutboxFailResult], EngineError] = try {
    let rows = tx.query(sql, [
      @driver.SqlValue::Text(encode_pg_text_array(ids)),
      @driver.SqlValue::Text(encode_pg_text_array(errs)),
      @driver.SqlValue::Text(lease_owner),
      @driver.SqlValue::Int(now_ms),
    ]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(op.op_tag())
    let out : Array[OutboxFailResult] = []
    for r in rows {
      let id = match r.get_at(0) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let status = match r.get_at(1) {
        Some(@driver.SqlValue::Text(s)) => parse_outbox_status(s)
        _ => OutboxStatus::Pending
      }
      let attempts = sql_value_as_int64(
          r.get_at(2).unwrap_or(@driver.SqlValue::Int(0L)),
        )
        .unwrap_or(0L)
        .to_int()
      let next_attempt_at_ms = sql_value_as_int64(
        r.get_at(3).unwrap_or(@driver.SqlValue::Int(0L)),
      ).unwrap_or(0L)
      out.push({ id, status, attempts, next_attempt_at_ms, })
    }
    Ok(out)
  } catch {
    err => Err(err)
  }
  match res {
    Err(err) => {
      self.driver.rollback(tx) catch {
        _ => ()
      }
      raise err
    }
    Ok(out) => {
      self.driver.commit(tx) catch {
        err => raise map_tx_error(err, tx, during_commit=true)
      }
      out
    }
  }
}

///|
/// Reclaims expired `processing` outbox leases (`lease_until_ms <= now_ms`) using partial
/// index `idx__Outbox__processing_lease` (`FOR UPDATE SKIP LOCKED`, `O(1)` SQL).
/// Returns the number of messages reclaimed (to `pending` or `dead_letter`).
pub async fn Engine::reclaim_expired_outbox_leases(
  self : Engine,
  now_ms~ : Int64,
  limit~ : Int32 = 100,
) -> Int32 raise EngineError {
  if limit <= 0 {
    raise EngineError::InvalidParam(name="limit", reason="limit must be > 0")
  }
  if self.plan.outboxes().length() == 0 {
    return 0
  }
  let op = @sql_compiler.compile_outbox_reclaim_expired_leases_op()
  let sql = match op {
    @sql_compiler.SqlPlanOp::OutboxReclaimExpiredLeases(sql~) => sql
    _ => ""
  }
  let tx = self.driver.begin_transaction(@driver.IsolationLevel::ReadCommitted) catch {
    err => raise map_non_tx_driver_error(err)
  }
  let res : Result[Int32, EngineError] = try {
    let rows = tx.query(sql, [
      @driver.SqlValue::Int(now_ms),
      @driver.SqlValue::Int(limit.to_int64()),
    ]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(op.op_tag())
    Ok(rows.length())
  } catch {
    err => Err(err)
  }
  match res {
    Err(err) => {
      self.driver.rollback(tx) catch {
        _ => ()
      }
      raise err
    }
    Ok(cnt) => {
      self.driver.commit(tx) catch {
        err => raise map_tx_error(err, tx, during_commit=true)
      }
      cnt
    }
  }
}

///|
/// Pure read-only inspection of `"_Outbox_"` rows (optionally filtered by topic).
pub async fn Engine::read_outbox_rows(
  self : Engine,
  topic~ : String? = None,
) -> Array[OutboxMessage] raise EngineError {
  if self.plan.outboxes().length() == 0 {
    return []
  }
  let (sql, params) = match topic {
    Some(t) =>
      (
        "SELECT \"id\", \"tx_id\", \"outbox_name\", \"topic\", \"source_entity\", \"source_row_id\", \"event_kind\", \"payload_json\", \"dedup_key\", \"subject_id\", \"attempts\", \"max_attempts\", \"base_backoff_ms\", \"max_backoff_ms\", \"next_attempt_at_ms\", \"lease_owner\", \"lease_until_ms\", \"last_error\", \"status\" FROM \"_Outbox_\" WHERE \"topic\" = $1::text ORDER BY \"id\" COLLATE \"C\" ASC",
        [@driver.SqlValue::Text(t)],
      )
    None =>
      (
        "SELECT \"id\", \"tx_id\", \"outbox_name\", \"topic\", \"source_entity\", \"source_row_id\", \"event_kind\", \"payload_json\", \"dedup_key\", \"subject_id\", \"attempts\", \"max_attempts\", \"base_backoff_ms\", \"max_backoff_ms\", \"next_attempt_at_ms\", \"lease_owner\", \"lease_until_ms\", \"last_error\", \"status\" FROM \"_Outbox_\" ORDER BY \"id\" COLLATE \"C\" ASC",
        [],
      )
  }
  let rows = self.driver.query(sql, params) catch {
    err => raise map_non_tx_driver_error(err)
  }
  let out : Array[OutboxMessage] = []
  for r in rows {
    out.push(row_to_outbox_message(r, None))
  }
  out
}

///|
/// Scans up to `limit` due entries for declared timer `timer_name` (`due_at_col <= now_ms`)
/// using the synthesized partial composite index `idx_<host>_timer_<name>_due` (`0 Seq Scan`).
/// Pure read-only operation (`tx_attempts == 0`, `sql_count == 1`).
pub async fn Engine::scan_due_timers(
  self : Engine,
  timer_name~ : String,
  now_ms~ : Int64,
  limit~ : Int32 = 100,
) -> Array[DueTimerEntry] raise EngineError {
  if limit <= 0 {
    raise EngineError::InvalidParam(name="limit", reason="limit must be > 0")
  }
  let tm = match self.timer_by_name.get(timer_name) {
    Some(t) => t
    None =>
      raise EngineError::InvalidParam(
        name="timer_name",
        reason="unknown timer '\{timer_name}'",
      )
  }
  let op = @sql_compiler.compile_timer_scan_due_op(tm)
  let sql = match op {
    @sql_compiler.SqlPlanOp::TimerScanDue(sql~, ..) => sql
    _ => ""
  }
  let rows = self.driver.query(sql, [
    @driver.SqlValue::Int(now_ms),
    @driver.SqlValue::Int(limit.to_int64()),
  ]) catch {
    err => raise map_non_tx_driver_error(err)
  }
  self.record_executed_op_tag(op.op_tag())
  let out : Array[DueTimerEntry] = []
  for r in rows {
    let host_id = match r.get_at(0) {
      Some(@driver.SqlValue::Text(s)) => s
      _ => continue
    }
    let due_at_ms = sql_value_as_int64(
      r.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
    ).unwrap_or(0L)
    let timer_gen = sql_value_as_int64(
      r.get_at(2).unwrap_or(@driver.SqlValue::Int(0L)),
    ).unwrap_or(0L)
    out.push({
      timer_name: tm.name,
      host_entity: tm.host_entity,
      host_id,
      due_at_ms,
      timer_gen,
    })
  }
  out
}

///|
/// Fires a due timer inside a single `SERIALIZABLE` transaction under:
/// 1. Standalone first-statement `"_CausalRoot_"` version-anchor UPSERT (`D-08.2`),
///    guaranteeing concurrent receipt ingests trigger `40001` snapshot refresh with zero stale-snapshot race;
/// 2. Host row lock & monotonic `"_timer_gen_<name>" = expected_gen` verification;
/// 3. Full 5-tuple symmetric total order arbitration
///    `(event_time_ms ASC, kind_rank ASC, host_entity COLLATE "C" ASC, host_id COLLATE "C" ASC, timer_name COLLATE "C" ASC)`
///    across all open receipts (`kind_rank = 0`) and all armed due timers (`kind_rank = 1`) on `causal_root_key`.
pub async fn Engine::fire_due_timer(
  self : Engine,
  timer_name~ : String,
  host_id~ : String,
  expected_gen~ : Int64,
  now_ms~ : Int64,
) -> TimerFireOutcome raise EngineError {
  let tm = match self.timer_by_name.get(timer_name) {
    Some(t) => t
    None =>
      raise EngineError::InvalidParam(
        name="timer_name",
        reason="unknown timer '\{timer_name}'",
      )
  }
  let compiled_inter = match self.plan.timer_interaction_plan(timer_name) {
    Some(p) => p
    None =>
      raise EngineError::InvalidParam(
        name="timer_name",
        reason="missing compiled target plan for timer '\{timer_name}'",
      )
  }
  let inter_decl = match self.plan.timer_interaction_decl(timer_name) {
    Some(d) => d
    None =>
      raise EngineError::InvalidParam(
        name="timer_name",
        reason="missing target interaction declaration for timer '\{timer_name}'",
      )
  }

  let (root_decls, rule_decls) = self.build_runtime_decls_for_interaction(
    inter_decl,
  )
  let params_map : Map[String, @driver.SqlValue] = Map([])
  params_map[tm.host_id_param] = @driver.SqlValue::Text(host_id)
  let input = DispatchInput::new(params=params_map, now_ms~)

  let tbl = @sql_compiler.quote_pg_ident(tm.host_entity)
  let due_q = @sql_compiler.quote_pg_ident(tm.due_at_col)
  let gen_q = @sql_compiler.quote_pg_ident(
    @sql_compiler.timer_gen_col_name(tm.name),
  )

  // Resolve initial `causal_root_key` BEFORE opening `SERIALIZABLE` tx so the standalone
  // `"_CausalRoot_"` UPSERT is literally Statement #1 inside the transaction (`D-08.2`).
  let has_non_pk_root_col = match tm.causal_root_col {
    Some(rc) => rc != "id"
    None => false
  }
  let mut causal_root_key : String? = match
    (tm.causal_root_entity, tm.causal_root_col) {
    (Some(re), None) => Some("\{re}:\{host_id}")
    (Some(re), Some(rc)) =>
      if rc == "id" {
        Some("\{re}:\{host_id}")
      } else {
        None
      }
    (None, None) => Some("\{tm.host_entity}:\{host_id}")
    (None, Some(rc)) =>
      if rc == "id" {
        Some("\{tm.host_entity}:\{host_id}")
      } else {
        None
      }
  }
  let mut expected_root_col_val : String? = None
  if has_non_pk_root_col {
    let rcol = tm.causal_root_col.unwrap_or("id")
    let rc_q = @sql_compiler.quote_pg_ident(rcol)
    let pre_rows = self.driver.query(
      "SELECT h.\{rc_q} FROM \{tbl} AS h WHERE h.\"id\" = $1::text",
      [@driver.SqlValue::Text(host_id)],
    ) catch {
      err => raise map_non_tx_driver_error(err)
    }
    if pre_rows.length() == 0 {
      return TimerFireOutcome::StaleFenceSkipped
    }
    match pre_rows[0].get_at(0) {
      Some(@driver.SqlValue::Text(v)) => {
        expected_root_col_val = Some(v)
        causal_root_key = match tm.causal_root_entity {
          Some(re) => Some("\{re}:\{v}")
          None => Some(v)
        }
      }
      _ => {
        expected_root_col_val = None
        causal_root_key = None
      }
    }
  }

  let anchor_sql = match @sql_compiler.compile_causal_root_anchor_upsert_op() {
    @sql_compiler.SqlPlanOp::CausalRootAnchorUpsert(sql~) => sql
    _ => ""
  }
  let blocking_rcpt_sql = match
    @sql_compiler.compile_causal_root_blocking_receipt_check_op() {
    @sql_compiler.SqlPlanOp::CausalRootBlockingReceiptCheck(sql~) => sql
    _ => ""
  }
  let host_lock_sql = if has_non_pk_root_col {
    let rcol = tm.causal_root_col.unwrap_or("id")
    let rc_q = @sql_compiler.quote_pg_ident(rcol)
    "SELECT h.\{due_q}, h.\{gen_q}, h.\{rc_q} FROM \{tbl} AS h WHERE h.\"id\" = $1::text FOR NO KEY UPDATE"
  } else {
    "SELECT h.\{due_q}, h.\{gen_q} FROM \{tbl} AS h WHERE h.\"id\" = $1::text FOR NO KEY UPDATE"
  }
  let fence_op = @sql_compiler.compile_timer_fence_lock_check_op(tm)
  let fence_sql = match fence_op {
    @sql_compiler.SqlPlanOp::TimerFenceLockCheck(sql~, ..) => sql
    _ => ""
  }

  let mut last_retry_sqlstate : String? = None
  let mut last_retry_msg : String = ""

  for attempt = 1; attempt <= self.max_retries; attempt = attempt + 1 {
    let tx = self.driver.begin_transaction(@driver.IsolationLevel::Serializable) catch {
      err =>
        match err.classify(during_commit=false) {
          @driver.DriverFailureKind::RetryableConflict => {
            last_retry_sqlstate = extract_sqlstate_from_driver_error(err)
            last_retry_msg = driver_error_message(err)
            if attempt < self.max_retries {
              continue
            }
            raise EngineError::RetryExhausted(
              attempts=attempt,
              last_sqlstate=last_retry_sqlstate,
              message=last_retry_msg,
            )
          }
          _ => raise map_non_tx_driver_error(err)
        }
    }

    let mut need_root_retry = false
    let attempt_res : Result[
      TimerFireOutcome,
      (EngineError, Bool, String?, String),
    ] = try {
      // 0. Acquire shared `AdvisoryFairnessGate` subject-erasure locks (`1..9999` ASC) BEFORE
      //    `"_CausalRoot_"` UPSERT, `G_tbl` SCC gates, and any row locks (`D-05.3`, `N-03`, `N-06`).
      //    Executes zero SQL when no erasure plan covers this timer or its target interaction!
      let timer_eg_set : Map[Int64, Bool] = Map([])
      let timer_eg_arr : Array[Int64] = []
      fn add_timer_eg(gid : Int64) -> Unit {
        if gid > 0L && !timer_eg_set.contains(gid) {
          timer_eg_set[gid] = true
          timer_eg_arr.push(gid)
        }
      }
      for gid in compiled_inter.required_erasure_gates {
        add_timer_eg(gid)
      }
      let timer_ents : Array[String] = [tm.host_entity]
      match tm.causal_root_entity {
        Some(re) => timer_ents.push(re)
        None => ()
      }
      for gid in self.collect_erasure_gates_for_entities(timer_ents) {
        add_timer_eg(gid)
      }
      match causal_root_key {
        Some(crk) =>
          for gid in self.collect_erasure_gates_for_causal_root(crk, []) {
            add_timer_eg(gid)
          }
        None => ()
      }
      if timer_eg_arr.length() > 0 {
        let _ = self.acquire_erasure_gates_in_tx(
          tx,
          timer_eg_arr,
          exclusive=false,
        )
      }

      // 1. Standalone FIRST SQL statement: `"_CausalRoot_"` version-anchor UPSERT (`D-08.2`)
      match causal_root_key {
        Some(crk) => {
          let _ = tx.execute(anchor_sql, [@driver.SqlValue::Text(crk)]) catch {
            err => raise map_tx_error(err, tx, during_commit=false)
          }
          self.record_executed_op_tag(
            @sql_compiler.PlanOpTag::CausalRootAnchorUpsertTag,
          )
        }
        None => ()
      }

      // 2. Acquire `G_tbl` SCC advisory gates BEFORE business row locks if needed (`D-06.1`)
      if compiled_inter.required_scc_gates.length() > 0 {
        let gate_arr : Array[Int64] = []
        for gid in compiled_inter.required_scc_gates {
          gate_arr.push(gid)
        }
        let gate_op = @sql_compiler.compile_advisory_scc_gate_op(
          compiled_inter.required_scc_gates,
        )
        let gsql = match gate_op {
          @sql_compiler.SqlPlanOp::AdvisorySccGate(sql~, ..) => sql
          _ => ""
        }
        let _ = tx.query(gsql, [
          @driver.SqlValue::Text(encode_pg_int64_array(gate_arr)),
        ]) catch {
          err => raise map_tx_error(err, tx, during_commit=false)
        }
        self.record_executed_op_tag(gate_op.op_tag())
      }

      // 3. Row-lock host and verify own generation fence & due eligibility FIRST
      let h_rows = tx.query(host_lock_sql, [@driver.SqlValue::Text(host_id)]) catch {
        err => raise map_tx_error(err, tx, during_commit=false)
      }
      if h_rows.length() == 0 {
        Ok(TimerFireOutcome::StaleFenceSkipped)
      } else {
        let actual_due_opt = match h_rows[0].get_at(0) {
          Some(v) => sql_value_as_int64(v)
          None => None
        }
        let actual_gen = sql_value_as_int64(
          h_rows[0].get_at(1).unwrap_or(@driver.SqlValue::Int(-1L)),
        ).unwrap_or(-1L)
        if has_non_pk_root_col {
          let live_root_val : String? = match h_rows[0].get_at(2) {
            Some(@driver.SqlValue::Text(s)) => Some(s)
            _ => None
          }
          if live_root_val != expected_root_col_val {
            expected_root_col_val = live_root_val
            causal_root_key = match live_root_val {
              Some(v) =>
                match tm.causal_root_entity {
                  Some(re) => Some("\{re}:\{v}")
                  None => Some(v)
                }
              None => None
            }
            need_root_retry = true
          }
        }
        if need_root_retry {
          Ok(TimerFireOutcome::StaleFenceSkipped)
        } else {
          match actual_due_opt {
            None => Ok(TimerFireOutcome::StaleFenceSkipped)
            Some(actual_due_ms) =>
              if actual_gen != expected_gen || actual_due_ms > now_ms {
                Ok(TimerFireOutcome::StaleFenceSkipped)
              } else {
                // 4. Symmetric 5-tuple total order arbitration on `causal_root_key` (`D-08.2`):
                //    (a) Any open receipt (`pending` | `failed_manual_review`) with `received_at_ms <= actual_due_ms` wins (`kind_rank 0 < 1`)
                //    (b) Any earlier armed due timer on `causal_root_key` with smaller `(due_at_ms, host_entity, host_id, timer_name)` wins
                let mut deferred_reason : String? = None
                match causal_root_key {
                  Some(crk) => {
                    let rcpt_rows = tx.query(blocking_rcpt_sql, [
                      @driver.SqlValue::Text(crk),
                      @driver.SqlValue::Int(actual_due_ms),
                    ]) catch {
                      err => raise map_tx_error(err, tx, during_commit=false)
                    }
                    self.record_executed_op_tag(
                      @sql_compiler.PlanOpTag::CausalRootBlockingReceiptCheckTag,
                    )
                    if rcpt_rows.length() > 0 {
                      let bid = match rcpt_rows[0].get_at(0) {
                        Some(@driver.SqlValue::Text(s)) => s
                        _ => ""
                      }
                      let bts = sql_value_as_int64(
                        rcpt_rows[0]
                        .get_at(1)
                        .unwrap_or(@driver.SqlValue::Int(0L)),
                      ).unwrap_or(0L)
                      deferred_reason = Some("receipt:\{bid}@\{bts}")
                    } else {
                      let (root_ent, root_id) = split_causal_root_key(crk)
                      if causal_root_needs_multi_timer_arbitration(
                          root_ent,
                          self.plan.timers(),
                        ) {
                        let earliest_op = @sql_compiler.compile_causal_root_earliest_due_timer_op(
                          root_ent,
                          self.plan.timers(),
                        )
                        let earliest_sql = match earliest_op {
                          @sql_compiler.SqlPlanOp::CausalRootEarliestDueTimer(
                            sql~,
                            ..
                          ) => sql
                          _ => ""
                        }
                        let e_rows = tx.query(earliest_sql, [
                          @driver.SqlValue::Text(crk),
                          @driver.SqlValue::Text(root_id),
                          @driver.SqlValue::Int(now_ms),
                        ]) catch {
                          err =>
                            raise map_tx_error(err, tx, during_commit=false)
                        }
                        self.record_executed_op_tag(earliest_op.op_tag())
                        if e_rows.length() > 0 {
                          let e_due = sql_value_as_int64(
                            e_rows[0]
                            .get_at(0)
                            .unwrap_or(@driver.SqlValue::Int(0L)),
                          ).unwrap_or(0L)
                          let e_ent = match e_rows[0].get_at(1) {
                            Some(@driver.SqlValue::Text(s)) => s
                            _ => ""
                          }
                          let e_hid = match e_rows[0].get_at(2) {
                            Some(@driver.SqlValue::Text(s)) => s
                            _ => ""
                          }
                          let e_tname = match e_rows[0].get_at(3) {
                            Some(@driver.SqlValue::Text(s)) => s
                            _ => ""
                          }
                          if compare_timer_tuple(
                              e_due,
                              e_ent,
                              e_hid,
                              e_tname,
                              actual_due_ms,
                              tm.host_entity,
                              host_id,
                              tm.name,
                            ) <
                            0 {
                            deferred_reason = Some(
                              "timer:\{e_ent}:\{e_hid}:\{e_tname}@\{e_due}",
                            )
                          }
                        }
                      }
                    }
                  }
                  None => ()
                }

                match deferred_reason {
                  Some(reason) =>
                    Ok(TimerFireOutcome::DeferredByCausalOrder(reason~))
                  None => {
                    // 5. Atomic disarm & generation fence increment, then execute bound target action
                    let fence_rows = tx.query(fence_sql, [
                      @driver.SqlValue::Text(host_id),
                      @driver.SqlValue::Int(expected_gen),
                      @driver.SqlValue::Int(now_ms),
                    ]) catch {
                      err => raise map_tx_error(err, tx, during_commit=false)
                    }
                    self.record_executed_op_tag(fence_op.op_tag())
                    if fence_rows.length() == 0 {
                      Ok(TimerFireOutcome::StaleFenceSkipped)
                    } else {
                      let res = self.execute_dispatch_body_in_tx(
                        tx,
                        compiled_inter,
                        inter_decl,
                        root_decls,
                        rule_decls,
                        input,
                        attempt,
                        skip_scc_gates=true,
                        skip_erasure_gates=true,
                        acquired_erasure_gates=Some(timer_eg_set),
                        fired_timer_disarmed=Some(
                          (tm.host_entity, host_id, tm.name),
                        ),
                      )
                      Ok(TimerFireOutcome::Fired(res))
                    }
                  }
                }
              }
          }
        }
      }
    } catch {
      EngineError::DriverFailure(message~) => {
        let (is_ret, ss_opt, clean_msg) = parse_retryable_driver_failure(
          message,
        )
        if is_ret {
          Err(
            (
              EngineError::DriverFailure(message=clean_msg),
              true,
              ss_opt,
              clean_msg,
            ),
          )
        } else {
          Err((EngineError::DriverFailure(message~), false, None, message))
        }
      }
      err => Err((err, false, None, ""))
    }

    if need_root_retry {
      self.driver.rollback(tx) catch {
        _ => ()
      }
      if attempt < self.max_retries {
        continue
      }
      raise EngineError::RetryExhausted(
        attempts=attempt,
        last_sqlstate=Some("40001"),
        message="causal_root_col changed concurrently while firing timer",
      )
    }

    match attempt_res {
      Err((err, should_retry, sqlstate_opt, msg)) => {
        self.driver.rollback(tx) catch {
          _ => ()
        }
        if should_retry {
          last_retry_sqlstate = sqlstate_opt
          last_retry_msg = msg
          if attempt < self.max_retries {
            continue
          }
          raise EngineError::RetryExhausted(
            attempts=attempt,
            last_sqlstate=last_retry_sqlstate,
            message=last_retry_msg,
          )
        }
        raise err
      }
      Ok(TimerFireOutcome::StaleFenceSkipped) => {
        self.driver.rollback(tx) catch {
          _ => ()
        }
        return TimerFireOutcome::StaleFenceSkipped
      }
      Ok(TimerFireOutcome::DeferredByCausalOrder(reason~)) => {
        self.driver.rollback(tx) catch {
          _ => ()
        }
        return TimerFireOutcome::DeferredByCausalOrder(reason~)
      }
      Ok(TimerFireOutcome::Fired(res)) => {
        let commit_res : Result[Unit, @driver.DriverError] = try {
          self.driver.commit(tx)
          Ok(())
        } catch {
          err => Err(err)
        }
        match commit_res {
          Ok(_) => return TimerFireOutcome::Fired(res)
          Err(cerr) => {
            if is_retryable_driver_error(cerr, tx, during_commit=true) {
              last_retry_sqlstate = extract_sqlstate_from_driver_error(cerr)
              last_retry_msg = driver_error_message(cerr)
              if attempt < self.max_retries {
                continue
              }
              raise EngineError::RetryExhausted(
                attempts=attempt,
                last_sqlstate=last_retry_sqlstate,
                message=last_retry_msg,
              )
            }
            raise map_tx_error(cerr, tx, during_commit=true)
          }
        }
      }
    }
  }

  raise EngineError::RetryExhausted(
    attempts=self.max_retries,
    last_sqlstate=last_retry_sqlstate,
    message=last_retry_msg,
  )
}
