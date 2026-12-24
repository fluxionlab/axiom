///|
/// SQL three-valued logic outcome for evaluating declarative `BoolExp` filters.
priv enum TriBool {
  True
  False
  Unknown
}

///|
fn tri_not(v : TriBool) -> TriBool {
  match v {
    TriBool::True => TriBool::False
    TriBool::False => TriBool::True
    TriBool::Unknown => TriBool::Unknown
  }
}

///|
fn tri_and(l : TriBool, r : TriBool) -> TriBool {
  match (l, r) {
    (TriBool::False, _) | (_, TriBool::False) => TriBool::False
    (TriBool::True, TriBool::True) => TriBool::True
    _ => TriBool::Unknown
  }
}

///|
fn tri_or(l : TriBool, r : TriBool) -> TriBool {
  match (l, r) {
    (TriBool::True, _) | (_, TriBool::True) => TriBool::True
    (TriBool::False, TriBool::False) => TriBool::False
    _ => TriBool::Unknown
  }
}

///|
fn split_dotted(path : String) -> Array[String] {
  let parts : Array[String] = []
  let buf = StringBuilder()
  for ch in path {
    if ch == '.' {
      parts.push(buf.to_string())
      buf.reset()
    } else {
      buf.write_char(ch)
    }
  }
  parts.push(buf.to_string())
  parts
}

///|
fn json_to_sql_value(val : Json) -> @driver.SqlValue {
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
    _ => @driver.SqlValue::Text(val.stringify())
  }
}

///|
fn lookup_json_path(
  root : Json,
  segments : Array[String],
  start : Int32,
) -> Json? {
  let mut cur = root
  for i = start; i < segments.length(); i = i + 1 {
    match cur {
      Object(map) =>
        match map.get(segments[i]) {
          Some(next) => cur = next
          None => return None
        }
      _ => return None
    }
  }
  Some(cur)
}

///|
/// `keep_digits`: every number has its text, which the parser otherwise drops for one with a
/// point or an exponent.
fn extract_json_path_from_text(
  raw_json : String,
  segments : Array[String],
  start : Int32,
  keep_digits~ : Bool = false,
) -> Json? {
  let parsed = try {
    if keep_digits {
      @core.parse_json(raw_json)
    } else {
      @json.parse(raw_json)
    }
  } catch {
    _ => return None
  }
  lookup_json_path(parsed, segments, start)
}

///|
/// Single authoritative mapping from schema-level relation endpoint ID paths
/// (`source.id`, `target.id`, plus wrapped `link.`/`&.` aliases) to flat storage
/// relation columns (`source_id`, `target_id`).
fn relation_endpoint_storage_key(path : String) -> String? {
  if path == "source.id" || path == "link.source.id" || path == "&.source.id" {
    Some("source_id")
  } else if path == "target.id" ||
    path == "link.target.id" ||
    path == "&.target.id" {
    Some("target_id")
  } else {
    None
  }
}

///|
fn extract_field_from_record(
  rec : @storage.Record,
  path : String,
) -> @driver.SqlValue? {
  let normalized = if path.has_prefix("record.") {
    path[7:].to_owned()
  } else {
    path
  }
  match rec.get(normalized) {
    Some(v) => return Some(v)
    None => ()
  }
  match relation_endpoint_storage_key(normalized) {
    Some(storage_key) =>
      match rec.get(storage_key) {
        Some(v) => return Some(v)
        None => ()
      }
    None => ()
  }
  if normalized.has_prefix("payload.") {
    let rest = normalized[8:].to_owned()
    match rec.get("payload_json") {
      Some(@driver.SqlValue::Text(raw_json)) => {
        let segs = split_dotted(rest)
        match extract_json_path_from_text(raw_json, segs, 0) {
          Some(j) => return Some(json_to_sql_value(j))
          None => return None
        }
      }
      _ => ()
    }
  }
  if normalized.contains(".") {
    let segs = split_dotted(normalized)
    if segs.length() >= 3 {
      let prefixed_col = segs[0] + "." + segs[1]
      match rec.get(prefixed_col) {
        Some(@driver.SqlValue::Text(raw_json)) =>
          match extract_json_path_from_text(raw_json, segs, 2) {
            Some(j) => return Some(json_to_sql_value(j))
            None => ()
          }
        _ => ()
      }
    }
    if segs.length() >= 2 {
      match rec.get(segs[0]) {
        Some(@driver.SqlValue::Text(raw_json)) =>
          match extract_json_path_from_text(raw_json, segs, 1) {
            Some(j) => return Some(json_to_sql_value(j))
            None => ()
          }
        _ => ()
      }
    }
  }
  None
}

