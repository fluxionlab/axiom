///|
/// Row image: column name -> SQL value. The prototype only uses Int, Text, Bool and Null.
type Row = Map[String, @driver.SqlValue]

///|
priv suberror PrototypeError {
  /// A declared business abort: the transaction rolls back and the caller sees `code`.
  BusinessAbort(String)
  /// A guarding read turned out to be stale when the framework re-asserted it.
  StaleGuardRead(String)
  /// Opaque code tried to read or write outside the declared footprint (fail closed).
  FootprintViolation(String)
  /// Malformed declaration or prototype bug.
  Internal(String)
}

///|
fn vint(v : Int64) -> @driver.SqlValue {
  @driver.SqlValue::Int(v)
}

///|
fn vtext(v : String) -> @driver.SqlValue {
  @driver.SqlValue::Text(v)
}

///|
fn vbool(v : Bool) -> @driver.SqlValue {
  @driver.SqlValue::Bool(v)
}

///|
fn show_value(v : @driver.SqlValue) -> String {
  match v {
    @driver.SqlValue::Null => "null"
    @driver.SqlValue::Int(i) => i.to_string()
    @driver.SqlValue::Text(s) => "'" + s + "'"
    @driver.SqlValue::Bool(b) => if b { "true" } else { "false" }
    _ => "?"
  }
}

///|
fn value_eq(a : @driver.SqlValue, b : @driver.SqlValue) -> Bool {
  show_value(a) == show_value(b)
}

///|
fn row_int(row : Row, col : String) -> Int64 {
  match row.get(col) {
    Some(@driver.SqlValue::Int(i)) => i
    _ => 0L
  }
}

