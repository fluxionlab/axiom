///|
/// Atomic insert-time materialization of `RecordStateMachineSpec` initial state
/// (evaluating `initial_state_rules` with entity literal `default_value`s) and
/// initial `version_property = 0`, ensuring `NOT NULL` columns succeed in a single
/// `INSERT` and remain immediately visible within the same transaction.

///|
priv enum RsmInitTriBool {
  True
  False
  Unknown
}

///|
fn rsm_init_tri_not(v : RsmInitTriBool) -> RsmInitTriBool {
  match v {
    RsmInitTriBool::True => RsmInitTriBool::False
    RsmInitTriBool::False => RsmInitTriBool::True
    RsmInitTriBool::Unknown => RsmInitTriBool::Unknown
  }
}

///|
fn rsm_init_tri_and(l : RsmInitTriBool, r : RsmInitTriBool) -> RsmInitTriBool {
  match (l, r) {
    (RsmInitTriBool::False, _) | (_, RsmInitTriBool::False) =>
      RsmInitTriBool::False
    (RsmInitTriBool::True, RsmInitTriBool::True) => RsmInitTriBool::True
    _ => RsmInitTriBool::Unknown
  }
}

///|
fn rsm_init_tri_or(l : RsmInitTriBool, r : RsmInitTriBool) -> RsmInitTriBool {
  match (l, r) {
    (RsmInitTriBool::True, _) | (_, RsmInitTriBool::True) =>
      RsmInitTriBool::True
    (RsmInitTriBool::False, RsmInitTriBool::False) => RsmInitTriBool::False
    _ => RsmInitTriBool::Unknown
  }
}

///|
fn rsm_init_json_to_decimal_opt(val : Json) -> @core.DecimalValue? {
  match val {
    String(s) =>
      Some(@core.DecimalValue::from_string(s.trim().to_owned())) catch {
        _ => None
      }
    Number(n, repr~) => {
      let raw = match repr {
        Some(r) if r.length() > 0 => r
        _ => n.to_string()
      }
      Some(@core.DecimalValue::from_string(raw)) catch {
        _ => None
      }
    }
    _ => None
  }
}

///|
fn rsm_init_json_to_sql_value(val : Json) -> @driver.SqlValue {
  match val {
    Null => @driver.SqlValue::Null
    True => @driver.SqlValue::Bool(true)
    False => @driver.SqlValue::Bool(false)
    String(s) => @driver.SqlValue::Text(s)
    Number(n, ..) => {
      let as_int = n.to_int64()
      if as_int.to_double() == n {
        @driver.SqlValue::Int(as_int)
      } else {
        @driver.SqlValue::Float(n)
      }
    }
    _ => @driver.SqlValue::Text(@text.json_text(val))
  }
}

///|
fn rsm_init_lookup_field(
  fields : Map[String, @driver.SqlValue],
  path : String,
) -> @driver.SqlValue? {
  match fields.get(path) {
    Some(v) => return Some(v)
    None => ()
  }
  let segs = split_dotted_path(path)
  if segs.length() <= 1 {
    return None
  }
  match fields.get(segs[0]) {
    Some(@driver.SqlValue::Text(raw_json)) => {
      let parsed = @text.parse_json(raw_json) catch { _ => return None }
      let mut cur = parsed
      for i = 1; i < segs.length(); i = i + 1 {
        match cur {
          Object(map) =>
            match map.get(segs[i]) {
              Some(next) => cur = next
              None => return None
            }
          _ => return None
        }
      }
      Some(rsm_init_json_to_sql_value(cur))
    }
    _ => None
  }
}

