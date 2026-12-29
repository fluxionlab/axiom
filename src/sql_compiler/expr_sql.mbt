///|
fn slot_is_pg_text(slot_opt : String?) -> Bool {
  match slot_opt {
    Some(s) =>
      (s.contains("::text") || s.contains("::TEXT")) &&
      !s.contains("::text[]") &&
      !s.contains("::TEXT[]")
    None => false
  }
}

///|
/// Infers whether a closed `Expr` evaluates to text (used to emit `||` vs `+` for `BinaryOp::Add`).
fn expr_is_text(
  expr : @ontology.Expr,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  param_slots : Map[String, String],
) -> Bool {
  match expr {
    @ontology.Expr::LitString(_)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::CausePk
    | @ontology.Expr::CallerId => true
    @ontology.Expr::Param(name) => slot_is_pg_text(param_slots.get(name))
    @ontology.Expr::ArgField(name) =>
      slot_is_pg_text(param_slots.get("arg:\{name}"))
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
      expr_is_text(l, col_types, param_slots) ||
      expr_is_text(r, col_types, param_slots)
    @ontology.Expr::Binary(@ontology.BinaryOp::Coalesce, l, r) =>
      expr_is_text(l, col_types, param_slots) ||
      expr_is_text(r, col_types, param_slots)
    @ontology.Expr::IfElse(then_expr~, else_expr~, ..) =>
      expr_is_text(then_expr, col_types, param_slots) ||
      expr_is_text(else_expr, col_types, param_slots)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_is_text(col_expr, col_types, param_slots) ||
      expr_is_text(fallback, col_types, param_slots)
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
fn slot_is_pg_numeric(slot_opt : String?) -> Bool {
  match slot_opt {
    Some(s) => s.contains("::numeric") || s.contains("::NUMERIC")
    None => false
  }
}

///|
/// Infers whether a closed `Expr` evaluates to a `Decimal` / `numeric` value (used to emit
/// exact fractional `DIV/MOD + * '1e-<s>'::numeric` instead of PG bare `/` `select_div_scale=16`).
/// Exhaustively covers ALL `@ontology.Expr` constructors including `Param` and `ArgField` (`N-14`).
fn expr_is_decimal(
  expr : @ontology.Expr,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  param_slots : Map[String, String],
) -> Bool {
  match expr {
    @ontology.Expr::LitDecimal(..) => true
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::TargetPk
    | @ontology.Expr::TargetVersion
    | @ontology.Expr::CausePk
    | @ontology.Expr::CallerId
    | @ontology.Expr::NowMs => false
    @ontology.Expr::Param(name) => slot_is_pg_numeric(param_slots.get(name))
    @ontology.Expr::ArgField(name) =>
      slot_is_pg_numeric(param_slots.get("arg:\{name}"))
    @ontology.Expr::TargetCol(entity~, col~)
    | @ontology.Expr::CauseCol(entity~, col~)
    | @ontology.Expr::EntityCol(entity~, col~, ..) =>
      match col_types.get(@ontology.ColRef::new(entity, col)) {
        Some(@ontology.ColumnValueType::Decimal(..)) => true
        _ => false
      }
    @ontology.Expr::JoinCol(..) => false
    @ontology.Expr::Unary(op, inner) =>
      match op {
        @ontology.UnaryOp::Neg | @ontology.UnaryOp::Abs =>
          expr_is_decimal(inner, col_types, param_slots)
        @ontology.UnaryOp::Not
        | @ontology.UnaryOp::IsNull
        | @ontology.UnaryOp::IsNotNull
        | @ontology.UnaryOp::Substring(..) => false
      }
    @ontology.Expr::Binary(op, l, r) =>
      match op {
        @ontology.BinaryOp::Add
        | @ontology.BinaryOp::Sub
        | @ontology.BinaryOp::Mul
        | @ontology.BinaryOp::Div
        | @ontology.BinaryOp::Min
        | @ontology.BinaryOp::Max
        | @ontology.BinaryOp::Coalesce =>
          expr_is_decimal(l, col_types, param_slots) ||
          expr_is_decimal(r, col_types, param_slots)
        @ontology.BinaryOp::Mod
        | @ontology.BinaryOp::Eq
        | @ontology.BinaryOp::Neq
        | @ontology.BinaryOp::Lt
        | @ontology.BinaryOp::Lte
        | @ontology.BinaryOp::Gt
        | @ontology.BinaryOp::Gte
        | @ontology.BinaryOp::And
        | @ontology.BinaryOp::Or => false
      }
    @ontology.Expr::IfElse(then_expr~, else_expr~, ..) =>
      expr_is_decimal(then_expr, col_types, param_slots) ||
      expr_is_decimal(else_expr, col_types, param_slots)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_is_decimal(col_expr, col_types, param_slots) ||
      expr_is_decimal(fallback, col_types, param_slots)
    @ontology.Expr::RoundDiv(..) => true
    @ontology.Expr::JsonObject(..)
    | @ontology.Expr::InParam(..)
    | @ontology.Expr::NotInParam(..)
    | @ontology.Expr::StartsWith(..) => false
  }
}

///|
/// Compiles PostgreSQL 18 `0-ULP` exact binary decimal division `(l_sql / r_sql)` rounded
/// `HalfUp` via PG 18 exact fractional `DIV/MOD` + exact decimal unit scaling (eliminating
/// both static-scale truncation on fractional `Param`/`ArgField` operands AND PG `numeric_div`
/// `select_div_scale=16` truncation on `NUMERIC(18, 17)`, returning `NULL` on div-by-zero,
/// D-05.4 & DEF-C26-01).
/// - When `target_scale >= 0`: uses compile-time `* '10^s'::numeric` / `* '1e-<s>'::numeric`.
/// - When `target_scale < 0`: computes dynamic `GREATEST(COALESCE(scale(a), 0), COALESCE(scale(b), 0), 24)`
///   matching `eval.mbt`'s `max(sa, sb, 24)` bit-for-bit.
pub fn compile_decimal_binary_div_sql(
  l_sql : String,
  r_sql : String,
  _sl : Int32,
  _sr : Int32,
  target_scale : Int32,
) -> String {
  if target_scale >= 0 {
    let scale_up = if target_scale > 0 {
      " * '\{pow10_decimal_literal(target_scale)}'::numeric"
    } else {
      ""
    }
    let scale_down = if target_scale > 0 {
      " * '1e-\{target_scale}'::numeric"
    } else {
      ""
    }
    "(SELECT CASE WHEN _nd._den IS NULL OR _nd._den = 0 OR _nd._num IS NULL THEN NULL::numeric ELSE (SELECT (CASE WHEN _q._neg THEN -(_q._q + CASE WHEN (_q._r * 2) >= _q._d THEN 1 ELSE 0 END) ELSE (_q._q + CASE WHEN (_q._r * 2) >= _q._d THEN 1 ELSE 0 END) END)\{scale_down} FROM (SELECT _nd._neg AS _neg, _nd._d AS _d, DIV(_nd._n, _nd._d) AS _q, MOD(_nd._n, _nd._d) AS _r) AS _q) END FROM (SELECT _raw._num AS _num, _raw._den AS _den, ((_raw._num < 0) <> (_raw._den < 0)) AS _neg, (ABS(_raw._num)\{scale_up}) AS _n, ABS(_raw._den) AS _d FROM (SELECT (\{l_sql})::numeric AS _num, (\{r_sql})::numeric AS _den) AS _raw) AS _nd)"
  } else {
    "(SELECT CASE WHEN _nd._den IS NULL OR _nd._den = 0 OR _nd._num IS NULL THEN NULL::numeric ELSE (SELECT (CASE WHEN _q._neg THEN -(_q._q + CASE WHEN (_q._r * 2) >= _q._d THEN 1 ELSE 0 END) ELSE (_q._q + CASE WHEN (_q._r * 2) >= _q._d THEN 1 ELSE 0 END) END) * ('1e-' || _q._s)::numeric FROM (SELECT _nd._neg AS _neg, _nd._d AS _d, _nd._s AS _s, DIV(_nd._n, _nd._d) AS _q, MOD(_nd._n, _nd._d) AS _r) AS _q) END FROM (SELECT _raw._num AS _num, _raw._den AS _den, _raw._s AS _s, ((_raw._num < 0) <> (_raw._den < 0)) AS _neg, (ABS(_raw._num) * ('1e' || _raw._s)::numeric) AS _n, ABS(_raw._den) AS _d FROM (SELECT _base._num AS _num, _base._den AS _den, GREATEST(COALESCE(scale(_base._num), 0), COALESCE(scale(_base._den), 0), 24) AS _s FROM (SELECT (\{l_sql})::numeric AS _num, (\{r_sql})::numeric AS _den) AS _base) AS _raw) AS _nd)"
  }
}

///|
/// Builds the topological symbol-substitution map for an entity's `SameRowScalar` derived
/// columns so every derived expression expands to a pure base-column SQL expression with
/// zero cyclic or stale-column references and declared `NUMERIC(p, s)` scale parity (D-05.4).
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
      Some(@ontology.DerivedDef::SameRowScalar(expr~)) =>
        match col_types.get(cr) {
          Some(@ontology.ColumnValueType::Decimal(precision~, scale~)) => {
            let sql_expr = compile_expr_sql(
              expr,
              table_alias~,
              col_types~,
              subst_map~,
              target_div_scale=Some(scale),
            )
            subst_map[cr.col] = "CAST((\{sql_expr}) AS NUMERIC(\{precision}, \{scale}))"
          }
          _ => {
            let sql_expr = compile_expr_sql(
              expr,
              table_alias~,
              col_types~,
              subst_map~,
            )
            subst_map[cr.col] = "(\{sql_expr})"
          }
        }
      _ => ()
    }
  }
  subst_map
}