///|
fn row_text(row : Row, col : String) -> String {
  match row.get(col) {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
}

///|
fn row_bool(row : Row, col : String) -> Bool {
  match row.get(col) {
    Some(@driver.SqlValue::Bool(b)) => b
    _ => false
  }
}

///|
/// Environment for closed expressions. Column references are namespaced:
/// `host.<col>` (pre-image of the rule's host row), `host_after.<col>` (post-image, only legal in
/// write-backs and births) and `event.<col>` (the appended trigger row).
priv struct ExprEnv {
  host : Row?
  host_after : Row?
  event : Row?
}

///|
fn split_ref(name : String) -> (String, String) {
  let chars = name.to_array()
  let mut dot = -1
  for i = 0; i < chars.length(); i = i + 1 {
    if chars[i] == '.' {
      dot = i
      break
    }
  }
  if dot < 0 {
    return ("", name)
  }
  let ns = StringBuilder()
  let col = StringBuilder()
  for i = 0; i < chars.length(); i = i + 1 {
    if i < dot {
      ns.write_char(chars[i])
    } else if i > dot {
      col.write_char(chars[i])
    }
  }
  (ns.to_string(), col.to_string())
}

///|
fn ExprEnv::lookup(
  self : ExprEnv,
  name : String,
) -> @driver.SqlValue raise PrototypeError {
  let (ns, col) = split_ref(name)
  let src = match ns {
    "host" => self.host
    "host_after" => self.host_after
    "event" => self.event
    _ => raise Internal("expression reference '\{name}' has no namespace")
  }
  match src {
    Some(row) =>
      match row.get(col) {
        Some(v) => v
        None => raise Internal("expression reference '\{name}' not found")
      }
    None => raise Internal("expression reference '\{name}' not available here")
  }
}

///|
/// Evaluator for the subset of the engine's real closed expression AST (`@core.ScalarExpr`) that
/// the slices need. No callbacks: everything a rule computes is visible in the declaration.
fn eval_expr(
  e : @core.ScalarExpr,
  env : ExprEnv,
) -> @driver.SqlValue raise PrototypeError {
  match e {
    @core.ScalarExpr::Column(name) => env.lookup(name)
    @core.ScalarExpr::IntLit(i) => vint(i)
    @core.ScalarExpr::StringLit(s) => vtext(s)
    @core.ScalarExpr::BoolLit(b) => vbool(b)
    @core.ScalarExpr::NullLit => @driver.SqlValue::Null
    @core.ScalarExpr::Neg(inner) =>
      match eval_expr(inner, env) {
        @driver.SqlValue::Int(i) => vint(-i)
        _ => raise Internal("Neg expects an integer")
      }
    @core.ScalarExpr::Binary(op~, lhs~, rhs~) =>
      match (eval_expr(lhs, env), eval_expr(rhs, env)) {
        (@driver.SqlValue::Int(a), @driver.SqlValue::Int(b)) =>
          match op {
            @core.ScalarBinaryOp::Add => vint(a + b)
            @core.ScalarBinaryOp::Sub => vint(a - b)
            @core.ScalarBinaryOp::Mul => vint(a * b)
            _ => raise Internal("unsupported binary operator in prototype")
          }
        _ => raise Internal("binary arithmetic expects integers")
      }
    @core.ScalarExpr::Compare(op~, lhs~, rhs~) => {
      let l = eval_expr(lhs, env)
      let r = eval_expr(rhs, env)
      match (l, r) {
        (@driver.SqlValue::Int(a), @driver.SqlValue::Int(b)) =>
          vbool(
            match op {
              @core.ScalarCompareOp::Eq => a == b
              @core.ScalarCompareOp::Ne => a != b
              @core.ScalarCompareOp::Gt => a > b
              @core.ScalarCompareOp::Gte => a >= b
              @core.ScalarCompareOp::Lt => a < b
              @core.ScalarCompareOp::Lte => a <= b
            },
          )
        _ =>
          match op {
            @core.ScalarCompareOp::Eq => vbool(value_eq(l, r))
            @core.ScalarCompareOp::Ne => vbool(!value_eq(l, r))
            _ => raise Internal("ordering comparison expects integers")
          }
      }
    }
    @core.ScalarExpr::And(a, b) => vbool(eval_bool(a, env) && eval_bool(b, env))
    @core.ScalarExpr::Or(a, b) => vbool(eval_bool(a, env) || eval_bool(b, env))
    @core.ScalarExpr::Not(a) => vbool(!eval_bool(a, env))
    @core.ScalarExpr::IsNull(a) => vbool(eval_expr(a, env).is_null())
    @core.ScalarExpr::IsNotNull(a) => vbool(!eval_expr(a, env).is_null())
    @core.ScalarExpr::If(cond~, then_expr~, else_expr~) =>
      if eval_bool(cond, env) {
        eval_expr(then_expr, env)
      } else {
        eval_expr(else_expr, env)
      }
    _ => raise Internal("expression form not supported by the prototype")
  }
}

///|
fn eval_bool(e : @core.ScalarExpr, env : ExprEnv) -> Bool raise PrototypeError {
  match eval_expr(e, env) {
    @driver.SqlValue::Bool(b) => b
    _ => raise Internal("expression is not boolean")
  }
}

///|
/// Collects every namespaced column reference of an expression (for compile-time checks).
fn expr_refs(e : @core.ScalarExpr, out : Array[String]) -> Unit {
  match e {
    @core.ScalarExpr::Column(name) => out.push(name)
    @core.ScalarExpr::Neg(a)
    | @core.ScalarExpr::Abs(a)
    | @core.ScalarExpr::Not(a)
    | @core.ScalarExpr::IsNull(a)
    | @core.ScalarExpr::IsNotNull(a) => expr_refs(a, out)
    @core.ScalarExpr::Binary(lhs~, rhs~, ..)
    | @core.ScalarExpr::Compare(lhs~, rhs~, ..) => {
      expr_refs(lhs, out)
      expr_refs(rhs, out)
    }
    @core.ScalarExpr::And(a, b) | @core.ScalarExpr::Or(a, b) => {
      expr_refs(a, out)
      expr_refs(b, out)
    }
    @core.ScalarExpr::Coalesce(items) =>
      for it in items {
        expr_refs(it, out)
      }
    @core.ScalarExpr::If(cond~, then_expr~, else_expr~) => {
      expr_refs(cond, out)
      expr_refs(then_expr, out)
      expr_refs(else_expr, out)
    }
    _ => ()
  }
}

///|
/// Compiles a host-only expression to PostgreSQL for set-target rules. `event.<col>` references
/// become bound parameters; `host.<col>` references become column names.
fn expr_to_sql(
  e : @core.ScalarExpr,
  event : Row,
  params : Array[@driver.SqlValue],
) -> String raise PrototypeError {
  match e {
    @core.ScalarExpr::Column(name) => {
      let (ns, col) = split_ref(name)
      match ns {
        "host" => "\"" + col + "\""
        "event" =>
          match event.get(col) {
            Some(v) => {
              params.push(v)
              "$" + params.length().to_string()
            }
            None => raise Internal("event column '\{col}' missing")
          }
        _ =>
          raise Internal(
            "set-target expressions may only use host.* and event.*",
          )
      }
    }
    @core.ScalarExpr::IntLit(i) => i.to_string()
    @core.ScalarExpr::StringLit(s) => {
      params.push(vtext(s))
      "$" + params.length().to_string()
    }
    @core.ScalarExpr::BoolLit(b) => if b { "TRUE" } else { "FALSE" }
    @core.ScalarExpr::Binary(op~, lhs~, rhs~) => {
      let o = match op {
        @core.ScalarBinaryOp::Add => "+"
        @core.ScalarBinaryOp::Sub => "-"
        _ => raise Internal("unsupported SQL operator in prototype")
      }
      "(" +
      expr_to_sql(lhs, event, params) +
      " " +
      o +
      " " +
      expr_to_sql(rhs, event, params) +
      ")"
    }
    @core.ScalarExpr::Compare(op~, lhs~, rhs~) => {
      let o = match op {
        @core.ScalarCompareOp::Eq => "="
        @core.ScalarCompareOp::Ne => "<>"
        @core.ScalarCompareOp::Gt => ">"
        @core.ScalarCompareOp::Gte => ">="
        @core.ScalarCompareOp::Lt => "<"
        @core.ScalarCompareOp::Lte => "<="
      }
      "(" +
      expr_to_sql(lhs, event, params) +
      " " +
      o +
      " " +
      expr_to_sql(rhs, event, params) +
      ")"
    }
    @core.ScalarExpr::And(a, b) =>
      "(" +
      expr_to_sql(a, event, params) +
      " AND " +
      expr_to_sql(b, event, params) +
      ")"
    @core.ScalarExpr::Or(a, b) =>
      "(" +
      expr_to_sql(a, event, params) +
      " OR " +
      expr_to_sql(b, event, params) +
      ")"
    @core.ScalarExpr::Not(a) => "(NOT " + expr_to_sql(a, event, params) + ")"
    _ => raise Internal("expression form not supported in SQL by the prototype")
  }
}

///|
fn c(name : String) -> @core.ScalarExpr {
  @core.ScalarExpr::col(name)
}

///|
fn lit_i(v : Int64) -> @core.ScalarExpr {
  @core.ScalarExpr::int(v)
}

///|
fn lit_s(v : String) -> @core.ScalarExpr {
  @core.ScalarExpr::str(v)
}

///|
fn lit_b(v : Bool) -> @core.ScalarExpr {
  @core.ScalarExpr::bool_(v)
}

///|
fn err_text(e : Error) -> String {
  match e {
    @driver.DriverError::QueryFailed(sqlstate~, message~) =>
      "QueryFailed sqlstate=" + sqlstate.unwrap_or("?") + " " + message
    @driver.DriverError::RetryableConflict(sqlstate~, message~) =>
      "RetryableConflict sqlstate=" + sqlstate.unwrap_or("?") + " " + message
    @driver.DriverError::UniqueViolation(message~, ..) =>
      "UniqueViolation " + message
    @driver.DriverError::ForeignKeyViolation(message~) =>
      "ForeignKeyViolation " + message
    @driver.DriverError::NotNullViolation(message~, ..) =>
      "NotNullViolation " + message
    Internal(m) => "Internal " + m
    FootprintViolation(m) => "FootprintViolation " + m
    StaleGuardRead(m) => "StaleGuardRead " + m
    BusinessAbort(m) => "BusinessAbort " + m
    HarnessError(m) => "HarnessError " + m
    other => other.to_string()
  }
}
