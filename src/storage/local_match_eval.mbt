///|
/// Kleene 3-valued truth value matching SQL `WHERE` evaluation (`TRUE`, `FALSE`, `UNKNOWN`).
#derive(Eq)
priv enum TriBool {
  True
  False
  Unknown
}

///|
fn tri_and(a : TriBool, b : TriBool) -> TriBool {
  match (a, b) {
    (TriBool::False, _) | (_, TriBool::False) => TriBool::False
    (TriBool::True, TriBool::True) => TriBool::True
    _ => TriBool::Unknown
  }
}

///|
fn tri_or(a : TriBool, b : TriBool) -> TriBool {
  match (a, b) {
    (TriBool::True, _) | (_, TriBool::True) => TriBool::True
    (TriBool::False, TriBool::False) => TriBool::False
    _ => TriBool::Unknown
  }
}

///|
fn tri_not(a : TriBool) -> TriBool {
  match a {
    TriBool::True => TriBool::False
    TriBool::False => TriBool::True
    TriBool::Unknown => TriBool::Unknown
  }
}

///|
fn is_direct_builtin_column(mapping : EntityMapping, field : String) -> Bool {
  if field.contains(".") {
    return false
  }
  match mapping.column_by_property.get(field) {
    Some(col) =>
      match col.logical_kind {
        ColumnLogicalKind::Custom(_) => false
        _ => true
      }
    None => false
  }
}

///|
/// Returns `true` iff `exp` references ONLY direct built-in columns on `mapping`
/// (zero relation hops, zero dotted paths, zero `CustomOp`, zero custom `PropertyType` columns),
/// meaning it can be evaluated in memory in a single pass with exact SQL 3-valued semantics.
pub fn is_local_only_match_exp(mapping : EntityMapping, exp : MatchExp) -> Bool {
  match exp {
    MatchExp::All => true
    MatchExp::Eq(f, _)
    | MatchExp::Ne(f, _)
    | MatchExp::Gt(f, _)
    | MatchExp::Gte(f, _)
    | MatchExp::Lt(f, _)
    | MatchExp::Lte(f, _)
    | MatchExp::IsNull(f)
    | MatchExp::IsNotNull(f)
    | MatchExp::In(f, _)
    | MatchExp::NotIn(f, _)
    | MatchExp::Like(f, _)
    | MatchExp::NotLike(f, _)
    | MatchExp::Contains(f, _)
    | MatchExp::StartsWith(f, _)
    | MatchExp::EndsWith(f, _)
    | MatchExp::Between(f, _, _) => is_direct_builtin_column(mapping, f)
    MatchExp::FieldRef(l, _, r) =>
      is_direct_builtin_column(mapping, l) &&
      is_direct_builtin_column(mapping, r)
    MatchExp::And(_, _) | MatchExp::Or(_, _) =>
      exp.terms().all(term => is_local_only_match_exp(mapping, term))
    MatchExp::Not(inner) => is_local_only_match_exp(mapping, inner)
    MatchExp::RelationMatch(_, _)
    | MatchExp::RelationLinkMatch(_, _, _)
    | MatchExp::HierarchyMatch(..)
    | MatchExp::Exists(..)
    | MatchExp::NotExists(..)
    | MatchExp::CustomOp(_, _, _) => false
  }
}