///|
fn sql_value_to_id_string(val : @driver.SqlValue) -> String? {
  match val {
    @driver.SqlValue::Text(s) => if s.length() > 0 { Some(s) } else { None }
    @driver.SqlValue::Int(i) => Some(i.to_string())
    _ => None
  }
}

///|
fn json_to_id_strings(val : Json) -> Array[String] {
  match val {
    String(s) => if s.length() > 0 { [s] } else { [] }
    Number(n, ..) => {
      let as_int = n.to_int64()
      if as_int.to_double() == n {
        [as_int.to_string()]
      } else {
        [n.to_string()]
      }
    }
    Array(items) => {
      let out : Array[String] = []
      for item in items {
        match item {
          String(s) => if s.length() > 0 { out.push(s) }
          Number(n, ..) => {
            let as_int = n.to_int64()
            if as_int.to_double() == n {
              out.push(as_int.to_string())
            } else {
              out.push(n.to_string())
            }
          }
          Object(obj) =>
            match obj.get("id") {
              Some(String(s)) => if s.length() > 0 { out.push(s) }
              Some(Number(n, ..)) => out.push(n.to_int64().to_string())
              _ => ()
            }
          _ => ()
        }
      }
      out
    }
    Object(obj) =>
      match obj.get("id") {
        Some(String(s)) => if s.length() > 0 { [s] } else { [] }
        Some(Number(n, ..)) => [n.to_int64().to_string()]
        _ => []
      }
    _ => []
  }
}

///|
fn extract_ids_from_record_path(
  rec : @storage.Record,
  path : String,
) -> Array[String] {
  if path.has_prefix("payload.") {
    let rest = path[8:].to_owned()
    match rec.get("payload_json") {
      Some(@driver.SqlValue::Text(raw_json)) => {
        let segs = split_dotted(rest)
        match extract_json_path_from_text(raw_json, segs, 0) {
          Some(j) => return json_to_id_strings(j)
          None => return []
        }
      }
      _ => ()
    }
  }
  match extract_field_from_record(rec, path) {
    Some(v) =>
      match sql_value_to_id_string(v) {
        Some(s) => [s]
        None => []
      }
    None => []
  }
}

///|
fn extract_id_strings_from_event(
  event : @storage.RecordMutationEvent,
  path : String,
) -> Array[String] {
  if path == "id" || path == "record_id" {
    if event.record_id.length() > 0 {
      return [event.record_id]
    }
  }
  if path.has_prefix("old_record.") {
    let rest = path[11:].to_owned()
    return match event.old_record {
      Some(rec) => extract_ids_from_record_path(rec, rest)
      None => []
    }
  }
  if path.has_prefix("record.") {
    let rest = path[7:].to_owned()
    if rest == "id" && event.record_id.length() > 0 && event.record is None {
      return [event.record_id]
    }
    return match event.record {
      Some(rec) => extract_ids_from_record_path(rec, rest)
      None => []
    }
  }
  match event.record {
    Some(rec) => {
      let ids = extract_ids_from_record_path(rec, path)
      if ids.length() > 0 {
        return ids
      }
    }
    None => ()
  }
  match event.old_record {
    Some(rec) => extract_ids_from_record_path(rec, path)
    None => []
  }
}

///|
fn record_field_id(rec : @storage.Record, field : String) -> String? {
  match rec.get(field) {
    Some(v) => sql_value_to_id_string(v)
    None => None
  }
}

///|
fn record_field_equals_id(
  rec : @storage.Record,
  field : String,
  expected_id : String,
) -> Bool {
  match record_field_id(rec, field) {
    Some(actual) => actual == expected_id
    None => false
  }
}

///|
fn json_to_decimal_opt(val : Json) -> @core.DecimalValue? {
  match val {
    String(s) =>
      Some(@core.DecimalValue::from_string(s.trim().to_owned())) catch {
        _ => None
      }
    Number(n, repr~) => {
      let raw = match repr {
        Some(r) if r.length() > 0 => r
        // The shortest text of a large float is not the integer it is.
        _ =>
          match @exact_int.from_double(n) {
            Some(i) => i.to_string()
            None => n.to_string()
          }
      }
      @exact_int.decimal_from_written(raw)
    }
    _ => None
  }
}

