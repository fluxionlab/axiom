///|
fn sql_value_to_cursor_json(v : @driver.SqlValue) -> @json.Json {
  let obj : Map[String, @json.Json] = Map([])
  match v {
    @driver.SqlValue::Null => obj["t"] = @json.Json::string("null")
    @driver.SqlValue::Text(s) => {
      obj["t"] = @json.Json::string("text")
      obj["v"] = @json.Json::string(s)
    }
    @driver.SqlValue::Int(n) => {
      obj["t"] = @json.Json::string("int")
      obj["v"] = @json.Json::string(n.to_string())
    }
    @driver.SqlValue::Bool(b) => {
      obj["t"] = @json.Json::string("bool")
      obj["v"] = @json.Json::boolean(b)
    }
    @driver.SqlValue::Float(f) => {
      obj["t"] = @json.Json::string("float")
      obj["v"] = @json.Json::number(f)
    }
    @driver.SqlValue::Decimal(_) =>
      match v.as_decimal_unscaled() {
        Some((unscaled, scale)) => {
          obj["t"] = @json.Json::string("dec")
          obj["u"] = @json.Json::string(unscaled.to_string())
          obj["s"] = @json.Json::number(scale.to_double())
        }
        None => obj["t"] = @json.Json::string("null")
      }
    @driver.SqlValue::Bytes(_) => obj["t"] = @json.Json::string("null")
  }
  @json.Json::object(obj)
}

///|
fn cursor_json_to_sql_value(
  j : @json.Json,
) -> @driver.SqlValue raise EngineError {
  match j {
    @json.Json::Object(obj) =>
      match obj.get("t") {
        Some(@json.Json::String("null")) => @driver.SqlValue::Null
        Some(@json.Json::String("text")) =>
          match obj.get("v") {
            Some(@json.Json::String(s)) => @driver.SqlValue::Text(s)
            _ =>
              raise EngineError::InvalidCursor(
                reason="invalid text cursor value",
              )
          }
        Some(@json.Json::String("int")) =>
          match obj.get("v") {
            Some(@json.Json::String(s)) =>
              @driver.SqlValue::Int(parse_int64_simple(s))
            _ =>
              raise EngineError::InvalidCursor(
                reason="invalid int cursor value",
              )
          }
        Some(@json.Json::String("bool")) =>
          match obj.get("v") {
            Some(@json.Json::True) => @driver.SqlValue::Bool(true)
            Some(@json.Json::False) => @driver.SqlValue::Bool(false)
            _ =>
              raise EngineError::InvalidCursor(
                reason="invalid bool cursor value",
              )
          }
        Some(@json.Json::String("float")) =>
          match obj.get("v") {
            Some(@json.Json::Number(f, ..)) => @driver.SqlValue::Float(f)
            _ =>
              raise EngineError::InvalidCursor(
                reason="invalid float cursor value",
              )
          }
        Some(@json.Json::String("dec")) =>
          match (obj.get("u"), obj.get("s")) {
            (Some(@json.Json::String(u)), Some(@json.Json::Number(s, ..))) =>
              @driver.SqlValue::decimal_from_unscaled(
                parse_decimal_bigint(u),
                scale=s.to_int(),
              )
            _ =>
              raise EngineError::InvalidCursor(
                reason="invalid decimal cursor value",
              )
          }
        _ => raise EngineError::InvalidCursor(reason="unknown cursor value tag")
      }
    _ =>
      raise EngineError::InvalidCursor(
        reason="cursor value must be JSON object",
      )
  }
}

///|
/// Encodes a `KeysetCursor` into a canonical opaque JSON string via `@text.json_text`.
pub fn KeysetCursor::encode_token(self : KeysetCursor) -> String {
  let root : Map[String, @json.Json] = Map([])
  root["anchor_id"] = @json.Json::string(self.anchor_id)
  root["anchor_only"] = @json.Json::boolean(self.anchor_only)
  let vals : Array[@json.Json] = []
  for pair in self.values {
    let entry : Map[String, @json.Json] = Map([])
    entry["c"] = @json.Json::string(pair.0)
    entry["val"] = sql_value_to_cursor_json(pair.1)
    vals.push(@json.Json::object(entry))
  }
  root["values"] = @json.Json::array(vals)
  @text.json_text(@text.json_with_sorted_keys(@json.Json::object(root)))
}

