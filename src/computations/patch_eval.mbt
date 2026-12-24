///|
/// Pure white-box evaluator for `@core.ScalarExpr` and `@core.FieldPatchExpr`
/// with exact `@core.DecimalValue` (`BigInt`) arithmetic and `ColumnLogicalKind`
/// output normalization.

///|
fn patch_sql_value_desc(val : @driver.SqlValue) -> String {
  match val {
    @driver.SqlValue::Null => "NULL"
    @driver.SqlValue::Bool(b) => if b { "true" } else { "false" }
    @driver.SqlValue::Int(i) => i.to_string()
    @driver.SqlValue::Float(f) => f.to_string()
    @driver.SqlValue::Decimal(d) => d.to_string()
    @driver.SqlValue::Text(s) => "'" + s + "'"
    @driver.SqlValue::Bytes(bs) => "Bytes(" + bs.length().to_string() + ")"
  }
}

///|
fn patch_decimal_from_int64(
  handle_id : String,
  n : Int64,
) -> @core.DecimalValue raise @runtime.RuntimeError {
  @core.DecimalValue::from_int64(n, scale=0) catch {
    err =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="failed to convert Int64 to Decimal: " +
          decimal_error_message(err),
      )
  }
}

///|
fn patch_decimal_from_string(
  handle_id : String,
  raw : String,
) -> @core.DecimalValue raise @runtime.RuntimeError {
  let trimmed = raw.trim().to_owned()
  @core.DecimalValue::from_string(trimmed) catch {
    err =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="invalid decimal literal '" +
          trimmed +
          "': " +
          decimal_error_message(err),
      )
  }
}

///|
fn patch_decimal_from_float(
  handle_id : String,
  f : Double,
) -> @core.DecimalValue raise @runtime.RuntimeError {
  let clean = sanitize_double(f)
  // The shortest text of a large float is not the integer it is.
  match @exact_int.from_double(clean) {
    Some(n) => patch_decimal_from_int64(handle_id, n)
    None => patch_decimal_from_string(handle_id, clean.to_string())
  }
}

///|
fn patch_decimal_from_json(
  handle_id : String,
  j : Json,
) -> @core.DecimalValue raise @runtime.RuntimeError {
  match json_to_decimal_opt(j) {
    Some(d) => d
    None =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="cannot convert JSON value '" +
          @text.json_text(@text.json_to_tell(j)) +
          "' to exact Decimal",
      )
  }
}

///|
fn patch_decimal_from_sql_value(
  handle_id : String,
  val : @driver.SqlValue,
) -> @core.DecimalValue raise @runtime.RuntimeError {
  match val {
    @driver.SqlValue::Decimal(d) => d
    @driver.SqlValue::Int(i) => patch_decimal_from_int64(handle_id, i)
    @driver.SqlValue::Text(s) => patch_decimal_from_string(handle_id, s)
    @driver.SqlValue::Float(f) => patch_decimal_from_float(handle_id, f)
    _ =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="cannot convert SQL value '" +
          patch_sql_value_desc(val) +
          "' to exact Decimal",
      )
  }
}

///|
/// `f` for a `Float` column. `written` is the number it was read from, which no `Float` holds if
/// `f` is infinite.
fn patch_float(
  handle_id : String,
  f : Double,
  written : String,
) -> Double raise @runtime.RuntimeError {
  if f.is_nan() || f.is_inf() {
    raise @runtime.RuntimeError::ComputationFailed(
      computation=handle_id,
      message="'\{written}' is beyond what a Float column holds",
    )
  }
  sanitize_double(f)
}

///|
fn patch_decimal_to_float(
  handle_id : String,
  d : @core.DecimalValue,
) -> Double raise @runtime.RuntimeError {
  let parsed = @text.parse_json(d.to_string()) catch {
    _ =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="failed to convert Decimal '" + d.to_string() + "' to Float",
      )
  }
  match parsed {
    Number(f, ..) => patch_float(handle_id, f, d.to_string())
    _ =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="failed to convert Decimal '" + d.to_string() + "' to Float",
      )
  }
}

///|
fn eval_decimal_binary_sql(
  handle_id : String,
  op : @core.ScalarBinaryOp,
  a : @core.DecimalValue,
  b : @core.DecimalValue,
  target_decimal_scale~ : Int32? = None,
) -> @driver.SqlValue raise @runtime.RuntimeError {
  match op {
    @core.ScalarBinaryOp::Add => @driver.SqlValue::Decimal(a.add(b))
    @core.ScalarBinaryOp::Sub => @driver.SqlValue::Decimal(a.sub(b))
    @core.ScalarBinaryOp::Mul => @driver.SqlValue::Decimal(a.mul(b))
    @core.ScalarBinaryOp::Div => {
      if b.is_zero() {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=handle_id,
          message="division by zero in ScalarExpr::Binary(Div)",
        )
      }
      let mut target_scale = if a.scale > b.scale { a.scale } else { b.scale }
      match target_decimal_scale {
        Some(ts) if ts > target_scale => target_scale = ts
        _ => ()
      }
      let q = a.div_trunc(b, target_scale) catch {
        err =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="decimal division failed: " + decimal_error_message(err),
          )
      }
      @driver.SqlValue::Decimal(q)
    }
    @core.ScalarBinaryOp::Mod => {
      if b.is_zero() {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=handle_id,
          message="modulo by zero in ScalarExpr::Binary(Mod)",
        )
      }
      let q = a.div_trunc(b, 0) catch {
        err =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="decimal modulo failed: " + decimal_error_message(err),
          )
      }
      @driver.SqlValue::Decimal(a.sub(q.mul(b)))
    }
  }
}