///|
fn sql_value_equals_json_non_null(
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
      match json_to_decimal_opt(expected) {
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
fn compare_sql_value_with_json(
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
        if a < bi {
          Some(-1)
        } else if a > bi {
          Some(1)
        } else {
          Some(0)
        }
      } else {
        let af = a.to_double()
        if af < b {
          Some(-1)
        } else if af > b {
          Some(1)
        } else {
          Some(0)
        }
      }
    }
    (@driver.SqlValue::Float(a), Number(b, ..)) =>
      if a < b {
        Some(-1)
      } else if a > b {
        Some(1)
      } else {
        Some(0)
      }
    (@driver.SqlValue::Decimal(a), _) =>
      match json_to_decimal_opt(expected) {
        Some(b) => Some(a.compare(b))
        None => None
      }
    (@driver.SqlValue::Text(a), String(b)) =>
      if a < b {
        Some(-1)
      } else if a > b {
        Some(1)
      } else {
        Some(0)
      }
    _ => None
  }
}

///|
fn eval_match_op_tri(actual : @driver.SqlValue?, op : @core.MatchOp) -> TriBool {
  match op {
    @core.MatchOp::IsNull =>
      match actual {
        None | Some(@driver.SqlValue::Null) => TriBool::True
        Some(_) => TriBool::False
      }
    @core.MatchOp::IsNotNull =>
      match actual {
        None | Some(@driver.SqlValue::Null) => TriBool::False
        Some(_) => TriBool::True
      }
    @core.MatchOp::Eq(expected) if expected.is_null() =>
      match actual {
        None | Some(@driver.SqlValue::Null) => TriBool::True
        Some(_) => TriBool::False
      }
    @core.MatchOp::Ne(expected) if expected.is_null() =>
      match actual {
        None | Some(@driver.SqlValue::Null) => TriBool::False
        Some(_) => TriBool::True
      }
    @core.MatchOp::Eq(expected) =>
      match actual {
        None | Some(@driver.SqlValue::Null) => TriBool::Unknown
        Some(v) =>
          if sql_value_equals_json_non_null(v, expected) {
            TriBool::True
          } else {
            TriBool::False
          }
      }
    @core.MatchOp::Ne(expected) =>
      match actual {
        None | Some(@driver.SqlValue::Null) => TriBool::Unknown
        Some(v) =>
          if sql_value_equals_json_non_null(v, expected) {
            TriBool::False
          } else {
            TriBool::True
          }
      }
    @core.MatchOp::Gt(expected) =>
      match actual {
        None | Some(@driver.SqlValue::Null) => TriBool::Unknown
        Some(v) =>
          match compare_sql_value_with_json(v, expected) {
            Some(cmp) => if cmp > 0 { TriBool::True } else { TriBool::False }
            None => TriBool::Unknown
          }
      }
    @core.MatchOp::Gte(expected) =>
      match actual {
        None | Some(@driver.SqlValue::Null) => TriBool::Unknown
        Some(v) =>
          match compare_sql_value_with_json(v, expected) {
            Some(cmp) => if cmp >= 0 { TriBool::True } else { TriBool::False }
            None => TriBool::Unknown
          }
      }
    @core.MatchOp::Lt(expected) =>
      match actual {
        None | Some(@driver.SqlValue::Null) => TriBool::Unknown
        Some(v) =>
          match compare_sql_value_with_json(v, expected) {
            Some(cmp) => if cmp < 0 { TriBool::True } else { TriBool::False }
            None => TriBool::Unknown
          }
      }
    @core.MatchOp::Lte(expected) =>
      match actual {
        None | Some(@driver.SqlValue::Null) => TriBool::Unknown
        Some(v) =>
          match compare_sql_value_with_json(v, expected) {
            Some(cmp) => if cmp <= 0 { TriBool::True } else { TriBool::False }
            None => TriBool::Unknown
          }
      }
    @core.MatchOp::In(items) => {
      if items.length() == 0 {
        return TriBool::False
      }
      match actual {
        None | Some(@driver.SqlValue::Null) => TriBool::Unknown
        Some(v) => {
          let mut has_null = false
          for item in items[:] {
            if item.is_null() {
              has_null = true
            } else if sql_value_equals_json_non_null(v, item) {
              return TriBool::True
            }
          }
          if has_null {
            TriBool::Unknown
          } else {
            TriBool::False
          }
        }
      }
    }
    @core.MatchOp::NotIn(items) =>
      tri_not(eval_match_op_tri(actual, @core.MatchOp::In(items)))
    @core.MatchOp::Contains(sub) =>
      match actual {
        Some(@driver.SqlValue::Text(s)) =>
          if s.contains(sub) {
            TriBool::True
          } else {
            TriBool::False
          }
        None | Some(@driver.SqlValue::Null) => TriBool::Unknown
        _ => TriBool::False
      }
    @core.MatchOp::StartsWith(pre) =>
      match actual {
        Some(@driver.SqlValue::Text(s)) =>
          if s.has_prefix(pre) {
            TriBool::True
          } else {
            TriBool::False
          }
        None | Some(@driver.SqlValue::Null) => TriBool::Unknown
        _ => TriBool::False
      }
    @core.MatchOp::EndsWith(suf) =>
      match actual {
        Some(@driver.SqlValue::Text(s)) =>
          if s.has_suffix(suf) {
            TriBool::True
          } else {
            TriBool::False
          }
        None | Some(@driver.SqlValue::Null) => TriBool::Unknown
        _ => TriBool::False
      }
  }
}

