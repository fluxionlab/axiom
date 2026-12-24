///|
/// Category of a framework-managed physical database constraint.
#derive(Eq, Debug)
pub(all) enum ManagedConstraintKind {
  Unique
  PartialUnique
  NonNull
  EntityIdentity
  Check
}

///|
/// Physical database object backing a managed constraint.
#derive(Eq, Debug)
pub(all) enum ManagedConstraintObjectType {
  Index
  Check
}

///|
/// Compiled descriptor of a single framework-managed constraint on a physical table.
#derive(Eq, Debug)
pub(all) struct ManagedConstraintSpec {
  kind : ManagedConstraintKind
  object_type : ManagedConstraintObjectType
  record_name : String
  table_name : String
  constraint_name : String
  physical_name : String
  properties : Array[String]
  columns : Array[String]
  where_clause : @core.BoolExp?
  check_expr : @core.ScalarExpr?
  violation_code : String?
}

///|
/// Compiled natural-key set-semantic identity descriptor for an entity table.
#derive(Eq, Debug)
pub(all) struct IdentityMapping {
  name : String
  properties : Array[String]
  columns : Array[String]
  index_name : String
}

///|
/// Deterministic physical index name for a declared `UniqueConstraint` (always <= 63 bytes).
pub fn managed_unique_index_name(
  record_name : String,
  constraint_name : String,
  columns : Array[String],
) -> String {
  let key = record_name +
    "\u0000" +
    constraint_name +
    "\u0000" +
    columns.join("\u0000")
  "uniq_" + fnv1a64_hex(key)
}

///|
/// Deterministic physical unique index name for `Entity.identity` (always <= 63 bytes).
/// Hashes `record_name` + identity property names so distinct entities may reuse local identity names.
pub fn managed_identity_index_name(
  record_name : String,
  properties : Array[String],
) -> String {
  let key = record_name + "\u0000" + properties.join("\u0000")
  "axiom_ident_" + fnv1a64_hex(key)
}

///|
/// Deterministic physical CHECK constraint name for a declared `NonNullConstraint` (always <= 63 bytes).
pub fn managed_non_null_check_name(
  record_name : String,
  constraint_name : String,
  column_name : String,
) -> String {
  let key = record_name +
    "\u0000non_null\u0000" +
    constraint_name +
    "\u0000" +
    column_name
  "axiom_nn_" + fnv1a64_hex(key)
}

///|
/// Deterministic readable physical CHECK constraint name for a declared `CheckConstraint`
/// (prefixed with `axiom_chk_`, bounded to <= 63 UTF-8 bytes with readable prefix + short hash).
pub fn managed_check_constraint_name(
  record_name : String,
  constraint_name : String,
) -> String {
  readable_physical_identifier("axiom_chk", record_name + "_" + constraint_name)
}

///|
priv struct CompiledScalarExpr {
  sql : String
  decimal_scale : Int32?
  exact_literal : @core.DecimalValue?
}

///|
fn align_sqlite_scalar_expr(
  compiled : CompiledScalarExpr,
  target_scale : Int32,
) -> String raise StorageError {
  match compiled.exact_literal {
    Some(dec) => {
      let scaled = decimal_to_scaled_int64(dec, target_scale)
      if scaled < 0L {
        "(" + scaled.to_string() + ")"
      } else {
        scaled.to_string()
      }
    }
    None => {
      let cur_scale = compiled.decimal_scale.unwrap_or(0)
      if cur_scale == target_scale {
        compiled.sql
      } else if cur_scale < target_scale {
        let factor = int64_pow10_checked(target_scale - cur_scale)
        "(" + compiled.sql + " * " + factor.to_string() + ")"
      } else {
        let factor = int64_pow10_checked(cur_scale - target_scale)
        "(" + compiled.sql + " / " + factor.to_string() + ")"
      }
    }
  }
}

