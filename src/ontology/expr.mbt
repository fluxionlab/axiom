///|
/// Canonical reference to an entity column `(entity, col)`.
#derive(Eq, Hash, Compare, Debug)
pub(all) struct ColRef {
  entity : String
  col : String
}

///|
/// Constructs a column reference.
pub fn ColRef::new(entity : String, col : String) -> ColRef {
  { entity, col, }
}

///|
/// Unary closed-algebra expression operator.
#derive(Eq, Debug)
pub(all) enum UnaryOp {
  Not
  Neg
  IsNull
  IsNotNull
  Abs
  Substring(start~ : Int32, length~ : Int32)
}

///|
/// Binary closed-algebra expression operator.
#derive(Eq, Debug)
pub(all) enum BinaryOp {
  Add
  Sub
  Mul
  Div
  Mod
  Eq
  Neq
  Lt
  Lte
  Gt
  Gte
  And
  Or
  Min
  Max
  Coalesce
}

///|
/// Closed value/predicate expression AST used in transition bodies, guards, gates,
/// derived scalar definitions, `ArgOrder`, and query filters.
/// Deliberately excludes `Has(..)` so policy-only existence probes cannot appear in queries.
#derive(Eq, Debug)
pub(all) enum Expr {
  LitInt(Int64)
  LitDecimal(unscaled~ : String, scale~ : Int32)
  LitString(String)
  LitBool(Bool)
  LitNull
  TargetCol(entity~ : String, col~ : String)
  CauseCol(entity~ : String, col~ : String)
  EntityCol(entity~ : String, row_id_expr~ : Expr, col~ : String)
  JoinCol(join_alias~ : String, col~ : String)
  Param(String)
  ArgField(String)
  TargetPk
  TargetVersion
  CausePk
  CallerId
  NowMs
  Unary(UnaryOp, Expr)
  Binary(BinaryOp, Expr, Expr)
  IfElse(cond~ : Expr, then_expr~ : Expr, else_expr~ : Expr)
  VisibleOr(col_expr~ : Expr, fallback~ : Expr)
  RoundDiv(
    lhs~ : Expr,
    rhs~ : Expr,
    rounding~ : RoundingMode,
    out_scale~ : Int32,
  )
  JsonObject(fields~ : ReadOnlyArray[(String, Expr)])
  InParam(expr~ : Expr, param~ : String)
  NotInParam(expr~ : Expr, param~ : String)
  StartsWith(expr~ : Expr, prefix~ : Expr)
}

///|
/// Constructs an immutable `Expr::JsonObject` from a key-expression array.
pub fn expr_json_object(fields : Array[(String, Expr)]) -> Expr {
  Expr::JsonObject(fields=ReadOnlyArray::from_array(fields))
}

///|
/// Policy-only predicate AST. `Has(..)` exists exclusively here (never in `Expr`),
/// statically blocking policy-bypassing existence probes from appearing in queries.
#derive(Eq, Debug)
pub(all) enum PolicyExpr {
  AllowAll
  DenyAll
  Predicate(Expr)
  Has(entity~ : String, predicate~ : PolicyExpr)
  IsLive(subject_expr~ : Expr, is_caller_param_derived~ : Bool)
  IsLiveEntity(
    subject_entity~ : String,
    subject_expr~ : Expr,
    live_col~ : String?,
    live_states~ : ReadOnlyArray[String],
  )
  OnlyBy(col~ : String)
  OnlyToExclude
  And(PolicyExpr, PolicyExpr)
  Or(PolicyExpr, PolicyExpr)
  Not(PolicyExpr)
}

///|
/// Wraps a policy-only existence predicate `Has(entity, predicate)`.
pub fn policy_has(entity : String, predicate : PolicyExpr) -> PolicyExpr {
  PolicyExpr::Has(entity~, predicate~)
}

///|
/// Wraps a policy-only subject-liveness predicate targeting `subject_entity`
/// (verified against `_erased = FALSE` and optional `live_col IN live_states`).
pub fn policy_is_live_entity(
  subject_entity~ : String,
  subject_expr~ : Expr,
  live_col~ : String? = None,
  live_states~ : Array[String] = [],
) -> PolicyExpr {
  PolicyExpr::IsLiveEntity(
    subject_entity~,
    subject_expr~,
    live_col~,
    live_states=ReadOnlyArray::from_array(live_states),
  )
}

