///|
fn expr_uses_target_pk(expr : @ontology.Expr) -> Bool {
  match expr {
    @ontology.Expr::TargetPk => true
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      expr_uses_target_pk(row_id_expr)
    @ontology.Expr::Unary(_, inner) => expr_uses_target_pk(inner)
    @ontology.Expr::Binary(_, lhs, rhs) =>
      expr_uses_target_pk(lhs) || expr_uses_target_pk(rhs)
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      expr_uses_target_pk(cond) ||
      expr_uses_target_pk(then_expr) ||
      expr_uses_target_pk(else_expr)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_uses_target_pk(col_expr) || expr_uses_target_pk(fallback)
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      expr_uses_target_pk(lhs) || expr_uses_target_pk(rhs)
    @ontology.Expr::JsonObject(fields~) => {
      for kv in fields {
        if expr_uses_target_pk(kv.1) {
          return true
        }
      }
      false
    }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) => expr_uses_target_pk(expr)
    @ontology.Expr::StartsWith(expr~, prefix~) =>
      expr_uses_target_pk(expr) || expr_uses_target_pk(prefix)
    _ => false
  }
}

///|
fn check_round_div_scale(out_scale : Int32) -> String? {
  if out_scale < 0 || out_scale > 18 {
    Some("Expr::RoundDiv out_scale (\{out_scale}) must be in [0, 18]")
  } else {
    None
  }
}

///|
fn check_json_object_keys(
  fields : ReadOnlyArray[(String, @ontology.Expr)],
) -> String? {
  let seen : Map[String, Bool] = Map([])
  for kv in fields {
    let k = kv.0
    if @text.has_half_pair(k) {
      return Some("Expr::JsonObject key contains lone UTF-16 surrogate")
    }
    if seen.contains(k) {
      return Some("Expr::JsonObject contains duplicate key '\{k}'")
    }
    seen[k] = true
  }
  None
}

///|
/// Statically infers the `@ontology.ColumnValueType` of a closed `Expr` when determinable,
/// used to validate `InParam`/`NotInParam`/`StartsWith` operand compatibility (`F-03`).
fn infer_static_expr_type_in_plan(
  ctx : CompileCtx,
  expr : @ontology.Expr,
  param_types : Map[String, @ontology.ColumnValueType],
  join_entities : Map[String, String],
) -> @ontology.ColumnValueType? {
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::NowMs
    | @ontology.Expr::TargetVersion => Some(@ontology.ColumnValueType::Int64)
    @ontology.Expr::LitDecimal(scale~, ..) =>
      Some(@ontology.ColumnValueType::Decimal(precision=38, scale~))
    @ontology.Expr::LitString(_)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::CausePk
    | @ontology.Expr::CallerId => Some(@ontology.ColumnValueType::Text)
    @ontology.Expr::LitBool(_)
    | @ontology.Expr::InParam(..)
    | @ontology.Expr::NotInParam(..)
    | @ontology.Expr::StartsWith(..) => Some(@ontology.ColumnValueType::Bool)
    @ontology.Expr::LitNull | @ontology.Expr::ArgField(_) => None
    @ontology.Expr::Param(name) => param_types.get(name)
    @ontology.Expr::TargetCol(entity~, col~)
    | @ontology.Expr::CauseCol(entity~, col~)
    | @ontology.Expr::EntityCol(entity~, col~, ..) =>
      if col == "id" {
        Some(@ontology.ColumnValueType::Text)
      } else if col == "_version" {
        Some(@ontology.ColumnValueType::Int64)
      } else {
        match ctx.columns.get(@ontology.ColRef::new(entity, col)) {
          Some(c) => Some(c.value_type)
          None => None
        }
      }
    @ontology.Expr::JoinCol(join_alias~, col~) =>
      if col == "id" {
        Some(@ontology.ColumnValueType::Text)
      } else if col == "_version" {
        Some(@ontology.ColumnValueType::Int64)
      } else {
        match join_entities.get(join_alias) {
          Some(ent) =>
            match ctx.columns.get(@ontology.ColRef::new(ent, col)) {
              Some(c) => Some(c.value_type)
              None => None
            }
          None => None
        }
      }
    @ontology.Expr::Unary(op, inner) =>
      match op {
        @ontology.UnaryOp::Not
        | @ontology.UnaryOp::IsNull
        | @ontology.UnaryOp::IsNotNull => Some(@ontology.ColumnValueType::Bool)
        @ontology.UnaryOp::Substring(..) =>
          Some(@ontology.ColumnValueType::Text)
        @ontology.UnaryOp::Neg | @ontology.UnaryOp::Abs =>
          infer_static_expr_type_in_plan(ctx, inner, param_types, join_entities)
      }
    @ontology.Expr::Binary(op, l, r) =>
      match op {
        @ontology.BinaryOp::Eq
        | @ontology.BinaryOp::Neq
        | @ontology.BinaryOp::Lt
        | @ontology.BinaryOp::Lte
        | @ontology.BinaryOp::Gt
        | @ontology.BinaryOp::Gte
        | @ontology.BinaryOp::And
        | @ontology.BinaryOp::Or => Some(@ontology.ColumnValueType::Bool)
        @ontology.BinaryOp::Add
        | @ontology.BinaryOp::Sub
        | @ontology.BinaryOp::Mul
        | @ontology.BinaryOp::Div
        | @ontology.BinaryOp::Mod
        | @ontology.BinaryOp::Min
        | @ontology.BinaryOp::Max
        | @ontology.BinaryOp::Coalesce => {
          let lt = infer_static_expr_type_in_plan(
            ctx, l, param_types, join_entities,
          )
          let rt = infer_static_expr_type_in_plan(
            ctx, r, param_types, join_entities,
          )
          match (lt, rt) {
            (Some(@ontology.ColumnValueType::Text), _)
            | (_, Some(@ontology.ColumnValueType::Text)) if op ==
              @ontology.BinaryOp::Add => Some(@ontology.ColumnValueType::Text)
            (Some(@ontology.ColumnValueType::Decimal(..) as d), _)
            | (_, Some(@ontology.ColumnValueType::Decimal(..) as d)) => Some(d)
            (Some(t), _) => Some(t)
            (None, Some(t)) => Some(t)
            (None, None) => None
          }
        }
      }
    @ontology.Expr::IfElse(then_expr~, else_expr~, ..) =>
      match
        infer_static_expr_type_in_plan(
          ctx, then_expr, param_types, join_entities,
        ) {
        Some(t) => Some(t)
        None =>
          infer_static_expr_type_in_plan(
            ctx, else_expr, param_types, join_entities,
          )
      }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      match
        infer_static_expr_type_in_plan(
          ctx, col_expr, param_types, join_entities,
        ) {
        Some(t) => Some(t)
        None =>
          infer_static_expr_type_in_plan(
            ctx, fallback, param_types, join_entities,
          )
      }
    @ontology.Expr::RoundDiv(out_scale~, ..) =>
      Some(@ontology.ColumnValueType::Decimal(precision=38, scale=out_scale))
    @ontology.Expr::JsonObject(..) => Some(@ontology.ColumnValueType::Json)
  }
}

///|
#derive(Eq)
priv enum OrderTypeFamily {
  Numeric
  Text
  Bool
}

///|
fn order_family_name(fam : OrderTypeFamily) -> String {
  match fam {
    OrderTypeFamily::Numeric => "Numeric"
    OrderTypeFamily::Text => "Text"
    OrderTypeFamily::Bool => "Bool"
  }
}

///|
fn column_value_type_to_order_family(
  ty : @ontology.ColumnValueType,
) -> OrderTypeFamily? {
  match ty {
    @ontology.ColumnValueType::Int64
    | @ontology.ColumnValueType::TimestampMs
    | @ontology.ColumnValueType::Decimal(..) => Some(OrderTypeFamily::Numeric)
    @ontology.ColumnValueType::Text => Some(OrderTypeFamily::Text)
    @ontology.ColumnValueType::Bool => Some(OrderTypeFamily::Bool)
    @ontology.ColumnValueType::Bytes
    | @ontology.ColumnValueType::Json
    | @ontology.ColumnValueType::Vector(..)
    | @ontology.ColumnValueType::TextArray
    | @ontology.ColumnValueType::IntArray => None
  }
}

///|
fn check_order_branch_family_match(
  decl_name : String,
  op_label : String,
  a : OrderTypeFamily?,
  b : OrderTypeFamily?,
) -> OrderTypeFamily? raise PlanError {
  match (a, b) {
    (Some(fa), Some(fb)) =>
      if fa == fb {
        Some(fa)
      } else {
        raise PlanError::CompileNeedsOrder(
          decls=ReadOnlyArray::from_array([decl_name]),
          reason="unsortable_or_heterogeneous_order_spec: \{op_label} mixes \{order_family_name(fa)} and \{order_family_name(fb)}",
        )
      }
    (Some(fa), None) => Some(fa)
    (None, Some(fb)) => Some(fb)
    (None, None) => None
  }
}

///|
/// Infers the strict `OrderTypeFamily` of an `OrderSpec::ArgOrder` expression, rejecting
/// unsortable types (`Bytes`, `Json`, `Vector`, `TextArray`, `IntArray`, `JsonObject`) and
/// heterogeneous branch families across `IfElse`, `Coalesce`, `Min`, `Max`, and `VisibleOr`.
fn infer_strict_order_expr_family(
  ctx : CompileCtx,
  expr : @ontology.Expr,
  param_types : Map[String, @ontology.ColumnValueType],
  decl_name : String,
) -> OrderTypeFamily? raise PlanError {
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::NowMs
    | @ontology.Expr::TargetVersion
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::RoundDiv(..) => Some(OrderTypeFamily::Numeric)
    @ontology.Expr::LitString(_)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::CausePk
    | @ontology.Expr::CallerId => Some(OrderTypeFamily::Text)
    @ontology.Expr::LitBool(_)
    | @ontology.Expr::InParam(..)
    | @ontology.Expr::NotInParam(..)
    | @ontology.Expr::StartsWith(..) => Some(OrderTypeFamily::Bool)
    @ontology.Expr::LitNull | @ontology.Expr::ArgField(_) => None
    @ontology.Expr::Param(name) =>
      match param_types.get(name) {
        Some(ty) =>
          match column_value_type_to_order_family(ty) {
            Some(fam) => Some(fam)
            None =>
              raise PlanError::CompileNeedsOrder(
                decls=ReadOnlyArray::from_array([decl_name]),
                reason="unsortable_or_heterogeneous_order_spec: parameter '\{name}' has unsortable type",
              )
          }
        None => None
      }
    @ontology.Expr::TargetCol(entity~, col~)
    | @ontology.Expr::CauseCol(entity~, col~)
    | @ontology.Expr::EntityCol(entity~, col~, ..) =>
      if col == "id" {
        Some(OrderTypeFamily::Text)
      } else if col == "_version" {
        Some(OrderTypeFamily::Numeric)
      } else {
        match ctx.columns.get(@ontology.ColRef::new(entity, col)) {
          Some(c) =>
            match column_value_type_to_order_family(c.value_type) {
              Some(fam) => Some(fam)
              None =>
                raise PlanError::CompileNeedsOrder(
                  decls=ReadOnlyArray::from_array([decl_name]),
                  reason="unsortable_or_heterogeneous_order_spec: column '\{entity}.\{col}' has unsortable type",
                )
            }
          None => None
        }
      }
    @ontology.Expr::JoinCol(..) => None
    @ontology.Expr::JsonObject(..) =>
      raise PlanError::CompileNeedsOrder(
        decls=ReadOnlyArray::from_array([decl_name]),
        reason="unsortable_or_heterogeneous_order_spec: Expr::JsonObject is not sortable",
      )
    @ontology.Expr::Unary(op, inner) =>
      match op {
        @ontology.UnaryOp::Not
        | @ontology.UnaryOp::IsNull
        | @ontology.UnaryOp::IsNotNull => Some(OrderTypeFamily::Bool)
        @ontology.UnaryOp::Substring(..) => Some(OrderTypeFamily::Text)
        @ontology.UnaryOp::Neg | @ontology.UnaryOp::Abs => {
          let inner_fam = infer_strict_order_expr_family(
            ctx, inner, param_types, decl_name,
          )
          match inner_fam {
            None | Some(OrderTypeFamily::Numeric) =>
              Some(OrderTypeFamily::Numeric)
            Some(other) =>
              raise PlanError::CompileNeedsOrder(
                decls=ReadOnlyArray::from_array([decl_name]),
                reason="unsortable_or_heterogeneous_order_spec: numeric unary op on \{order_family_name(other)}",
              )
          }
        }
      }
    @ontology.Expr::Binary(op, l, r) =>
      match op {
        @ontology.BinaryOp::Eq
        | @ontology.BinaryOp::Neq
        | @ontology.BinaryOp::Lt
        | @ontology.BinaryOp::Lte
        | @ontology.BinaryOp::Gt
        | @ontology.BinaryOp::Gte
        | @ontology.BinaryOp::And
        | @ontology.BinaryOp::Or => Some(OrderTypeFamily::Bool)
        @ontology.BinaryOp::Sub
        | @ontology.BinaryOp::Mul
        | @ontology.BinaryOp::Div
        | @ontology.BinaryOp::Mod => {
          let lf = infer_strict_order_expr_family(
            ctx, l, param_types, decl_name,
          )
          let rf = infer_strict_order_expr_family(
            ctx, r, param_types, decl_name,
          )
          match (lf, rf) {
            (Some(OrderTypeFamily::Text), _)
            | (_, Some(OrderTypeFamily::Text))
            | (Some(OrderTypeFamily::Bool), _)
            | (_, Some(OrderTypeFamily::Bool)) =>
              raise PlanError::CompileNeedsOrder(
                decls=ReadOnlyArray::from_array([decl_name]),
                reason="unsortable_or_heterogeneous_order_spec: non-numeric operand in arithmetic op",
              )
            _ => Some(OrderTypeFamily::Numeric)
          }
        }
        @ontology.BinaryOp::Add => {
          let lf = infer_strict_order_expr_family(
            ctx, l, param_types, decl_name,
          )
          let rf = infer_strict_order_expr_family(
            ctx, r, param_types, decl_name,
          )
          match (lf, rf) {
            (Some(OrderTypeFamily::Bool), _)
            | (_, Some(OrderTypeFamily::Bool)) =>
              raise PlanError::CompileNeedsOrder(
                decls=ReadOnlyArray::from_array([decl_name]),
                reason="unsortable_or_heterogeneous_order_spec: Bool operand in BinaryOp::Add",
              )
            (Some(OrderTypeFamily::Text), _)
            | (_, Some(OrderTypeFamily::Text)) => Some(OrderTypeFamily::Text)
            (Some(OrderTypeFamily::Numeric), _)
            | (_, Some(OrderTypeFamily::Numeric)) =>
              Some(OrderTypeFamily::Numeric)
            (None, None) => None
          }
        }
        @ontology.BinaryOp::Min => {
          let lf = infer_strict_order_expr_family(
            ctx, l, param_types, decl_name,
          )
          let rf = infer_strict_order_expr_family(
            ctx, r, param_types, decl_name,
          )
          check_order_branch_family_match(decl_name, "BinaryOp::Min", lf, rf)
        }
        @ontology.BinaryOp::Max => {
          let lf = infer_strict_order_expr_family(
            ctx, l, param_types, decl_name,
          )
          let rf = infer_strict_order_expr_family(
            ctx, r, param_types, decl_name,
          )
          check_order_branch_family_match(decl_name, "BinaryOp::Max", lf, rf)
        }
        @ontology.BinaryOp::Coalesce => {
          let lf = infer_strict_order_expr_family(
            ctx, l, param_types, decl_name,
          )
          let rf = infer_strict_order_expr_family(
            ctx, r, param_types, decl_name,
          )
          check_order_branch_family_match(
            decl_name, "BinaryOp::Coalesce", lf, rf,
          )
        }
      }
    @ontology.Expr::IfElse(then_expr~, else_expr~, ..) => {
      let tf = infer_strict_order_expr_family(
        ctx, then_expr, param_types, decl_name,
      )
      let ef = infer_strict_order_expr_family(
        ctx, else_expr, param_types, decl_name,
      )
      check_order_branch_family_match(decl_name, "Expr::IfElse", tf, ef)
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      let cf = infer_strict_order_expr_family(
        ctx, col_expr, param_types, decl_name,
      )
      let ff = infer_strict_order_expr_family(
        ctx, fallback, param_types, decl_name,
      )
      check_order_branch_family_match(decl_name, "Expr::VisibleOr", cf, ff)
    }
  }
}