///|
/// Exhaustively collects all `ColRef` (root/entity) and `(join_alias, col)` references inside an
/// `Expr` for policy-aware `Expr::VisibleOr` guard generation (`DEF-C40-02`, zero wildcards `N-14`).
fn collect_visible_or_refs(
  expr : @ontology.Expr,
  out_cols : Array[@ontology.ColRef],
  out_joins : Array[(String, String)],
) -> Unit {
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
    | @ontology.Expr::NowMs => ()
    @ontology.Expr::TargetCol(entity~, col~)
    | @ontology.Expr::CauseCol(entity~, col~) =>
      out_cols.push(@ontology.ColRef::new(entity, col))
    @ontology.Expr::JoinCol(join_alias~, col~) =>
      out_joins.push((join_alias, col))
    @ontology.Expr::EntityCol(entity~, row_id_expr~, col~) => {
      out_cols.push(@ontology.ColRef::new(entity, col))
      collect_visible_or_refs(row_id_expr, out_cols, out_joins)
    }
    @ontology.Expr::Unary(_, inner) =>
      collect_visible_or_refs(inner, out_cols, out_joins)
    @ontology.Expr::Binary(_, lhs, rhs) => {
      collect_visible_or_refs(lhs, out_cols, out_joins)
      collect_visible_or_refs(rhs, out_cols, out_joins)
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      collect_visible_or_refs(cond, out_cols, out_joins)
      collect_visible_or_refs(then_expr, out_cols, out_joins)
      collect_visible_or_refs(else_expr, out_cols, out_joins)
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      collect_visible_or_refs(col_expr, out_cols, out_joins)
      collect_visible_or_refs(fallback, out_cols, out_joins)
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
      collect_visible_or_refs(lhs, out_cols, out_joins)
      collect_visible_or_refs(rhs, out_cols, out_joins)
    }
    @ontology.Expr::JsonObject(fields~) =>
      for kv in fields {
        collect_visible_or_refs(kv.1, out_cols, out_joins)
      }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) =>
      collect_visible_or_refs(expr, out_cols, out_joins)
    @ontology.Expr::StartsWith(expr~, prefix~) => {
      collect_visible_or_refs(expr, out_cols, out_joins)
      collect_visible_or_refs(prefix, out_cols, out_joins)
    }
  }
}

