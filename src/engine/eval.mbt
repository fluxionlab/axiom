///|
/// Flat Perceus-acyclic in-memory snapshot of PostgreSQL entity rows:
/// `tables[entity][row_id][col_name] = SqlValue`.
priv struct MemState {
  tables : Map[String, Map[String, Map[String, @driver.SqlValue]]]
  scoped_entities : Map[String, Bool]
  s0_ref : MemState?
  null_poisoned_add_cols : Map[(String, String, String), Bool]
}

///|
fn MemState::new() -> MemState {
  {
    tables: Map([]),
    scoped_entities: Map([]),
    s0_ref: None,
    null_poisoned_add_cols: Map([]),
  }
}

///|
fn MemState::clone(self : MemState) -> MemState {
  let out : Map[String, Map[String, Map[String, @driver.SqlValue]]] = Map([])
  for ent, rows in self.tables {
    let ent_copy : Map[String, Map[String, @driver.SqlValue]] = Map([])
    for rid, row in rows {
      let row_copy : Map[String, @driver.SqlValue] = Map([])
      for col, v in row {
        row_copy[col] = v
      }
      ent_copy[rid] = row_copy
    }
    out[ent] = ent_copy
  }
  let scoped_copy : Map[String, Bool] = Map([])
  for k, v in self.scoped_entities {
    scoped_copy[k] = v
  }
  let poisoned_copy : Map[(String, String, String), Bool] = Map([])
  for k, v in self.null_poisoned_add_cols {
    poisoned_copy[k] = v
  }
  let orig_s0 : MemState? = match self.s0_ref {
    Some(r) => Some(r)
    None => Some(self)
  }
  {
    tables: out,
    scoped_entities: scoped_copy,
    s0_ref: orig_s0,
    null_poisoned_add_cols: poisoned_copy,
  }
}

///|
fn MemState::remove_row(self : MemState, ent : String, rid : String) -> Unit {
  match self.tables.get(ent) {
    Some(rows) => {
      rows.remove(rid)
      let to_rm : Array[(String, String, String)] = []
      for k, _ in self.null_poisoned_add_cols {
        if k.0 == ent && k.1 == rid {
          to_rm.push(k)
        }
      }
      for k in to_rm {
        self.null_poisoned_add_cols.remove(k)
      }
    }
    None => ()
  }
}

///|
fn MemState::get_row(
  self : MemState,
  ent : String,
  rid : String,
) -> Map[String, @driver.SqlValue]? {
  match self.tables.get(ent) {
    Some(rows) => rows.get(rid)
    None => None
  }
}

///|
fn MemState::ensure_row(
  self : MemState,
  ent : String,
  rid : String,
) -> Map[String, @driver.SqlValue] {
  let ent_map = match self.tables.get(ent) {
    Some(m) => m
    None => {
      let m : Map[String, Map[String, @driver.SqlValue]] = Map([])
      self.tables[ent] = m
      m
    }
  }
  match ent_map.get(rid) {
    Some(r) => r
    None => {
      let r : Map[String, @driver.SqlValue] = Map([])
      r["id"] = @driver.SqlValue::Text(rid)
      ent_map[rid] = r
      r
    }
  }
}

///|
fn MemState::sorted_row_ids(self : MemState, ent : String) -> Array[String] {
  let ids : Array[String] = []
  match self.tables.get(ent) {
    Some(rows) =>
      for rid, _ in rows {
        ids.push(rid)
      }
    None => ()
  }
  ids.sort_by(String::lexical_compare)
  ids
}

///|
/// Evaluation context for closed `@ontology.Expr` and `@ontology.TransitionStmt`.
priv struct EvalCtx {
  own_ent : String
  own_pk : String
  cause_pk : String
  params : Map[String, @driver.SqlValue]
  array_params : Map[String, ArrayParam]
  param_types : Map[String, @ontology.ColumnValueType]
  arg_fields : Map[String, @driver.SqlValue]
  caller_id : String?
  now_ms : Int64
}

///|
fn expr_is_json_in_eval(
  expr : @ontology.Expr,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  param_types : Map[String, @ontology.ColumnValueType],
) -> Bool {
  match expr {
    @ontology.Expr::JsonObject(..) => true
    @ontology.Expr::TargetCol(entity~, col~)
    | @ontology.Expr::CauseCol(entity~, col~)
    | @ontology.Expr::EntityCol(entity~, col~, ..) =>
      match col_types.get(@ontology.ColRef::new(entity, col)) {
        Some(@ontology.ColumnValueType::Json) => true
        _ => false
      }
    @ontology.Expr::Param(name) =>
      match param_types.get(name) {
        Some(@ontology.ColumnValueType::Json) => true
        _ => false
      }
    @ontology.Expr::Binary(@ontology.BinaryOp::Coalesce, l, r) =>
      expr_is_json_in_eval(l, col_types, param_types) ||
      expr_is_json_in_eval(r, col_types, param_types)
    @ontology.Expr::IfElse(then_expr~, else_expr~, ..) =>
      expr_is_json_in_eval(then_expr, col_types, param_types) ||
      expr_is_json_in_eval(else_expr, col_types, param_types)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_is_json_in_eval(col_expr, col_types, param_types) ||
      expr_is_json_in_eval(fallback, col_types, param_types)
    _ => false
  }
}

///|
/// Converts an evaluated `SqlValue` into `@json.Json` for `Expr::JsonObject` Mode D evaluation,
/// matching PostgreSQL 18 `jsonb_build_object(...)` across scalar, numeric, nested JSON, bytes,
/// and NULL values (`F-09`, `D-05.4`, `#72`).
/// When `is_json_expr` is true, strictly parses and validates JSON text via
/// `parse_and_validate_json_param_strict` and propagates `EngineError::InvalidParam` instead
/// of silently coercing malformed, over-deep, or lone-surrogate values to JSON strings.
fn sql_value_to_expr_json(
  v : @driver.SqlValue,
  is_json_expr : Bool,
  field_name~ : String = "json",
) -> @json.Json raise EngineError {
  match v {
    @driver.SqlValue::Null => @json.Json::null()
    @driver.SqlValue::Text(s) =>
      if is_json_expr {
        parse_and_validate_json_param_strict(s, field_name, "Expr::JsonObject")
      } else {
        @json.Json::string(s)
      }
    @driver.SqlValue::Int(n) =>
      @json.Json::number(n.to_double(), repr=n.to_string())
    @driver.SqlValue::Bool(b) => @json.Json::boolean(b)
    @driver.SqlValue::Float(f) => @json.Json::number(f)
    @driver.SqlValue::Bytes(bs) => @json.Json::string(encode_bytes_pg_hex(bs))
    @driver.SqlValue::Decimal(_) =>
      match v.as_decimal_unscaled() {
        Some((u, sc)) => {
          let s = decimal_unscaled_to_pg_string(u, sc)
          @json.Json::number(0.0, repr=s)
        }
        None => @json.Json::null()
      }
  }
}

///|
/// Checked snapshot view enforcing `allowed_reads` and separating proven concrete
/// `base_cur` (`live_base_cells`) from `derived_cur` (`live_derived_cells`), while
/// recording observed reads (`obs_derived_reads`, `obs_base_reads`).
priv struct CheckedView {
  engine : Engine
  s0 : MemState
  base_cur : MemState
  derived_cur : MemState
  live_base_cells : Map[(String, String, String), Bool]
  live_derived_cells : Map[(String, String, String), Bool]
  allowed_reads : Map[@ontology.ColRef, Bool]?
  obs_derived_reads : Map[(String, String, String), Bool]
  obs_base_reads : Map[(String, String, String), Bool]
}

///|
fn CheckedView::read_cell(
  self : CheckedView,
  ent : String,
  rid : String,
  col : String,
) -> @driver.SqlValue raise EngineError {
  if col == "id" {
    let is_live = self.live_base_cells.contains((ent, rid, "id"))
    let st = if is_live { self.base_cur } else { self.s0 }
    return match st.get_row(ent, rid) {
      Some(row) => row.get("id").unwrap_or(@driver.SqlValue::Text(rid))
      None => @driver.SqlValue::Null
    }
  }
  let cr = @ontology.ColRef::new(ent, col)
  match self.allowed_reads {
    Some(allowed) =>
      if !allowed.contains(cr) {
        raise EngineError::SafetyViolation(
          kind="UNDECLARED_READ",
          detail="(\{ent}, \{col}) is not in allowed read set",
        )
      }
    None => ()
  }
  if self.engine.derived_defs.contains(cr) {
    self.obs_derived_reads[(ent, rid, col)] = true
    let is_live = self.live_derived_cells.contains((ent, rid, col)) ||
      self.live_derived_cells.contains((ent, "*", col))
    let st = if is_live { self.derived_cur } else { self.s0 }
    eval_cell_on_state(self.engine, st, ent, rid, col)
  } else {
    self.obs_base_reads[(ent, rid, col)] = true
    let is_live = self.live_base_cells.contains((ent, rid, col))
    let st = if is_live { self.base_cur } else { self.s0 }
    eval_cell_on_state(self.engine, st, ent, rid, col)
  }
}

