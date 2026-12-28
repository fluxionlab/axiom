///|
/// Infers whether a closed `Expr` evaluates to text (used to emit `||` vs `+` for `BinaryOp::Add`).
fn expr_is_text(
  expr : @ontology.Expr,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
) -> Bool {
  match expr {
    @ontology.Expr::LitString(_)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::CausePk
    | @ontology.Expr::CallerId => true
    @ontology.Expr::TargetCol(entity~, col~)
    | @ontology.Expr::CauseCol(entity~, col~)
    | @ontology.Expr::EntityCol(entity~, col~, ..) =>
      if col == "id" {
        true
      } else {
        match col_types.get(@ontology.ColRef::new(entity, col)) {
          Some(@ontology.ColumnValueType::Text) => true
          _ => false
        }
      }
    @ontology.Expr::Unary(@ontology.UnaryOp::Substring(..), _) => true
    @ontology.Expr::Binary(@ontology.BinaryOp::Add, l, r) =>
      expr_is_text(l, col_types) || expr_is_text(r, col_types)
    @ontology.Expr::Binary(@ontology.BinaryOp::Coalesce, l, r) =>
      expr_is_text(l, col_types) || expr_is_text(r, col_types)
    @ontology.Expr::IfElse(then_expr~, else_expr~, ..) =>
      expr_is_text(then_expr, col_types) || expr_is_text(else_expr, col_types)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_is_text(col_expr, col_types) || expr_is_text(fallback, col_types)
    _ => false
  }
}

///|
fn qual_col(table_alias : String, col : String) -> String {
  let q = quote_pg_ident(col)
  if table_alias.length() == 0 {
    q
  } else {
    "\{table_alias}.\{q}"
  }
}

///|
/// Builds the topological symbol-substitution map for an entity's `SameRowScalar` derived
/// columns so every derived expression expands to a pure base-column SQL expression with
/// zero cyclic or stale-column references (D-05.4).
pub fn build_same_row_scalar_subst_map(
  plan : @plan.CompiledPlan,
  entity : String,
  table_alias~ : String = "t",
) -> Map[String, String] {
  let col_types : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([])
  let derived_defs : Map[@ontology.ColRef, @ontology.DerivedDef] = Map([])
  for ent in plan.entities() {
    for c in ent.columns() {
      col_types[@ontology.ColRef::new(ent.name(), c.name)] = c.value_type
    }
    for d in ent.derived() {
      derived_defs[@ontology.ColRef::new(d.entity(), d.col())] = d.def()
    }
  }
  let subst_map : Map[String, String] = Map([])
  for cr in plan.derived_graph().topo_order {
    if cr.entity != entity {
      continue
    }
    match derived_defs.get(cr) {
      Some(@ontology.DerivedDef::SameRowScalar(expr~)) => {
        let sql_expr = compile_expr_sql(
          expr,
          table_alias~,
          col_types~,
          subst_map~,
        )
        subst_map[cr.col] = "(\{sql_expr})"
      }
      _ => ()
    }
  }
  subst_map
}