///|
/// Decodes an opaque cursor token string via `@text.parse_json_strict`.
pub fn KeysetCursor::decode_token(
  token : String,
) -> KeysetCursor raise EngineError {
  let j = @text.parse_json_strict(token) catch {
    err => raise EngineError::InvalidCursor(reason=err.to_string())
  }
  match j {
    @json.Json::Object(root) => {
      let anchor_id = match root.get("anchor_id") {
        Some(@json.Json::String(s)) => s
        _ => raise EngineError::InvalidCursor(reason="missing anchor_id")
      }
      let anchor_only = match root.get("anchor_only") {
        Some(@json.Json::True) => true
        Some(@json.Json::False) => false
        _ => raise EngineError::InvalidCursor(reason="missing anchor_only")
      }
      let values : Array[(String, @driver.SqlValue)] = []
      match root.get("values") {
        Some(@json.Json::Array(arr)) =>
          for item in arr {
            match item {
              @json.Json::Object(entry) => {
                let col = match entry.get("c") {
                  Some(@json.Json::String(s)) => s
                  _ =>
                    raise EngineError::InvalidCursor(
                      reason="missing cursor column name",
                    )
                }
                let v = match entry.get("val") {
                  Some(vj) => cursor_json_to_sql_value(vj)
                  None =>
                    raise EngineError::InvalidCursor(
                      reason="missing cursor column value",
                    )
                }
                values.push((col, v))
              }
              _ =>
                raise EngineError::InvalidCursor(
                  reason="cursor value entry must be object",
                )
            }
          }
        _ => raise EngineError::InvalidCursor(reason="missing values array")
      }
      { values: ReadOnlyArray::from_array(values), anchor_id, anchor_only, }
    }
    _ =>
      raise EngineError::InvalidCursor(
        reason="cursor token must be JSON object",
      )
  }
}