///|
/// Evaluates a single cell `(ent, rid, col)` on `st`, recursively computing any derived
/// column via `SameRowScalar`, `GroupAggregate`, `Lookup`, `Extremum`, or `KeyedProjection`.
fn eval_cell_on_state(
  engine : Engine,
  st : MemState,
  ent : String,
  rid : String,
  col : String,
) -> @driver.SqlValue raise EngineError {
  if col == "id" {
    return match st.get_row(ent, rid) {
      Some(row) => row.get("id").unwrap_or(@driver.SqlValue::Text(rid))
      None => @driver.SqlValue::Null
    }
  }
  let cr = @ontology.ColRef::new(ent, col)
  match engine.derived_defs.get(cr) {
    Some(def) => eval_derived_def_on_state(engine, st, ent, rid, col, def)
    None =>
      match st.get_row(ent, rid) {
        Some(row) => row.get(col).unwrap_or(@driver.SqlValue::Null)
        None => @driver.SqlValue::Null
      }
  }
}

///|
fn eval_expr_on_single_state(
  engine : Engine,
  st : MemState,
  expr : @ontology.Expr,
  own_ent : String,
  own_pk : String,
  same_row_only~ : Bool = false,
  target_div_scale~ : Int32? = None,
) -> @driver.SqlValue raise EngineError {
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
    @ontology.Expr::TargetPk => @driver.SqlValue::Text(own_pk)
    @ontology.Expr::TargetVersion =>
      eval_cell_on_state(engine, st, own_ent, own_pk, "_version")
    @ontology.Expr::TargetCol(entity~, col~) => {
      if same_row_only && entity != own_ent {
        raise EngineError::SafetyViolation(
          kind="SAME_ROW_SCALAR_CROSS_ROW_READ",
          detail="(\{entity}, \{own_pk}) != (\{own_ent}, \{own_pk})",
        )
      }
      eval_cell_on_state(engine, st, entity, own_pk, col)
    }
    @ontology.Expr::EntityCol(entity~, row_id_expr~, col~) => {
      let rid_v = eval_expr_on_single_state(
        engine,
        st,
        row_id_expr,
        own_ent,
        own_pk,
        same_row_only~,
      )
      match sql_value_as_string(rid_v) {
        None => @driver.SqlValue::Null
        Some(target_rid) => {
          if same_row_only && (entity != own_ent || target_rid != own_pk) {
            raise EngineError::SafetyViolation(
              kind="SAME_ROW_SCALAR_CROSS_ROW_READ",
              detail="(\{entity}, \{target_rid}) != (\{own_ent}, \{own_pk})",
            )
          }
          eval_cell_on_state(engine, st, entity, target_rid, col)
        }
      }
    }
    @ontology.Expr::Unary(op, inner) => {
      let inner_div_scale = match op {
        @ontology.UnaryOp::Neg | @ontology.UnaryOp::Abs => target_div_scale
        _ => None
      }
      let v = eval_expr_on_single_state(
        engine,
        st,
        inner,
        own_ent,
        own_pk,
        same_row_only~,
        target_div_scale=inner_div_scale,
      )
      eval_unary_op(op, v)
    }
    @ontology.Expr::Binary(op, lhs, rhs) =>
      match op {
        @ontology.BinaryOp::And => {
          let lv = eval_expr_on_single_state(
            engine,
            st,
            lhs,
            own_ent,
            own_pk,
            same_row_only~,
          )
          match sql_value_as_bool(lv) {
            Some(false) => @driver.SqlValue::Bool(false)
            Some(true) => {
              let rv = eval_expr_on_single_state(
                engine,
                st,
                rhs,
                own_ent,
                own_pk,
                same_row_only~,
              )
              match sql_value_as_bool(rv) {
                Some(b) => @driver.SqlValue::Bool(b)
                None => @driver.SqlValue::Null
              }
            }
            None => {
              let rv = eval_expr_on_single_state(
                engine,
                st,
                rhs,
                own_ent,
                own_pk,
                same_row_only~,
              )
              match sql_value_as_bool(rv) {
                Some(false) => @driver.SqlValue::Bool(false)
                _ => @driver.SqlValue::Null
              }
            }
          }
        }
        @ontology.BinaryOp::Or => {
          let lv = eval_expr_on_single_state(
            engine,
            st,
            lhs,
            own_ent,
            own_pk,
            same_row_only~,
          )
          match sql_value_as_bool(lv) {
            Some(true) => @driver.SqlValue::Bool(true)
            Some(false) => {
              let rv = eval_expr_on_single_state(
                engine,
                st,
                rhs,
                own_ent,
                own_pk,
                same_row_only~,
              )
              match sql_value_as_bool(rv) {
                Some(b) => @driver.SqlValue::Bool(b)
                None => @driver.SqlValue::Null
              }
            }
            None => {
              let rv = eval_expr_on_single_state(
                engine,
                st,
                rhs,
                own_ent,
                own_pk,
                same_row_only~,
              )
              match sql_value_as_bool(rv) {
                Some(true) => @driver.SqlValue::Bool(true)
                _ => @driver.SqlValue::Null
              }
            }
          }
        }
        @ontology.BinaryOp::Coalesce => {
          let lv = eval_expr_on_single_state(
            engine,
            st,
            lhs,
            own_ent,
            own_pk,
            same_row_only~,
            target_div_scale~,
          )
          if !lv.is_null() {
            lv
          } else {
            eval_expr_on_single_state(
              engine,
              st,
              rhs,
              own_ent,
              own_pk,
              same_row_only~,
              target_div_scale~,
            )
          }
        }
        _ => {
          let lv = eval_expr_on_single_state(
            engine,
            st,
            lhs,
            own_ent,
            own_pk,
            same_row_only~,
          )
          let rv = eval_expr_on_single_state(
            engine,
            st,
            rhs,
            own_ent,
            own_pk,
            same_row_only~,
          )
          eval_binary_op(op, lv, rv, target_div_scale~)
        }
      }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      let cv = eval_expr_on_single_state(
        engine,
        st,
        cond,
        own_ent,
        own_pk,
        same_row_only~,
      )
      if sql_value_as_bool(cv) == Some(true) {
        eval_expr_on_single_state(
          engine,
          st,
          then_expr,
          own_ent,
          own_pk,
          same_row_only~,
          target_div_scale~,
        )
      } else {
        eval_expr_on_single_state(
          engine,
          st,
          else_expr,
          own_ent,
          own_pk,
          same_row_only~,
          target_div_scale~,
        )
      }
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      // Write-side Mode D Fail-Closed parity with Mode C `compile_expr_sql` (`C-05`):
      // write-side evaluation carries no read-policy authorization map, so any `col_expr`
      // referencing a table column ALWAYS evaluates to `fallback`.
      if visible_or_expr_is_authorized_in_eval(col_expr) {
        eval_expr_on_single_state(
          engine,
          st,
          col_expr,
          own_ent,
          own_pk,
          same_row_only~,
          target_div_scale~,
        )
      } else {
        eval_expr_on_single_state(
          engine,
          st,
          fallback,
          own_ent,
          own_pk,
          same_row_only~,
          target_div_scale~,
        )
      }
    @ontology.Expr::RoundDiv(lhs~, rhs~, rounding~, out_scale~) => {
      let lv = eval_expr_on_single_state(
        engine,
        st,
        lhs,
        own_ent,
        own_pk,
        same_row_only~,
      )
      let rv = eval_expr_on_single_state(
        engine,
        st,
        rhs,
        own_ent,
        own_pk,
        same_row_only~,
      )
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
    @ontology.Expr::JsonObject(fields~) => {
      let obj : Map[String, @json.Json] = Map([])
      let empty_pt : Map[String, @ontology.ColumnValueType] = Map([])
      for kv in fields {
        let v = eval_expr_on_single_state(
          engine,
          st,
          kv.1,
          own_ent,
          own_pk,
          same_row_only~,
        )
        let is_j = expr_is_json_in_eval(kv.1, engine.col_types, empty_pt)
        obj[kv.0] = sql_value_to_expr_json(v, is_j, field_name=kv.0)
      }
      @driver.SqlValue::Text(
        @text.json_text(@text.json_with_sorted_keys(@json.Json::object(obj))),
      )
    }
    @ontology.Expr::StartsWith(expr=inner, prefix~) => {
      let lv = eval_expr_on_single_state(
        engine,
        st,
        inner,
        own_ent,
        own_pk,
        same_row_only~,
      )
      let rv = eval_expr_on_single_state(
        engine,
        st,
        prefix,
        own_ent,
        own_pk,
        same_row_only~,
      )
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
    _ => @driver.SqlValue::Null
  }
}

///|
fn eval_derived_def_on_state(
  engine : Engine,
  st : MemState,
  host_ent : String,
  host_rid : String,
  dcol : String,
  def : @ontology.DerivedDef,
) -> @driver.SqlValue raise EngineError {
  match def {
    @ontology.DerivedDef::SameRowScalar(expr~) => {
      let target_div_scale = match
        engine.col_types.get(@ontology.ColRef::new(host_ent, dcol)) {
        Some(@ontology.ColumnValueType::Decimal(scale~, ..)) => Some(scale)
        _ => None
      }
      let raw = eval_expr_on_single_state(
        engine,
        st,
        expr,
        host_ent,
        host_rid,
        same_row_only=true,
        target_div_scale~,
      )
      match engine.col_types.get(@ontology.ColRef::new(host_ent, dcol)) {
        Some(@ontology.ColumnValueType::Decimal(scale~, ..)) =>
          match sql_value_as_decimal_pair(raw) {
            Some((u, s)) =>
              if s == scale {
                @driver.SqlValue::decimal_from_unscaled(u, scale~)
              } else {
                decimal_div_round_bigint(
                  u,
                  s,
                  1L,
                  scale,
                  @ontology.RoundingMode::HalfUp,
                )
              }
            None => raw
          }
        _ => raw
      }
    }
    @ontology.DerivedDef::GroupAggregate(
      source_entity~,
      group_by_fks~,
      agg~,
      filter~,
    ) => {
      // When `source_entity` was loaded with an indexed WHERE scope, PostgreSQL already holds
      // the exact materialized aggregate on `s0[host_ent][host_rid][dcol]`; evaluate via
      // `s0_materialized + sum_{touched r}(contrib(st, r) - contrib(s0, r))` in O(|touched|).
      if st.scoped_entities.contains(source_entity) &&
        group_by_fks.length() == 1 &&
        (match agg {
          @ontology.AggOp::Count | @ontology.AggOp::Sum(_) => true
          _ => false
        }) {
        let is_dec = match
          engine.col_types.get(@ontology.ColRef::new(host_ent, dcol)) {
          Some(@ontology.ColumnValueType::Decimal(..)) => true
          _ => false
        }
        let default_zero = match
          engine.col_types.get(@ontology.ColRef::new(host_ent, dcol)) {
          Some(@ontology.ColumnValueType::Decimal(scale~, ..)) =>
            @driver.SqlValue::decimal_from_unscaled(
              @bigint.BigInt::from_int(0),
              scale~,
            )
          _ => @driver.SqlValue::Int(0L)
        }
        match st.s0_ref {
          None =>
            match st.get_row(host_ent, host_rid) {
              Some(hrow) =>
                match hrow.get(dcol) {
                  Some(v) =>
                    if v.is_null() {
                      return default_zero
                    } else {
                      return v
                    }
                  None => return default_zero
                }
              None => return default_zero
            }
          Some(orig_s0) =>
            match orig_s0.get_row(host_ent, host_rid) {
              Some(s0_hrow) => {
                let base_v = match s0_hrow.get(dcol) {
                  Some(v) => if v.is_null() { default_zero } else { v }
                  None => default_zero
                }
                let fk = group_by_fks[0]
                let parent_key = if fk.parent_ref_col == "id" {
                  @driver.SqlValue::Text(host_rid)
                } else {
                  eval_cell_on_state(
                    engine,
                    st,
                    host_ent,
                    host_rid,
                    fk.parent_ref_col,
                  )
                }
                let seen_src : Map[String, Bool] = Map([])
                let touched_src : Array[String] = []
                for snap in [orig_s0, st] {
                  for sid in snap.sorted_row_ids(source_entity) {
                    if !seen_src.contains(sid) {
                      seen_src[sid] = true
                      touched_src.push(sid)
                    }
                  }
                }
                fn contrib_on(
                  snap : MemState,
                  sid : String,
                ) -> @driver.SqlValue? raise EngineError {
                  if snap.get_row(source_entity, sid) is None {
                    return None
                  }
                  let sv = eval_cell_on_state(
                    engine,
                    snap,
                    source_entity,
                    sid,
                    fk.child_fk_col,
                  )
                  if sv.is_null() ||
                    parent_key.is_null() ||
                    !sql_value_eq_semantic(sv, parent_key) {
                    return None
                  }
                  match filter {
                    Some(f) => {
                      let fv = eval_expr_on_single_state(
                        engine, snap, f, source_entity, sid,
                      )
                      if sql_value_as_bool(fv) != Some(true) {
                        return None
                      }
                    }
                    None => ()
                  }
                  match agg {
                    @ontology.AggOp::Count => Some(@driver.SqlValue::Int(1L))
                    @ontology.AggOp::Sum(expr) => {
                      let ev = eval_expr_on_single_state(
                        engine, snap, expr, source_entity, sid,
                      )
                      if ev.is_null() {
                        None
                      } else {
                        Some(ev)
                      }
                    }
                    _ => None
                  }
                }
                if is_dec {
                  let target_scale = match
                    engine.col_types.get(@ontology.ColRef::new(host_ent, dcol)) {
                    Some(@ontology.ColumnValueType::Decimal(scale~, ..)) =>
                      scale
                    _ => 0
                  }
                  let init_dec = match sql_value_as_decimal_pair(base_v) {
                    Some(p) => p
                    None => (@bigint.BigInt::from_int(0), target_scale)
                  }
                  let mut acc_u = init_dec.0
                  let mut acc_sc = init_dec.1
                  for sid in touched_src {
                    match contrib_on(orig_s0, sid) {
                      Some(ov) =>
                        match sql_value_as_decimal_pair(ov) {
                          Some((u, sc)) => {
                            let (nu, nsc) = decimal_add(acc_u, acc_sc, -u, sc)
                            acc_u = nu
                            acc_sc = nsc
                          }
                          None => ()
                        }
                      None => ()
                    }
                    match contrib_on(st, sid) {
                      Some(nv) =>
                        match sql_value_as_decimal_pair(nv) {
                          Some((u, sc)) => {
                            let (nu, nsc) = decimal_add(acc_u, acc_sc, u, sc)
                            acc_u = nu
                            acc_sc = nsc
                          }
                          None => ()
                        }
                      None => ()
                    }
                  }
                  if acc_sc == target_scale {
                    return @driver.SqlValue::decimal_from_unscaled(
                      acc_u,
                      scale=target_scale,
                    )
                  } else {
                    return decimal_div_round_bigint(
                      acc_u,
                      acc_sc,
                      1L,
                      target_scale,
                      @ontology.RoundingMode::HalfUp,
                    )
                  }
                } else {
                  let mut acc_i = sql_value_as_int64(base_v).unwrap_or(0L)
                  for sid in touched_src {
                    match contrib_on(orig_s0, sid) {
                      Some(ov) =>
                        acc_i = acc_i - sql_value_as_int64(ov).unwrap_or(0L)
                      None => ()
                    }
                    match contrib_on(st, sid) {
                      Some(nv) =>
                        acc_i = acc_i + sql_value_as_int64(nv).unwrap_or(0L)
                      None => ()
                    }
                  }
                  return @driver.SqlValue::Int(acc_i)
                }
              }
              None => ()
            }
        }
      }
      // Resolve parent group key tuple on host row
      let parent_keys : Array[@driver.SqlValue] = []
      for fk in group_by_fks {
        let pv = if fk.parent_ref_col == "id" {
          @driver.SqlValue::Text(host_rid)
        } else {
          eval_cell_on_state(engine, st, host_ent, host_rid, fk.parent_ref_col)
        }
        parent_keys.push(pv)
      }
      let src_ids = st.sorted_row_ids(source_entity)
      // Helper: checks if source row `sid` matches `group_by_fks` and optional `filter`.
      fn src_row_matches_group(sid : String) -> Bool raise EngineError {
        for i = 0; i < group_by_fks.length(); i = i + 1 {
          let sv = eval_cell_on_state(
            engine,
            st,
            source_entity,
            sid,
            group_by_fks[i].child_fk_col,
          )
          if sv.is_null() ||
            parent_keys[i].is_null() ||
            !sql_value_eq_semantic(sv, parent_keys[i]) {
            return false
          }
        }
        match filter {
          Some(f) => {
            let fv = eval_expr_on_single_state(
              engine, st, f, source_entity, sid,
            )
            if sql_value_as_bool(fv) != Some(true) {
              return false
            }
          }
          None => ()
        }
        true
      }

      let host_col_ty = engine.col_types
        .get(@ontology.ColRef::new(host_ent, dcol))
        .unwrap_or(@ontology.ColumnValueType::Int64)

      match agg {
        @ontology.AggOp::Count => {
          let mut cnt : Int64 = 0L
          for sid in src_ids {
            if src_row_matches_group(sid) {
              cnt = cnt + 1L
            }
          }
          @driver.SqlValue::Int(cnt)
        }
        @ontology.AggOp::Sum(expr) => {
          let mut int_sum : Int64 = 0L
          let mut dec_sum : (@bigint.BigInt, Int32)? = None
          for sid in src_ids {
            if !src_row_matches_group(sid) {
              continue
            }
            let ev = eval_expr_on_single_state(
              engine, st, expr, source_entity, sid,
            )
            match ev {
              @driver.SqlValue::Null => ()
              @driver.SqlValue::Int(n) =>
                match host_col_ty {
                  @ontology.ColumnValueType::Decimal(..) => {
                    let u = @bigint.BigInt::from_int64(n)
                    match dec_sum {
                      None => dec_sum = Some((u, 0))
                      Some((au, asc)) =>
                        dec_sum = Some(decimal_add(au, asc, u, 0))
                    }
                  }
                  _ => int_sum = int_sum + n
                }
              _ =>
                match ev.as_decimal_unscaled() {
                  Some((u, sc)) =>
                    match dec_sum {
                      None => dec_sum = Some((u, sc))
                      Some((au, asc)) =>
                        dec_sum = Some(decimal_add(au, asc, u, sc))
                    }
                  None => ()
                }
            }
          }
          match host_col_ty {
            @ontology.ColumnValueType::Decimal(scale~, ..) =>
              match dec_sum {
                Some((u, sc)) =>
                  if sc == scale {
                    @driver.SqlValue::decimal_from_unscaled(u, scale~)
                  } else {
                    decimal_div_round_bigint(
                      u,
                      sc,
                      1L,
                      scale,
                      @ontology.RoundingMode::HalfUp,
                    )
                  }
                None =>
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(0),
                    scale~,
                  )
              }
            _ =>
              match dec_sum {
                Some((u, sc)) =>
                  @driver.SqlValue::decimal_from_unscaled(u, scale=sc)
                None => @driver.SqlValue::Int(int_sum)
              }
          }
        }
        @ontology.AggOp::Average(expr~, rounding~, out_scale~, ..) => {
          let mut sum_u = @bigint.BigInt::from_int(0)
          let mut sum_sc : Int32 = 0
          let mut cnt : Int64 = 0L
          for sid in src_ids {
            if !src_row_matches_group(sid) {
              continue
            }
            let ev = eval_expr_on_single_state(
              engine, st, expr, source_entity, sid,
            )
            match sql_value_as_decimal_pair(ev) {
              Some((u, sc)) => {
                let (nu, nsc) = decimal_add(sum_u, sum_sc, u, sc)
                sum_u = nu
                sum_sc = nsc
                cnt = cnt + 1L
              }
              None => ()
            }
          }
          decimal_div_round_bigint(sum_u, sum_sc, cnt, out_scale, rounding)
        }
        @ontology.AggOp::WeightedSum(value~, weight~) => {
          let mut sum_u = @bigint.BigInt::from_int(0)
          let mut sum_sc : Int32 = 0
          for sid in src_ids {
            if !src_row_matches_group(sid) {
              continue
            }
            let vv = eval_expr_on_single_state(
              engine, st, value, source_entity, sid,
            )
            let wv = eval_expr_on_single_state(
              engine, st, weight, source_entity, sid,
            )
            match
              (sql_value_as_decimal_pair(vv), sql_value_as_decimal_pair(wv)) {
              (Some((vu, vs)), Some((wu, ws))) => {
                let (nu, nsc) = decimal_add(sum_u, sum_sc, vu * wu, vs + ws)
                sum_u = nu
                sum_sc = nsc
              }
              _ => ()
            }
          }
          match host_col_ty {
            @ontology.ColumnValueType::Decimal(scale~, ..) =>
              if sum_sc == scale {
                @driver.SqlValue::decimal_from_unscaled(sum_u, scale~)
              } else {
                decimal_div_round_bigint(
                  sum_u,
                  sum_sc,
                  1L,
                  scale,
                  @ontology.RoundingMode::HalfUp,
                )
              }
            _ => {
              let rounded = decimal_div_round_bigint(
                sum_u,
                sum_sc,
                1L,
                0,
                @ontology.RoundingMode::HalfUp,
              )
              @driver.SqlValue::Int(sql_value_as_int64(rounded).unwrap_or(0L))
            }
          }
        }
        @ontology.AggOp::Any(expr) => {
          let mut any_true = false
          for sid in src_ids {
            if !src_row_matches_group(sid) {
              continue
            }
            let ev = eval_expr_on_single_state(
              engine, st, expr, source_entity, sid,
            )
            if sql_value_as_bool(ev) == Some(true) {
              any_true = true
              break
            }
          }
          @driver.SqlValue::Bool(any_true)
        }
        @ontology.AggOp::Every(expr) => {
          let mut all_true = true
          for sid in src_ids {
            if !src_row_matches_group(sid) {
              continue
            }
            let ev = eval_expr_on_single_state(
              engine, st, expr, source_entity, sid,
            )
            if sql_value_as_bool(ev) != Some(true) {
              all_true = false
              break
            }
          }
          @driver.SqlValue::Bool(all_true)
        }
      }
    }
    @ontology.DerivedDef::Extremum(
      source_entity~,
      group_by_fks~,
      kind~,
      order_col~,
      value_col~,
      filter~,
    ) => {
      let parent_keys : Array[@driver.SqlValue] = []
      for fk in group_by_fks {
        let pv = if fk.parent_ref_col == "id" {
          @driver.SqlValue::Text(host_rid)
        } else {
          eval_cell_on_state(engine, st, host_ent, host_rid, fk.parent_ref_col)
        }
        parent_keys.push(pv)
      }
      let src_ids = st.sorted_row_ids(source_entity)
      let mut best_sid : String? = None
      let mut best_ord : @driver.SqlValue = @driver.SqlValue::Null
      for sid in src_ids {
        let mut matched = true
        for i = 0; i < group_by_fks.length(); i = i + 1 {
          let sv = eval_cell_on_state(
            engine,
            st,
            source_entity,
            sid,
            group_by_fks[i].child_fk_col,
          )
          if sv.is_null() ||
            parent_keys[i].is_null() ||
            !sql_value_eq_semantic(sv, parent_keys[i]) {
            matched = false
            break
          }
        }
        if !matched {
          continue
        }
        match filter {
          Some(f) => {
            let fv = eval_expr_on_single_state(
              engine, st, f, source_entity, sid,
            )
            if sql_value_as_bool(fv) != Some(true) {
              continue
            }
          }
          None => ()
        }
        let ord_v = eval_cell_on_state(
          engine, st, source_entity, sid, order_col,
        )
        let beats = match best_sid {
          None => true
          Some(_) =>
            match kind {
              // Latest = DESC NULLS LAST, id ASC
              @ontology.ExtremumKind::Latest =>
                if ord_v.is_null() {
                  false
                } else if best_ord.is_null() {
                  true
                } else {
                  sql_value_compare_semantic(ord_v, best_ord) > 0
                }
              // Earliest = ASC NULLS FIRST, id ASC
              @ontology.ExtremumKind::Earliest =>
                if best_ord.is_null() {
                  false
                } else if ord_v.is_null() {
                  true
                } else {
                  sql_value_compare_semantic(ord_v, best_ord) < 0
                }
            }
        }
        if beats {
          best_sid = Some(sid)
          best_ord = ord_v
        }
      }
      match best_sid {
        Some(sid) =>
          eval_cell_on_state(engine, st, source_entity, sid, value_col)
        None => @driver.SqlValue::Null
      }
    }
    @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, target_col~) => {
      // When `target_entity` was loaded with an indexed `WHERE` scope (e.g., `ReadCommitted + Shared`
      // `UnifiedPrelockPhase` only prelocked the new pointer target, never old/sibling targets) or
      // omitted as strictly read-only, use PostgreSQL-materialized `s0[host_ent][host_rid][dcol]`
      // for `s0` reads and unchanged-pointer `nxt` rows (`DEF-M03-S2-01`), while evaluating
      // loaded/modified/deleted targets in `st`/`orig_s0` exactly.
      let target_is_scoped = st.scoped_entities.contains(target_entity) ||
        !st.tables.contains(target_entity)
      if target_is_scoped {
        match st.s0_ref {
          None =>
            match st.get_row(host_ent, host_rid) {
              Some(hrow) =>
                return hrow.get(dcol).unwrap_or(@driver.SqlValue::Null)
              None => return @driver.SqlValue::Null
            }
          Some(orig_s0) => {
            let ptr_v = eval_cell_on_state(
              engine,
              st,
              host_ent,
              host_rid,
              pointer_fk.child_fk_col,
            )
            if ptr_v.is_null() {
              return @driver.SqlValue::Null
            }
            if pointer_fk.parent_ref_col == "id" {
              match sql_value_as_string(ptr_v) {
                Some(target_pk) =>
                  if st.get_row(target_entity, target_pk) is Some(_) {
                    return eval_cell_on_state(
                      engine, st, target_entity, target_pk, target_col,
                    )
                  } else if orig_s0.get_row(target_entity, target_pk) is Some(_) {
                    return @driver.SqlValue::Null
                  } else {
                    match orig_s0.get_row(host_ent, host_rid) {
                      Some(orig_hrow) => {
                        let orig_ptr = orig_hrow
                          .get(pointer_fk.child_fk_col)
                          .unwrap_or(@driver.SqlValue::Null)
                        if !orig_ptr.is_null() &&
                          sql_value_eq_semantic(orig_ptr, ptr_v) {
                          return orig_hrow
                            .get(dcol)
                            .unwrap_or(@driver.SqlValue::Null)
                        }
                      }
                      None => ()
                    }
                    return @driver.SqlValue::Null
                  }
                None => return @driver.SqlValue::Null
              }
            } else {
              for tid in st.sorted_row_ids(target_entity) {
                let tv = eval_cell_on_state(
                  engine,
                  st,
                  target_entity,
                  tid,
                  pointer_fk.parent_ref_col,
                )
                if !tv.is_null() && sql_value_eq_semantic(tv, ptr_v) {
                  return eval_cell_on_state(
                    engine, st, target_entity, tid, target_col,
                  )
                }
              }
              for tid in orig_s0.sorted_row_ids(target_entity) {
                let tv = eval_cell_on_state(
                  engine,
                  orig_s0,
                  target_entity,
                  tid,
                  pointer_fk.parent_ref_col,
                )
                if !tv.is_null() && sql_value_eq_semantic(tv, ptr_v) {
                  return @driver.SqlValue::Null
                }
              }
              match orig_s0.get_row(host_ent, host_rid) {
                Some(orig_hrow) => {
                  let orig_ptr = orig_hrow
                    .get(pointer_fk.child_fk_col)
                    .unwrap_or(@driver.SqlValue::Null)
                  if !orig_ptr.is_null() &&
                    sql_value_eq_semantic(orig_ptr, ptr_v) {
                    return orig_hrow.get(dcol).unwrap_or(@driver.SqlValue::Null)
                  }
                }
                None => ()
              }
              return @driver.SqlValue::Null
            }
          }
        }
      }
      let ptr_v = eval_cell_on_state(
        engine,
        st,
        host_ent,
        host_rid,
        pointer_fk.child_fk_col,
      )
      if ptr_v.is_null() {
        return @driver.SqlValue::Null
      }
      if pointer_fk.parent_ref_col == "id" {
        match sql_value_as_string(ptr_v) {
          Some(target_pk) =>
            eval_cell_on_state(engine, st, target_entity, target_pk, target_col)
          None => @driver.SqlValue::Null
        }
      } else {
        for tid in st.sorted_row_ids(target_entity) {
          let tv = eval_cell_on_state(
            engine,
            st,
            target_entity,
            tid,
            pointer_fk.parent_ref_col,
          )
          if !tv.is_null() && sql_value_eq_semantic(tv, ptr_v) {
            return eval_cell_on_state(
              engine, st, target_entity, tid, target_col,
            )
          }
        }
        @driver.SqlValue::Null
      }
    }
    @ontology.DerivedDef::KeyedProjection(
      source_entity~,
      key_cols~,
      value_expr~,
      reducer~,
      filter~,
      extra_sources~,
    ) => {
      // Extract host natural key values from `(host_ent, host_rid)`
      let host_keys : Array[@driver.SqlValue] = []
      for kc in key_cols {
        let hv = if kc == "id" {
          @driver.SqlValue::Text(host_rid)
        } else {
          eval_cell_on_state(engine, st, host_ent, host_rid, kc)
        }
        if hv.is_null() {
          return @driver.SqlValue::Null
        }
        host_keys.push(hv)
      }
      let host_col_ty = engine.col_types
        .get(@ontology.ColRef::new(host_ent, dcol))
        .unwrap_or(@ontology.ColumnValueType::Int64)
      let streams : Array[
        (String, @ontology.Expr, @ontology.ProjectionReducer?, @ontology.Expr?),
      ] = [(source_entity, value_expr, reducer, filter)]
      for es in extra_sources {
        streams.push((es.source_entity, es.value_expr, es.reducer, es.filter))
      }
      fn src_row_matches_kp(
        src_ent : String,
        sid : String,
        flt : @ontology.Expr?,
      ) -> Bool raise EngineError {
        for ki = 0; ki < key_cols.length(); ki = ki + 1 {
          let kc = key_cols[ki]
          let sv = if kc == "id" {
            @driver.SqlValue::Text(sid)
          } else {
            eval_cell_on_state(engine, st, src_ent, sid, kc)
          }
          if sv.is_null() || !sql_value_eq_semantic(sv, host_keys[ki]) {
            return false
          }
        }
        match flt {
          Some(f) => {
            let fv = eval_expr_on_single_state(engine, st, f, src_ent, sid)
            sql_value_as_bool(fv) == Some(true)
          }
          None => true
        }
      }
      match reducer {
        Some(@ontology.ProjectionReducer::Count) => {
          let mut cnt : Int64 = 0L
          for stream in streams {
            let (src_ent, _, _, flt) = stream
            for sid in st.sorted_row_ids(src_ent) {
              if src_row_matches_kp(src_ent, sid, flt) {
                cnt = cnt + 1L
              }
            }
          }
          @driver.SqlValue::Int(cnt)
        }
        Some(@ontology.ProjectionReducer::Sum(_)) => {
          let mut int_sum : Int64 = 0L
          let mut dec_sum : (@bigint.BigInt, Int32)? = None
          let target_div_scale = match host_col_ty {
            @ontology.ColumnValueType::Decimal(scale~, ..) => Some(scale)
            _ => None
          }
          for stream in streams {
            let (src_ent, _, s_red, flt) = stream
            let se = match s_red {
              Some(@ontology.ProjectionReducer::Sum(e)) => e
              _ => continue
            }
            for sid in st.sorted_row_ids(src_ent) {
              if !src_row_matches_kp(src_ent, sid, flt) {
                continue
              }
              let ev = eval_expr_on_single_state(
                engine,
                st,
                se,
                src_ent,
                sid,
                target_div_scale~,
              )
              match ev {
                @driver.SqlValue::Null => ()
                @driver.SqlValue::Int(n) =>
                  match host_col_ty {
                    @ontology.ColumnValueType::Decimal(..) => {
                      let u = @bigint.BigInt::from_int64(n)
                      match dec_sum {
                        None => dec_sum = Some((u, 0))
                        Some((au, asc)) =>
                          dec_sum = Some(decimal_add(au, asc, u, 0))
                      }
                    }
                    _ => int_sum = int_sum + n
                  }
                _ =>
                  match ev.as_decimal_unscaled() {
                    Some((u, sc)) =>
                      match dec_sum {
                        None => dec_sum = Some((u, sc))
                        Some((au, asc)) =>
                          dec_sum = Some(decimal_add(au, asc, u, sc))
                      }
                    None => ()
                  }
              }
            }
          }
          match host_col_ty {
            @ontology.ColumnValueType::Decimal(scale~, ..) =>
              match dec_sum {
                Some((u, sc)) =>
                  if sc == scale {
                    @driver.SqlValue::decimal_from_unscaled(u, scale~)
                  } else {
                    decimal_div_round_bigint(
                      u,
                      sc,
                      1L,
                      scale,
                      @ontology.RoundingMode::HalfUp,
                    )
                  }
                None =>
                  @driver.SqlValue::decimal_from_unscaled(
                    @bigint.BigInt::from_int(0),
                    scale~,
                  )
              }
            _ =>
              match dec_sum {
                Some((u, sc)) =>
                  @driver.SqlValue::decimal_from_unscaled(u, scale=sc)
                None => @driver.SqlValue::Int(int_sum)
              }
          }
        }
        None => {
          let target_div_scale = match host_col_ty {
            @ontology.ColumnValueType::Decimal(scale~, ..) => Some(scale)
            _ => None
          }
          for stream in streams {
            let (src_ent, vexpr, _, flt) = stream
            for sid in st.sorted_row_ids(src_ent) {
              if src_row_matches_kp(src_ent, sid, flt) {
                return eval_expr_on_single_state(
                  engine,
                  st,
                  vexpr,
                  src_ent,
                  sid,
                  target_div_scale~,
                )
              }
            }
          }
          @driver.SqlValue::Null
        }
      }
    }
  }
}