///|
/// Compiles a closed `@ontology.Expr` to a PostgreSQL 18 SQL expression string.
/// Performs topological symbol substitution for same-row scalar derived columns
/// listed in `subst_map`, and inserts `NULLIF(rhs, 0)` div-by-zero protection.
pub fn compile_expr_sql(
  expr : @ontology.Expr,
  table_alias~ : String = "t",
  col_types~ : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([]),
  subst_map~ : Map[String, String] = Map([]),
  param_slots~ : Map[String, String] = Map([]),
) -> String {
  match expr {
    @ontology.Expr::LitInt(n) => "\{n}::bigint"
    @ontology.Expr::LitDecimal(unscaled~, scale~) =>
      if scale <= 0 {
        "(\{quote_pg_literal(unscaled)}::numeric)"
      } else {
        "(\{quote_pg_literal(unscaled)}::numeric * '1e-\{scale}'::numeric)"
      }
    @ontology.Expr::LitString(s) => quote_pg_literal(s)
    @ontology.Expr::LitBool(b) => if b { "TRUE" } else { "FALSE" }
    @ontology.Expr::LitNull => "NULL"
    @ontology.Expr::TargetCol(col~, ..) =>
      match subst_map.get(col) {
        Some(expanded) => expanded
        None => qual_col(table_alias, col)
      }
    @ontology.Expr::CauseCol(col~, ..) => qual_col("cause", col)
    @ontology.Expr::EntityCol(entity~, row_id_expr~, col~) => {
      let id_sql = compile_expr_sql(
        row_id_expr,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
      )
      let tbl = quote_pg_ident(entity)
      let qcol = quote_pg_ident(col)
      "(SELECT _lk.\{qcol} FROM \{tbl} AS _lk WHERE _lk.\"id\" = (\{id_sql}) LIMIT 1)"
    }
    @ontology.Expr::Param(name) =>
      match param_slots.get(name) {
        Some(slot) => slot
        None => "NULL"
      }
    @ontology.Expr::ArgField(name) =>
      match param_slots.get("arg:\{name}") {
        Some(slot) => slot
        None => "NULL"
      }
    @ontology.Expr::TargetPk => qual_col(table_alias, "id")
    @ontology.Expr::CausePk =>
      match param_slots.get("__cause_pk") {
        Some(slot) => slot
        None => qual_col("cause", "id")
      }
    @ontology.Expr::CallerId =>
      match param_slots.get("__caller_id") {
        Some(slot) => slot
        None => "NULL"
      }
    @ontology.Expr::NowMs =>
      match param_slots.get("__now_ms") {
        Some(slot) => slot
        None => "0::bigint"
      }
    @ontology.Expr::Unary(op, inner) => {
      let s = compile_expr_sql(
        inner,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
      )
      match op {
        @ontology.UnaryOp::Not => "(NOT (\{s}))"
        @ontology.UnaryOp::Neg => "(-(\{s}))"
        @ontology.UnaryOp::IsNull => "((\{s}) IS NULL)"
        @ontology.UnaryOp::IsNotNull => "((\{s}) IS NOT NULL)"
        @ontology.UnaryOp::Abs => "ABS(\{s})"
        @ontology.UnaryOp::Substring(start~, length~) => {
          let st = if start < 0 { 0 } else { start }
          let len = if length < 0 { 0 } else { length }
          "SUBSTRING((\{s}) FROM \{st + 1} FOR \{len})"
        }
      }
    }
    @ontology.Expr::Binary(op, lhs, rhs) => {
      let l = compile_expr_sql(
        lhs,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
      )
      let r = compile_expr_sql(
        rhs,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
      )
      match op {
        @ontology.BinaryOp::Add =>
          if expr_is_text(lhs, col_types) || expr_is_text(rhs, col_types) {
            "((\{l})::text || (\{r})::text)"
          } else {
            "((\{l}) + (\{r}))"
          }
        @ontology.BinaryOp::Sub => "((\{l}) - (\{r}))"
        @ontology.BinaryOp::Mul => "((\{l}) * (\{r}))"
        @ontology.BinaryOp::Div => "((\{l}) / NULLIF((\{r}), 0))"
        @ontology.BinaryOp::Mod => "((\{l}) % NULLIF((\{r}), 0))"
        @ontology.BinaryOp::Eq => "((\{l}) = (\{r}))"
        @ontology.BinaryOp::Neq => "((\{l}) <> (\{r}))"
        @ontology.BinaryOp::Lt => "((\{l}) < (\{r}))"
        @ontology.BinaryOp::Lte => "((\{l}) <= (\{r}))"
        @ontology.BinaryOp::Gt => "((\{l}) > (\{r}))"
        @ontology.BinaryOp::Gte => "((\{l}) >= (\{r}))"
        @ontology.BinaryOp::And => "((\{l}) AND (\{r}))"
        @ontology.BinaryOp::Or => "((\{l}) OR (\{r}))"
        @ontology.BinaryOp::Min => "LEAST((\{l}), (\{r}))"
        @ontology.BinaryOp::Max => "GREATEST((\{l}), (\{r}))"
        @ontology.BinaryOp::Coalesce => "COALESCE((\{l}), (\{r}))"
      }
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      let c = compile_expr_sql(
        cond,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
      )
      let t = compile_expr_sql(
        then_expr,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
      )
      let e = compile_expr_sql(
        else_expr,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
      )
      "(CASE WHEN (\{c}) THEN (\{t}) ELSE (\{e}) END)"
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      let c = compile_expr_sql(
        col_expr,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
      )
      let f = compile_expr_sql(
        fallback,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
      )
      "COALESCE((\{c}), (\{f}))"
    }
  }
}