///|
fn infer_order_spec_family(
  ctx : CompileCtx,
  order : @ontology.OrderSpec,
  target_ent : String,
  cause_ent : String,
  decl_name : String,
  param_types : Map[String, @ontology.ColumnValueType],
) -> OrderTypeFamily? raise PlanError {
  match order {
    @ontology.OrderSpec::ConstOrder(_) => Some(OrderTypeFamily::Numeric)
    @ontology.OrderSpec::TargetColOrder(col~) =>
      if col == "id" {
        Some(OrderTypeFamily::Text)
      } else if col == "_version" {
        Some(OrderTypeFamily::Numeric)
      } else {
        match ctx.columns.get(@ontology.ColRef::new(target_ent, col)) {
          Some(c) =>
            match column_value_type_to_order_family(c.value_type) {
              Some(fam) => Some(fam)
              None =>
                raise PlanError::CompileNeedsOrder(
                  decls=ReadOnlyArray::from_array([decl_name]),
                  reason="unsortable_or_heterogeneous_order_spec: TargetColOrder '\{target_ent}.\{col}' has unsortable type",
                )
            }
          None => None
        }
      }
    @ontology.OrderSpec::CauseColOrder(col~) =>
      if col == "id" {
        Some(OrderTypeFamily::Text)
      } else if col == "_version" {
        Some(OrderTypeFamily::Numeric)
      } else {
        match ctx.columns.get(@ontology.ColRef::new(cause_ent, col)) {
          Some(c) =>
            match column_value_type_to_order_family(c.value_type) {
              Some(fam) => Some(fam)
              None =>
                raise PlanError::CompileNeedsOrder(
                  decls=ReadOnlyArray::from_array([decl_name]),
                  reason="unsortable_or_heterogeneous_order_spec: CauseColOrder '\{cause_ent}.\{col}' has unsortable type",
                )
            }
          None => None
        }
      }
    @ontology.OrderSpec::ArgOrder(expr~) =>
      infer_strict_order_expr_family(ctx, expr, param_types, decl_name)
  }
}

///|
fn check_and_record_entity_order_family(
  ctx : CompileCtx,
  entity_order_family : Map[String, (OrderTypeFamily, String)],
  target_ent : String,
  cause_ent : String,
  decl_name : String,
  order : @ontology.OrderSpec?,
  param_types : Map[String, @ontology.ColumnValueType],
) -> Unit raise PlanError {
  match order {
    Some(ospec) =>
      match
        infer_order_spec_family(
          ctx, ospec, target_ent, cause_ent, decl_name, param_types,
        ) {
        Some(fam) =>
          match entity_order_family.get(target_ent) {
            Some((first_fam, first_decl)) =>
              if first_fam != fam {
                raise PlanError::CompileNeedsOrder(
                  decls=ReadOnlyArray::from_array([first_decl, decl_name]),
                  reason="heterogeneous_order_spec_family_on_entity: entity '\{target_ent}' mixes \{order_family_name(first_fam)} ('\{first_decl}') and \{order_family_name(fam)} ('\{decl_name}')",
                )
              }
            None => entity_order_family[target_ent] = (fam, decl_name)
          }
        None => ()
      }
    None => ()
  }
}

///|
fn check_in_param_types(
  ctx : CompileCtx,
  op_name : String,
  scalar_expr : @ontology.Expr,
  param_name : String,
  param_types : Map[String, @ontology.ColumnValueType],
  join_entities : Map[String, String],
) -> String? {
  match param_types.get(param_name) {
    None => Some("\{op_name} references undeclared parameter '\{param_name}'")
    Some(@ontology.ColumnValueType::TextArray) =>
      match
        infer_static_expr_type_in_plan(
          ctx, scalar_expr, param_types, join_entities,
        ) {
        None | Some(@ontology.ColumnValueType::Text) => None
        Some(_) =>
          Some(
            "\{op_name} with TextArray parameter '\{param_name}' requires a Text scalar expression",
          )
      }
    Some(@ontology.ColumnValueType::IntArray) =>
      match
        infer_static_expr_type_in_plan(
          ctx, scalar_expr, param_types, join_entities,
        ) {
        None
        | Some(@ontology.ColumnValueType::Int64)
        | Some(@ontology.ColumnValueType::TimestampMs) => None
        Some(_) =>
          Some(
            "\{op_name} with IntArray parameter '\{param_name}' requires an Int64/TimestampMs scalar expression",
          )
      }
    Some(_) =>
      Some(
        "\{op_name} parameter '\{param_name}' must be declared as TextArray or IntArray",
      )
  }
}

///|
fn check_starts_with_types(
  ctx : CompileCtx,
  expr : @ontology.Expr,
  prefix : @ontology.Expr,
  param_types : Map[String, @ontology.ColumnValueType],
  join_entities : Map[String, String],
) -> String? {
  match infer_static_expr_type_in_plan(ctx, expr, param_types, join_entities) {
    None | Some(@ontology.ColumnValueType::Text) => ()
    Some(_) => return Some("Expr::StartsWith target expression must be Text")
  }
  match
    infer_static_expr_type_in_plan(ctx, prefix, param_types, join_entities) {
    None | Some(@ontology.ColumnValueType::Text) => None
    Some(_) => Some("Expr::StartsWith prefix expression must be Text")
  }
}

///|
fn is_array_param_type(ty : @ontology.ColumnValueType) -> Bool {
  match ty {
    @ontology.ColumnValueType::TextArray
    | @ontology.ColumnValueType::IntArray => true
    _ => false
  }
}

///|
fn is_reserved_system_column_name(name : String) -> Bool {
  name == "id" ||
  name == "_version" ||
  name == "_erased" ||
  name == "_kp_multiplicity" ||
  name.has_prefix("_timer_") ||
  name.has_prefix("_ep_fence_") ||
  name.has_prefix("_acc_")
}

///|
fn is_partial_unique_scalar_col_type(ty : @ontology.ColumnValueType) -> Bool {
  match ty {
    @ontology.ColumnValueType::Text
    | @ontology.ColumnValueType::Int64
    | @ontology.ColumnValueType::Bool
    | @ontology.ColumnValueType::Decimal(..)
    | @ontology.ColumnValueType::Bytes
    | @ontology.ColumnValueType::TimestampMs => true
    @ontology.ColumnValueType::Json
    | @ontology.ColumnValueType::Vector(..)
    | @ontology.ColumnValueType::TextArray
    | @ontology.ColumnValueType::IntArray => false
  }
}

///|
/// Validates `UniqueConstraint::PartialUnique.where_expr` (`F-01`, `D-05.1`):
/// allows only pure same-entity non-derived scalar non-Secret columns and pure
/// scalar literals/operators; forbids cross-row/query/runtime/policy/subquery ASTs.
fn validate_partial_unique_where_expr(
  ctx : CompileCtx,
  ent_name : String,
  uq_name : String,
  expr : @ontology.Expr,
) -> Unit raise PlanError {
  let ctx_label = "partial_unique:\{ent_name}.\{uq_name}"
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::TargetPk => ()
    @ontology.Expr::TargetCol(entity~, col~) => {
      if entity != ent_name {
        raise PlanError::InvalidCauseTrigger(
          decl=ctx_label,
          reason="PartialUnique where_expr TargetCol entity '\{entity}' does not match entity '\{ent_name}'",
        )
      }
      if col != "id" {
        match ctx.columns.get(@ontology.ColRef::new(entity, col)) {
          None =>
            raise PlanError::UnknownColumn(entity~, col~, context=ctx_label)
          Some(cdecl) => {
            if cdecl.role == @ontology.ColumnRoleKind::Derived {
              raise PlanError::InvalidCauseTrigger(
                decl=ctx_label,
                reason="PartialUnique where_expr cannot reference derived column '\{entity}.\{col}'",
              )
            }
            match cdecl.sensitivity {
              @ontology.FieldSensitivity::Secret
              | @ontology.FieldSensitivity::SecretPersonal(..) =>
                raise PlanError::SecretColumnProjectionForbidden(
                  context=ctx_label,
                  entity~,
                  col~,
                )
              @ontology.FieldSensitivity::Personal(subject_entity~, ..) =>
                raise PlanError::InvalidPersonalSubjectPath(
                  entity~,
                  col~,
                  subject_entity~,
                  reason="PartialUnique '\{uq_name}' where_expr cannot reference Personal column '\{entity}.\{col}' because subject erasure anonymization could pull excluded rows into the partial unique index and trigger PG 23505 (R3-C-03)",
                )
              @ontology.FieldSensitivity::Public => ()
            }
            if !is_partial_unique_scalar_col_type(cdecl.value_type) {
              raise PlanError::InvalidCauseTrigger(
                decl=ctx_label,
                reason="PartialUnique where_expr column '\{entity}.\{col}' must be a scalar column type",
              )
            }
          }
        }
      }
    }
    @ontology.Expr::TargetVersion =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="PartialUnique where_expr cannot reference TargetVersion (system version column)",
      )
    @ontology.Expr::EntityCol(entity~, col~, ..) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="PartialUnique where_expr cannot reference EntityCol '\{entity}.\{col}'",
      )
    @ontology.Expr::JoinCol(join_alias~, col~) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="PartialUnique where_expr cannot reference JoinCol '\{join_alias}.\{col}'",
      )
    @ontology.Expr::Param(p) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="PartialUnique where_expr cannot reference Param '\{p}'",
      )
    @ontology.Expr::ArgField(f) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="PartialUnique where_expr cannot reference ArgField '\{f}'",
      )
    @ontology.Expr::CauseCol(entity~, col~) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="PartialUnique where_expr cannot reference CauseCol '\{entity}.\{col}'",
      )
    @ontology.Expr::CausePk =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="PartialUnique where_expr cannot reference CausePk",
      )
    @ontology.Expr::CallerId =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="PartialUnique where_expr cannot reference CallerId",
      )
    @ontology.Expr::NowMs =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="PartialUnique where_expr cannot reference NowMs",
      )
    @ontology.Expr::VisibleOr(..) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="PartialUnique where_expr cannot reference VisibleOr",
      )
    @ontology.Expr::RoundDiv(..) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="PartialUnique where_expr cannot reference RoundDiv (PostgreSQL forbids subqueries in index predicates)",
      )
    @ontology.Expr::JsonObject(..) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="PartialUnique where_expr cannot reference JsonObject (PostgreSQL requires IMMUTABLE index predicates)",
      )
    @ontology.Expr::InParam(param~, ..) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="PartialUnique where_expr cannot reference InParam '\{param}'",
      )
    @ontology.Expr::NotInParam(param~, ..) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="PartialUnique where_expr cannot reference NotInParam '\{param}'",
      )
    @ontology.Expr::StartsWith(expr=s_expr, prefix~) => {
      validate_partial_unique_where_expr(ctx, ent_name, uq_name, s_expr)
      validate_partial_unique_where_expr(ctx, ent_name, uq_name, prefix)
      match check_starts_with_types(ctx, s_expr, prefix, Map([]), Map([])) {
        Some(reason) =>
          raise PlanError::InvalidCauseTrigger(decl=ctx_label, reason~)
        None => ()
      }
    }
    @ontology.Expr::Unary(_, inner) =>
      validate_partial_unique_where_expr(ctx, ent_name, uq_name, inner)
    @ontology.Expr::Binary(_, lhs, rhs) => {
      validate_partial_unique_where_expr(ctx, ent_name, uq_name, lhs)
      validate_partial_unique_where_expr(ctx, ent_name, uq_name, rhs)
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      validate_partial_unique_where_expr(ctx, ent_name, uq_name, cond)
      validate_partial_unique_where_expr(ctx, ent_name, uq_name, then_expr)
      validate_partial_unique_where_expr(ctx, ent_name, uq_name, else_expr)
    }
  }
}

///|
fn stmt_uses_target_pk(stmt : @ontology.TransitionStmt) -> Bool {
  match stmt {
    @ontology.TransitionStmt::Skip
    | @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::Delete(_) => false
    @ontology.TransitionStmt::Patch(patches) => {
      for p in patches {
        match p.kind() {
          @ontology.FieldPatchKind::Set(expr~, ..) =>
            if expr_uses_target_pk(expr) {
              return true
            }
          @ontology.FieldPatchKind::AddDelta(delta~) =>
            if expr_uses_target_pk(delta) {
              return true
            }
          @ontology.FieldPatchKind::SetState(..) => ()
        }
      }
      false
    }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) =>
      expr_uses_target_pk(cond) ||
      stmt_uses_target_pk(then_branch) ||
      stmt_uses_target_pk(else_branch)
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) =>
      stmt_uses_target_pk(on_born) || stmt_uses_target_pk(on_existing)
  }
}