///|
/// Evaluates a pure caller/parameter-only `Expr` WITHOUT touching any database table rows
/// (returns `None` when the expression depends on row columns so Q12 stays `sql_count == 0`).
fn eval_pure_caller_expr(
  expr : @ontology.Expr,
  input : QueryInput,
) -> @driver.SqlValue? {
  match expr {
    @ontology.Expr::LitInt(n) => Some(@driver.SqlValue::Int(n))
    @ontology.Expr::LitString(s) => Some(@driver.SqlValue::Text(s))
    @ontology.Expr::LitBool(b) => Some(@driver.SqlValue::Bool(b))
    @ontology.Expr::LitNull => Some(@driver.SqlValue::Null)
    @ontology.Expr::LitDecimal(unscaled~, scale~) =>
      Some(
        @driver.SqlValue::decimal_from_unscaled(
          parse_decimal_bigint(unscaled),
          scale~,
        ),
      )
    @ontology.Expr::CallerId =>
      match input.caller_id {
        Some(cid) => Some(@driver.SqlValue::Text(cid))
        None => Some(@driver.SqlValue::Null)
      }
    @ontology.Expr::NowMs => Some(@driver.SqlValue::Int(input.now_ms))
    @ontology.Expr::Param(name) =>
      Some(input.params.get(name).unwrap_or(@driver.SqlValue::Null))
    @ontology.Expr::TargetCol(..)
    | @ontology.Expr::CauseCol(..)
    | @ontology.Expr::EntityCol(..)
    | @ontology.Expr::JoinCol(..)
    | @ontology.Expr::ArgField(_)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::CausePk
    | @ontology.Expr::VisibleOr(..) => None
    @ontology.Expr::Unary(op, inner) =>
      match eval_pure_caller_expr(inner, input) {
        None => None
        Some(v) =>
          match op {
            @ontology.UnaryOp::IsNull =>
              Some(@driver.SqlValue::Bool(v.is_null()))
            @ontology.UnaryOp::IsNotNull =>
              Some(@driver.SqlValue::Bool(!v.is_null()))
            @ontology.UnaryOp::Not =>
              match v {
                @driver.SqlValue::Bool(b) => Some(@driver.SqlValue::Bool(!b))
                _ => None
              }
            @ontology.UnaryOp::Neg
            | @ontology.UnaryOp::Abs
            | @ontology.UnaryOp::Substring(..) => None
          }
      }
    @ontology.Expr::Binary(op, lhs, rhs) =>
      match
        (eval_pure_caller_expr(lhs, input), eval_pure_caller_expr(rhs, input)) {
        (Some(lv), Some(rv)) =>
          match op {
            @ontology.BinaryOp::Eq =>
              if lv.is_null() || rv.is_null() {
                Some(@driver.SqlValue::Bool(false))
              } else {
                Some(@driver.SqlValue::Bool(lv == rv))
              }
            @ontology.BinaryOp::Neq =>
              if lv.is_null() || rv.is_null() {
                Some(@driver.SqlValue::Bool(false))
              } else {
                Some(@driver.SqlValue::Bool(lv != rv))
              }
            @ontology.BinaryOp::And =>
              match (lv, rv) {
                (@driver.SqlValue::Bool(a), @driver.SqlValue::Bool(b)) =>
                  Some(@driver.SqlValue::Bool(a && b))
                _ => None
              }
            @ontology.BinaryOp::Or =>
              match (lv, rv) {
                (@driver.SqlValue::Bool(a), @driver.SqlValue::Bool(b)) =>
                  Some(@driver.SqlValue::Bool(a || b))
                _ => None
              }
            @ontology.BinaryOp::Add
            | @ontology.BinaryOp::Sub
            | @ontology.BinaryOp::Mul
            | @ontology.BinaryOp::Div
            | @ontology.BinaryOp::Mod
            | @ontology.BinaryOp::Lt
            | @ontology.BinaryOp::Lte
            | @ontology.BinaryOp::Gt
            | @ontology.BinaryOp::Gte
            | @ontology.BinaryOp::Min
            | @ontology.BinaryOp::Max
            | @ontology.BinaryOp::Coalesce => None
          }
        _ => None
      }
    @ontology.Expr::IfElse(..) => None
  }
}

///|
/// Statically evaluates whether a `PolicyExpr` is definitely FALSE for the current caller
/// BEFORE touching any database row (`sql_count == 0`, `D-09.2` Q12).
/// Returns `Some(false)` when provably inapplicable, `Some(true)` when provably applicable,
/// or `None` when row-dependent (so conservatively treated as potentially applicable).
fn eval_policy_branch_for_caller_pre_sql(
  pe : @ontology.PolicyExpr,
  input : QueryInput,
) -> Bool? {
  match pe {
    @ontology.PolicyExpr::AllowAll => Some(true)
    @ontology.PolicyExpr::DenyAll | @ontology.PolicyExpr::OnlyToExclude =>
      Some(false)
    @ontology.PolicyExpr::OnlyBy(..)
    | @ontology.PolicyExpr::Has(..)
    | @ontology.PolicyExpr::IsLive(..)
    | @ontology.PolicyExpr::IsLiveEntity(..) => None
    @ontology.PolicyExpr::Predicate(expr) =>
      match eval_pure_caller_expr(expr, input) {
        Some(@driver.SqlValue::Bool(b)) => Some(b)
        Some(_) => Some(false)
        None => None
      }
    @ontology.PolicyExpr::And(a, b) =>
      match
        (
          eval_policy_branch_for_caller_pre_sql(a, input),
          eval_policy_branch_for_caller_pre_sql(b, input),
        ) {
        (Some(false), _) | (_, Some(false)) => Some(false)
        (Some(true), Some(true)) => Some(true)
        _ => None
      }
    @ontology.PolicyExpr::Or(a, b) =>
      match
        (
          eval_policy_branch_for_caller_pre_sql(a, input),
          eval_policy_branch_for_caller_pre_sql(b, input),
        ) {
        (Some(true), _) | (_, Some(true)) => Some(true)
        (Some(false), Some(false)) => Some(false)
        _ => None
      }
    @ontology.PolicyExpr::Not(inner) =>
      match eval_policy_branch_for_caller_pre_sql(inner, input) {
        Some(b) => Some(!b)
        None => None
      }
  }
}