///|
/// The value of an `Int` expression, unless no `Int` column holds it.
fn patch_int(
  handle_id : String,
  what : String,
  value : Int64?,
) -> @driver.SqlValue raise @runtime.RuntimeError {
  match value {
    Some(n) => @driver.SqlValue::Int(n)
    None =>
      raise @runtime.RuntimeError::ComputationFailed(
        computation=handle_id,
        message="integer overflow in " + what,
      )
  }
}

///|
fn eval_float_binary_sql(
  handle_id : String,
  op : @core.ScalarBinaryOp,
  a : Double,
  b : Double,
) -> @driver.SqlValue raise @runtime.RuntimeError {
  match op {
    @core.ScalarBinaryOp::Add => @driver.SqlValue::Float(sanitize_double(a + b))
    @core.ScalarBinaryOp::Sub => @driver.SqlValue::Float(sanitize_double(a - b))
    @core.ScalarBinaryOp::Mul => @driver.SqlValue::Float(sanitize_double(a * b))
    @core.ScalarBinaryOp::Div =>
      if b == 0.0 {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=handle_id,
          message="float division by zero in ScalarExpr::Binary(Div)",
        )
      } else {
        @driver.SqlValue::Float(sanitize_double(a / b))
      }
    @core.ScalarBinaryOp::Mod =>
      if b == 0.0 {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=handle_id,
          message="float modulo by zero in ScalarExpr::Binary(Mod)",
        )
      } else {
        @driver.SqlValue::Float(sanitize_double(a % b))
      }
  }
}

///|
fn eval_scalar_compare_ord(op : @core.ScalarCompareOp, cmp : Int32) -> Bool {
  match op {
    @core.ScalarCompareOp::Eq => cmp == 0
    @core.ScalarCompareOp::Ne => cmp != 0
    @core.ScalarCompareOp::Gt => cmp > 0
    @core.ScalarCompareOp::Gte => cmp >= 0
    @core.ScalarCompareOp::Lt => cmp < 0
    @core.ScalarCompareOp::Lte => cmp <= 0
  }
}