///|
fn validate_write_expr(
  ctx : CompileCtx,
  expr : @ontology.Expr,
  is_action : Bool,
  cause_ent : String,
  target_ent : String,
  decl_name : String,
  param_types~ : Map[String, @ontology.ColumnValueType] = Map([]),
  validate_params~ : Bool = true,
) -> Unit raise PlanError {
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::ArgField(_)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::TargetVersion
    | @ontology.Expr::CallerId
    | @ontology.Expr::NowMs => ()
    @ontology.Expr::Param(p) =>
      if validate_params {
        match param_types.get(p) {
          Some(ty) if is_array_param_type(ty) =>
            raise PlanError::InvalidCauseTrigger(
              decl=decl_name,
              reason="array parameter '\{p}' can only be used inside InParam or NotInParam",
            )
          _ => ()
        }
      }
    @ontology.Expr::TargetCol(entity~, col~) => {
      if entity != target_ent {
        raise PlanError::InvalidCauseTrigger(
          decl=decl_name,
          reason="TargetCol entity '\{entity}' does not match target entity '\{target_ent}'",
        )
      }
      if col != "id" &&
        col != "_version" &&
        !ctx.columns.contains(@ontology.ColRef::new(entity, col)) {
        raise PlanError::UnknownColumn(
          entity~,
          col~,
          context="TargetCol:\{decl_name}",
        )
      }
    }
    @ontology.Expr::JoinCol(join_alias~, col~) =>
      raise PlanError::InvalidCauseTrigger(
        decl=decl_name,
        reason="write expression cannot reference JoinCol '\{join_alias}.\{col}'",
      )
    @ontology.Expr::CausePk =>
      if is_action {
        raise PlanError::InvalidCauseTrigger(
          decl=decl_name,
          reason="root action cannot reference Expr::CausePk",
        )
      }
    @ontology.Expr::CauseCol(entity~, col~) =>
      if is_action {
        raise PlanError::InvalidCauseTrigger(
          decl=decl_name,
          reason="root action cannot reference Expr::CauseCol('\{entity}.\{col}')",
        )
      } else if entity != cause_ent {
        raise PlanError::InvalidCauseTrigger(
          decl=decl_name,
          reason="CauseCol entity '\{entity}' does not match cascade cause_ent '\{cause_ent}'",
        )
      } else if col != "id" &&
        col != "_version" &&
        !ctx.columns.contains(@ontology.ColRef::new(entity, col)) {
        raise PlanError::UnknownColumn(
          entity~,
          col~,
          context="CauseCol:\{decl_name}",
        )
      }
    @ontology.Expr::EntityCol(entity~, row_id_expr~, col~) => {
      if !ctx.entities.contains(entity) {
        raise PlanError::UnknownEntity(
          entity~,
          context="EntityCol:\{decl_name}",
        )
      }
      if col != "id" &&
        col != "_version" &&
        !ctx.columns.contains(@ontology.ColRef::new(entity, col)) {
        raise PlanError::UnknownColumn(
          entity~,
          col~,
          context="EntityCol:\{decl_name}",
        )
      }
      validate_write_expr(
        ctx,
        row_id_expr,
        is_action,
        cause_ent,
        target_ent,
        decl_name,
        param_types~,
        validate_params~,
      )
    }
    @ontology.Expr::Unary(_, inner) =>
      validate_write_expr(
        ctx,
        inner,
        is_action,
        cause_ent,
        target_ent,
        decl_name,
        param_types~,
        validate_params~,
      )
    @ontology.Expr::Binary(_, lhs, rhs) => {
      validate_write_expr(
        ctx,
        lhs,
        is_action,
        cause_ent,
        target_ent,
        decl_name,
        param_types~,
        validate_params~,
      )
      validate_write_expr(
        ctx,
        rhs,
        is_action,
        cause_ent,
        target_ent,
        decl_name,
        param_types~,
        validate_params~,
      )
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      validate_write_expr(
        ctx,
        cond,
        is_action,
        cause_ent,
        target_ent,
        decl_name,
        param_types~,
        validate_params~,
      )
      validate_write_expr(
        ctx,
        then_expr,
        is_action,
        cause_ent,
        target_ent,
        decl_name,
        param_types~,
        validate_params~,
      )
      validate_write_expr(
        ctx,
        else_expr,
        is_action,
        cause_ent,
        target_ent,
        decl_name,
        param_types~,
        validate_params~,
      )
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      validate_write_expr(
        ctx,
        col_expr,
        is_action,
        cause_ent,
        target_ent,
        decl_name,
        param_types~,
        validate_params~,
      )
      validate_write_expr(
        ctx,
        fallback,
        is_action,
        cause_ent,
        target_ent,
        decl_name,
        param_types~,
        validate_params~,
      )
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, out_scale~, ..) => {
      match check_round_div_scale(out_scale) {
        Some(reason) =>
          raise PlanError::InvalidCauseTrigger(decl=decl_name, reason~)
        None => ()
      }
      validate_write_expr(
        ctx,
        lhs,
        is_action,
        cause_ent,
        target_ent,
        decl_name,
        param_types~,
        validate_params~,
      )
      validate_write_expr(
        ctx,
        rhs,
        is_action,
        cause_ent,
        target_ent,
        decl_name,
        param_types~,
        validate_params~,
      )
    }
    @ontology.Expr::JsonObject(fields~) => {
      match check_json_object_keys(fields) {
        Some(reason) =>
          raise PlanError::InvalidCauseTrigger(decl=decl_name, reason~)
        None => ()
      }
      for kv in fields {
        validate_write_expr(
          ctx,
          kv.1,
          is_action,
          cause_ent,
          target_ent,
          decl_name,
          param_types~,
          validate_params~,
        )
      }
    }
    @ontology.Expr::InParam(expr=inner, param~) => {
      validate_write_expr(
        ctx,
        inner,
        is_action,
        cause_ent,
        target_ent,
        decl_name,
        param_types~,
        validate_params~,
      )
      if validate_params {
        match
          check_in_param_types(
            ctx,
            "InParam",
            inner,
            param,
            param_types,
            Map([]),
          ) {
          Some(reason) =>
            raise PlanError::InvalidCauseTrigger(decl=decl_name, reason~)
          None => ()
        }
      }
    }
    @ontology.Expr::NotInParam(expr=inner, param~) => {
      validate_write_expr(
        ctx,
        inner,
        is_action,
        cause_ent,
        target_ent,
        decl_name,
        param_types~,
        validate_params~,
      )
      if validate_params {
        match
          check_in_param_types(
            ctx,
            "NotInParam",
            inner,
            param,
            param_types,
            Map([]),
          ) {
          Some(reason) =>
            raise PlanError::InvalidCauseTrigger(decl=decl_name, reason~)
          None => ()
        }
      }
    }
    @ontology.Expr::StartsWith(expr=inner, prefix~) => {
      validate_write_expr(
        ctx,
        inner,
        is_action,
        cause_ent,
        target_ent,
        decl_name,
        param_types~,
        validate_params~,
      )
      validate_write_expr(
        ctx,
        prefix,
        is_action,
        cause_ent,
        target_ent,
        decl_name,
        param_types~,
        validate_params~,
      )
      match check_starts_with_types(ctx, inner, prefix, param_types, Map([])) {
        Some(reason) =>
          raise PlanError::InvalidCauseTrigger(decl=decl_name, reason~)
        None => ()
      }
    }
  }
}

///|
/// Validates a `GateDecl.predicate` expression after Pass 0a has registered all entities and
/// columns (`R2-A-04`): rejects unknown entities/columns, cross-entity `TargetCol`, and
/// forbidden AST nodes (`CauseCol`, `CausePk`, `JoinCol`, `Param`, `ArgField`).
fn validate_gate_predicate_expr(
  ctx : CompileCtx,
  gate_ent : String,
  gate_name : String,
  expr : @ontology.Expr,
) -> Unit raise PlanError {
  let ctx_label = "gate:\{gate_ent}.\{gate_name}"
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::TargetPk
    | @ontology.Expr::TargetVersion
    | @ontology.Expr::CallerId
    | @ontology.Expr::NowMs => ()
    @ontology.Expr::TargetCol(entity~, col~) => {
      if entity != gate_ent {
        raise PlanError::InvalidCauseTrigger(
          decl=ctx_label,
          reason="GateDecl predicate TargetCol entity '\{entity}' does not match gate entity '\{gate_ent}'",
        )
      }
      if col != "id" &&
        col != "_version" &&
        !ctx.columns.contains(@ontology.ColRef::new(entity, col)) {
        raise PlanError::UnknownColumn(entity~, col~, context=ctx_label)
      }
    }
    @ontology.Expr::EntityCol(entity~, row_id_expr~, col~) => {
      if !ctx.entities.contains(entity) {
        raise PlanError::UnknownEntity(entity~, context=ctx_label)
      }
      if col != "id" &&
        col != "_version" &&
        !ctx.columns.contains(@ontology.ColRef::new(entity, col)) {
        raise PlanError::UnknownColumn(entity~, col~, context=ctx_label)
      }
      validate_gate_predicate_expr(ctx, gate_ent, gate_name, row_id_expr)
    }
    @ontology.Expr::CauseCol(entity~, col~) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="GateDecl predicate cannot reference CauseCol '\{entity}.\{col}'",
      )
    @ontology.Expr::CausePk =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="GateDecl predicate cannot reference CausePk",
      )
    @ontology.Expr::JoinCol(join_alias~, col~) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="GateDecl predicate cannot reference JoinCol '\{join_alias}.\{col}'",
      )
    @ontology.Expr::Param(p) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="GateDecl predicate cannot reference Param '\{p}'",
      )
    @ontology.Expr::ArgField(f) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="GateDecl predicate cannot reference ArgField '\{f}'",
      )
    @ontology.Expr::Unary(_, inner) =>
      validate_gate_predicate_expr(ctx, gate_ent, gate_name, inner)
    @ontology.Expr::Binary(_, lhs, rhs) => {
      validate_gate_predicate_expr(ctx, gate_ent, gate_name, lhs)
      validate_gate_predicate_expr(ctx, gate_ent, gate_name, rhs)
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      validate_gate_predicate_expr(ctx, gate_ent, gate_name, cond)
      validate_gate_predicate_expr(ctx, gate_ent, gate_name, then_expr)
      validate_gate_predicate_expr(ctx, gate_ent, gate_name, else_expr)
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      validate_gate_predicate_expr(ctx, gate_ent, gate_name, col_expr)
      validate_gate_predicate_expr(ctx, gate_ent, gate_name, fallback)
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, out_scale~, ..) => {
      match check_round_div_scale(out_scale) {
        Some(reason) =>
          raise PlanError::InvalidCauseTrigger(decl=ctx_label, reason~)
        None => ()
      }
      validate_gate_predicate_expr(ctx, gate_ent, gate_name, lhs)
      validate_gate_predicate_expr(ctx, gate_ent, gate_name, rhs)
    }
    @ontology.Expr::JsonObject(fields~) => {
      match check_json_object_keys(fields) {
        Some(reason) =>
          raise PlanError::InvalidCauseTrigger(decl=ctx_label, reason~)
        None => ()
      }
      for kv in fields {
        validate_gate_predicate_expr(ctx, gate_ent, gate_name, kv.1)
      }
    }
    @ontology.Expr::InParam(param~, ..) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="GateDecl predicate cannot reference InParam '\{param}'",
      )
    @ontology.Expr::NotInParam(param~, ..) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="GateDecl predicate cannot reference NotInParam '\{param}'",
      )
    @ontology.Expr::StartsWith(expr=inner, prefix~) => {
      validate_gate_predicate_expr(ctx, gate_ent, gate_name, inner)
      validate_gate_predicate_expr(ctx, gate_ent, gate_name, prefix)
      match check_starts_with_types(ctx, inner, prefix, Map([]), Map([])) {
        Some(reason) =>
          raise PlanError::InvalidCauseTrigger(decl=ctx_label, reason~)
        None => ()
      }
    }
  }
}

///|
/// Validates `CheckConstraint::Predicate` after Pass 0a has indexed all entities and columns
/// (`R3-A-03`): permits only same-entity non-derived scalar columns and pure scalar expressions;
/// forbids cross-entity `TargetCol`, derived columns, `RoundDiv` (PG `0A000` subquery prohibition),
/// `TargetVersion`, `Param`, `InParam`, `NotInParam`, `EntityCol`, `CallerId`, `NowMs`, `CauseCol`,
/// `CausePk`, `JoinCol`, `ArgField`, `VisibleOr`, and non-Text `StartsWith`.
fn validate_check_predicate_expr(
  ctx : CompileCtx,
  ent_name : String,
  chk_name : String,
  expr : @ontology.Expr,
) -> Unit raise PlanError {
  let ctx_label = "check_constraint:\{ent_name}.\{chk_name}"
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::TargetPk => ()
    @ontology.Expr::TargetCol(entity~, col~) => {
      if entity != ent_name {
        raise PlanError::InvalidCauseTrigger(
          decl=ctx_label,
          reason="CheckConstraint::Predicate TargetCol entity '\{entity}' does not match entity '\{ent_name}'",
        )
      }
      if col != "id" {
        match ctx.columns.get(@ontology.ColRef::new(entity, col)) {
          None =>
            raise PlanError::UnknownColumn(entity~, col~, context=ctx_label)
          Some(cdecl) => {
            if cdecl.role == @ontology.ColumnRoleKind::Derived {
              raise PlanError::InvalidCauseTrigger(
                decl=ctx_label,
                reason="CheckConstraint::Predicate cannot reference derived column '\{entity}.\{col}'",
              )
            }
            match cdecl.value_type {
              @ontology.ColumnValueType::Text
              | @ontology.ColumnValueType::Int64
              | @ontology.ColumnValueType::Bool
              | @ontology.ColumnValueType::Decimal(..)
              | @ontology.ColumnValueType::Bytes
              | @ontology.ColumnValueType::TimestampMs
              | @ontology.ColumnValueType::Json => ()
              @ontology.ColumnValueType::Vector(..)
              | @ontology.ColumnValueType::TextArray
              | @ontology.ColumnValueType::IntArray =>
                raise PlanError::InvalidCauseTrigger(
                  decl=ctx_label,
                  reason="CheckConstraint::Predicate column '\{entity}.\{col}' must be a scalar column type",
                )
            }
          }
        }
      }
    }
    @ontology.Expr::RoundDiv(..) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="CheckConstraint::Predicate cannot reference RoundDiv (PostgreSQL forbids subqueries in CHECK constraints)",
      )
    @ontology.Expr::TargetVersion =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="CheckConstraint::Predicate cannot reference TargetVersion",
      )
    @ontology.Expr::Param(p) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="CheckConstraint::Predicate cannot reference Param '\{p}'",
      )
    @ontology.Expr::InParam(param~, ..) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="CheckConstraint::Predicate cannot reference InParam '\{param}'",
      )
    @ontology.Expr::NotInParam(param~, ..) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="CheckConstraint::Predicate cannot reference NotInParam '\{param}'",
      )
    @ontology.Expr::EntityCol(entity~, col~, ..) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="CheckConstraint::Predicate cannot reference EntityCol '\{entity}.\{col}'",
      )
    @ontology.Expr::CallerId =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="CheckConstraint::Predicate cannot reference CallerId",
      )
    @ontology.Expr::NowMs =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="CheckConstraint::Predicate cannot reference NowMs",
      )
    @ontology.Expr::CauseCol(entity~, col~) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="CheckConstraint::Predicate cannot reference CauseCol '\{entity}.\{col}'",
      )
    @ontology.Expr::CausePk =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="CheckConstraint::Predicate cannot reference CausePk",
      )
    @ontology.Expr::JoinCol(join_alias~, col~) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="CheckConstraint::Predicate cannot reference JoinCol '\{join_alias}.\{col}'",
      )
    @ontology.Expr::ArgField(f) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="CheckConstraint::Predicate cannot reference ArgField '\{f}'",
      )
    @ontology.Expr::VisibleOr(..) =>
      raise PlanError::InvalidCauseTrigger(
        decl=ctx_label,
        reason="CheckConstraint::Predicate cannot reference VisibleOr",
      )
    @ontology.Expr::Unary(_, inner) =>
      validate_check_predicate_expr(ctx, ent_name, chk_name, inner)
    @ontology.Expr::Binary(_, lhs, rhs) => {
      validate_check_predicate_expr(ctx, ent_name, chk_name, lhs)
      validate_check_predicate_expr(ctx, ent_name, chk_name, rhs)
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      validate_check_predicate_expr(ctx, ent_name, chk_name, cond)
      validate_check_predicate_expr(ctx, ent_name, chk_name, then_expr)
      validate_check_predicate_expr(ctx, ent_name, chk_name, else_expr)
    }
    @ontology.Expr::JsonObject(fields~) => {
      match check_json_object_keys(fields) {
        Some(reason) =>
          raise PlanError::InvalidCauseTrigger(decl=ctx_label, reason~)
        None => ()
      }
      for kv in fields {
        validate_check_predicate_expr(ctx, ent_name, chk_name, kv.1)
      }
    }
    @ontology.Expr::StartsWith(expr=s_expr, prefix~) => {
      validate_check_predicate_expr(ctx, ent_name, chk_name, s_expr)
      validate_check_predicate_expr(ctx, ent_name, chk_name, prefix)
      match check_starts_with_types(ctx, s_expr, prefix, Map([]), Map([])) {
        Some(reason) =>
          raise PlanError::InvalidCauseTrigger(decl=ctx_label, reason~)
        None => ()
      }
    }
  }
}