///|
fn compile_scalar_expr_ddl(
  dialect : SchemaDialect,
  col_by_prop : Map[String, ColumnMapping],
  owner_name : String,
  expr : @core.ScalarExpr,
) -> CompiledScalarExpr raise StorageError {
  match expr {
    @core.ScalarExpr::Column(prop_name) => {
      let col = match col_by_prop.get(prop_name) {
        Some(c) => c
        None =>
          raise StorageError::UnknownProperty(
            entity=owner_name,
            property=prop_name,
          )
      }
      let qcol = dialect.quote_identifier(col.column_name)
      match col.logical_kind {
        ColumnLogicalKind::Decimal(precision~, scale~) => {
          check_decimal_dialect_support(dialect.dialect, precision, scale)
          { sql: qcol, decimal_scale: Some(scale), exact_literal: None, }
        }
        _ => { sql: qcol, decimal_scale: None, exact_literal: None, }
      }
    }
    @core.ScalarExpr::IntLit(n) => {
      let sql = if n < 0L { "(" + n.to_string() + ")" } else { n.to_string() }
      let lit = @core.DecimalValue::from_int64(n, scale=0) catch {
        err => raise decimal_from_decimal_err(err)
      }
      { sql, decimal_scale: None, exact_literal: Some(lit), }
    }
    @core.ScalarExpr::FloatLit(f) => {
      if f.is_nan() || f.is_inf() {
        raise StorageError::InvalidQuery(
          "non-finite float literal in CHECK constraint on " + owner_name,
        )
      }
      // The shortest text of a float beyond 2^53 may be that of another integer.
      let raw = @text.number_text(f, None)
      let sql = if raw.has_prefix("-") { "(" + raw + ")" } else { raw }
      { sql, decimal_scale: None, exact_literal: None, }
    }
    @core.ScalarExpr::DecimalLit(d) =>
      match dialect.dialect {
        @driver.Dialect::Postgres => {
          let raw = d.to_string()
          let sql = if raw.has_prefix("-") { "(" + raw + ")" } else { raw }
          { sql, decimal_scale: Some(d.scale), exact_literal: Some(d), }
        }
        @driver.Dialect::Sqlite => {
          let norm = d.normalize()
          let scaled = bigint_to_int64_checked(norm.unscaled)
          let sql = if scaled < 0L {
            "(" + scaled.to_string() + ")"
          } else {
            scaled.to_string()
          }
          { sql, decimal_scale: Some(norm.scale), exact_literal: Some(norm), }
        }
      }
    @core.ScalarExpr::StringLit(s) =>
      {
        sql: "'" + s.replace_all(old="'", new="''") + "'",
        decimal_scale: None,
        exact_literal: None,
      }
    @core.ScalarExpr::BoolLit(b) => {
      let sql = match (dialect.dialect, b) {
        (@driver.Dialect::Sqlite, true) => "1"
        (@driver.Dialect::Sqlite, false) => "0"
        (@driver.Dialect::Postgres, true) => "TRUE"
        (@driver.Dialect::Postgres, false) => "FALSE"
      }
      { sql, decimal_scale: None, exact_literal: None, }
    }
    @core.ScalarExpr::NullLit =>
      { sql: "NULL", decimal_scale: None, exact_literal: None, }
    @core.ScalarExpr::Neg(inner) => {
      let c = compile_scalar_expr_ddl(dialect, col_by_prop, owner_name, inner)
      {
        sql: "(-" + c.sql + ")",
        decimal_scale: c.decimal_scale,
        exact_literal: c.exact_literal.map(fn(d) { d.neg() }),
      }
    }
    @core.ScalarExpr::Abs(inner) => {
      let c = compile_scalar_expr_ddl(dialect, col_by_prop, owner_name, inner)
      {
        sql: "ABS(" + c.sql + ")",
        decimal_scale: c.decimal_scale,
        exact_literal: c.exact_literal.map(fn(d) { d.abs() }),
      }
    }
    @core.ScalarExpr::Coalesce(items) => {
      if items.length() == 0 {
        raise StorageError::InvalidQuery(
          "COALESCE in CHECK constraint requires at least one argument",
        )
      }
      let compiled : Array[CompiledScalarExpr] = []
      let mut max_scale : Int32? = None
      for item in items {
        let c = compile_scalar_expr_ddl(dialect, col_by_prop, owner_name, item)
        match c.decimal_scale {
          Some(s) =>
            match max_scale {
              Some(ms) => if s > ms { max_scale = Some(s) }
              None => max_scale = Some(s)
            }
          None => ()
        }
        compiled.push(c)
      }
      match (dialect.dialect, max_scale) {
        (@driver.Dialect::Sqlite, Some(ms)) => {
          let parts : Array[String] = []
          for c in compiled {
            parts.push(align_sqlite_scalar_expr(c, ms))
          }
          {
            sql: "COALESCE(" + parts.join(", ") + ")",
            decimal_scale: Some(ms),
            exact_literal: None,
          }
        }
        _ => {
          let parts = compiled.map(fn(c) { c.sql })
          {
            sql: "COALESCE(" + parts.join(", ") + ")",
            decimal_scale: max_scale,
            exact_literal: None,
          }
        }
      }
    }
    @core.ScalarExpr::Binary(op~, lhs~, rhs~) => {
      let lc = compile_scalar_expr_ddl(dialect, col_by_prop, owner_name, lhs)
      let rc = compile_scalar_expr_ddl(dialect, col_by_prop, owner_name, rhs)
      let op_str = match op {
        @core.ScalarBinaryOp::Add => "+"
        @core.ScalarBinaryOp::Sub => "-"
        @core.ScalarBinaryOp::Mul => "*"
        @core.ScalarBinaryOp::Div => "/"
        @core.ScalarBinaryOp::Mod => "%"
      }
      match dialect.dialect {
        @driver.Dialect::Postgres => {
          let out_scale = match (op, lc.decimal_scale, rc.decimal_scale) {
            (@core.ScalarBinaryOp::Mul, Some(ls), Some(rs)) => Some(ls + rs)
            (_, Some(ls), Some(rs)) => Some(if ls > rs { ls } else { rs })
            (_, Some(ls), None) => Some(ls)
            (_, None, Some(rs)) => Some(rs)
            _ => None
          }
          {
            sql: "(" + lc.sql + " " + op_str + " " + rc.sql + ")",
            decimal_scale: out_scale,
            exact_literal: None,
          }
        }
        @driver.Dialect::Sqlite =>
          match (lc.decimal_scale, rc.decimal_scale) {
            (None, None) =>
              {
                sql: "(" + lc.sql + " " + op_str + " " + rc.sql + ")",
                decimal_scale: None,
                exact_literal: None,
              }
            (ls_opt, rs_opt) =>
              match op {
                @core.ScalarBinaryOp::Add
                | @core.ScalarBinaryOp::Sub
                | @core.ScalarBinaryOp::Mod => {
                  let ls = ls_opt.unwrap_or(0)
                  let rs = rs_opt.unwrap_or(0)
                  let target = if ls > rs { ls } else { rs }
                  let lsql = align_sqlite_scalar_expr(lc, target)
                  let rsql = align_sqlite_scalar_expr(rc, target)
                  {
                    sql: "(" + lsql + " " + op_str + " " + rsql + ")",
                    decimal_scale: Some(target),
                    exact_literal: None,
                  }
                }
                @core.ScalarBinaryOp::Mul => {
                  let ls = ls_opt.unwrap_or(0)
                  let rs = rs_opt.unwrap_or(0)
                  {
                    sql: "(" + lc.sql + " * " + rc.sql + ")",
                    decimal_scale: Some(ls + rs),
                    exact_literal: None,
                  }
                }
                @core.ScalarBinaryOp::Div => {
                  let ls = ls_opt.unwrap_or(0)
                  let rs = rs_opt.unwrap_or(0)
                  if rs == 0 {
                    {
                      sql: "(" + lc.sql + " / " + rc.sql + ")",
                      decimal_scale: Some(ls),
                      exact_literal: None,
                    }
                  } else {
                    let factor = int64_pow10_checked(rs)
                    {
                      sql: "((" +
                      lc.sql +
                      " * " +
                      factor.to_string() +
                      ") / " +
                      rc.sql +
                      ")",
                      decimal_scale: Some(ls),
                      exact_literal: None,
                    }
                  }
                }
              }
          }
      }
    }
    @core.ScalarExpr::Compare(op~, lhs~, rhs~) => {
      let lc = compile_scalar_expr_ddl(dialect, col_by_prop, owner_name, lhs)
      let rc = compile_scalar_expr_ddl(dialect, col_by_prop, owner_name, rhs)
      let op_str = match op {
        @core.ScalarCompareOp::Eq => "="
        @core.ScalarCompareOp::Ne => "<>"
        @core.ScalarCompareOp::Gt => ">"
        @core.ScalarCompareOp::Gte => ">="
        @core.ScalarCompareOp::Lt => "<"
        @core.ScalarCompareOp::Lte => "<="
      }
      let (lsql, rsql) = match dialect.dialect {
        @driver.Dialect::Postgres => (lc.sql, rc.sql)
        @driver.Dialect::Sqlite =>
          match (lc.decimal_scale, rc.decimal_scale) {
            (None, None) => (lc.sql, rc.sql)
            (ls_opt, rs_opt) => {
              let ls = ls_opt.unwrap_or(0)
              let rs = rs_opt.unwrap_or(0)
              let target = if ls > rs { ls } else { rs }
              (
                align_sqlite_scalar_expr(lc, target),
                align_sqlite_scalar_expr(rc, target),
              )
            }
          }
      }
      {
        sql: "(" + lsql + " " + op_str + " " + rsql + ")",
        decimal_scale: None,
        exact_literal: None,
      }
    }
    @core.ScalarExpr::And(l, r) => {
      let lc = compile_scalar_expr_ddl(dialect, col_by_prop, owner_name, l)
      let rc = compile_scalar_expr_ddl(dialect, col_by_prop, owner_name, r)
      {
        sql: "(" + lc.sql + " AND " + rc.sql + ")",
        decimal_scale: None,
        exact_literal: None,
      }
    }
    @core.ScalarExpr::Or(l, r) => {
      let lc = compile_scalar_expr_ddl(dialect, col_by_prop, owner_name, l)
      let rc = compile_scalar_expr_ddl(dialect, col_by_prop, owner_name, r)
      {
        sql: "(" + lc.sql + " OR " + rc.sql + ")",
        decimal_scale: None,
        exact_literal: None,
      }
    }
    @core.ScalarExpr::Not(inner) => {
      let c = compile_scalar_expr_ddl(dialect, col_by_prop, owner_name, inner)
      { sql: "(NOT " + c.sql + ")", decimal_scale: None, exact_literal: None, }
    }
    @core.ScalarExpr::IsNull(inner) => {
      let c = compile_scalar_expr_ddl(dialect, col_by_prop, owner_name, inner)
      {
        sql: "(" + c.sql + " IS NULL)",
        decimal_scale: None,
        exact_literal: None,
      }
    }
    @core.ScalarExpr::IsNotNull(inner) => {
      let c = compile_scalar_expr_ddl(dialect, col_by_prop, owner_name, inner)
      {
        sql: "(" + c.sql + " IS NOT NULL)",
        decimal_scale: None,
        exact_literal: None,
      }
    }
    @core.ScalarExpr::If(cond~, then_expr~, else_expr~) => {
      let cc = compile_scalar_expr_ddl(dialect, col_by_prop, owner_name, cond)
      let tc = compile_scalar_expr_ddl(
        dialect, col_by_prop, owner_name, then_expr,
      )
      let ec = compile_scalar_expr_ddl(
        dialect, col_by_prop, owner_name, else_expr,
      )
      let max_scale : Int32? = match (tc.decimal_scale, ec.decimal_scale) {
        (Some(ts), Some(es)) => Some(if ts > es { ts } else { es })
        (Some(ts), None) => Some(ts)
        (None, Some(es)) => Some(es)
        (None, None) => None
      }
      let (tsql, esql) = match (dialect.dialect, max_scale) {
        (@driver.Dialect::Sqlite, Some(ms)) =>
          (align_sqlite_scalar_expr(tc, ms), align_sqlite_scalar_expr(ec, ms))
        _ => (tc.sql, ec.sql)
      }
      {
        sql: "(CASE WHEN " +
        cc.sql +
        " THEN " +
        tsql +
        " ELSE " +
        esql +
        " END)",
        decimal_scale: max_scale,
        exact_literal: None,
      }
    }
  }
}