///|
/// `into_int`: the outcome goes into an `Int` column, so an `Int` and a `Float` are not both
/// computed with as floats where that would give another integer.
fn eval_scalar_expr(
  handle_id : String,
  expr : @core.ScalarExpr,
  host : @storage.Record,
  target_decimal_scale~ : Int32? = None,
  into_int~ : Bool = false,
) -> @driver.SqlValue raise @runtime.RuntimeError {
  match expr {
    @core.ScalarExpr::Column(name) =>
      match host.get(name) {
        Some(v) => v
        None =>
          match extract_record_value_for_patch(handle_id, host, name, None) {
            Some(v) => v
            None => @driver.SqlValue::Null
          }
      }
    @core.ScalarExpr::IntLit(i) => @driver.SqlValue::Int(i)
    @core.ScalarExpr::FloatLit(f) => @driver.SqlValue::Float(sanitize_double(f))
    @core.ScalarExpr::DecimalLit(d) => @driver.SqlValue::Decimal(d)
    @core.ScalarExpr::StringLit(s) => @driver.SqlValue::Text(s)
    @core.ScalarExpr::BoolLit(b) => @driver.SqlValue::Bool(b)
    @core.ScalarExpr::NullLit => @driver.SqlValue::Null
    @core.ScalarExpr::Neg(inner) =>
      match
        eval_scalar_expr(
          handle_id,
          inner,
          host,
          target_decimal_scale~,
          into_int~,
        ) {
        @driver.SqlValue::Null => @driver.SqlValue::Null
        @driver.SqlValue::Int(i) =>
          patch_int(handle_id, "ScalarExpr::Neg", @exact_int.neg(i))
        @driver.SqlValue::Float(f) =>
          @driver.SqlValue::Float(sanitize_double(-f))
        @driver.SqlValue::Decimal(d) => @driver.SqlValue::Decimal(d.neg())
        other =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="ScalarExpr::Neg expects numeric value, got " +
              patch_sql_value_desc(other),
          )
      }
    @core.ScalarExpr::Abs(inner) =>
      match
        eval_scalar_expr(
          handle_id,
          inner,
          host,
          target_decimal_scale~,
          into_int~,
        ) {
        @driver.SqlValue::Null => @driver.SqlValue::Null
        @driver.SqlValue::Int(i) =>
          patch_int(handle_id, "ScalarExpr::Abs", @exact_int.abs(i))
        @driver.SqlValue::Float(f) =>
          @driver.SqlValue::Float(sanitize_double(if f < 0.0 { -f } else { f }))
        @driver.SqlValue::Decimal(d) => @driver.SqlValue::Decimal(d.abs())
        other =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="ScalarExpr::Abs expects numeric value, got " +
              patch_sql_value_desc(other),
          )
      }
    @core.ScalarExpr::Coalesce(items) => {
      for item in items {
        let v = eval_scalar_expr(
          handle_id,
          item,
          host,
          target_decimal_scale~,
          into_int~,
        )
        match v {
          @driver.SqlValue::Null => ()
          _ => return v
        }
      }
      @driver.SqlValue::Null
    }
    @core.ScalarExpr::Binary(op~, lhs~, rhs~) => {
      // The operands of a sum or a product are summands and factors of the outcome.
      let exactly = into_int && op is (Add | Sub | Mul)
      let lv = eval_scalar_expr(
        handle_id,
        lhs,
        host,
        target_decimal_scale~,
        into_int=exactly,
      )
      let rv = eval_scalar_expr(
        handle_id,
        rhs,
        host,
        target_decimal_scale~,
        into_int=exactly,
      )
      if into_int {
        match @exact_int.mixed(op, lv, rv) {
          Exactly(n) => return @driver.SqlValue::Int(n)
          Lost =>
            raise @runtime.RuntimeError::ComputationFailed(
              computation=handle_id,
              message="ScalarExpr::Binary of (" +
                patch_sql_value_desc(lv) +
                ", " +
                patch_sql_value_desc(rv) +
                ") for an Int column: the outcome is not exact",
            )
          AsFloats => ()
        }
      }
      match (lv, rv) {
        (@driver.SqlValue::Null, _) | (_, @driver.SqlValue::Null) =>
          @driver.SqlValue::Null
        (@driver.SqlValue::Decimal(a), @driver.SqlValue::Decimal(b)) =>
          eval_decimal_binary_sql(handle_id, op, a, b, target_decimal_scale~)
        (@driver.SqlValue::Decimal(a), @driver.SqlValue::Int(b)) =>
          eval_decimal_binary_sql(
            handle_id,
            op,
            a,
            patch_decimal_from_int64(handle_id, b),
            target_decimal_scale~,
          )
        (@driver.SqlValue::Int(a), @driver.SqlValue::Decimal(b)) =>
          eval_decimal_binary_sql(
            handle_id,
            op,
            patch_decimal_from_int64(handle_id, a),
            b,
            target_decimal_scale~,
          )
        (@driver.SqlValue::Decimal(a), @driver.SqlValue::Float(b)) =>
          eval_decimal_binary_sql(
            handle_id,
            op,
            a,
            patch_decimal_from_float(handle_id, b),
            target_decimal_scale~,
          )
        (@driver.SqlValue::Float(a), @driver.SqlValue::Decimal(b)) =>
          eval_decimal_binary_sql(
            handle_id,
            op,
            patch_decimal_from_float(handle_id, a),
            b,
            target_decimal_scale~,
          )
        (@driver.SqlValue::Int(a), @driver.SqlValue::Int(b)) =>
          match op {
            @core.ScalarBinaryOp::Add =>
              patch_int(
                handle_id,
                "ScalarExpr::Binary(Add)",
                @exact_int.add(a, b),
              )
            @core.ScalarBinaryOp::Sub =>
              patch_int(
                handle_id,
                "ScalarExpr::Binary(Sub)",
                @exact_int.sub(a, b),
              )
            @core.ScalarBinaryOp::Mul =>
              patch_int(
                handle_id,
                "ScalarExpr::Binary(Mul)",
                @exact_int.mul(a, b),
              )
            @core.ScalarBinaryOp::Div =>
              if b == 0L {
                raise @runtime.RuntimeError::ComputationFailed(
                  computation=handle_id,
                  message="integer division by zero in ScalarExpr::Binary(Div)",
                )
              } else {
                patch_int(
                  handle_id,
                  "ScalarExpr::Binary(Div)",
                  @exact_int.div(a, b),
                )
              }
            @core.ScalarBinaryOp::Mod =>
              if b == 0L {
                raise @runtime.RuntimeError::ComputationFailed(
                  computation=handle_id,
                  message="integer modulo by zero in ScalarExpr::Binary(Mod)",
                )
              } else {
                @driver.SqlValue::Int(if b == -1L { 0L } else { a % b })
              }
          }
        (@driver.SqlValue::Float(a), @driver.SqlValue::Float(b)) =>
          eval_float_binary_sql(handle_id, op, a, b)
        (@driver.SqlValue::Float(a), @driver.SqlValue::Int(b)) =>
          eval_float_binary_sql(handle_id, op, a, b.to_double())
        (@driver.SqlValue::Int(a), @driver.SqlValue::Float(b)) =>
          eval_float_binary_sql(handle_id, op, a.to_double(), b)
        _ =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="ScalarExpr::Binary expects numeric operands, got (" +
              patch_sql_value_desc(lv) +
              ", " +
              patch_sql_value_desc(rv) +
              ")",
          )
      }
    }
    @core.ScalarExpr::Compare(op~, lhs~, rhs~) => {
      let lv = eval_scalar_expr(handle_id, lhs, host, target_decimal_scale~)
      let rv = eval_scalar_expr(handle_id, rhs, host, target_decimal_scale~)
      match (lv, rv) {
        (@driver.SqlValue::Null, _) | (_, @driver.SqlValue::Null) =>
          @driver.SqlValue::Null
        (@driver.SqlValue::Decimal(a), @driver.SqlValue::Decimal(b)) =>
          @driver.SqlValue::Bool(eval_scalar_compare_ord(op, a.compare(b)))
        (@driver.SqlValue::Decimal(a), @driver.SqlValue::Int(b)) =>
          @driver.SqlValue::Bool(
            eval_scalar_compare_ord(
              op,
              a.compare(patch_decimal_from_int64(handle_id, b)),
            ),
          )
        (@driver.SqlValue::Int(a), @driver.SqlValue::Decimal(b)) =>
          @driver.SqlValue::Bool(
            eval_scalar_compare_ord(
              op,
              patch_decimal_from_int64(handle_id, a).compare(b),
            ),
          )
        (@driver.SqlValue::Decimal(a), @driver.SqlValue::Float(b)) =>
          @driver.SqlValue::Bool(
            eval_scalar_compare_ord(
              op,
              a.compare(patch_decimal_from_float(handle_id, b)),
            ),
          )
        (@driver.SqlValue::Float(a), @driver.SqlValue::Decimal(b)) =>
          @driver.SqlValue::Bool(
            eval_scalar_compare_ord(
              op,
              patch_decimal_from_float(handle_id, a).compare(b),
            ),
          )
        (@driver.SqlValue::Int(a), @driver.SqlValue::Int(b)) =>
          @driver.SqlValue::Bool(
            eval_scalar_compare_ord(
              op,
              if a < b {
                -1
              } else if a > b {
                1
              } else {
                0
              },
            ),
          )
        (@driver.SqlValue::Float(a), @driver.SqlValue::Float(b)) =>
          @driver.SqlValue::Bool(
            eval_scalar_compare_ord(
              op,
              if a < b {
                -1
              } else if a > b {
                1
              } else {
                0
              },
            ),
          )
        (@driver.SqlValue::Float(a), @driver.SqlValue::Int(b)) => {
          let bf = b.to_double()
          @driver.SqlValue::Bool(
            eval_scalar_compare_ord(
              op,
              if a < bf {
                -1
              } else if a > bf {
                1
              } else {
                0
              },
            ),
          )
        }
        (@driver.SqlValue::Int(a), @driver.SqlValue::Float(b)) => {
          let af = a.to_double()
          @driver.SqlValue::Bool(
            eval_scalar_compare_ord(
              op,
              if af < b {
                -1
              } else if af > b {
                1
              } else {
                0
              },
            ),
          )
        }
        (@driver.SqlValue::Text(a), @driver.SqlValue::Text(b)) =>
          @driver.SqlValue::Bool(
            eval_scalar_compare_ord(op, compare_text_codepoint(a, b)),
          )
        (@driver.SqlValue::Bool(a), @driver.SqlValue::Bool(b)) => {
          let ai = if a { 1 } else { 0 }
          let bi = if b { 1 } else { 0 }
          @driver.SqlValue::Bool(eval_scalar_compare_ord(op, ai - bi))
        }
        _ =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="ScalarExpr::Compare incompatible operand types (" +
              patch_sql_value_desc(lv) +
              ", " +
              patch_sql_value_desc(rv) +
              ")",
          )
      }
    }
    @core.ScalarExpr::And(_, _) =>
      expr.fold_terms(
        term => eval_scalar_expr(handle_id, term, host, target_decimal_scale~),
        (lv, rv) => {
          match (lv, rv) {
            (@driver.SqlValue::Bool(false), _)
            | (_, @driver.SqlValue::Bool(false)) =>
              @driver.SqlValue::Bool(false)
            (@driver.SqlValue::Bool(true), @driver.SqlValue::Bool(true)) =>
              @driver.SqlValue::Bool(true)
            (@driver.SqlValue::Null, @driver.SqlValue::Bool(true))
            | (@driver.SqlValue::Bool(true), @driver.SqlValue::Null)
            | (@driver.SqlValue::Null, @driver.SqlValue::Null) =>
              @driver.SqlValue::Null
            _ =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScalarExpr::And expects boolean/null operands, got (" +
                  patch_sql_value_desc(lv) +
                  ", " +
                  patch_sql_value_desc(rv) +
                  ")",
              )
          }
        },
      )
    @core.ScalarExpr::Or(_, _) =>
      expr.fold_terms(
        term => eval_scalar_expr(handle_id, term, host, target_decimal_scale~),
        (lv, rv) => {
          match (lv, rv) {
            (@driver.SqlValue::Bool(true), _)
            | (_, @driver.SqlValue::Bool(true)) => @driver.SqlValue::Bool(true)
            (@driver.SqlValue::Bool(false), @driver.SqlValue::Bool(false)) =>
              @driver.SqlValue::Bool(false)
            (@driver.SqlValue::Null, @driver.SqlValue::Bool(false))
            | (@driver.SqlValue::Bool(false), @driver.SqlValue::Null)
            | (@driver.SqlValue::Null, @driver.SqlValue::Null) =>
              @driver.SqlValue::Null
            _ =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="ScalarExpr::Or expects boolean/null operands, got (" +
                  patch_sql_value_desc(lv) +
                  ", " +
                  patch_sql_value_desc(rv) +
                  ")",
              )
          }
        },
      )
    @core.ScalarExpr::Not(inner) =>
      match eval_scalar_expr(handle_id, inner, host, target_decimal_scale~) {
        @driver.SqlValue::Bool(b) => @driver.SqlValue::Bool(!b)
        @driver.SqlValue::Null => @driver.SqlValue::Null
        other =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="ScalarExpr::Not expects boolean/null operand, got " +
              patch_sql_value_desc(other),
          )
      }
    @core.ScalarExpr::IsNull(inner) =>
      match eval_scalar_expr(handle_id, inner, host, target_decimal_scale~) {
        @driver.SqlValue::Null => @driver.SqlValue::Bool(true)
        _ => @driver.SqlValue::Bool(false)
      }
    @core.ScalarExpr::IsNotNull(inner) =>
      match eval_scalar_expr(handle_id, inner, host, target_decimal_scale~) {
        @driver.SqlValue::Null => @driver.SqlValue::Bool(false)
        _ => @driver.SqlValue::Bool(true)
      }
    @core.ScalarExpr::If(cond~, then_expr~, else_expr~) =>
      match eval_scalar_expr(handle_id, cond, host, target_decimal_scale~) {
        @driver.SqlValue::Bool(true) =>
          eval_scalar_expr(
            handle_id,
            then_expr,
            host,
            target_decimal_scale~,
            into_int~,
          )
        @driver.SqlValue::Bool(false) | @driver.SqlValue::Null =>
          eval_scalar_expr(
            handle_id,
            else_expr,
            host,
            target_decimal_scale~,
            into_int~,
          )
        other =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="ScalarExpr::If expects boolean/null condition, got " +
              patch_sql_value_desc(other),
          )
      }
  }
}