///|
fn validate_write_stmt(
  ctx : CompileCtx,
  stmt : @ontology.TransitionStmt,
  is_action : Bool,
  is_key_or_born : Bool,
  in_birth_ctx : Bool,
  allow_delete : Bool,
  expected_owner_id : Int32,
  cause_ent : String,
  target_ent : String,
  target_state_cols : Array[String],
  decl_name : String,
  written_state_cols_seen : Map[String, Bool],
  written_state_cols : Array[String],
  param_types~ : Map[String, @ontology.ColumnValueType] = Map([]),
  validate_params~ : Bool = true,
) -> Unit raise PlanError {
  match stmt {
    @ontology.TransitionStmt::Skip | @ontology.TransitionStmt::Refuse(..) => ()
    @ontology.TransitionStmt::Delete(del) => {
      if del.owner_id() != expected_owner_id || del.entity() != target_ent {
        raise PlanError::TargetOwnershipViolation(
          decl=decl_name,
          expected_entity=target_ent,
          actual_entity=del.entity(),
        )
      }
      if !allow_delete {
        raise PlanError::DeleteForbidden(
          decl=decl_name,
          entity=target_ent,
          reason="cannot delete inside MatchBorn, bare MatchKeyOrBorn, or KeyOrBornBranch.on_born branch",
        )
      }
    }
    @ontology.TransitionStmt::Patch(patches) =>
      for p in patches {
        let mut is_st_col = false
        for sc in target_state_cols {
          if p.col() == sc {
            is_st_col = true
            break
          }
        }
        match p.kind() {
          @ontology.FieldPatchKind::Set(expr~, ..) => {
            validate_write_expr(
              ctx,
              expr,
              is_action,
              cause_ent,
              target_ent,
              decl_name,
              param_types~,
              validate_params~,
            )
            if is_st_col {
              if !written_state_cols_seen.contains(p.col()) {
                written_state_cols_seen[p.col()] = true
                written_state_cols.push(p.col())
              }
              match expr {
                @ontology.Expr::LitString(st) => {
                  let st_map = ctx.state_col_states
                    .get((target_ent, p.col()))
                    .unwrap_or(Map([]))
                  if !st_map.contains(st) {
                    raise PlanError::InvalidCauseTrigger(
                      decl=decl_name,
                      reason="undeclared state '\{st}' for state column '\{target_ent}.\{p.col()}'",
                    )
                  }
                  if in_birth_ctx {
                    let init_map = ctx.state_col_initial_states
                      .get((target_ent, p.col()))
                      .unwrap_or(Map([]))
                    if !init_map.contains(st) {
                      raise PlanError::InvalidCauseTrigger(
                        decl=decl_name,
                        reason="birth state '\{st}' is not in initial_states of '\{target_ent}.\{p.col()}'",
                      )
                    }
                  }
                }
                _ => ()
              }
            }
          }
          @ontology.FieldPatchKind::AddDelta(delta~) =>
            validate_write_expr(
              ctx,
              delta,
              is_action,
              cause_ent,
              target_ent,
              decl_name,
              param_types~,
              validate_params~,
            )
          @ontology.FieldPatchKind::SetState(state~) =>
            if is_st_col {
              if !written_state_cols_seen.contains(p.col()) {
                written_state_cols_seen[p.col()] = true
                written_state_cols.push(p.col())
              }
              let st_map = ctx.state_col_states
                .get((target_ent, p.col()))
                .unwrap_or(Map([]))
              if !st_map.contains(state) {
                raise PlanError::InvalidCauseTrigger(
                  decl=decl_name,
                  reason="undeclared state '\{state}' for state column '\{target_ent}.\{p.col()}'",
                )
              }
              if in_birth_ctx {
                let init_map = ctx.state_col_initial_states
                  .get((target_ent, p.col()))
                  .unwrap_or(Map([]))
                if !init_map.contains(state) {
                  raise PlanError::InvalidCauseTrigger(
                    decl=decl_name,
                    reason="birth state '\{state}' is not in initial_states of '\{target_ent}.\{p.col()}'",
                  )
                }
              }
            }
        }
      }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
      validate_write_expr(
        ctx,
        cond,
        is_action,
        cause_ent,
        target_ent,
        decl_name,
        param_types~,
        validate_params~,
      )
      validate_write_stmt(
        ctx,
        then_branch,
        is_action,
        is_key_or_born,
        in_birth_ctx,
        allow_delete,
        expected_owner_id,
        cause_ent,
        target_ent,
        target_state_cols,
        decl_name,
        written_state_cols_seen,
        written_state_cols,
        param_types~,
        validate_params~,
      )
      validate_write_stmt(
        ctx,
        else_branch,
        is_action,
        is_key_or_born,
        in_birth_ctx,
        allow_delete,
        expected_owner_id,
        cause_ent,
        target_ent,
        target_state_cols,
        decl_name,
        written_state_cols_seen,
        written_state_cols,
        param_types~,
        validate_params~,
      )
    }
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) => {
      validate_write_stmt(
        ctx,
        on_born,
        is_action,
        is_key_or_born,
        true,
        false,
        expected_owner_id,
        cause_ent,
        target_ent,
        target_state_cols,
        decl_name,
        written_state_cols_seen,
        written_state_cols,
        param_types~,
        validate_params~,
      )
      validate_write_stmt(
        ctx,
        on_existing,
        is_action,
        is_key_or_born,
        false,
        true,
        expected_owner_id,
        cause_ent,
        target_ent,
        target_state_cols,
        decl_name,
        written_state_cols_seen,
        written_state_cols,
        param_types~,
        validate_params~,
      )
    }
  }
}

///|
fn validate_stmt_expr_params(
  ctx : CompileCtx,
  stmt : @ontology.TransitionStmt,
  cause_ent : String,
  target_ent : String,
  decl_name : String,
  param_types : Map[String, @ontology.ColumnValueType],
) -> Unit raise PlanError {
  match stmt {
    @ontology.TransitionStmt::Skip
    | @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::Delete(_) => ()
    @ontology.TransitionStmt::Patch(patches) =>
      for p in patches {
        match p.kind() {
          @ontology.FieldPatchKind::Set(expr~, ..) =>
            validate_write_expr(
              ctx,
              expr,
              false,
              cause_ent,
              target_ent,
              decl_name,
              param_types~,
              validate_params=true,
            )
          @ontology.FieldPatchKind::AddDelta(delta~) =>
            validate_write_expr(
              ctx,
              delta,
              false,
              cause_ent,
              target_ent,
              decl_name,
              param_types~,
              validate_params=true,
            )
          @ontology.FieldPatchKind::SetState(..) => ()
        }
      }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
      validate_write_expr(
        ctx,
        cond,
        false,
        cause_ent,
        target_ent,
        decl_name,
        param_types~,
        validate_params=true,
      )
      validate_stmt_expr_params(
        ctx, then_branch, cause_ent, target_ent, decl_name, param_types,
      )
      validate_stmt_expr_params(
        ctx, else_branch, cause_ent, target_ent, decl_name, param_types,
      )
    }
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) => {
      validate_stmt_expr_params(
        ctx, on_born, cause_ent, target_ent, decl_name, param_types,
      )
      validate_stmt_expr_params(
        ctx, on_existing, cause_ent, target_ent, decl_name, param_types,
      )
    }
  }
}

///|
fn validate_cascade_rule_params(
  ctx : CompileCtx,
  rule : @ontology.CascadeRuleDecl,
  decl_label : String,
  param_types : Map[String, @ontology.ColumnValueType],
) -> Unit raise PlanError {
  let cause_ent = rule.cause_ent()
  let target_ent = rule.target_ent()
  match rule.match_spec() {
    @ontology.MatchSpec::MatchByColEq(scalar~, extra_filter~, ..) => {
      match scalar {
        @ontology.ScalarRef::ParamScalar(p) =>
          match param_types.get(p) {
            Some(vt) =>
              if is_array_param_type(vt) {
                raise PlanError::InvalidCauseTrigger(
                  decl=decl_label,
                  reason="MatchByColEq ParamScalar '\{p}' cannot use array parameter type (only allowed in InParam/NotInParam)",
                )
              }
            None => ()
          }
        _ => ()
      }
      match extra_filter {
        Some(ef) =>
          validate_write_expr(
            ctx,
            ef,
            false,
            cause_ent,
            target_ent,
            decl_label,
            param_types~,
            validate_params=true,
          )
        None => ()
      }
    }
    @ontology.MatchSpec::MatchBorn(id_expr~)
    | @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) =>
      validate_write_expr(
        ctx,
        id_expr,
        false,
        cause_ent,
        target_ent,
        decl_label,
        param_types~,
        validate_params=true,
      )
    _ => ()
  }
  match rule.order() {
    Some(@ontology.OrderSpec::ArgOrder(expr~)) =>
      validate_write_expr(
        ctx,
        expr,
        false,
        cause_ent,
        target_ent,
        decl_label,
        param_types~,
        validate_params=true,
      )
    _ => ()
  }
  match rule.param_expr() {
    Some(pe) =>
      validate_write_expr(
        ctx,
        pe,
        false,
        cause_ent,
        target_ent,
        decl_label,
        param_types~,
        validate_params=true,
      )
    None => ()
  }
  validate_stmt_expr_params(
    ctx,
    rule.body(),
    cause_ent,
    target_ent,
    decl_label,
    param_types,
  )
}

///|
fn stmt_has_key_or_born_branch(stmt : @ontology.TransitionStmt) -> Bool {
  match stmt {
    @ontology.TransitionStmt::KeyOrBornBranch(..) => true
    @ontology.TransitionStmt::Branch(then_branch~, else_branch~, ..) =>
      stmt_has_key_or_born_branch(then_branch) ||
      stmt_has_key_or_born_branch(else_branch)
    _ => false
  }
}

///|
fn resolve_and_validate_state_set_col(
  ctx : CompileCtx,
  target_ent : String,
  target_state_cols : Array[String],
  written_state_cols : Array[String],
  states : ReadOnlyArray[String],
  label : String,
  decl_name : String,
) -> String? raise PlanError {
  if states.length() == 0 {
    raise PlanError::InvalidCauseTrigger(
      decl=decl_name,
      reason="\{label} must not be empty on entity '\{target_ent}'",
    )
  }
  if target_state_cols.length() == 0 {
    raise PlanError::InvalidCauseTrigger(
      decl=decl_name,
      reason="\{label} declared on entity '\{target_ent}' with no State column",
    )
  }
  let matching_cols : Array[String] = []
  for sc in target_state_cols {
    let st_map = ctx.state_col_states.get((target_ent, sc)).unwrap_or(Map([]))
    let mut all_in = true
    for s in states {
      if !st_map.contains(s) {
        all_in = false
        break
      }
    }
    if all_in {
      matching_cols.push(sc)
    }
  }
  if matching_cols.length() == 0 {
    raise PlanError::InvalidCauseTrigger(
      decl=decl_name,
      reason="\{label} contains undeclared or cross-column states on entity '\{target_ent}'",
    )
  }
  if matching_cols.length() == 1 {
    return Some(matching_cols[0])
  }
  if written_state_cols.length() == 1 {
    let wsc = written_state_cols[0]
    for mc in matching_cols {
      if mc == wsc {
        return Some(wsc)
      }
    }
  }
  None
}

///|
fn opt_array_eq(a : ReadOnlyArray[String]?, b : ReadOnlyArray[String]?) -> Bool {
  match (a, b) {
    (None, None) => true
    (Some(xs), Some(ys)) => {
      if xs.length() != ys.length() {
        return false
      }
      for i = 0; i < xs.length(); i = i + 1 {
        if xs[i] != ys[i] {
          return false
        }
      }
      true
    }
    _ => false
  }
}