///|
/// Checks whether `col` on `entity` is authorized for runtime optional filtering or
/// caller-chosen sorting BEFORE touching any table row (`sql_count == 0`, `D-09.2` Q12).
/// Rejects unknown columns, `Secret` columns, `CountOnly` entities, and any column not
/// authorized across the caller's potentially-active policy branches -> `FilterNotAllowed`.
fn Engine::authorize_optional_query_col_pre_sql(
  self : Engine,
  entity : String,
  cqp : @plan.CompiledQueryPlan,
  col : String,
  input : QueryInput,
) -> @ontology.ColumnValueType raise EngineError {
  if cqp.is_count_only {
    raise EngineError::FilterNotAllowed(col~)
  }
  if col == "id" {
    return @ontology.ColumnValueType::Text
  }
  let cr = @ontology.ColRef::new(entity, col)
  let cty = match self.entity_map.get(entity) {
    None => raise EngineError::FilterNotAllowed(col~)
    Some(spec) => {
      let mut found : @ontology.ColumnDecl? = None
      for c in spec.columns() {
        if c.name == col {
          found = Some(c)
          break
        }
      }
      match found {
        None => raise EngineError::FilterNotAllowed(col~)
        Some(cdecl) => {
          match cdecl.sensitivity {
            @ontology.FieldSensitivity::Secret =>
              raise EngineError::FilterNotAllowed(col~)
            @ontology.FieldSensitivity::Public
            | @ontology.FieldSensitivity::Personal(..) => ()
          }
          cdecl.value_type
        }
      }
    }
  }

  // Evaluate caller-active policies with ZERO SQL (`sql_count == 0`):
  // Keep every Allow/OnlyBy policy whose predicate is NOT provably `false` for this caller.
  let active_allow : Array[@ontology.PolicySpec] = []
  let mut has_any_allow_policy = false
  for pol in cqp.applicable_policies {
    match pol.mode {
      @ontology.PolicyMode::Allow | @ontology.PolicyMode::OnlyBy(..) => {
        has_any_allow_policy = true
        match eval_policy_branch_for_caller_pre_sql(pol.predicate, input) {
          Some(false) => ()
          Some(true) | None => active_allow.push(pol)
        }
      }
      @ontology.PolicyMode::CountOnly | @ontology.PolicyMode::OnlyToExclude =>
        ()
    }
  }
  if has_any_allow_policy {
    if active_allow.length() == 0 {
      raise EngineError::FilterNotAllowed(col~)
    }
    let mut any_shows_restricted = false
    for pol in active_allow {
      if pol.shows_cols.length() > 0 {
        any_shows_restricted = true
        break
      }
    }
    if any_shows_restricted {
      // Column MUST be present in the intersection of `shows_cols` of all active allow policies
      for pol in active_allow {
        if pol.shows_cols.length() == 0 {
          continue
        }
        let mut allowed = false
        for sc in pol.shows_cols {
          if sc == col {
            allowed = true
            break
          }
        }
        if !allowed {
          raise EngineError::FilterNotAllowed(col~)
        }
      }
    }
  }
  let _ = cr
  cty
}