///|
/// Collects all direct column property names referenced by a local-only `MatchExp`.
fn collect_local_match_columns(
  mapping : EntityMapping,
  exp : MatchExp,
  out : Array[String],
) -> Unit {
  match exp {
    MatchExp::All => ()
    MatchExp::Eq(f, _)
    | MatchExp::Ne(f, _)
    | MatchExp::Gt(f, _)
    | MatchExp::Gte(f, _)
    | MatchExp::Lt(f, _)
    | MatchExp::Lte(f, _)
    | MatchExp::IsNull(f)
    | MatchExp::IsNotNull(f)
    | MatchExp::In(f, _)
    | MatchExp::NotIn(f, _)
    | MatchExp::Like(f, _)
    | MatchExp::NotLike(f, _)
    | MatchExp::Contains(f, _)
    | MatchExp::StartsWith(f, _)
    | MatchExp::EndsWith(f, _)
    | MatchExp::Between(f, _, _) =>
      if mapping.column_by_property.contains(f) {
        append_unique_str(out, f)
      }
    MatchExp::FieldRef(l, _, r) => {
      if mapping.column_by_property.contains(l) {
        append_unique_str(out, l)
      }
      if mapping.column_by_property.contains(r) {
        append_unique_str(out, r)
      }
    }
    MatchExp::And(_, _) | MatchExp::Or(_, _) =>
      for term in exp.terms() {
        collect_local_match_columns(mapping, term, out)
      }
    MatchExp::Not(inner) => collect_local_match_columns(mapping, inner, out)
    MatchExp::RelationMatch(_, _)
    | MatchExp::RelationLinkMatch(_, _, _)
    | MatchExp::HierarchyMatch(..)
    | MatchExp::Exists(..)
    | MatchExp::NotExists(..)
    | MatchExp::CustomOp(_, _, _) => ()
  }
}

///|
/// Collects all property names referenced by a `@core.ScalarExpr`.
fn collect_scalar_expr_columns(
  expr : @core.ScalarExpr,
  out : Array[String],
) -> Unit {
  match expr {
    @core.ScalarExpr::Column(name) => append_unique_str(out, name)
    @core.ScalarExpr::IntLit(_)
    | @core.ScalarExpr::FloatLit(_)
    | @core.ScalarExpr::DecimalLit(_)
    | @core.ScalarExpr::StringLit(_)
    | @core.ScalarExpr::BoolLit(_)
    | @core.ScalarExpr::NullLit => ()
    @core.ScalarExpr::Neg(inner)
    | @core.ScalarExpr::Abs(inner)
    | @core.ScalarExpr::Not(inner)
    | @core.ScalarExpr::IsNull(inner)
    | @core.ScalarExpr::IsNotNull(inner) =>
      collect_scalar_expr_columns(inner, out)
    @core.ScalarExpr::Coalesce(items) =>
      for item in items {
        collect_scalar_expr_columns(item, out)
      }
    @core.ScalarExpr::Binary(lhs~, rhs~, ..)
    | @core.ScalarExpr::Compare(lhs~, rhs~, ..) => {
      collect_scalar_expr_columns(lhs, out)
      collect_scalar_expr_columns(rhs, out)
    }
    @core.ScalarExpr::And(_, _) | @core.ScalarExpr::Or(_, _) =>
      for term in expr.terms() {
        collect_scalar_expr_columns(term, out)
      }
    @core.ScalarExpr::If(cond~, then_expr~, else_expr~) => {
      collect_scalar_expr_columns(cond, out)
      collect_scalar_expr_columns(then_expr, out)
      collect_scalar_expr_columns(else_expr, out)
    }
  }
}

///|
/// Collects all property names referenced by any `Check` constraint on `managed_constraints`.
fn collect_check_constraint_columns(
  managed_constraints : Array[ManagedConstraintSpec],
  out : Array[String],
) -> Unit {
  for mc in managed_constraints {
    if mc.kind == ManagedConstraintKind::Check {
      match mc.check_expr {
        Some(expr) => collect_scalar_expr_columns(expr, out)
        None => ()
      }
    }
  }
}

///|
priv enum LikeToken {
  AnySeq
  AnyChar
  Literal(Char)
}