///|
fn normalize_and_validate_decl(
  ctx : CompileCtx,
  uid : String,
  name : String,
  is_action : Bool,
  cause_ent : String,
  cause_state : String,
  cause_on_born : Bool,
  owner_id : Int32,
  target_ent : String,
  match_spec : @ontology.MatchSpec,
  from_states : ReadOnlyArray[String]?,
  valid_from_states : ReadOnlyArray[String]?,
  transition_tag : String?,
  reached_state : String?,
  shared_transition : @ontology.SharedTransitionSpec?,
  shared_claims : @ontology.SharedBindingClaims?,
  body : @ontology.TransitionStmt,
  order : @ontology.OrderSpec?,
  binding_ordinal : Int32,
  is_batch : Bool,
  param_expr : @ontology.Expr?,
  from_birth_handle : Bool,
  shared_tag_registry : Map[Int32, (String?, String?)],
  on_zero_match_refuse~ : String? = None,
  param_types~ : Map[String, @ontology.ColumnValueType] = Map([]),
) -> NormDecl raise PlanError {
  let target_spec = match ctx.entities.get(target_ent) {
    None =>
      raise PlanError::UnknownEntity(entity=target_ent, context="decl:\{name}")
    Some(s) => s
  }
  if owner_id != target_spec.owner_id() {
    raise PlanError::OwnerMismatch(
      entity=target_ent,
      expected_owner_id=target_spec.owner_id(),
      actual_owner_id=owner_id,
    )
  }

  if !is_action {
    if !ctx.entities.contains(cause_ent) {
      raise PlanError::UnknownEntity(
        entity=cause_ent,
        context="cascade_cause:\{name}",
      )
    }
    if cause_on_born && cause_state != "" {
      raise PlanError::InvalidCauseTrigger(
        decl=name,
        reason="cannot set both cause_on_born and cause_state",
      )
    }
    if !cause_on_born && cause_state == "" {
      raise PlanError::InvalidCauseTrigger(
        decl=name,
        reason="must set either cause_on_born or cause_state",
      )
    }
    if !cause_on_born {
      let cause_st_map = ctx.entity_states.get(cause_ent).unwrap_or(Map([]))
      if !cause_st_map.contains(cause_state) {
        raise PlanError::InvalidCauseTrigger(
          decl=name,
          reason="undeclared cause_state '\{cause_state}' on cause entity '\{cause_ent}'",
        )
      }
    }
  } else {
    match order {
      Some(@ontology.OrderSpec::CauseColOrder(..)) =>
        raise PlanError::RootActionCannotUseCauseColOrder(decl=name)
      _ => ()
    }
    match match_spec {
      @ontology.MatchSpec::MatchSelf =>
        raise PlanError::InvalidCauseTrigger(
          decl=name,
          reason="root action cannot use MatchSelf",
        )
      @ontology.MatchSpec::MatchUpFk(..) =>
        raise PlanError::InvalidCauseTrigger(
          decl=name,
          reason="root action cannot use MatchUpFk",
        )
      @ontology.MatchSpec::MatchByColEq(
        scalar=@ontology.ScalarRef::CausePkScalar,
        ..
      ) =>
        raise PlanError::InvalidCauseTrigger(
          decl=name,
          reason="root action cannot use ScalarRef::CausePkScalar",
        )
      _ => ()
    }
  }

  let is_pure_born = match match_spec {
    @ontology.MatchSpec::MatchBorn(..) => true
    _ => false
  }
  let is_key_or_born = match match_spec {
    @ontology.MatchSpec::MatchKeyOrBorn(..) => true
    _ => false
  }

  // `F-02` (`D-05.2`): `ActionDecl.on_zero_match_refuse` rejects empty codes and birth match specs.
  match on_zero_match_refuse {
    Some(refuse_code) => {
      if refuse_code.length() == 0 {
        raise PlanError::InvalidCauseTrigger(
          decl=name,
          reason="on_zero_match_refuse code must not be empty",
        )
      }
      if is_pure_born || is_key_or_born {
        raise PlanError::InvalidCauseTrigger(
          decl=name,
          reason="on_zero_match_refuse is not allowed on MatchBorn or MatchKeyOrBorn actions",
        )
      }
    }
    None => ()
  }

  // Only target-owned `NamedBirth` handles may bind to `MatchBorn` / `MatchKeyOrBorn` (DEF-C17-04d).
  if (is_pure_born || is_key_or_born) && !from_birth_handle {
    match shared_transition {
      Some(_) =>
        raise PlanError::SharedTransitionViolation(
          decl=name,
          reason="born_or_key_or_born_cannot_claim_shared_transition",
        )
      None => raise PlanError::NonBirthTransitionCannotMatchBorn(decl=name)
    }
  }

  // Validate MatchUpFk parent_ref_col is an immediate immutable unique column or "id".
  match match_spec {
    @ontology.MatchSpec::MatchUpFk(fk_col~, parent_ref_col~) => {
      if !is_action {
        let fk_cr = @ontology.ColRef::new(cause_ent, fk_col)
        if !ctx.columns.contains(fk_cr) {
          raise PlanError::UnknownColumn(
            entity=cause_ent,
            col=fk_col,
            context="MatchUpFk:\{name}",
          )
        }
      }
      if !is_valid_fk_parent_col(ctx, target_ent, parent_ref_col) {
        raise PlanError::MutableUniqueCannotBeFkTarget(
          entity=target_ent,
          col=parent_ref_col,
          context="MatchUpFk:\{name}",
        )
      }
    }
    @ontology.MatchSpec::MatchByColEq(target_col~, scalar~, extra_filter~) => {
      if target_col != "id" &&
        !ctx.columns.contains(@ontology.ColRef::new(target_ent, target_col)) {
        raise PlanError::UnknownColumn(
          entity=target_ent,
          col=target_col,
          context="MatchByColEq:\{name}",
        )
      }
      match scalar {
        @ontology.ScalarRef::ParamScalar(p) =>
          match param_types.get(p) {
            Some(vt) =>
              if is_array_param_type(vt) {
                raise PlanError::InvalidCauseTrigger(
                  decl=name,
                  reason="MatchByColEq ParamScalar '\{p}' cannot use array parameter type (only allowed in InParam/NotInParam)",
                )
              }
            None =>
              if param_types.length() > 0 {
                raise PlanError::InvalidCauseTrigger(
                  decl=name,
                  reason="MatchByColEq ParamScalar references undeclared parameter '\{p}'",
                )
              }
          }
        _ => ()
      }
      match extra_filter {
        Some(ef) =>
          validate_write_expr(
            ctx,
            ef,
            is_action,
            cause_ent,
            target_ent,
            name,
            param_types~,
            validate_params=is_action,
          )
        None => ()
      }
    }
    @ontology.MatchSpec::MatchBorn(id_expr~)
    | @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) =>
      validate_write_expr(
        ctx,
        id_expr,
        is_action,
        cause_ent,
        target_ent,
        name,
        param_types~,
        validate_params=is_action,
      )
    _ => ()
  }
  match order {
    Some(@ontology.OrderSpec::ArgOrder(expr~)) =>
      validate_write_expr(
        ctx,
        expr,
        is_action,
        cause_ent,
        target_ent,
        name,
        param_types~,
        validate_params=is_action,
      )
    _ => ()
  }
  match param_expr {
    Some(pe) =>
      validate_write_expr(
        ctx,
        pe,
        is_action,
        cause_ent,
        target_ent,
        name,
        param_types~,
        validate_params=is_action,
      )
    None => ()
  }

  // Mechanically extract effects directly from the closed `TransitionStmt` AST,
  // passing the entity's declared `ColumnRoleKind::State` column names (DEF-C17-04c).
  let target_state_cols = ctx.entity_state_cols.get(target_ent).unwrap_or([])
  let written_state_cols_seen : Map[String, Bool] = Map([])
  let written_state_cols : Array[String] = []
  validate_write_stmt(
    ctx,
    body,
    is_action,
    is_key_or_born,
    is_pure_born || is_key_or_born,
    !is_pure_born && !is_key_or_born,
    target_spec.owner_id(),
    cause_ent,
    target_ent,
    target_state_cols,
    name,
    written_state_cols_seen,
    written_state_cols,
    param_types~,
    validate_params=is_action,
  )
  let effects = @ontology.extract_body_effects(
    target_spec.owner_id(),
    target_ent,
    body,
    is_pure_born~,
    is_key_or_born~,
    state_cols=target_state_cols,
  )

  if effects.foreign_owner_writes.length() > 0 {
    let first = effects.foreign_owner_writes[0]
    raise PlanError::TargetOwnershipViolation(
      decl=name,
      expected_entity=target_ent,
      actual_entity=first.0,
    )
  }

  // `F-06` & `R3-A-10`: Static safety prohibitions for physical row deletion:
  // 1) Pure Fact / append-only entities (no mutable non-derived non-id column) cannot be deleted;
  // 2) `KeyedProjection` host entities cannot be explicitly deleted (even with extra Registered/State cols);
  // 3) Parent entities referenced by any active incoming child foreign key cannot be deleted without cascade protection.
  if effects.deletes_row {
    for dcol in target_spec.derived() {
      match dcol.def() {
        @ontology.DerivedDef::KeyedProjection(..) =>
          raise PlanError::DeleteForbidden(
            decl=name,
            entity=target_ent,
            reason="cannot explicitly delete from KeyedProjection host entity '\{target_ent}'",
          )
        _ => ()
      }
    }
    let mut has_mutable_col = false
    for c in target_spec.columns() {
      if c.name == "id" {
        continue
      }
      match c.role {
        @ontology.ColumnRoleKind::Registered
        | @ontology.ColumnRoleKind::State(..) => {
          has_mutable_col = true
          break
        }
        @ontology.ColumnRoleKind::Fact
        | @ontology.ColumnRoleKind::ImmutableRef(..)
        | @ontology.ColumnRoleKind::Derived => ()
      }
    }
    if !has_mutable_col {
      raise PlanError::DeleteForbidden(
        decl=name,
        entity=target_ent,
        reason="cannot delete from pure Fact/append-only entity '\{target_ent}' (no mutable non-derived column)",
      )
    }
    for child_ent_name in ctx.entity_names {
      let child_spec = ctx.entities[child_ent_name]
      for fk in child_spec.foreign_keys() {
        if fk.target_entity == target_ent {
          raise PlanError::DeleteForbidden(
            decl=name,
            entity=target_ent,
            reason="cannot delete parent entity '\{target_ent}' referenced by active incoming foreign key '\{child_ent_name}.\{fk.child_fk_col}'",
          )
        }
      }
    }
  }

  if effects.fact_writes_on_existing.length() > 0 {
    let bad = effects.fact_writes_on_existing[0]
    raise PlanError::FactColumnImmutable(
      decl=name,
      entity=bad.entity,
      col=bad.col,
    )
  }

  // Verify written columns exist, are not Derived, and Fact columns are not mutated on non-birth updates.
  for wc in effects.w_cols {
    if wc.entity != target_ent {
      raise PlanError::TargetOwnershipViolation(
        decl=name,
        expected_entity=target_ent,
        actual_entity=wc.entity,
      )
    }
    match ctx.columns.get(wc) {
      None =>
        raise PlanError::UnknownColumn(
          entity=wc.entity,
          col=wc.col,
          context="write:\{name}",
        )
      Some(cdecl) =>
        match cdecl.role {
          @ontology.ColumnRoleKind::Derived =>
            raise PlanError::DerivedColumnWriteForbidden(
              decl=name,
              entity=wc.entity,
              col=wc.col,
            )
          @ontology.ColumnRoleKind::Fact
          | @ontology.ColumnRoleKind::ImmutableRef(..) =>
            if !is_pure_born {
              raise PlanError::FactColumnImmutable(
                decl=name,
                entity=wc.entity,
                col=wc.col,
              )
            }
          _ => ()
        }
    }
  }

  // Validate `fact_init_cols` (e.g. from `KeyOrBornBranch.on_born`, DEF-C17-01).
  for fc in effects.fact_init_cols {
    if fc.entity != target_ent {
      raise PlanError::TargetOwnershipViolation(
        decl=name,
        expected_entity=target_ent,
        actual_entity=fc.entity,
      )
    }
    match ctx.columns.get(fc) {
      None =>
        raise PlanError::UnknownColumn(
          entity=fc.entity,
          col=fc.col,
          context="fact_init:\{name}",
        )
      Some(cdecl) =>
        match cdecl.role {
          @ontology.ColumnRoleKind::Derived =>
            raise PlanError::DerivedColumnWriteForbidden(
              decl=name,
              entity=fc.entity,
              col=fc.col,
            )
          @ontology.ColumnRoleKind::Fact
          | @ontology.ColumnRoleKind::ImmutableRef(..) =>
            if !is_pure_born && !is_key_or_born {
              raise PlanError::FactColumnImmutable(
                decl=name,
                entity=fc.entity,
                col=fc.col,
              )
            }
          _ => ()
        }
    }
  }

  // State writes MUST declare non-empty literal `to_states` (Scenario 88 / M28).
  if effects.has_dynamic_state_write {
    raise PlanError::InvalidDynamicStateWrite(entity=target_ent, decl=name)
  }
  if effects.writes_state && effects.to_states.length() == 0 {
    raise PlanError::MissingToStatesOnStateWrite(entity=target_ent, decl=name)
  }
  if !is_key_or_born && stmt_has_key_or_born_branch(body) {
    raise PlanError::InvalidCauseTrigger(
      decl=name,
      reason="KeyOrBornBranch is only allowed on MatchKeyOrBorn transitions",
    )
  }

  // Validate SharedTransition strict non-override & zero-external-input invariants (Scenario 99, 100, 109, 110).
  match shared_transition {
    Some(st) => {
      if is_pure_born || is_key_or_born {
        raise PlanError::SharedTransitionViolation(
          decl=name,
          reason="born_or_key_or_born_cannot_claim_shared_transition",
        )
      }
      if st.target_ent != target_ent || st.owner_id != target_spec.owner_id() {
        raise PlanError::SharedTransitionViolation(
          decl=name,
          reason="shared_transition_target_mismatch",
        )
      }
      let st_effects = @ontology.extract_body_effects(
        st.owner_id,
        st.target_ent,
        st.body,
        is_pure_born=false,
        state_cols=target_state_cols,
      )
      if st_effects.uses_external_input {
        raise PlanError::SharedTransitionViolation(
          decl=name,
          reason="shared_transition_body_uses_external_input",
        )
      }
      if body != st.body {
        raise PlanError::SharedTransitionViolation(
          decl=name,
          reason="shared_transition_cannot_override_body",
        )
      }
      if !opt_array_eq(from_states, st.from_states) {
        raise PlanError::SharedTransitionViolation(
          decl=name,
          reason="shared_transition_from_states_mismatch",
        )
      }
      if !opt_array_eq(valid_from_states, st.valid_from_states) {
        raise PlanError::SharedTransitionViolation(
          decl=name,
          reason="shared_transition_valid_from_states_mismatch",
        )
      }
      if transition_tag != st.transition_tag {
        raise PlanError::SharedTransitionViolation(
          decl=name,
          reason="shared_transition_tag_mismatch",
        )
      }
      if reached_state != st.reached_state {
        raise PlanError::SharedTransitionViolation(
          decl=name,
          reason="shared_transition_reached_state_mismatch",
        )
      }
      // Also validate explicit external claims if attached.
      match shared_claims {
        Some(claims) => {
          if claims.has_custom_override_body {
            raise PlanError::SharedTransitionViolation(
              decl=name,
              reason="shared_transition_cannot_override_do",
            )
          }
          if !opt_array_eq(claims.from_states, st.from_states) {
            raise PlanError::SharedTransitionViolation(
              decl=name,
              reason="shared_transition_from_states_mismatch",
            )
          }
          if !opt_array_eq(claims.valid_from_states, st.valid_from_states) {
            raise PlanError::SharedTransitionViolation(
              decl=name,
              reason="shared_transition_valid_from_states_mismatch",
            )
          }
          if claims.transition_tag != st.transition_tag {
            raise PlanError::SharedTransitionViolation(
              decl=name,
              reason="shared_transition_tag_mismatch",
            )
          }
          if claims.reached_state != st.reached_state {
            raise PlanError::SharedTransitionViolation(
              decl=name,
              reason="shared_transition_reached_state_mismatch",
            )
          }
          match claims.claimed_pure_add {
            Some(pa) =>
              if pa != st_effects.pure_add {
                raise PlanError::SharedTransitionViolation(
                  decl=name,
                  reason="shared_transition_pure_add_mismatch",
                )
              }
            None => ()
          }
        }
        None => ()
      }
      if (transition_tag is None) != (reached_state is None) {
        raise PlanError::SharedTransitionViolation(
          decl=name,
          reason="shared_transition_incomplete_reached_spec",
        )
      }
      let pair = (transition_tag, reached_state)
      match shared_tag_registry.get(st.handle_id) {
        None => shared_tag_registry[st.handle_id] = pair
        Some(prev) =>
          if prev != pair {
            raise PlanError::SharedTransitionViolation(
              decl=name,
              reason="shared_transition_asymmetric_reached_tag",
            )
          }
      }
    }
    None => ()
  }

  // Validate `from_states`, `valid_from_states`, and `reached_state` against declared per-column state sets
  // and resolve `from_state_col` so multi-StateRole entities only treat same-column `from_states` as disjoint.
  let from_state_col : String? = match from_states {
    Some(fs) =>
      resolve_and_validate_state_set_col(
        ctx, target_ent, target_state_cols, written_state_cols, fs, "from_states",
        name,
      )
    None => None
  }
  let valid_from_state_col : String? = match valid_from_states {
    Some(vfs) =>
      resolve_and_validate_state_set_col(
        ctx, target_ent, target_state_cols, written_state_cols, vfs, "valid_from_states",
        name,
      )
    None => None
  }
  match reached_state {
    Some(rs) => {
      let _ = resolve_and_validate_state_set_col(
        ctx,
        target_ent,
        target_state_cols,
        written_state_cols,
        ReadOnlyArray::from_array([rs]),
        "reached_state",
        name,
      )
    }
    None => ()
  }

  // Compute complete `effective_r_cols` mechanically from AST + MatchSpec + gating + OrderSpec.
  let r_seen : Map[@ontology.ColRef, Bool] = Map([])
  let r_list : Array[@ontology.ColRef] = []
  for rc in effects.r_cols {
    add_col_if_new(r_seen, r_list, rc)
  }
  if stmt_uses_target_pk(body) {
    add_col_if_new(r_seen, r_list, @ontology.ColRef::new(target_ent, "id"))
  }
  match match_spec {
    @ontology.MatchSpec::MatchUpFk(fk_col~, parent_ref_col~) => {
      if !is_action {
        add_col_if_new(r_seen, r_list, @ontology.ColRef::new(cause_ent, fk_col))
      }
      add_col_if_new(
        r_seen,
        r_list,
        @ontology.ColRef::new(target_ent, parent_ref_col),
      )
      add_col_if_new(r_seen, r_list, @ontology.ColRef::new(target_ent, "id"))
    }
    @ontology.MatchSpec::MatchConst(..) | @ontology.MatchSpec::MatchSelf =>
      add_col_if_new(r_seen, r_list, @ontology.ColRef::new(target_ent, "id"))
    @ontology.MatchSpec::MatchByColEq(target_col~, extra_filter~, ..) => {
      add_col_if_new(
        r_seen,
        r_list,
        @ontology.ColRef::new(target_ent, target_col),
      )
      match extra_filter {
        Some(ef) => {
          add_expr_cols_if_new(r_seen, r_list, ef)
          if expr_uses_target_pk(ef) {
            add_col_if_new(
              r_seen,
              r_list,
              @ontology.ColRef::new(target_ent, "id"),
            )
          }
          if @ontology.expr_uses_target_version(ef) {
            add_col_if_new(
              r_seen,
              r_list,
              @ontology.ColRef::new(target_ent, "_version"),
            )
          }
        }
        None => ()
      }
    }
    @ontology.MatchSpec::MatchBorn(id_expr~) => {
      add_expr_cols_if_new(r_seen, r_list, id_expr)
      if expr_uses_target_pk(id_expr) {
        add_col_if_new(r_seen, r_list, @ontology.ColRef::new(target_ent, "id"))
      }
      if @ontology.expr_uses_target_version(id_expr) {
        add_col_if_new(
          r_seen,
          r_list,
          @ontology.ColRef::new(target_ent, "_version"),
        )
      }
    }
    @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) => {
      add_expr_cols_if_new(r_seen, r_list, id_expr)
      add_col_if_new(r_seen, r_list, @ontology.ColRef::new(target_ent, "id"))
      if @ontology.expr_uses_target_version(id_expr) {
        add_col_if_new(
          r_seen,
          r_list,
          @ontology.ColRef::new(target_ent, "_version"),
        )
      }
    }
  }
  if from_states is Some(_) || valid_from_states is Some(_) {
    for sc in target_state_cols {
      add_col_if_new(r_seen, r_list, @ontology.ColRef::new(target_ent, sc))
    }
  }
  match order {
    Some(@ontology.OrderSpec::TargetColOrder(col~)) =>
      add_col_if_new(r_seen, r_list, @ontology.ColRef::new(target_ent, col))
    Some(@ontology.OrderSpec::CauseColOrder(col~)) =>
      add_col_if_new(r_seen, r_list, @ontology.ColRef::new(cause_ent, col))
    Some(@ontology.OrderSpec::ArgOrder(expr~)) => {
      add_expr_cols_if_new(r_seen, r_list, expr)
      if expr_uses_target_pk(expr) {
        add_col_if_new(r_seen, r_list, @ontology.ColRef::new(target_ent, "id"))
      }
      if @ontology.expr_uses_target_version(expr) {
        add_col_if_new(
          r_seen,
          r_list,
          @ontology.ColRef::new(target_ent, "_version"),
        )
      }
    }
    _ => ()
  }
  match param_expr {
    Some(pe) => {
      add_expr_cols_if_new(r_seen, r_list, pe)
      if expr_uses_target_pk(pe) {
        add_col_if_new(r_seen, r_list, @ontology.ColRef::new(target_ent, "id"))
      }
      if @ontology.expr_uses_target_version(pe) {
        add_col_if_new(
          r_seen,
          r_list,
          @ontology.ColRef::new(target_ent, "_version"),
        )
      }
    }
    None => ()
  }
  r_list.sort()

  // Collect explicit `Expr::EntityCol(entity~, ..)` read entities (distinct from `CauseCol`/`MatchUpFk`)
  let ec_seen : Map[String, Bool] = Map([])
  let ec_ents : Array[String] = []
  fn collect_ec_expr(expr : @ontology.Expr) -> Unit {
    match expr {
      @ontology.Expr::EntityCol(entity~, row_id_expr~, ..) => {
        if !ec_seen.contains(entity) {
          ec_seen[entity] = true
          ec_ents.push(entity)
        }
        collect_ec_expr(row_id_expr)
      }
      @ontology.Expr::Unary(_, inner) => collect_ec_expr(inner)
      @ontology.Expr::Binary(_, lhs, rhs) => {
        collect_ec_expr(lhs)
        collect_ec_expr(rhs)
      }
      @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
        collect_ec_expr(cond)
        collect_ec_expr(then_expr)
        collect_ec_expr(else_expr)
      }
      @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
        collect_ec_expr(col_expr)
        collect_ec_expr(fallback)
      }
      @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
        collect_ec_expr(lhs)
        collect_ec_expr(rhs)
      }
      @ontology.Expr::JsonObject(fields~) =>
        for kv in fields {
          collect_ec_expr(kv.1)
        }
      @ontology.Expr::InParam(expr~, ..)
      | @ontology.Expr::NotInParam(expr~, ..) => collect_ec_expr(expr)
      @ontology.Expr::StartsWith(expr~, prefix~) => {
        collect_ec_expr(expr)
        collect_ec_expr(prefix)
      }
      _ => ()
    }
  }
  fn collect_ec_stmt(stmt : @ontology.TransitionStmt) -> Unit {
    match stmt {
      @ontology.TransitionStmt::Skip
      | @ontology.TransitionStmt::Refuse(..)
      | @ontology.TransitionStmt::Delete(_) => ()
      @ontology.TransitionStmt::Patch(patches) =>
        for p in patches {
          match p.kind() {
            @ontology.FieldPatchKind::Set(expr~, ..) => collect_ec_expr(expr)
            @ontology.FieldPatchKind::AddDelta(delta~) => collect_ec_expr(delta)
            @ontology.FieldPatchKind::SetState(..) => ()
          }
        }
      @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
        collect_ec_expr(cond)
        collect_ec_stmt(then_branch)
        collect_ec_stmt(else_branch)
      }
      @ontology.TransitionStmt::KeyOrBornBranch(on_existing~, on_born~) => {
        collect_ec_stmt(on_existing)
        collect_ec_stmt(on_born)
      }
    }
  }
  collect_ec_stmt(body)
  match match_spec {
    @ontology.MatchSpec::MatchByColEq(extra_filter=Some(ef), ..) =>
      collect_ec_expr(ef)
    @ontology.MatchSpec::MatchBorn(id_expr~)
    | @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) => collect_ec_expr(id_expr)
    _ => ()
  }
  match order {
    Some(@ontology.OrderSpec::ArgOrder(expr~)) => collect_ec_expr(expr)
    _ => ()
  }
  match param_expr {
    Some(pe) => collect_ec_expr(pe)
    None => ()
  }
  ec_ents.sort_by(String::lexical_compare)

  // Verify every read column exists on its declared entity (except implicit `"id"` and `"_version"`).
  for rc in r_list {
    if rc.col != "id" && rc.col != "_version" && !ctx.columns.contains(rc) {
      raise PlanError::UnknownColumn(
        entity=rc.entity,
        col=rc.col,
        context="read:\{name}",
      )
    }
  }

  {
    uid,
    name,
    is_action,
    cause_ent,
    cause_state,
    cause_on_born,
    target_ent,
    match_spec,
    from_states,
    from_state_col,
    valid_from_states,
    valid_from_state_col,
    to_states: effects.to_states,
    born_to_states: effects.born_to_states,
    existing_to_states: effects.existing_to_states,
    shared_transition,
    w_cols: effects.w_cols,
    fact_init_cols: effects.fact_init_cols,
    effective_r_cols: ReadOnlyArray::from_array(r_list),
    entity_col_read_ents: ReadOnlyArray::from_array(ec_ents),
    pure_add: effects.pure_add && !is_pure_born && !is_key_or_born,
    deletes_row: effects.deletes_row,
    order,
    binding_ordinal,
    is_batch,
    param_expr,
  }
}