///|
/// Compiles a declarative `CheckConstraint` (`@core.ScalarExpr`) into a named SQL
/// `CONSTRAINT "<physical_name>" CHECK (<expr>)` DDL clause for table creation or `ALTER TABLE`.
/// Publicly exported for reuse by `fluxionlab/axiom/migration`.
pub fn compile_check_constraint_ddl(
  dialect : SchemaDialect,
  physical_name : String,
  owner_name : String,
  expr : @core.ScalarExpr,
  col_by_prop : Map[String, ColumnMapping],
) -> String raise StorageError {
  dialect.validate_identifier_length("check constraint", physical_name)
  let compiled = compile_scalar_expr_ddl(dialect, col_by_prop, owner_name, expr)
  "CONSTRAINT " +
  dialect.quote_identifier(physical_name) +
  " CHECK (" +
  compiled.sql +
  ")"
}

///|
priv enum EvalScalarValue {
  Null
  Bool(Bool)
  Int(Int64)
  Float(Double)
  Decimal(@core.DecimalValue)
  Text(String)
}

///|
fn sql_value_to_eval_scalar(val : @driver.SqlValue?) -> EvalScalarValue {
  match val {
    None | Some(@driver.SqlValue::Null) => EvalScalarValue::Null
    Some(@driver.SqlValue::Bool(b)) => EvalScalarValue::Bool(b)
    Some(@driver.SqlValue::Int(i)) => EvalScalarValue::Int(i)
    Some(@driver.SqlValue::Float(f)) => EvalScalarValue::Float(f)
    Some(@driver.SqlValue::Decimal(d)) => EvalScalarValue::Decimal(d)
    Some(@driver.SqlValue::Text(s)) => EvalScalarValue::Text(s)
    Some(@driver.SqlValue::Bytes(_)) => EvalScalarValue::Null
  }
}