///|
/// Case-sensitive SQL `LIKE ... ESCAPE '\'` matcher using O(N * M) dynamic programming
/// over Unicode codepoints (`Array[Char]`), matching PostgreSQL `LIKE` and SQLite with
/// `PRAGMA case_sensitive_like = ON`.
fn sql_like_match(text : String, pattern : String) -> Bool {
  let pat_chars = pattern.to_array()
  let tokens : Array[LikeToken] = []
  let mut i = 0
  while i < pat_chars.length() {
    let ch = pat_chars[i]
    if ch == '\\' {
      if i + 1 < pat_chars.length() {
        tokens.push(LikeToken::Literal(pat_chars[i + 1]))
        i = i + 2
      } else {
        tokens.push(LikeToken::Literal('\\'))
        i = i + 1
      }
    } else if ch == '%' {
      // Collapse consecutive '%' tokens
      if tokens.length() == 0 {
        tokens.push(LikeToken::AnySeq)
      } else {
        match tokens[tokens.length() - 1] {
          LikeToken::AnySeq => ()
          _ => tokens.push(LikeToken::AnySeq)
        }
      }
      i = i + 1
    } else if ch == '_' {
      tokens.push(LikeToken::AnyChar)
      i = i + 1
    } else {
      tokens.push(LikeToken::Literal(ch))
      i = i + 1
    }
  }
  let text_chars = text.to_array()
  let n = text_chars.length()
  let m = tokens.length()
  let mut dp : Array[Bool] = Array::make(m + 1, false)
  dp[0] = true
  for j = 1; j <= m; j = j + 1 {
    match tokens[j - 1] {
      LikeToken::AnySeq => dp[j] = dp[j - 1]
      _ => dp[j] = false
    }
  }
  for ti = 0; ti < n; ti = ti + 1 {
    let tc = text_chars[ti]
    let next_dp : Array[Bool] = Array::make(m + 1, false)
    for j = 1; j <= m; j = j + 1 {
      match tokens[j - 1] {
        LikeToken::AnySeq => next_dp[j] = dp[j] || next_dp[j - 1]
        LikeToken::AnyChar => next_dp[j] = dp[j - 1]
        LikeToken::Literal(pc) => next_dp[j] = dp[j - 1] && tc == pc
      }
    }
    dp = next_dp
  }
  dp[m]
}

///|
/// Compares two non-null logical `SqlValue`s with SQL ordering semantics:
/// - `Text`: UTF-8 codepoint `lexical_compare` (matching PG `COLLATE "C"` and SQLite `BINARY`).
/// - `Decimal`: exact `BigInt` comparison via `@core.DecimalValue::compare` (any scales).
/// - `Int`/`Float`/`Decimal`: exact cross-numeric ordering.
/// Returns `None` if either value is `Null` or `NaN` or incomparable.
fn compare_sql_values_exact(
  a : @driver.SqlValue,
  b : @driver.SqlValue,
) -> Int32? raise StorageError {
  match (a, b) {
    (@driver.SqlValue::Null, _) | (_, @driver.SqlValue::Null) => None
    (@driver.SqlValue::Int(x), @driver.SqlValue::Int(y)) =>
      Some(if x < y { -1 } else if x > y { 1 } else { 0 })
    (@driver.SqlValue::Float(x), @driver.SqlValue::Float(y)) =>
      if x.is_nan() || y.is_nan() {
        None
      } else {
        Some(if x < y { -1 } else if x > y { 1 } else { 0 })
      }
    (@driver.SqlValue::Int(x), @driver.SqlValue::Float(y)) =>
      if y.is_nan() {
        None
      } else {
        let xd = x.to_double()
        Some(if xd < y { -1 } else if xd > y { 1 } else { 0 })
      }
    (@driver.SqlValue::Float(x), @driver.SqlValue::Int(y)) =>
      if x.is_nan() {
        None
      } else {
        let yd = y.to_double()
        Some(if x < yd { -1 } else if x > yd { 1 } else { 0 })
      }
    (@driver.SqlValue::Decimal(x), @driver.SqlValue::Decimal(y)) =>
      Some(x.compare(y))
    (@driver.SqlValue::Decimal(x), @driver.SqlValue::Int(y)) => {
      let yd = @core.DecimalValue::from_int64(y, scale=0) catch {
        err => raise decimal_from_decimal_err(err)
      }
      Some(x.compare(yd))
    }
    (@driver.SqlValue::Int(x), @driver.SqlValue::Decimal(y)) => {
      let xd = @core.DecimalValue::from_int64(x, scale=0) catch {
        err => raise decimal_from_decimal_err(err)
      }
      Some(xd.compare(y))
    }
    (@driver.SqlValue::Decimal(x), @driver.SqlValue::Float(y)) =>
      if y.is_nan() || y.is_inf() {
        None
      } else {
        let yd = @core.DecimalValue::from_string(y.to_string()) catch {
          err => raise decimal_from_decimal_err(err)
        }
        Some(x.compare(yd))
      }
    (@driver.SqlValue::Float(x), @driver.SqlValue::Decimal(y)) =>
      if x.is_nan() || x.is_inf() {
        None
      } else {
        let xd = @core.DecimalValue::from_string(x.to_string()) catch {
          err => raise decimal_from_decimal_err(err)
        }
        Some(xd.compare(y))
      }
    (@driver.SqlValue::Text(x), @driver.SqlValue::Text(y)) =>
      Some(x.lexical_compare(y))
    (@driver.SqlValue::Bool(x), @driver.SqlValue::Bool(y)) =>
      Some(
        match (x, y) {
          (false, true) => -1
          (true, false) => 1
          _ => 0
        },
      )
    (@driver.SqlValue::Bytes(x), @driver.SqlValue::Bytes(y)) => {
      let min_len = if x.length() < y.length() {
        x.length()
      } else {
        y.length()
      }
      for i = 0; i < min_len; i = i + 1 {
        if x[i] < y[i] {
          return Some(-1)
        } else if x[i] > y[i] {
          return Some(1)
        }
      }
      Some(
        if x.length() < y.length() {
          -1
        } else if x.length() > y.length() {
          1
        } else {
          0
        },
      )
    }
    _ => None
  }
}