///|
fn eval_unary_op(
  op : @ontology.UnaryOp,
  v : @driver.SqlValue,
) -> @driver.SqlValue {
  match op {
    @ontology.UnaryOp::Not =>
      match sql_value_as_bool(v) {
        Some(b) => @driver.SqlValue::Bool(!b)
        None => @driver.SqlValue::Null
      }
    @ontology.UnaryOp::Neg =>
      match v {
        @driver.SqlValue::Int(n) => @driver.SqlValue::Int(-n)
        _ =>
          match v.as_decimal_unscaled() {
            Some((u, sc)) =>
              @driver.SqlValue::decimal_from_unscaled(-u, scale=sc)
            None => @driver.SqlValue::Null
          }
      }
    @ontology.UnaryOp::IsNull => @driver.SqlValue::Bool(v.is_null())
    @ontology.UnaryOp::IsNotNull => @driver.SqlValue::Bool(!v.is_null())
    @ontology.UnaryOp::Abs =>
      match v {
        @driver.SqlValue::Int(n) =>
          @driver.SqlValue::Int(if n < 0L { -n } else { n })
        _ =>
          match v.as_decimal_unscaled() {
            Some((u, sc)) => {
              let zero = @bigint.BigInt::from_int(0)
              let abs_u = if u < zero { -u } else { u }
              @driver.SqlValue::decimal_from_unscaled(abs_u, scale=sc)
            }
            None => @driver.SqlValue::Null
          }
      }
    @ontology.UnaryOp::Substring(start~, length~) =>
      match sql_value_as_string(v) {
        None => @driver.SqlValue::Null
        Some(s) => {
          let chars : Array[Char] = s.iter().collect()
          let st = if start < 0 { 0 } else { start }
          let len = if length < 0 { 0 } else { length }
          let end = if st + len > chars.length() {
            chars.length()
          } else {
            st + len
          }
          let buf = StringBuilder()
          for i = st; i < end; i = i + 1 {
            buf.write_char(chars[i])
          }
          @driver.SqlValue::Text(buf.to_string())
        }
      }
  }
}