///|
/// Compiles a set of immutable open `SchemaModule`s into a closed-world `CompiledPlan`.
/// Performs all static validations (duplicate entities, single-source AST extraction,
/// `SharedTransition` non-override, Graph 1 acyclicity & closure, Graph 2 `Born|Enters`
/// Tarjan SCC common-root potential & `<= 64` bound, abstract layer collision/order checks
/// with dual-window SCC saturation, 4-condition isolation level derivation, `G_tbl` SCC
/// advisory gate planning, composite index synthesis, and diagnostic listing).
pub fn compile_modules(
  modules : Array[@ontology.SchemaModule],
) -> CompiledPlan raise PlanError {
  let ctx : CompileCtx = {
    entities: Map([]),
    entity_names: [],
    columns: Map([]),
    nullable_cols: Map([]),
    mutable_cols: Map([]),
    immediate_single_unique: Map([]),
    unique_constraints: [],
    neq_checks: Map([]),
    entity_states: Map([]),
    entity_state_cols: Map([]),
    state_col_states: Map([]),
    state_col_initial_states: Map([]),
    state_col_by_state: Map([]),
    derived_defs: Map([]),
    lookup_forward_active: Map([]),
    lookup_reverse_active: Map([]),
    all_gates: [],
    all_interactions: [],
    all_rules: [],
    all_queries: [],
    listing_items: [],
  }

  let entity_specs_list : Array[@ontology.EntitySpec] = []
  let all_policies : Array[@ontology.PolicySpec] = []
  let all_outboxes : Array[@ontology.OutboxDecl] = []
  let all_timers : Array[@ontology.TimerDecl] = []
  let all_external_processes : Array[@ontology.ExternalProcessDecl] = []

  // Pass 0a: Register entities, reject duplicates, index columns, checks, and initial mutable sets.
  for m in modules {
    for ent in m.entities {
      if ctx.entities.contains(ent.name()) {
        raise PlanError::DuplicateEntityDeclaration(entity=ent.name())
      }
      ctx.entities[ent.name()] = ent
      ctx.entity_names.push(ent.name())
      entity_specs_list.push(ent)
      if !ent.record_changes() {
        ctx.listing_items.push({
          category: "audit_disabled",
          subject: ent.name(),
          detail: "record_changes=false (column-level _Change_ auditing disabled by declaration)",
        })
      }
      for c in ent.columns() {
        if is_reserved_system_column_name(c.name) {
          raise PlanError::InvalidCauseTrigger(
            decl="entity:\{ent.name()}.\{c.name}",
            reason="column name '\{c.name}' on entity '\{ent.name()}' is reserved by the engine (id, _version, _erased, _kp_multiplicity, _timer_*, _ep_fence_*, _acc_*)",
          )
        }
        let cr = @ontology.ColRef::new(ent.name(), c.name)
        if ctx.columns.contains(cr) {
          raise PlanError::DuplicateColumnDeclaration(
            entity=ent.name(),
            col=c.name,
          )
        }
        // F-03: TextArray and IntArray are strictly parameter-only types (forbidden on physical tables).
        if is_array_param_type(c.value_type) {
          raise PlanError::InvalidCauseTrigger(
            decl="entity:\{ent.name()}.\{c.name}",
            reason="ColumnValueType::TextArray/IntArray are only allowed on ParamDecl, not on entity column '\{ent.name()}.\{c.name}'",
          )
        }
        // F-04: `is_blob_ref` is only allowed on Text columns with Personal or SecretPersonal sensitivity.
        if c.is_blob_ref {
          let sens_ok = match c.sensitivity {
            @ontology.FieldSensitivity::Personal(..)
            | @ontology.FieldSensitivity::SecretPersonal(..) => true
            @ontology.FieldSensitivity::Public
            | @ontology.FieldSensitivity::Secret => false
          }
          if c.value_type != @ontology.ColumnValueType::Text || !sens_ok {
            raise PlanError::InvalidPersonalSubjectPath(
              entity=ent.name(),
              col=c.name,
              subject_entity="",
              reason="is_blob_ref=true is only allowed on Text columns with Personal or SecretPersonal sensitivity",
            )
          }
        }
        ctx.columns[cr] = c
        if c.nullable {
          ctx.nullable_cols[cr] = true
        }
        match c.role {
          @ontology.ColumnRoleKind::Registered => ctx.mutable_cols[cr] = true
          @ontology.ColumnRoleKind::State(states~, initial_states~) => {
            if states.length() == 0 {
              raise PlanError::InvalidCauseTrigger(
                decl="entity:\{ent.name()}.\{c.name}",
                reason="State column must declare a non-empty states list",
              )
            }
            ctx.mutable_cols[cr] = true
            match ctx.entity_state_cols.get(ent.name()) {
              Some(arr) => arr.push(c.name)
              None => ctx.entity_state_cols[ent.name()] = [c.name]
            }
            let st_set : Map[String, Bool] = Map([])
            for st in states {
              match ctx.state_col_by_state.get((ent.name(), st)) {
                Some(prev_col) =>
                  if prev_col != c.name {
                    raise PlanError::InvalidCauseTrigger(
                      decl="entity:\{ent.name()}.\{c.name}",
                      reason="duplicate state literal '\{st}' across State columns '\{prev_col}' and '\{c.name}' on entity '\{ent.name()}'",
                    )
                  }
                None => ctx.state_col_by_state[(ent.name(), st)] = c.name
              }
              st_set[st] = true
              add_state_to_entity(ctx, ent.name(), st)
            }
            let init_set : Map[String, Bool] = Map([])
            for st in initial_states {
              if !st_set.contains(st) {
                raise PlanError::InvalidCauseTrigger(
                  decl="entity:\{ent.name()}.\{c.name}",
                  reason="initial_state '\{st}' is not declared in states of '\{ent.name()}.\{c.name}'",
                )
              }
              init_set[st] = true
            }
            ctx.state_col_states[(ent.name(), c.name)] = st_set
            ctx.state_col_initial_states[(ent.name(), c.name)] = init_set
          }
          _ => ()
        }
        match c.sensitivity {
          @ontology.FieldSensitivity::Public =>
            ctx.listing_items.push({
              category: "sensitivity_unmarked",
              subject: "\{ent.name()}.\{c.name}",
              detail: "public (opt-in sensitivity unmarked)",
            })
          @ontology.FieldSensitivity::Secret
          | @ontology.FieldSensitivity::Personal(..)
          | @ontology.FieldSensitivity::SecretPersonal(..) => ()
        }
      }
      for chk in ent.checks() {
        match chk {
          @ontology.CheckConstraint::NeqCols(name=chk_name, col_a~, col_b~) => {
            if !ctx.columns.contains(@ontology.ColRef::new(ent.name(), col_a)) {
              raise PlanError::UnknownColumn(
                entity=ent.name(),
                col=col_a,
                context="check_constraint:\{chk_name}",
              )
            }
            if !ctx.columns.contains(@ontology.ColRef::new(ent.name(), col_b)) {
              raise PlanError::UnknownColumn(
                entity=ent.name(),
                col=col_b,
                context="check_constraint:\{chk_name}",
              )
            }
            ctx.neq_checks[(ent.name(), col_a, col_b)] = true
            ctx.neq_checks[(ent.name(), col_b, col_a)] = true
          }
          @ontology.CheckConstraint::Predicate(..) =>
            // Validated after Pass 0a finishes indexing all entities and columns (`R3-A-03`).
            ()
        }
      }
      for g in ent.gates() {
        if g.owner_id() != ent.owner_id() {
          raise PlanError::OwnerMismatch(
            entity=ent.name(),
            expected_owner_id=ent.owner_id(),
            actual_owner_id=g.owner_id(),
          )
        }
        let ent_st_map = ctx.entity_states.get(ent.name()).unwrap_or(Map([]))
        if !ent_st_map.contains(g.entered_state()) {
          raise PlanError::InvalidCauseTrigger(
            decl="gate:\{ent.name()}.\{g.name()}",
            reason="GateDecl entered_state '\{g.entered_state()}' is not declared on entity '\{ent.name()}'",
          )
        }
        ctx.all_gates.push(g)
      }
    }
    for inter in m.interactions {
      ctx.all_interactions.push(inter)
    }
    for r in m.cascade_rules {
      ctx.all_rules.push(r)
    }
    for q in m.queries {
      ctx.all_queries.push(q)
    }
    for pol in m.policies {
      all_policies.push(pol)
    }
    for ob in m.outboxes {
      all_outboxes.push(ob)
    }
    for tm in m.timers {
      all_timers.push(tm)
    }
    for ep in m.external_processes {
      all_external_processes.push(ep)
    }
  }
  ctx.entity_names.sort_by(String::lexical_compare)

  // Validate CheckConstraint::Predicate and GateDecl.predicate after all entities and columns
  // across all modules are indexed (`R3-A-03`, `R2-A-04`).
  for ent_name in ctx.entity_names {
    let ent = ctx.entities[ent_name]
    for chk in ent.checks() {
      match chk {
        @ontology.CheckConstraint::Predicate(name=chk_name, expr~) =>
          validate_check_predicate_expr(ctx, ent_name, chk_name, expr)
        @ontology.CheckConstraint::NeqCols(..) => ()
      }
    }
  }
  for g in ctx.all_gates {
    validate_gate_predicate_expr(ctx, g.entity(), g.name(), g.predicate())
  }

  // Pass 0b: Classify UniqueConstraints (ImmediateImmutable vs DeferredMutable) and validate PartialUnique (`F-01`).
  for ent_name in ctx.entity_names {
    let ent = ctx.entities[ent_name]
    for uq in ent.uniques() {
      let (uq_name, uq_cols, is_sym, partial_where) = match uq {
        @ontology.UniqueConstraint::UniqueCols(name~, cols~) =>
          (name, cols, false, None)
        @ontology.UniqueConstraint::SymmetricUnique(name~, col_a~, col_b~) =>
          (name, ReadOnlyArray::from_array([col_a, col_b]), true, None)
        @ontology.UniqueConstraint::PartialUnique(name~, cols~, where_expr~) => {
          if cols.length() == 0 {
            raise PlanError::InvalidCauseTrigger(
              decl="partial_unique:\{ent_name}.\{name}",
              reason="PartialUnique constraint '\{name}' must declare at least one column",
            )
          }
          let seen_c : Map[String, Bool] = Map([])
          for col in cols {
            if seen_c.contains(col) {
              raise PlanError::InvalidCauseTrigger(
                decl="partial_unique:\{ent_name}.\{name}",
                reason="PartialUnique constraint '\{name}' contains duplicate column '\{col}'",
              )
            }
            seen_c[col] = true
          }
          validate_partial_unique_where_expr(ctx, ent_name, name, where_expr)
          (name, cols, false, Some(where_expr))
        }
      }
      let mut all_imm = uq_cols.length() > 0 && partial_where is None
      for col in uq_cols {
        let cr = @ontology.ColRef::new(ent_name, col)
        if !ctx.columns.contains(cr) {
          raise PlanError::UnknownColumn(
            entity=ent_name,
            col~,
            context="unique_constraint:\{uq_name}",
          )
        }
        if !is_immutable_non_null_col(ctx, ent_name, col) {
          all_imm = false
        }
      }
      let mode = if all_imm {
        UniqueMode::ImmediateImmutable
      } else {
        UniqueMode::DeferredMutable
      }
      if mode == UniqueMode::ImmediateImmutable &&
        partial_where is None &&
        uq_cols.length() == 1 {
        ctx.immediate_single_unique[@ontology.ColRef::new(ent_name, uq_cols[0])] = true
      }
      ctx.unique_constraints.push({
        name: uq_name,
        entity: ent_name,
        cols: uq_cols,
        is_symmetric: is_sym,
        partial_where,
        mode,
      })
    }
  }

  // Pass 0c: Validate ForeignKeyConstraints (parent_ref_col MUST be immediate immutable unique or "id").
  for ent_name in ctx.entity_names {
    let ent = ctx.entities[ent_name]
    for fk in ent.foreign_keys() {
      if !ctx.entities.contains(fk.target_entity) {
        raise PlanError::UnknownEntity(
          entity=fk.target_entity,
          context="foreign_key:\{fk.name}",
        )
      }
      if !ctx.columns.contains(@ontology.ColRef::new(ent_name, fk.child_fk_col)) {
        raise PlanError::UnknownColumn(
          entity=ent_name,
          col=fk.child_fk_col,
          context="foreign_key:\{fk.name}",
        )
      }
      if !is_valid_fk_parent_col(ctx, fk.target_entity, fk.parent_ref_col) {
        raise PlanError::MutableUniqueCannotBeFkTarget(
          entity=fk.target_entity,
          col=fk.parent_ref_col,
          context="foreign_key:\{fk.name}",
        )
      }
    }
  }

  // Pass 1: Normalize and validate all CascadeRuleDecls and Interaction ActionDecls.
  let shared_tag_registry : Map[Int32, (String?, String?)] = Map([])
  let norm_rules : Array[NormDecl] = []
  let rule_by_uid : Map[String, @ontology.CascadeRuleDecl] = Map([])
  let all_norm_decls : Array[NormDecl] = []
  let entity_order_family : Map[String, (OrderTypeFamily, String)] = Map([])

  for r_idx = 0; r_idx < ctx.all_rules.length(); r_idx = r_idx + 1 {
    let r = ctx.all_rules[r_idx]
    let uid = "rule:\{r_idx}:\{r.name()}"
    rule_by_uid[uid] = r
    let nr = normalize_and_validate_decl(
      ctx,
      uid,
      r.name(),
      false,
      r.cause_ent(),
      r.cause_state(),
      r.cause_on_born(),
      r.owner_id(),
      r.target_ent(),
      r.match_spec(),
      r.from_states(),
      r.valid_from_states(),
      r.transition_tag(),
      r.reached_state(),
      r.shared_transition(),
      r.shared_claims(),
      r.body(),
      r.order(),
      r.binding_ordinal(),
      false,
      r.param_expr(),
      r.from_birth_handle(),
      shared_tag_registry,
    )
    check_and_record_entity_order_family(
      ctx,
      entity_order_family,
      r.target_ent(),
      r.cause_ent(),
      r.name(),
      r.order(),
      Map([]),
    )
    if !nr.pure_born() {
      for wc in nr.w_cols {
        ctx.mutable_cols[wc] = true
      }
    }
    norm_rules.push(nr)
    all_norm_decls.push(nr)
  }

  let interaction_norm_actions : Array[Array[NormDecl]] = []
  for i_idx = 0; i_idx < ctx.all_interactions.length(); i_idx = i_idx + 1 {
    let inter = ctx.all_interactions[i_idx]
    // Validate Secret column projection prohibition in OutcomeSpec.
    match inter.outcome {
      @ontology.OutcomeSpec::Projected(entity~, cols~) =>
        for pcol in cols {
          let cr = @ontology.ColRef::new(pcol.entity(), pcol.col())
          match ctx.columns.get(cr) {
            Some(cdecl) =>
              match cdecl.sensitivity {
                @ontology.FieldSensitivity::Secret
                | @ontology.FieldSensitivity::SecretPersonal(..) =>
                  raise PlanError::SecretColumnProjectionForbidden(
                    context="interaction_outcome:\{inter.name}",
                    entity~,
                    col=pcol.col(),
                  )
                @ontology.FieldSensitivity::Public
                | @ontology.FieldSensitivity::Personal(..) => ()
              }
            None => ()
          }
        }
      _ => ()
    }
    let inter_param_types : Map[String, @ontology.ColumnValueType] = Map([])
    for p in inter.params {
      inter_param_types[p.name] = p.value_type
    }
    let acts : Array[NormDecl] = []
    for a_idx = 0; a_idx < inter.actions.length(); a_idx = a_idx + 1 {
      let a = inter.actions[a_idx]
      let na = normalize_and_validate_decl(
        ctx,
        "act:\{i_idx}:\{a_idx}:\{a.name()}",
        a.name(),
        true,
        "",
        "",
        false,
        a.owner_id(),
        a.target_ent(),
        a.match_spec(),
        a.from_states(),
        a.valid_from_states(),
        a.transition_tag(),
        a.reached_state(),
        a.shared_transition(),
        a.shared_claims(),
        a.body(),
        a.order(),
        a.binding_ordinal(),
        a.is_batch(),
        a.param_expr(),
        a.from_birth_handle(),
        shared_tag_registry,
        on_zero_match_refuse=a.on_zero_match_refuse(),
        param_types=inter_param_types,
      )
      check_and_record_entity_order_family(
        ctx,
        entity_order_family,
        a.target_ent(),
        "",
        a.name(),
        a.order(),
        inter_param_types,
      )
      if !na.pure_born() {
        for wc in na.w_cols {
          ctx.mutable_cols[wc] = true
        }
      }
      acts.push(na)
      all_norm_decls.push(na)
    }
    interaction_norm_actions.push(acts)
  }

  // Build complete set of declared interaction names (user interactions + synthetic timer interactions)
  let known_interactions : Map[String, Bool] = Map([])
  for inter in ctx.all_interactions {
    known_interactions[inter.name] = true
  }
  for tm in all_timers {
    if tm.target_action is Some(_) && tm.name.length() > 0 {
      known_interactions["__timer__:\{tm.name}"] = true
    }
  }

  // Validate declarative transactional Outboxes, column-fenced Timers, & fenced ExternalProcesses
  let compiled_outboxes = validate_outboxes(
    ctx, all_outboxes, all_policies, known_interactions,
  )
  let (timer_targets, compiled_timers) = validate_timers(
    ctx, all_timers, shared_tag_registry,
  )
  let compiled_external_processes = validate_external_processes(
    ctx, all_external_processes, all_policies, known_interactions,
  )
  for tt in timer_targets {
    match tt.synthetic {
      Some((_, norm_act)) => {
        check_and_record_entity_order_family(
          ctx,
          entity_order_family,
          norm_act.target_ent,
          "",
          norm_act.name,
          norm_act.order,
          Map([]),
        )
        if !norm_act.pure_born() {
          for wc in norm_act.w_cols {
            ctx.mutable_cols[wc] = true
          }
        }
        all_norm_decls.push(norm_act)
      }
      None => ()
    }
  }

  // Build cross-database erasure plans first so `subject_entities` is available to Q5 `IsLive`
  // Fail-Closed validation, then validate vector indexes, policies, OutcomeSpecs, QuerySpecs,
  // Graph 1 derived sensitivity/visibility inheritance (`O1`), and `L_pc` privacy flows (`Q11`/`O2`).
  let erasure_plans = build_subject_erasure_plans(ctx)
  // `F-06` (`L-04`): Statically forbid physical row deletion on any `subject_entity` or
  // `subject_path` / descendant intermediate hop entity relied upon by `SubjectErasurePlan`
  // (including single-hop conventions without explicit physical FK) so `erase_subject` can
  // never lose reachability to child PII.
  let protected_erasure_ents : Map[String, String] = Map([])
  for ep in erasure_plans {
    if !protected_erasure_ents.contains(ep.subject_entity) {
      protected_erasure_ents[ep.subject_entity] = "subject_entity of SubjectErasurePlan('\{ep.subject_entity}')"
    }
    for tgt in ep.targets {
      for hop in tgt.path_hops {
        if !protected_erasure_ents.contains(hop.to_entity) {
          protected_erasure_ents[hop.to_entity] = "subject_path hop target of '\{tgt.entity}' in SubjectErasurePlan('\{ep.subject_entity}')"
        }
      }
    }
    for dpath in ep.guarded_descendant_paths {
      for hop in dpath {
        if !protected_erasure_ents.contains(hop.to_entity) {
          protected_erasure_ents[hop.to_entity] = "descendant path hop target in SubjectErasurePlan('\{ep.subject_entity}')"
        }
      }
    }
  }
  for d in all_norm_decls {
    if d.deletes_row {
      match protected_erasure_ents.get(d.target_ent) {
        Some(why) =>
          raise PlanError::DeleteForbidden(
            decl=d.name,
            entity=d.target_ent,
            reason="cannot delete entity '\{d.target_ent}' because it is depended on as \{why}",
          )
        None => ()
      }
    }
  }
  let subject_entities : Array[String] = []
  for ep in erasure_plans {
    subject_entities.push(ep.subject_entity)
  }
  validate_vector_indexes_policies_and_outcomes(
    ctx, all_policies, subject_entities,
  )
  let compiled_queries = validate_and_compile_queries(ctx, all_policies)

  // Pass 2: Graph 1 derived column acyclicity, `O1` sensitivity/visibility inheritance, & multi-hop closure.
  let (derived_graph, _, closure_map) = validate_and_build_graph1(
    ctx, all_policies,
  )
  // Pass 2b (`D-06.5`): Refine Lookup write/lock graph edge directionality (forward vs reverse active).
  populate_lookup_edge_activity(ctx, all_norm_decls, closure_map)
  // `R3-A-10` defense-in-depth: ensure after Graph-1 indexing that no KeyedProjection host has explicit Delete.
  for d in all_norm_decls {
    if d.deletes_row {
      for cr, def in ctx.derived_defs {
        if cr.entity == d.target_ent {
          match def {
            @ontology.DerivedDef::KeyedProjection(..) =>
              raise PlanError::DeleteForbidden(
                decl=d.name,
                entity=d.target_ent,
                reason="cannot explicitly delete from KeyedProjection host entity '\{d.target_ent}'",
              )
            _ => ()
          }
        }
      }
    }
  }
  validate_all_interactions_privacy_flow(
    ctx, all_policies, closure_map, timer_targets, all_outboxes, all_timers, all_external_processes,
  )

  // Pass 3: Graph 2 first-class `Born | Enters` cascade graph, Tarjan SCC potential & <= 64 bound.
  let (cascade_graph_base, scc_infos) = build_and_validate_graph2(
    ctx, all_norm_decls, norm_rules,
  )

  // Pass 4: Per-interaction abstract layer simulation, dual-window SCC saturation, & collision/order checks.
  let interaction_layer_plans : Array[Array[CompiledLayerPlan]] = []
  let interaction_layer_decls : Array[Array[Array[NormDecl]]] = []
  let interaction_checks_visited : Array[Int32] = []
  let interaction_touched : Array[Array[String]] = []
  let interaction_reachable_rules : Array[Array[NormDecl]] = []
  let mut total_checks = 0

  for i_idx = 0; i_idx < ctx.all_interactions.length(); i_idx = i_idx + 1 {
    let (lplans, visited, touched, reach_rules, ldecls) = simulate_interaction_layers(
      ctx,
      interaction_norm_actions[i_idx],
      norm_rules,
      scc_infos,
      cascade_graph_base.max_layers,
      closure_map,
    )
    // `R3-A-07` & Issue #74: Validate reachable cascade rules' MatchByColEq(ParamScalar),
    // match_spec expressions, order, param_expr, and body expressions against this interaction's param types.
    let inter_pt : Map[String, @ontology.ColumnValueType] = Map([])
    for p in ctx.all_interactions[i_idx].params {
      inter_pt[p.name] = p.value_type
    }
    for rr in reach_rules {
      match rule_by_uid.get(rr.uid) {
        Some(rule) => {
          validate_cascade_rule_params(
            ctx,
            rule,
            "\{ctx.all_interactions[i_idx].name}:\{rr.name}",
            inter_pt,
          )
          check_and_record_entity_order_family(
            ctx,
            entity_order_family,
            rule.target_ent(),
            rule.cause_ent(),
            rule.name(),
            rule.order(),
            inter_pt,
          )
        }
        None => ()
      }
    }
    interaction_layer_plans.push(lplans)
    interaction_layer_decls.push(ldecls)
    interaction_checks_visited.push(visited)
    interaction_touched.push(touched)
    interaction_reachable_rules.push(reach_rules)
    total_checks = total_checks + visited
  }

  // Pass 4b: Simulate synthetic timer target actions through the exact same layered collision/SCC checker.
  let timer_syn_layers : Map[String, Array[CompiledLayerPlan]] = Map([])
  let timer_syn_layer_decls : Map[String, Array[Array[NormDecl]]] = Map([])
  let timer_syn_checks : Map[String, Int32] = Map([])
  let timer_syn_touched : Map[String, Array[String]] = Map([])
  let timer_syn_reach : Map[String, Array[NormDecl]] = Map([])
  for tt in timer_targets {
    match tt.synthetic {
      Some((_, norm_act)) => {
        let (lplans, visited, touched, reach_rules, ldecls) = simulate_interaction_layers(
          ctx,
          [norm_act],
          norm_rules,
          scc_infos,
          cascade_graph_base.max_layers,
          closure_map,
        )
        let empty_pt : Map[String, @ontology.ColumnValueType] = Map([])
        for rr in reach_rules {
          match rule_by_uid.get(rr.uid) {
            Some(rule) =>
              validate_cascade_rule_params(
                ctx,
                rule,
                "__timer__:\{tt.timer_name}:\{rr.name}",
                empty_pt,
              )
            None => ()
          }
        }
        timer_syn_layers[tt.timer_name] = lplans
        timer_syn_layer_decls[tt.timer_name] = ldecls
        timer_syn_checks[tt.timer_name] = visited
        timer_syn_touched[tt.timer_name] = touched
        timer_syn_reach[tt.timer_name] = reach_rules
        total_checks = total_checks + visited
      }
      None => ()
    }
  }

  let cascade_graph : CascadeGraphPlan = {
    max_layers: cascade_graph_base.max_layers,
    sccs: cascade_graph_base.sccs,
    total_static_checks_visited: total_checks,
  }

  // Pass 5: Table-level lock/write graph `G_tbl` & SCC advisory gates (`D-03`, `N-04`, `D-06.5`).
  // Consumes `CompiledLayerPlan.lock_footprint` directly as the single source of truth.
  let inter_caller_locked : Array[Array[String]] = []
  let inter_lock_specs : Array[InteractionLockSpec] = []
  let inter_idx_by_name : Map[String, Int32] = Map([])
  for i_idx = 0; i_idx < ctx.all_interactions.length(); i_idx = i_idx + 1 {
    let inter = ctx.all_interactions[i_idx]
    inter_idx_by_name[inter.name] = i_idx
    let cp_locked = if inter.reverify_caller_in_tx {
      collect_interaction_caller_locked_entities(inter)
    } else {
      []
    }
    inter_caller_locked.push(cp_locked)
    let fps : Array[ReadOnlyArray[String]] = []
    for lp in interaction_layer_plans[i_idx] {
      fps.push(lp.lock_footprint)
    }
    inter_lock_specs.push({
      caller_locked_ents: cp_locked,
      layer_footprints: fps,
      layer_decls: interaction_layer_decls[i_idx],
    })
  }
  for tt in timer_targets {
    match tt.synthetic {
      Some(_) => {
        let fps : Array[ReadOnlyArray[String]] = []
        for lp in timer_syn_layers.get(tt.timer_name).unwrap_or([]) {
          fps.push(lp.lock_footprint)
        }
        inter_lock_specs.push({
          caller_locked_ents: [],
          layer_footprints: fps,
          layer_decls: timer_syn_layer_decls.get(tt.timer_name).unwrap_or([]),
        })
      }
      None => ()
    }
  }

  // Host row is locked BEFORE Layer 0 executes in `fire_due_timer` & `settle_external_process`,
  // so `host_entity` precedes every distinct entity in Layer 0's lock footprint (`DEF-C4-01`),
  // AND any cross-row touch of `host_entity` in Layer 0 emits `(host_entity, host_entity)` (`R2-B-02`).
  let host_prelock_edges : Array[(String, String)] = []
  fn l0_touches_host_cross_row(
    host_ent : String,
    l0_decls : Array[NormDecl],
  ) -> Bool {
    let other_decls : Array[NormDecl] = []
    for d in l0_decls {
      if d.entity_col_read_ents.contains(host_ent) {
        return true
      }
      if d.to_states.length() > 0 {
        for g in ctx.all_gates {
          if g.entity() == d.target_ent {
            let mut activated = false
            for ts in d.to_states {
              if ts == g.entered_state() {
                activated = true
                break
              }
            }
            if activated {
              for cr in @ontology.extract_expr_reads(g.predicate()) {
                if cr.entity == host_ent &&
                  @ontology.expr_has_cross_row_or_entity_read(
                    g.predicate(),
                    d.target_ent,
                  ) {
                  return true
                }
              }
            }
          }
        }
      }
      if d.target_ent != host_ent {
        other_decls.push(d)
      }
    }
    if other_decls.length() > 0 {
      let other_fp = compute_layer_lock_footprint(ctx, closure_map, other_decls)
      if other_fp.contains(host_ent) {
        return true
      }
    }
    false
  }
  let timer_by_name : Map[String, @ontology.TimerDecl] = Map([])
  for tm in all_timers {
    timer_by_name[tm.name] = tm
  }
  for tt in timer_targets {
    match timer_by_name.get(tt.timer_name) {
      Some(tm) => {
        let (l0_fp, l0_decls) : (ReadOnlyArray[String], Array[NormDecl]) = match
          tt.synthetic {
          Some(_) => {
            let lps = timer_syn_layers.get(tt.timer_name).unwrap_or([])
            let lds = timer_syn_layer_decls.get(tt.timer_name).unwrap_or([])
            let fp = if lps.length() > 0 {
              lps[0].lock_footprint
            } else {
              ReadOnlyArray::from_array([])
            }
            let ds = if lds.length() > 0 { lds[0] } else { [] }
            (fp, ds)
          }
          None =>
            match tt.existing_inter_idx {
              Some(i_idx) => {
                let fp = if interaction_layer_plans[i_idx].length() > 0 {
                  interaction_layer_plans[i_idx][0].lock_footprint
                } else {
                  ReadOnlyArray::from_array([])
                }
                let ds = if interaction_layer_decls[i_idx].length() > 0 {
                  interaction_layer_decls[i_idx][0]
                } else {
                  []
                }
                (fp, ds)
              }
              None => (ReadOnlyArray::from_array([]), [])
            }
        }
        for e in l0_fp {
          if e != tm.host_entity {
            host_prelock_edges.push((tm.host_entity, e))
          } else if l0_touches_host_cross_row(tm.host_entity, l0_decls) {
            host_prelock_edges.push((tm.host_entity, tm.host_entity))
          }
        }
      }
      None => ()
    }
  }
  for ep in all_external_processes {
    for
      opt_nm in [
        ep.on_success_interaction,
        ep.on_failure_interaction,
        ep.on_late_success_interaction,
      ] {
      match opt_nm {
        Some(nm) =>
          match inter_idx_by_name.get(nm) {
            Some(i_idx) =>
              if interaction_layer_plans[i_idx].length() > 0 {
                let l0_fp = interaction_layer_plans[i_idx][0].lock_footprint
                let l0_decls = if interaction_layer_decls[i_idx].length() > 0 {
                  interaction_layer_decls[i_idx][0]
                } else {
                  []
                }
                for e in l0_fp {
                  if e != ep.host_entity {
                    host_prelock_edges.push((ep.host_entity, e))
                  } else if l0_touches_host_cross_row(ep.host_entity, l0_decls) {
                    host_prelock_edges.push((ep.host_entity, ep.host_entity))
                  }
                }
              }
            None => ()
          }
        None => ()
      }
    }
  }

  let (table_write_graph, _, self_reverse_loop) = build_table_write_graph(
    ctx, closure_map, norm_rules, inter_lock_specs, host_prelock_edges,
  )

  // Precompute per-interaction & synthetic timer SCC gates and erasure gates (`D-06.2`: include
  // all read/write entities such as `IsLive`/`IsLiveEntity`/`Has`/hooks in erasure gate coverage).
  let inter_req_scc_gates : Array[Array[Int64]] = []
  let inter_req_erasure_gates : Array[Array[Int64]] = []
  for i_idx = 0; i_idx < ctx.all_interactions.length(); i_idx = i_idx + 1 {
    let inter = ctx.all_interactions[i_idx]
    let locked_reads : Array[String] = inter_caller_locked[i_idx].copy()
    for lp in interaction_layer_plans[i_idx] {
      for e in lp.lock_footprint {
        if !locked_reads.contains(e) {
          locked_reads.push(e)
        }
      }
    }
    let req_gates = compute_required_scc_gates(
      ctx,
      interaction_touched[i_idx],
      locked_reads,
      table_write_graph,
      self_reverse_loop,
    )
    let erasure_reads = locked_reads.copy()
    let (rw_r, rw_w) = collect_full_rw_sets(
      ctx,
      subject_entities,
      closure_map,
      inter.name,
      Some(inter),
      interaction_norm_actions[i_idx],
      interaction_reachable_rules[i_idx],
      all_policies,
      all_outboxes,
      all_timers,
      all_external_processes,
    )
    for cr, _ in rw_r {
      if !erasure_reads.contains(cr.entity) {
        erasure_reads.push(cr.entity)
      }
    }
    for cr, _ in rw_w {
      if !erasure_reads.contains(cr.entity) {
        erasure_reads.push(cr.entity)
      }
    }
    let req_erasure_gates = compute_required_erasure_gates(
      ctx,
      interaction_touched[i_idx],
      erasure_reads,
      erasure_plans,
    )
    inter_req_scc_gates.push(req_gates)
    inter_req_erasure_gates.push(req_erasure_gates)
  }

  let timer_syn_req_scc_gates : Map[String, Array[Int64]] = Map([])
  let timer_syn_req_erasure_gates : Map[String, Array[Int64]] = Map([])
  for tt in timer_targets {
    match tt.synthetic {
      Some((syn_inter, norm_act)) => {
        let touched = timer_syn_touched.get(tt.timer_name).unwrap_or([])
        let timer_reads : Array[String] = []
        for lp in timer_syn_layers.get(tt.timer_name).unwrap_or([]) {
          for e in lp.lock_footprint {
            if !timer_reads.contains(e) {
              timer_reads.push(e)
            }
          }
        }
        let req_gates = compute_required_scc_gates(
          ctx, touched, timer_reads, table_write_graph, self_reverse_loop,
        )
        let timer_erasure_reads = timer_reads.copy()
        let (tr_r, tr_w) = collect_full_rw_sets(
          ctx,
          subject_entities,
          closure_map,
          syn_inter.name,
          Some(syn_inter),
          [norm_act],
          timer_syn_reach.get(tt.timer_name).unwrap_or([]),
          all_policies,
          all_outboxes,
          all_timers,
          all_external_processes,
        )
        for cr, _ in tr_r {
          if !timer_erasure_reads.contains(cr.entity) {
            timer_erasure_reads.push(cr.entity)
          }
        }
        for cr, _ in tr_w {
          if !timer_erasure_reads.contains(cr.entity) {
            timer_erasure_reads.push(cr.entity)
          }
        }
        match timer_by_name.get(tt.timer_name) {
          Some(tm) => {
            if !timer_erasure_reads.contains(tm.host_entity) {
              timer_erasure_reads.push(tm.host_entity)
            }
            match tm.causal_root_entity {
              Some(re) =>
                if !timer_erasure_reads.contains(re) {
                  timer_erasure_reads.push(re)
                }
              None => ()
            }
          }
          None => ()
        }
        let req_erasure_gates = compute_required_erasure_gates(
          ctx, touched, timer_erasure_reads, erasure_plans,
        )
        timer_syn_req_scc_gates[tt.timer_name] = req_gates
        timer_syn_req_erasure_gates[tt.timer_name] = req_erasure_gates
      }
      None => ()
    }
  }

  // Pass 6: Complete `WW ∪ RW ∪ WR` conflict groups, `_Gate_Erasure_` mechanical isolation check,
  // two-level group gates, unified `G_tbl` exclusive prelocks (`N-04`), & two-layer Fail-Closed
  // D.1–D.7 isolation derivation (`D-06`, `D-07`, `D-08`, `D-11`).
  let (conflict_groups, concurrency_outcomes, syn_timer_group_ids) = derive_concurrency_and_isolation_plan(
    ctx, subject_entities, erasure_plans, all_norm_decls, interaction_norm_actions,
    interaction_layer_plans, interaction_reachable_rules, rule_by_uid, closure_map,
    table_write_graph, self_reverse_loop, timer_targets, timer_syn_reach, all_policies,
    all_outboxes, all_timers, all_external_processes, inter_req_erasure_gates, timer_syn_req_erasure_gates,
  )

  let compiled_interactions : Array[CompiledInteractionPlan] = []
  for i_idx = 0; i_idx < ctx.all_interactions.length(); i_idx = i_idx + 1 {
    let inter = ctx.all_interactions[i_idx]
    let co = concurrency_outcomes[i_idx]
    compiled_interactions.push({
      name: inter.name,
      isolation: co.isolation,
      max_layers: cascade_graph.max_layers,
      static_checks_visited: interaction_checks_visited[i_idx],
      layers: ReadOnlyArray::from_array(interaction_layer_plans[i_idx]),
      touched_entities: ReadOnlyArray::from_array(interaction_touched[i_idx]),
      required_scc_gates: ReadOnlyArray::from_array(inter_req_scc_gates[i_idx]),
      required_erasure_gates: ReadOnlyArray::from_array(
        inter_req_erasure_gates[i_idx],
      ),
      conflict_group_id: co.conflict_group_id,
      group_gate_mode: co.group_gate_mode,
      unified_prelocks: co.unified_prelocks,
      requires_step2_runtime_protocol: co.requires_step2_runtime_protocol,
    })
  }

  // Build compiled timer interaction bindings (either synthetic target_action or existing interaction)
  let timer_inter_decls : Array[(String, @ontology.InteractionDecl)] = []
  let timer_inter_plans : Array[(String, CompiledInteractionPlan)] = []
  for tt in timer_targets {
    match tt.synthetic {
      Some((syn_inter, _)) => {
        let touched = timer_syn_touched.get(tt.timer_name).unwrap_or([])
        let req_gates = timer_syn_req_scc_gates.get(tt.timer_name).unwrap_or([])
        let req_erasure_gates = timer_syn_req_erasure_gates
          .get(tt.timer_name)
          .unwrap_or([])
        let plan_item : CompiledInteractionPlan = {
          name: syn_inter.name,
          isolation: IsolationLevel::Serializable,
          max_layers: cascade_graph.max_layers,
          static_checks_visited: timer_syn_checks
          .get(tt.timer_name)
          .unwrap_or(0),
          layers: ReadOnlyArray::from_array(
            timer_syn_layers.get(tt.timer_name).unwrap_or([]),
          ),
          touched_entities: ReadOnlyArray::from_array(touched),
          required_scc_gates: ReadOnlyArray::from_array(req_gates),
          required_erasure_gates: ReadOnlyArray::from_array(req_erasure_gates),
          conflict_group_id: syn_timer_group_ids
          .get(tt.timer_name)
          .unwrap_or(-1),
          group_gate_mode: GroupGateMode::NoGate,
          unified_prelocks: ReadOnlyArray::from_array([]),
          requires_step2_runtime_protocol: false,
        }
        timer_inter_decls.push((tt.timer_name, syn_inter))
        timer_inter_plans.push((tt.timer_name, plan_item))
      }
      None =>
        match tt.existing_inter_idx {
          Some(i_idx) => {
            timer_inter_decls.push((tt.timer_name, ctx.all_interactions[i_idx]))
            timer_inter_plans.push(
              (tt.timer_name, compiled_interactions[i_idx]),
            )
          }
          None => ()
        }
    }
  }

  // Pass 7: Automatic composite index synthesis.
  let indexes = synthesize_indexes(
    ctx, all_norm_decls, compiled_queries, all_outboxes, all_timers, all_external_processes,
  )

  // Pass 8: Additional non-blocking listing diagnostics (unequal-depth diamonds, cross-derived reads, WAR cycles, mixed fold+set).
  for entry in derived_graph.direct_deps {
    let dn = entry.0
    for dep in entry.1 {
      if ctx.derived_defs.contains(dep) {
        ctx.listing_items.push({
          category: "cross_derived_read",
          subject: "\{dn.entity}.\{dn.col}",
          detail: "reads derived column \{dep.entity}.\{dep.col}",
        })
      }
    }
  }
  for i_idx = 0; i_idx < compiled_interactions.length(); i_idx = i_idx + 1 {
    let ip = compiled_interactions[i_idx]
    let target_first_layer : Map[String, Int32] = Map([])
    for lp in ip.layers {
      if lp.has_cross_table_war_cycle {
        ctx.listing_items.push({
          category: "war_cycle_sibling_cte",
          subject: "\{ip.name}:layer_\{lp.layer_index}",
          detail: "cross-table mutual read-write cycle compiled to PostgreSQL 18 sibling CTEs sharing s0",
        })
      }
      if lp.mixed_fold_set_entities.length() > 0 {
        ctx.listing_items.push({
          category: "mixed_fold_set_publish",
          subject: "\{ip.name}:layer_\{lp.layer_index}",
          detail: "entities \{lp.mixed_fold_set_entities.length()} use _FoldStage_<Entity> single-publish merge",
        })
      }
      for ent in lp.set_entities {
        match target_first_layer.get(ent) {
          None => target_first_layer[ent] = lp.layer_index
          Some(prev_l) =>
            if prev_l != lp.layer_index {
              ctx.listing_items.push({
                category: "unequal_depth_convergence",
                subject: "\{ip.name}:\{ent}",
                detail: "target entity reached at distinct layers \{prev_l} and \{lp.layer_index}",
              })
            }
        }
      }
    }
  }

  {
    seal_version: 1,
    entities: ReadOnlyArray::from_array(entity_specs_list),
    cascade_rules: ReadOnlyArray::from_array(ctx.all_rules),
    interaction_decls: ReadOnlyArray::from_array(ctx.all_interactions),
    policies: ReadOnlyArray::from_array(all_policies),
    queries: ReadOnlyArray::from_array(ctx.all_queries),
    outboxes: ReadOnlyArray::from_array(all_outboxes),
    timers: ReadOnlyArray::from_array(all_timers),
    external_processes: ReadOnlyArray::from_array(all_external_processes),
    compiled_outboxes: ReadOnlyArray::from_array(compiled_outboxes),
    compiled_timers: ReadOnlyArray::from_array(compiled_timers),
    compiled_external_processes: ReadOnlyArray::from_array(
      compiled_external_processes,
    ),
    unique_constraints: ReadOnlyArray::from_array(ctx.unique_constraints),
    indexes: ReadOnlyArray::from_array(indexes),
    derived_graph,
    cascade_graph,
    table_write_graph,
    conflict_groups: ReadOnlyArray::from_array(conflict_groups),
    interactions: ReadOnlyArray::from_array(compiled_interactions),
    timer_interaction_decls: ReadOnlyArray::from_array(timer_inter_decls),
    timer_interaction_plans: ReadOnlyArray::from_array(timer_inter_plans),
    compiled_queries: ReadOnlyArray::from_array(compiled_queries),
    erasure_plans: ReadOnlyArray::from_array(erasure_plans),
    listing_items: ReadOnlyArray::from_array(ctx.listing_items),
  }
}