///|
fn ERStorage::normalize_local_literal(
  self : ERStorage,
  col : ColumnMapping,
  val : @driver.SqlValue,
) -> @driver.SqlValue raise StorageError {
  if val.is_null() {
    return @driver.SqlValue::Null
  }
  let encoded = self.encode_match_value_for_column(col, val)
  self.decode_value_for_column(col, encoded)
}

///|
fn eval_cmp_tri(
  lhs : @driver.SqlValue,
  rhs : @driver.SqlValue,
  op : FieldRefOp,
) -> TriBool raise StorageError {
  if lhs.is_null() || rhs.is_null() {
    return TriBool::Unknown
  }
  match compare_sql_values_exact(lhs, rhs) {
    None => TriBool::Unknown
    Some(ord) => {
      let ok = match op {
        FieldRefOp::Eq => ord == 0
        FieldRefOp::Ne => ord != 0
        FieldRefOp::Gt => ord > 0
        FieldRefOp::Gte => ord >= 0
        FieldRefOp::Lt => ord < 0
        FieldRefOp::Lte => ord <= 0
      }
      if ok {
        TriBool::True
      } else {
        TriBool::False
      }
    }
  }
}

///|
fn sql_value_to_text_for_like(v : @driver.SqlValue) -> String {
  match v {
    @driver.SqlValue::Text(s) => s
    @driver.SqlValue::Int(i) => i.to_string()
    @driver.SqlValue::Float(f) => f.to_string()
    @driver.SqlValue::Decimal(d) => d.to_string()
    @driver.SqlValue::Bool(b) => if b { "true" } else { "false" }
    @driver.SqlValue::Null => ""
    @driver.SqlValue::Bytes(bs) => bs.to_string()
  }
}