///|
fn eval_binary_op(
  op : @ontology.BinaryOp,
  lv : @driver.SqlValue,
  rv : @driver.SqlValue,
  target_div_scale~ : Int32? = None,
) -> @driver.SqlValue {
  match op {
    @ontology.BinaryOp::Eq =>
      if lv.is_null() || rv.is_null() {
        @driver.SqlValue::Null
      } else {
        @driver.SqlValue::Bool(sql_value_eq_semantic(lv, rv))
      }
    @ontology.BinaryOp::Neq =>
      if lv.is_null() || rv.is_null() {
        @driver.SqlValue::Null
      } else {
        @driver.SqlValue::Bool(!sql_value_eq_semantic(lv, rv))
      }
    @ontology.BinaryOp::Add =>
      match (lv, rv) {
        (@driver.SqlValue::Null, _) | (_, @driver.SqlValue::Null) =>
          @driver.SqlValue::Null
        (@driver.SqlValue::Text(a), _) =>
          match sql_value_as_string(rv) {
            Some(b) => @driver.SqlValue::Text(a + b)
            None => @driver.SqlValue::Null
          }
        (_, @driver.SqlValue::Text(b)) =>
          match sql_value_as_string(lv) {
            Some(a) => @driver.SqlValue::Text(a + b)
            None => @driver.SqlValue::Null
          }
        (@driver.SqlValue::Int(a), @driver.SqlValue::Int(b)) =>
          @driver.SqlValue::Int(a + b)
        _ =>
          match (sql_value_as_decimal_pair(lv), sql_value_as_decimal_pair(rv)) {
            (Some((ua, sa)), Some((ub, sb))) => {
              let (u, s) = decimal_add(ua, sa, ub, sb)
              @driver.SqlValue::decimal_from_unscaled(u, scale=s)
            }
            _ => @driver.SqlValue::Null
          }
      }
    @ontology.BinaryOp::Sub =>
      match (lv, rv) {
        (@driver.SqlValue::Int(a), @driver.SqlValue::Int(b)) =>
          @driver.SqlValue::Int(a - b)
        _ =>
          match (sql_value_as_decimal_pair(lv), sql_value_as_decimal_pair(rv)) {
            (Some((ua, sa)), Some((ub, sb))) => {
              let (u, s) = decimal_sub(ua, sa, ub, sb)
              @driver.SqlValue::decimal_from_unscaled(u, scale=s)
            }
            _ => @driver.SqlValue::Null
          }
      }
    @ontology.BinaryOp::Mul =>
      match (lv, rv) {
        (@driver.SqlValue::Int(a), @driver.SqlValue::Int(b)) =>
          @driver.SqlValue::Int(a * b)
        _ =>
          match (sql_value_as_decimal_pair(lv), sql_value_as_decimal_pair(rv)) {
            (Some((ua, sa)), Some((ub, sb))) =>
              @driver.SqlValue::decimal_from_unscaled(ua * ub, scale=sa + sb)
            _ => @driver.SqlValue::Null
          }
      }
    @ontology.BinaryOp::Div =>
      match (lv, rv) {
        (@driver.SqlValue::Int(a), @driver.SqlValue::Int(b)) =>
          if b == 0L {
            @driver.SqlValue::Null
          } else {
            @driver.SqlValue::Int(a / b)
          }
        _ =>
          match (sql_value_as_decimal_pair(lv), sql_value_as_decimal_pair(rv)) {
            (Some((ua, sa)), Some((ub, sb))) => {
              let target_sc = match target_div_scale {
                Some(s) => s
                None => {
                  let m = if sa > sb { sa } else { sb }
                  if m > 24 {
                    m
                  } else {
                    24
                  }
                }
              }
              decimal_div_exact(
                ua,
                sa,
                ub,
                sb,
                target_sc,
                @ontology.RoundingMode::HalfUp,
              )
            }
            _ => @driver.SqlValue::Null
          }
      }
    @ontology.BinaryOp::Mod =>
      match (lv, rv) {
        (@driver.SqlValue::Int(a), @driver.SqlValue::Int(b)) =>
          if b == 0L {
            @driver.SqlValue::Null
          } else {
            @driver.SqlValue::Int(a % b)
          }
        _ =>
          match (sql_value_as_decimal_pair(lv), sql_value_as_decimal_pair(rv)) {
            (Some((ua, sa)), Some((ub, sb))) => {
              let zero = @bigint.BigInt::from_int(0)
              if ub == zero {
                @driver.SqlValue::Null
              } else {
                let m = if sa > sb { sa } else { sb }
                let ea = if sa < m { ua * pow10_bigint(m - sa) } else { ua }
                let eb = if sb < m { ub * pow10_bigint(m - sb) } else { ub }
                @driver.SqlValue::decimal_from_unscaled(ea % eb, scale=m)
              }
            }
            _ => @driver.SqlValue::Null
          }
      }
    @ontology.BinaryOp::Lt
    | @ontology.BinaryOp::Lte
    | @ontology.BinaryOp::Gt
    | @ontology.BinaryOp::Gte => {
      if lv.is_null() || rv.is_null() {
        return @driver.SqlValue::Null
      }
      let cmp : Int32? = match (lv, rv) {
        (@driver.SqlValue::Int(a), @driver.SqlValue::Int(b)) =>
          Some(a.compare(b))
        (@driver.SqlValue::Text(a), @driver.SqlValue::Text(b)) =>
          Some(a.lexical_compare(b))
        (@driver.SqlValue::Bool(a), @driver.SqlValue::Bool(b)) =>
          Some(if a == b { 0 } else if !a && b { -1 } else { 1 })
        (@driver.SqlValue::Bytes(a), @driver.SqlValue::Bytes(b)) =>
          Some(compare_bytes_lex(a, b))
        _ =>
          match (sql_value_as_decimal_pair(lv), sql_value_as_decimal_pair(rv)) {
            (Some((ua, sa)), Some((ub, sb))) =>
              Some(decimal_compare(ua, sa, ub, sb))
            _ => None
          }
      }
      match cmp {
        None => @driver.SqlValue::Null
        Some(c) =>
          @driver.SqlValue::Bool(
            match op {
              @ontology.BinaryOp::Lt => c < 0
              @ontology.BinaryOp::Lte => c <= 0
              @ontology.BinaryOp::Gt => c > 0
              @ontology.BinaryOp::Gte => c >= 0
              _ => false
            },
          )
      }
    }
    @ontology.BinaryOp::Min => {
      if lv.is_null() {
        return rv
      }
      if rv.is_null() {
        return lv
      }
      match (lv, rv) {
        (@driver.SqlValue::Int(a), @driver.SqlValue::Int(b)) =>
          @driver.SqlValue::Int(if a < b { a } else { b })
        (@driver.SqlValue::Text(a), @driver.SqlValue::Text(b)) =>
          @driver.SqlValue::Text(if a.lexical_compare(b) <= 0 { a } else { b })
        (@driver.SqlValue::Bool(a), @driver.SqlValue::Bool(b)) =>
          @driver.SqlValue::Bool(a && b)
        (@driver.SqlValue::Bytes(a), @driver.SqlValue::Bytes(b)) =>
          @driver.SqlValue::Bytes(
            if compare_bytes_lex(a, b) <= 0 {
              a
            } else {
              b
            },
          )
        _ =>
          match (sql_value_as_decimal_pair(lv), sql_value_as_decimal_pair(rv)) {
            (Some((ua, sa)), Some((ub, sb))) =>
              if decimal_compare(ua, sa, ub, sb) <= 0 {
                @driver.SqlValue::decimal_from_unscaled(ua, scale=sa)
              } else {
                @driver.SqlValue::decimal_from_unscaled(ub, scale=sb)
              }
            _ => @driver.SqlValue::Null
          }
      }
    }
    @ontology.BinaryOp::Max => {
      if lv.is_null() {
        return rv
      }
      if rv.is_null() {
        return lv
      }
      match (lv, rv) {
        (@driver.SqlValue::Int(a), @driver.SqlValue::Int(b)) =>
          @driver.SqlValue::Int(if a > b { a } else { b })
        (@driver.SqlValue::Text(a), @driver.SqlValue::Text(b)) =>
          @driver.SqlValue::Text(if a.lexical_compare(b) >= 0 { a } else { b })
        (@driver.SqlValue::Bool(a), @driver.SqlValue::Bool(b)) =>
          @driver.SqlValue::Bool(a || b)
        (@driver.SqlValue::Bytes(a), @driver.SqlValue::Bytes(b)) =>
          @driver.SqlValue::Bytes(
            if compare_bytes_lex(a, b) >= 0 {
              a
            } else {
              b
            },
          )
        _ =>
          match (sql_value_as_decimal_pair(lv), sql_value_as_decimal_pair(rv)) {
            (Some((ua, sa)), Some((ub, sb))) =>
              if decimal_compare(ua, sa, ub, sb) >= 0 {
                @driver.SqlValue::decimal_from_unscaled(ua, scale=sa)
              } else {
                @driver.SqlValue::decimal_from_unscaled(ub, scale=sb)
              }
            _ => @driver.SqlValue::Null
          }
      }
    }
    _ => @driver.SqlValue::Null
  }
}