///|
/// What a JSON number that a patch reads is needed for.
priv enum NumberReading {
  /// The value of the column the patch writes.
  ForColumn
  /// A summand of a decimal.
  AsDecimal
  /// A summand of an integer. It is an integer, and may be beyond `Int64` as long as the sum
  /// is not.
  AsWhole
}

///|
fn patch_json_to_sql_value(
  handle_id : String,
  j : Json,
  target_kind : @storage.ColumnLogicalKind?,
  reading~ : NumberReading = ForColumn,
) -> @driver.SqlValue raise @runtime.RuntimeError {
  if j is Null {
    return @driver.SqlValue::Null
  }
  match (reading, j) {
    (AsDecimal, _) =>
      return @driver.SqlValue::Decimal(patch_decimal_from_json(handle_id, j))
    (AsWhole, Number(n, repr~)) =>
      match @exact_int.whole_from_json_number(n, repr) {
        Ok(whole) =>
          return @driver.SqlValue::Decimal(
            patch_decimal_from_string(handle_id, whole.to_string()),
          )
        Err(message) =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="cannot convert JSON number: " + message,
          )
      }
    // Whether it writes an integer is asked where it is added.
    (AsWhole, String(s)) => return @driver.SqlValue::Text(s)
    _ => ()
  }
  match target_kind {
    Some(@storage.ColumnLogicalKind::Decimal(precision~, scale~)) => {
      let d = patch_decimal_from_json(handle_id, j)
      encode_decimal_output(handle_id, d, precision, scale)
    }
    Some(@storage.ColumnLogicalKind::Int) =>
      match j {
        Number(n, repr~) =>
          match @exact_int.from_json_number(n, repr) {
            Ok(i) => @driver.SqlValue::Int(i)
            Err(message) =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="cannot convert JSON number to Int column: " + message,
              )
          }
        String(s) =>
          match @exact_int.from_text(s.trim().to_owned()) {
            Some(i) => @driver.SqlValue::Int(i)
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="cannot convert JSON string '" + s + "' to Int column",
              )
          }
        _ =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="cannot convert JSON value '" +
              @text.json_text(@text.json_to_tell(j)) +
              "' to Int column",
          )
      }
    Some(@storage.ColumnLogicalKind::Float) =>
      match j {
        Number(n, repr~) =>
          @driver.SqlValue::Float(
            patch_float(handle_id, n, repr.unwrap_or(n.to_string())),
          )
        _ =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="cannot convert JSON value '" +
              @text.json_text(@text.json_to_tell(j)) +
              "' to Float column",
          )
      }
    Some(@storage.ColumnLogicalKind::Bool) =>
      match j {
        True => @driver.SqlValue::Bool(true)
        False => @driver.SqlValue::Bool(false)
        _ =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="cannot convert JSON value '" +
              @text.json_text(@text.json_to_tell(j)) +
              "' to Bool column",
          )
      }
    Some(@storage.ColumnLogicalKind::Json) =>
      match j {
        String(s) => @driver.SqlValue::Text(s)
        Number(_) => @driver.SqlValue::Text(@core.canonical_json_stringify(j))
        _ => @driver.SqlValue::Text(@text.json_text(j))
      }
    _ =>
      match j {
        Number(n, repr~) => @exact_int.value_from_json_number(n, repr)
        _ => json_to_sql_value(j)
      }
  }
}