///|
fn Engine::compile_and_bind_query(
  self : Engine,
  query_name : String,
  input : QueryInput,
) -> (
  @sql_compiler.CompiledReadQuery,
  Array[@driver.SqlValue],
  @ontology.QuerySpec,
  @plan.CompiledQueryPlan,
) raise EngineError {
  let q = match self.plan.query_spec(query_name) {
    Some(spec) => spec
    None => raise EngineError::UnknownQuery(name=query_name)
  }
  let cqp = match self.plan.compiled_query(query_name) {
    Some(cp) => cp
    None => raise EngineError::UnknownQuery(name=query_name)
  }

  // Q9 runtime belt-and-suspenders: CountOnly queries forbid cursor tokens and pagination limits (sql_count == 0)
  if cqp.is_count_only {
    if input.cursor is Some(_) {
      raise EngineError::InvalidCursor(
        reason="CountOnly query '\{query_name}' forbids cursor pagination (Q9)",
      )
    }
    if input.limit_override is Some(_) {
      raise EngineError::InvalidParam(
        name="limit",
        reason="CountOnly query '\{query_name}' forbids limit pagination (Q9)",
      )
    }
  }

  // Q12: Validate optional runtime filters and caller-chosen sort columns BEFORE touching any
  // table row (`sql_count == 0`, zero existence oracle!).
  let opt_filter_cols : Array[(String, @ontology.ColumnValueType)] = []
  let opt_filter_names : Array[String] = []
  for k, _ in input.optional_filters {
    opt_filter_names.push(k)
  }
  opt_filter_names.sort_by(String::lexical_compare)
  for col in opt_filter_names {
    let cty = self.authorize_optional_query_col_pre_sql(
      q.entity,
      cqp,
      col,
      input,
    )
    opt_filter_cols.push((col, cty))
  }
  let order_by_override : ReadOnlyArray[(String, @ontology.SortDir)]? = if input.optional_order_by.length() >
    0 {
    for ob in input.optional_order_by {
      let _ = self.authorize_optional_query_col_pre_sql(
        q.entity,
        cqp,
        ob.0,
        input,
      )
    }
    Some(ReadOnlyArray::from_array(input.optional_order_by))
  } else {
    None
  }

  // Validate required query parameters, OnlyBy non-null credential binding (Q6), & limit_override > 0
  for p in q.params {
    if p.required {
      match input.params.get(p.name) {
        None | Some(@driver.SqlValue::Null) =>
          raise EngineError::InvalidParam(
            name=p.name,
            reason="required query parameter missing or null for '\{query_name}'",
          )
        _ => ()
      }
    }
  }
  // Q6 + DEF-C40-04: Enforce non-null `OnlyBy` credential parameter ONLY when no disjunctive
  // non-OnlyBy `Allow` branch exists, using the exact resolved parameter name from `CompiledQueryPlan`.
  if !cqp.has_non_onlyby_allow {
    let ob_map : Map[String, String] = Map([])
    for pair in cqp.onlyby_param_bindings {
      ob_map[pair.0] = pair.1
    }
    for pol in cqp.applicable_policies {
      match pol.mode {
        @ontology.PolicyMode::OnlyBy(col~) => {
          let pname = ob_map.get(col).unwrap_or(col)
          match input.params.get(pname) {
            None | Some(@driver.SqlValue::Null) =>
              raise EngineError::InvalidParam(
                name=pname,
                reason="OnlyBy credential parameter '\{pname}' (for column '\{col}') must be provided and non-null (Q6)",
              )
            _ => ()
          }
        }
        @ontology.PolicyMode::Allow
        | @ontology.PolicyMode::OnlyToExclude
        | @ontology.PolicyMode::CountOnly => ()
      }
    }
  }
  match input.limit_override {
    Some(lim) =>
      if lim <= 0 {
        raise EngineError::InvalidParam(
          name="limit",
          reason="query limit must be > 0",
        )
      }
    None => ()
  }

  // Derive static cursor null mask from decoded `KeysetCursor`
  let eff_order_len = match order_by_override {
    Some(ov) => {
      let mut cnt : Int32 = 0
      for ob in ov {
        if ob.0 != "id" {
          cnt = cnt + 1
        }
      }
      cnt
    }
    None => cqp.effective_order_by.length()
  }
  let cursor_null_mask : ReadOnlyArray[Bool]? = match input.cursor {
    None => None
    Some(cur) =>
      if cqp.cursor_fallback_to_immutable_anchor || cur.anchor_only {
        Some(ReadOnlyArray::from_array([]))
      } else {
        if cur.values.length() != eff_order_len {
          raise EngineError::InvalidCursor(
            reason="cursor has \{cur.values.length()} sort values, expected \{eff_order_len} for query '\{query_name}'",
          )
        }
        let mask : Array[Bool] = []
        for i = 0; i < eff_order_len; i = i + 1 {
          mask.push(cur.values[i].1 == @driver.SqlValue::Null)
        }
        Some(ReadOnlyArray::from_array(mask))
      }
  }

  let compiled = @sql_compiler.compile_read_query(
    self.plan,
    q,
    cqp,
    cursor_null_mask~,
    limit_override=input.limit_override,
    optional_eq_filters=ReadOnlyArray::from_array(opt_filter_cols),
    order_by_override~,
  )

  // Bind every slot in exact `$1..$k` order produced by `compile_read_query`
  let bound : Array[@driver.SqlValue] = []
  for b in compiled.bindings {
    match b {
      @sql_compiler.QueryParamBinding::UserParam(name~, ..) =>
        bound.push(input.params.get(name).unwrap_or(@driver.SqlValue::Null))
      @sql_compiler.QueryParamBinding::OptionalFilterParam(col~, ..) =>
        bound.push(
          input.optional_filters.get(col).unwrap_or(@driver.SqlValue::Null),
        )
      @sql_compiler.QueryParamBinding::CallerId =>
        match input.caller_id {
          Some(cid) => bound.push(@driver.SqlValue::Text(cid))
          None => bound.push(@driver.SqlValue::Null)
        }
      @sql_compiler.QueryParamBinding::NowMs =>
        bound.push(@driver.SqlValue::Int(input.now_ms))
      @sql_compiler.QueryParamBinding::CursorCol(col_index~, ..) =>
        match input.cursor {
          Some(cur) =>
            if col_index >= 0 && col_index < cur.values.length() {
              bound.push(cur.values[col_index].1)
            } else {
              raise EngineError::InvalidCursor(
                reason="cursor column index \{col_index} out of bounds",
              )
            }
          None =>
            raise EngineError::InvalidCursor(
              reason="CursorCol binding without cursor",
            )
        }
      @sql_compiler.QueryParamBinding::CursorAnchorId =>
        match input.cursor {
          Some(cur) => bound.push(@driver.SqlValue::Text(cur.anchor_id))
          None =>
            raise EngineError::InvalidCursor(
              reason="CursorAnchorId binding without cursor",
            )
        }
      @sql_compiler.QueryParamBinding::QueryLimit(default_limit~) => {
        let lim = input.limit_override.unwrap_or(default_limit)
        if lim <= 0 {
          raise EngineError::InvalidParam(
            name="limit",
            reason="query limit must be > 0",
          )
        }
        bound.push(@driver.SqlValue::Int(lim.to_int64()))
      }
      @sql_compiler.QueryParamBinding::NearestVector(param_name~) =>
        match input.params.get(param_name) {
          Some(@driver.SqlValue::Text(vtxt)) =>
            bound.push(@driver.SqlValue::Text(vtxt))
          _ =>
            raise EngineError::InvalidParam(
              name=param_name,
              reason="Nearest query requires Text vector parameter '\{param_name}' (e.g. \"[0.1,0.2,...]\")",
            )
        }
      @sql_compiler.QueryParamBinding::NearestAnnK(ann_k~) =>
        bound.push(@driver.SqlValue::Int(ann_k.to_int64()))
      @sql_compiler.QueryParamBinding::NearestLimit(limit~) => {
        if limit <= 0 {
          raise EngineError::InvalidParam(
            name="limit",
            reason="Nearest query limit must be > 0",
          )
        }
        bound.push(@driver.SqlValue::Int(limit.to_int64()))
      }
    }
  }

  (compiled, bound, q, cqp)
}