///|
/// Validated query filter wrapper accepting ONLY closed `Expr` (never `PolicyExpr`).
#derive(Eq, Debug)
pub struct QueryFilter {
  priv expr : Expr
}

///|
/// Constructs a query `WHERE` filter from a closed `Expr`.
pub fn query_where(predicate : Expr) -> QueryFilter {
  { expr: predicate, }
}

///|
/// Returns the underlying closed `Expr` of a query filter.
pub fn QueryFilter::expr(self : QueryFilter) -> Expr {
  self.expr
}

///|
fn collect_expr_reads_into(
  expr : Expr,
  seen : Map[ColRef, Bool],
  out : Array[ColRef],
) -> Unit {
  match expr {
    LitInt(_)
    | LitDecimal(_)
    | LitString(_)
    | LitBool(_)
    | LitNull
    | JoinCol(..)
    | Param(_)
    | ArgField(_)
    | TargetPk
    | TargetVersion
    | CausePk
    | CallerId
    | NowMs => ()
    TargetCol(entity~, col~) | CauseCol(entity~, col~) => {
      let c = ColRef::new(entity, col)
      if !seen.contains(c) {
        seen[c] = true
        out.push(c)
      }
    }
    EntityCol(entity~, row_id_expr~, col~) => {
      collect_expr_reads_into(row_id_expr, seen, out)
      let c = ColRef::new(entity, col)
      if !seen.contains(c) {
        seen[c] = true
        out.push(c)
      }
    }
    Unary(_, inner) => collect_expr_reads_into(inner, seen, out)
    Binary(_, lhs, rhs) => {
      collect_expr_reads_into(lhs, seen, out)
      collect_expr_reads_into(rhs, seen, out)
    }
    IfElse(cond~, then_expr~, else_expr~) => {
      collect_expr_reads_into(cond, seen, out)
      collect_expr_reads_into(then_expr, seen, out)
      collect_expr_reads_into(else_expr, seen, out)
    }
    VisibleOr(col_expr~, fallback~) => {
      collect_expr_reads_into(col_expr, seen, out)
      collect_expr_reads_into(fallback, seen, out)
    }
    RoundDiv(lhs~, rhs~, ..) => {
      collect_expr_reads_into(lhs, seen, out)
      collect_expr_reads_into(rhs, seen, out)
    }
    JsonObject(fields~) =>
      for kv in fields {
        collect_expr_reads_into(kv.1, seen, out)
      }
    InParam(expr~, ..) | NotInParam(expr~, ..) =>
      collect_expr_reads_into(expr, seen, out)
    StartsWith(expr~, prefix~) => {
      collect_expr_reads_into(expr, seen, out)
      collect_expr_reads_into(prefix, seen, out)
    }
  }
}

///|
/// Mechanically extracts every `(entity, col)` read by a closed `Expr`.
pub fn extract_expr_reads(expr : Expr) -> ReadOnlyArray[ColRef] {
  let seen : Map[ColRef, Bool] = Map([])
  let out : Array[ColRef] = []
  collect_expr_reads_into(expr, seen, out)
  out.sort()
  ReadOnlyArray::from_array(out)
}

///|
/// Returns true iff `expr` performs a cross-row or cross-entity read relative to `own_entity`.
pub fn expr_has_cross_row_or_entity_read(
  expr : Expr,
  own_entity : String,
) -> Bool {
  match expr {
    LitInt(_)
    | LitDecimal(_)
    | LitString(_)
    | LitBool(_)
    | LitNull
    | Param(_)
    | ArgField(_)
    | TargetPk
    | TargetVersion
    | CausePk
    | CallerId
    | NowMs => false
    TargetCol(entity~, ..) => entity != own_entity
    CauseCol(..) => true
    EntityCol(..) => true
    JoinCol(..) => true
    Unary(_, inner) => expr_has_cross_row_or_entity_read(inner, own_entity)
    Binary(_, lhs, rhs) =>
      expr_has_cross_row_or_entity_read(lhs, own_entity) ||
      expr_has_cross_row_or_entity_read(rhs, own_entity)
    IfElse(cond~, then_expr~, else_expr~) =>
      expr_has_cross_row_or_entity_read(cond, own_entity) ||
      expr_has_cross_row_or_entity_read(then_expr, own_entity) ||
      expr_has_cross_row_or_entity_read(else_expr, own_entity)
    VisibleOr(col_expr~, fallback~) =>
      expr_has_cross_row_or_entity_read(col_expr, own_entity) ||
      expr_has_cross_row_or_entity_read(fallback, own_entity)
    RoundDiv(lhs~, rhs~, ..) =>
      expr_has_cross_row_or_entity_read(lhs, own_entity) ||
      expr_has_cross_row_or_entity_read(rhs, own_entity)
    JsonObject(fields~) => {
      for kv in fields {
        if expr_has_cross_row_or_entity_read(kv.1, own_entity) {
          return true
        }
      }
      false
    }
    InParam(expr~, ..) | NotInParam(expr~, ..) =>
      expr_has_cross_row_or_entity_read(expr, own_entity)
    StartsWith(expr~, prefix~) =>
      expr_has_cross_row_or_entity_read(expr, own_entity) ||
      expr_has_cross_row_or_entity_read(prefix, own_entity)
  }
}