///|
fn compare_sql_values_exact_runtime(
  lhs : @driver.SqlValue,
  rhs : @driver.SqlValue,
) -> Int32? {
  match (lhs, rhs) {
    (@driver.SqlValue::Int(a), @driver.SqlValue::Int(b)) =>
      Some(if a < b { -1 } else if a > b { 1 } else { 0 })
    (@driver.SqlValue::Float(a), @driver.SqlValue::Float(b)) =>
      if a.is_nan() || b.is_nan() {
        None
      } else {
        Some(if a < b { -1 } else if a > b { 1 } else { 0 })
      }
    (@driver.SqlValue::Int(a), @driver.SqlValue::Float(b)) =>
      if b.is_nan() {
        None
      } else {
        let af = a.to_double()
        Some(if af < b { -1 } else if af > b { 1 } else { 0 })
      }
    (@driver.SqlValue::Float(a), @driver.SqlValue::Int(b)) =>
      if a.is_nan() {
        None
      } else {
        let bf = b.to_double()
        Some(if a < bf { -1 } else if a > bf { 1 } else { 0 })
      }
    (@driver.SqlValue::Decimal(a), @driver.SqlValue::Decimal(b)) =>
      Some(a.compare(b))
    (@driver.SqlValue::Decimal(a), @driver.SqlValue::Int(b)) => {
      let bd = @core.DecimalValue::from_string(b.to_string()) catch {
        _ => return None
      }
      Some(a.compare(bd))
    }
    (@driver.SqlValue::Int(a), @driver.SqlValue::Decimal(b)) => {
      let ad = @core.DecimalValue::from_string(a.to_string()) catch {
        _ => return None
      }
      Some(ad.compare(b))
    }
    (@driver.SqlValue::Decimal(a), @driver.SqlValue::Float(b)) =>
      if b.is_nan() || b.is_inf() {
        None
      } else {
        let bd = @core.DecimalValue::from_string(b.to_string()) catch {
          _ => return None
        }
        Some(a.compare(bd))
      }
    (@driver.SqlValue::Float(a), @driver.SqlValue::Decimal(b)) =>
      if a.is_nan() || a.is_inf() {
        None
      } else {
        let ad = @core.DecimalValue::from_string(a.to_string()) catch {
          _ => return None
        }
        Some(ad.compare(b))
      }
    (@driver.SqlValue::Text(a), @driver.SqlValue::Text(b)) =>
      Some(a.lexical_compare(b))
    (@driver.SqlValue::Bool(a), @driver.SqlValue::Bool(b)) =>
      Some(
        match (a, b) {
          (false, true) => -1
          (true, false) => 1
          _ => 0
        },
      )
    (@driver.SqlValue::Bool(b), @driver.SqlValue::Int(i)) if i == 0L || i == 1L => {
      let bi = i == 1L
      Some(
        match (b, bi) {
          (false, true) => -1
          (true, false) => 1
          _ => 0
        },
      )
    }
    (@driver.SqlValue::Int(i), @driver.SqlValue::Bool(b)) if i == 0L || i == 1L => {
      let bi = i == 1L
      Some(
        match (bi, b) {
          (false, true) => -1
          (true, false) => 1
          _ => 0
        },
      )
    }
    _ => None
  }
}

///|
fn eval_field_ref_tri_runtime(
  lhs : @driver.SqlValue?,
  op : @core.ScalarCompareOp,
  rhs : @driver.SqlValue?,
) -> RsmInitTriBool {
  match (lhs, rhs) {
    (Some(lv), Some(rv)) if !lv.is_null() && !rv.is_null() =>
      match compare_sql_values_exact_runtime(lv, rv) {
        None => RsmInitTriBool::Unknown
        Some(ord) => {
          let ok = match op {
            @core.ScalarCompareOp::Eq => ord == 0
            @core.ScalarCompareOp::Ne => ord != 0
            @core.ScalarCompareOp::Gt => ord > 0
            @core.ScalarCompareOp::Gte => ord >= 0
            @core.ScalarCompareOp::Lt => ord < 0
            @core.ScalarCompareOp::Lte => ord <= 0
          }
          if ok {
            RsmInitTriBool::True
          } else {
            RsmInitTriBool::False
          }
        }
      }
    _ => RsmInitTriBool::Unknown
  }
}