///|
fn eval_expr_checked(
  view : CheckedView,
  expr : @ontology.Expr,
  ctx : EvalCtx,
  target_div_scale~ : Int32? = None,
) -> @driver.SqlValue raise EngineError {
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
    @ontology.Expr::TargetCol(entity~, col~) =>
      view.read_cell(entity, ctx.own_pk, col)
    @ontology.Expr::CauseCol(entity~, col~) =>
      view.read_cell(entity, ctx.cause_pk, col)
    @ontology.Expr::JoinCol(join_alias~, col~) =>
      raise EngineError::SafetyViolation(
        kind="INVALID_WRITE_EXPR",
        detail="JoinCol(\{join_alias}.\{col}) is only valid in read queries",
      )
    @ontology.Expr::EntityCol(entity~, row_id_expr~, col~) => {
      let rid_v = eval_expr_checked(view, row_id_expr, ctx)
      match sql_value_as_string(rid_v) {
        Some(target_rid) => view.read_cell(entity, target_rid, col)
        None => @driver.SqlValue::Null
      }
    }
    @ontology.Expr::Param(name) =>
      ctx.params.get(name).unwrap_or(@driver.SqlValue::Null)
    @ontology.Expr::ArgField(name) =>
      ctx.arg_fields.get(name).unwrap_or(@driver.SqlValue::Null)
    @ontology.Expr::TargetPk => @driver.SqlValue::Text(ctx.own_pk)
    @ontology.Expr::TargetVersion =>
      view.read_cell(ctx.own_ent, ctx.own_pk, "_version")
    @ontology.Expr::CausePk => @driver.SqlValue::Text(ctx.cause_pk)
    @ontology.Expr::CallerId =>
      match ctx.caller_id {
        Some(c) => @driver.SqlValue::Text(c)
        None => @driver.SqlValue::Null
      }
    @ontology.Expr::NowMs => @driver.SqlValue::Int(ctx.now_ms)
    @ontology.Expr::Unary(op, inner) => {
      let inner_div_scale = match op {
        @ontology.UnaryOp::Neg | @ontology.UnaryOp::Abs => target_div_scale
        _ => None
      }
      let v = eval_expr_checked(
        view,
        inner,
        ctx,
        target_div_scale=inner_div_scale,
      )
      eval_unary_op(op, v)
    }
    @ontology.Expr::Binary(op, lhs, rhs) =>
      match op {
        // Short-circuit + SQL 3VL (`FALSE AND _` short-circuits for Scenario 84;
        // `NULL AND FALSE => FALSE`, `NULL OR TRUE => TRUE`, `B-04`)
        @ontology.BinaryOp::And => {
          let lv = eval_expr_checked(view, lhs, ctx)
          match sql_value_as_bool(lv) {
            Some(false) => @driver.SqlValue::Bool(false)
            Some(true) => {
              let rv = eval_expr_checked(view, rhs, ctx)
              match sql_value_as_bool(rv) {
                Some(b) => @driver.SqlValue::Bool(b)
                None => @driver.SqlValue::Null
              }
            }
            None => {
              let rv = eval_expr_checked(view, rhs, ctx)
              match sql_value_as_bool(rv) {
                Some(false) => @driver.SqlValue::Bool(false)
                _ => @driver.SqlValue::Null
              }
            }
          }
        }
        @ontology.BinaryOp::Or => {
          let lv = eval_expr_checked(view, lhs, ctx)
          match sql_value_as_bool(lv) {
            Some(true) => @driver.SqlValue::Bool(true)
            Some(false) => {
              let rv = eval_expr_checked(view, rhs, ctx)
              match sql_value_as_bool(rv) {
                Some(b) => @driver.SqlValue::Bool(b)
                None => @driver.SqlValue::Null
              }
            }
            None => {
              let rv = eval_expr_checked(view, rhs, ctx)
              match sql_value_as_bool(rv) {
                Some(true) => @driver.SqlValue::Bool(true)
                _ => @driver.SqlValue::Null
              }
            }
          }
        }
        @ontology.BinaryOp::Coalesce => {
          let lv = eval_expr_checked(view, lhs, ctx, target_div_scale~)
          if !lv.is_null() {
            lv
          } else {
            eval_expr_checked(view, rhs, ctx, target_div_scale~)
          }
        }
        _ => {
          let lv = eval_expr_checked(view, lhs, ctx)
          let rv = eval_expr_checked(view, rhs, ctx)
          eval_binary_op(op, lv, rv, target_div_scale~)
        }
      }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      let cv = eval_expr_checked(view, cond, ctx)
      if sql_value_as_bool(cv) == Some(true) {
        eval_expr_checked(view, then_expr, ctx, target_div_scale~)
      } else {
        eval_expr_checked(view, else_expr, ctx, target_div_scale~)
      }
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      if visible_or_expr_is_authorized_in_eval(col_expr) {
        eval_expr_checked(view, col_expr, ctx, target_div_scale~)
      } else {
        eval_expr_checked(view, fallback, ctx, target_div_scale~)
      }
    @ontology.Expr::RoundDiv(lhs~, rhs~, rounding~, out_scale~) => {
      let lv = eval_expr_checked(view, lhs, ctx)
      let rv = eval_expr_checked(view, rhs, ctx)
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
    @ontology.Expr::JsonObject(fields~) => {
      let obj : Map[String, @json.Json] = Map([])
      for kv in fields {
        let v = eval_expr_checked(view, kv.1, ctx)
        let is_j = expr_is_json_in_eval(
          kv.1,
          view.engine.col_types,
          ctx.param_types,
        )
        obj[kv.0] = sql_value_to_expr_json(v, is_j, field_name=kv.0)
      }
      @driver.SqlValue::Text(
        @text.json_text(@text.json_with_sorted_keys(@json.Json::object(obj))),
      )
    }
    @ontology.Expr::InParam(expr=inner, param~) =>
      // `L-05`: PG 18.7 3VL semantics:
      // - `x = ANY(NULL)` -> `NULL`
      // - `NULL = ANY('{}')` -> `FALSE`, `'a' = ANY('{}')` -> `FALSE`
      // - `NULL = ANY(non_empty_no_null)` -> `NULL`
      match ctx.array_params.get(param) {
        None => @driver.SqlValue::Null
        Some(ArrayParam::TextArray(arr)) =>
          if arr.length() == 0 {
            let _ = eval_expr_checked(view, inner, ctx)
            @driver.SqlValue::Bool(false)
          } else {
            let v = eval_expr_checked(view, inner, ctx)
            if v.is_null() {
              @driver.SqlValue::Null
            } else {
              match v {
                @driver.SqlValue::Text(s) => {
                  let mut hit = false
                  for item in arr {
                    if item == s {
                      hit = true
                      break
                    }
                  }
                  @driver.SqlValue::Bool(hit)
                }
                _ => @driver.SqlValue::Bool(false)
              }
            }
          }
        Some(ArrayParam::IntArray(arr)) =>
          if arr.length() == 0 {
            let _ = eval_expr_checked(view, inner, ctx)
            @driver.SqlValue::Bool(false)
          } else {
            let v = eval_expr_checked(view, inner, ctx)
            if v.is_null() {
              @driver.SqlValue::Null
            } else {
              match v {
                @driver.SqlValue::Int(n) => {
                  let mut hit = false
                  for item in arr {
                    if item == n {
                      hit = true
                      break
                    }
                  }
                  @driver.SqlValue::Bool(hit)
                }
                _ => @driver.SqlValue::Bool(false)
              }
            }
          }
      }
    @ontology.Expr::NotInParam(expr=inner, param~) =>
      // `L-05`: PG 18.7 3VL semantics:
      // - `x <> ALL(NULL)` -> `NULL`
      // - `NULL <> ALL('{}')` -> `TRUE`, `'a' <> ALL('{}')` -> `TRUE`
      // - `NULL <> ALL(non_empty_no_null)` -> `NULL`
      match ctx.array_params.get(param) {
        None => @driver.SqlValue::Null
        Some(ArrayParam::TextArray(arr)) =>
          if arr.length() == 0 {
            let _ = eval_expr_checked(view, inner, ctx)
            @driver.SqlValue::Bool(true)
          } else {
            let v = eval_expr_checked(view, inner, ctx)
            if v.is_null() {
              @driver.SqlValue::Null
            } else {
              match v {
                @driver.SqlValue::Text(s) => {
                  let mut hit = false
                  for item in arr {
                    if item == s {
                      hit = true
                      break
                    }
                  }
                  @driver.SqlValue::Bool(!hit)
                }
                _ => @driver.SqlValue::Bool(true)
              }
            }
          }
        Some(ArrayParam::IntArray(arr)) =>
          if arr.length() == 0 {
            let _ = eval_expr_checked(view, inner, ctx)
            @driver.SqlValue::Bool(true)
          } else {
            let v = eval_expr_checked(view, inner, ctx)
            if v.is_null() {
              @driver.SqlValue::Null
            } else {
              match v {
                @driver.SqlValue::Int(n) => {
                  let mut hit = false
                  for item in arr {
                    if item == n {
                      hit = true
                      break
                    }
                  }
                  @driver.SqlValue::Bool(!hit)
                }
                _ => @driver.SqlValue::Bool(true)
              }
            }
          }
      }
    @ontology.Expr::StartsWith(expr=inner, prefix~) => {
      let lv = eval_expr_checked(view, inner, ctx)
      let rv = eval_expr_checked(view, prefix, ctx)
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
  }
}

///|
/// Exhaustively checks whether `expr` references any table column (`TargetCol`, `CauseCol`,
/// `EntityCol`, `JoinCol`), mirroring `collect_visible_or_refs` in `src/sql_compiler/expr_sql.mbt`.
fn expr_has_col_ref_in_eval(expr : @ontology.Expr) -> Bool {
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
    | @ontology.Expr::NowMs => false
    @ontology.Expr::TargetCol(..)
    | @ontology.Expr::CauseCol(..)
    | @ontology.Expr::EntityCol(..)
    | @ontology.Expr::JoinCol(..) => true
    @ontology.Expr::Unary(_, inner) => expr_has_col_ref_in_eval(inner)
    @ontology.Expr::Binary(_, lhs, rhs) =>
      expr_has_col_ref_in_eval(lhs) || expr_has_col_ref_in_eval(rhs)
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      expr_has_col_ref_in_eval(cond) ||
      expr_has_col_ref_in_eval(then_expr) ||
      expr_has_col_ref_in_eval(else_expr)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_has_col_ref_in_eval(col_expr) || expr_has_col_ref_in_eval(fallback)
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      expr_has_col_ref_in_eval(lhs) || expr_has_col_ref_in_eval(rhs)
    @ontology.Expr::JsonObject(fields~) => {
      for kv in fields {
        if expr_has_col_ref_in_eval(kv.1) {
          return true
        }
      }
      false
    }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) => expr_has_col_ref_in_eval(expr)
    @ontology.Expr::StartsWith(expr~, prefix~) =>
      expr_has_col_ref_in_eval(expr) || expr_has_col_ref_in_eval(prefix)
  }
}