///|
fn extract_record_value_for_patch(
  handle_id : String,
  rec : @storage.Record,
  path : String,
  target_kind : @storage.ColumnLogicalKind?,
  reading~ : NumberReading = ForColumn,
) -> @driver.SqlValue? raise @runtime.RuntimeError {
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
          Some(j) =>
            return Some(
              patch_json_to_sql_value(handle_id, j, target_kind, reading~),
            )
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
            Some(j) =>
              return Some(
                patch_json_to_sql_value(handle_id, j, target_kind, reading~),
              )
            None => ()
          }
        _ => ()
      }
    }
    if segs.length() >= 2 {
      match rec.get(segs[0]) {
        Some(@driver.SqlValue::Text(raw_json)) =>
          match extract_json_path_from_text(raw_json, segs, 1) {
            Some(j) =>
              return Some(
                patch_json_to_sql_value(handle_id, j, target_kind, reading~),
              )
            None => ()
          }
        _ => ()
      }
    }
  }
  None
}

///|
fn extract_event_value_for_kind(
  handle_id : String,
  event : @storage.RecordMutationEvent,
  path : String,
  target_kind : @storage.ColumnLogicalKind?,
  reading~ : NumberReading = ForColumn,
) -> @driver.SqlValue? raise @runtime.RuntimeError {
  if path == "record_id" {
    return if event.record_id.length() > 0 {
      Some(@driver.SqlValue::Text(event.record_id))
    } else {
      None
    }
  }
  if path == "record_name" {
    return Some(@driver.SqlValue::Text(event.record_name))
  }
  if path.has_prefix("old_record.") {
    let rest = path[11:].to_owned()
    return match event.old_record {
      Some(rec) =>
        match
          extract_record_value_for_patch(
            handle_id,
            rec,
            rest,
            target_kind,
            reading~,
          ) {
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
  if path.has_prefix("record.") {
    let rest = path[7:].to_owned()
    return match event.record {
      Some(rec) =>
        match
          extract_record_value_for_patch(
            handle_id,
            rec,
            rest,
            target_kind,
            reading~,
          ) {
          Some(v) => Some(v)
          None =>
            if rest == "id" && event.record_id.length() > 0 {
              Some(@driver.SqlValue::Text(event.record_id))
            } else {
              None
            }
        }
      None =>
        if rest == "id" && event.record_id.length() > 0 {
          Some(@driver.SqlValue::Text(event.record_id))
        } else {
          None
        }
    }
  }
  match event.record {
    Some(rec) =>
      match
        extract_record_value_for_patch(
          handle_id,
          rec,
          path,
          target_kind,
          reading~,
        ) {
        Some(v) => return Some(v)
        None => ()
      }
    None => ()
  }
  match event.old_record {
    Some(old_rec) =>
      match
        extract_record_value_for_patch(
          handle_id,
          old_rec,
          path,
          target_kind,
          reading~,
        ) {
        Some(v) => return Some(v)
        None => ()
      }
    None => ()
  }
  if path == "id" && event.record_id.length() > 0 {
    return Some(@driver.SqlValue::Text(event.record_id))
  }
  None
}

///|
fn eval_field_patch_expr(
  handle_id : String,
  expr : @core.FieldPatchExpr,
  host : @storage.Record,
  event : @storage.RecordMutationEvent?,
  now_ms : Int64,
  outcome~ : Json? = None,
  target_kind~ : @storage.ColumnLogicalKind? = None,
  reading~ : NumberReading = ForColumn,
) -> @driver.SqlValue raise @runtime.RuntimeError {
  let target_decimal_scale : Int32? = match target_kind {
    Some(@storage.ColumnLogicalKind::Decimal(scale~, ..)) => Some(scale)
    _ => None
  }
  match expr {
    @core.FieldPatchExpr::Literal(j) =>
      patch_json_to_sql_value(handle_id, j.to_json(), target_kind, reading~)
    @core.FieldPatchExpr::DecimalLiteral(d) => @driver.SqlValue::Decimal(d)
    @core.FieldPatchExpr::Null => @driver.SqlValue::Null
    @core.FieldPatchExpr::NowMs => @driver.SqlValue::Int(now_ms)
    @core.FieldPatchExpr::HostField(field) =>
      match host.get(field) {
        Some(v) => v
        None =>
          match extract_record_value_for_patch(handle_id, host, field, None) {
            Some(v) => v
            None => @driver.SqlValue::Null
          }
      }
    @core.FieldPatchExpr::EventPath(path) =>
      match event {
        Some(ev) =>
          match
            extract_event_value_for_kind(
              handle_id,
              ev,
              path,
              target_kind,
              reading~,
            ) {
            Some(v) => v
            None => @driver.SqlValue::Null
          }
        None => @driver.SqlValue::Null
      }
    @core.FieldPatchExpr::OutcomePath(path) => {
      match outcome {
        Some(j_root) => {
          let segs = split_dotted(path)
          match lookup_json_path(j_root, segs, 0) {
            Some(j_val) =>
              return patch_json_to_sql_value(
                handle_id,
                j_val,
                target_kind,
                reading~,
              )
            None => return @driver.SqlValue::Null
          }
        }
        None => ()
      }
      match event {
        Some(ev) => {
          let candidate_paths = [
            "outcome." + path,
            "payload.outcome." + path,
            "payload." + path,
            path,
          ]
          for cp in candidate_paths {
            match
              extract_event_value_for_kind(
                handle_id,
                ev,
                cp,
                target_kind,
                reading~,
              ) {
              Some(v) => return v
              None => ()
            }
          }
          @driver.SqlValue::Null
        }
        None => @driver.SqlValue::Null
      }
    }
    @core.FieldPatchExpr::IncrementInt(field~, delta~) => {
      let cur = match host.get(field) {
        None | Some(@driver.SqlValue::Null) => 0L
        Some(@driver.SqlValue::Int(n)) => n
        Some(other) =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="FieldPatchExpr::IncrementInt on field '" +
              field +
              "' expects Int or Null, got " +
              patch_sql_value_desc(other),
          )
      }
      patch_int(
        handle_id,
        "FieldPatchExpr::IncrementInt on field '" + field + "'",
        @exact_int.add(cur, delta),
      )
    }
    @core.FieldPatchExpr::AddInt(field~, delta_expr~) => {
      let cur = match host.get(field) {
        None | Some(@driver.SqlValue::Null) => 0L
        Some(@driver.SqlValue::Int(n)) => n
        Some(other) =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="FieldPatchExpr::AddInt on field '" +
              field +
              "' expects Int or Null, got " +
              patch_sql_value_desc(other),
          )
      }
      let delta_sql = eval_field_patch_expr(
        handle_id,
        delta_expr,
        host,
        event,
        now_ms,
        outcome~,
        target_kind=Some(@storage.ColumnLogicalKind::Int),
        reading=AsWhole,
      )
      if delta_sql is Null {
        return @driver.SqlValue::Null
      }
      guard @exact_int.whole_from_value(delta_sql) is Some(delta) else {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=handle_id,
          message="FieldPatchExpr::AddInt delta_expr expects Int, got " +
            patch_sql_value_desc(delta_sql),
        )
      }
      patch_int(
        handle_id,
        "FieldPatchExpr::AddInt on field '" + field + "'",
        @exact_int.from_whole(@bigint.BigInt::from_int64(cur) + delta),
      )
    }
    @core.FieldPatchExpr::SubInt(field~, delta_expr~) => {
      let cur = match host.get(field) {
        None | Some(@driver.SqlValue::Null) => 0L
        Some(@driver.SqlValue::Int(n)) => n
        Some(other) =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="FieldPatchExpr::SubInt on field '" +
              field +
              "' expects Int or Null, got " +
              patch_sql_value_desc(other),
          )
      }
      let delta_sql = eval_field_patch_expr(
        handle_id,
        delta_expr,
        host,
        event,
        now_ms,
        outcome~,
        target_kind=Some(@storage.ColumnLogicalKind::Int),
        reading=AsWhole,
      )
      if delta_sql is Null {
        return @driver.SqlValue::Null
      }
      guard @exact_int.whole_from_value(delta_sql) is Some(delta) else {
        raise @runtime.RuntimeError::ComputationFailed(
          computation=handle_id,
          message="FieldPatchExpr::SubInt delta_expr expects Int, got " +
            patch_sql_value_desc(delta_sql),
        )
      }
      patch_int(
        handle_id,
        "FieldPatchExpr::SubInt on field '" + field + "'",
        @exact_int.from_whole(@bigint.BigInt::from_int64(cur) - delta),
      )
    }
    @core.FieldPatchExpr::AddDecimal(field~, delta_expr~) => {
      let base = match host.get(field) {
        None | Some(@driver.SqlValue::Null) =>
          @core.DecimalValue::zero(scale=0) catch {
            err =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="failed to initialize zero Decimal: " +
                  decimal_error_message(err),
              )
          }
        Some(v) => patch_decimal_from_sql_value(handle_id, v)
      }
      let delta_sql = eval_field_patch_expr(
        handle_id,
        delta_expr,
        host,
        event,
        now_ms,
        outcome~,
        target_kind=None,
        reading=AsDecimal,
      )
      match delta_sql {
        @driver.SqlValue::Null => @driver.SqlValue::Null
        _ => {
          let delta = patch_decimal_from_sql_value(handle_id, delta_sql)
          @driver.SqlValue::Decimal(base.add(delta))
        }
      }
    }
    @core.FieldPatchExpr::SubDecimal(field~, delta_expr~) => {
      let base = match host.get(field) {
        None | Some(@driver.SqlValue::Null) =>
          @core.DecimalValue::zero(scale=0) catch {
            err =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="failed to initialize zero Decimal: " +
                  decimal_error_message(err),
              )
          }
        Some(v) => patch_decimal_from_sql_value(handle_id, v)
      }
      let delta_sql = eval_field_patch_expr(
        handle_id,
        delta_expr,
        host,
        event,
        now_ms,
        outcome~,
        target_kind=None,
        reading=AsDecimal,
      )
      match delta_sql {
        @driver.SqlValue::Null => @driver.SqlValue::Null
        _ => {
          let delta = patch_decimal_from_sql_value(handle_id, delta_sql)
          @driver.SqlValue::Decimal(base.sub(delta))
        }
      }
    }
    @core.FieldPatchExpr::If(cond~, then_expr~, else_expr~) =>
      match eval_scalar_expr(handle_id, cond, host, target_decimal_scale~) {
        @driver.SqlValue::Bool(true) =>
          eval_field_patch_expr(
            handle_id,
            then_expr,
            host,
            event,
            now_ms,
            outcome~,
            target_kind~,
            reading~,
          )
        @driver.SqlValue::Bool(false) | @driver.SqlValue::Null =>
          eval_field_patch_expr(
            handle_id,
            else_expr,
            host,
            event,
            now_ms,
            outcome~,
            target_kind~,
            reading~,
          )
        other =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="FieldPatchExpr::If expects boolean/null condition, got " +
              patch_sql_value_desc(other),
          )
      }
    @core.FieldPatchExpr::Scalar(se) =>
      eval_scalar_expr(
        handle_id,
        se,
        host,
        target_decimal_scale~,
        into_int=target_kind is Some(Int),
      )
  }
}