///|
fn rsm_init_sql_eq_json(
  val : @driver.SqlValue,
  expected : @core.JsonLiteral,
) -> Bool {
  // An array or an object equals no value of a column, and is not copied to find that out.
  guard expected.is_scalar() else { return false }
  let expected = expected.to_json()
  match (val, expected) {
    (@driver.SqlValue::Text(s), String(e)) => s == e
    (@driver.SqlValue::Int(i), Number(n, ..)) => i.to_double() == n
    (@driver.SqlValue::Float(f), Number(n, ..)) => f == n
    (@driver.SqlValue::Decimal(d), _) =>
      match rsm_init_json_to_decimal_opt(expected) {
        Some(e) => d.numeric_eq(e)
        None => false
      }
    (@driver.SqlValue::Bool(b), True) => b
    (@driver.SqlValue::Bool(b), False) => !b
    (@driver.SqlValue::Int(1L), True) => true
    (@driver.SqlValue::Int(0L), False) => true
    _ => false
  }
}

///|
fn rsm_init_compare_sql_json(
  val : @driver.SqlValue,
  expected : @core.JsonLiteral,
) -> Int32? {
  // An array or an object equals no value of a column, and is not copied to find that out.
  guard expected.is_scalar() else { return None }
  let expected = expected.to_json()
  match (val, expected) {
    (@driver.SqlValue::Int(a), Number(b, ..)) => {
      let bi = b.to_int64()
      if bi.to_double() == b {
        Some(if a < bi { -1 } else if a > bi { 1 } else { 0 })
      } else {
        let af = a.to_double()
        Some(if af < b { -1 } else if af > b { 1 } else { 0 })
      }
    }
    (@driver.SqlValue::Float(a), Number(b, ..)) =>
      if a.is_nan() || b.is_nan() {
        None
      } else {
        Some(if a < b { -1 } else if a > b { 1 } else { 0 })
      }
    (@driver.SqlValue::Decimal(a), _) =>
      match rsm_init_json_to_decimal_opt(expected) {
        Some(b) => Some(a.compare(b))
        None => None
      }
    (@driver.SqlValue::Text(a), String(b)) => Some(a.lexical_compare(b))
    _ => None
  }
}