///|
fn format_jsonb_build_value_sql(
  val_expr : @ontology.Expr,
  compiled_sql : String,
) -> String {
  match val_expr {
    @ontology.Expr::LitNull => "NULL::jsonb"
    @ontology.Expr::LitString(_) => "(\{compiled_sql})::text"
    _ => "(\{compiled_sql})"
  }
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
  target_div_scale~ : Int32? = None,
  visible_or_conds~ : Map[@ontology.ColRef, String] = Map([]),
  join_visible_or_conds~ : Map[(String, String), String] = Map([]),
) -> String {
  match expr {
    @ontology.Expr::LitInt(n) => "'\{n}'::bigint"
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
    @ontology.Expr::JoinCol(join_alias~, col~) =>
      "\{quote_pg_ident(join_alias)}.\{quote_pg_ident(col)}"
    @ontology.Expr::EntityCol(entity~, row_id_expr~, col~) => {
      let id_sql = compile_expr_sql(
        row_id_expr,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
        visible_or_conds~,
        join_visible_or_conds~,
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
    @ontology.Expr::TargetVersion => qual_col(table_alias, "_version")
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
      let inner_div_scale = match op {
        @ontology.UnaryOp::Neg | @ontology.UnaryOp::Abs => target_div_scale
        _ => None
      }
      let s = compile_expr_sql(
        inner,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
        target_div_scale=inner_div_scale,
        visible_or_conds~,
        join_visible_or_conds~,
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
      let child_div_scale = match op {
        @ontology.BinaryOp::Coalesce => target_div_scale
        _ => None
      }
      let l = compile_expr_sql(
        lhs,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
        target_div_scale=child_div_scale,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let r = compile_expr_sql(
        rhs,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
        target_div_scale=child_div_scale,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      match op {
        @ontology.BinaryOp::Add =>
          if expr_is_text(lhs, col_types, param_slots) ||
            expr_is_text(rhs, col_types, param_slots) {
            "((\{l})::text || (\{r})::text)"
          } else {
            "((\{l}) + (\{r}))"
          }
        @ontology.BinaryOp::Sub => "((\{l}) - (\{r}))"
        @ontology.BinaryOp::Mul => "((\{l}) * (\{r}))"
        @ontology.BinaryOp::Div =>
          if expr_is_decimal(lhs, col_types, param_slots) ||
            expr_is_decimal(rhs, col_types, param_slots) {
            let div_sc = match target_div_scale {
              Some(s) => s
              None => -1
            }
            compile_decimal_binary_div_sql(l, r, 0, 0, div_sc)
          } else {
            "((\{l}) / NULLIF((\{r}), 0))"
          }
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
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let t = compile_expr_sql(
        then_expr,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
        target_div_scale~,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let e = compile_expr_sql(
        else_expr,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
        target_div_scale~,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      "(CASE WHEN (\{c}) THEN (\{t}) ELSE (\{e}) END)"
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      // Policy-aware evaluation (`D-09.2` Q2, `DEF-C40-02`): unauthorized branches on BOTH root
      // and joined aliases ALWAYS evaluate to `fallback` even when the underlying column is
      // non-NULL (never degrades to `COALESCE` or unguarded raw column output).
      let c = compile_expr_sql(
        col_expr,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
        target_div_scale~,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let f = compile_expr_sql(
        fallback,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
        target_div_scale~,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let ref_cols : Array[@ontology.ColRef] = []
      let ref_joins : Array[(String, String)] = []
      collect_visible_or_refs(col_expr, ref_cols, ref_joins)
      // `DEF-C41-01` Structural Fail-Closed: any column reference missing from
      // `visible_or_conds` / `join_visible_or_conds` is treated as UNAUTHORIZED (`forced_false`)
      // and evaluates to `fallback` (NEVER silently degrades to raw bare column output!).
      if ref_cols.length() == 0 && ref_joins.length() == 0 {
        "(\{c})"
      } else {
        let conds : Array[String] = []
        let mut forced_false = false
        for cr in ref_cols {
          match visible_or_conds.get(cr) {
            Some("TRUE") => ()
            Some("FALSE") | None => forced_false = true
            Some(cond_sql) => conds.push("(\{cond_sql})")
          }
        }
        for jr in ref_joins {
          // For a joined alias column, require both the joined row's existence AND column policy
          conds.push("(\{quote_pg_ident(jr.0)}.\"id\" IS NOT NULL)")
          match join_visible_or_conds.get(jr) {
            Some("TRUE") => ()
            Some("FALSE") | None => forced_false = true
            Some(cond_sql) => conds.push("(\{cond_sql})")
          }
        }
        if forced_false {
          "(\{f})"
        } else if conds.length() == 0 {
          "(\{c})"
        } else {
          let cbuf = StringBuilder()
          for i = 0; i < conds.length(); i = i + 1 {
            if i > 0 {
              cbuf.write_string(" AND ")
            }
            cbuf.write_string(conds[i])
          }
          "(CASE WHEN (\{cbuf.to_string()}) IS TRUE THEN (\{c}) ELSE (\{f}) END)"
        }
      }
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, rounding~, out_scale~) => {
      let l = compile_expr_sql(
        lhs,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let r = compile_expr_sql(
        rhs,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      compile_expr_round_div_sql(l, r, rounding, out_scale)
    }
    @ontology.Expr::JsonObject(fields~) =>
      if fields.length() == 0 {
        "'{}'::jsonb"
      } else {
        let buf = StringBuilder()
        buf.write_string("jsonb_build_object(")
        for i = 0; i < fields.length(); i = i + 1 {
          if i > 0 {
            buf.write_string(", ")
          }
          let (k, val_expr) = fields[i]
          let v_sql = compile_expr_sql(
            val_expr,
            table_alias~,
            col_types~,
            subst_map~,
            param_slots~,
            visible_or_conds~,
            join_visible_or_conds~,
          )
          buf.write_string(quote_pg_literal(k))
          buf.write_string("::text, ")
          buf.write_string(format_jsonb_build_value_sql(val_expr, v_sql))
        }
        buf.write_string(")")
        buf.to_string()
      }
    @ontology.Expr::InParam(expr=inner, param~) => {
      let e = compile_expr_sql(
        inner,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let slot = param_slots.get(param).unwrap_or("NULL::text[]")
      "((\{e}) = ANY(\{slot}))"
    }
    @ontology.Expr::NotInParam(expr=inner, param~) => {
      let e = compile_expr_sql(
        inner,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let slot = param_slots.get(param).unwrap_or("NULL::text[]")
      "((\{e}) <> ALL(\{slot}))"
    }
    @ontology.Expr::StartsWith(expr=inner, prefix~) => {
      let e = compile_expr_sql(
        inner,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      let p = compile_expr_sql(
        prefix,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
        visible_or_conds~,
        join_visible_or_conds~,
      )
      "starts_with((\{e})::text, (\{p})::text)"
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
        @ontology.BinaryOp::Div =>
          if expr_is_decimal(l, col_types, Map([])) ||
            expr_is_decimal(r, col_types, Map([])) {
            let m = if sl > sr { sl } else { sr }
            if m > 24 {
              m
            } else {
              24
            }
          } else {
            0
          }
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
    @ontology.Expr::RoundDiv(out_scale~, ..) =>
      if out_scale < 0 {
        0
      } else {
        out_scale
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

///|
/// Compiles PostgreSQL 18 `0-ULP` five-mode signed integer-scaled `DIV/MOD` exact
/// rounding division for `Expr::RoundDiv(lhs~, rhs~, rounding~, out_scale~)` (`F-05`, `D-05.3`).
/// Uses `GREATEST(scale(a), 0)` integer scaling + `* '1e-<out_scale>'::numeric` to completely
/// avoid PG `select_div_scale = 16` truncation; returns `NULL::numeric` when `rhs = 0` or either
/// operand is `NULL`.
pub fn compile_expr_round_div_sql(
  l_sql : String,
  r_sql : String,
  rounding : @ontology.RoundingMode,
  out_scale : Int32,
) -> String {
  let s = if out_scale < 0 { 0 } else { out_scale }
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
  let scale_mul = if s > 0 { " * '1e-\{s}'::numeric" } else { "" }
  "(SELECT CASE WHEN _raw._a IS NULL OR _raw._b IS NULL OR _raw._b = 0 THEN NULL::numeric ELSE (SELECT (CASE WHEN _q._neg THEN -(\{neg_mag}) ELSE (\{pos_mag}) END)\{scale_mul} FROM (SELECT _nd._neg AS _neg, _nd._d AS _d, DIV(_nd._n, _nd._d) AS _q, MOD(_nd._n, _nd._d) AS _r FROM (SELECT ((_sc._a < 0) <> (_sc._b < 0)) AS _neg, TRUNC(ABS(_sc._a) * ('1' || repeat('0', _sc._e_num))::numeric) AS _n, TRUNC(ABS(_sc._b) * ('1' || repeat('0', _sc._e_num - \{s}))::numeric) AS _d FROM (SELECT _raw._a AS _a, _raw._b AS _b, GREATEST(GREATEST(scale(_raw._a), 0), \{s} + GREATEST(scale(_raw._b), 0)) AS _e_num) AS _sc) AS _nd) AS _q) END FROM (SELECT (\{l_sql})::numeric AS _a, (\{r_sql})::numeric AS _b) AS _raw)"
}