///|
fn normalize_patch_value_for_column(
  handle_id : String,
  prop_name : String,
  val : @driver.SqlValue,
  logical_kind : @storage.ColumnLogicalKind?,
) -> @driver.SqlValue raise @runtime.RuntimeError {
  if val == @driver.SqlValue::Null {
    return @driver.SqlValue::Null
  }
  match logical_kind {
    None => val
    Some(@storage.ColumnLogicalKind::Decimal(precision~, scale~)) => {
      let d = patch_decimal_from_sql_value(handle_id, val)
      encode_decimal_output(handle_id, d, precision, scale)
    }
    Some(@storage.ColumnLogicalKind::Int) =>
      match val {
        @driver.SqlValue::Int(i) => @driver.SqlValue::Int(i)
        @driver.SqlValue::Float(f) =>
          match @exact_int.from_double(f) {
            Some(i) => @driver.SqlValue::Int(i)
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="property '" +
                  prop_name +
                  "' expects Int, got non-integer Float " +
                  patch_sql_value_desc(val),
              )
          }
        @driver.SqlValue::Decimal(d) => {
          let norm = d.normalize()
          if norm.scale == 0 {
            match @exact_int.from_text(norm.to_string()) {
              Some(i) => @driver.SqlValue::Int(i)
              None =>
                raise @runtime.RuntimeError::ComputationFailed(
                  computation=handle_id,
                  message="property '" +
                    prop_name +
                    "' Int overflow from Decimal " +
                    d.to_string(),
                )
            }
          } else {
            raise @runtime.RuntimeError::ComputationFailed(
              computation=handle_id,
              message="property '" +
                prop_name +
                "' expects Int, got fractional Decimal " +
                d.to_string(),
            )
          }
        }
        @driver.SqlValue::Text(s) =>
          match @exact_int.from_text(s.trim().to_owned()) {
            Some(i) => @driver.SqlValue::Int(i)
            None =>
              raise @runtime.RuntimeError::ComputationFailed(
                computation=handle_id,
                message="property '" +
                  prop_name +
                  "' expects Int, got Text '" +
                  s +
                  "'",
              )
          }
        _ =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="property '" +
              prop_name +
              "' expects Int, got " +
              patch_sql_value_desc(val),
          )
      }
    Some(@storage.ColumnLogicalKind::Float) =>
      match val {
        @driver.SqlValue::Float(f) =>
          @driver.SqlValue::Float(patch_float(handle_id, f, f.to_string()))
        @driver.SqlValue::Int(i) => @driver.SqlValue::Float(i.to_double())
        @driver.SqlValue::Decimal(d) =>
          @driver.SqlValue::Float(patch_decimal_to_float(handle_id, d))
        _ =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="property '" +
              prop_name +
              "' expects Float, got " +
              patch_sql_value_desc(val),
          )
      }
    Some(@storage.ColumnLogicalKind::Bool) =>
      match val {
        @driver.SqlValue::Bool(b) => @driver.SqlValue::Bool(b)
        @driver.SqlValue::Int(0L) => @driver.SqlValue::Bool(false)
        @driver.SqlValue::Int(1L) => @driver.SqlValue::Bool(true)
        _ =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="property '" +
              prop_name +
              "' expects Bool, got " +
              patch_sql_value_desc(val),
          )
      }
    Some(@storage.ColumnLogicalKind::Text) =>
      match val {
        @driver.SqlValue::Text(s) => @driver.SqlValue::Text(s)
        _ =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="property '" +
              prop_name +
              "' expects Text, got " +
              patch_sql_value_desc(val),
          )
      }
    Some(@storage.ColumnLogicalKind::Json) =>
      match val {
        @driver.SqlValue::Text(s) => @driver.SqlValue::Text(s)
        @driver.SqlValue::Bool(b) =>
          @driver.SqlValue::Text(if b { "true" } else { "false" })
        @driver.SqlValue::Int(i) => @driver.SqlValue::Text(i.to_string())
        @driver.SqlValue::Float(f) =>
          @driver.SqlValue::Text(sanitize_double(f).to_string())
        @driver.SqlValue::Decimal(d) => @driver.SqlValue::Text(d.to_string())
        _ =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="property '" +
              prop_name +
              "' expects Json, got " +
              patch_sql_value_desc(val),
          )
      }
    Some(@storage.ColumnLogicalKind::Bytes) =>
      match val {
        @driver.SqlValue::Bytes(bs) => @driver.SqlValue::Bytes(bs)
        _ =>
          raise @runtime.RuntimeError::ComputationFailed(
            computation=handle_id,
            message="property '" +
              prop_name +
              "' expects Bytes, got " +
              patch_sql_value_desc(val),
          )
      }
    Some(@storage.ColumnLogicalKind::Custom(_)) => val
  }
}