///|
fn rsm_init_eval_match_op_tri(
  actual : @driver.SqlValue?,
  op : @core.MatchOp,
) -> RsmInitTriBool {
  match op {
    @core.MatchOp::IsNull =>
      match actual {
        None | Some(@driver.SqlValue::Null) => RsmInitTriBool::True
        Some(_) => RsmInitTriBool::False
      }
    @core.MatchOp::IsNotNull =>
      match actual {
        None | Some(@driver.SqlValue::Null) => RsmInitTriBool::False
        Some(_) => RsmInitTriBool::True
      }
    @core.MatchOp::Eq(expected) if expected.is_null() =>
      match actual {
        None | Some(@driver.SqlValue::Null) => RsmInitTriBool::True
        Some(_) => RsmInitTriBool::False
      }
    @core.MatchOp::Ne(expected) if expected.is_null() =>
      match actual {
        None | Some(@driver.SqlValue::Null) => RsmInitTriBool::False
        Some(_) => RsmInitTriBool::True
      }
    @core.MatchOp::Eq(expected) =>
      match actual {
        None | Some(@driver.SqlValue::Null) => RsmInitTriBool::Unknown
        Some(v) =>
          if rsm_init_sql_eq_json(v, expected) {
            RsmInitTriBool::True
          } else {
            RsmInitTriBool::False
          }
      }
    @core.MatchOp::Ne(expected) =>
      match actual {
        None | Some(@driver.SqlValue::Null) => RsmInitTriBool::Unknown
        Some(v) =>
          if rsm_init_sql_eq_json(v, expected) {
            RsmInitTriBool::False
          } else {
            RsmInitTriBool::True
          }
      }
    @core.MatchOp::Gt(expected) =>
      match actual {
        None | Some(@driver.SqlValue::Null) => RsmInitTriBool::Unknown
        Some(v) =>
          match rsm_init_compare_sql_json(v, expected) {
            Some(cmp) =>
              if cmp > 0 {
                RsmInitTriBool::True
              } else {
                RsmInitTriBool::False
              }
            None => RsmInitTriBool::Unknown
          }
      }
    @core.MatchOp::Gte(expected) =>
      match actual {
        None | Some(@driver.SqlValue::Null) => RsmInitTriBool::Unknown
        Some(v) =>
          match rsm_init_compare_sql_json(v, expected) {
            Some(cmp) =>
              if cmp >= 0 {
                RsmInitTriBool::True
              } else {
                RsmInitTriBool::False
              }
            None => RsmInitTriBool::Unknown
          }
      }
    @core.MatchOp::Lt(expected) =>
      match actual {
        None | Some(@driver.SqlValue::Null) => RsmInitTriBool::Unknown
        Some(v) =>
          match rsm_init_compare_sql_json(v, expected) {
            Some(cmp) =>
              if cmp < 0 {
                RsmInitTriBool::True
              } else {
                RsmInitTriBool::False
              }
            None => RsmInitTriBool::Unknown
          }
      }
    @core.MatchOp::Lte(expected) =>
      match actual {
        None | Some(@driver.SqlValue::Null) => RsmInitTriBool::Unknown
        Some(v) =>
          match rsm_init_compare_sql_json(v, expected) {
            Some(cmp) =>
              if cmp <= 0 {
                RsmInitTriBool::True
              } else {
                RsmInitTriBool::False
              }
            None => RsmInitTriBool::Unknown
          }
      }
    @core.MatchOp::In(items) => {
      if items.length() == 0 {
        return RsmInitTriBool::False
      }
      match actual {
        None | Some(@driver.SqlValue::Null) => RsmInitTriBool::Unknown
        Some(v) => {
          let mut has_null = false
          for item in items[:] {
            if item.is_null() {
              has_null = true
            } else if rsm_init_sql_eq_json(v, item) {
              return RsmInitTriBool::True
            }
          }
          if has_null {
            RsmInitTriBool::Unknown
          } else {
            RsmInitTriBool::False
          }
        }
      }
    }
    @core.MatchOp::NotIn(items) =>
      rsm_init_tri_not(
        rsm_init_eval_match_op_tri(actual, @core.MatchOp::In(items)),
      )
    @core.MatchOp::Contains(sub) =>
      match actual {
        Some(@driver.SqlValue::Text(s)) =>
          if s.contains(sub) {
            RsmInitTriBool::True
          } else {
            RsmInitTriBool::False
          }
        None | Some(@driver.SqlValue::Null) => RsmInitTriBool::Unknown
        _ => RsmInitTriBool::False
      }
    @core.MatchOp::StartsWith(pre) =>
      match actual {
        Some(@driver.SqlValue::Text(s)) =>
          if s.has_prefix(pre) {
            RsmInitTriBool::True
          } else {
            RsmInitTriBool::False
          }
        None | Some(@driver.SqlValue::Null) => RsmInitTriBool::Unknown
        _ => RsmInitTriBool::False
      }
    @core.MatchOp::EndsWith(suf) =>
      match actual {
        Some(@driver.SqlValue::Text(s)) =>
          if s.has_suffix(suf) {
            RsmInitTriBool::True
          } else {
            RsmInitTriBool::False
          }
        None | Some(@driver.SqlValue::Null) => RsmInitTriBool::Unknown
        _ => RsmInitTriBool::False
      }
  }
}