///|
fn eval_decimal_from_int64(i : Int64) -> @core.DecimalValue raise StorageError {
  @core.DecimalValue::from_int64(i, scale=0) catch {
    err => raise decimal_from_decimal_err(err)
  }
}

///|
/// `result`, or what it is where that is beyond an `Int64`: nothing wraps around.
fn eval_int_or_beyond(
  result : Int64?,
  beyond : () -> @core.DecimalValue raise StorageError,
) -> EvalScalarValue raise StorageError {
  match result {
    Some(i) => EvalScalarValue::Int(i)
    None => EvalScalarValue::Decimal(beyond())
  }
}

///|
/// Compares an integer and a float as the numbers they are.
fn eval_compare_mixed(
  op : @core.ScalarCompareOp,
  a : @driver.SqlValue,
  b : @driver.SqlValue,
) -> EvalScalarValue {
  match @exact_int.compare(a, b) {
    Some(order) => EvalScalarValue::Bool(eval_compare_ord(op, order))
    None => EvalScalarValue::Null
  }
}

///|
fn eval_decimal_binary(
  op : @core.ScalarBinaryOp,
  a : @core.DecimalValue,
  b : @core.DecimalValue,
) -> EvalScalarValue raise StorageError {
  match op {
    @core.ScalarBinaryOp::Add => EvalScalarValue::Decimal(a.add(b))
    @core.ScalarBinaryOp::Sub => EvalScalarValue::Decimal(a.sub(b))
    @core.ScalarBinaryOp::Mul => EvalScalarValue::Decimal(a.mul(b))
    @core.ScalarBinaryOp::Div => {
      if b.is_zero() {
        return EvalScalarValue::Null
      }
      let target_scale = if a.scale > b.scale { a.scale } else { b.scale }
      let q = a.div_trunc(b, target_scale) catch {
        err => raise decimal_from_decimal_err(err)
      }
      EvalScalarValue::Decimal(q)
    }
    @core.ScalarBinaryOp::Mod => {
      if b.is_zero() {
        return EvalScalarValue::Null
      }
      let q = a.div_trunc(b, 0) catch {
        err => raise decimal_from_decimal_err(err)
      }
      EvalScalarValue::Decimal(a.sub(q.mul(b)))
    }
  }
}