///|
/// Infers the fixed-point decimal scale of a closed `@ontology.Expr` for `NUMERIC(38, s_in)`
/// wide accumulator storage and exact `DIV/MOD` five-mode rounding (D-05.4).
pub fn infer_expr_decimal_scale(
  expr : @ontology.Expr,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
) -> Int32 {
  match expr {
    @ontology.Expr::LitDecimal(scale~, ..) => if scale < 0 { 0 } else { scale }
    @ontology.Expr::TargetCol(entity~, col~)
    | @ontology.Expr::CauseCol(entity~, col~)
    | @ontology.Expr::EntityCol(entity~, col~, ..) =>
      match col_types.get(@ontology.ColRef::new(entity, col)) {
        Some(@ontology.ColumnValueType::Decimal(scale~, ..)) =>
          if scale < 0 {
            0
          } else {
            scale
          }
        _ => 0
      }
    @ontology.Expr::Unary(@ontology.UnaryOp::Neg, inner)
    | @ontology.Expr::Unary(@ontology.UnaryOp::Abs, inner) =>
      infer_expr_decimal_scale(inner, col_types)
    @ontology.Expr::Binary(op, l, r) => {
      let sl = infer_expr_decimal_scale(l, col_types)
      let sr = infer_expr_decimal_scale(r, col_types)
      match op {
        @ontology.BinaryOp::Mul => sl + sr
        @ontology.BinaryOp::Add
        | @ontology.BinaryOp::Sub
        | @ontology.BinaryOp::Min
        | @ontology.BinaryOp::Max
        | @ontology.BinaryOp::Coalesce => if sl > sr { sl } else { sr }
        _ => 0
      }
    }
    @ontology.Expr::IfElse(then_expr~, else_expr~, ..) => {
      let st = infer_expr_decimal_scale(then_expr, col_types)
      let se = infer_expr_decimal_scale(else_expr, col_types)
      if st > se {
        st
      } else {
        se
      }
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      let sc = infer_expr_decimal_scale(col_expr, col_types)
      let sf = infer_expr_decimal_scale(fallback, col_types)
      if sc > sf {
        sc
      } else {
        sf
      }
    }
    _ => 0
  }
}

///|
fn pow10_decimal_literal(exp : Int32) -> String {
  let buf = StringBuilder()
  buf.write_char('1')
  for _i = 0; _i < exp; _i = _i + 1 {
    buf.write_char('0')
  }
  buf.to_string()
}

///|
/// Compiles PostgreSQL 18 `0-ULP` five-mode signed integer `DIV/MOD` exact rounding +
/// compile-time `* '1e-<s_out>'::numeric` scaling (strictly forbidding `/ 10^s_out`
/// to avoid PG `numeric_div` `select_div_scale = 16` truncation on `NUMERIC(18, 17)`, D-05.4).
/// Returns `NULL` when `cnt_sql <= 0`.
pub fn compile_decimal_round_div_sql(
  sum_sql : String,
  cnt_sql : String,
  s_in : Int32,
  out_precision : Int32,
  out_scale : Int32,
  rounding : @ontology.RoundingMode,
) -> String {
  let u_int = if s_in > 0 {
    "CAST((\{sum_sql}) * '\{pow10_decimal_literal(s_in)}'::numeric AS NUMERIC(48, 0))"
  } else {
    "CAST((\{sum_sql}) AS NUMERIC(48, 0))"
  }
  let delta_s = out_scale - s_in
  let (num_i, den_i) = if delta_s > 0 {
    (
      "(\{u_int} * '\{pow10_decimal_literal(delta_s)}'::numeric)",
      "(\{cnt_sql})::numeric",
    )
  } else if delta_s < 0 {
    (
      u_int,
      "((\{cnt_sql})::numeric * '\{pow10_decimal_literal(-delta_s)}'::numeric)",
    )
  } else {
    (u_int, "(\{cnt_sql})::numeric")
  }
  let (pos_mag, neg_mag) = match rounding {
    @ontology.RoundingMode::HalfUp => {
      let m = "(_q._q + CASE WHEN (_q._r * 2) >= _q._d THEN 1 ELSE 0 END)"
      (m, m)
    }
    @ontology.RoundingMode::HalfEven => {
      let m = "(_q._q + CASE WHEN (_q._r * 2) > _q._d OR ((_q._r * 2) = _q._d AND MOD(_q._q, 2) <> 0) THEN 1 ELSE 0 END)"
      (m, m)
    }
    @ontology.RoundingMode::Floor =>
      ("_q._q", "(_q._q + CASE WHEN _q._r > 0 THEN 1 ELSE 0 END)")
    @ontology.RoundingMode::Ceil =>
      ("(_q._q + CASE WHEN _q._r > 0 THEN 1 ELSE 0 END)", "_q._q")
    @ontology.RoundingMode::Truncate => ("_q._q", "_q._q")
  }
  let scale_mul = if out_scale > 0 {
    " * '1e-\{out_scale}'::numeric"
  } else {
    ""
  }
  "(CASE WHEN (\{cnt_sql}) <= 0 THEN NULL::NUMERIC(\{out_precision}, \{out_scale}) ELSE (SELECT CAST((CASE WHEN _q._n < 0 THEN -(\{neg_mag}) ELSE (\{pos_mag}) END)\{scale_mul} AS NUMERIC(\{out_precision}, \{out_scale})) FROM (SELECT _nd._n, _nd._d, DIV(ABS(_nd._n), _nd._d) AS _q, MOD(ABS(_nd._n), _nd._d) AS _r FROM (SELECT (\{num_i}) AS _n, (\{den_i}) AS _d) AS _nd) AS _q) END)"
}