///|
/// Write-side `Expr::VisibleOr` Fail-Closed authorization matching `compile_expr_sql` (`C-05`):
/// because write paths carry no read-query policy authorization map (`visible_or_conds`),
/// any `col_expr` touching any column (`Secret`, `Personal`, `shows_cols`-hidden, `CountOnly`
/// including `"id"`, row-policy-protected, or `Public`) evaluates Fail-Closed to `fallback`,
/// ensuring exact Mode C / Mode D parity.
fn visible_or_expr_is_authorized_in_eval(col_expr : @ontology.Expr) -> Bool {
  !expr_has_col_ref_in_eval(col_expr)
}

///|
priv enum PatchOpVal {
  SetVal(@driver.SqlValue)
  AddVal(@driver.SqlValue)
}

///|
priv enum StmtEvalOutcome {
  Skipped
  Refused(code~ : String, branch_ordinal~ : Int32)
  Applied(Array[(String, String, PatchOpVal)])
  Deleted(entity~ : String)
}

///|
fn eval_stmt_checked(
  view : CheckedView,
  stmt : @ontology.TransitionStmt,
  ctx : EvalCtx,
  row_exists_in_cur : Bool,
) -> StmtEvalOutcome raise EngineError {
  match stmt {
    @ontology.TransitionStmt::Skip => StmtEvalOutcome::Skipped
    @ontology.TransitionStmt::Refuse(code~, branch_ordinal~) =>
      StmtEvalOutcome::Refused(code~, branch_ordinal~)
    @ontology.TransitionStmt::Delete(del) =>
      StmtEvalOutcome::Deleted(entity=del.entity())
    @ontology.TransitionStmt::Patch(patches) => {
      let out : Array[(String, String, PatchOpVal)] = []
      for p in patches {
        let target_div_scale = match
          view.engine.col_types.get(@ontology.ColRef::new(p.entity(), p.col())) {
          Some(@ontology.ColumnValueType::Decimal(scale~, ..)) => Some(scale)
          _ => None
        }
        let val = match p.kind() {
          @ontology.FieldPatchKind::Set(expr~, ..) =>
            PatchOpVal::SetVal(
              eval_expr_checked(view, expr, ctx, target_div_scale~),
            )
          @ontology.FieldPatchKind::AddDelta(delta~) =>
            PatchOpVal::AddVal(
              eval_expr_checked(view, delta, ctx, target_div_scale~),
            )
          @ontology.FieldPatchKind::SetState(state~) =>
            PatchOpVal::SetVal(@driver.SqlValue::Text(state))
        }
        out.push((p.entity(), p.col(), val))
      }
      StmtEvalOutcome::Applied(out)
    }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
      let cv = eval_expr_checked(view, cond, ctx)
      if sql_value_as_bool(cv) == Some(true) {
        eval_stmt_checked(view, then_branch, ctx, row_exists_in_cur)
      } else {
        eval_stmt_checked(view, else_branch, ctx, row_exists_in_cur)
      }
    }
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) =>
      if !row_exists_in_cur {
        eval_stmt_checked(view, on_born, ctx, row_exists_in_cur)
      } else {
        eval_stmt_checked(view, on_existing, ctx, row_exists_in_cur)
      }
  }
}
