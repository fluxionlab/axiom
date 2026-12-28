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

  // Validate required query parameters & limit_override > 0 across all read modes (`DEF-C31-04`)
  for p in q.params {
    if p.required && !input.params.contains(p.name) {
      raise EngineError::InvalidParam(
        name=p.name,
        reason="required query parameter missing for '\{query_name}'",
      )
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
  let cursor_null_mask : ReadOnlyArray[Bool]? = match input.cursor {
    None => None
    Some(cur) =>
      if cqp.cursor_fallback_to_immutable_anchor || cur.anchor_only {
        Some(ReadOnlyArray::from_array([]))
      } else {
        let m = cqp.effective_order_by.length()
        if cur.values.length() != m {
          raise EngineError::InvalidCursor(
            reason="cursor has \{cur.values.length()} sort values, expected \{m} for query '\{query_name}'",
          )
        }
        let mask : Array[Bool] = []
        for i = 0; i < m; i = i + 1 {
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
  )

  // Bind every slot in exact `$1..$k` order produced by `compile_read_query`
  let bound : Array[@driver.SqlValue] = []
  for b in compiled.bindings {
    match b {
      @sql_compiler.QueryParamBinding::UserParam(name~, ..) =>
        bound.push(input.params.get(name).unwrap_or(@driver.SqlValue::Null))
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
  let (compiled, bound, q, _) = self.compile_and_bind_query(query_name, input)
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

    // Construct next cursor from hidden `_cur_0 .. _cur_{m-1}, _cur_id` columns on last row
    if r_idx == raw_rows.length() - 1 && compiled.cursor_hidden_cols > 0 {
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
  let next_cursor : KeysetCursor? = match eff_limit {
    Some(lim) =>
      if out_rows.length() == lim && compiled.cursor_hidden_cols > 0 {
        last_cursor
      } else {
        None
      }
    None => None
  }

  {
    rows: ReadOnlyArray::from_array(out_rows),
    next_cursor,
    compiled_sql: compiled.sql,
    op_tag: compiled.op.op_tag(),
  }
}