///|
/// Compiles a read query and returns its exact `SqlPlanOp` and bound parameter array
/// without executing it (useful for `EXPLAIN (COSTS OFF)` and `PlanOpTag` verification).
pub fn Engine::compile_query_sql(
  self : Engine,
  query_name : String,
  input~ : QueryInput = QueryInput::new(),
) -> (@sql_compiler.SqlPlanOp, Array[@driver.SqlValue]) raise EngineError {
  let (compiled, bound, _, _) = self.compile_and_bind_query(query_name, input)
  (compiled.op, bound)
}

///|
/// Executes a declarative read-only query as a single parameterized `WITH ... SELECT`
/// directly on the non-transactional read connection (`tx_attempts == 0`,
/// `committed_tx == 0`, `sql_count == 1`, zero `_Change_` writes, `D-07.1..2`).
pub async fn Engine::query(
  self : Engine,
  query_name : String,
  input~ : QueryInput = QueryInput::new(),
) -> QueryResult raise EngineError {
  let (compiled, bound, q, cqp) = self.compile_and_bind_query(query_name, input)
  let raw_rows = self.driver.query(compiled.sql, bound) catch {
    err => raise map_non_tx_driver_error(err)
  }

  let out_count = compiled.output_cols.length()
  let out_rows : Array[ReadOnlyArray[(String, @driver.SqlValue)]] = []
  let mut last_cursor : KeysetCursor? = None

  for r_idx = 0; r_idx < raw_rows.length(); r_idx = r_idx + 1 {
    let r = raw_rows[r_idx]
    let pairs : Array[(String, @driver.SqlValue)] = []
    let limit_cols = if out_count <= r.values.length() {
      out_count
    } else {
      r.values.length()
    }
    for i = 0; i < limit_cols; i = i + 1 {
      pairs.push((compiled.output_cols[i], r.values[i]))
    }
    out_rows.push(ReadOnlyArray::from_array(pairs))

    // Construct next cursor from hidden `_cur_0 .. _cur_{m-1}, _cur_id[, _cur_erased]`
    // Never emit a cursor on CountOnly queries (`D-09.2` Q9).
    if !cqp.is_count_only &&
      r_idx == raw_rows.length() - 1 &&
      compiled.cursor_hidden_cols > 0 {
      let cur_vals : Array[(String, @driver.SqlValue)] = []
      let m = compiled.cursor_col_names.length()
      for i = 0; i < m; i = i + 1 {
        let v = r.get_at(out_count + i).unwrap_or(@driver.SqlValue::Null)
        cur_vals.push((compiled.cursor_col_names[i], v))
      }
      let anchor_id = match r.get_at(out_count + m) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      // Q13: Under Personal sort column fallback (`anchor_only`), preserve `(id, _erased)` anchor
      if compiled.cursor_has_erased {
        let erased_val = r
          .get_at(out_count + m + 1)
          .unwrap_or(@driver.SqlValue::Bool(false))
        cur_vals.push(("_erased", erased_val))
      }
      last_cursor = Some({
        values: ReadOnlyArray::from_array(cur_vals),
        anchor_id,
        anchor_only: compiled.anchor_only,
      })
    }
  }

  let eff_limit : Int32? = match input.limit_override {
    Some(l) => Some(l)
    None => q.limit
  }
  let next_cursor : KeysetCursor? = if cqp.is_count_only {
    None
  } else {
    match eff_limit {
      Some(lim) =>
        if out_rows.length() == lim && compiled.cursor_hidden_cols > 0 {
          last_cursor
        } else {
          None
        }
      None => None
    }
  }

  self.record_executed_op_tag(compiled.op.op_tag())
  {
    rows: ReadOnlyArray::from_array(out_rows),
    next_cursor,
    compiled_sql: compiled.sql,
    op_tag: compiled.op.op_tag(),
  }
}