///|
fn rsm_init_eval_bool_exp_tri(
  exp : @core.BoolExp,
  fields : Map[String, @driver.SqlValue],
) -> RsmInitTriBool {
  match exp {
    @core.BoolExp::True => RsmInitTriBool::True
    @core.BoolExp::False => RsmInitTriBool::False
    @core.BoolExp::Not(inner) =>
      rsm_init_tri_not(rsm_init_eval_bool_exp_tri(inner, fields))
    @core.BoolExp::And(l, r) =>
      rsm_init_tri_and(
        rsm_init_eval_bool_exp_tri(l, fields),
        rsm_init_eval_bool_exp_tri(r, fields),
      )
    @core.BoolExp::Or(l, r) =>
      rsm_init_tri_or(
        rsm_init_eval_bool_exp_tri(l, fields),
        rsm_init_eval_bool_exp_tri(r, fields),
      )
    @core.BoolExp::Atom(atom) =>
      rsm_init_eval_match_op_tri(
        rsm_init_lookup_field(fields, atom.key),
        atom.op,
      )
    @core.BoolExp::FieldRef(lhs~, op~, rhs~) =>
      eval_field_ref_tri_runtime(
        rsm_init_lookup_field(fields, lhs),
        op,
        rsm_init_lookup_field(fields, rhs),
      )
    @core.BoolExp::HierarchyMatch(..)
    | @core.BoolExp::Exists(..)
    | @core.BoolExp::NotExists(..) => RsmInitTriBool::False
  }
}

///|
fn rsm_init_eval_bool_exp(
  exp : @core.BoolExp,
  fields : Map[String, @driver.SqlValue],
) -> Bool {
  match rsm_init_eval_bool_exp_tri(exp, fields) {
    RsmInitTriBool::True => true
    _ => false
  }
}

///|
fn rsm_binding_target_allows_property(
  target : @core.BindingTarget,
  prop : String,
) -> Bool {
  match target {
    @core.BindingTarget::Property(property~, ..) => property == prop
    @core.BindingTarget::Properties(properties~, ..) =>
      properties.contains(prop)
    _ => false
  }
}

///|
fn collect_matching_rsm_bindings(
  storage : @storage.ERStorage,
  record_name : String,
) -> Array[(@core.BindingTarget, @core.RecordStateMachineSpec)] {
  let matched : Array[(@core.BindingTarget, @core.RecordStateMachineSpec)] = []
  for b in storage.schema.resolved_bindings() {
    match b.spec {
      @core.ComputationSpec::RecordStateMachine(rsm) => {
        let b_host = match b.target {
          @core.BindingTarget::Property(record~, ..)
          | @core.BindingTarget::Properties(record~, ..) => Some(record)
          _ => None
        }
        match b_host {
          Some(h) if storage.schema
            .merged_record_owners(h)
            .contains(record_name) => matched.push((b.target, rsm))
          _ => ()
        }
      }
      _ => ()
    }
  }
  matched
}