///|
/// Returns true iff `expr` references interaction parameters, batch item fields,
/// cause primary key, or cause columns (forbidden in parameterless `SharedTransition` bodies).
pub fn expr_uses_external_input(expr : Expr) -> Bool {
  match expr {
    Param(_)
    | ArgField(_)
    | CausePk
    | CauseCol(..)
    | InParam(..)
    | NotInParam(..) => true
    LitInt(_)
    | LitDecimal(_)
    | LitString(_)
    | LitBool(_)
    | LitNull
    | TargetCol(..)
    | TargetPk
    | TargetVersion
    | JoinCol(..)
    | CallerId
    | NowMs => false
    EntityCol(row_id_expr~, ..) => expr_uses_external_input(row_id_expr)
    Unary(_, inner) => expr_uses_external_input(inner)
    Binary(_, lhs, rhs) =>
      expr_uses_external_input(lhs) || expr_uses_external_input(rhs)
    IfElse(cond~, then_expr~, else_expr~) =>
      expr_uses_external_input(cond) ||
      expr_uses_external_input(then_expr) ||
      expr_uses_external_input(else_expr)
    VisibleOr(col_expr~, fallback~) =>
      expr_uses_external_input(col_expr) || expr_uses_external_input(fallback)
    RoundDiv(lhs~, rhs~, ..) =>
      expr_uses_external_input(lhs) || expr_uses_external_input(rhs)
    JsonObject(fields~) => {
      for kv in fields {
        if expr_uses_external_input(kv.1) {
          return true
        }
      }
      false
    }
    StartsWith(expr~, prefix~) =>
      expr_uses_external_input(expr) || expr_uses_external_input(prefix)
  }
}

///|
/// Returns true iff `expr` references the write-side read-only row version `Expr::TargetVersion`.
pub fn expr_uses_target_version(expr : Expr) -> Bool {
  match expr {
    TargetVersion => true
    EntityCol(row_id_expr~, ..) => expr_uses_target_version(row_id_expr)
    Unary(_, inner) => expr_uses_target_version(inner)
    Binary(_, lhs, rhs) =>
      expr_uses_target_version(lhs) || expr_uses_target_version(rhs)
    IfElse(cond~, then_expr~, else_expr~) =>
      expr_uses_target_version(cond) ||
      expr_uses_target_version(then_expr) ||
      expr_uses_target_version(else_expr)
    VisibleOr(col_expr~, fallback~) =>
      expr_uses_target_version(col_expr) || expr_uses_target_version(fallback)
    RoundDiv(lhs~, rhs~, ..) =>
      expr_uses_target_version(lhs) || expr_uses_target_version(rhs)
    JsonObject(fields~) => {
      for kv in fields {
        if expr_uses_target_version(kv.1) {
          return true
        }
      }
      false
    }
    InParam(expr~, ..) | NotInParam(expr~, ..) => expr_uses_target_version(expr)
    StartsWith(expr~, prefix~) =>
      expr_uses_target_version(expr) || expr_uses_target_version(prefix)
    LitInt(_)
    | LitDecimal(..)
    | LitString(_)
    | LitBool(_)
    | LitNull
    | TargetCol(..)
    | CauseCol(..)
    | JoinCol(..)
    | Param(_)
    | ArgField(_)
    | TargetPk
    | CausePk
    | CallerId
    | NowMs => false
  }
}