///|
fn eval_compare_ord(op : @core.ScalarCompareOp, cmp : Int32) -> Bool {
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
fn eval_scalar_expr_on_fields(
  expr : @core.ScalarExpr,
  fields : Map[String, @driver.SqlValue],
) -> EvalScalarValue raise StorageError {
  match expr {
    @core.ScalarExpr::Column(name) => sql_value_to_eval_scalar(fields.get(name))
    @core.ScalarExpr::IntLit(i) => EvalScalarValue::Int(i)
    @core.ScalarExpr::FloatLit(f) => EvalScalarValue::Float(f)
    @core.ScalarExpr::DecimalLit(d) => EvalScalarValue::Decimal(d)
    @core.ScalarExpr::StringLit(s) => EvalScalarValue::Text(s)
    @core.ScalarExpr::BoolLit(b) => EvalScalarValue::Bool(b)
    @core.ScalarExpr::NullLit => EvalScalarValue::Null
    @core.ScalarExpr::Neg(inner) =>
      match eval_scalar_expr_on_fields(inner, fields) {
        EvalScalarValue::Null => EvalScalarValue::Null
        EvalScalarValue::Int(i) =>
          eval_int_or_beyond(@exact_int.neg(i), () => {
            eval_decimal_from_int64(i).neg()
          })
        EvalScalarValue::Float(f) => EvalScalarValue::Float(-f)
        EvalScalarValue::Decimal(d) => EvalScalarValue::Decimal(d.neg())
        _ => EvalScalarValue::Null
      }
    @core.ScalarExpr::Abs(inner) =>
      match eval_scalar_expr_on_fields(inner, fields) {
        EvalScalarValue::Null => EvalScalarValue::Null
        EvalScalarValue::Int(i) =>
          eval_int_or_beyond(@exact_int.abs(i), () => {
            eval_decimal_from_int64(i).abs()
          })
        EvalScalarValue::Float(f) =>
          EvalScalarValue::Float(if f < 0.0 { -f } else { f })
        EvalScalarValue::Decimal(d) => EvalScalarValue::Decimal(d.abs())
        _ => EvalScalarValue::Null
      }
    @core.ScalarExpr::Coalesce(items) => {
      for item in items {
        let v = eval_scalar_expr_on_fields(item, fields)
        match v {
          EvalScalarValue::Null => ()
          _ => return v
        }
      }
      EvalScalarValue::Null
    }
    @core.ScalarExpr::Binary(op~, lhs~, rhs~) => {
      let lv = eval_scalar_expr_on_fields(lhs, fields)
      let rv = eval_scalar_expr_on_fields(rhs, fields)
      match (lv, rv) {
        (EvalScalarValue::Null, _) | (_, EvalScalarValue::Null) =>
          EvalScalarValue::Null
        (EvalScalarValue::Decimal(a), EvalScalarValue::Decimal(b)) =>
          eval_decimal_binary(op, a, b)
        (EvalScalarValue::Decimal(a), EvalScalarValue::Int(b)) =>
          eval_decimal_binary(op, a, eval_decimal_from_int64(b))
        (EvalScalarValue::Int(a), EvalScalarValue::Decimal(b)) =>
          eval_decimal_binary(op, eval_decimal_from_int64(a), b)
        (EvalScalarValue::Int(a), EvalScalarValue::Int(b)) =>
          match op {
            @core.ScalarBinaryOp::Add =>
              eval_int_or_beyond(@exact_int.add(a, b), () => {
                eval_decimal_from_int64(a).add(eval_decimal_from_int64(b))
              })
            @core.ScalarBinaryOp::Sub =>
              eval_int_or_beyond(@exact_int.sub(a, b), () => {
                eval_decimal_from_int64(a).sub(eval_decimal_from_int64(b))
              })
            @core.ScalarBinaryOp::Mul =>
              eval_int_or_beyond(@exact_int.mul(a, b), () => {
                eval_decimal_from_int64(a).mul(eval_decimal_from_int64(b))
              })
            @core.ScalarBinaryOp::Div =>
              if b == 0L {
                EvalScalarValue::Null
              } else {
                // Beyond an `Int64` only for the smallest one by -1.
                eval_int_or_beyond(@exact_int.div(a, b), () => {
                  eval_decimal_from_int64(a).neg()
                })
              }
            @core.ScalarBinaryOp::Mod =>
              if b == 0L {
                EvalScalarValue::Null
              } else {
                EvalScalarValue::Int(a % b)
              }
          }
        (EvalScalarValue::Float(a), EvalScalarValue::Float(b)) =>
          match op {
            @core.ScalarBinaryOp::Add => EvalScalarValue::Float(a + b)
            @core.ScalarBinaryOp::Sub => EvalScalarValue::Float(a - b)
            @core.ScalarBinaryOp::Mul => EvalScalarValue::Float(a * b)
            @core.ScalarBinaryOp::Div =>
              if b == 0.0 {
                EvalScalarValue::Null
              } else {
                EvalScalarValue::Float(a / b)
              }
            @core.ScalarBinaryOp::Mod =>
              if b == 0.0 {
                EvalScalarValue::Null
              } else {
                EvalScalarValue::Float(a % b)
              }
          }
        (EvalScalarValue::Float(a), EvalScalarValue::Int(b)) =>
          eval_scalar_expr_on_fields(
            @core.ScalarExpr::Binary(
              op~,
              lhs=@core.ScalarExpr::FloatLit(a),
              rhs=@core.ScalarExpr::FloatLit(b.to_double()),
            ),
            fields,
          )
        (EvalScalarValue::Int(a), EvalScalarValue::Float(b)) =>
          eval_scalar_expr_on_fields(
            @core.ScalarExpr::Binary(
              op~,
              lhs=@core.ScalarExpr::FloatLit(a.to_double()),
              rhs=@core.ScalarExpr::FloatLit(b),
            ),
            fields,
          )
        _ => EvalScalarValue::Null
      }
    }
    @core.ScalarExpr::Compare(op~, lhs~, rhs~) => {
      let lv = eval_scalar_expr_on_fields(lhs, fields)
      let rv = eval_scalar_expr_on_fields(rhs, fields)
      match (lv, rv) {
        (EvalScalarValue::Null, _) | (_, EvalScalarValue::Null) =>
          EvalScalarValue::Null
        (EvalScalarValue::Decimal(a), EvalScalarValue::Decimal(b)) =>
          EvalScalarValue::Bool(eval_compare_ord(op, a.compare(b)))
        (EvalScalarValue::Decimal(a), EvalScalarValue::Int(b)) =>
          EvalScalarValue::Bool(
            eval_compare_ord(op, a.compare(eval_decimal_from_int64(b))),
          )
        (EvalScalarValue::Int(a), EvalScalarValue::Decimal(b)) =>
          EvalScalarValue::Bool(
            eval_compare_ord(op, eval_decimal_from_int64(a).compare(b)),
          )
        (EvalScalarValue::Int(a), EvalScalarValue::Int(b)) =>
          EvalScalarValue::Bool(
            eval_compare_ord(op, if a < b { -1 } else if a > b { 1 } else { 0 }),
          )
        (EvalScalarValue::Float(a), EvalScalarValue::Float(b)) =>
          EvalScalarValue::Bool(
            eval_compare_ord(op, if a < b { -1 } else if a > b { 1 } else { 0 }),
          )
        (EvalScalarValue::Float(a), EvalScalarValue::Int(b)) =>
          eval_compare_mixed(op, Float(a), Int(b))
        (EvalScalarValue::Int(a), EvalScalarValue::Float(b)) =>
          eval_compare_mixed(op, Int(a), Float(b))
        (EvalScalarValue::Text(a), EvalScalarValue::Text(b)) =>
          EvalScalarValue::Bool(eval_compare_ord(op, a.lexical_compare(b)))
        (EvalScalarValue::Bool(a), EvalScalarValue::Bool(b)) => {
          let ai = if a { 1 } else { 0 }
          let bi = if b { 1 } else { 0 }
          EvalScalarValue::Bool(eval_compare_ord(op, ai - bi))
        }
        _ => EvalScalarValue::Null
      }
    }
    @core.ScalarExpr::And(l, r) => {
      let lv = eval_scalar_expr_on_fields(l, fields)
      let rv = eval_scalar_expr_on_fields(r, fields)
      match (lv, rv) {
        (EvalScalarValue::Bool(false), _) | (_, EvalScalarValue::Bool(false)) =>
          EvalScalarValue::Bool(false)
        (EvalScalarValue::Bool(true), EvalScalarValue::Bool(true)) =>
          EvalScalarValue::Bool(true)
        _ => EvalScalarValue::Null
      }
    }
    @core.ScalarExpr::Or(l, r) => {
      let lv = eval_scalar_expr_on_fields(l, fields)
      let rv = eval_scalar_expr_on_fields(r, fields)
      match (lv, rv) {
        (EvalScalarValue::Bool(true), _) | (_, EvalScalarValue::Bool(true)) =>
          EvalScalarValue::Bool(true)
        (EvalScalarValue::Bool(false), EvalScalarValue::Bool(false)) =>
          EvalScalarValue::Bool(false)
        _ => EvalScalarValue::Null
      }
    }
    @core.ScalarExpr::Not(inner) =>
      match eval_scalar_expr_on_fields(inner, fields) {
        EvalScalarValue::Bool(b) => EvalScalarValue::Bool(!b)
        _ => EvalScalarValue::Null
      }
    @core.ScalarExpr::IsNull(inner) =>
      match eval_scalar_expr_on_fields(inner, fields) {
        EvalScalarValue::Null => EvalScalarValue::Bool(true)
        _ => EvalScalarValue::Bool(false)
      }
    @core.ScalarExpr::IsNotNull(inner) =>
      match eval_scalar_expr_on_fields(inner, fields) {
        EvalScalarValue::Null => EvalScalarValue::Bool(false)
        _ => EvalScalarValue::Bool(true)
      }
    @core.ScalarExpr::If(cond~, then_expr~, else_expr~) =>
      match eval_scalar_expr_on_fields(cond, fields) {
        EvalScalarValue::Bool(true) =>
          eval_scalar_expr_on_fields(then_expr, fields)
        _ => eval_scalar_expr_on_fields(else_expr, fields)
      }
  }
}

///|
/// Pre-write exact BigInt/Decimal evaluation of all declared `CheckConstraint`s on a record.
/// Per SQL semantics, `CHECK (NULL)` passes and only `CHECK (FALSE)` rejects the write.
fn validate_check_constraints_for_row(
  record_name : String,
  managed_constraints : Array[ManagedConstraintSpec],
  fields : Map[String, @driver.SqlValue],
) -> Unit raise StorageError {
  for mc in managed_constraints {
    if mc.kind == ManagedConstraintKind::Check {
      match mc.check_expr {
        Some(expr) =>
          match eval_scalar_expr_on_fields(expr, fields) {
            EvalScalarValue::Bool(false) =>
              raise StorageError::CheckConstraintViolation(
                entity=record_name,
                constraint=mc.constraint_name,
                violation_code=mc.violation_code,
                message="check constraint '" +
                  mc.constraint_name +
                  "' (" +
                  mc.physical_name +
                  ") violated on " +
                  record_name,
              )
            _ => ()
          }
        None => ()
      }
    }
  }
}

///|
/// Deterministic physical constraint name for a deferred PostgreSQL cyclic foreign key.
fn managed_deferred_fk_name(
  table_name : String,
  column_name : String,
  ref_table : String,
) -> String {
  let key = table_name + "\u0000" + column_name + "\u0000" + ref_table
  "axiom_fk_" + fnv1a64_hex(key)
}

///|
/// Compiles a `ManagedConstraintSpec` into its SQL DDL statement or table-level CHECK clause.
pub fn compile_managed_constraint_ddl(
  dialect : SchemaDialect,
  spec : ManagedConstraintSpec,
  col_by_prop : Map[String, ColumnMapping],
) -> String raise StorageError {
  match spec.kind {
    ManagedConstraintKind::Unique | ManagedConstraintKind::PartialUnique => {
      if !dialect.supports_unique_constraints {
        raise StorageError::Unsupported(
          "unique constraints are not supported by dialect",
        )
      }
      if spec.where_clause is Some(_) &&
        !dialect.supports_filtered_unique_constraints {
        raise StorageError::Unsupported(
          "partial unique constraints are not supported by dialect",
        )
      }
      let if_not_exists = if dialect.supports_create_index_if_not_exists {
        " IF NOT EXISTS"
      } else {
        ""
      }
      let qcols = spec.columns.map(fn(c) { dialect.quote_identifier(c) })
      let where_sql = match spec.where_clause {
        Some(expr) =>
          " WHERE " +
          compile_constraint_bool_exp(
            dialect,
            col_by_prop,
            spec.record_name,
            expr,
          )
        None => ""
      }
      "CREATE UNIQUE INDEX" +
      if_not_exists +
      " " +
      dialect.quote_identifier(spec.physical_name) +
      " ON " +
      dialect.quote_identifier(spec.table_name) +
      " (" +
      qcols.join(", ") +
      ")" +
      where_sql
    }
    ManagedConstraintKind::EntityIdentity => {
      let if_not_exists = if dialect.supports_create_index_if_not_exists {
        " IF NOT EXISTS"
      } else {
        ""
      }
      let qcols = spec.columns.map(fn(c) { dialect.quote_identifier(c) })
      "CREATE UNIQUE INDEX" +
      if_not_exists +
      " " +
      dialect.quote_identifier(spec.physical_name) +
      " ON " +
      dialect.quote_identifier(spec.table_name) +
      " (" +
      qcols.join(", ") +
      ")"
    }
    ManagedConstraintKind::NonNull => {
      if !dialect.supports_non_null_constraints {
        raise StorageError::Unsupported(
          "non-null constraints are not supported by dialect",
        )
      }
      if spec.columns.length() != 1 {
        raise StorageError::InvalidQuery(
          "NonNullConstraint '" +
          spec.constraint_name +
          "' must target exactly one column",
        )
      }
      "CONSTRAINT " +
      dialect.quote_identifier(spec.physical_name) +
      " CHECK (" +
      dialect.quote_identifier(spec.columns[0]) +
      " IS NOT NULL)"
    }
    ManagedConstraintKind::Check =>
      match spec.check_expr {
        Some(expr) =>
          compile_check_constraint_ddl(
            dialect,
            spec.physical_name,
            spec.record_name,
            expr,
            col_by_prop,
          )
        None =>
          raise StorageError::InvalidQuery(
            "CheckConstraint '" +
            spec.constraint_name +
            "' is missing check_expr",
          )
      }
  }
}

///|
fn parse_sqlite_constraint_columns(raw : String) -> Array[String] {
  let out : Array[String] = []
  let parts = raw.split(",")
  for part in parts {
    let trimmed = part.trim().to_owned()
    if trimmed.length() == 0 {
      continue
    }
    // Strip optional "TableName." prefix
    let chars = trimmed.to_array()
    let mut dot_idx : Int32 = -1
    for i = 0; i < chars.length(); i = i + 1 {
      if chars[i] == '.' {
        dot_idx = i
      }
    }
    if dot_idx >= 0 && dot_idx + 1 < chars.length() {
      out.push(trimmed[dot_idx + 1:].to_owned())
    } else {
      out.push(trimmed)
    }
  }
  out
}

///|
fn strip_table_prefix(raw : String) -> String {
  let chars = raw.to_array()
  let mut dot_idx : Int32 = -1
  for i = 0; i < chars.length(); i = i + 1 {
    if chars[i] == '.' {
      dot_idx = i
    }
  }
  if dot_idx >= 0 && dot_idx + 1 < chars.length() {
    raw[dot_idx + 1:].to_owned()
  } else {
    raw
  }
}

///|
fn string_arrays_equal(a : Array[String], b : Array[String]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i = 0; i < a.length(); i = i + 1 {
    if a[i] != b[i] {
      return false
    }
  }
  true
}

///|
/// Translates driver constraint errors into typed `StorageError::UniqueConstraintViolation`
/// or `StorageError::NonNullConstraintViolation` when the failing physical constraint belongs
/// to a declared managed constraint on `record_name`. Other constraint errors (such as PK,
/// FK, OneToOne inline FK index, or join-table `(source_id, target_id)`) remain `StorageError::Driver`.
fn classify_managed_write_error(
  dialect : @driver.Dialect,
  record_name : String,
  managed_constraints : Array[ManagedConstraintSpec],
  err : @driver.DriverError,
  row_fields : Map[String, @driver.SqlValue],
) -> StorageError {
  match err {
    @driver.DriverError::UniqueViolation(constraint~, message~) => {
      // 1. Exact physical index name match (PostgreSQL reports exact index name in PG_DIAG_CONSTRAINT_NAME)
      match constraint {
        Some(phys_name) =>
          for mc in managed_constraints {
            match mc.kind {
              ManagedConstraintKind::Unique
              | ManagedConstraintKind::PartialUnique =>
                if mc.physical_name == phys_name {
                  return StorageError::UniqueConstraintViolation(
                    entity=record_name,
                    constraint=mc.constraint_name,
                    violation_code=mc.violation_code,
                    message~,
                  )
                }
              _ => ()
            }
          }
        None => ()
      }
      // 2. SQLite reports "Table.col1, Table.col2" instead of the index name
      if dialect == @driver.Dialect::Sqlite {
        let cols = match constraint {
          Some(c) => parse_sqlite_constraint_columns(c)
          None => []
        }
        if cols.length() > 0 {
          let matches : Array[ManagedConstraintSpec] = []
          for mc in managed_constraints {
            match mc.kind {
              ManagedConstraintKind::Unique
              | ManagedConstraintKind::PartialUnique =>
                if string_arrays_equal(mc.columns, cols) {
                  matches.push(mc)
                }
              _ => ()
            }
          }
          if matches.length() == 1 {
            let mc = matches[0]
            return StorageError::UniqueConstraintViolation(
              entity=record_name,
              constraint=mc.constraint_name,
              violation_code=mc.violation_code,
              message~,
            )
          } else if matches.length() > 1 {
            for mc in matches {
              match mc.where_clause {
                Some(expr) =>
                  if eval_constraint_bool_exp(expr, row_fields) {
                    return StorageError::UniqueConstraintViolation(
                      entity=record_name,
                      constraint=mc.constraint_name,
                      violation_code=mc.violation_code,
                      message~,
                    )
                  }
                None =>
                  return StorageError::UniqueConstraintViolation(
                    entity=record_name,
                    constraint=mc.constraint_name,
                    violation_code=mc.violation_code,
                    message~,
                  )
              }
            }
            let mc = matches[0]
            return StorageError::UniqueConstraintViolation(
              entity=record_name,
              constraint=mc.constraint_name,
              violation_code=mc.violation_code,
              message~,
            )
          }
        }
      }
      StorageError::Driver(err)
    }
    @driver.DriverError::NotNullViolation(column~, message~) => {
      match column {
        Some(raw_col) => {
          let bare = strip_table_prefix(raw_col)
          for mc in managed_constraints {
            if mc.kind == ManagedConstraintKind::NonNull &&
              mc.columns.length() == 1 &&
              mc.columns[0] == bare {
              let prop_name = if mc.properties.length() > 0 {
                mc.properties[0]
              } else {
                bare
              }
              return StorageError::NonNullConstraintViolation(
                entity=record_name,
                constraint=mc.constraint_name,
                property=prop_name,
                violation_code=mc.violation_code,
                message~,
              )
            }
          }
        }
        None => ()
      }
      StorageError::Driver(err)
    }
    @driver.DriverError::CheckViolation(constraint~, message~) => {
      for mc in managed_constraints {
        let matched = constraint == Some(mc.physical_name) ||
          message.contains(mc.physical_name)
        if !matched {
          continue
        }
        if mc.kind == ManagedConstraintKind::NonNull {
          let prop_name = if mc.properties.length() > 0 {
            mc.properties[0]
          } else if mc.columns.length() > 0 {
            mc.columns[0]
          } else {
            ""
          }
          return StorageError::NonNullConstraintViolation(
            entity=record_name,
            constraint=mc.constraint_name,
            property=prop_name,
            violation_code=mc.violation_code,
            message~,
          )
        }
        if mc.kind == ManagedConstraintKind::Check {
          return StorageError::CheckConstraintViolation(
            entity=record_name,
            constraint=mc.constraint_name,
            violation_code=mc.violation_code,
            message~,
          )
        }
      }
      StorageError::Driver(err)
    }
    @driver.DriverError::QueryFailed(sqlstate~, message~) => {
      let is_check_err = sqlstate == Some("23514") ||
        sqlstate == Some("SQLITE_275") ||
        message.contains("CHECK constraint failed") ||
        message.contains("violates check constraint")
      if is_check_err {
        for mc in managed_constraints {
          if !message.contains(mc.physical_name) {
            continue
          }
          if mc.kind == ManagedConstraintKind::NonNull {
            let prop_name = if mc.properties.length() > 0 {
              mc.properties[0]
            } else if mc.columns.length() > 0 {
              mc.columns[0]
            } else {
              ""
            }
            return StorageError::NonNullConstraintViolation(
              entity=record_name,
              constraint=mc.constraint_name,
              property=prop_name,
              violation_code=mc.violation_code,
              message~,
            )
          }
          if mc.kind == ManagedConstraintKind::Check {
            return StorageError::CheckConstraintViolation(
              entity=record_name,
              constraint=mc.constraint_name,
              violation_code=mc.violation_code,
              message~,
            )
          }
        }
      }
      StorageError::Driver(err)
    }
    _ => StorageError::Driver(err)
  }
}