///|
fn collect_field_patch_host_fields(
  expr : @core.FieldPatchExpr,
  out : Array[String],
) -> Unit {
  match expr {
    @core.FieldPatchExpr::Literal(_)
    | @core.FieldPatchExpr::DecimalLiteral(_)
    | @core.FieldPatchExpr::Null
    | @core.FieldPatchExpr::NowMs
    | @core.FieldPatchExpr::OutcomePath(_)
    | @core.FieldPatchExpr::EventPath(_) => ()
    @core.FieldPatchExpr::HostField(f) => push_unique_str(out, f)
    @core.FieldPatchExpr::IncrementInt(field~, ..) =>
      push_unique_str(out, field)
    @core.FieldPatchExpr::AddDecimal(field~, delta_expr~)
    | @core.FieldPatchExpr::SubDecimal(field~, delta_expr~)
    | @core.FieldPatchExpr::AddInt(field~, delta_expr~)
    | @core.FieldPatchExpr::SubInt(field~, delta_expr~) => {
      push_unique_str(out, field)
      collect_field_patch_host_fields(delta_expr, out)
    }
    @core.FieldPatchExpr::If(cond~, then_expr~, else_expr~) => {
      for col in cond.referenced_columns() {
        push_unique_str(out, col)
      }
      collect_field_patch_host_fields(then_expr, out)
      collect_field_patch_host_fields(else_expr, out)
    }
    @core.FieldPatchExpr::Scalar(se) =>
      for col in se.referenced_columns() {
        push_unique_str(out, col)
      }
  }
}