///|
fn apply_rsm_initial_materialization(
  storage : @storage.ERStorage,
  record_name : String,
  user_data : Map[String, @driver.SqlValue],
  matched_rsms : Array[(@core.BindingTarget, @core.RecordStateMachineSpec)],
  extra_eval_fields~ : Array[(String, @driver.SqlValue)] = [],
) -> Map[String, @driver.SqlValue] {
  let out : Map[String, @driver.SqlValue] = Map([])
  let eval_fields : Map[String, @driver.SqlValue] = Map([])
  user_data.each(fn(k, v) {
    out.set(k, v)
    eval_fields.set(k, v)
  })
  for pair in extra_eval_fields {
    let (k, v) = pair
    if !eval_fields.contains(k) {
      eval_fields.set(k, v)
    }
  }
  // Overlay literal default values declared on the record so `initial_state_rules`
  // sees the exact row values that will be inserted.
  match
    storage.table_map(@kernel.Cap::mint()).get_merged_entity_input(record_name) {
    Some(inp) =>
      inp.default_values.each(fn(k, dv) {
        if !eval_fields.contains(k) {
          eval_fields.set(k, dv)
        }
      })
    None =>
      match storage.table_map(@kernel.Cap::mint()).get_entity(record_name) {
        Some(mapping) =>
          for col in mapping.columns {
            if !eval_fields.contains(col.property_name) {
              match col.default_value {
                Some(dv) => eval_fields.set(col.property_name, dv)
                None => ()
              }
            }
          }
        None =>
          match
            storage
            .table_map(@kernel.Cap::mint())
            .get_merged_relation_input(record_name) {
            Some(inp) =>
              inp.default_values.each(fn(k, dv) {
                if !eval_fields.contains(k) {
                  eval_fields.set(k, dv)
                }
              })
            None =>
              match
                storage.table_map(@kernel.Cap::mint()).get_relation(record_name) {
                Some(rmap) =>
                  for col in rmap.columns {
                    if !eval_fields.contains(col.property_name) {
                      match col.default_value {
                        Some(dv) => eval_fields.set(col.property_name, dv)
                        None => ()
                      }
                    }
                  }
                None => ()
              }
          }
      }
  }

  for entry in matched_rsms {
    let (target, rsm) = entry
    let state_prop = rsm.state_property
    let state_is_fence = match rsm.fence_property {
      Some(fp) => fp == state_prop
      None => false
    }
    if !state_is_fence && rsm_binding_target_allows_property(target, state_prop) {
      let mut matched_rule_state : String? = None
      for rule in rsm.initial_state_rules {
        let (rule_expr, target_state) = rule
        if rsm_init_eval_bool_exp(rule_expr, eval_fields) {
          matched_rule_state = Some(target_state)
          break
        }
      }
      let existing_non_null = match eval_fields.get(state_prop) {
        Some(v) => !v.is_null()
        None => false
      }
      let target_state_opt : String? = match matched_rule_state {
        Some(st) => Some(st)
        None => if existing_non_null { None } else { Some(rsm.initial_state) }
      }
      match target_state_opt {
        Some(resolved_state) => {
          let mut has_custom_compute_value = false
          for st in rsm.states {
            if st.name == resolved_state {
              if st.compute_value_name is Some(_) {
                has_custom_compute_value = true
              }
              break
            }
          }
          if !has_custom_compute_value {
            match out.get(state_prop) {
              None | Some(@driver.SqlValue::Null) => {
                let sv = @driver.SqlValue::Text(resolved_state)
                out.set(state_prop, sv)
                eval_fields.set(state_prop, sv)
              }
              Some(_) => ()
            }
          }
        }
        None => ()
      }
    }
    match rsm.version_property {
      Some(vp) => {
        let vp_is_fence = match rsm.fence_property {
          Some(fp) => fp == vp
          None => false
        }
        let vp_existing_non_null = match eval_fields.get(vp) {
          Some(v) => !v.is_null()
          None => false
        }
        if !vp_is_fence &&
          !vp_existing_non_null &&
          rsm_binding_target_allows_property(target, vp) {
          match out.get(vp) {
            None | Some(@driver.SqlValue::Null) => {
              let zero = @driver.SqlValue::Int(0L)
              out.set(vp, zero)
              eval_fields.set(vp, zero)
            }
            Some(_) => ()
          }
        }
      }
      None => ()
    }
  }
  out
}

///|
/// Materializes initial `state_property` (evaluating `initial_state_rules` with
/// entity default values, skipping custom `compute_value_name` nodes) and initial
/// `version_property = 0` for any `RecordStateMachineSpec` bound to `record_name`.
fn materialize_rsm_initial_fields(
  storage : @storage.ERStorage,
  record_name : String,
  user_data : Map[String, @driver.SqlValue],
  extra_eval_fields~ : Array[(String, @driver.SqlValue)] = [],
) -> Map[String, @driver.SqlValue] {
  let matched = collect_matching_rsm_bindings(storage, record_name)
  if matched.length() == 0 {
    return user_data
  }
  apply_rsm_initial_materialization(
    storage,
    record_name,
    user_data,
    matched,
    extra_eval_fields~,
  )
}

///|
fn materialize_rsm_initial_fields_batch(
  storage : @storage.ERStorage,
  record_name : String,
  rows : Array[Map[String, @driver.SqlValue]],
) -> Array[Map[String, @driver.SqlValue]] {
  let matched = collect_matching_rsm_bindings(storage, record_name)
  if matched.length() == 0 {
    return rows
  }
  rows.map(fn(row) {
    apply_rsm_initial_materialization(storage, record_name, row, matched)
  })
}