///|
fn compare_sql_values_exact_comp(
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
fn eval_field_ref_tri(
  lhs : @driver.SqlValue?,
  op : @core.ScalarCompareOp,
  rhs : @driver.SqlValue?,
) -> TriBool {
  match (lhs, rhs) {
    (Some(lv), Some(rv)) if !lv.is_null() && !rv.is_null() =>
      match compare_sql_values_exact_comp(lv, rv) {
        None => TriBool::Unknown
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
            TriBool::True
          } else {
            TriBool::False
          }
        }
      }
    _ => TriBool::Unknown
  }
}

///|
fn eval_bool_exp_with_lookup(
  exp : @core.BoolExp,
  lookup : (String) -> @driver.SqlValue?,
) -> TriBool {
  match exp {
    @core.BoolExp::True => TriBool::True
    @core.BoolExp::False => TriBool::False
    @core.BoolExp::Not(inner) =>
      tri_not(eval_bool_exp_with_lookup(inner, lookup))
    @core.BoolExp::And(l, r) =>
      tri_and(
        eval_bool_exp_with_lookup(l, lookup),
        eval_bool_exp_with_lookup(r, lookup),
      )
    @core.BoolExp::Or(l, r) =>
      tri_or(
        eval_bool_exp_with_lookup(l, lookup),
        eval_bool_exp_with_lookup(r, lookup),
      )
    @core.BoolExp::Atom(atom) => eval_match_op_tri(lookup(atom.key), atom.op)
    @core.BoolExp::FieldRef(lhs~, op~, rhs~) =>
      eval_field_ref_tri(lookup(lhs), op, lookup(rhs))
    @core.BoolExp::HierarchyMatch(..)
    | @core.BoolExp::Exists(..)
    | @core.BoolExp::NotExists(..) => TriBool::False
  }
}

///|
fn eval_bool_exp_with_atom_tri(
  exp : @core.BoolExp,
  eval_atom : (@core.MatchAtom) -> TriBool,
  lookup_field~ : ((String) -> @driver.SqlValue?)? = None,
) -> TriBool {
  match exp {
    @core.BoolExp::True => TriBool::True
    @core.BoolExp::False => TriBool::False
    @core.BoolExp::Not(inner) =>
      tri_not(eval_bool_exp_with_atom_tri(inner, eval_atom, lookup_field~))
    @core.BoolExp::And(l, r) =>
      tri_and(
        eval_bool_exp_with_atom_tri(l, eval_atom, lookup_field~),
        eval_bool_exp_with_atom_tri(r, eval_atom, lookup_field~),
      )
    @core.BoolExp::Or(l, r) =>
      tri_or(
        eval_bool_exp_with_atom_tri(l, eval_atom, lookup_field~),
        eval_bool_exp_with_atom_tri(r, eval_atom, lookup_field~),
      )
    @core.BoolExp::Atom(atom) => eval_atom(atom)
    @core.BoolExp::FieldRef(lhs~, op~, rhs~) =>
      match lookup_field {
        Some(lookup) => eval_field_ref_tri(lookup(lhs), op, lookup(rhs))
        None => TriBool::False
      }
    @core.BoolExp::HierarchyMatch(..)
    | @core.BoolExp::Exists(..)
    | @core.BoolExp::NotExists(..) => TriBool::False
  }
}