///|
/// Evaluates a local-only `MatchExp` directly against in-memory row `fields` using exact
/// Kleene 3-valued `NULL` semantics matching SQLite and PostgreSQL SQL evaluation.
fn ERStorage::eval_local_match_exp(
  self : ERStorage,
  mapping : EntityMapping,
  exp : MatchExp,
  fields : Map[String, @driver.SqlValue],
) -> TriBool raise StorageError {
  match exp {
    MatchExp::All => TriBool::True
    MatchExp::And(_, _) =>
      exp.fold_terms(term => self.eval_local_match_exp(mapping, term, fields), (
        l,
        r,
      ) => tri_and(l, r))
    MatchExp::Or(_, _) =>
      exp.fold_terms(term => self.eval_local_match_exp(mapping, term, fields), (
        l,
        r,
      ) => tri_or(l, r))
    MatchExp::Not(inner) =>
      tri_not(self.eval_local_match_exp(mapping, inner, fields))
    MatchExp::IsNull(f) => {
      let _ = require_column(mapping, f)
      match fields.get(f) {
        None | Some(@driver.SqlValue::Null) => TriBool::True
        Some(_) => TriBool::False
      }
    }
    MatchExp::IsNotNull(f) => {
      let _ = require_column(mapping, f)
      match fields.get(f) {
        None | Some(@driver.SqlValue::Null) => TriBool::False
        Some(_) => TriBool::True
      }
    }
    MatchExp::Eq(f, val) => {
      let col = require_column(mapping, f)
      let lhs = fields.get(f).unwrap_or(@driver.SqlValue::Null)
      if val.is_null() {
        // Matches sql_compiler.mbt: Eq(f, Null) compiles to `IS NULL`
        if lhs.is_null() {
          TriBool::True
        } else {
          TriBool::False
        }
      } else {
        let rhs = self.normalize_local_literal(col, val)
        eval_cmp_tri(lhs, rhs, FieldRefOp::Eq)
      }
    }
    MatchExp::Ne(f, val) => {
      let col = require_column(mapping, f)
      let lhs = fields.get(f).unwrap_or(@driver.SqlValue::Null)
      if val.is_null() {
        // Matches sql_compiler.mbt: Ne(f, Null) compiles to `IS NOT NULL`
        if lhs.is_null() {
          TriBool::False
        } else {
          TriBool::True
        }
      } else {
        let rhs = self.normalize_local_literal(col, val)
        eval_cmp_tri(lhs, rhs, FieldRefOp::Ne)
      }
    }
    MatchExp::Gt(f, val) => {
      let col = require_column(mapping, f)
      let lhs = fields.get(f).unwrap_or(@driver.SqlValue::Null)
      let rhs = self.normalize_local_literal(col, val)
      eval_cmp_tri(lhs, rhs, FieldRefOp::Gt)
    }
    MatchExp::Gte(f, val) => {
      let col = require_column(mapping, f)
      let lhs = fields.get(f).unwrap_or(@driver.SqlValue::Null)
      let rhs = self.normalize_local_literal(col, val)
      eval_cmp_tri(lhs, rhs, FieldRefOp::Gte)
    }
    MatchExp::Lt(f, val) => {
      let col = require_column(mapping, f)
      let lhs = fields.get(f).unwrap_or(@driver.SqlValue::Null)
      let rhs = self.normalize_local_literal(col, val)
      eval_cmp_tri(lhs, rhs, FieldRefOp::Lt)
    }
    MatchExp::Lte(f, val) => {
      let col = require_column(mapping, f)
      let lhs = fields.get(f).unwrap_or(@driver.SqlValue::Null)
      let rhs = self.normalize_local_literal(col, val)
      eval_cmp_tri(lhs, rhs, FieldRefOp::Lte)
    }
    MatchExp::Between(f, lo, hi) => {
      let col = require_column(mapping, f)
      let lhs = fields.get(f).unwrap_or(@driver.SqlValue::Null)
      let lo_norm = self.normalize_local_literal(col, lo)
      let hi_norm = self.normalize_local_literal(col, hi)
      tri_and(
        eval_cmp_tri(lhs, lo_norm, FieldRefOp::Gte),
        eval_cmp_tri(lhs, hi_norm, FieldRefOp::Lte),
      )
    }
    MatchExp::In(f, values) => {
      let col = require_column(mapping, f)
      if values.length() == 0 {
        return TriBool::False
      }
      let lhs = fields.get(f).unwrap_or(@driver.SqlValue::Null)
      if lhs.is_null() {
        return TriBool::Unknown
      }
      let mut saw_unknown = false
      for v in values {
        if v.is_null() {
          saw_unknown = true
        } else {
          let rhs = self.normalize_local_literal(col, v)
          match eval_cmp_tri(lhs, rhs, FieldRefOp::Eq) {
            TriBool::True => return TriBool::True
            TriBool::Unknown => saw_unknown = true
            TriBool::False => ()
          }
        }
      }
      if saw_unknown {
        TriBool::Unknown
      } else {
        TriBool::False
      }
    }
    MatchExp::NotIn(f, values) => {
      let col = require_column(mapping, f)
      if values.length() == 0 {
        return TriBool::True
      }
      let lhs = fields.get(f).unwrap_or(@driver.SqlValue::Null)
      if lhs.is_null() {
        return TriBool::Unknown
      }
      let mut saw_unknown = false
      for v in values {
        if v.is_null() {
          saw_unknown = true
        } else {
          let rhs = self.normalize_local_literal(col, v)
          match eval_cmp_tri(lhs, rhs, FieldRefOp::Eq) {
            TriBool::True => return TriBool::False
            TriBool::Unknown => saw_unknown = true
            TriBool::False => ()
          }
        }
      }
      if saw_unknown {
        TriBool::Unknown
      } else {
        TriBool::True
      }
    }
    MatchExp::Like(f, pat) => {
      let _ = require_column(mapping, f)
      match fields.get(f) {
        None | Some(@driver.SqlValue::Null) => TriBool::Unknown
        Some(@driver.SqlValue::Text(s)) =>
          if sql_like_match(s, pat) {
            TriBool::True
          } else {
            TriBool::False
          }
        Some(other) =>
          if sql_like_match(sql_value_to_text_for_like(other), pat) {
            TriBool::True
          } else {
            TriBool::False
          }
      }
    }
    MatchExp::NotLike(f, pat) =>
      tri_not(
        self.eval_local_match_exp(mapping, MatchExp::Like(f, pat), fields),
      )
    MatchExp::Contains(f, needle) => {
      let _ = require_column(mapping, f)
      match fields.get(f) {
        None | Some(@driver.SqlValue::Null) => TriBool::Unknown
        Some(@driver.SqlValue::Text(s)) =>
          if s.contains(needle) {
            TriBool::True
          } else {
            TriBool::False
          }
        Some(other) =>
          if sql_value_to_text_for_like(other).contains(needle) {
            TriBool::True
          } else {
            TriBool::False
          }
      }
    }
    MatchExp::StartsWith(f, prefix) => {
      let _ = require_column(mapping, f)
      match fields.get(f) {
        None | Some(@driver.SqlValue::Null) => TriBool::Unknown
        Some(@driver.SqlValue::Text(s)) =>
          if s.has_prefix(prefix) {
            TriBool::True
          } else {
            TriBool::False
          }
        Some(other) =>
          if sql_value_to_text_for_like(other).has_prefix(prefix) {
            TriBool::True
          } else {
            TriBool::False
          }
      }
    }
    MatchExp::EndsWith(f, suffix) => {
      let _ = require_column(mapping, f)
      match fields.get(f) {
        None | Some(@driver.SqlValue::Null) => TriBool::Unknown
        Some(@driver.SqlValue::Text(s)) =>
          if s.has_suffix(suffix) {
            TriBool::True
          } else {
            TriBool::False
          }
        Some(other) =>
          if sql_value_to_text_for_like(other).has_suffix(suffix) {
            TriBool::True
          } else {
            TriBool::False
          }
      }
    }
    MatchExp::FieldRef(lf, op, rf) => {
      let _ = require_column(mapping, lf)
      let _ = require_column(mapping, rf)
      let lhs = fields.get(lf).unwrap_or(@driver.SqlValue::Null)
      let rhs = fields.get(rf).unwrap_or(@driver.SqlValue::Null)
      eval_cmp_tri(lhs, rhs, op)
    }
    MatchExp::RelationMatch(_, _)
    | MatchExp::RelationLinkMatch(_, _, _)
    | MatchExp::HierarchyMatch(..)
    | MatchExp::Exists(..)
    | MatchExp::NotExists(..)
    | MatchExp::CustomOp(_, _, _) =>
      raise StorageError::InvalidQuery(
        "eval_local_match_exp called on non-local MatchExp",
      )
  }
}

///|
/// Evaluates a local-only `MatchExp` to a `Bool` (`true` iff 3-valued evaluation yields `TriBool::True`).
pub fn ERStorage::eval_local_match_exp_bool(
  self : ERStorage,
  mapping : EntityMapping,
  exp : MatchExp,
  fields : Map[String, @driver.SqlValue],
) -> Bool raise StorageError {
  self.eval_local_match_exp(mapping, exp, fields) == TriBool::True
}