///|
fn eval_bool_exp_with_atom_eval(
  exp : @core.BoolExp,
  eval_atom : (@core.MatchAtom) -> TriBool,
  lookup_field~ : ((String) -> @driver.SqlValue?)? = None,
) -> Bool {
  match eval_bool_exp_with_atom_tri(exp, eval_atom, lookup_field~) {
    TriBool::True => true
    _ => false
  }
}

///|
fn eval_record_bool_exp(exp : @core.BoolExp, rec : @storage.Record) -> Bool {
  match
    eval_bool_exp_with_lookup(exp, fn(key) {
      extract_field_from_record(rec, key)
    }) {
    TriBool::True => true
    _ => false
  }
}

///|
fn eval_event_bool_exp(
  exp : @core.BoolExp,
  event : @storage.RecordMutationEvent,
) -> Bool {
  let lookup = fn(key : String) -> @driver.SqlValue? {
    if key == "record_id" {
      return Some(@driver.SqlValue::Text(event.record_id))
    }
    if key == "record_name" {
      return Some(@driver.SqlValue::Text(event.record_name))
    }
    if key.has_prefix("old_record.") {
      let rest = key[11:].to_owned()
      return match event.old_record {
        Some(rec) =>
          match extract_field_from_record(rec, rest) {
            Some(v) => Some(v)
            None =>
              if rest == "id" && event.record_id.length() > 0 {
                Some(@driver.SqlValue::Text(event.record_id))
              } else {
                None
              }
          }
        None => None
      }
    }
    if key.has_prefix("record.") {
      let rest = key[7:].to_owned()
      return match event.record {
        Some(rec) =>
          match extract_field_from_record(rec, rest) {
            Some(v) => Some(v)
            None =>
              if rest == "id" && event.record_id.length() > 0 {
                Some(@driver.SqlValue::Text(event.record_id))
              } else {
                None
              }
          }
        None => None
      }
    }
    let val = match event.record {
      Some(rec) => extract_field_from_record(rec, key)
      None =>
        match event.old_record {
          Some(old_rec) => extract_field_from_record(old_rec, key)
          None => None
        }
    }
    match val {
      Some(v) => Some(v)
      None =>
        if key == "id" && event.record_id.length() > 0 {
          Some(@driver.SqlValue::Text(event.record_id))
        } else {
          None
        }
    }
  }
  match eval_bool_exp_with_lookup(exp, lookup) {
    TriBool::True => true
    _ => false
  }
}

///|
/// Returns `true` if `exp` contains any ordered comparison against `Null`
/// (`Gt`/`Gte`/`Lt`/`Lte(Null)`), which `sql_compiler.mbt` rejects with
/// `StorageError::InvalidQuery`.
fn bool_exp_has_null_order_cmp(exp : @core.BoolExp) -> Bool {
  match exp {
    @core.BoolExp::True | @core.BoolExp::False => false
    @core.BoolExp::HierarchyMatch(..)
    | @core.BoolExp::FieldRef(..)
    | @core.BoolExp::Exists(..)
    | @core.BoolExp::NotExists(..) => false
    @core.BoolExp::Not(inner) => bool_exp_has_null_order_cmp(inner)
    @core.BoolExp::And(l, r) | @core.BoolExp::Or(l, r) =>
      bool_exp_has_null_order_cmp(l) || bool_exp_has_null_order_cmp(r)
    @core.BoolExp::Atom(atom) =>
      match atom.op {
        @core.MatchOp::Gt(bound)
        | @core.MatchOp::Gte(bound)
        | @core.MatchOp::Lt(bound)
        | @core.MatchOp::Lte(bound) => bound.is_null()
        _ => false
      }
  }
}

///|
/// Compiles a `@core.BoolExp` into a `@storage.MatchExp` by delegating strictly
/// to the single upstream authoritative compiler `@storage.bool_exp_to_match_exp`,
/// returning `None` only when ordered-vs-`Null` comparisons (`Gt/Gte/Lt/Lte(Null)`)
/// are present so SQL compilation does not raise `StorageError::InvalidQuery`.
fn compile_bool_exp_to_match_exp(exp : @core.BoolExp) -> @storage.MatchExp? {
  if bool_exp_has_null_order_cmp(exp) {
    None
  } else {
    Some(@storage.bool_exp_to_match_exp(exp))
  }
}

///|
fn keys_intersect(a : Array[String], b : Array[String]) -> Bool {
  for k in a {
    if b.contains(k) {
      return true
    }
  }
  false
}
