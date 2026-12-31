///|
/// Positional `$k::type` parameter binder for all compiled PostgreSQL 18 write-side SQL paths.
/// Guarantees zero runtime user-input literal interpolation across `Text`, `Int64`, `Bool`,
/// `Decimal`, `TimestampMs`, `Float`, and `Null` values (`DEF-C19-03`).
priv struct ParamBinder {
  start_slot : Int32
  params : Array[@driver.SqlValue]
  slots : Map[String, String]
  untyped_null_keys : Map[String, Int32]
}

///|
fn ParamBinder::new(start_slot : Int32) -> ParamBinder {
  { start_slot, params: [], slots: Map([]), untyped_null_keys: Map([]), }
}

///|
fn pg_type_for_sql_value(
  val : @driver.SqlValue,
  hint_ty : @ontology.ColumnValueType?,
) -> String {
  match val {
    @driver.SqlValue::Text(_) =>
      match hint_ty {
        Some(@ontology.ColumnValueType::Json) => "jsonb"
        _ => "text"
      }
    @driver.SqlValue::Int(_) => "bigint"
    @driver.SqlValue::Bool(_) => "boolean"
    @driver.SqlValue::Decimal(_) => "numeric"
    @driver.SqlValue::Float(_) => "double precision"
    @driver.SqlValue::Bytes(_) => "bytea"
    @driver.SqlValue::Null =>
      match hint_ty {
        Some(ty) => @sql_compiler.pg_column_type(ty)
        None => "text"
      }
  }
}

///|
fn ParamBinder::bind_value(
  self : ParamBinder,
  key : String,
  val : @driver.SqlValue,
  hint_ty~ : @ontology.ColumnValueType? = None,
) -> String {
  match self.slots.get(key) {
    Some(existing) =>
      if val.is_null() {
        match (self.untyped_null_keys.get(key), hint_ty) {
          (Some(slot), Some(ty)) => {
            let pg_ty = @sql_compiler.pg_column_type(ty)
            let expr = "($\{slot}::\{pg_ty})"
            self.slots[key] = expr
            self.untyped_null_keys.remove(key)
            expr
          }
          _ => existing
        }
      } else {
        existing
      }
    None => {
      let slot = self.start_slot + self.params.length()
      let pg_ty = pg_type_for_sql_value(val, hint_ty)
      self.params.push(val)
      let expr = "($\{slot}::\{pg_ty})"
      self.slots[key] = expr
      if val.is_null() && hint_ty is None {
        self.untyped_null_keys[key] = slot
      }
      expr
    }
  }
}

///|
fn ParamBinder::bind_text_array(
  self : ParamBinder,
  key : String,
  vals : Array[String],
) -> String {
  match self.slots.get(key) {
    Some(existing) => existing
    None => {
      let slot = self.start_slot + self.params.length()
      self.params.push(@driver.SqlValue::Text(encode_pg_text_array(vals)))
      let expr = "$\{slot}::text[]"
      self.slots[key] = expr
      expr
    }
  }
}

///|
fn ParamBinder::bind_array_param(
  self : ParamBinder,
  name : String,
  input : DispatchInput,
  param_types : Map[String, @ontology.ColumnValueType],
) -> String {
  match self.slots.get(name) {
    Some(existing) => existing
    None => {
      let slot = self.start_slot + self.params.length()
      let is_int = match param_types.get(name) {
        Some(@ontology.ColumnValueType::IntArray) => true
        Some(@ontology.ColumnValueType::TextArray) => false
        _ =>
          match input.array_params.get(name) {
            Some(ArrayParam::IntArray(_)) => true
            _ => false
          }
      }
      let (val, cast) = if is_int {
        match input.array_params.get(name) {
          Some(ArrayParam::IntArray(vals)) =>
            (@driver.SqlValue::Text(encode_pg_int64_ro_array(vals)), "bigint[]")
          _ => (@driver.SqlValue::Null, "bigint[]")
        }
      } else {
        match input.array_params.get(name) {
          Some(ArrayParam::TextArray(vals)) =>
            (@driver.SqlValue::Text(encode_pg_text_ro_array(vals)), "text[]")
          _ => (@driver.SqlValue::Null, "text[]")
        }
      }
      self.params.push(val)
      let expr = "$\{slot}::\{cast}"
      self.slots[name] = expr
      expr
    }
  }
}

///|
/// Infers the concrete `@ontology.ColumnValueType` of a sub-expression when statically or
/// runtime-determinable, so untyped `SqlValue::Null` parameters in numeric expressions
/// (e.g. `Add(Param("opt_n"), LitInt(5))`) bind with the sibling numeric type instead of
/// falling back to `::text` (`R2-B-07`).
fn infer_expr_val_type(
  expr : @ontology.Expr,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  param_types : Map[String, @ontology.ColumnValueType],
  input : DispatchInput,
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
    @ontology.Expr::LitBool(_) => Some(@ontology.ColumnValueType::Bool)
    @ontology.Expr::LitNull
    | @ontology.Expr::ArgField(_)
    | @ontology.Expr::JoinCol(..) => None
    @ontology.Expr::Param(name) =>
      match param_types.get(name) {
        Some(t) => Some(t)
        None =>
          match input.params.get(name) {
            Some(@driver.SqlValue::Text(_)) =>
              Some(@ontology.ColumnValueType::Text)
            Some(@driver.SqlValue::Int(_)) =>
              Some(@ontology.ColumnValueType::Int64)
            Some(@driver.SqlValue::Bool(_)) =>
              Some(@ontology.ColumnValueType::Bool)
            Some(@driver.SqlValue::Decimal(d)) =>
              Some(
                @ontology.ColumnValueType::Decimal(precision=38, scale=d.scale),
              )
            Some(@driver.SqlValue::Bytes(_)) =>
              Some(@ontology.ColumnValueType::Bytes)
            _ => None
          }
      }
    @ontology.Expr::TargetCol(entity~, col~)
    | @ontology.Expr::CauseCol(entity~, col~)
    | @ontology.Expr::EntityCol(entity~, col~, ..) =>
      if col == "id" {
        Some(@ontology.ColumnValueType::Text)
      } else {
        col_types.get(@ontology.ColRef::new(entity, col))
      }
    @ontology.Expr::Unary(op, inner) =>
      match op {
        @ontology.UnaryOp::Not
        | @ontology.UnaryOp::IsNull
        | @ontology.UnaryOp::IsNotNull => Some(@ontology.ColumnValueType::Bool)
        @ontology.UnaryOp::Substring(..) =>
          Some(@ontology.ColumnValueType::Text)
        @ontology.UnaryOp::Neg | @ontology.UnaryOp::Abs =>
          infer_expr_val_type(inner, col_types, param_types, input)
      }
    @ontology.Expr::Binary(op, lhs, rhs) =>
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
          let lt = infer_expr_val_type(lhs, col_types, param_types, input)
          let rt = infer_expr_val_type(rhs, col_types, param_types, input)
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
      match infer_expr_val_type(then_expr, col_types, param_types, input) {
        Some(t) => Some(t)
        None => infer_expr_val_type(else_expr, col_types, param_types, input)
      }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      match infer_expr_val_type(col_expr, col_types, param_types, input) {
        Some(t) => Some(t)
        None => infer_expr_val_type(fallback, col_types, param_types, input)
      }
    @ontology.Expr::RoundDiv(out_scale~, ..) =>
      Some(@ontology.ColumnValueType::Decimal(precision=38, scale=out_scale))
    @ontology.Expr::JsonObject(..) => Some(@ontology.ColumnValueType::Json)
    @ontology.Expr::InParam(..)
    | @ontology.Expr::NotInParam(..)
    | @ontology.Expr::StartsWith(..) => Some(@ontology.ColumnValueType::Bool)
  }
}

///|
fn ParamBinder::bind_expr_params(
  self : ParamBinder,
  expr : @ontology.Expr,
  input : DispatchInput,
  param_types : Map[String, @ontology.ColumnValueType],
  col_types~ : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([]),
  inferred_ty~ : @ontology.ColumnValueType? = None,
) -> Unit {
  match expr {
    @ontology.Expr::Param(name) => {
      let val = input.params.get(name).unwrap_or(@driver.SqlValue::Null)
      let hint_ty = match param_types.get(name) {
        Some(t) => Some(t)
        None => inferred_ty
      }
      let _ = self.bind_value(name, val, hint_ty~)
    }
    @ontology.Expr::CallerId => {
      let val = match input.caller_id {
        Some(c) => @driver.SqlValue::Text(c)
        None => @driver.SqlValue::Null
      }
      let _ = self.bind_value(
        "__caller_id",
        val,
        hint_ty=Some(@ontology.ColumnValueType::Text),
      )
    }
    @ontology.Expr::NowMs => {
      let _ = self.bind_value(
        "__now_ms",
        @driver.SqlValue::Int(input.now_ms),
        hint_ty=Some(@ontology.ColumnValueType::Int64),
      )
    }
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      self.bind_expr_params(
        row_id_expr,
        input,
        param_types,
        col_types~,
        inferred_ty=Some(@ontology.ColumnValueType::Text),
      )
    @ontology.Expr::Unary(op, inner) => {
      let inner_ty = match op {
        @ontology.UnaryOp::Not => Some(@ontology.ColumnValueType::Bool)
        @ontology.UnaryOp::Substring(..) =>
          Some(@ontology.ColumnValueType::Text)
        @ontology.UnaryOp::Neg | @ontology.UnaryOp::Abs =>
          match inferred_ty {
            Some(t) => Some(t)
            None => Some(@ontology.ColumnValueType::Int64)
          }
        @ontology.UnaryOp::IsNull | @ontology.UnaryOp::IsNotNull => None
      }
      self.bind_expr_params(
        inner,
        input,
        param_types,
        col_types~,
        inferred_ty=inner_ty,
      )
    }
    @ontology.Expr::Binary(op, lhs, rhs) => {
      let lt = infer_expr_val_type(lhs, col_types, param_types, input)
      let rt = infer_expr_val_type(rhs, col_types, param_types, input)
      let (l_hint, r_hint) = match op {
        @ontology.BinaryOp::And | @ontology.BinaryOp::Or =>
          (
            Some(@ontology.ColumnValueType::Bool),
            Some(@ontology.ColumnValueType::Bool),
          )
        @ontology.BinaryOp::Sub
        | @ontology.BinaryOp::Mul
        | @ontology.BinaryOp::Div
        | @ontology.BinaryOp::Mod => {
          let fallback = match inferred_ty {
            Some(t) => Some(t)
            None => Some(@ontology.ColumnValueType::Int64)
          }
          (
            match rt {
              Some(t) => Some(t)
              None => fallback
            },
            match lt {
              Some(t) => Some(t)
              None => fallback
            },
          )
        }
        @ontology.BinaryOp::Add
        | @ontology.BinaryOp::Min
        | @ontology.BinaryOp::Max
        | @ontology.BinaryOp::Coalesce =>
          (
            match rt {
              Some(t) => Some(t)
              None => inferred_ty
            },
            match lt {
              Some(t) => Some(t)
              None => inferred_ty
            },
          )
        @ontology.BinaryOp::Eq
        | @ontology.BinaryOp::Neq
        | @ontology.BinaryOp::Lt
        | @ontology.BinaryOp::Lte
        | @ontology.BinaryOp::Gt
        | @ontology.BinaryOp::Gte => (rt, lt)
      }
      self.bind_expr_params(
        lhs,
        input,
        param_types,
        col_types~,
        inferred_ty=l_hint,
      )
      self.bind_expr_params(
        rhs,
        input,
        param_types,
        col_types~,
        inferred_ty=r_hint,
      )
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      let tt = infer_expr_val_type(then_expr, col_types, param_types, input)
      let et = infer_expr_val_type(else_expr, col_types, param_types, input)
      let t_hint = match inferred_ty {
        Some(t) => Some(t)
        None => et
      }
      let e_hint = match inferred_ty {
        Some(t) => Some(t)
        None => tt
      }
      self.bind_expr_params(
        cond,
        input,
        param_types,
        col_types~,
        inferred_ty=Some(@ontology.ColumnValueType::Bool),
      )
      self.bind_expr_params(
        then_expr,
        input,
        param_types,
        col_types~,
        inferred_ty=t_hint,
      )
      self.bind_expr_params(
        else_expr,
        input,
        param_types,
        col_types~,
        inferred_ty=e_hint,
      )
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      let ct = infer_expr_val_type(col_expr, col_types, param_types, input)
      let ft = infer_expr_val_type(fallback, col_types, param_types, input)
      self.bind_expr_params(
        col_expr,
        input,
        param_types,
        col_types~,
        inferred_ty=match inferred_ty {
          Some(t) => Some(t)
          None => ft
        },
      )
      self.bind_expr_params(
        fallback,
        input,
        param_types,
        col_types~,
        inferred_ty=match inferred_ty {
          Some(t) => Some(t)
          None => ct
        },
      )
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
      let lt = infer_expr_val_type(lhs, col_types, param_types, input)
      let rt = infer_expr_val_type(rhs, col_types, param_types, input)
      let fallback = Some(
        @ontology.ColumnValueType::Decimal(precision=38, scale=18),
      )
      self.bind_expr_params(
        lhs,
        input,
        param_types,
        col_types~,
        inferred_ty=match rt {
          Some(t) => Some(t)
          None => fallback
        },
      )
      self.bind_expr_params(
        rhs,
        input,
        param_types,
        col_types~,
        inferred_ty=match lt {
          Some(t) => Some(t)
          None => fallback
        },
      )
    }
    @ontology.Expr::JsonObject(fields~) =>
      for kv in fields {
        self.bind_expr_params(
          kv.1,
          input,
          param_types,
          col_types~,
          inferred_ty=None,
        )
      }
    @ontology.Expr::InParam(expr=inner, param~)
    | @ontology.Expr::NotInParam(expr=inner, param~) => {
      let elem_ty : @ontology.ColumnValueType? = match param_types.get(param) {
        Some(@ontology.ColumnValueType::TextArray) =>
          Some(@ontology.ColumnValueType::Text)
        Some(@ontology.ColumnValueType::IntArray) =>
          Some(@ontology.ColumnValueType::Int64)
        _ => None
      }
      self.bind_expr_params(
        inner,
        input,
        param_types,
        col_types~,
        inferred_ty=elem_ty,
      )
      let _ = self.bind_array_param(param, input, param_types)
    }
    @ontology.Expr::StartsWith(expr=inner, prefix~) => {
      self.bind_expr_params(
        inner,
        input,
        param_types,
        col_types~,
        inferred_ty=Some(@ontology.ColumnValueType::Text),
      )
      self.bind_expr_params(
        prefix,
        input,
        param_types,
        col_types~,
        inferred_ty=Some(@ontology.ColumnValueType::Text),
      )
    }
    _ => ()
  }
}

///|
/// Exhaustively binds parameters for a `@ontology.PolicyExpr` so callers can pass
/// `self.slots` directly into `@sql_compiler.compile_policy_expr_sql` /
/// `@sql_compiler.compile_entity_policies_sql` (single authoritative policy compiler).
/// For `PolicyExpr::OnlyBy(col)`, missing params are intentionally left unbound so
/// `@sql_compiler.compile_policy_expr_sql` emits Kleene 3VL `NULL::boolean` (fail-closed
/// even under `NOT(OnlyBy)`).
fn ParamBinder::bind_policy_expr_params(
  self : ParamBinder,
  pol : @ontology.PolicyExpr,
  input : DispatchInput,
  param_types : Map[String, @ontology.ColumnValueType],
  col_types~ : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([]),
  current_entity~ : String? = None,
) -> Unit {
  match pol {
    @ontology.PolicyExpr::AllowAll
    | @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::OnlyToExclude => ()
    @ontology.PolicyExpr::Predicate(expr) =>
      self.bind_expr_params(
        expr,
        input,
        param_types,
        col_types~,
        inferred_ty=Some(@ontology.ColumnValueType::Bool),
      )
    @ontology.PolicyExpr::OnlyBy(col~) =>
      match input.params.get(col) {
        Some(v) => {
          let hint_ty = match param_types.get(col) {
            Some(ty) => Some(ty)
            None =>
              match current_entity {
                Some(ent) => col_types.get(@ontology.ColRef::new(ent, col))
                None => None
              }
          }
          let _ = self.bind_value(col, v, hint_ty~)
        }
        None => ()
      }
    @ontology.PolicyExpr::IsLive(subject_expr~, ..)
    | @ontology.PolicyExpr::IsLiveEntity(subject_expr~, ..) =>
      self.bind_expr_params(
        subject_expr,
        input,
        param_types,
        col_types~,
        inferred_ty=Some(@ontology.ColumnValueType::Text),
      )
    @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) => {
      self.bind_policy_expr_params(
        a,
        input,
        param_types,
        col_types~,
        current_entity~,
      )
      self.bind_policy_expr_params(
        b,
        input,
        param_types,
        col_types~,
        current_entity~,
      )
    }
    @ontology.PolicyExpr::Not(a) =>
      self.bind_policy_expr_params(
        a,
        input,
        param_types,
        col_types~,
        current_entity~,
      )
    @ontology.PolicyExpr::Has(entity~, predicate~) =>
      self.bind_policy_expr_params(
        predicate,
        input,
        param_types,
        col_types~,
        current_entity=Some(entity),
      )
  }
}

///|
fn ParamBinder::bind_stmt_params(
  self : ParamBinder,
  stmt : @ontology.TransitionStmt,
  input : DispatchInput,
  param_types : Map[String, @ontology.ColumnValueType],
  col_types~ : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([]),
  only_patch_cols~ : Map[String, Bool]? = None,
) -> Unit {
  match stmt {
    @ontology.TransitionStmt::Skip
    | @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::Delete(_) => ()
    @ontology.TransitionStmt::Patch(patches) =>
      for p in patches {
        let include_col = match only_patch_cols {
          None => true
          Some(cols) => cols.contains(p.col())
        }
        if !include_col {
          continue
        }
        let col_ty = col_types.get(@ontology.ColRef::new(p.entity(), p.col()))
        match p.kind() {
          @ontology.FieldPatchKind::Set(expr~, ..) =>
            self.bind_expr_params(
              expr,
              input,
              param_types,
              col_types~,
              inferred_ty=col_ty,
            )
          @ontology.FieldPatchKind::AddDelta(delta~) =>
            self.bind_expr_params(
              delta,
              input,
              param_types,
              col_types~,
              inferred_ty=col_ty,
            )
          @ontology.FieldPatchKind::SetState(..) => ()
        }
      }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
      self.bind_expr_params(
        cond,
        input,
        param_types,
        col_types~,
        inferred_ty=Some(@ontology.ColumnValueType::Bool),
      )
      self.bind_stmt_params(
        then_branch,
        input,
        param_types,
        col_types~,
        only_patch_cols~,
      )
      self.bind_stmt_params(
        else_branch,
        input,
        param_types,
        col_types~,
        only_patch_cols~,
      )
    }
    @ontology.TransitionStmt::KeyOrBornBranch(on_existing~, on_born~) => {
      self.bind_stmt_params(
        on_existing,
        input,
        param_types,
        col_types~,
        only_patch_cols~,
      )
      self.bind_stmt_params(
        on_born,
        input,
        param_types,
        col_types~,
        only_patch_cols~,
      )
    }
  }
}

///|
fn expr_has_db_read(expr : @ontology.Expr) -> Bool {
  match expr {
    @ontology.Expr::TargetCol(..)
    | @ontology.Expr::TargetVersion
    | @ontology.Expr::CauseCol(..)
    | @ontology.Expr::EntityCol(..) => true
    @ontology.Expr::Unary(_, inner) => expr_has_db_read(inner)
    @ontology.Expr::Binary(_, lhs, rhs) =>
      expr_has_db_read(lhs) || expr_has_db_read(rhs)
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      expr_has_db_read(cond) ||
      expr_has_db_read(then_expr) ||
      expr_has_db_read(else_expr)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_has_db_read(col_expr) || expr_has_db_read(fallback)
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      expr_has_db_read(lhs) || expr_has_db_read(rhs)
    @ontology.Expr::JsonObject(fields~) => {
      for kv in fields {
        if expr_has_db_read(kv.1) {
          return true
        }
      }
      false
    }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) => expr_has_db_read(expr)
    @ontology.Expr::StartsWith(expr~, prefix~) =>
      expr_has_db_read(expr) || expr_has_db_read(prefix)
    _ => false
  }
}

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
/// True when `expr` depends on database rows OR on the current target row's `TargetPk`,
/// so it cannot be statically evaluated with an unbound `own_pk = ""` (`B-03`).
fn expr_has_row_or_db_dep(expr : @ontology.Expr) -> Bool {
  expr_has_db_read(expr) || expr_uses_target_pk(expr)
}

///|
fn expr_uses_cause_pk(expr : @ontology.Expr) -> Bool {
  match expr {
    @ontology.Expr::CausePk => true
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      expr_uses_cause_pk(row_id_expr)
    @ontology.Expr::Unary(_, inner) => expr_uses_cause_pk(inner)
    @ontology.Expr::Binary(_, lhs, rhs) =>
      expr_uses_cause_pk(lhs) || expr_uses_cause_pk(rhs)
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      expr_uses_cause_pk(cond) ||
      expr_uses_cause_pk(then_expr) ||
      expr_uses_cause_pk(else_expr)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_uses_cause_pk(col_expr) || expr_uses_cause_pk(fallback)
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      expr_uses_cause_pk(lhs) || expr_uses_cause_pk(rhs)
    @ontology.Expr::JsonObject(fields~) => {
      for kv in fields {
        if expr_uses_cause_pk(kv.1) {
          return true
        }
      }
      false
    }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) => expr_uses_cause_pk(expr)
    @ontology.Expr::StartsWith(expr~, prefix~) =>
      expr_uses_cause_pk(expr) || expr_uses_cause_pk(prefix)
    _ => false
  }
}

///|
fn stmt_uses_cause_pk(stmt : @ontology.TransitionStmt) -> Bool {
  match stmt {
    @ontology.TransitionStmt::Skip
    | @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::Delete(_) => false
    @ontology.TransitionStmt::Patch(patches) => {
      for p in patches {
        match p.kind() {
          @ontology.FieldPatchKind::Set(expr~, ..) =>
            if expr_uses_cause_pk(expr) {
              return true
            }
          @ontology.FieldPatchKind::AddDelta(delta~) =>
            if expr_uses_cause_pk(delta) {
              return true
            }
          @ontology.FieldPatchKind::SetState(..) => ()
        }
      }
      false
    }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) =>
      expr_uses_cause_pk(cond) ||
      stmt_uses_cause_pk(then_branch) ||
      stmt_uses_cause_pk(else_branch)
    @ontology.TransitionStmt::KeyOrBornBranch(on_existing~, on_born~) =>
      stmt_uses_cause_pk(on_existing) || stmt_uses_cause_pk(on_born)
  }
}

///|
fn expr_uses_cause_col_or_arg(expr : @ontology.Expr) -> Bool {
  match expr {
    @ontology.Expr::CauseCol(..) | @ontology.Expr::ArgField(_) => true
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      expr_uses_cause_col_or_arg(row_id_expr)
    @ontology.Expr::Unary(_, inner) => expr_uses_cause_col_or_arg(inner)
    @ontology.Expr::Binary(_, lhs, rhs) =>
      expr_uses_cause_col_or_arg(lhs) || expr_uses_cause_col_or_arg(rhs)
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      expr_uses_cause_col_or_arg(cond) ||
      expr_uses_cause_col_or_arg(then_expr) ||
      expr_uses_cause_col_or_arg(else_expr)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_uses_cause_col_or_arg(col_expr) ||
      expr_uses_cause_col_or_arg(fallback)
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      expr_uses_cause_col_or_arg(lhs) || expr_uses_cause_col_or_arg(rhs)
    @ontology.Expr::JsonObject(fields~) => {
      for kv in fields {
        if expr_uses_cause_col_or_arg(kv.1) {
          return true
        }
      }
      false
    }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) => expr_uses_cause_col_or_arg(expr)
    @ontology.Expr::StartsWith(expr~, prefix~) =>
      expr_uses_cause_col_or_arg(expr) || expr_uses_cause_col_or_arg(prefix)
    _ => false
  }
}

///|
fn stmt_uses_cause_col_or_arg(stmt : @ontology.TransitionStmt) -> Bool {
  match stmt {
    @ontology.TransitionStmt::Skip
    | @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::Delete(_) => false
    @ontology.TransitionStmt::Patch(patches) => {
      for p in patches {
        match p.kind() {
          @ontology.FieldPatchKind::Set(expr~, ..) =>
            if expr_uses_cause_col_or_arg(expr) {
              return true
            }
          @ontology.FieldPatchKind::AddDelta(delta~) =>
            if expr_uses_cause_col_or_arg(delta) {
              return true
            }
          @ontology.FieldPatchKind::SetState(..) => ()
        }
      }
      false
    }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) =>
      expr_uses_cause_col_or_arg(cond) ||
      stmt_uses_cause_col_or_arg(then_branch) ||
      stmt_uses_cause_col_or_arg(else_branch)
    @ontology.TransitionStmt::KeyOrBornBranch(on_existing~, on_born~) =>
      stmt_uses_cause_col_or_arg(on_existing) ||
      stmt_uses_cause_col_or_arg(on_born)
  }
}

///|
fn expr_collect_entities(
  expr : @ontology.Expr,
  out : Map[String, Bool],
) -> Unit {
  match expr {
    @ontology.Expr::TargetCol(entity~, ..)
    | @ontology.Expr::CauseCol(entity~, ..) => out[entity] = true
    @ontology.Expr::EntityCol(entity~, row_id_expr~, ..) => {
      out[entity] = true
      expr_collect_entities(row_id_expr, out)
    }
    @ontology.Expr::Unary(_, inner) => expr_collect_entities(inner, out)
    @ontology.Expr::Binary(_, lhs, rhs) => {
      expr_collect_entities(lhs, out)
      expr_collect_entities(rhs, out)
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      expr_collect_entities(cond, out)
      expr_collect_entities(then_expr, out)
      expr_collect_entities(else_expr, out)
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      expr_collect_entities(col_expr, out)
      expr_collect_entities(fallback, out)
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
      expr_collect_entities(lhs, out)
      expr_collect_entities(rhs, out)
    }
    @ontology.Expr::JsonObject(fields~) =>
      for kv in fields {
        expr_collect_entities(kv.1, out)
      }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) => expr_collect_entities(expr, out)
    @ontology.Expr::StartsWith(expr~, prefix~) => {
      expr_collect_entities(expr, out)
      expr_collect_entities(prefix, out)
    }
    _ => ()
  }
}

///|
fn stmt_collect_entities(
  stmt : @ontology.TransitionStmt,
  out : Map[String, Bool],
) -> Unit {
  match stmt {
    @ontology.TransitionStmt::Skip
    | @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::Delete(_) => ()
    @ontology.TransitionStmt::Patch(patches) =>
      for p in patches {
        match p.kind() {
          @ontology.FieldPatchKind::Set(expr~, ..) =>
            expr_collect_entities(expr, out)
          @ontology.FieldPatchKind::AddDelta(delta~) =>
            expr_collect_entities(delta, out)
          @ontology.FieldPatchKind::SetState(..) => ()
        }
      }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
      expr_collect_entities(cond, out)
      stmt_collect_entities(then_branch, out)
      stmt_collect_entities(else_branch, out)
    }
    @ontology.TransitionStmt::KeyOrBornBranch(on_existing~, on_born~) => {
      stmt_collect_entities(on_existing, out)
      stmt_collect_entities(on_born, out)
    }
  }
}

///|
fn record_touched_row_and_version(
  touched_ids_by_ent : Map[String, Map[String, Bool]],
  updated_max_version_by_ent : Map[String, Int64],
  entity : String,
  row_id : String,
  ver : Int64,
) -> Unit {
  let rm = match touched_ids_by_ent.get(entity) {
    Some(m) => m
    None => {
      let m : Map[String, Bool] = Map([])
      touched_ids_by_ent[entity] = m
      m
    }
  }
  rm[row_id] = true
  match updated_max_version_by_ent.get(entity) {
    Some(cur) if cur < 0L => ()
    Some(cur) => if ver > cur { updated_max_version_by_ent[entity] = ver }
    None => if ver > 0L { updated_max_version_by_ent[entity] = ver }
  }
}

///|
/// Single authoritative cache update for any physical row deletion inside a transaction
/// (explicit `MutationBody::Delete` and implicit `IvmKeyedProjectionDeleteZero` in both
/// Mode C and Mode D):
/// 1. Removes `row_id` from `touched_ids_by_ent[entity]`.
/// 2. Records `row_id` in `deleted_ids_by_ent[entity]` so host-delete cleanup (R3-B-01 EP
///    attempt termination) and deferred constraint checks observe the physical deletion.
/// 3. Poisons `updated_max_version_by_ent[entity] = -1L` so `OutcomeSpec::UpdatedVersion`
///    recomputes from surviving `touched_ids_by_ent` (or returns `0L` if none remain), even
///    when a later cascade layer touches another row of `entity` with a smaller `_version`.
fn record_deleted_row_and_invalidate_version(
  touched_ids_by_ent : Map[String, Map[String, Bool]],
  deleted_ids_by_ent : Map[String, Map[String, Bool]],
  updated_max_version_by_ent : Map[String, Int64],
  entity : String,
  row_id : String,
) -> Unit {
  match touched_ids_by_ent.get(entity) {
    Some(tm) => tm.remove(row_id)
    None => ()
  }
  match deleted_ids_by_ent.get(entity) {
    Some(dm) => dm[row_id] = true
    None => {
      let dm : Map[String, Bool] = Map([])
      dm[row_id] = true
      deleted_ids_by_ent[entity] = dm
    }
  }
  updated_max_version_by_ent[entity] = -1L
}

///|
fn entity_participates_in_deferred_constraints(
  engine : Engine,
  entity : String,
) -> Bool {
  match engine.entity_map.get(entity) {
    Some(spec) => if spec.foreign_keys().length() > 0 { return true }
    None => ()
  }
  for ent in engine.plan.entities() {
    for fk in ent.foreign_keys() {
      if fk.target_entity == entity {
        return true
      }
    }
  }
  for uq in engine.plan.unique_constraints() {
    if uq.entity == entity &&
      uq.mode == @plan.UniqueMode::DeferredMutable &&
      uq.partial_where is None {
      return true
    }
  }
  false
}

///|
fn entity_non_derived_col_index(
  spec : @ontology.EntitySpec,
  col_name : String,
) -> Int32? {
  let cols = @sql_compiler.non_derived_columns(spec)
  for i = 0; i < cols.length(); i = i + 1 {
    if cols[i].name == col_name {
      return Some(i)
    }
  }
  None
}

///|
priv struct SetIvmBuildResult {
  ivm_ctes : Array[String]
  ivm_host_entities : Array[String]
  kp_ctes : Array[String]
  kp_host_entities : Array[String]
  kp_has_delete_risk : Array[String]
  same_row_scalar_cols : Array[String]
  host_post_scalar_cols : Array[(String, Array[String])]
  lookup_host_anchors : Array[(String, String, String)]
  lookup_direct_refreshes : Array[(@ontology.ColRef, @ontology.DerivedDef)]
  lookup_reverse_refreshes : Array[(@ontology.ColRef, @ontology.DerivedDef)]
  lookup_reverse_nullifies : Array[(String, String, String, Array[String])]
  src_natural_key_anchors : Array[@sql_compiler.NaturalKeyAnchorTarget]
  host_birth_anchors : Array[(String, Array[String])]
  born_host_recomputes : Array[(@ontology.ColRef, @ontology.DerivedDef)]
  extremum_refreshes : Array[(@ontology.ColRef, @ontology.DerivedDef)]
  ivm_has_old_watch_json : Bool
}

///|
/// Collects all cross-table `GroupAggregate` delta IVM CTEs (supporting ALL 6 `AggOp`s and
/// single/multi-column natural keys), standalone `_GroupAnchor_` targets, born-host indexed
/// recomputes, `Extremum` refreshes, `SameRowScalar` (self + post-aggregate host), and `Lookup`
/// refreshes / reverse nullifies for zero-row-pull Mode C execution.
fn try_build_set_ivm_ctes_for_entity(
  engine : Engine,
  entity : String,
  is_birth : Bool,
  written_cols : Map[String, Bool],
  is_delete~ : Bool = false,
) -> SetIvmBuildResult? {
  let spec = match engine.entity_map.get(entity) {
    Some(s) => s
    None => return None
  }
  let affected : Map[@ontology.ColRef, Bool] = Map([])
  for col, _ in written_cols {
    let cr = @ontology.ColRef::new(entity, col)
    for dcr in engine.plan.derived_graph().closure_of(cr) {
      affected[dcr] = true
    }
  }
  if is_birth {
    for d in spec.derived() {
      affected[@ontology.ColRef::new(d.entity(), d.col())] = true
    }
  }

  let ivm_ctes : Array[String] = []
  let kp_ctes : Array[String] = []
  let kp_host_entities : Array[String] = []
  let kp_hosts_seen : Map[String, Bool] = Map([])
  let kp_delete_risk_seen : Map[String, Bool] = Map([])
  let kp_has_delete_risk : Array[String] = []
  let same_row_scalar_cols : Array[String] = []
  let host_post_scalar_map : Map[String, Array[String]] = Map([])
  let host_post_scalar_order : Array[String] = []
  let lookup_anchor_seen : Map[(String, String, String), Bool] = Map([])
  let lookup_host_anchors : Array[(String, String, String)] = []
  let lookup_direct_refreshes : Array[(@ontology.ColRef, @ontology.DerivedDef)] = []
  let lookup_reverse_refreshes : Array[(@ontology.ColRef, @ontology.DerivedDef)] = []
  let lookup_nullify_order : Array[(String, String, String)] = []
  let lookup_nullify_cols : Map[(String, String, String), Array[String]] = Map([])
  let src_natural_key_anchors : Array[@sql_compiler.NaturalKeyAnchorTarget] = []
  let host_birth_anchors : Array[(String, Array[String])] = []
  let born_host_recomputes : Array[(@ontology.ColRef, @ontology.DerivedDef)] = []
  let extremum_refreshes : Array[(@ontology.ColRef, @ontology.DerivedDef)] = []
  // Group cross-table `GroupAggregate`s by `host_entity` so each distinct business host table
  // receives AT MOST ONE `UPDATE "<host>"` CTE inside the top-level `WITH` (`DEF-C20-01`)!
  let aggs_by_host : Map[String, Array[@sql_compiler.HostMultiKeyAggSpec]] = Map([],
  )
  let host_order : Array[String] = []

  fn record_host_post_scalar(host_ent : String, col : String) -> Unit {
    match host_post_scalar_map.get(host_ent) {
      Some(arr) => {
        for existing in arr {
          if existing == col {
            return
          }
        }
        arr.push(col)
      }
      None => {
        host_post_scalar_map[host_ent] = [col]
        host_post_scalar_order.push(host_ent)
      }
    }
  }

  fn check_downstream_only_host_scalars(d_cr : @ontology.ColRef) -> Bool {
    for down in engine.plan.derived_graph().closure_of(d_cr) {
      if down.entity != d_cr.entity {
        return false
      }
      match engine.derived_defs.get(down) {
        Some(@ontology.DerivedDef::SameRowScalar(..)) =>
          record_host_post_scalar(d_cr.entity, down.col)
        _ => return false
      }
    }
    true
  }

  fn expr_safe_for_set_ivm(expr : @ontology.Expr) -> Bool {
    if @ontology.expr_has_cross_row_or_entity_read(expr, entity) {
      return false
    }
    // Own-entity non-derived and transitively base-only `SameRowScalar` derived columns
    // are expanded cleanly over `u._old_i`/`u._new_i`; reject direct OR transitive references
    // to own-entity cross-table derived columns (GroupAggregate/Extremum/Lookup/KeyedProjection).
    for cr in @ontology.extract_expr_reads(expr) {
      if cr.entity == entity {
        match engine.derived_defs.get(cr) {
          None => ()
          Some(@ontology.DerivedDef::SameRowScalar(expr=sub_expr)) =>
            if !expr_safe_for_set_ivm(sub_expr) {
              return false
            }
          _ => return false
        }
      }
    }
    true
  }

  for d_cr in engine.plan.derived_graph().topo_order {
    if !affected.contains(d_cr) {
      continue
    }
    match engine.derived_defs.get(d_cr) {
      None => ()
      Some(@ontology.DerivedDef::SameRowScalar(..)) =>
        if d_cr.entity == entity {
          if !is_delete {
            same_row_scalar_cols.push(d_cr.col)
          }
        } else {
          // Recorded via `check_downstream_only_host_scalars` when triggered by host agg/extremum
          record_host_post_scalar(d_cr.entity, d_cr.col)
        }
      Some(
        @ontology.DerivedDef::GroupAggregate(
          source_entity~,
          group_by_fks~,
          agg~,
          filter~,
        ) as gdef,
      ) => {
        if group_by_fks.length() == 0 {
          return None
        }
        if d_cr.entity == entity {
          if is_delete && source_entity != entity {
            // Host row itself is being deleted; no aggregate refresh needed on deleted row.
            continue
          }
          // Newly born host row: exact-once indexed recompute + optional natural-key anchor!
          if is_birth && source_entity != entity {
            if !check_downstream_only_host_scalars(d_cr) {
              return None
            }
            born_host_recomputes.push((d_cr, gdef))
            if is_natural_key_group_agg(
                engine,
                d_cr.entity,
                source_entity,
                group_by_fks,
              ) {
              let pref_cols : Array[String] = []
              for fk in group_by_fks {
                pref_cols.push(fk.parent_ref_col)
              }
              host_birth_anchors.push(("\{d_cr.entity}.\{d_cr.col}", pref_cols))
            }
            continue
          }
          return None
        }
        if source_entity != entity {
          return None
        }
        if !check_downstream_only_host_scalars(d_cr) {
          return None
        }
        match agg {
          @ontology.AggOp::Count => ()
          @ontology.AggOp::Sum(e)
          | @ontology.AggOp::Average(expr=e, ..)
          | @ontology.AggOp::Any(e)
          | @ontology.AggOp::Every(e) =>
            if !expr_safe_for_set_ivm(e) {
              return None
            }
          @ontology.AggOp::WeightedSum(value~, weight~) =>
            if !expr_safe_for_set_ivm(value) || !expr_safe_for_set_ivm(weight) {
              return None
            }
        }
        match filter {
          Some(f) => if !expr_safe_for_set_ivm(f) { return None }
          None => ()
        }
        let hty = engine.col_types
          .get(d_cr)
          .unwrap_or(@ontology.ColumnValueType::Int64)
        let hspec : @sql_compiler.HostMultiKeyAggSpec = {
          derived_col: d_cr.col,
          group_by_fks,
          agg,
          filter,
          host_col_type: hty,
        }
        match aggs_by_host.get(d_cr.entity) {
          Some(arr) => arr.push(hspec)
          None => {
            aggs_by_host[d_cr.entity] = [hspec]
            host_order.push(d_cr.entity)
          }
        }
        if is_natural_key_group_agg(
            engine,
            d_cr.entity,
            source_entity,
            group_by_fks,
          ) {
          src_natural_key_anchors.push({
            agg_id: "\{d_cr.entity}.\{d_cr.col}",
            group_by_fks,
          })
        }
      }
      Some(
        @ontology.DerivedDef::Extremum(source_entity~, group_by_fks~, ..) as edef,
      ) => {
        if group_by_fks.length() == 0 {
          return None
        }
        if d_cr.entity == entity {
          if is_delete && source_entity != entity {
            continue
          }
          if is_birth && source_entity != entity {
            if !check_downstream_only_host_scalars(d_cr) {
              return None
            }
            if is_natural_key_group_agg(
                engine,
                d_cr.entity,
                source_entity,
                group_by_fks,
              ) {
              let pcols : Array[String] = []
              for fk in group_by_fks {
                pcols.push(fk.parent_ref_col)
              }
              host_birth_anchors.push(("\{d_cr.entity}.\{d_cr.col}", pcols))
            }
            born_host_recomputes.push((d_cr, edef))
            continue
          }
          return None
        }
        if source_entity != entity {
          return None
        }
        if !check_downstream_only_host_scalars(d_cr) {
          return None
        }
        if is_natural_key_group_agg(
            engine,
            d_cr.entity,
            source_entity,
            group_by_fks,
          ) {
          src_natural_key_anchors.push({
            agg_id: "\{d_cr.entity}.\{d_cr.col}",
            group_by_fks,
          })
        }
        extremum_refreshes.push((d_cr, edef))
      }
      Some(
        @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, target_col~) as ldef,
      ) => {
        if !check_downstream_only_host_scalars(d_cr) {
          return None
        }
        if d_cr.entity == entity &&
          !is_delete &&
          (is_birth || written_cols.contains(pointer_fk.child_fk_col)) {
          let akey = (
            pointer_fk.child_fk_col,
            target_entity,
            pointer_fk.parent_ref_col,
          )
          if !lookup_anchor_seen.contains(akey) {
            lookup_anchor_seen[akey] = true
            lookup_host_anchors.push(akey)
          }
          lookup_direct_refreshes.push((d_cr, ldef))
        }
        if target_entity == entity {
          if is_delete {
            if d_cr.entity != entity {
              let nkey = (
                d_cr.entity,
                pointer_fk.child_fk_col,
                pointer_fk.parent_ref_col,
              )
              match lookup_nullify_cols.get(nkey) {
                Some(arr) => arr.push(d_cr.col)
                None => {
                  lookup_nullify_order.push(nkey)
                  lookup_nullify_cols[nkey] = [d_cr.col]
                }
              }
            } else {
              // Self-referential lookup target deletion routes to Mode D for full accuracy
              return None
            }
          } else if is_birth ||
            written_cols.contains(target_col) ||
            written_cols.contains(pointer_fk.parent_ref_col) ||
            same_row_scalar_cols.contains(target_col) {
            lookup_reverse_refreshes.push((d_cr, ldef))
          }
        }
      }
      Some(
        @ontology.DerivedDef::KeyedProjection(
          source_entity~,
          value_expr~,
          reducer~,
          filter~,
          extra_sources~,
          ..
        ),
      ) => {
        if d_cr.entity == entity {
          return None
        }
        if !check_downstream_only_host_scalars(d_cr) {
          return None
        }
        let mut matched_src = false
        let mut stream_has_filter = false
        if source_entity == entity {
          matched_src = true
          if !expr_safe_for_set_ivm(value_expr) {
            return None
          }
          match reducer {
            Some(@ontology.ProjectionReducer::Sum(se)) =>
              if !expr_safe_for_set_ivm(se) {
                return None
              }
            _ => ()
          }
          match filter {
            Some(f) => {
              if !expr_safe_for_set_ivm(f) {
                return None
              }
              stream_has_filter = true
            }
            None => ()
          }
        }
        for es in extra_sources {
          if es.source_entity == entity {
            matched_src = true
            if !expr_safe_for_set_ivm(es.value_expr) {
              return None
            }
            match es.reducer {
              Some(@ontology.ProjectionReducer::Sum(se)) =>
                if !expr_safe_for_set_ivm(se) {
                  return None
                }
              _ => ()
            }
            match es.filter {
              Some(f) => {
                if !expr_safe_for_set_ivm(f) {
                  return None
                }
                stream_has_filter = true
              }
              None => ()
            }
          }
        }
        if !matched_src {
          return None
        }
        if !kp_hosts_seen.contains(d_cr.entity) {
          kp_hosts_seen[d_cr.entity] = true
          kp_host_entities.push(d_cr.entity)
        }
        if !is_birth &&
          (is_delete || stream_has_filter) &&
          !kp_delete_risk_seen.contains(d_cr.entity) {
          kp_delete_risk_seen[d_cr.entity] = true
          kp_has_delete_risk.push(d_cr.entity)
        }
      }
    }
  }

  let ivm_lock_ord : Map[String, Int32] = Map([])
  for pair in engine.plan.table_write_graph().entity_lock_order {
    ivm_lock_ord[pair.0] = pair.1
  }
  fn cmp_ivm_lock_ord(a : String, b : String) -> Int32 {
    let oa = ivm_lock_ord.get(a).unwrap_or(999999)
    let ob = ivm_lock_ord.get(b).unwrap_or(999999)
    let c = oa.compare(ob)
    if c != 0 {
      c
    } else {
      a.lexical_compare(b)
    }
  }

  host_order.sort_by(cmp_ivm_lock_ord)
  kp_host_entities.sort_by(cmp_ivm_lock_ord)
  extremum_refreshes.sort_by(fn(a, b) {
    let c = cmp_ivm_lock_ord(a.0.entity, b.0.entity)
    if c != 0 {
      c
    } else {
      a.0.col.lexical_compare(b.0.col)
    }
  })
  lookup_host_anchors.sort_by(fn(a, b) {
    let c = cmp_ivm_lock_ord(a.1, b.1)
    if c != 0 {
      c
    } else {
      let c2 = a.0.lexical_compare(b.0)
      if c2 != 0 {
        c2
      } else {
        a.2.lexical_compare(b.2)
      }
    }
  })
  lookup_reverse_refreshes.sort_by(fn(a, b) {
    let c = cmp_ivm_lock_ord(a.0.entity, b.0.entity)
    if c != 0 {
      c
    } else {
      a.0.col.lexical_compare(b.0.col)
    }
  })
  let mut ivm_has_old_watch_json = false
  for host_ent in host_order {
    if timer_watch_cols_for_entity(engine, host_ent).length() > 0 {
      ivm_has_old_watch_json = true
      break
    }
  }
  if !ivm_has_old_watch_json {
    for kp_host in kp_host_entities {
      if timer_watch_cols_for_entity(engine, kp_host).length() > 0 {
        ivm_has_old_watch_json = true
        break
      }
    }
  }
  for h_idx = 0; h_idx < host_order.length(); h_idx = h_idx + 1 {
    let host_ent = host_order[h_idx]
    let host_aggs = aggs_by_host[host_ent]
    let watch_set : Map[String, Bool] = Map([])
    for wc in timer_watch_cols_for_entity(engine, host_ent) {
      watch_set[wc] = true
    }
    let old_watch_cols : Array[String] = []
    for ag in host_aggs {
      if watch_set.contains(ag.derived_col) {
        old_watch_cols.push(ag.derived_col)
      }
    }
    match
      @sql_compiler.compile_merged_host_multi_ivm_delta_cte(
        h_idx,
        is_birth,
        spec,
        host_ent,
        ReadOnlyArray::from_array(host_aggs),
        engine.col_types,
        plan_opt=Some(engine.plan),
        old_watch_cols=ReadOnlyArray::from_array(old_watch_cols),
        emit_old_watch_json=ivm_has_old_watch_json,
        is_delete~,
      ) {
      Some(cte_sql) => ivm_ctes.push(cte_sql)
      None => return None
    }
  }
  for k_idx = 0; k_idx < kp_host_entities.length(); k_idx = k_idx + 1 {
    let kp_host = kp_host_entities[k_idx]
    // N-13: never emit two DML CTEs targeting the same business table inside one top-level `WITH`
    if aggs_by_host.contains(kp_host) {
      return None
    }
    let host_spec = match engine.entity_map.get(kp_host) {
      Some(s) => s
      None => return None
    }
    let watch_set : Map[String, Bool] = Map([])
    for wc in timer_watch_cols_for_entity(engine, kp_host) {
      watch_set[wc] = true
    }
    let (_, kp_cols) = @sql_compiler.kp_entity_columns(host_spec)
    let kp_old_watch_cols : Array[String] = []
    for kc in kp_cols {
      if watch_set.contains(kc.0) {
        kp_old_watch_cols.push(kc.0)
      }
    }
    match
      @sql_compiler.compile_set_kp_delta_cte(
        k_idx,
        is_birth,
        spec,
        host_spec,
        engine.col_types,
        engine.plan,
        old_watch_cols=ReadOnlyArray::from_array(kp_old_watch_cols),
        emit_old_watch_json=ivm_has_old_watch_json,
        is_delete~,
      ) {
      Some(cte_sql) => kp_ctes.push(cte_sql)
      None => return None
    }
  }
  host_post_scalar_order.sort_by(cmp_ivm_lock_ord)
  let topo_rank : Map[@ontology.ColRef, Int32] = Map([])
  let g1_topo = engine.plan.derived_graph().topo_order
  for ti = 0; ti < g1_topo.length(); ti = ti + 1 {
    topo_rank[g1_topo[ti]] = ti
  }
  let host_post_scalar_cols : Array[(String, Array[String])] = []
  for he in host_post_scalar_order {
    let cols = host_post_scalar_map[he]
    cols.sort_by(fn(a, b) {
      let ra = topo_rank.get(@ontology.ColRef::new(he, a)).unwrap_or(999999)
      let rb = topo_rank.get(@ontology.ColRef::new(he, b)).unwrap_or(999999)
      let c = ra.compare(rb)
      if c != 0 {
        c
      } else {
        a.lexical_compare(b)
      }
    })
    host_post_scalar_cols.push((he, cols))
  }
  lookup_nullify_order.sort_by(fn(a, b) {
    let c = cmp_ivm_lock_ord(a.0, b.0)
    if c != 0 {
      c
    } else {
      let c2 = a.1.lexical_compare(b.1)
      if c2 != 0 {
        c2
      } else {
        a.2.lexical_compare(b.2)
      }
    }
  })
  let lookup_reverse_nullifies : Array[(String, String, String, Array[String])] = []
  for nk in lookup_nullify_order {
    let dcols = lookup_nullify_cols[nk]
    dcols.sort_by(String::lexical_compare)
    lookup_reverse_nullifies.push((nk.0, nk.1, nk.2, dcols))
  }
  Some({
    ivm_ctes,
    ivm_host_entities: host_order,
    kp_ctes,
    kp_host_entities,
    kp_has_delete_risk,
    same_row_scalar_cols,
    host_post_scalar_cols,
    lookup_host_anchors,
    lookup_direct_refreshes,
    lookup_reverse_refreshes,
    lookup_reverse_nullifies,
    src_natural_key_anchors,
    host_birth_anchors,
    born_host_recomputes,
    extremum_refreshes,
    ivm_has_old_watch_json,
  })
}

///|
/// Persists Rule-6 `_DispatchReached_` keys and `_reached_cause` `_Change_` rows in strictly
/// `O(1)` SQL statements (1 `UNNEST` statement each, independent of row count `M`) (`DEF-C19-02`).
async fn Engine::persist_reached_batched_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  layer : Int32,
  new_reached_keys : Array[ReachedKey],
  new_reached_causes : Array[ReachedCauseRecord],
  all_reached_causes : Array[ReachedCauseRecord],
) -> Bool raise EngineError {
  let mut used = false
  if new_reached_keys.length() > 0 {
    used = true
    let tnames : Array[String] = []
    let ents : Array[String] = []
    let rids : Array[String] = []
    let tsts : Array[String] = []
    for rk in new_reached_keys {
      tnames.push(rk.transition_tag)
      ents.push(rk.entity)
      rids.push(rk.row_id)
      tsts.push(rk.target_state)
    }
    let op = @sql_compiler.compile_record_reached_op()
    let sql = match op {
      @sql_compiler.SqlPlanOp::RecordReachedCause(sql~) => sql
      _ => ""
    }
    let _ = tx.execute(sql, [
      @driver.SqlValue::Int(tx.tx_id()),
      @driver.SqlValue::Text(encode_pg_text_array(tnames)),
      @driver.SqlValue::Text(encode_pg_text_array(ents)),
      @driver.SqlValue::Text(encode_pg_text_array(rids)),
      @driver.SqlValue::Text(encode_pg_text_array(tsts)),
    ]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(op.op_tag())
  }
  if new_reached_causes.length() > 0 {
    let ents : Array[String] = []
    let rids : Array[String] = []
    let tsts : Array[String] = []
    let cnames : Array[String] = []
    let cents : Array[String] = []
    let cpks : Array[String] = []
    let pidxs : Array[Int32] = []
    for rec in new_reached_causes {
      all_reached_causes.push(rec)
      ents.push(rec.entity)
      rids.push(rec.row_id)
      tsts.push(rec.target_state)
      cnames.push(rec.cause_name)
      cents.push(rec.cause_ent)
      cpks.push(rec.cause_pk)
      pidxs.push(rec.payload_index)
    }
    let cause_sql = @sql_compiler.compile_record_reached_cause_change_sql()
    let _ = tx.execute(cause_sql, [
      @driver.SqlValue::Int(tx.tx_id()),
      @driver.SqlValue::Int(layer.to_int64()),
      @driver.SqlValue::Text(encode_pg_text_array(ents)),
      @driver.SqlValue::Text(encode_pg_text_array(rids)),
      @driver.SqlValue::Text(encode_pg_text_array(tsts)),
      @driver.SqlValue::Text(encode_pg_text_array(cnames)),
      @driver.SqlValue::Text(encode_pg_text_array(cents)),
      @driver.SqlValue::Text(encode_pg_text_array(cpks)),
      @driver.SqlValue::Text(encode_pg_int32_array(pidxs)),
    ]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(@sql_compiler.PlanOpTag::RecordReachedCauseTag)
  }
  used
}

///|
/// Active declaration paired with its triggering cause PKs (empty for Layer-0 root actions,
/// sorted unique cause PKs for Layer >= 1 cascade rules).
priv struct ActiveLayerDecl {
  decl : RuntimeDecl
  cause_pks : Array[String]
}

///|
/// Returns `true` iff `expr` reads a column of `cause_ent` via `Expr::CauseCol`.
fn expr_uses_cause_col_only(expr : @ontology.Expr) -> Bool {
  match expr {
    @ontology.Expr::CauseCol(..) => true
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      expr_uses_cause_col_only(row_id_expr)
    @ontology.Expr::Unary(_, inner) => expr_uses_cause_col_only(inner)
    @ontology.Expr::Binary(_, l, r) =>
      expr_uses_cause_col_only(l) || expr_uses_cause_col_only(r)
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      expr_uses_cause_col_only(cond) ||
      expr_uses_cause_col_only(then_expr) ||
      expr_uses_cause_col_only(else_expr)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_uses_cause_col_only(col_expr) || expr_uses_cause_col_only(fallback)
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      expr_uses_cause_col_only(lhs) || expr_uses_cause_col_only(rhs)
    @ontology.Expr::JsonObject(fields~) => {
      for kv in fields {
        if expr_uses_cause_col_only(kv.1) {
          return true
        }
      }
      false
    }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) => expr_uses_cause_col_only(expr)
    @ontology.Expr::StartsWith(expr~, prefix~) =>
      expr_uses_cause_col_only(expr) || expr_uses_cause_col_only(prefix)
    _ => false
  }
}

///|
/// Returns `true` iff `stmt` reads a column of `cause_ent` via `Expr::CauseCol`.
fn stmt_uses_cause_col_only(stmt : @ontology.TransitionStmt) -> Bool {
  match stmt {
    @ontology.TransitionStmt::Skip
    | @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::Delete(_) => false
    @ontology.TransitionStmt::Patch(ps) => {
      for p in ps {
        match p.kind() {
          @ontology.FieldPatchKind::Set(expr~, ..) =>
            if expr_uses_cause_col_only(expr) {
              return true
            }
          @ontology.FieldPatchKind::AddDelta(delta~) =>
            if expr_uses_cause_col_only(delta) {
              return true
            }
          @ontology.FieldPatchKind::SetState(..) => ()
        }
      }
      false
    }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) =>
      expr_uses_cause_col_only(cond) ||
      stmt_uses_cause_col_only(then_branch) ||
      stmt_uses_cause_col_only(else_branch)
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) =>
      stmt_uses_cause_col_only(on_born) || stmt_uses_cause_col_only(on_existing)
  }
}

///|
/// Returns `true` iff `d` actually reads rows from `d.cause_ent` in `s0` (not merely matching
/// on the in-memory `cause_pk` string via `MatchByColEq(..., CausePkScalar)`).
fn decl_reads_cause_entity(d : RuntimeDecl) -> Bool {
  if d.cause_ent.length() == 0 {
    return false
  }
  match d.match_spec {
    @ontology.MatchSpec::MatchUpFk(..) => return true
    @ontology.MatchSpec::MatchByColEq(extra_filter=Some(ef), ..) =>
      if expr_uses_cause_col_only(ef) {
        return true
      }
    @ontology.MatchSpec::MatchBorn(id_expr~)
    | @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) =>
      if expr_uses_cause_col_only(id_expr) {
        return true
      }
    _ => ()
  }
  match d.order {
    Some(@ontology.OrderSpec::CauseColOrder(..)) => return true
    _ => ()
  }
  if stmt_uses_cause_col_only(d.body) {
    return true
  }
  for rc, _ in d.r_cols {
    if rc.entity == d.cause_ent {
      return true
    }
  }
  false
}

///|
fn map_sets_intersect(a : Map[String, Bool], b : Map[String, Bool]) -> Bool {
  for k, _ in a {
    if b.contains(k) {
      return true
    }
  }
  false
}

///|
/// Contiguous ordered execution segment within a non-WAR-cycle layer, strictly following
/// `(war_ord, G_tbl entity_lock_order)` with zero lock-order inversions (`DEF-C46-01`).
priv enum LayerExecSegment {
  ModeC(Array[FlatEntityExecPlan])
  ModeD(Array[ActiveLayerDecl])
}

///|
/// Extracts the ordered lock phases of a Mode C `FlatEntityExecPlan`, matching the exact
/// execution sequence inside `execute_flat_entity_plans_in_tx` and `run_flat_post_dml_refreshes_in_tx`.
fn flat_plan_lock_phases(
  ep : FlatEntityExecPlan,
  lock_ord : Map[String, Int32],
) -> (String, Array[Array[String]]) {
  let (
    entity,
    ivm_hosts,
    kp_hosts,
    ext_refs,
    lkp_anchors,
    lkp_revs,
    lkp_nulls,
    kp_del_risk,
  ) = match ep {
    FlatEntityExecPlan::Birth(
      entity~,
      ivm_host_entities~,
      kp_host_entities~,
      extremum_refreshes~,
      lookup_host_anchors~,
      lookup_reverse_refreshes~,
      kp_has_delete_risk~,
      ..
    ) =>
      (
        entity,
        ivm_host_entities,
        kp_host_entities,
        extremum_refreshes,
        lookup_host_anchors,
        lookup_reverse_refreshes,
        [],
        kp_has_delete_risk,
      )
    FlatEntityExecPlan::Update(
      entity~,
      ivm_host_entities~,
      kp_host_entities~,
      extremum_refreshes~,
      lookup_host_anchors~,
      lookup_reverse_refreshes~,
      kp_has_delete_risk~,
      ..
    ) =>
      (
        entity,
        ivm_host_entities,
        kp_host_entities,
        extremum_refreshes,
        lookup_host_anchors,
        lookup_reverse_refreshes,
        [],
        kp_has_delete_risk,
      )
    FlatEntityExecPlan::Delete(
      entity~,
      ivm_host_entities~,
      kp_host_entities~,
      extremum_refreshes~,
      lookup_reverse_nullifies~,
      kp_has_delete_risk~,
      ..
    ) =>
      (
        entity,
        ivm_host_entities,
        kp_host_entities,
        extremum_refreshes,
        [],
        [],
        lookup_reverse_nullifies,
        kp_has_delete_risk,
      )
  }
  let inline_hosts : Array[String] = []
  for h in ivm_hosts {
    inline_hosts.push(h)
  }
  for h in kp_hosts {
    inline_hosts.push(h)
  }
  inline_hosts.sort_by(fn(a, b) {
    let oa = lock_ord.get(a).unwrap_or(999999)
    let ob = lock_ord.get(b).unwrap_or(999999)
    let c = oa.compare(ob)
    if c != 0 {
      c
    } else {
      a.lexical_compare(b)
    }
  })
  let ext_hosts : Array[String] = []
  for er in ext_refs {
    ext_hosts.push(er.0.entity)
  }
  let anc_tgts : Array[String] = []
  for la in lkp_anchors {
    anc_tgts.push(la.1)
  }
  let rev_hosts : Array[String] = []
  for lr in lkp_revs {
    rev_hosts.push(lr.0.entity)
  }
  for ln in lkp_nulls {
    rev_hosts.push(ln.0)
  }
  (
    entity,
    [[entity], inline_hosts, ext_hosts, anc_tgts, rev_hosts, kp_del_risk],
  )
}

///|
fn flat_plan_lock_footprint(
  ep : FlatEntityExecPlan,
  lock_ord : Map[String, Int32],
) -> Map[String, Bool] {
  let fp : Map[String, Bool] = Map([])
  let (_, phases) = flat_plan_lock_phases(ep, lock_ord)
  for ph in phases {
    for e in ph {
      fp[e] = true
    }
  }
  fp
}

///|
fn stmt_contains_refuse(stmt : @ontology.TransitionStmt) -> Bool {
  match stmt {
    @ontology.TransitionStmt::Refuse(..) => true
    @ontology.TransitionStmt::Skip
    | @ontology.TransitionStmt::Patch(_)
    | @ontology.TransitionStmt::Delete(_) => false
    @ontology.TransitionStmt::Branch(then_branch~, else_branch~, ..) =>
      stmt_contains_refuse(then_branch) || stmt_contains_refuse(else_branch)
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) =>
      stmt_contains_refuse(on_born) || stmt_contains_refuse(on_existing)
  }
}

///|
fn flat_plan_has_kp_delete_risk(ep : FlatEntityExecPlan) -> Bool {
  match ep {
    FlatEntityExecPlan::Birth(kp_has_delete_risk~, ..)
    | FlatEntityExecPlan::Update(kp_has_delete_risk~, ..)
    | FlatEntityExecPlan::Delete(kp_has_delete_risk~, ..) =>
      kp_has_delete_risk.length() > 0
  }
}

///|
/// Returns `true` iff a single Mode C `FlatEntityExecPlan`'s internal lock acquisition phases
/// never acquire a first row lock on a lower-rank entity from a different `G_tbl` SCC after
/// already locking a higher-rank entity (`DEF-C47-02`). Entities in the same gated `G_tbl`
/// SCC as `ep.entity` are already exclusively serialized from transaction start by
/// `pg_advisory_xact_lock` and cannot participate in a lock-wait cycle.
fn flat_plan_is_internally_monotonic(
  ep : FlatEntityExecPlan,
  lock_ord : Map[String, Int32],
  scc_id_of : Map[String, Int32],
  gated_scc_of : Map[String, Bool],
) -> Bool {
  let (root_ent, phases) = flat_plan_lock_phases(ep, lock_ord)
  let root_scc = scc_id_of.get(root_ent).unwrap_or(-1)
  let root_gated = gated_scc_of.get(root_ent).unwrap_or(false)
  let locked_ents : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  for ph in phases {
    for y in ph {
      if seen.contains(y) {
        continue
      }
      let sy = scc_id_of.get(y).unwrap_or(-1)
      if root_gated && sy == root_scc {
        seen[y] = true
        locked_ents.push(y)
        continue
      }
      let oy = lock_ord.get(y).unwrap_or(999999)
      for x in locked_ents {
        let sx = scc_id_of.get(x).unwrap_or(-2)
        if sx != sy {
          let ox = lock_ord.get(x).unwrap_or(999999)
          if ox > oy || (ox == oy && x.lexical_compare(y) > 0) {
            return false
          }
        }
      }
      seen[y] = true
      locked_ents.push(y)
    }
  }
  true
}

///|
/// Partitions a non-WAR-cycle layer into strictly ordered contiguous Mode C (zero-row-pull)
/// and Mode D (`FoldOp`) segments along `G_tbl.entity_lock_order`, enforcing the unified
/// layer-wide `G_tbl` lock-order invariant across 100% Mode C, 100% Mode D, and arbitrary
/// hybrid layers (including all read/write/IVM/Lookup footprints, zero fast-path bypass,
/// zero upper/lower bound omissions) (`DEF-C45-02`, `DEF-C46-01`, `DEF-C47-02`).
fn Engine::partition_layer_mode_c_and_mode_d(
  self : Engine,
  lp_opt : @plan.CompiledLayerPlan?,
  active_decls : Array[ActiveLayerDecl],
  input : DispatchInput,
  param_types : Map[String, @ontology.ColumnValueType],
  all_gates : Array[@ontology.GateDecl],
  already_used_dispatch_reached : Bool,
  _tx_locked_entities : Map[String, Bool],
) -> Array[LayerExecSegment] raise EngineError {
  if active_decls.length() == 0 {
    return []
  }
  let lp = match lp_opt {
    Some(p) => p
    None => return [LayerExecSegment::ModeD(active_decls)]
  }
  if lp.mixed_fold_set_entities.length() > 0 || lp.has_cross_table_war_cycle {
    return [LayerExecSegment::ModeD(active_decls)]
  }

  let fold_ents : Map[String, Bool] = Map([])
  for fe in lp.fold_entities {
    fold_ents[fe] = true
  }

  // Group active declarations by target entity
  let by_ent : Map[String, Array[ActiveLayerDecl]] = Map([])
  let ent_list : Array[String] = []
  for ad in active_decls {
    let e = ad.decl.target_ent
    match by_ent.get(e) {
      Some(arr) => arr.push(ad)
      None => {
        by_ent[e] = [ad]
        ent_list.push(e)
      }
    }
  }

  // Build strict total order over all entities from `G_tbl.entity_lock_order` (`DEF-C47-02`).
  // Never sort by lexicographic `lp.war_entity_order`, which can invert `G_tbl`; any genuine
  // cross-entity WAR dependency (`u` reads `v` written in the same layer) is handled via
  // `entities_coupled` merging `{u, v}` into a single `s0`-snapshot Mode D segment!
  let lock_ord : Map[String, Int32] = Map([])
  for pair in self.plan.table_write_graph().entity_lock_order {
    lock_ord[pair.0] = pair.1
  }
  let scc_id_of : Map[String, Int32] = Map([])
  let gated_scc_of : Map[String, Bool] = Map([])
  for scc in self.plan.table_write_graph().sccs {
    let is_gated = scc.advisory_gate_id is Some(_)
    for e in scc.entities {
      scc_id_of[e] = scc.scc_id
      gated_scc_of[e] = is_gated
    }
  }
  fn lock_rank_cmp(a : String, b : String) -> Int32 {
    let oa = lock_ord.get(a).unwrap_or(999999)
    let ob = lock_ord.get(b).unwrap_or(999999)
    let c = oa.compare(ob)
    if c != 0 {
      c
    } else {
      a.lexical_compare(b)
    }
  }

  ent_list.sort_by(lock_rank_cmp)

  // Phase 1: Pure validation & SQL compilation per entity (zero DB calls!)
  let cand_c : Map[String, FlatEntityExecPlan] = Map([])
  let mode_d_ent : Map[String, Bool] = Map([])
  for ent in ent_list {
    if fold_ents.contains(ent) {
      mode_d_ent[ent] = true
      continue
    }
    let spec = match self.entity_map.get(ent) {
      Some(s) => s
      None => {
        mode_d_ent[ent] = true
        continue
      }
    }
    let ads = by_ent[ent]
    let mut all_born = true
    let mut all_upd = true
    let mut all_del = true
    for ad in ads {
      if ad.decl.pure_born {
        all_upd = false
        all_del = false
      } else if ad.decl.deletes_row {
        all_born = false
        all_upd = false
        if !stmt_is_pure_delete(ad.decl.body) {
          all_del = false
        }
      } else {
        all_born = false
        all_del = false
      }
    }
    if !all_born && !all_upd && !all_del {
      mode_d_ent[ent] = true
      continue
    }
    let plan_opt = if all_born {
      prepare_flat_birth_plan(self, spec, ads, input, param_types)
    } else if all_del {
      prepare_flat_delete_plan(self, spec, ads, input, param_types)
    } else {
      prepare_flat_update_plan(
        self, spec, ads, input, param_types, already_used_dispatch_reached,
      )
    }
    match plan_opt {
      Some(p) =>
        if flat_plan_is_internally_monotonic(
            p, lock_ord, scc_id_of, gated_scc_of,
          ) {
          cand_c[ent] = p
        } else {
          mode_d_ent[ent] = true
        }
      None => mode_d_ent[ent] = true
    }
  }

  // Cross-entity refusal arbitration (`F-03`, `F-04`, `D-03`, `R-05`):
  // Separate explicit refusals (`TransitionStmt::Refuse` / `on_zero_match_refuse`) from
  // `pure_born` (`MatchBorn` `DUPLICATE_PRIMARY_KEY`).
  // Demote refusable Mode C candidates to Mode D iff:
  // (a) `explicit_refuse_ent_count >= 1 && refusable_ent_count >= 2` (covers multi-segment
  //     `on_zero_match_refuse` [F-03] and cross-table `Refuse`/`on_zero_match_refuse` vs
  //     `MatchBorn` [F-04]), OR
  // (b) `explicit_refuse_ent_count == 0 && pure_born_ent_count >= 2` AND there exists a
  //     `G_tbl`-ordered pair `(E_i, E_j)` (`i < j`, across BOTH `cand_c` and `mode_d_ent`)
  //     with `max_born_key(E_i) >= min_born_key(E_j)` under `(decl_ordinal, decl_name.lexical_compare)`.
  // Strictly monotonic pure-birth layers (e.g. deferred-FK `child_then_parent`) and layers
  // with <= 1 refusable entity retain 100% Mode C `O(1)` SQL / 0-Seq-Scan pushdown.
  fn cmp_born_ref_key(a : (Int32, String), b : (Int32, String)) -> Int32 {
    let c0 = a.0.compare(b.0)
    if c0 != 0 {
      c0
    } else {
      a.1.lexical_compare(b.1)
    }
  }
  let ent_has_explicit_refuse : Map[String, Bool] = Map([])
  let ent_has_pure_born : Map[String, Bool] = Map([])
  let ent_can_refuse : Map[String, Bool] = Map([])
  let pure_born_bounds : Array[((Int32, String), (Int32, String))] = []
  let mut explicit_refuse_ent_count : Int32 = 0
  let mut refusable_ent_count : Int32 = 0
  for ent in ent_list {
    let mut has_expl = false
    let mut has_born = false
    let mut min_bk : (Int32, String)? = None
    let mut max_bk : (Int32, String)? = None
    for ad in by_ent[ent] {
      if stmt_contains_refuse(ad.decl.body) ||
        ad.decl.on_zero_match_refuse is Some(_) {
        has_expl = true
      }
      if ad.decl.pure_born {
        has_born = true
        let bk = (ad.decl.decl_ordinal, ad.decl.name)
        min_bk = match min_bk {
          None => Some(bk)
          Some(prev) =>
            if cmp_born_ref_key(bk, prev) < 0 {
              Some(bk)
            } else {
              Some(prev)
            }
        }
        max_bk = match max_bk {
          None => Some(bk)
          Some(prev) =>
            if cmp_born_ref_key(bk, prev) > 0 {
              Some(bk)
            } else {
              Some(prev)
            }
        }
      }
    }
    let can_ref = has_expl || has_born
    ent_has_explicit_refuse[ent] = has_expl
    ent_has_pure_born[ent] = has_born
    ent_can_refuse[ent] = can_ref
    if has_expl {
      explicit_refuse_ent_count = explicit_refuse_ent_count + 1
    }
    if can_ref {
      refusable_ent_count = refusable_ent_count + 1
    }
    match (min_bk, max_bk) {
      (Some(lo), Some(hi)) => pure_born_bounds.push((lo, hi))
      _ => ()
    }
  }
  let mut need_demote_refusable = explicit_refuse_ent_count >= 1 &&
    refusable_ent_count >= 2
  if !need_demote_refusable &&
    explicit_refuse_ent_count == 0 &&
    pure_born_bounds.length() >= 2 {
    for i = 0; i < pure_born_bounds.length(); i = i + 1 {
      let hi_i = pure_born_bounds[i].1
      for j = i + 1; j < pure_born_bounds.length(); j = j + 1 {
        let lo_j = pure_born_bounds[j].0
        if cmp_born_ref_key(hi_i, lo_j) >= 0 {
          need_demote_refusable = true
          break
        }
      }
      if need_demote_refusable {
        break
      }
    }
  }
  let _ = ent_has_explicit_refuse
  if need_demote_refusable && cand_c.length() > 0 {
    let demote_ents : Array[String] = []
    for ent, _ in cand_c {
      let should_demote = if explicit_refuse_ent_count >= 1 {
        ent_can_refuse.get(ent).unwrap_or(false)
      } else {
        ent_has_pure_born.get(ent).unwrap_or(false)
      }
      if should_demote {
        demote_ents.push(ent)
      }
    }
    for ent in demote_ents {
      cand_c.remove(ent)
      mode_d_ent[ent] = true
    }
  }

  // Fast path: 100% Mode D (no Mode C candidates)
  if cand_c.length() == 0 {
    return [LayerExecSegment::ModeD(active_decls)]
  }
  // Fast path: single-entity Mode C (already verified internally monotonic!)
  if ent_list.length() == 1 {
    match cand_c.get(ent_list[0]) {
      Some(p) => return [LayerExecSegment::ModeC([p])]
      None => return [LayerExecSegment::ModeD(active_decls)]
    }
  }

  // Compute exact lock footprints (`mode_c_lock_fp` and `mode_d_lock_fp`) & coupling footprints
  // for EVERY entity in the layer (including 100% Mode C layers — NO bypass!).
  let write_fp_by_ent : Map[String, Map[String, Bool]] = Map([])
  let read_fp_by_ent : Map[String, Map[String, Bool]] = Map([])
  let mode_c_fp_by_ent : Map[String, Map[String, Bool]] = Map([])
  let mode_d_fp_by_ent : Map[String, Map[String, Bool]] = Map([])
  let tags_by_ent : Map[String, Map[String, Bool]] = Map([])

  for ent in ent_list {
    let ads = by_ent[ent]
    let wfp : Map[String, Bool] = Map([(ent, true)])
    let rfp : Map[String, Bool] = Map([(ent, true)])
    let d_needed = compute_needed_fold_entities(self, ads)
    for ne in d_needed {
      rfp[ne] = true
    }
    for ad in ads {
      let d = ad.decl
      for wc, _ in d.w_cols {
        wfp[wc.entity] = true
        for dcr in self.plan.derived_graph().closure_of(wc) {
          wfp[dcr.entity] = true
        }
      }
      for fc, _ in d.fact_init_cols {
        wfp[fc.entity] = true
        for dcr in self.plan.derived_graph().closure_of(fc) {
          wfp[dcr.entity] = true
        }
      }
      if d.deletes_row {
        for
          dcr in self.plan
          .derived_graph()
          .closure_of(@ontology.ColRef::new(ent, "id")) {
          wfp[dcr.entity] = true
        }
        match self.entity_map.get(ent) {
          Some(sp) =>
            for cdecl in sp.columns() {
              match cdecl.role {
                @ontology.ColumnRoleKind::Derived => ()
                _ =>
                  for
                    dcr in self.plan
                    .derived_graph()
                    .closure_of(@ontology.ColRef::new(ent, cdecl.name)) {
                    wfp[dcr.entity] = true
                  }
              }
            }
          None => ()
        }
      }
      if d.pure_born || d.key_or_born {
        match self.entity_map.get(ent) {
          Some(sp) =>
            for dd in sp.derived() {
              wfp[dd.entity()] = true
            }
          None => ()
        }
      }
    }
    // Include any derived host/target entity directly driven by `ent`
    for d_cr, ddef in self.derived_defs {
      match ddef {
        @ontology.DerivedDef::GroupAggregate(source_entity~, ..)
        | @ontology.DerivedDef::Extremum(source_entity~, ..) =>
          if source_entity == ent {
            wfp[d_cr.entity] = true
          }
        @ontology.DerivedDef::Lookup(target_entity~, ..) =>
          if target_entity == ent {
            wfp[d_cr.entity] = true
          } else if d_cr.entity == ent {
            wfp[target_entity] = true
            rfp[target_entity] = true
          }
        @ontology.DerivedDef::KeyedProjection(
          source_entity~,
          extra_sources~,
          ..
        ) => {
          if source_entity == ent {
            wfp[d_cr.entity] = true
          }
          for es in extra_sources {
            if es.source_entity == ent {
              wfp[d_cr.entity] = true
            }
          }
        }
        @ontology.DerivedDef::SameRowScalar(..) => ()
      }
    }
    for g in all_gates {
      if g.entity() == ent {
        expr_collect_entities(g.predicate(), rfp)
      }
    }
    write_fp_by_ent[ent] = wfp
    read_fp_by_ent[ent] = rfp

    let dfp : Map[String, Bool] = Map([])
    for ne in d_needed {
      dfp[ne] = true
    }
    for we, _ in wfp {
      dfp[we] = true
    }
    mode_d_fp_by_ent[ent] = dfp

    match cand_c.get(ent) {
      Some(ep) => mode_c_fp_by_ent[ent] = flat_plan_lock_footprint(ep, lock_ord)
      None => ()
    }

    let tm : Map[String, Bool] = Map([])
    for ad in ads {
      match ad.decl.transition_tag {
        Some(tag) => tm[tag] = true
        None => ()
      }
    }
    tags_by_ent[ent] = tm
  }

  fn entities_coupled(u : String, v : String) -> Bool {
    if u == v {
      return true
    }
    let uw = write_fp_by_ent[u]
    let ur = read_fp_by_ent[u]
    let vw = write_fp_by_ent[v]
    let vr = read_fp_by_ent[v]
    if map_sets_intersect(uw, vr) ||
      map_sets_intersect(ur, vw) ||
      map_sets_intersect(uw, vw) {
      return true
    }
    map_sets_intersect(tags_by_ent[u], tags_by_ent[v])
  }

  // Assign every entity name appearing anywhere in any footprint a unique integer rank
  // matching `lock_rank_cmp` so span intersection is an exact O(1) integer interval test!
  let all_fp_ents : Array[String] = []
  let all_fp_seen : Map[String, Bool] = Map([])
  fn reg_fp_ent(name : String) -> Unit {
    if !all_fp_seen.contains(name) {
      all_fp_seen[name] = true
      all_fp_ents.push(name)
    }
  }
  for ent in ent_list {
    reg_fp_ent(ent)
    for x, _ in mode_d_fp_by_ent[ent] {
      reg_fp_ent(x)
    }
    match mode_c_fp_by_ent.get(ent) {
      Some(m) =>
        for x, _ in m {
          reg_fp_ent(x)
        }
      None => ()
    }
  }
  all_fp_ents.sort_by(lock_rank_cmp)
  let dense_rank : Map[String, Int32] = Map([])
  for ri = 0; ri < all_fp_ents.length(); ri = ri + 1 {
    dense_rank[all_fp_ents[ri]] = ri
  }

  let k = ent_list.length()

  // Unified Layer-Wide Interval & Coupling Fixpoint (`DEF-C47-02`):
  // Every entity `i` in `ent_list` has an active lock footprint `fp(i)` (Mode C exact
  // footprint if in `cand_c`, else Mode D full read+write+IVM footprint) and a dense
  // `G_tbl` rank span `[min_r(i), max_r(i)]`.
  // Any two entities that are coupled OR whose `G_tbl` rank spans intersect (or fall inside
  // the transitive span / position interval of a merged component) MUST execute together
  // in ONE single `G_tbl`-ordered Mode D segment!
  // On convergence, all emitted components (singleton Mode C entities or contiguous Mode D
  // slices) have pairwise strictly disjoint `G_tbl` rank spans:
  //   max_r(C_0) < min_r(C_1) <= max_r(C_1) < ... < min_r(C_{m-1}),
  // proving 100% strict `G_tbl` monotonicity across the entire layer!
  let mut comp_intervals : Array[(Int32, Int32, Bool)] = []
  let mut changed = true
  while changed {
    changed = false
    let min_r : Array[Int32] = Array::make(k, 0)
    let max_r : Array[Int32] = Array::make(k, 0)
    for i = 0; i < k; i = i + 1 {
      let ent = ent_list[i]
      let fp = if cand_c.contains(ent) {
        mode_c_fp_by_ent[ent]
      } else {
        mode_d_fp_by_ent[ent]
      }
      let mut lo_r = dense_rank[ent]
      let mut hi_r = lo_r
      for x, _ in fp {
        let rx = dense_rank[x]
        if rx < lo_r {
          lo_r = rx
        }
        if rx > hi_r {
          hi_r = rx
        }
      }
      min_r[i] = lo_r
      max_r[i] = hi_r
    }

    // Union-Find over `0..k-1`
    let parent : Array[Int32] = Array::makei(k, fn(idx) { idx })
    fn uf_find(x : Int32) -> Int32 {
      let mut cur = x
      while parent[cur] != cur {
        parent[cur] = parent[parent[cur]]
        cur = parent[cur]
      }
      cur
    }
    fn uf_union(a : Int32, b : Int32) -> Bool {
      let ra = uf_find(a)
      let rb = uf_find(b)
      if ra != rb {
        if ra < rb {
          parent[rb] = ra
        } else {
          parent[ra] = rb
        }
        true
      } else {
        false
      }
    }

    // Pure Mode C `Birth` child -> pure Mode C `Birth` IVM host at exact non-inverting
    // boundary `max_r[i] == min_r[j] == dense_rank[ent_list[j]]` (`def_ctp_1` deferred-FK
    // child-then-parent backfill): `e_i` executes before `e_j` in strict `G_tbl` order
    // (`R(e_i) < R(e_j)`), and `e_j`'s post-birth `born_host_recomputes` reads `e_i` cleanly.
    fn is_pure_birth_ivm_handoff(i : Int32, j : Int32) -> Bool {
      if i >= j {
        return false
      }
      let ei = ent_list[i]
      let ej = ent_list[j]
      match (cand_c.get(ei), cand_c.get(ej)) {
        (
          Some(FlatEntityExecPlan::Birth(..)),
          Some(FlatEntityExecPlan::Birth(..)),
        ) =>
          max_r[i] == min_r[j] &&
          min_r[j] == dense_rank[ej] &&
          !map_sets_intersect(tags_by_ent[ei], tags_by_ent[ej])
        _ => false
      }
    }

    // 1. Union all coupled pairs and directly rank-overlapping pairs
    for i = 0; i < k; i = i + 1 {
      for j = i + 1; j < k; j = j + 1 {
        if is_pure_birth_ivm_handoff(i, j) {
          continue
        }
        if entities_coupled(ent_list[i], ent_list[j]) ||
          (min_r[i] <= max_r[j] && min_r[j] <= max_r[i]) {
          let _ = uf_union(i, j)
        }
      }
    }

    // 2. Transitive closure over component position intervals `[lo_pos, hi_pos]`
    //    AND component rank spans `[comp_min_r, comp_max_r]` until stable
    let mut uf_changed = true
    while uf_changed {
      uf_changed = false
      let c_lo_pos : Map[Int32, Int32] = Map([])
      let c_hi_pos : Map[Int32, Int32] = Map([])
      let c_min_r : Map[Int32, Int32] = Map([])
      let c_max_r : Map[Int32, Int32] = Map([])
      let roots : Array[Int32] = []
      for i = 0; i < k; i = i + 1 {
        let r = uf_find(i)
        if !c_lo_pos.contains(r) {
          roots.push(r)
          c_lo_pos[r] = i
          c_hi_pos[r] = i
          c_min_r[r] = min_r[i]
          c_max_r[r] = max_r[i]
        } else {
          if i < c_lo_pos[r] {
            c_lo_pos[r] = i
          }
          if i > c_hi_pos[r] {
            c_hi_pos[r] = i
          }
          if min_r[i] < c_min_r[r] {
            c_min_r[r] = min_r[i]
          }
          if max_r[i] > c_max_r[r] {
            c_max_r[r] = max_r[i]
          }
        }
      }
      // Absorb any entity sitting inside a component's position span `[lo_pos, hi_pos]`
      for r in roots {
        let lp_i = c_lo_pos[r]
        let hp_i = c_hi_pos[r]
        for idx = lp_i; idx <= hp_i; idx = idx + 1 {
          if uf_union(r, idx) {
            uf_changed = true
          }
        }
      }
      // Merge any two components whose position spans OR rank spans intersect
      for a = 0; a < roots.length(); a = a + 1 {
        let ra = roots[a]
        for b = a + 1; b < roots.length(); b = b + 1 {
          let rb = roots[b]
          let pos_overlap = c_lo_pos[ra] <= c_hi_pos[rb] &&
            c_lo_pos[rb] <= c_hi_pos[ra]
          let rank_overlap = c_min_r[ra] <= c_max_r[rb] &&
            c_min_r[rb] <= c_max_r[ra]
          let birth_handoff_only = !pos_overlap &&
            c_lo_pos[ra] == c_hi_pos[ra] &&
            c_lo_pos[rb] == c_hi_pos[rb] &&
            (
              is_pure_birth_ivm_handoff(c_lo_pos[ra], c_lo_pos[rb]) ||
              is_pure_birth_ivm_handoff(c_lo_pos[rb], c_lo_pos[ra])
            )
          if pos_overlap || (rank_overlap && !birth_handoff_only) {
            if uf_union(ra, rb) {
              uf_changed = true
            }
          }
        }
      }
    }

    // Collect final contiguous components `(lo_pos, hi_pos, is_mode_d)`
    let comp_lo : Map[Int32, Int32] = Map([])
    let comp_hi : Map[Int32, Int32] = Map([])
    let comp_has_d : Map[Int32, Bool] = Map([])
    let final_roots : Array[Int32] = []
    for i = 0; i < k; i = i + 1 {
      let r = uf_find(i)
      let is_d = mode_d_ent.contains(ent_list[i])
      if !comp_lo.contains(r) {
        final_roots.push(r)
        comp_lo[r] = i
        comp_hi[r] = i
        comp_has_d[r] = is_d
      } else {
        if i < comp_lo[r] {
          comp_lo[r] = i
        }
        if i > comp_hi[r] {
          comp_hi[r] = i
        }
        if is_d {
          comp_has_d[r] = true
        }
      }
    }

    comp_intervals = []
    for r in final_roots {
      let lo_p = comp_lo[r]
      let hi_p = comp_hi[r]
      let is_mode_d = hi_p > lo_p || comp_has_d[r]
      comp_intervals.push((lo_p, hi_p, is_mode_d))
      if is_mode_d {
        for idx = lo_p; idx <= hi_p; idx = idx + 1 {
          let ent = ent_list[idx]
          if cand_c.contains(ent) {
            cand_c.remove(ent)
            mode_d_ent[ent] = true
            changed = true
          }
        }
      }
    }
  }

  if cand_c.length() == 0 {
    return [LayerExecSegment::ModeD(active_decls)]
  }

  // Sort disjoint contiguous components strictly by `lo_pos` (== strictly ascending `G_tbl` rank!)
  comp_intervals.sort_by(fn(a, b) { a.0.compare(b.0) })

  let segments : Array[LayerExecSegment] = []
  let mut cur_c : Array[FlatEntityExecPlan] = []
  for iv in comp_intervals {
    let lo_p = iv.0
    let hi_p = iv.1
    let is_mode_d = iv.2
    if is_mode_d {
      if cur_c.length() > 0 {
        segments.push(LayerExecSegment::ModeC(cur_c))
        cur_c = []
      }
      let d_decls : Array[ActiveLayerDecl] = []
      for idx = lo_p; idx <= hi_p; idx = idx + 1 {
        for ad in by_ent[ent_list[idx]] {
          d_decls.push(ad)
        }
      }
      segments.push(LayerExecSegment::ModeD(d_decls))
    } else {
      let ent = ent_list[lo_p]
      match cand_c.get(ent) {
        Some(ep) => {
          cur_c.push(ep)
          // Flush immediately if this Mode C entity has KP zero-multiplicity cleanup so
          // `IvmKeyedProjectionDeleteZero` executes strictly before any higher-rank entity!
          if flat_plan_has_kp_delete_risk(ep) {
            segments.push(LayerExecSegment::ModeC(cur_c))
            cur_c = []
          }
        }
        None => {
          if cur_c.length() > 0 {
            segments.push(LayerExecSegment::ModeC(cur_c))
            cur_c = []
          }
          segments.push(LayerExecSegment::ModeD(by_ent[ent]))
        }
      }
    }
  }
  if cur_c.length() > 0 {
    segments.push(LayerExecSegment::ModeC(cur_c))
  }
  segments
}

///|
/// Executes a pre-validated list of zero-row-pull Mode C `FlatEntityExecPlan`s on PG 18,
/// returning `(newly_used_dispatch_reached, emitted_triggers, entered_states)` (`DEF-C45-02`).
async fn Engine::execute_flat_entity_plans_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  layer : Int32,
  ent_plans : Array[FlatEntityExecPlan],
  reached : Map[ReachedKey, Array[ReachedCauseRecord]],
  created_ids_by_ent : Map[String, Array[String]],
  touched_ids_by_ent : Map[String, Map[String, Bool]],
  deleted_ids_by_ent : Map[String, Map[String, Bool]],
  deleted_blob_refs_set : Map[String, Bool],
  deleted_subject_hop_vals : Map[(String, String), Array[@driver.SqlValue]],
  updated_max_version_by_ent : Map[String, Int64],
  all_reached_causes : Array[ReachedCauseRecord],
  tx_initial_state : Map[(String, String, String), String?],
  tx_entered_states : Map[(String, String, String), Bool],
  tx_visited_states_by_row : Map[(String, String, String), Array[String?]],
  tx_initial_col_vals : Map[(String, String, String), @driver.SqlValue],
) -> (
  Bool,
  Array[EmittedTrigger],
  Array[(String, String, String)],
  Array[(RefusalKey, String)],
) raise EngineError {
  if ent_plans.length() == 0 {
    return (false, [], [], [])
  }
  // Phase 2: Execute compiled parameterized set SQL on PostgreSQL 18!
  let mut used_reached = false
  let emitted_triggers : Array[EmittedTrigger] = []
  let entered_states : Array[(String, String, String)] = []
  let zero_match_refusals : Array[(RefusalKey, String)] = []
  let kp_dead_candidates : Map[String, Array[String]] = Map([])
  let kp_dead_seen : Map[(String, String), Bool] = Map([])
  let kp_delete_check_hosts : Map[String, Bool] = Map([])

  fn record_kp_dead_candidate(kp_host : String, rid : String) -> Unit {
    if !kp_dead_seen.contains((kp_host, rid)) {
      kp_dead_seen[(kp_host, rid)] = true
      match kp_dead_candidates.get(kp_host) {
        Some(arr) => arr.push(rid)
        None => kp_dead_candidates[kp_host] = [rid]
      }
    }
  }
  fn record_kp_born_id(kp_host : String, rid : String) -> Unit {
    match created_ids_by_ent.get(kp_host) {
      Some(arr) => arr.push(rid)
      None => created_ids_by_ent[kp_host] = [rid]
    }
  }
  fn prune_created_id(ent : String, rid : String) -> Unit {
    match created_ids_by_ent.get(ent) {
      Some(arr) => {
        let kept : Array[String] = []
        for x in arr {
          if x != rid {
            kept.push(x)
          }
        }
        created_ids_by_ent[ent] = kept
      }
      None => ()
    }
  }

  for ep in ent_plans {
    match ep {
      FlatEntityExecPlan::Birth(
        entity~,
        anchor_agg_ids~,
        anchor_key_hashes~,
        sql~,
        born_ids~,
        born_col_arrays~,
        state_col_name~,
        state_col_idx~,
        ivm_host_col_idx~,
        old_watch_col_idx~,
        same_row_scalar_cols~,
        host_post_scalar_cols~,
        lookup_host_anchors~,
        lookup_direct_refreshes~,
        lookup_reverse_refreshes~,
        born_host_recomputes~,
        extremum_refreshes~,
        extremum_key_tuples~,
        kp_has_delete_risk~,
        ..
      ) => {
        if born_ids.length() == 0 {
          continue
        }
        for kh in kp_has_delete_risk {
          kp_delete_check_hosts[kh] = true
        }
        // 1. Standalone deduplicated `_GroupAnchor_` pre-statement UPSERT (D-05.1)
        if anchor_agg_ids.length() > 0 {
          self.execute_group_anchor_upsert_in_tx(
            tx, anchor_agg_ids, anchor_key_hashes,
          )
        }
        let params : Array[@driver.SqlValue] = [
          @driver.SqlValue::Int(tx.tx_id()),
          @driver.SqlValue::Int(layer.to_int64()),
          @driver.SqlValue::Text(encode_pg_text_array(born_ids)),
        ]
        for arr_lit in born_col_arrays {
          params.push(@driver.SqlValue::Text(arr_lit))
        }
        let rows = tx.query(sql, params) catch {
          err => raise map_tx_error(err, tx, during_commit=false)
        }
        self.record_executed_op_tag(
          @sql_compiler.PlanOpTag::SetBirthWithChangeTag,
        )
        let ret_ids : Array[String] = []
        let affected_host_ids : Map[String, Array[String]] = Map([])
        let affected_host_seen : Map[(String, String), Bool] = Map([])
        fn mark_affected_host(hent : String, hrid : String) -> Unit {
          if !affected_host_seen.contains((hent, hrid)) {
            affected_host_seen[(hent, hrid)] = true
            match affected_host_ids.get(hent) {
              Some(arr) => arr.push(hrid)
              None => affected_host_ids[hent] = [hrid]
            }
          }
        }
        for r in rows {
          let rid = match r.get_at(0) {
            Some(@driver.SqlValue::Text(s)) => s
            _ => continue
          }
          let ver = sql_value_as_int64(
            r.get_at(1).unwrap_or(@driver.SqlValue::Int(1L)),
          ).unwrap_or(1L)
          // Check if this row carries an IVM host `_version` or KeyedProjection tag (`DEF-C23-01`)
          match ivm_host_col_idx {
            Some(hcol) =>
              match r.get_at(hcol) {
                Some(@driver.SqlValue::Text(host_tag)) => {
                  if host_tag.has_prefix("_kp_dead:") {
                    let kp_host = host_tag.clamped_view(start=9).to_owned()
                    record_kp_dead_candidate(kp_host, rid)
                    continue
                  }
                  if host_tag.has_prefix("_kp_born:") {
                    let kp_host = host_tag.clamped_view(start=9).to_owned()
                    record_kp_born_id(kp_host, rid)
                    record_touched_row_and_version(
                      touched_ids_by_ent, updated_max_version_by_ent, kp_host, rid,
                      ver,
                    )
                    match old_watch_col_idx {
                      Some(oci) =>
                        match r.get_at(oci) {
                          Some(raw_j) =>
                            record_tx_initial_vals_from_json(
                              self, tx_initial_col_vals, kp_host, rid, raw_j,
                            )
                          None => ()
                        }
                      None => ()
                    }
                    mark_affected_host(kp_host, rid)
                    continue
                  }
                  if host_tag.has_prefix("_kp:") {
                    let kp_host = host_tag.clamped_view(start=4).to_owned()
                    record_touched_row_and_version(
                      touched_ids_by_ent, updated_max_version_by_ent, kp_host, rid,
                      ver,
                    )
                    match old_watch_col_idx {
                      Some(oci) =>
                        match r.get_at(oci) {
                          Some(raw_j) =>
                            record_tx_initial_vals_from_json(
                              self, tx_initial_col_vals, kp_host, rid, raw_j,
                            )
                          None => ()
                        }
                      None => ()
                    }
                    mark_affected_host(kp_host, rid)
                    continue
                  }
                  record_touched_row_and_version(
                    touched_ids_by_ent, updated_max_version_by_ent, host_tag, rid,
                    ver,
                  )
                  match old_watch_col_idx {
                    Some(oci) =>
                      match r.get_at(oci) {
                        Some(raw_j) =>
                          record_tx_initial_vals_from_json(
                            self, tx_initial_col_vals, host_tag, rid, raw_j,
                          )
                        None => ()
                      }
                    None => ()
                  }
                  mark_affected_host(host_tag, rid)
                  continue
                }
                _ => ()
              }
            None => ()
          }
          ret_ids.push(rid)
          match created_ids_by_ent.get(entity) {
            Some(arr) => arr.push(rid)
            None => created_ids_by_ent[entity] = [rid]
          }
          record_touched_row_and_version(
            touched_ids_by_ent, updated_max_version_by_ent, entity, rid, ver,
          )
          emitted_triggers.push({
            entity,
            row_id: rid,
            state: "",
            is_born: true,
          })
          match (state_col_name, state_col_idx) {
            (Some(sc), Some(_)) =>
              match r.get_at(2) {
                Some(@driver.SqlValue::Text(st)) => {
                  emitted_triggers.push({
                    entity,
                    row_id: rid,
                    state: st,
                    is_born: false,
                  })
                  entered_states.push((entity, st, rid))
                  record_tx_state_entry(
                    tx_entered_states,
                    tx_visited_states_by_row,
                    entity,
                    sc,
                    rid,
                    Some(st),
                  )
                }
                _ => ()
              }
            _ => ()
          }
        }
        // 2. Exact-once indexed recompute for newly born host rows (D-05.1, D-05.2)
        if born_host_recomputes.length() > 0 && ret_ids.length() > 0 {
          for bhr in born_host_recomputes {
            let d_cr = bhr.0
            match bhr.1 {
              @ontology.DerivedDef::GroupAggregate(
                source_entity~,
                group_by_fks~,
                agg~,
                filter~,
              ) => {
                let src_subst = @sql_compiler.build_same_row_scalar_subst_map(
                  self.plan,
                  source_entity,
                  table_alias="s",
                )
                let rec_sql = @sql_compiler.compile_group_agg_recompute_sql(
                  d_cr.entity,
                  d_cr.col,
                  source_entity,
                  group_by_fks,
                  agg,
                  filter,
                  self.col_types,
                  src_subst,
                )
                let _ = tx.execute(rec_sql, [
                  @driver.SqlValue::Text(encode_pg_text_array(ret_ids)),
                ]) catch {
                  err => raise map_tx_error(err, tx, during_commit=false)
                }
                self.record_executed_op_tag(
                  @sql_compiler.PlanOpTag::IvmCountSumDeltaTag,
                )
                for hrid in ret_ids {
                  mark_affected_host(d_cr.entity, hrid)
                }
              }
              @ontology.DerivedDef::Extremum(
                source_entity~,
                group_by_fks~,
                kind~,
                order_col~,
                value_col~,
                filter~,
              ) => {
                let src_subst = @sql_compiler.build_same_row_scalar_subst_map(
                  self.plan,
                  source_entity,
                  table_alias="s",
                )
                let rec_sql = @sql_compiler.compile_extremum_recompute_sql(
                  d_cr.entity,
                  d_cr.col,
                  source_entity,
                  group_by_fks,
                  kind,
                  order_col,
                  value_col,
                  filter,
                  self.col_types,
                  src_subst,
                )
                let _ = tx.execute(rec_sql, [
                  @driver.SqlValue::Text(encode_pg_text_array(ret_ids)),
                ]) catch {
                  err => raise map_tx_error(err, tx, during_commit=false)
                }
                self.record_executed_op_tag(
                  @sql_compiler.PlanOpTag::IvmExtremumRefreshTag,
                )
                for hrid in ret_ids {
                  mark_affected_host(d_cr.entity, hrid)
                }
              }
              _ => ()
            }
          }
        }
        // 3. Full-child-write host-locking `Latest/Earliest` refresh (D-05.2, DEF-C23-01)
        for ei = 0; ei < extremum_refreshes.length(); ei = ei + 1 {
          let (d_cr, edef) = extremum_refreshes[ei]
          let tuples = extremum_key_tuples[ei]
          match edef {
            @ontology.DerivedDef::Extremum(
              source_entity~,
              group_by_fks~,
              kind~,
              order_col~,
              value_col~,
              filter~,
            ) => {
              let src_subst = @sql_compiler.build_same_row_scalar_subst_map(
                self.plan,
                source_entity,
                table_alias="s",
              )
              let op = @sql_compiler.compile_extremum_refresh_op(
                d_cr.entity,
                d_cr.col,
                source_entity,
                group_by_fks,
                kind,
                order_col,
                value_col,
                filter,
                self.col_types,
                src_subst,
              )
              let esql = match op {
                @sql_compiler.SqlPlanOp::IvmExtremumRefresh(sql~, ..) => sql
                _ => ""
              }
              let eparams = encode_key_tuple_params(
                tuples,
                d_cr.entity,
                group_by_fks,
                self.col_types,
              )
              let erows = tx.query(esql, eparams) catch {
                err => raise map_tx_error(err, tx, during_commit=false)
              }
              self.record_executed_op_tag(op.op_tag())
              let d_cty = self.col_types.get(d_cr)
              for er in erows {
                match er.get_at(0) {
                  Some(@driver.SqlValue::Text(hrid)) => {
                    let hver = sql_value_as_int64(
                      er.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
                    ).unwrap_or(0L)
                    record_touched_row_and_version(
                      touched_ids_by_ent,
                      updated_max_version_by_ent,
                      d_cr.entity,
                      hrid,
                      hver,
                    )
                    let old_v = parse_old_text_sql_value(
                      er.get_at(2).unwrap_or(@driver.SqlValue::Null),
                      d_cty,
                    )
                    record_tx_initial_col_val(
                      tx_initial_col_vals,
                      d_cr.entity,
                      hrid,
                      d_cr.col,
                      old_v,
                    )
                    mark_affected_host(d_cr.entity, hrid)
                  }
                  _ => ()
                }
              }
            }
            _ => ()
          }
        }
        self.run_flat_post_dml_refreshes_in_tx(
          tx, entity, ret_ids, same_row_scalar_cols, host_post_scalar_cols, affected_host_ids,
          lookup_host_anchors, lookup_direct_refreshes, lookup_reverse_refreshes,
          touched_ids_by_ent, updated_max_version_by_ent, tx_initial_col_vals,
        )
      }
      FlatEntityExecPlan::Update(
        entity~,
        anchor_sql_opt~,
        lateral_locks~,
        sql~,
        extra_params~,
        state_col_name~,
        state_col_idx~,
        ivm_host_col_idx~,
        old_watch_col_idx~,
        reached_spec_opt~,
        same_row_scalar_cols~,
        host_post_scalar_cols~,
        lookup_host_anchors~,
        lookup_direct_refreshes~,
        lookup_reverse_refreshes~,
        extremum_refreshes~,
        ext_key_tags~,
        kp_has_delete_risk~,
        on_zero_match_refuse~,
        ..
      ) => {
        for kh in kp_has_delete_risk {
          kp_delete_check_hosts[kh] = true
        }
        // 1. Standalone deduplicated `_GroupAnchor_` pre-statement UPSERT (D-05.1)
        match anchor_sql_opt {
          Some((asql, aparams)) => {
            let _ = tx.execute(asql, aparams) catch {
              err => raise map_tx_error(err, tx, during_commit=false)
            }
            self.record_executed_op_tag(
              @sql_compiler.PlanOpTag::GroupAnchorUpsertTag,
            )
          }
          None => ()
        }
        // Optional deterministic multi-row `OrderedLateralLock` before set UPDATE (typed per ref_col!).
        // Enforces global `"id" COLLATE "C" ASC FOR NO KEY UPDATE` lock order across `MatchUpFk`
        // (including `parent_ref_col != "id"`), multi-cause `MatchByColEq(id, CausePkScalar)`,
        // multi-key non-PK `MatchByColEq`, and multi-branch updates with `0 Seq Scan` (`R2-B-04`, `D-06.2`),
        // while keeping single-row single-branch regular paths at 0 extra lock SQL!
        if lateral_locks.length() == 1 {
          match lateral_locks[0] {
            ModeCLateralLockSpec::ByColValues(ref_col~, vals~, is_multi_key~) =>
              if ref_col == "id" || !is_multi_key {
                let _ = self.execute_ordered_lateral_lock_typed(
                  tx,
                  entity,
                  vals,
                  ref_col~,
                )
              } else {
                let tbl_q = @sql_compiler.quote_pg_ident(entity)
                let rcol_q = @sql_compiler.quote_pg_ident(ref_col)
                let ref_ty = self.col_types
                  .get(@ontology.ColRef::new(entity, ref_col))
                  .unwrap_or(@ontology.ColumnValueType::Text)
                let arr_ty = @sql_compiler.pg_array_type(ref_ty)
                let lock_sql = "SELECT l.\"id\" FROM (SELECT t.\"id\" FROM \{tbl_q} AS t WHERE t.\{rcol_q} = ANY($1::\{arr_ty}) ORDER BY t.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE) AS l"
                let _ = tx.query(lock_sql, [
                  @driver.SqlValue::Text(
                    encode_pg_sql_value_array(vals, ref_ty),
                  ),
                ]) catch {
                  err => raise map_tx_error(err, tx, during_commit=false)
                }
                self.record_executed_op_tag(
                  @sql_compiler.PlanOpTag::OrderedLateralLockTag,
                )
              }
            ModeCLateralLockSpec::ByUpFk(
              parent_ref_col~,
              cause_ent~,
              fk_col~,
              cause_pks~,
            ) => {
              let tbl_q = @sql_compiler.quote_pg_ident(entity)
              let pref_q = @sql_compiler.quote_pg_ident(parent_ref_col)
              let ctbl_q = @sql_compiler.quote_pg_ident(cause_ent)
              let cfk_q = @sql_compiler.quote_pg_ident(fk_col)
              let lock_sql = "SELECT l.\"id\" FROM (SELECT t.\"id\" FROM \{tbl_q} AS t WHERE t.\{pref_q} = ANY(ARRAY(SELECT _c.\{cfk_q} FROM \{ctbl_q} AS _c WHERE _c.\"id\" = ANY($1::text[]) AND _c.\{cfk_q} IS NOT NULL)) ORDER BY t.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE) AS l"
              let _ = tx.query(lock_sql, [
                @driver.SqlValue::Text(encode_pg_text_array(cause_pks)),
              ]) catch {
                err => raise map_tx_error(err, tx, during_commit=false)
              }
              self.record_executed_op_tag(
                @sql_compiler.PlanOpTag::OrderedLateralLockTag,
              )
            }
          }
        } else if lateral_locks.length() > 1 {
          let tbl_q = @sql_compiler.quote_pg_ident(entity)
          let lock_conds : Array[String] = []
          let lock_params : Array[@driver.SqlValue] = []
          for llock in lateral_locks {
            match llock {
              ModeCLateralLockSpec::ByColValues(ref_col~, vals~, ..) => {
                let ref_ty = if ref_col == "id" {
                  @ontology.ColumnValueType::Text
                } else {
                  self.col_types
                  .get(@ontology.ColRef::new(entity, ref_col))
                  .unwrap_or(@ontology.ColumnValueType::Text)
                }
                let arr_ty = @sql_compiler.pg_array_type(ref_ty)
                lock_params.push(
                  @driver.SqlValue::Text(
                    encode_pg_sql_value_array(vals, ref_ty),
                  ),
                )
                let slot = lock_params.length()
                let rcol_q = @sql_compiler.quote_pg_ident(ref_col)
                lock_conds.push("t.\{rcol_q} = ANY($\{slot}::\{arr_ty})")
              }
              ModeCLateralLockSpec::ByUpFk(
                parent_ref_col~,
                cause_ent~,
                fk_col~,
                cause_pks~,
              ) => {
                let pref_q = @sql_compiler.quote_pg_ident(parent_ref_col)
                let ctbl_q = @sql_compiler.quote_pg_ident(cause_ent)
                let cfk_q = @sql_compiler.quote_pg_ident(fk_col)
                lock_params.push(
                  @driver.SqlValue::Text(encode_pg_text_array(cause_pks)),
                )
                let slot = lock_params.length()
                lock_conds.push(
                  "t.\{pref_q} = ANY(ARRAY(SELECT _c.\{cfk_q} FROM \{ctbl_q} AS _c WHERE _c.\"id\" = ANY($\{slot}::text[]) AND _c.\{cfk_q} IS NOT NULL))",
                )
              }
            }
          }
          let cond_buf = StringBuilder()
          for ci = 0; ci < lock_conds.length(); ci = ci + 1 {
            if ci > 0 {
              cond_buf.write_string(" OR ")
            }
            cond_buf.write_string("(\{lock_conds[ci]})")
          }
          let merged_lock_sql = "SELECT l.\"id\" FROM (SELECT t.\"id\" FROM \{tbl_q} AS t WHERE \{cond_buf.to_string()} ORDER BY t.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE) AS l"
          let _ = tx.query(merged_lock_sql, lock_params) catch {
            err => raise map_tx_error(err, tx, during_commit=false)
          }
          self.record_executed_op_tag(
            @sql_compiler.PlanOpTag::OrderedLateralLockTag,
          )
        }
        let params : Array[@driver.SqlValue] = [
          @driver.SqlValue::Int(tx.tx_id()),
          @driver.SqlValue::Int(layer.to_int64()),
        ]
        for p in extra_params {
          params.push(p)
        }
        let rows = tx.query(sql, params) catch {
          err => raise map_tx_error(err, tx, during_commit=false)
        }
        self.record_executed_op_tag(
          @sql_compiler.PlanOpTag::SetUpdateWithChangeTag,
        )
        let ret_ids : Array[String] = []
        let affected_host_ids : Map[String, Array[String]] = Map([])
        let affected_host_seen : Map[(String, String), Bool] = Map([])
        fn mark_upd_affected_host(hent : String, hrid : String) -> Unit {
          if !affected_host_seen.contains((hent, hrid)) {
            affected_host_seen[(hent, hrid)] = true
            match affected_host_ids.get(hent) {
              Some(arr) => arr.push(hrid)
              None => affected_host_ids[hent] = [hrid]
            }
          }
        }
        let ext_raw_keys_by_tag : Map[String, Array[String]] = Map([])
        let lookup_changed_ids_by_fk : Map[String, Array[String]] = Map([])
        for tag in ext_key_tags {
          if tag.has_prefix("_lkp_fk:") {
            let fk_col = tag.clamped_view(start=8).to_owned()
            lookup_changed_ids_by_fk[fk_col] = []
          } else {
            ext_raw_keys_by_tag[tag] = []
          }
        }
        for r in rows {
          let rid = match r.get_at(0) {
            Some(@driver.SqlValue::Text(s)) => s
            _ => continue
          }
          let ver = sql_value_as_int64(
            r.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
          ).unwrap_or(0L)
          // Check if this row carries an IVM host `_version`, `_ext_key:<i>`, `_lkp_fk:<col>`, or `_kp*` tag
          match ivm_host_col_idx {
            Some(hcol) =>
              match r.get_at(hcol) {
                Some(@driver.SqlValue::Text(tag_or_ent)) => {
                  if tag_or_ent.has_prefix("_lkp_fk:") {
                    let fk_col = tag_or_ent.clamped_view(start=8).to_owned()
                    match lookup_changed_ids_by_fk.get(fk_col) {
                      Some(arr) => arr.push(rid)
                      None => lookup_changed_ids_by_fk[fk_col] = [rid]
                    }
                    continue
                  }
                  if ext_raw_keys_by_tag.contains(tag_or_ent) {
                    ext_raw_keys_by_tag[tag_or_ent].push(rid)
                    continue
                  }
                  if tag_or_ent.has_prefix("_kp_dead:") {
                    let kp_host = tag_or_ent.clamped_view(start=9).to_owned()
                    record_kp_dead_candidate(kp_host, rid)
                    continue
                  }
                  if tag_or_ent.has_prefix("_kp_born:") {
                    let kp_host = tag_or_ent.clamped_view(start=9).to_owned()
                    record_kp_born_id(kp_host, rid)
                    record_touched_row_and_version(
                      touched_ids_by_ent, updated_max_version_by_ent, kp_host, rid,
                      ver,
                    )
                    match old_watch_col_idx {
                      Some(oci) =>
                        match r.get_at(oci) {
                          Some(raw_j) =>
                            record_tx_initial_vals_from_json(
                              self, tx_initial_col_vals, kp_host, rid, raw_j,
                            )
                          None => ()
                        }
                      None => ()
                    }
                    mark_upd_affected_host(kp_host, rid)
                    continue
                  }
                  if tag_or_ent.has_prefix("_kp:") {
                    let kp_host = tag_or_ent.clamped_view(start=4).to_owned()
                    record_touched_row_and_version(
                      touched_ids_by_ent, updated_max_version_by_ent, kp_host, rid,
                      ver,
                    )
                    match old_watch_col_idx {
                      Some(oci) =>
                        match r.get_at(oci) {
                          Some(raw_j) =>
                            record_tx_initial_vals_from_json(
                              self, tx_initial_col_vals, kp_host, rid, raw_j,
                            )
                          None => ()
                        }
                      None => ()
                    }
                    mark_upd_affected_host(kp_host, rid)
                    continue
                  }
                  record_touched_row_and_version(
                    touched_ids_by_ent, updated_max_version_by_ent, tag_or_ent, rid,
                    ver,
                  )
                  match old_watch_col_idx {
                    Some(oci) =>
                      match r.get_at(oci) {
                        Some(raw_j) =>
                          record_tx_initial_vals_from_json(
                            self, tx_initial_col_vals, tag_or_ent, rid, raw_j,
                          )
                        None => ()
                      }
                    None => ()
                  }
                  mark_upd_affected_host(tag_or_ent, rid)
                  continue
                }
                _ => ()
              }
            None => ()
          }
          ret_ids.push(rid)
          record_touched_row_and_version(
            touched_ids_by_ent, updated_max_version_by_ent, entity, rid, ver,
          )
          match old_watch_col_idx {
            Some(oci) =>
              match r.get_at(oci) {
                Some(raw_j) =>
                  record_tx_initial_vals_from_json(
                    self, tx_initial_col_vals, entity, rid, raw_j,
                  )
                None => ()
              }
            None => ()
          }
          match (state_col_name, state_col_idx) {
            (Some(sc), Some(_)) => {
              let old_st = match r.get_at(2) {
                Some(@driver.SqlValue::Text(s)) => s
                _ => ""
              }
              let new_st = match r.get_at(3) {
                Some(@driver.SqlValue::Text(s)) => s
                _ => ""
              }
              let old_st_opt : String? = if old_st.length() > 0 {
                Some(old_st)
              } else {
                None
              }
              let new_st_opt : String? = if new_st.length() > 0 {
                Some(new_st)
              } else {
                None
              }
              record_tx_initial_state(
                tx_initial_state, entity, sc, rid, old_st_opt,
              )
              if old_st_opt != new_st_opt {
                record_tx_state_entry(
                  tx_entered_states, tx_visited_states_by_row, entity, sc, rid, new_st_opt,
                )
              }
              if old_st != new_st && new_st.length() > 0 {
                emitted_triggers.push({
                  entity,
                  row_id: rid,
                  state: new_st,
                  is_born: false,
                })
                entered_states.push((entity, new_st, rid))
                match reached_spec_opt {
                  Some(rs) =>
                    if new_st == rs.target_state {
                      used_reached = true
                      let cpk = match r.get_at(4) {
                        Some(@driver.SqlValue::Text(s)) => s
                        _ => ""
                      }
                      let rec : ReachedCauseRecord = {
                        transition_name: rs.transition_tag,
                        entity,
                        row_id: rid,
                        target_state: rs.target_state,
                        cause_name: rs.cause_name,
                        cause_ent: rs.cause_ent,
                        cause_pk: cpk,
                        payload_index: rs.payload_index,
                      }
                      all_reached_causes.push(rec)
                      let rkey : ReachedKey = {
                        transition_tag: rs.transition_tag,
                        entity,
                        row_id: rid,
                        target_state: rs.target_state,
                      }
                      match reached.get(rkey) {
                        Some(arr) => arr.push(rec)
                        None => reached[rkey] = [rec]
                      }
                    }
                  None => ()
                }
              }
            }
            _ => ()
          }
        }
        if ret_ids.length() == 0 {
          match on_zero_match_refuse {
            Some(rk_pair) => zero_match_refusals.push(rk_pair)
            None => ()
          }
        }
        // 2. Execute multi-host `IvmExtremumRefresh` for every affected `Extremum` (D-05.2, DEF-C23-01)
        for ei = 0; ei < extremum_refreshes.length(); ei = ei + 1 {
          let (d_cr, edef) = extremum_refreshes[ei]
          let tag = ext_key_tags[ei]
          let raw_keys = ext_raw_keys_by_tag.get(tag).unwrap_or([])
          match edef {
            @ontology.DerivedDef::Extremum(
              source_entity~,
              group_by_fks~,
              kind~,
              order_col~,
              value_col~,
              filter~,
            ) => {
              let tuples : Array[Array[@driver.SqlValue]] = []
              for rk in raw_keys {
                let parts = decode_escaped_tuple(rk)
                tuples.push(
                  parse_decoded_tuple_to_sql_values(
                    parts,
                    d_cr.entity,
                    group_by_fks,
                    self.col_types,
                  ),
                )
              }
              let src_subst = @sql_compiler.build_same_row_scalar_subst_map(
                self.plan,
                source_entity,
                table_alias="s",
              )
              let op = @sql_compiler.compile_extremum_refresh_op(
                d_cr.entity,
                d_cr.col,
                source_entity,
                group_by_fks,
                kind,
                order_col,
                value_col,
                filter,
                self.col_types,
                src_subst,
              )
              let esql = match op {
                @sql_compiler.SqlPlanOp::IvmExtremumRefresh(sql~, ..) => sql
                _ => ""
              }
              let eparams = encode_key_tuple_params(
                tuples,
                d_cr.entity,
                group_by_fks,
                self.col_types,
              )
              let erows = tx.query(esql, eparams) catch {
                err => raise map_tx_error(err, tx, during_commit=false)
              }
              self.record_executed_op_tag(op.op_tag())
              let d_cty = self.col_types.get(d_cr)
              for er in erows {
                match er.get_at(0) {
                  Some(@driver.SqlValue::Text(hrid)) => {
                    let hver = sql_value_as_int64(
                      er.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
                    ).unwrap_or(0L)
                    record_touched_row_and_version(
                      touched_ids_by_ent,
                      updated_max_version_by_ent,
                      d_cr.entity,
                      hrid,
                      hver,
                    )
                    let old_v = parse_old_text_sql_value(
                      er.get_at(2).unwrap_or(@driver.SqlValue::Null),
                      d_cty,
                    )
                    record_tx_initial_col_val(
                      tx_initial_col_vals,
                      d_cr.entity,
                      hrid,
                      d_cr.col,
                      old_v,
                    )
                    mark_upd_affected_host(d_cr.entity, hrid)
                  }
                  _ => ()
                }
              }
            }
            _ => ()
          }
        }
        self.run_flat_post_dml_refreshes_in_tx(
          tx,
          entity,
          ret_ids,
          same_row_scalar_cols,
          host_post_scalar_cols,
          affected_host_ids,
          lookup_host_anchors,
          lookup_direct_refreshes,
          lookup_reverse_refreshes,
          touched_ids_by_ent,
          updated_max_version_by_ent,
          tx_initial_col_vals,
          lookup_changed_ids_by_fk=Some(lookup_changed_ids_by_fk),
        )
      }
      FlatEntityExecPlan::Delete(
        entity~,
        anchor_sql_opt~,
        lateral_locks~,
        sql~,
        extra_params~,
        ivm_host_col_idx~,
        old_watch_col_idx~,
        blob_col_start_idx~,
        blob_col_count~,
        erasure_hop_cols~,
        host_post_scalar_cols~,
        lookup_reverse_nullifies~,
        extremum_refreshes~,
        ext_key_tags~,
        kp_has_delete_risk~,
        on_zero_match_refuse~,
        ..
      ) => {
        for kh in kp_has_delete_risk {
          kp_delete_check_hosts[kh] = true
        }
        // 1. Standalone deduplicated `_GroupAnchor_` pre-statement UPSERT (D-05.1)
        match anchor_sql_opt {
          Some((asql, aparams)) => {
            let _ = tx.execute(asql, aparams) catch {
              err => raise map_tx_error(err, tx, during_commit=false)
            }
            self.record_executed_op_tag(
              @sql_compiler.PlanOpTag::GroupAnchorUpsertTag,
            )
          }
          None => ()
        }
        // 2. Deterministic ascending `OrderedLateralLock` (`FOR UPDATE`) before set DELETE (`F-06`, `D-06.1`)
        if lateral_locks.length() == 1 {
          match lateral_locks[0] {
            ModeCLateralLockSpec::ByColValues(ref_col~, vals~, is_multi_key~) =>
              if ref_col == "id" || !is_multi_key {
                let _ = self.execute_ordered_lateral_lock_typed(
                  tx,
                  entity,
                  vals,
                  ref_col~,
                  for_update=true,
                )
              } else {
                let tbl_q = @sql_compiler.quote_pg_ident(entity)
                let rcol_q = @sql_compiler.quote_pg_ident(ref_col)
                let ref_ty = self.col_types
                  .get(@ontology.ColRef::new(entity, ref_col))
                  .unwrap_or(@ontology.ColumnValueType::Text)
                let arr_ty = @sql_compiler.pg_array_type(ref_ty)
                let lock_sql = "SELECT l.\"id\" FROM (SELECT t.\"id\" FROM \{tbl_q} AS t WHERE t.\{rcol_q} = ANY($1::\{arr_ty}) ORDER BY t.\"id\" COLLATE \"C\" ASC FOR UPDATE) AS l"
                let _ = tx.query(lock_sql, [
                  @driver.SqlValue::Text(
                    encode_pg_sql_value_array(vals, ref_ty),
                  ),
                ]) catch {
                  err => raise map_tx_error(err, tx, during_commit=false)
                }
                self.record_executed_op_tag(
                  @sql_compiler.PlanOpTag::OrderedLateralLockTag,
                )
              }
            ModeCLateralLockSpec::ByUpFk(
              parent_ref_col~,
              cause_ent~,
              fk_col~,
              cause_pks~,
            ) => {
              let tbl_q = @sql_compiler.quote_pg_ident(entity)
              let pref_q = @sql_compiler.quote_pg_ident(parent_ref_col)
              let ctbl_q = @sql_compiler.quote_pg_ident(cause_ent)
              let cfk_q = @sql_compiler.quote_pg_ident(fk_col)
              let lock_sql = "SELECT l.\"id\" FROM (SELECT t.\"id\" FROM \{tbl_q} AS t WHERE t.\{pref_q} = ANY(ARRAY(SELECT _c.\{cfk_q} FROM \{ctbl_q} AS _c WHERE _c.\"id\" = ANY($1::text[]) AND _c.\{cfk_q} IS NOT NULL)) ORDER BY t.\"id\" COLLATE \"C\" ASC FOR UPDATE) AS l"
              let _ = tx.query(lock_sql, [
                @driver.SqlValue::Text(encode_pg_text_array(cause_pks)),
              ]) catch {
                err => raise map_tx_error(err, tx, during_commit=false)
              }
              self.record_executed_op_tag(
                @sql_compiler.PlanOpTag::OrderedLateralLockTag,
              )
            }
          }
        } else if lateral_locks.length() > 1 {
          let tbl_q = @sql_compiler.quote_pg_ident(entity)
          let lock_conds : Array[String] = []
          let lock_params : Array[@driver.SqlValue] = []
          for llock in lateral_locks {
            match llock {
              ModeCLateralLockSpec::ByColValues(ref_col~, vals~, ..) => {
                let ref_ty = if ref_col == "id" {
                  @ontology.ColumnValueType::Text
                } else {
                  self.col_types
                  .get(@ontology.ColRef::new(entity, ref_col))
                  .unwrap_or(@ontology.ColumnValueType::Text)
                }
                let arr_ty = @sql_compiler.pg_array_type(ref_ty)
                lock_params.push(
                  @driver.SqlValue::Text(
                    encode_pg_sql_value_array(vals, ref_ty),
                  ),
                )
                let slot = lock_params.length()
                let rcol_q = @sql_compiler.quote_pg_ident(ref_col)
                lock_conds.push("t.\{rcol_q} = ANY($\{slot}::\{arr_ty})")
              }
              ModeCLateralLockSpec::ByUpFk(
                parent_ref_col~,
                cause_ent~,
                fk_col~,
                cause_pks~,
              ) => {
                let pref_q = @sql_compiler.quote_pg_ident(parent_ref_col)
                let ctbl_q = @sql_compiler.quote_pg_ident(cause_ent)
                let cfk_q = @sql_compiler.quote_pg_ident(fk_col)
                lock_params.push(
                  @driver.SqlValue::Text(encode_pg_text_array(cause_pks)),
                )
                let slot = lock_params.length()
                lock_conds.push(
                  "t.\{pref_q} = ANY(ARRAY(SELECT _c.\{cfk_q} FROM \{ctbl_q} AS _c WHERE _c.\"id\" = ANY($\{slot}::text[]) AND _c.\{cfk_q} IS NOT NULL))",
                )
              }
            }
          }
          let cond_buf = StringBuilder()
          for ci = 0; ci < lock_conds.length(); ci = ci + 1 {
            if ci > 0 {
              cond_buf.write_string(" OR ")
            }
            cond_buf.write_string("(\{lock_conds[ci]})")
          }
          let merged_lock_sql = "SELECT l.\"id\" FROM (SELECT t.\"id\" FROM \{tbl_q} AS t WHERE \{cond_buf.to_string()} ORDER BY t.\"id\" COLLATE \"C\" ASC FOR UPDATE) AS l"
          let _ = tx.query(merged_lock_sql, lock_params) catch {
            err => raise map_tx_error(err, tx, during_commit=false)
          }
          self.record_executed_op_tag(
            @sql_compiler.PlanOpTag::OrderedLateralLockTag,
          )
        }
        // 3. Execute single-statement `SetDeleteWithChange`
        let params : Array[@driver.SqlValue] = [
          @driver.SqlValue::Int(tx.tx_id()),
          @driver.SqlValue::Int(layer.to_int64()),
        ]
        for p in extra_params {
          params.push(p)
        }
        let rows = tx.query(sql, params) catch {
          err => raise map_tx_error(err, tx, during_commit=false)
        }
        self.record_executed_op_tag(
          @sql_compiler.PlanOpTag::SetDeleteWithChangeTag,
        )
        let ret_ids : Array[String] = []
        let deleted_old_vals_by_col : Map[String, Array[@driver.SqlValue]] = Map([],
        )
        let affected_host_ids : Map[String, Array[String]] = Map([])
        let affected_host_seen : Map[(String, String), Bool] = Map([])
        fn mark_del_affected_host(hent : String, hrid : String) -> Unit {
          if !affected_host_seen.contains((hent, hrid)) {
            affected_host_seen[(hent, hrid)] = true
            match affected_host_ids.get(hent) {
              Some(arr) => arr.push(hrid)
              None => affected_host_ids[hent] = [hrid]
            }
          }
        }
        let ext_raw_keys_by_tag : Map[String, Array[String]] = Map([])
        for tag in ext_key_tags {
          ext_raw_keys_by_tag[tag] = []
        }
        for r in rows {
          let rid = match r.get_at(0) {
            Some(@driver.SqlValue::Text(s)) => s
            _ => continue
          }
          let ver = sql_value_as_int64(
            r.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
          ).unwrap_or(0L)
          match ivm_host_col_idx {
            Some(hcol) =>
              match r.get_at(hcol) {
                Some(@driver.SqlValue::Text(tag_or_ent)) => {
                  if ext_raw_keys_by_tag.contains(tag_or_ent) {
                    ext_raw_keys_by_tag[tag_or_ent].push(rid)
                    continue
                  }
                  if tag_or_ent.has_prefix("_kp_dead:") {
                    let kp_host = tag_or_ent.clamped_view(start=9).to_owned()
                    record_kp_dead_candidate(kp_host, rid)
                    continue
                  }
                  if tag_or_ent.has_prefix("_kp_born:") {
                    let kp_host = tag_or_ent.clamped_view(start=9).to_owned()
                    record_kp_born_id(kp_host, rid)
                    record_touched_row_and_version(
                      touched_ids_by_ent, updated_max_version_by_ent, kp_host, rid,
                      ver,
                    )
                    match old_watch_col_idx {
                      Some(oci) =>
                        match r.get_at(oci) {
                          Some(raw_j) =>
                            record_tx_initial_vals_from_json(
                              self, tx_initial_col_vals, kp_host, rid, raw_j,
                            )
                          None => ()
                        }
                      None => ()
                    }
                    mark_del_affected_host(kp_host, rid)
                    continue
                  }
                  if tag_or_ent.has_prefix("_kp:") {
                    let kp_host = tag_or_ent.clamped_view(start=4).to_owned()
                    record_touched_row_and_version(
                      touched_ids_by_ent, updated_max_version_by_ent, kp_host, rid,
                      ver,
                    )
                    match old_watch_col_idx {
                      Some(oci) =>
                        match r.get_at(oci) {
                          Some(raw_j) =>
                            record_tx_initial_vals_from_json(
                              self, tx_initial_col_vals, kp_host, rid, raw_j,
                            )
                          None => ()
                        }
                      None => ()
                    }
                    mark_del_affected_host(kp_host, rid)
                    continue
                  }
                  record_touched_row_and_version(
                    touched_ids_by_ent, updated_max_version_by_ent, tag_or_ent, rid,
                    ver,
                  )
                  match old_watch_col_idx {
                    Some(oci) =>
                      match r.get_at(oci) {
                        Some(raw_j) =>
                          record_tx_initial_vals_from_json(
                            self, tx_initial_col_vals, tag_or_ent, rid, raw_j,
                          )
                        None => ()
                      }
                    None => ()
                  }
                  mark_del_affected_host(tag_or_ent, rid)
                  continue
                }
                _ => ()
              }
            None => ()
          }
          ret_ids.push(rid)
          for bi = 0; bi < blob_col_count; bi = bi + 1 {
            record_deleted_blob_ref(
              r.get_at(blob_col_start_idx + bi),
              deleted_blob_refs_set,
            )
          }
          record_deleted_row_and_invalidate_version(
            touched_ids_by_ent, deleted_ids_by_ent, updated_max_version_by_ent, entity,
            rid,
          )
          match old_watch_col_idx {
            Some(oci) =>
              match r.get_at(oci) {
                Some(@driver.SqlValue::Text(jtxt)) if jtxt.length() > 0 =>
                  match
                    (Some(@text.parse_json_strict(jtxt)) catch { _ => None }) {
                    Some(@json.Json::Object(obj)) =>
                      for k, jv in obj {
                        let cty = self.col_types.get(
                          @ontology.ColRef::new(entity, k),
                        )
                        let sv = match jv {
                          @json.Json::Null => @driver.SqlValue::Null
                          @json.Json::String(s) =>
                            parse_old_text_sql_value(
                              @driver.SqlValue::Text(s),
                              cty,
                            )
                          _ => @driver.SqlValue::Null
                        }
                        if !sv.is_null() {
                          match deleted_old_vals_by_col.get(k) {
                            Some(arr) => arr.push(sv)
                            None => deleted_old_vals_by_col[k] = [sv]
                          }
                        }
                      }
                    _ => ()
                  }
                _ => ()
              }
            None => ()
          }
        }
        for fk_col in erasure_hop_cols {
          match deleted_old_vals_by_col.get(fk_col) {
            Some(vals) if vals.length() > 0 =>
              match deleted_subject_hop_vals.get((entity, fk_col)) {
                Some(dst) =>
                  for v in vals {
                    dst.push(v)
                  }
                None => {
                  let dst : Array[@driver.SqlValue] = []
                  for v in vals {
                    dst.push(v)
                  }
                  deleted_subject_hop_vals[(entity, fk_col)] = dst
                }
              }
            _ => ()
          }
        }
        if ret_ids.length() == 0 {
          match on_zero_match_refuse {
            Some(rk_pair) => zero_match_refusals.push(rk_pair)
            None => ()
          }
        }
        // 4. Execute multi-host `IvmExtremumRefresh` for every affected `Extremum`
        for ei = 0; ei < extremum_refreshes.length(); ei = ei + 1 {
          let (d_cr, edef) = extremum_refreshes[ei]
          let tag = ext_key_tags[ei]
          let raw_keys = ext_raw_keys_by_tag.get(tag).unwrap_or([])
          match edef {
            @ontology.DerivedDef::Extremum(
              source_entity~,
              group_by_fks~,
              kind~,
              order_col~,
              value_col~,
              filter~,
            ) => {
              let tuples : Array[Array[@driver.SqlValue]] = []
              for rk in raw_keys {
                let parts = decode_escaped_tuple(rk)
                tuples.push(
                  parse_decoded_tuple_to_sql_values(
                    parts,
                    d_cr.entity,
                    group_by_fks,
                    self.col_types,
                  ),
                )
              }
              let src_subst = @sql_compiler.build_same_row_scalar_subst_map(
                self.plan,
                source_entity,
                table_alias="s",
              )
              let op = @sql_compiler.compile_extremum_refresh_op(
                d_cr.entity,
                d_cr.col,
                source_entity,
                group_by_fks,
                kind,
                order_col,
                value_col,
                filter,
                self.col_types,
                src_subst,
              )
              let esql = match op {
                @sql_compiler.SqlPlanOp::IvmExtremumRefresh(sql~, ..) => sql
                _ => ""
              }
              let eparams = encode_key_tuple_params(
                tuples,
                d_cr.entity,
                group_by_fks,
                self.col_types,
              )
              let erows = tx.query(esql, eparams) catch {
                err => raise map_tx_error(err, tx, during_commit=false)
              }
              self.record_executed_op_tag(op.op_tag())
              let d_cty = self.col_types.get(d_cr)
              for er in erows {
                match er.get_at(0) {
                  Some(@driver.SqlValue::Text(hrid)) => {
                    let hver = sql_value_as_int64(
                      er.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
                    ).unwrap_or(0L)
                    record_touched_row_and_version(
                      touched_ids_by_ent,
                      updated_max_version_by_ent,
                      d_cr.entity,
                      hrid,
                      hver,
                    )
                    let old_v = parse_old_text_sql_value(
                      er.get_at(2).unwrap_or(@driver.SqlValue::Null),
                      d_cty,
                    )
                    record_tx_initial_col_val(
                      tx_initial_col_vals,
                      d_cr.entity,
                      hrid,
                      d_cr.col,
                      old_v,
                    )
                    mark_del_affected_host(d_cr.entity, hrid)
                  }
                  _ => ()
                }
              }
            }
            _ => ()
          }
        }
        // 5. Execute `Lookup` reverse nullify for every host referencing deleted rows
        if ret_ids.length() > 0 {
          for ln in lookup_reverse_nullifies {
            let (host_ent, child_fk_col, parent_ref_col, del_cols) = ln
            let pref_ty = if parent_ref_col == "id" {
              @ontology.ColumnValueType::Text
            } else {
              self.col_types
              .get(@ontology.ColRef::new(entity, parent_ref_col))
              .unwrap_or(@ontology.ColumnValueType::Text)
            }
            let del_ref_vals : Array[@driver.SqlValue] = if parent_ref_col ==
              "id" {
              let out : Array[@driver.SqlValue] = []
              for rid in ret_ids {
                out.push(@driver.SqlValue::Text(rid))
              }
              out
            } else {
              deleted_old_vals_by_col.get(parent_ref_col).unwrap_or([])
            }
            if del_ref_vals.length() > 0 {
              let null_sql = @sql_compiler.compile_lookup_multi_reverse_nullify_sql(
                host_ent,
                child_fk_col,
                entity,
                parent_ref_col,
                ReadOnlyArray::from_array(del_cols),
                self.col_types,
              )
              let nrows = tx.query(null_sql, [
                @driver.SqlValue::Text(
                  encode_pg_sql_value_array(del_ref_vals, pref_ty),
                ),
              ]) catch {
                err => raise map_tx_error(err, tx, during_commit=false)
              }
              self.record_executed_op_tag(
                @sql_compiler.PlanOpTag::IvmLookupReverseRefreshTag,
              )
              for nr in nrows {
                match nr.get_at(0) {
                  Some(@driver.SqlValue::Text(hrid)) => {
                    let hver = sql_value_as_int64(
                      nr.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
                    ).unwrap_or(0L)
                    record_touched_row_and_version(
                      touched_ids_by_ent, updated_max_version_by_ent, host_ent, hrid,
                      hver,
                    )
                    mark_del_affected_host(host_ent, hrid)
                    for dci = 0; dci < del_cols.length(); dci = dci + 1 {
                      let dc = del_cols[dci]
                      let d_cty = self.col_types.get(
                        @ontology.ColRef::new(host_ent, dc),
                      )
                      let old_v = parse_old_text_sql_value(
                        nr.get_at(2 + dci).unwrap_or(@driver.SqlValue::Null),
                        d_cty,
                      )
                      record_tx_initial_col_val(
                        tx_initial_col_vals, host_ent, hrid, dc, old_v,
                      )
                    }
                  }
                  _ => ()
                }
              }
            }
          }
        }
        // 6. Refresh post-aggregate / post-lookup `SameRowScalar` columns on affected hosts
        self.run_flat_post_dml_refreshes_in_tx(
          tx,
          entity,
          [],
          [],
          host_post_scalar_cols,
          affected_host_ids,
          [],
          [],
          [],
          touched_ids_by_ent,
          updated_max_version_by_ent,
          tx_initial_col_vals,
        )
      }
    }
  }

  // Layer-end `KeyedProjection` Z-Set zero-multiplicity cleanup (`IvmKeyedProjectionDeleteZero`):
  // runs AFTER all entities in the layer have merged their net deltas so multi-source net-zero
  // transitions (`SourceA -1` + `SourceB +1`) keep `_kp_multiplicity > 0` with zero PK drift!
  let kp_del_hosts : Array[String] = []
  let kp_del_seen : Map[String, Bool] = Map([])
  for kh, _ in kp_dead_candidates {
    if !kp_del_seen.contains(kh) {
      kp_del_seen[kh] = true
      kp_del_hosts.push(kh)
    }
  }
  for kh, _ in kp_delete_check_hosts {
    if !kp_del_seen.contains(kh) {
      kp_del_seen[kh] = true
      kp_del_hosts.push(kh)
    }
  }
  let kp_lock_ord : Map[String, Int32] = Map([])
  for pair in self.plan.table_write_graph().entity_lock_order {
    kp_lock_ord[pair.0] = pair.1
  }
  kp_del_hosts.sort_by(fn(a, b) {
    let oa = kp_lock_ord.get(a).unwrap_or(999999)
    let ob = kp_lock_ord.get(b).unwrap_or(999999)
    let c = oa.compare(ob)
    if c != 0 {
      c
    } else {
      a.lexical_compare(b)
    }
  })
  for kh in kp_del_hosts {
    let dead_ids = kp_dead_candidates.get(kh).unwrap_or([])
    dead_ids.sort_by(String::lexical_compare)
    let del_op = @sql_compiler.compile_keyed_projection_delete_zero_op(kh)
    let del_sql = match del_op {
      @sql_compiler.SqlPlanOp::IvmKeyedProjectionDeleteZero(sql~, ..) => sql
      _ => ""
    }
    let del_rows = tx.query(del_sql, [
      @driver.SqlValue::Text(encode_pg_text_array(dead_ids)),
    ]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(del_op.op_tag())
    for dr in del_rows {
      match dr.get_at(0) {
        Some(@driver.SqlValue::Text(did)) => {
          prune_created_id(kh, did)
          record_deleted_row_and_invalidate_version(
            touched_ids_by_ent, deleted_ids_by_ent, updated_max_version_by_ent, kh,
            did,
          )
        }
        _ => ()
      }
    }
  }

  (used_reached, emitted_triggers, entered_states, zero_match_refusals)
}

///|

///|
priv enum ModeCLateralLockSpec {
  ByColValues(
    ref_col~ : String,
    vals~ : Array[@driver.SqlValue],
    is_multi_key~ : Bool,
  )
  ByUpFk(
    parent_ref_col~ : String,
    cause_ent~ : String,
    fk_col~ : String,
    cause_pks~ : Array[String],
  )
}

///|
priv enum FlatEntityExecPlan {
  Birth(
    entity~ : String,
    anchor_agg_ids~ : Array[String],
    anchor_key_hashes~ : Array[String],
    sql~ : String,
    born_ids~ : Array[String],
    born_col_arrays~ : Array[String],
    state_col_name~ : String?,
    state_col_idx~ : Int32?,
    ivm_host_col_idx~ : Int32?,
    old_watch_col_idx~ : Int32?,
    ivm_host_entities~ : Array[String],
    kp_host_entities~ : Array[String],
    same_row_scalar_cols~ : Array[String],
    host_post_scalar_cols~ : Array[(String, Array[String])],
    lookup_host_anchors~ : Array[(String, String, String)],
    lookup_direct_refreshes~ : Array[(@ontology.ColRef, @ontology.DerivedDef)],
    lookup_reverse_refreshes~ : Array[(@ontology.ColRef, @ontology.DerivedDef)],
    born_host_recomputes~ : Array[(@ontology.ColRef, @ontology.DerivedDef)],
    extremum_refreshes~ : Array[(@ontology.ColRef, @ontology.DerivedDef)],
    extremum_key_tuples~ : Array[Array[Array[@driver.SqlValue]]],
    kp_has_delete_risk~ : Array[String],
  )
  Update(
    entity~ : String,
    anchor_sql_opt~ : (String, Array[@driver.SqlValue])?,
    lateral_locks~ : Array[ModeCLateralLockSpec],
    sql~ : String,
    extra_params~ : Array[@driver.SqlValue],
    state_col_name~ : String?,
    state_col_idx~ : Int32?,
    ivm_host_col_idx~ : Int32?,
    old_watch_col_idx~ : Int32?,
    ivm_host_entities~ : Array[String],
    kp_host_entities~ : Array[String],
    reached_spec_opt~ : @sql_compiler.SetReachedSpec?,
    same_row_scalar_cols~ : Array[String],
    host_post_scalar_cols~ : Array[(String, Array[String])],
    lookup_host_anchors~ : Array[(String, String, String)],
    lookup_direct_refreshes~ : Array[(@ontology.ColRef, @ontology.DerivedDef)],
    lookup_reverse_refreshes~ : Array[(@ontology.ColRef, @ontology.DerivedDef)],
    extremum_refreshes~ : Array[(@ontology.ColRef, @ontology.DerivedDef)],
    ext_key_tags~ : Array[String],
    kp_has_delete_risk~ : Array[String],
    on_zero_match_refuse~ : (RefusalKey, String)?,
  )
  Delete(
    entity~ : String,
    anchor_sql_opt~ : (String, Array[@driver.SqlValue])?,
    lateral_locks~ : Array[ModeCLateralLockSpec],
    sql~ : String,
    extra_params~ : Array[@driver.SqlValue],
    ivm_host_col_idx~ : Int32?,
    old_watch_col_idx~ : Int32?,
    blob_col_start_idx~ : Int32,
    blob_col_count~ : Int32,
    erasure_hop_cols~ : Array[String],
    ivm_host_entities~ : Array[String],
    kp_host_entities~ : Array[String],
    host_post_scalar_cols~ : Array[(String, Array[String])],
    lookup_reverse_nullifies~ : Array[(String, String, String, Array[String])],
    extremum_refreshes~ : Array[(@ontology.ColRef, @ontology.DerivedDef)],
    ext_key_tags~ : Array[String],
    kp_has_delete_risk~ : Array[String],
    on_zero_match_refuse~ : (RefusalKey, String)?,
  )
}

///|
async fn Engine::run_flat_post_dml_refreshes_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  entity : String,
  touched_ids : Array[String],
  same_row_scalar_cols : Array[String],
  host_post_scalar_cols : Array[(String, Array[String])],
  affected_host_ids : Map[String, Array[String]],
  lookup_host_anchors : Array[(String, String, String)],
  lookup_direct_refreshes : Array[(@ontology.ColRef, @ontology.DerivedDef)],
  lookup_reverse_refreshes : Array[(@ontology.ColRef, @ontology.DerivedDef)],
  touched_ids_by_ent : Map[String, Map[String, Bool]],
  updated_max_version_by_ent : Map[String, Int64],
  tx_initial_col_vals : Map[(String, String, String), @driver.SqlValue],
  lookup_changed_ids_by_fk~ : Map[String, Array[String]]? = None,
) -> Unit raise EngineError {
  if touched_ids.length() > 0 {
    // 1. Target Write Version-Bump Anchor for `Lookup` host birth / pointer switch (D-05.3, H-M03-S2-01):
    //    For updates, filter strictly to rows where `OLD.<child_fk_col> IS DISTINCT FROM NEW.<child_fk_col>`
    //    so Branch / multi-action updates that leave `pointer_fk` untouched NEVER lock or bump unprelocked `old_tid`.
    for anc in lookup_host_anchors {
      let (child_fk_col, target_entity, parent_ref_col) = anc
      let anc_ids = match lookup_changed_ids_by_fk {
        Some(m) =>
          match m.get(child_fk_col) {
            Some(filtered) => filtered
            None => touched_ids
          }
        None => touched_ids
      }
      if anc_ids.length() == 0 {
        continue
      }
      let op = @sql_compiler.compile_lookup_target_anchor_op(
        entity, child_fk_col, target_entity, parent_ref_col,
      )
      let sql = match op {
        @sql_compiler.SqlPlanOp::IvmLookupTargetAnchor(sql~, ..) => sql
        _ => ""
      }
      let arows = tx.query(sql, [
        @driver.SqlValue::Text(encode_pg_text_array(anc_ids)),
      ]) catch {
        err => raise map_tx_error(err, tx, during_commit=false)
      }
      self.record_executed_op_tag(op.op_tag())
      for ar in arows {
        match ar.get_at(0) {
          Some(@driver.SqlValue::Text(trid)) => {
            let tver = sql_value_as_int64(
              ar.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
            ).unwrap_or(0L)
            record_touched_row_and_version(
              touched_ids_by_ent, updated_max_version_by_ent, target_entity, trid,
              tver,
            )
          }
          _ => ()
        }
      }
    }

    // 2. Direct host `Lookup` refresh grouped by `(host, child_fk, target, parent_ref)` (1 atomic `UPDATE` per group)
    let dir_group_order : Array[(String, String, String, String)] = []
    let dir_groups : Map[
      (String, String, String, String),
      Array[(String, String)],
    ] = Map([])
    for lr in lookup_direct_refreshes {
      let d_cr = lr.0
      match lr.1 {
        @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, target_col~) => {
          let gk = (
            d_cr.entity,
            pointer_fk.child_fk_col,
            target_entity,
            pointer_fk.parent_ref_col,
          )
          match dir_groups.get(gk) {
            Some(arr) => arr.push((d_cr.col, target_col))
            None => {
              dir_group_order.push(gk)
              dir_groups[gk] = [(d_cr.col, target_col)]
            }
          }
        }
        _ => ()
      }
    }
    for gk in dir_group_order {
      let pairs = dir_groups.get(gk).unwrap_or([])
      let ref_ids = match lookup_changed_ids_by_fk {
        Some(m) =>
          match m.get(gk.1) {
            Some(filtered) => filtered
            None => touched_ids
          }
        None => touched_ids
      }
      if pairs.length() > 0 && ref_ids.length() > 0 {
        let sql = @sql_compiler.compile_lookup_multi_refresh_sql(
          gk.0,
          gk.1,
          gk.2,
          gk.3,
          ReadOnlyArray::from_array(pairs),
        )
        let drows = tx.query(sql, [
          @driver.SqlValue::Text(encode_pg_text_array(ref_ids)),
        ]) catch {
          err => raise map_tx_error(err, tx, during_commit=false)
        }
        self.record_executed_op_tag(
          @sql_compiler.PlanOpTag::IvmLookupRefreshTag,
        )
        for dr in drows {
          match dr.get_at(0) {
            Some(@driver.SqlValue::Text(tid)) =>
              for pi = 0; pi < pairs.length(); pi = pi + 1 {
                let dcol = pairs[pi].0
                let d_cty = self.col_types.get(
                  @ontology.ColRef::new(gk.0, dcol),
                )
                let old_v = parse_old_text_sql_value(
                  dr.get_at(1 + pi).unwrap_or(@driver.SqlValue::Null),
                  d_cty,
                )
                record_tx_initial_col_val(
                  tx_initial_col_vals,
                  gk.0,
                  tid,
                  dcol,
                  old_v,
                )
              }
            _ => ()
          }
        }
      }
    }

    // 3. Own-entity `SameRowScalar` refresh (runs AFTER direct `Lookup` so scalar depending on
    //    `Lookup` observes refreshed values, and BEFORE reverse `Lookup` if target_col is a scalar!)
    if same_row_scalar_cols.length() > 0 {
      match
        @sql_compiler.compile_same_row_scalar_cols_refresh_sql(
          self.plan,
          entity,
          ReadOnlyArray::from_array(same_row_scalar_cols),
        ) {
        Some(sql) => {
          let srows = tx.query(sql, [
            @driver.SqlValue::Text(encode_pg_text_array(touched_ids)),
          ]) catch {
            err => raise map_tx_error(err, tx, during_commit=false)
          }
          self.record_executed_op_tag(
            @sql_compiler.PlanOpTag::IvmSameRowScalarRefreshTag,
          )
          for sr in srows {
            match sr.get_at(0) {
              Some(@driver.SqlValue::Text(tid)) =>
                for si = 0; si < same_row_scalar_cols.length(); si = si + 1 {
                  let sc = same_row_scalar_cols[si]
                  let d_cty = self.col_types.get(
                    @ontology.ColRef::new(entity, sc),
                  )
                  let old_v = parse_old_text_sql_value(
                    sr.get_at(1 + si).unwrap_or(@driver.SqlValue::Null),
                    d_cty,
                  )
                  record_tx_initial_col_val(
                    tx_initial_col_vals, entity, tid, sc, old_v,
                  )
                }
              _ => ()
            }
          }
        }
        None => ()
      }
    }

    // 4. Independent post-DML reverse `Lookup` refresh grouped by `(host, child_fk, target, parent_ref)`
    //    (`ORDER BY h."id" COLLATE "C" ASC FOR NO KEY UPDATE OF h`, bumps host `_version` ONCE per group!)
    let rev_group_order : Array[(String, String, String, String)] = []
    let rev_groups : Map[
      (String, String, String, String),
      Array[(String, String)],
    ] = Map([])
    for lr in lookup_reverse_refreshes {
      let d_cr = lr.0
      match lr.1 {
        @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, target_col~) => {
          let gk = (
            d_cr.entity,
            pointer_fk.child_fk_col,
            target_entity,
            pointer_fk.parent_ref_col,
          )
          match rev_groups.get(gk) {
            Some(arr) => arr.push((d_cr.col, target_col))
            None => {
              rev_group_order.push(gk)
              rev_groups[gk] = [(d_cr.col, target_col)]
            }
          }
        }
        _ => ()
      }
    }
    let rev_host_seen : Map[(String, String), Bool] = Map([])
    for gk in rev_group_order {
      let pairs = rev_groups.get(gk).unwrap_or([])
      if pairs.length() > 0 {
        let rev_sql = @sql_compiler.compile_lookup_multi_reverse_refresh_sql(
          gk.0,
          gk.1,
          gk.2,
          gk.3,
          ReadOnlyArray::from_array(pairs),
        )
        let rrows = tx.query(rev_sql, [
          @driver.SqlValue::Text(encode_pg_text_array(touched_ids)),
        ]) catch {
          err => raise map_tx_error(err, tx, during_commit=false)
        }
        self.record_executed_op_tag(
          @sql_compiler.PlanOpTag::IvmLookupReverseRefreshTag,
        )
        for rr in rrows {
          match rr.get_at(0) {
            Some(@driver.SqlValue::Text(hrid)) => {
              let hver = sql_value_as_int64(
                rr.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
              ).unwrap_or(0L)
              record_touched_row_and_version(
                touched_ids_by_ent,
                updated_max_version_by_ent,
                gk.0,
                hrid,
                hver,
              )
              for pi = 0; pi < pairs.length(); pi = pi + 1 {
                let dcol = pairs[pi].0
                let d_cty = self.col_types.get(
                  @ontology.ColRef::new(gk.0, dcol),
                )
                let old_v = parse_old_text_sql_value(
                  rr.get_at(2 + pi).unwrap_or(@driver.SqlValue::Null),
                  d_cty,
                )
                record_tx_initial_col_val(
                  tx_initial_col_vals,
                  gk.0,
                  hrid,
                  dcol,
                  old_v,
                )
              }
              if !rev_host_seen.contains((gk.0, hrid)) {
                rev_host_seen[(gk.0, hrid)] = true
                match affected_host_ids.get(gk.0) {
                  Some(arr) => arr.push(hrid)
                  None => affected_host_ids[gk.0] = [hrid]
                }
              }
            }
            _ => ()
          }
        }
      }
    }
  }

  // 5. Post-IVM host `SameRowScalar` refresh (covers GroupAgg, Extremum, KeyedProjection, AND reverse Lookup hosts!)
  for hps in host_post_scalar_cols {
    let hent = hps.0
    let cols = hps.1
    let hids = affected_host_ids.get(hent).unwrap_or([])
    if hids.length() > 0 && cols.length() > 0 {
      hids.sort_by(String::lexical_compare)
      match
        @sql_compiler.compile_same_row_scalar_cols_refresh_sql(
          self.plan,
          hent,
          ReadOnlyArray::from_array(cols),
        ) {
        Some(sql) => {
          let hrows = tx.query(sql, [
            @driver.SqlValue::Text(encode_pg_text_array(hids)),
          ]) catch {
            err => raise map_tx_error(err, tx, during_commit=false)
          }
          self.record_executed_op_tag(
            @sql_compiler.PlanOpTag::IvmSameRowScalarRefreshTag,
          )
          for hr in hrows {
            match hr.get_at(0) {
              Some(@driver.SqlValue::Text(hid)) =>
                for si = 0; si < cols.length(); si = si + 1 {
                  let sc = cols[si]
                  let d_cty = self.col_types.get(
                    @ontology.ColRef::new(hent, sc),
                  )
                  let old_v = parse_old_text_sql_value(
                    hr.get_at(1 + si).unwrap_or(@driver.SqlValue::Null),
                    d_cty,
                  )
                  record_tx_initial_col_val(
                    tx_initial_col_vals, hent, hid, sc, old_v,
                  )
                }
              _ => ()
            }
          }
        }
        None => ()
      }
    }
  }
}

///|
fn prepare_flat_birth_plan(
  engine : Engine,
  spec : @ontology.EntitySpec,
  ads : Array[ActiveLayerDecl],
  input : DispatchInput,
  param_types : Map[String, @ontology.ColumnValueType],
) -> FlatEntityExecPlan? raise EngineError {
  let entity = spec.name()
  let cols = @sql_compiler.non_derived_columns(spec)
  let k = cols.length()
  let written_cols : Map[String, Bool] = Map([("id", true)])
  for c in cols {
    written_cols[c.name] = true
  }

  let ivm_res = match
    try_build_set_ivm_ctes_for_entity(engine, entity, true, written_cols) {
    Some(r) => r
    None => return None
  }

  let empty_state = MemState::new()
  let empty_view : CheckedView = {
    engine,
    s0: empty_state,
    base_cur: empty_state,
    derived_cur: empty_state,
    live_base_cells: Map([]),
    live_derived_cells: Map([]),
    allowed_reads: None,
    obs_derived_reads: Map([]),
    obs_base_reads: Map([]),
  }

  let born_ids : Array[String] = []
  let born_cols : Array[Array[@driver.SqlValue]] = Array::makei(k, fn(_) { [] })
  let anchor_agg_ids : Array[String] = []
  let anchor_key_hashes : Array[String] = []
  let extremum_key_tuples : Array[Array[Array[@driver.SqlValue]]] = Array::makei(
    ivm_res.extremum_refreshes.length(),
    fn(_) { [] },
  )

  for ad in ads {
    let d = ad.decl
    if d.reached_state is Some(_) || d.transition_tag is Some(_) {
      return None
    }
    let id_expr = match d.match_spec {
      @ontology.MatchSpec::MatchBorn(id_expr~) => id_expr
      _ => return None
    }
    if expr_has_row_or_db_dep(id_expr) {
      return None
    }
    let patches = match d.body {
      @ontology.TransitionStmt::Patch(ps) => ps
      _ => return None
    }
    for p in patches {
      match p.kind() {
        @ontology.FieldPatchKind::Set(expr~, ..) =>
          if expr_has_db_read(expr) {
            return None
          }
        @ontology.FieldPatchKind::AddDelta(delta~) =>
          if expr_has_db_read(delta) {
            return None
          }
        @ontology.FieldPatchKind::SetState(..) => ()
      }
    }

    let cause_list : Array[String] = if ad.cause_pks.length() > 0 {
      ad.cause_pks
    } else {
      [""]
    }
    for cpk in cause_list {
      let items : Array[Map[String, @driver.SqlValue]] = if d.is_batch {
        input.batch_items.get(d.name).unwrap_or([])
      } else {
        match input.batch_items.get(d.name) {
          Some(arr) => if arr.length() > 0 { [arr[0]] } else { [Map([])] }
          None => [Map([])]
        }
      }
      for item in items {
        let ectx : EvalCtx = {
          own_ent: d.target_ent,
          own_pk: "",
          cause_pk: cpk,
          params: input.params,
          array_params: input.array_params,
          param_types,
          arg_fields: item,
          caller_id: input.caller_id,
          now_ms: input.now_ms,
        }
        let id_v = eval_expr_checked(empty_view, id_expr, ectx)
        let pk = match sql_value_as_string(id_v) {
          Some(s) => s
          None => return None
        }
        let row_ctx : EvalCtx = { ..ectx, own_pk: pk, }
        let row_vals : Map[String, @driver.SqlValue] = Map([])
        row_vals["id"] = @driver.SqlValue::Text(pk)
        let poisoned_add : Map[String, Bool] = Map([])
        for p in patches {
          let target_div_scale = match
            engine.col_types.get(@ontology.ColRef::new(p.entity(), p.col())) {
            Some(@ontology.ColumnValueType::Decimal(scale~, ..)) => Some(scale)
            _ => None
          }
          match p.kind() {
            @ontology.FieldPatchKind::Set(expr~, ..) => {
              row_vals[p.col()] = eval_expr_checked(
                empty_view,
                expr,
                row_ctx,
                target_div_scale~,
              )
              poisoned_add.remove(p.col())
            }
            @ontology.FieldPatchKind::AddDelta(delta~) => {
              let dv = eval_expr_checked(
                empty_view,
                delta,
                row_ctx,
                target_div_scale~,
              )
              let cur_v = row_vals
                .get(p.col())
                .unwrap_or(@driver.SqlValue::Null)
              let (nv, np) = apply_add_delta_value(
                cur_v,
                dv,
                poisoned_add.contains(p.col()),
              )
              row_vals[p.col()] = nv
              if np {
                poisoned_add[p.col()] = true
              } else {
                poisoned_add.remove(p.col())
              }
            }
            @ontology.FieldPatchKind::SetState(state~) => {
              row_vals[p.col()] = @driver.SqlValue::Text(state)
              poisoned_add.remove(p.col())
            }
          }
        }
        born_ids.push(pk)
        for i = 0; i < k; i = i + 1 {
          born_cols[i].push(
            row_vals.get(cols[i].name).unwrap_or(@driver.SqlValue::Null),
          )
        }
        // Collect `_GroupAnchor_` keys for detail births and host births (pass raw batch to PG GROUP BY)
        for nat in ivm_res.src_natural_key_anchors {
          let parts : Array[String] = []
          let mut ok = true
          for fk in nat.group_by_fks {
            let kty = engine.col_types.get(
              @ontology.ColRef::new(entity, fk.child_fk_col),
            )
            match row_vals.get(fk.child_fk_col) {
              Some(v) =>
                match sql_value_as_canonical_key_string(v, kty) {
                  Some(s) => parts.push(s)
                  None => {
                    ok = false
                    break
                  }
                }
              None => {
                ok = false
                break
              }
            }
          }
          if ok {
            anchor_agg_ids.push(nat.agg_id)
            anchor_key_hashes.push(hash_group_key_tuple(parts))
          }
        }
        for hba in ivm_res.host_birth_anchors {
          let parts : Array[String] = []
          let mut ok = true
          for pref in hba.1 {
            let kty = engine.col_types.get(@ontology.ColRef::new(entity, pref))
            match row_vals.get(pref) {
              Some(v) =>
                match sql_value_as_canonical_key_string(v, kty) {
                  Some(s) => parts.push(s)
                  None => {
                    ok = false
                    break
                  }
                }
              None => {
                ok = false
                break
              }
            }
          }
          if ok {
            anchor_agg_ids.push(hba.0)
            anchor_key_hashes.push(hash_group_key_tuple(parts))
          }
        }
        // Collect `Extremum` affected host key tuples
        for ei = 0; ei < ivm_res.extremum_refreshes.length(); ei = ei + 1 {
          match ivm_res.extremum_refreshes[ei].1 {
            @ontology.DerivedDef::Extremum(group_by_fks~, ..) => {
              let kvals : Array[@driver.SqlValue] = []
              let mut ok = true
              for fk in group_by_fks {
                let v = row_vals
                  .get(fk.child_fk_col)
                  .unwrap_or(@driver.SqlValue::Null)
                if v.is_null() {
                  ok = false
                  break
                }
                kvals.push(v)
              }
              if ok {
                extremum_key_tuples[ei].push(kvals)
              }
            }
            _ => ()
          }
        }
      }
    }
  }

  let born_col_arrays : Array[String] = []
  for i = 0; i < k; i = i + 1 {
    born_col_arrays.push(
      encode_pg_sql_value_array(born_cols[i], cols[i].value_type),
    )
  }
  // Resolve the exact state column being written on multi-StateRole entities (`R3-A-06`).
  let ent_scs = engine.entity_state_cols.get(entity).unwrap_or([])
  let mut written_sc_opt : String? = None
  for ad in ads {
    for sc in ent_scs {
      if ad.decl.w_cols.contains(@ontology.ColRef::new(entity, sc)) {
        match written_sc_opt {
          None => written_sc_opt = Some(sc)
          Some(prev_sc) =>
            if prev_sc != sc {
              // Multiple distinct StateRole columns written in one layer -> fall back cleanly to Mode D.
              return None
            }
        }
      }
    }
  }
  let state_col_name = written_sc_opt
  let state_col_idx = match written_sc_opt {
    Some(wsc) => entity_non_derived_col_index(spec, wsc)
    None => None
  }
  let ivm_host_col_idx : Int32? = if ivm_res.ivm_host_entities.length() == 0 &&
    ivm_res.kp_host_entities.length() == 0 {
    None
  } else {
    Some(
      match state_col_idx {
        Some(_) => 3
        None => 2
      },
    )
  }
  let old_watch_col_idx : Int32? = if ivm_res.ivm_has_old_watch_json {
    match ivm_host_col_idx {
      Some(hc) => Some(hc + 1)
      None => None
    }
  } else {
    None
  }
  let birth_host_lock_ord : Map[String, Int32] = Map([])
  for pair in engine.plan.table_write_graph().entity_lock_order {
    birth_host_lock_ord[pair.0] = pair.1
  }
  let op = @sql_compiler.compile_set_birth_with_change_op(
    spec,
    ivm_ctes=ReadOnlyArray::from_array(ivm_res.ivm_ctes),
    ivm_host_entities=ReadOnlyArray::from_array(ivm_res.ivm_host_entities),
    kp_ctes=ReadOnlyArray::from_array(ivm_res.kp_ctes),
    kp_host_entities=ReadOnlyArray::from_array(ivm_res.kp_host_entities),
    host_lock_order=birth_host_lock_ord,
    return_state_col_idx=state_col_idx,
    ivm_has_old_watch_json=ivm_res.ivm_has_old_watch_json,
  )
  let sql = match op {
    @sql_compiler.SqlPlanOp::SetBirthWithChange(sql~, ..) => sql
    _ => return None
  }
  Some(
    FlatEntityExecPlan::Birth(
      entity~,
      anchor_agg_ids~,
      anchor_key_hashes~,
      sql~,
      born_ids~,
      born_col_arrays~,
      state_col_name~,
      state_col_idx~,
      ivm_host_col_idx~,
      old_watch_col_idx~,
      ivm_host_entities=ivm_res.ivm_host_entities,
      kp_host_entities=ivm_res.kp_host_entities,
      same_row_scalar_cols=ivm_res.same_row_scalar_cols,
      host_post_scalar_cols=ivm_res.host_post_scalar_cols,
      lookup_host_anchors=ivm_res.lookup_host_anchors,
      lookup_direct_refreshes=ivm_res.lookup_direct_refreshes,
      lookup_reverse_refreshes=ivm_res.lookup_reverse_refreshes,
      born_host_recomputes=ivm_res.born_host_recomputes,
      extremum_refreshes=ivm_res.extremum_refreshes,
      extremum_key_tuples~,
      kp_has_delete_risk=ivm_res.kp_has_delete_risk,
    ),
  )
}

///|
fn stmt_has_reachable_skip(stmt : @ontology.TransitionStmt) -> Bool {
  match stmt {
    @ontology.TransitionStmt::Skip => true
    @ontology.TransitionStmt::Patch(patches) => patches.length() == 0
    @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::Delete(_) => false
    @ontology.TransitionStmt::Branch(then_branch~, else_branch~, ..) =>
      stmt_has_reachable_skip(then_branch) ||
      stmt_has_reachable_skip(else_branch)
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) =>
      stmt_has_reachable_skip(on_born) || stmt_has_reachable_skip(on_existing)
  }
}

///|
/// Returns `true` iff every non-`Skip` leaf of `stmt` is `TransitionStmt::Delete`
/// (rejecting mixed `Patch`/`Delete` branches like `Branch(cond, Patch, Delete)` per `L-04`).
fn stmt_is_pure_delete(stmt : @ontology.TransitionStmt) -> Bool {
  match stmt {
    @ontology.TransitionStmt::Delete(_) | @ontology.TransitionStmt::Skip => true
    @ontology.TransitionStmt::Patch(_)
    | @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::KeyOrBornBranch(..) => false
    @ontology.TransitionStmt::Branch(then_branch~, else_branch~, ..) =>
      stmt_is_pure_delete(then_branch) && stmt_is_pure_delete(else_branch)
  }
}

///|
fn compile_pure_delete_stmt_pred(
  stmt : @ontology.TransitionStmt,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  subst_map : Map[String, String],
  param_slots : Map[String, String],
) -> String? {
  match stmt {
    @ontology.TransitionStmt::Delete(_) => Some("TRUE")
    @ontology.TransitionStmt::Skip => Some("FALSE")
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
      let tp = match
        compile_pure_delete_stmt_pred(
          then_branch, col_types, subst_map, param_slots,
        ) {
        Some(s) => s
        None => return None
      }
      let ep = match
        compile_pure_delete_stmt_pred(
          else_branch, col_types, subst_map, param_slots,
        ) {
        Some(s) => s
        None => return None
      }
      if tp == "TRUE" && ep == "TRUE" {
        return Some("TRUE")
      }
      if tp == "FALSE" && ep == "FALSE" {
        return Some("FALSE")
      }
      let c_sql = @sql_compiler.compile_expr_sql(
        cond,
        table_alias="t",
        col_types~,
        subst_map~,
        param_slots~,
      )
      if tp == "TRUE" && ep == "FALSE" {
        Some("((\{c_sql}) IS TRUE)")
      } else if tp == "FALSE" && ep == "TRUE" {
        Some("((\{c_sql}) IS NOT TRUE)")
      } else if ep == "FALSE" {
        Some("(((\{c_sql}) IS TRUE) AND (\{tp}))")
      } else if tp == "FALSE" {
        Some("(((\{c_sql}) IS NOT TRUE) AND (\{ep}))")
      } else {
        Some(
          "((((\{c_sql}) IS TRUE) AND (\{tp})) OR (((\{c_sql}) IS NOT TRUE) AND (\{ep})))",
        )
      }
    }
    _ => None
  }
}

///|
fn prepare_flat_delete_plan(
  engine : Engine,
  spec : @ontology.EntitySpec,
  ads : Array[ActiveLayerDecl],
  input : DispatchInput,
  param_types : Map[String, @ontology.ColumnValueType],
) -> FlatEntityExecPlan? {
  let entity = spec.name()
  let mut on_zero_match_refuse : (RefusalKey, String)? = None
  for ad in ads {
    let d = ad.decl
    match d.on_zero_match_refuse {
      Some(code) => {
        if ads.length() != 1 || stmt_has_reachable_skip(d.body) {
          return None
        }
        on_zero_match_refuse = Some(
          (
            {
              decl_ordinal: d.decl_ordinal,
              decl_name: d.name,
              branch_ordinal: 0,
              payload_index: 0,
              code,
            },
            code,
          ),
        )
      }
      None => ()
    }
    if d.pure_born ||
      d.key_or_born ||
      d.is_batch ||
      d.valid_from_states is Some(_) ||
      d.reached_state is Some(_) ||
      !stmt_is_pure_delete(d.body) ||
      stmt_uses_cause_col_or_arg(d.body) {
      return None
    }
  }

  let written_cols : Map[String, Bool] = Map([("id", true)])
  for c in spec.columns() {
    match c.role {
      @ontology.ColumnRoleKind::Derived => ()
      _ => written_cols[c.name] = true
    }
  }

  let ivm_res = match
    try_build_set_ivm_ctes_for_entity(
      engine,
      entity,
      false,
      written_cols,
      is_delete=true,
    ) {
    Some(r) => r
    None => return None
  }

  // Collect any non-`id` OLD columns needed by `lookup_reverse_nullifies` or `O3` idempotency subject_refs
  let return_old_cols : Array[(String, Int32)] = []
  let ret_old_seen : Map[String, Bool] = Map([])
  for ln in ivm_res.lookup_reverse_nullifies {
    let pref_col = ln.2
    if pref_col != "id" && !ret_old_seen.contains(pref_col) {
      match entity_non_derived_col_index(spec, pref_col) {
        Some(ci) => {
          ret_old_seen[pref_col] = true
          return_old_cols.push((pref_col, ci))
        }
        None => return None
      }
    }
  }
  let erasure_hop_cols : Array[String] = if input.idempotency_key is Some(_) {
    erasure_first_hop_fk_cols_for_entity(engine.plan, entity)
  } else {
    []
  }
  for fk_col in erasure_hop_cols {
    if !ret_old_seen.contains(fk_col) {
      match entity_non_derived_col_index(spec, fk_col) {
        Some(ci) => {
          ret_old_seen[fk_col] = true
          return_old_cols.push((fk_col, ci))
        }
        None => ()
      }
    }
  }

  let subst_map = @sql_compiler.build_same_row_scalar_subst_map(
    engine.plan,
    entity,
    table_alias="t",
  )

  fn build_delete_where_for_slot(
    start_slot : Int32,
  ) -> (String, Array[ModeCLateralLockSpec], Array[@driver.SqlValue])? {
    let binder = ParamBinder::new(start_slot)
    let preds : Array[String] = []
    let lateral_locks : Array[ModeCLateralLockSpec] = []

    for idx = 0; idx < ads.length(); idx = idx + 1 {
      let ad = ads[idx]
      let d = ad.decl
      binder.bind_stmt_params(
        d.body,
        input,
        param_types,
        col_types=engine.col_types,
      )
      let extra_uses_cpk = match d.match_spec {
        @ontology.MatchSpec::MatchByColEq(extra_filter=Some(ef), ..) =>
          expr_uses_cause_pk(ef)
        _ => false
      }
      let uses_cpk = stmt_uses_cause_pk(d.body) || extra_uses_cpk
      let mut cause_pk_expr_for_decl : String? = None
      if uses_cpk {
        match d.match_spec {
          @ontology.MatchSpec::MatchByColEq(
            target_col~,
            scalar=@ontology.ScalarRef::CausePkScalar,
            ..
          ) if ad.cause_pks.length() >= 1 =>
            cause_pk_expr_for_decl = Some(
              "(t.\{@sql_compiler.quote_pg_ident(target_col)}::text)",
            )
          _ =>
            if ad.cause_pks.length() == 0 {
              let slot = binder.bind_value(
                "__cause_pk_\{idx}",
                @driver.SqlValue::Text(""),
                hint_ty=Some(@ontology.ColumnValueType::Text),
              )
              cause_pk_expr_for_decl = Some(slot)
            } else if ad.cause_pks.length() == 1 {
              let slot = binder.bind_value(
                "__cause_pk_\{idx}",
                @driver.SqlValue::Text(ad.cause_pks[0]),
                hint_ty=Some(@ontology.ColumnValueType::Text),
              )
              cause_pk_expr_for_decl = Some(slot)
            } else {
              return None
            }
        }
      }
      match d.match_spec {
        @ontology.MatchSpec::MatchByColEq(extra_filter=Some(ef), ..) => {
          if expr_uses_cause_col_or_arg(ef) {
            return None
          }
          binder.bind_expr_params(
            ef,
            input,
            param_types,
            col_types=engine.col_types,
            inferred_ty=Some(@ontology.ColumnValueType::Bool),
          )
        }
        _ => ()
      }
      let decl_slots : Map[String, String] = Map([])
      for k, v in binder.slots {
        decl_slots[k] = v
      }
      match cause_pk_expr_for_decl {
        Some(cpk_sql) => decl_slots["__cause_pk"] = cpk_sql
        None => ()
      }

      let base_pred = match d.match_spec {
        @ontology.MatchSpec::MatchConst(const_pk~) => {
          let slot = binder.bind_value(
            "__const_pk_\{idx}",
            @driver.SqlValue::Text(const_pk),
            hint_ty=Some(@ontology.ColumnValueType::Text),
          )
          lateral_locks.push(
            ModeCLateralLockSpec::ByColValues(
              ref_col="id",
              vals=[@driver.SqlValue::Text(const_pk)],
              is_multi_key=false,
            ),
          )
          "t.\"id\" = \{slot}"
        }
        @ontology.MatchSpec::MatchSelf => {
          if ad.cause_pks.length() == 0 {
            return None
          }
          let arr_slot = binder.bind_text_array(
            "__self_pks_\{idx}",
            ad.cause_pks,
          )
          let pvals : Array[@driver.SqlValue] = []
          for pk in ad.cause_pks {
            pvals.push(@driver.SqlValue::Text(pk))
          }
          lateral_locks.push(
            ModeCLateralLockSpec::ByColValues(
              ref_col="id",
              vals=pvals,
              is_multi_key=ad.cause_pks.length() > 1,
            ),
          )
          "t.\"id\" = ANY(\{arr_slot})"
        }
        @ontology.MatchSpec::MatchByColEq(target_col~, scalar~, extra_filter~) => {
          let col_q = @sql_compiler.quote_pg_ident(target_col)
          let p0 = match scalar {
            @ontology.ScalarRef::ConstScalar(c) => {
              let slot = binder.bind_value(
                "__const_sc_\{idx}",
                @driver.SqlValue::Text(c),
                hint_ty=Some(@ontology.ColumnValueType::Text),
              )
              lateral_locks.push(
                ModeCLateralLockSpec::ByColValues(
                  ref_col=target_col,
                  vals=[@driver.SqlValue::Text(c)],
                  is_multi_key=false,
                ),
              )
              "t.\{col_q} = \{slot}"
            }
            @ontology.ScalarRef::ParamScalar(pname) => {
              let pval = input.params
                .get(pname)
                .unwrap_or(@driver.SqlValue::Null)
              let col_ty_opt = engine.col_types.get(
                @ontology.ColRef::new(entity, target_col),
              )
              let hint_ty = match param_types.get(pname) {
                Some(t) => Some(t)
                None => col_ty_opt
              }
              let slot = binder.bind_value(pname, pval, hint_ty~)
              if !pval.is_null() {
                lateral_locks.push(
                  ModeCLateralLockSpec::ByColValues(
                    ref_col=target_col,
                    vals=[pval],
                    is_multi_key=false,
                  ),
                )
              } else {
                lateral_locks.push(
                  ModeCLateralLockSpec::ByColValues(
                    ref_col=target_col,
                    vals=[],
                    is_multi_key=false,
                  ),
                )
              }
              "t.\{col_q} = \{slot}"
            }
            @ontology.ScalarRef::CausePkScalar => {
              if ad.cause_pks.length() == 0 {
                return None
              }
              let arr_slot = binder.bind_text_array(
                "__cause_pks_\{idx}",
                ad.cause_pks,
              )
              let cpk_vals : Array[@driver.SqlValue] = []
              for cpk in ad.cause_pks {
                cpk_vals.push(@driver.SqlValue::Text(cpk))
              }
              lateral_locks.push(
                ModeCLateralLockSpec::ByColValues(
                  ref_col=target_col,
                  vals=cpk_vals,
                  is_multi_key=true,
                ),
              )
              "t.\{col_q} = ANY(\{arr_slot})"
            }
          }
          match extra_filter {
            Some(ef) => {
              let ef_sql = @sql_compiler.compile_expr_sql(
                ef,
                table_alias="t",
                col_types=engine.col_types,
                subst_map~,
                param_slots=decl_slots,
              )
              "(\{p0} AND ((\{ef_sql}) IS TRUE))"
            }
            None => p0
          }
        }
        @ontology.MatchSpec::MatchUpFk(fk_col~, parent_ref_col~) => {
          if ad.cause_pks.length() == 0 || d.cause_ent.length() == 0 {
            return None
          }
          let arr_slot = binder.bind_text_array(
            "__cause_pks_\{idx}",
            ad.cause_pks,
          )
          lateral_locks.push(
            ModeCLateralLockSpec::ByUpFk(
              parent_ref_col~,
              cause_ent=d.cause_ent,
              fk_col~,
              cause_pks=ad.cause_pks,
            ),
          )
          let pref_q = @sql_compiler.quote_pg_ident(parent_ref_col)
          let cfk_q = @sql_compiler.quote_pg_ident(fk_col)
          let ctbl = @sql_compiler.quote_pg_ident(d.cause_ent)
          "t.\{pref_q} = ANY(ARRAY(SELECT _c.\{cfk_q} FROM \{ctbl} AS _c WHERE _c.\"id\" = ANY(\{arr_slot}) AND _c.\{cfk_q} IS NOT NULL))"
        }
        _ => return None
      }

      let pred_with_from = match d.from_states {
        Some(fs) => {
          let sc = @sql_compiler.quote_pg_ident(d.from_state_col)
          let in_buf = StringBuilder()
          for i = 0; i < fs.length(); i = i + 1 {
            if i > 0 {
              in_buf.write_string(", ")
            }
            in_buf.write_string(@sql_compiler.quote_pg_literal(fs[i]))
          }
          "(\{base_pred} AND t.\{sc} IN (\{in_buf.to_string()}))"
        }
        None => base_pred
      }

      let body_pred = match
        compile_pure_delete_stmt_pred(
          d.body,
          engine.col_types,
          subst_map,
          decl_slots,
        ) {
        Some(bp) => bp
        None => return None
      }
      if body_pred == "TRUE" {
        preds.push(pred_with_from)
      } else if body_pred != "FALSE" {
        preds.push("(\{pred_with_from} AND (\{body_pred}))")
      }
    }

    let where_sql = if preds.length() == 0 {
      "FALSE"
    } else if preds.length() == 1 {
      preds[0]
    } else {
      let wb = StringBuilder()
      for i = 0; i < preds.length(); i = i + 1 {
        if i > 0 {
          wb.write_string(" OR ")
        }
        wb.write_string("(\{preds[i]})")
      }
      wb.to_string()
    }
    Some((where_sql, lateral_locks, binder.params))
  }

  let (where_sql, lateral_locks, extra_params) = match
    build_delete_where_for_slot(3) {
    Some(r) => r
    None => return None
  }

  let anchor_sql_opt : (String, Array[@driver.SqlValue])? = if ivm_res.src_natural_key_anchors.length() >
    0 {
    match build_delete_where_for_slot(1) {
      Some((a_where, _, a_params)) =>
        Some(
          (
            @sql_compiler.compile_group_anchor_from_src_delete_sql(
              entity,
              a_where,
              ReadOnlyArray::from_array(ivm_res.src_natural_key_anchors),
            ),
            a_params,
          ),
        )
      None => return None
    }
  } else {
    None
  }

  let ext_key_ctes : Array[String] = []
  let ext_key_tags : Array[String] = []
  for ei = 0; ei < ivm_res.extremum_refreshes.length(); ei = ei + 1 {
    let (_, edef) = ivm_res.extremum_refreshes[ei]
    match edef {
      @ontology.DerivedDef::Extremum(group_by_fks~, ..) =>
        match
          @sql_compiler.compile_extremum_key_extract_cte(
            ei,
            spec,
            group_by_fks,
            is_delete=true,
          ) {
          Some(cte) => {
            ext_key_ctes.push(cte)
            ext_key_tags.push("_ext_key:\{ei}")
          }
          None => return None
        }
      _ => return None
    }
  }

  let ivm_host_col_idx : Int32? = if ivm_res.ivm_host_entities.length() == 0 &&
    ext_key_tags.length() == 0 &&
    ivm_res.kp_host_entities.length() == 0 {
    None
  } else {
    Some(2)
  }
  let has_old_watch = return_old_cols.length() > 0 ||
    ivm_res.ivm_has_old_watch_json
  let old_watch_col_idx : Int32? = if has_old_watch {
    match ivm_host_col_idx {
      Some(c) => Some(c + 1)
      None => Some(2)
    }
  } else {
    None
  }
  let mut blob_col_count : Int32 = 0
  for c in @sql_compiler.non_derived_columns(spec) {
    if c.is_blob_ref {
      blob_col_count = blob_col_count + 1
    }
  }
  let blob_col_start_idx : Int32 = match old_watch_col_idx {
    Some(c) => c + 1
    None =>
      match ivm_host_col_idx {
        Some(c) => c + 1
        None => 2
      }
  }
  let del_host_lock_ord : Map[String, Int32] = Map([])
  for pair in engine.plan.table_write_graph().entity_lock_order {
    del_host_lock_ord[pair.0] = pair.1
  }
  let op = @sql_compiler.compile_set_delete_with_change_op(
    spec,
    where_sql,
    ivm_ctes=ReadOnlyArray::from_array(ivm_res.ivm_ctes),
    ivm_host_entities=ReadOnlyArray::from_array(ivm_res.ivm_host_entities),
    ext_key_ctes=ReadOnlyArray::from_array(ext_key_ctes),
    ext_key_tags=ReadOnlyArray::from_array(ext_key_tags),
    kp_ctes=ReadOnlyArray::from_array(ivm_res.kp_ctes),
    kp_host_entities=ReadOnlyArray::from_array(ivm_res.kp_host_entities),
    host_lock_order=del_host_lock_ord,
    return_old_cols=ReadOnlyArray::from_array(return_old_cols),
    ivm_has_old_watch_json=ivm_res.ivm_has_old_watch_json,
  )
  let sql = match op {
    @sql_compiler.SqlPlanOp::SetDeleteWithChange(sql~, ..) => sql
    _ => return None
  }
  Some(
    FlatEntityExecPlan::Delete(
      entity~,
      anchor_sql_opt~,
      lateral_locks~,
      sql~,
      extra_params~,
      ivm_host_col_idx~,
      old_watch_col_idx~,
      blob_col_start_idx~,
      blob_col_count~,
      erasure_hop_cols~,
      ivm_host_entities=ivm_res.ivm_host_entities,
      kp_host_entities=ivm_res.kp_host_entities,
      host_post_scalar_cols=ivm_res.host_post_scalar_cols,
      lookup_reverse_nullifies=ivm_res.lookup_reverse_nullifies,
      extremum_refreshes=ivm_res.extremum_refreshes,
      ext_key_tags~,
      kp_has_delete_risk=ivm_res.kp_has_delete_risk,
      on_zero_match_refuse~,
    ),
  )
}

///|
fn prepare_flat_update_plan(
  engine : Engine,
  spec : @ontology.EntitySpec,
  ads : Array[ActiveLayerDecl],
  input : DispatchInput,
  param_types : Map[String, @ontology.ColumnValueType],
  already_used_dispatch_reached : Bool,
) -> FlatEntityExecPlan? {
  let entity = spec.name()
  let written_cols : Map[String, Bool] = Map([])
  // `F-02` (`R-06`, `L-03`): Mode C supports `on_zero_match_refuse` ONLY for a single action
  // targeting `entity` whose body has ZERO reachable `Skip` (or empty `Patch`) branches so
  // `ret_ids.length() == 0` is an exact 1-to-1 indicator of 0 matched rows. Multi-action
  // same-entity layers or actions with reachable `Skip` fall back safely to Mode D!
  let mut on_zero_match_refuse : (RefusalKey, String)? = None
  for ad in ads {
    match ad.decl.on_zero_match_refuse {
      Some(code) => {
        if ads.length() != 1 || stmt_has_reachable_skip(ad.decl.body) {
          return None
        }
        on_zero_match_refuse = Some(
          (
            {
              decl_ordinal: ad.decl.decl_ordinal,
              decl_name: ad.decl.name,
              branch_ordinal: 0,
              payload_index: 0,
              code,
            },
            code,
          ),
        )
      }
      None => ()
    }
  }
  // If multiple decls target the same entity and write overlapping columns without proven-disjoint
  // `from_states` OR non-null single-scalar `CheckConstraint::NeqCols` row disjointness
  // (e.g. commutative `pure_add` or same-sig `SharedTransition` accumulation),
  // defer to Mode D so both effects combine rather than stopping at the first SQL `CASE WHEN`.
  if ads.length() > 1 {
    let nullable_cols : Map[String, Bool] = Map([])
    for c in spec.columns() {
      if c.nullable {
        nullable_cols[c.name] = true
      }
    }
    let neq_pairs : Map[(String, String), Bool] = Map([])
    for chk in spec.checks() {
      match chk {
        @ontology.CheckConstraint::NeqCols(col_a~, col_b~, ..) => {
          neq_pairs[(col_a, col_b)] = true
          neq_pairs[(col_b, col_a)] = true
        }
        @ontology.CheckConstraint::Predicate(..) => ()
      }
    }
    for i = 0; i < ads.length(); i = i + 1 {
      for j = i + 1; j < ads.length(); j = j + 1 {
        let di = ads[i].decl
        let dj = ads[j].decl
        let mut shared_w = false
        for wc, _ in di.w_cols {
          if dj.w_cols.contains(wc) {
            shared_w = true
            break
          }
        }
        if shared_w {
          let disjoint_from = if di.from_state_col != dj.from_state_col {
            false
          } else {
            match (di.from_states, dj.from_states) {
              (Some(fi), Some(fj)) => {
                let mut overlap = false
                for si in fi {
                  for sj in fj {
                    if si == sj {
                      overlap = true
                      break
                    }
                  }
                }
                !overlap
              }
              _ => false
            }
          }
          let disjoint_by_neq_check = match (di.match_spec, dj.match_spec) {
            (
              @ontology.MatchSpec::MatchByColEq(target_col=ca, scalar=sa, ..),
              @ontology.MatchSpec::MatchByColEq(target_col=cb, scalar=sb, ..),
            ) =>
              if ca != cb &&
                !nullable_cols.contains(ca) &&
                !nullable_cols.contains(cb) &&
                neq_pairs.contains((ca, cb)) {
                match (sa, sb) {
                  (
                    @ontology.ScalarRef::ParamScalar(pa),
                    @ontology.ScalarRef::ParamScalar(pb),
                  ) => pa == pb
                  (
                    @ontology.ScalarRef::ConstScalar(ka),
                    @ontology.ScalarRef::ConstScalar(kb),
                  ) => ka == kb
                  (
                    @ontology.ScalarRef::CausePkScalar,
                    @ontology.ScalarRef::CausePkScalar,
                  ) =>
                    ads[i].cause_pks.length() == 1 &&
                    ads[j].cause_pks.length() == 1 &&
                    ads[i].cause_pks[0] == ads[j].cause_pks[0]
                  _ => false
                }
              } else {
                false
              }
            _ => false
          }
          if !disjoint_from &&
            !disjoint_by_neq_check &&
            !(di.pure_add && dj.pure_add) {
            return None
          }
        }
      }
    }
  }
  for ad in ads {
    let d = ad.decl
    if d.pure_born ||
      d.key_or_born ||
      d.is_batch ||
      d.valid_from_states is Some(_) ||
      stmt_has_refuse_or_key_or_born(d.body) ||
      stmt_uses_cause_col_or_arg(d.body) {
      return None
    }
    // Non-injective multi-cause non-`pure_add` updates or non-injective multi-cause `reached_state`
    // must route to Mode D so neither effects nor extra `(row_id, cause_pk)` records are lost (`B-01`, `B-05`).
    let is_non_inj_multi_cause = ad.cause_pks.length() > 1 &&
      (match d.match_spec {
        @ontology.MatchSpec::MatchByColEq(
          scalar=@ontology.ScalarRef::CausePkScalar,
          ..
        ) => false
        _ => true
      })
    if is_non_inj_multi_cause && (!d.pure_add || d.reached_state is Some(_)) {
      return None
    }
    if d.reached_state is Some(_) {
      // Only pushdown Rule-6 on first genuine entry with explicit `from_states` and single decl on entity
      if already_used_dispatch_reached ||
        d.from_states is None ||
        ads.length() != 1 {
        return None
      }
    }
    for wc, _ in d.w_cols {
      if wc.entity == entity {
        written_cols[wc.col] = true
      }
    }
  }

  let ivm_res = match
    try_build_set_ivm_ctes_for_entity(engine, entity, false, written_cols) {
    Some(r) => r
    None => return None
  }

  let subst_map = @sql_compiler.build_same_row_scalar_subst_map(
    engine.plan,
    entity,
    table_alias="t",
  )

  fn build_update_branches_for_slot(
    start_slot : Int32,
    only_patch_cols : Map[String, Bool]?,
  ) -> (
    Array[@sql_compiler.SetBranchSpec],
    Array[@sql_compiler.SetBranchSpec],
    Array[String],
    String,
    Array[ModeCLateralLockSpec],
    Array[@driver.SqlValue],
    @sql_compiler.SetReachedSpec?,
    String?,
    String?,
  )? {
    let binder = ParamBinder::new(start_slot)
    let branches : Array[@sql_compiler.SetBranchSpec] = []
    let additive_branches : Array[@sql_compiler.SetBranchSpec] = []
    let pre_ctes : Array[String] = []
    let mut from_clause_sql = ""
    let lateral_locks : Array[ModeCLateralLockSpec] = []
    let mut reached_spec_opt : @sql_compiler.SetReachedSpec? = None
    let mut return_cause_pk_sql : String? = None
    let mut extra_old_match_col : String? = None

    for idx = 0; idx < ads.length(); idx = idx + 1 {
      let ad = ads[idx]
      let d = ad.decl
      binder.bind_stmt_params(
        d.body,
        input,
        param_types,
        col_types=engine.col_types,
        only_patch_cols~,
      )

      // Check `Expr::CausePk` closure across `d.body` and `extra_filter` (`DEF-C20-02`)
      let extra_uses_cpk = match d.match_spec {
        @ontology.MatchSpec::MatchByColEq(extra_filter=Some(ef), ..) =>
          expr_uses_cause_pk(ef)
        _ => false
      }
      let uses_cpk = stmt_uses_cause_pk(d.body) || extra_uses_cpk
      let mut cause_pk_expr_for_decl : String? = None
      if uses_cpk {
        match d.match_spec {
          @ontology.MatchSpec::MatchByColEq(
            target_col~,
            scalar=@ontology.ScalarRef::CausePkScalar,
            ..
          ) if ad.cause_pks.length() >= 1 =>
            cause_pk_expr_for_decl = Some(
              "(t.\{@sql_compiler.quote_pg_ident(target_col)}::text)",
            )
          _ =>
            if ad.cause_pks.length() == 0 {
              let slot = binder.bind_value(
                "__cause_pk_\{idx}",
                @driver.SqlValue::Text(""),
                hint_ty=Some(@ontology.ColumnValueType::Text),
              )
              cause_pk_expr_for_decl = Some(slot)
            } else if ad.cause_pks.length() == 1 {
              let slot = binder.bind_value(
                "__cause_pk_\{idx}",
                @driver.SqlValue::Text(ad.cause_pks[0]),
                hint_ty=Some(@ontology.ColumnValueType::Text),
              )
              cause_pk_expr_for_decl = Some(slot)
            } else {
              return None
            }
        }
      }

      match d.match_spec {
        @ontology.MatchSpec::MatchByColEq(extra_filter=Some(ef), ..) => {
          if expr_uses_cause_col_or_arg(ef) {
            return None
          }
          binder.bind_expr_params(
            ef,
            input,
            param_types,
            col_types=engine.col_types,
            inferred_ty=Some(@ontology.ColumnValueType::Bool),
          )
        }
        _ => ()
      }
      let decl_slots : Map[String, String] = Map([])
      for k, v in binder.slots {
        decl_slots[k] = v
      }
      match cause_pk_expr_for_decl {
        Some(cpk_sql) => decl_slots["__cause_pk"] = cpk_sql
        None => ()
      }

      let mut cause_pk_col_sql = "''::text"
      let mut mult_sql : String? = None
      let base_pred = match d.match_spec {
        @ontology.MatchSpec::MatchConst(const_pk~) => {
          let slot = binder.bind_value(
            "__const_pk_\{idx}",
            @driver.SqlValue::Text(const_pk),
            hint_ty=Some(@ontology.ColumnValueType::Text),
          )
          if ads.length() > 1 {
            lateral_locks.push(
              ModeCLateralLockSpec::ByColValues(
                ref_col="id",
                vals=[@driver.SqlValue::Text(const_pk)],
                is_multi_key=false,
              ),
            )
          }
          if d.pure_add && d.cause_ent.length() > 0 {
            let mslot = binder.bind_value(
              "__mult_\{idx}",
              @driver.SqlValue::Int(ad.cause_pks.length().to_int64()),
              hint_ty=Some(@ontology.ColumnValueType::Int64),
            )
            mult_sql = Some(mslot)
          }
          "t.\"id\" = \{slot}"
        }
        @ontology.MatchSpec::MatchByColEq(target_col~, scalar~, extra_filter~) => {
          let col_q = @sql_compiler.quote_pg_ident(target_col)
          let p0 = match scalar {
            @ontology.ScalarRef::ConstScalar(c) => {
              let slot = binder.bind_value(
                "__const_sc_\{idx}",
                @driver.SqlValue::Text(c),
                hint_ty=Some(@ontology.ColumnValueType::Text),
              )
              if target_col != "id" || ads.length() > 1 {
                lateral_locks.push(
                  ModeCLateralLockSpec::ByColValues(
                    ref_col=target_col,
                    vals=[@driver.SqlValue::Text(c)],
                    is_multi_key=false,
                  ),
                )
              }
              if d.pure_add && d.cause_ent.length() > 0 {
                let mslot = binder.bind_value(
                  "__mult_\{idx}",
                  @driver.SqlValue::Int(ad.cause_pks.length().to_int64()),
                  hint_ty=Some(@ontology.ColumnValueType::Int64),
                )
                mult_sql = Some(mslot)
              }
              "t.\{col_q} = \{slot}"
            }
            @ontology.ScalarRef::ParamScalar(pname) => {
              let pval = input.params
                .get(pname)
                .unwrap_or(@driver.SqlValue::Null)
              let col_ty_opt = engine.col_types.get(
                @ontology.ColRef::new(entity, target_col),
              )
              let hint_ty = match param_types.get(pname) {
                Some(t) => Some(t)
                None => col_ty_opt
              }
              let slot = binder.bind_value(pname, pval, hint_ty~)
              if target_col != "id" || ads.length() > 1 {
                if !pval.is_null() {
                  lateral_locks.push(
                    ModeCLateralLockSpec::ByColValues(
                      ref_col=target_col,
                      vals=[pval],
                      is_multi_key=false,
                    ),
                  )
                } else {
                  lateral_locks.push(
                    ModeCLateralLockSpec::ByColValues(
                      ref_col=target_col,
                      vals=[],
                      is_multi_key=false,
                    ),
                  )
                }
              }
              if d.pure_add && d.cause_ent.length() > 0 {
                let mslot = binder.bind_value(
                  "__mult_\{idx}",
                  @driver.SqlValue::Int(ad.cause_pks.length().to_int64()),
                  hint_ty=Some(@ontology.ColumnValueType::Int64),
                )
                mult_sql = Some(mslot)
              }
              "t.\{col_q} = \{slot}"
            }
            @ontology.ScalarRef::CausePkScalar => {
              if ad.cause_pks.length() == 0 {
                return None
              }
              let arr_slot = binder.bind_text_array(
                "__cause_pks_\{idx}",
                ad.cause_pks,
              )
              let cpk_vals : Array[@driver.SqlValue] = []
              for cpk in ad.cause_pks {
                cpk_vals.push(@driver.SqlValue::Text(cpk))
              }
              lateral_locks.push(
                ModeCLateralLockSpec::ByColValues(
                  ref_col=target_col,
                  vals=cpk_vals,
                  is_multi_key=true,
                ),
              )
              match entity_non_derived_col_index(spec, target_col) {
                Some(ci) => cause_pk_col_sql = "u._old_\{ci}::text"
                None =>
                  if target_col == "id" {
                    cause_pk_col_sql = "u._row_id::text"
                    // `R2-B-08`: Materialized derived column (e.g. `SameRowScalar`) matched by `CausePkScalar`
                  } else if d.reached_state is Some(_) &&
                    only_patch_cols is None {
                    extra_old_match_col = Some(target_col)
                    cause_pk_col_sql = "u._old_match_col::text"
                  }
              }
              "t.\{col_q} = ANY(\{arr_slot})"
            }
          }
          match extra_filter {
            Some(ef) => {
              let ef_sql = @sql_compiler.compile_expr_sql(
                ef,
                table_alias="t",
                col_types=engine.col_types,
                subst_map~,
                param_slots=decl_slots,
              )
              "(\{p0} AND ((\{ef_sql}) IS TRUE))"
            }
            None => p0
          }
        }
        @ontology.MatchSpec::MatchUpFk(fk_col~, parent_ref_col~) => {
          if ad.cause_pks.length() == 0 || d.cause_ent.length() == 0 {
            return None
          }
          let arr_slot = binder.bind_text_array(
            "__cause_pks_\{idx}",
            ad.cause_pks,
          )
          // `R2-B-04`: Pre-lock target rows in global `t."id" COLLATE "C" ASC FOR NO KEY UPDATE`
          // order (0 Seq Scan, strictly constant O(1) SQL across M in {1, 20, 1000}).
          lateral_locks.push(
            ModeCLateralLockSpec::ByUpFk(
              parent_ref_col~,
              cause_ent=d.cause_ent,
              fk_col~,
              cause_pks=ad.cause_pks,
            ),
          )
          let pref_q = @sql_compiler.quote_pg_ident(parent_ref_col)
          let cfk_q = @sql_compiler.quote_pg_ident(fk_col)
          let ctbl = @sql_compiler.quote_pg_ident(d.cause_ent)
          if d.pure_add {
            // `B-01`: Pre-aggregate multiplicity per parent key in `O(1)` SQL with 0 Seq Scan
            let agg_cte = "_agg_\{idx} AS MATERIALIZED (SELECT _c.\{cfk_q} AS _k, COUNT(*)::bigint AS _mult FROM \{ctbl} AS _c WHERE _c.\"id\" = ANY(\{arr_slot}) AND _c.\{cfk_q} IS NOT NULL GROUP BY _c.\{cfk_q})"
            pre_ctes.push(agg_cte)
            if ads.length() == 1 {
              from_clause_sql = "FROM _agg_0"
              mult_sql = Some("_agg_0._mult")
              "(t.\{pref_q} = _agg_0._k AND t.\{pref_q} = ANY(ARRAY(SELECT _k FROM _agg_0)))"
            } else {
              mult_sql = Some(
                "COALESCE((SELECT _a._mult FROM _agg_\{idx} AS _a WHERE _a._k = t.\{pref_q}), 0::bigint)",
              )
              "t.\{pref_q} = ANY(ARRAY(SELECT _k FROM _agg_\{idx}))"
            }
          } else {
            "t.\{pref_q} = ANY(ARRAY(SELECT _c.\{cfk_q} FROM \{ctbl} AS _c WHERE _c.\"id\" = ANY(\{arr_slot}) AND _c.\{cfk_q} IS NOT NULL))"
          }
        }
        _ => return None
      }

      let pred_with_from = match d.from_states {
        Some(fs) => {
          let sc = @sql_compiler.quote_pg_ident(d.from_state_col)
          let in_buf = StringBuilder()
          for i = 0; i < fs.length(); i = i + 1 {
            if i > 0 {
              in_buf.write_string(", ")
            }
            in_buf.write_string(@sql_compiler.quote_pg_literal(fs[i]))
          }
          "(\{base_pred} AND t.\{sc} IN (\{in_buf.to_string()}))"
        }
        None => base_pred
      }

      match
        compile_simple_stmt_to_split_branches(
          d.body,
          pred_with_from,
          engine.col_types,
          subst_map,
          decl_slots,
          mult_sql~,
        ) {
        None => return None
        Some((sbrs, abrs)) => {
          for br in sbrs {
            branches.push(br)
          }
          for abr in abrs {
            additive_branches.push(abr)
          }
        }
      }

      match d.reached_state {
        Some(rs) if only_patch_cols is None => {
          let sc_idx = match
            entity_non_derived_col_index(spec, d.reached_state_col) {
            Some(i) => i
            None => return None
          }
          // `B-05`: Populate real `cause_pk` for `MatchUpFk`, `MatchConst`, and `MatchByColEq(Const|Param)`
          if cause_pk_col_sql == "''::text" && ad.cause_pks.length() == 1 {
            cause_pk_col_sql = binder.bind_value(
              "__rcpk_\{idx}",
              @driver.SqlValue::Text(ad.cause_pks[0]),
              hint_ty=Some(@ontology.ColumnValueType::Text),
            )
          }
          let tag = d.transition_tag.unwrap_or(d.name)
          let cent = if d.cause_ent.length() == 0 {
            "root"
          } else {
            d.cause_ent
          }
          reached_spec_opt = Some({
            transition_tag: tag,
            target_state: rs,
            cause_name: d.name,
            cause_ent: cent,
            cause_pk_sql: cause_pk_col_sql,
            payload_index: 0,
            state_col_idx: sc_idx,
          })
          return_cause_pk_sql = Some(cause_pk_col_sql)
        }
        _ => ()
      }
    }
    Some(
      (
        branches,
        additive_branches,
        pre_ctes,
        from_clause_sql,
        lateral_locks,
        binder.params,
        reached_spec_opt,
        return_cause_pk_sql,
        extra_old_match_col,
      ),
    )
  }

  let (
    branches,
    additive_branches,
    pre_ctes,
    from_clause_sql,
    lateral_locks,
    extra_params,
    reached_spec_opt,
    return_cause_pk_sql,
    extra_old_match_col,
  ) = match build_update_branches_for_slot(3, None) {
    Some(res) => res
    None => return None
  }

  let anchor_sql_opt : (String, Array[@driver.SqlValue])? = if ivm_res.src_natural_key_anchors.length() >
    0 {
    let anchor_key_cols : Map[String, Bool] = Map([])
    for tgt in ivm_res.src_natural_key_anchors {
      for fk in tgt.group_by_fks {
        anchor_key_cols[fk.child_fk_col] = true
      }
    }
    match build_update_branches_for_slot(1, Some(anchor_key_cols)) {
      Some(
        (
          a_branches,
          a_add_branches,
          a_pre_ctes,
          a_from_clause,
          _,
          a_params,
          _,
          _,
          _,
        ),
      ) => {
        let asql = @sql_compiler.compile_group_anchor_from_src_update_sql(
          entity,
          ReadOnlyArray::from_array(a_branches),
          ReadOnlyArray::from_array(ivm_res.src_natural_key_anchors),
          additive_branches=ReadOnlyArray::from_array(a_add_branches),
          pre_ctes=ReadOnlyArray::from_array(a_pre_ctes),
          from_clause_sql=a_from_clause,
        )
        Some((asql, a_params))
      }
      None => return None
    }
  } else {
    None
  }

  let ext_key_ctes : Array[String] = []
  let ext_key_tags : Array[String] = []
  for ei = 0; ei < ivm_res.extremum_refreshes.length(); ei = ei + 1 {
    match ivm_res.extremum_refreshes[ei].1 {
      @ontology.DerivedDef::Extremum(group_by_fks~, ..) =>
        match
          @sql_compiler.compile_extremum_key_extract_cte(ei, spec, group_by_fks) {
          Some(cte) => {
            ext_key_ctes.push(cte)
            ext_key_tags.push("_ext_key:\{ei}")
          }
          None => return None
        }
      _ => return None
    }
  }
  // `H-M03-S2-01`: For any `Lookup` `pointer_fk` that is only written by a STRICT SUBSET of
  // update branches (e.g. `Branch` or multi-action partial update), emit a zero-extra-SQL CTE
  // extracting strictly rows where `OLD.<fk> IS DISTINCT FROM NEW.<fk>`, so untouched rows
  // NEVER trigger `IvmLookupTargetAnchor` / `IvmLookupRefresh` on an unprelocked `old_tid`.
  // When EVERY branch assigns `<fk>`, keep full `ret_ids` anchoring (preserving O(1) SQL count
  // invariance across repeated same-pointer assignments in `m05_s51`).
  let lkp_fk_cte_seen : Map[String, Bool] = Map([])
  for anc in ivm_res.lookup_host_anchors {
    let child_fk_col = anc.0
    if lkp_fk_cte_seen.contains(child_fk_col) {
      continue
    }
    lkp_fk_cte_seen[child_fk_col] = true
    let mut all_branches_write_fk = branches.length() > 0 &&
      additive_branches.length() == 0
    if all_branches_write_fk {
      for br in branches {
        let mut found = false
        for ca in br.col_assignments {
          if ca.0 == child_fk_col {
            found = true
            break
          }
        }
        if !found {
          all_branches_write_fk = false
          break
        }
      }
    }
    if !all_branches_write_fk {
      match entity_non_derived_col_index(spec, child_fk_col) {
        Some(fk_ci) => {
          let cte_idx = ext_key_ctes.length()
          ext_key_ctes.push(
            "ext_k_\{cte_idx} AS (SELECT u._row_id FROM upd AS u WHERE u._old_\{fk_ci} IS DISTINCT FROM u._new_\{fk_ci})",
          )
          ext_key_tags.push("_lkp_fk:\{child_fk_col}")
        }
        None => return None
      }
    }
  }

  // Resolve the exact state column being written on multi-StateRole entities (`R3-A-06`).
  let ent_scs = engine.entity_state_cols.get(entity).unwrap_or([])
  let mut written_sc_opt : String? = None
  for ad in ads {
    for sc in ent_scs {
      if ad.decl.w_cols.contains(@ontology.ColRef::new(entity, sc)) {
        match written_sc_opt {
          None => written_sc_opt = Some(sc)
          Some(prev_sc) =>
            if prev_sc != sc {
              // Multiple distinct StateRole columns written in one layer -> fall back cleanly to Mode D.
              return None
            }
        }
      }
    }
  }
  let state_col_name = written_sc_opt
  let state_col_idx = match written_sc_opt {
    Some(wsc) => entity_non_derived_col_index(spec, wsc)
    None => None
  }
  let ivm_host_col_idx : Int32? = if ivm_res.ivm_host_entities.length() == 0 &&
    ext_key_tags.length() == 0 &&
    ivm_res.kp_host_entities.length() == 0 {
    None
  } else {
    let mut c : Int32 = 2
    if state_col_idx is Some(_) {
      c = c + 2
    }
    if return_cause_pk_sql is Some(_) {
      c = c + 1
    }
    Some(c)
  }
  let return_old_watch_cols = timer_non_derived_watch_col_idxs(engine, spec)
  let has_old_watch = return_old_watch_cols.length() > 0 ||
    ivm_res.ivm_has_old_watch_json
  let old_watch_col_idx : Int32? = if has_old_watch {
    let mut c : Int32 = 2
    if state_col_idx is Some(_) {
      c = c + 2
    }
    if return_cause_pk_sql is Some(_) {
      c = c + 1
    }
    if ivm_host_col_idx is Some(_) {
      c = c + 1
    }
    Some(c)
  } else {
    None
  }
  let reached_arr : Array[@sql_compiler.SetReachedSpec] = match
    reached_spec_opt {
    Some(rs) => [rs]
    None => []
  }
  let upd_host_lock_ord : Map[String, Int32] = Map([])
  for pair in engine.plan.table_write_graph().entity_lock_order {
    upd_host_lock_ord[pair.0] = pair.1
  }
  let op = @sql_compiler.compile_set_update_with_change_op(
    spec,
    ReadOnlyArray::from_array(branches),
    additive_branches=ReadOnlyArray::from_array(additive_branches),
    pre_ctes=ReadOnlyArray::from_array(pre_ctes),
    from_clause_sql~,
    reached_specs=ReadOnlyArray::from_array(reached_arr),
    ivm_ctes=ReadOnlyArray::from_array(ivm_res.ivm_ctes),
    ivm_host_entities=ReadOnlyArray::from_array(ivm_res.ivm_host_entities),
    ext_key_ctes=ReadOnlyArray::from_array(ext_key_ctes),
    ext_key_tags=ReadOnlyArray::from_array(ext_key_tags),
    kp_ctes=ReadOnlyArray::from_array(ivm_res.kp_ctes),
    kp_host_entities=ReadOnlyArray::from_array(ivm_res.kp_host_entities),
    host_lock_order=upd_host_lock_ord,
    return_state_col_idx=state_col_idx,
    return_cause_pk_sql~,
    return_old_watch_cols=ReadOnlyArray::from_array(return_old_watch_cols),
    ivm_has_old_watch_json=ivm_res.ivm_has_old_watch_json,
    extra_old_match_col~,
  )
  let sql = match op {
    @sql_compiler.SqlPlanOp::SetUpdateWithChange(sql~, ..) => sql
    _ => return None
  }
  Some(
    FlatEntityExecPlan::Update(
      entity~,
      anchor_sql_opt~,
      lateral_locks~,
      sql~,
      extra_params~,
      state_col_name~,
      state_col_idx~,
      ivm_host_col_idx~,
      old_watch_col_idx~,
      ivm_host_entities=ivm_res.ivm_host_entities,
      kp_host_entities=ivm_res.kp_host_entities,
      reached_spec_opt~,
      same_row_scalar_cols=ivm_res.same_row_scalar_cols,
      host_post_scalar_cols=ivm_res.host_post_scalar_cols,
      lookup_host_anchors=ivm_res.lookup_host_anchors,
      lookup_direct_refreshes=ivm_res.lookup_direct_refreshes,
      lookup_reverse_refreshes=ivm_res.lookup_reverse_refreshes,
      extremum_refreshes=ivm_res.extremum_refreshes,
      ext_key_tags~,
      kp_has_delete_risk=ivm_res.kp_has_delete_risk,
      on_zero_match_refuse~,
    ),
  )
}

///|
/// Computes the minimal set of entities that Mode D (`FoldOp`) actually depends on for this
/// layer (target entities, cause entities, read entities, transitive derived source entities,
/// and affected derived host entities), guaranteeing completely unrelated tables are NEVER
/// locked or scanned (`DEF-C19-01`).
fn compute_needed_fold_entities(
  engine : Engine,
  active_decls : Array[ActiveLayerDecl],
) -> Array[String] {
  let needed : Map[String, Bool] = Map([])
  let read_derived_cols : Map[@ontology.ColRef, Bool] = Map([])
  let written_cols : Map[@ontology.ColRef, Bool] = Map([])

  for ad in active_decls {
    let d = ad.decl
    needed[d.target_ent] = true
    if decl_reads_cause_entity(d) {
      needed[d.cause_ent] = true
    }
    for rc, _ in d.r_cols {
      needed[rc.entity] = true
      if engine.derived_defs.contains(rc) {
        read_derived_cols[rc] = true
      }
    }
    for wc, _ in d.w_cols {
      needed[wc.entity] = true
      written_cols[wc] = true
    }
    for fc, _ in d.fact_init_cols {
      needed[fc.entity] = true
      written_cols[fc] = true
    }
    if d.deletes_row {
      written_cols[@ontology.ColRef::new(d.target_ent, "id")] = true
      match engine.entity_map.get(d.target_ent) {
        Some(sp) =>
          for cdecl in sp.columns() {
            match cdecl.role {
              @ontology.ColumnRoleKind::Derived => ()
              _ =>
                written_cols[@ontology.ColRef::new(d.target_ent, cdecl.name)] = true
            }
          }
        None => ()
      }
    }
    // Include extra_filter / body EntityCol / order references
    stmt_collect_entities(d.body, needed)
    match d.match_spec {
      @ontology.MatchSpec::MatchByColEq(extra_filter=Some(ef), ..) =>
        expr_collect_entities(ef, needed)
      @ontology.MatchSpec::MatchBorn(id_expr~)
      | @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) =>
        expr_collect_entities(id_expr, needed)
      _ => ()
    }
    match d.order {
      Some(@ontology.OrderSpec::TargetColOrder(col~)) => {
        let cr = @ontology.ColRef::new(d.target_ent, col)
        if engine.derived_defs.contains(cr) {
          read_derived_cols[cr] = true
        }
      }
      Some(@ontology.OrderSpec::CauseColOrder(col~)) =>
        if d.cause_ent.length() > 0 {
          let cr = @ontology.ColRef::new(d.cause_ent, col)
          if engine.derived_defs.contains(cr) {
            read_derived_cols[cr] = true
          }
        }
      Some(@ontology.OrderSpec::ArgOrder(expr~)) =>
        expr_collect_entities(expr, needed)
      _ => ()
    }
  }

  // Forward closure: any derived column affected by writes in this layer (and its host/source)
  for wc, _ in written_cols {
    for dcr in engine.plan.derived_graph().closure_of(wc) {
      needed[dcr.entity] = true
      read_derived_cols[dcr] = true
    }
  }
  // If any active decl can birth a row on an entity with derived cols, include those derived cols
  for ad in active_decls {
    if ad.decl.pure_born || ad.decl.key_or_born {
      written_cols[@ontology.ColRef::new(ad.decl.target_ent, "id")] = true
      match engine.entity_map.get(ad.decl.target_ent) {
        Some(sp) =>
          for dd in sp.derived() {
            read_derived_cols[@ontology.ColRef::new(dd.entity(), dd.col())] = true
          }
        None => ()
      }
    }
  }
  // Re-run forward closure after adding birth `"id"` columns & KeyedProjection sources
  let written_ents : Map[String, Bool] = Map([])
  for ad in active_decls {
    written_ents[ad.decl.target_ent] = true
  }
  for wc, _ in written_cols {
    for dcr in engine.plan.derived_graph().closure_of(wc) {
      needed[dcr.entity] = true
      read_derived_cols[dcr] = true
    }
  }
  for col_ref, def in engine.derived_defs {
    match def {
      @ontology.DerivedDef::KeyedProjection(source_entity~, extra_sources~, ..) => {
        let mut src_written = written_ents.contains(source_entity)
        if !src_written {
          for es in extra_sources {
            if written_ents.contains(es.source_entity) {
              src_written = true
              break
            }
          }
        }
        if src_written {
          needed[col_ref.entity] = true
          read_derived_cols[col_ref] = true
        }
      }
      _ => ()
    }
  }

  // Backward transitive closure over `DerivedDef` for all needed derived columns
  let mut changed = true
  while changed {
    changed = false
    for cr, _ in read_derived_cols {
      match engine.derived_defs.get(cr) {
        Some(
          @ontology.DerivedDef::GroupAggregate(source_entity~, ..)
          | @ontology.DerivedDef::Extremum(source_entity~, ..),
        ) => {
          if !needed.contains(source_entity) {
            needed[source_entity] = true
            changed = true
          }
          match engine.entity_map.get(source_entity) {
            Some(sp) =>
              for dd in sp.derived() {
                let sub = @ontology.ColRef::new(dd.entity(), dd.col())
                if !read_derived_cols.contains(sub) {
                  read_derived_cols[sub] = true
                  changed = true
                }
              }
            None => ()
          }
        }
        Some(@ontology.DerivedDef::Lookup(target_entity~, target_col~, ..)) => {
          if !needed.contains(target_entity) {
            needed[target_entity] = true
            changed = true
          }
          let tcr = @ontology.ColRef::new(target_entity, target_col)
          if engine.derived_defs.contains(tcr) &&
            !read_derived_cols.contains(tcr) {
            read_derived_cols[tcr] = true
            changed = true
          }
        }
        Some(@ontology.DerivedDef::SameRowScalar(..)) =>
          match engine.entity_map.get(cr.entity) {
            Some(sp) =>
              for dd in sp.derived() {
                let sub = @ontology.ColRef::new(dd.entity(), dd.col())
                if !read_derived_cols.contains(sub) {
                  read_derived_cols[sub] = true
                  changed = true
                }
              }
            None => ()
          }
        Some(
          @ontology.DerivedDef::KeyedProjection(
            source_entity~,
            extra_sources~,
            ..
          ),
        ) => {
          if !needed.contains(source_entity) {
            needed[source_entity] = true
            changed = true
          }
          match engine.entity_map.get(source_entity) {
            Some(sp) =>
              for dd in sp.derived() {
                let sub = @ontology.ColRef::new(dd.entity(), dd.col())
                if !read_derived_cols.contains(sub) {
                  read_derived_cols[sub] = true
                  changed = true
                }
              }
            None => ()
          }
          for es in extra_sources {
            if !needed.contains(es.source_entity) {
              needed[es.source_entity] = true
              changed = true
            }
            match engine.entity_map.get(es.source_entity) {
              Some(sp) =>
                for dd in sp.derived() {
                  let sub = @ontology.ColRef::new(dd.entity(), dd.col())
                  if !read_derived_cols.contains(sub) {
                    read_derived_cols[sub] = true
                    changed = true
                  }
                }
              None => ()
            }
          }
        }
        None => ()
      }
    }
  }

  let out : Array[String] = []
  for ent, _ in needed {
    out.push(ent)
  }
  out
}

///|
/// Computes optional per-entity indexed WHERE scopes `(where_sql, params)` for Mode D
/// (`FoldOp`) so colliding folds on large tables lock & read ONLY candidate rows via index
/// (`WHERE "id" = ANY($1::text[])` or indexed `col = $k`) instead of full-table scans (`DEF-C19-01`).
fn compute_fold_entity_scopes(
  engine : Engine,
  active_decls : Array[ActiveLayerDecl],
  needed_ents : Array[String],
  input : DispatchInput,
  param_types : Map[String, @ontology.ColumnValueType],
  prelocked_pks_by_ent~ : Map[String, Array[String]]? = None,
) -> Map[String, (String, Array[@driver.SqlValue])] raise EngineError {
  // Identify entities that require a full table load because a derived GroupAggregate/Extremum
  // or Lookup target scan reads arbitrary rows from them.
  // Single-FK `Count`/`Sum` on `"id"` with no host births and no downstream derived columns
  // stays indexed-scoped via PG-materialized `s0 + delta` (`O(1)` rows, `0 Seq Scan`)!
  let born_ents : Map[String, Bool] = Map([])
  for ad in active_decls {
    if ad.decl.pure_born || ad.decl.key_or_born {
      born_ents[ad.decl.target_ent] = true
    }
  }
  fn can_delta_scope_group_agg(
    host_ent : String,
    dcol : String,
    source_entity : String,
    group_by_fks : ReadOnlyArray[@ontology.FkPair],
    agg : @ontology.AggOp,
    filter : @ontology.Expr?,
  ) -> Bool {
    if group_by_fks.length() != 1 ||
      host_ent == source_entity ||
      born_ents.contains(host_ent) ||
      group_by_fks[0].parent_ref_col != "id" {
      return false
    }
    if engine.plan
      .derived_graph()
      .closure_of(@ontology.ColRef::new(host_ent, dcol))
      .length() >
      0 {
      return false
    }
    match agg {
      @ontology.AggOp::Count => ()
      @ontology.AggOp::Sum(e) =>
        if @ontology.expr_has_cross_row_or_entity_read(e, source_entity) {
          return false
        }
      _ => return false
    }
    match filter {
      Some(f) =>
        if @ontology.expr_has_cross_row_or_entity_read(f, source_entity) {
          return false
        }
      None => ()
    }
    true
  }
  let decl_reads_ent : Map[String, Bool] = Map([])
  for ad in active_decls {
    for rc, _ in ad.decl.r_cols {
      decl_reads_ent[rc.entity] = true
    }
    stmt_collect_entities(ad.decl.body, decl_reads_ent)
  }
  fn can_delta_scope_kp(
    host_ent : String,
    source_entity : String,
    value_expr : @ontology.Expr,
    reducer : @ontology.ProjectionReducer?,
    filter : @ontology.Expr?,
    extra_sources : ReadOnlyArray[@ontology.KeyedProjectionSource],
  ) -> Bool {
    if host_ent == source_entity ||
      born_ents.contains(host_ent) ||
      decl_reads_ent.contains(host_ent) {
      return false
    }
    for es in extra_sources {
      if es.source_entity == host_ent {
        return false
      }
    }
    // Disallow if any entity derives from `host_ent` (e.g. Lookup targeting KP host);
    // own-host `SameRowScalar` columns without cross-row reads are refreshed post-KP in SQL!
    for dcr, ddef in engine.derived_defs {
      if dcr.entity == host_ent {
        match ddef {
          @ontology.DerivedDef::KeyedProjection(..) => ()
          @ontology.DerivedDef::SameRowScalar(expr~) =>
            if @ontology.expr_has_cross_row_or_entity_read(expr, host_ent) {
              return false
            }
          _ => return false
        }
      } else {
        match ddef {
          @ontology.DerivedDef::GroupAggregate(source_entity=se, ..)
          | @ontology.DerivedDef::Extremum(source_entity=se, ..) =>
            if se == host_ent {
              return false
            }
          @ontology.DerivedDef::Lookup(target_entity=te, ..) =>
            if te == host_ent {
              return false
            }
          @ontology.DerivedDef::KeyedProjection(
            source_entity=se,
            extra_sources=es,
            ..
          ) => {
            if se == host_ent {
              return false
            }
            for x in es {
              if x.source_entity == host_ent {
                return false
              }
            }
          }
          @ontology.DerivedDef::SameRowScalar(..) => ()
        }
      }
    }
    fn kp_stream_self_contained(
      se : String,
      ve : @ontology.Expr,
      red : @ontology.ProjectionReducer?,
      flt : @ontology.Expr?,
    ) -> Bool {
      if @ontology.expr_has_cross_row_or_entity_read(ve, se) {
        return false
      }
      match red {
        Some(@ontology.ProjectionReducer::Sum(sum_e)) =>
          if @ontology.expr_has_cross_row_or_entity_read(sum_e, se) {
            return false
          }
        _ => ()
      }
      match flt {
        Some(f) =>
          if @ontology.expr_has_cross_row_or_entity_read(f, se) {
            return false
          }
        None => ()
      }
      true
    }

    if !kp_stream_self_contained(source_entity, value_expr, reducer, filter) {
      return false
    }
    for es in extra_sources {
      if !kp_stream_self_contained(
          es.source_entity,
          es.value_expr,
          es.reducer,
          es.filter,
        ) {
        return false
      }
    }
    true
  }
  // Compute the exact set of derived columns actually ACTIVE in this layer (`D-03.4`, `DEF-C5-01`):
  //   - `forward_derived_cols`: derived columns dirty/pushed by writes in `active_decls`
  //     (requires full-loading BOTH source and host when non-delta-scoped so `compute_pushed_cells`
  //     & IVM recomputation see all matching host/source rows).
  //   - `active_derived_cols`: `forward_derived_cols` ∪ derived columns read by `active_decls`
  //     ∪ derived columns on born target entities, closed backward transitively over `DerivedDef`.
  //     Read-only derived columns ONLY need their `source_entity` / `target_entity` full-loaded
  //     (NEVER forcing an otherwise read-only `cause_ent` host into `full_load_ents`!).
  let scope_written_ents : Map[String, Bool] = Map([])
  let scope_written_cols : Map[@ontology.ColRef, Bool] = Map([])
  let forward_derived_cols : Map[@ontology.ColRef, Bool] = Map([])
  let active_derived_cols : Map[@ontology.ColRef, Bool] = Map([])

  for ad in active_decls {
    let d = ad.decl
    scope_written_ents[d.target_ent] = true
    for wc, _ in d.w_cols {
      scope_written_cols[wc] = true
    }
    for fc, _ in d.fact_init_cols {
      scope_written_cols[fc] = true
    }
    if d.deletes_row {
      scope_written_cols[@ontology.ColRef::new(d.target_ent, "id")] = true
      match engine.entity_map.get(d.target_ent) {
        Some(sp) =>
          for cdecl in sp.columns() {
            match cdecl.role {
              @ontology.ColumnRoleKind::Derived => ()
              _ =>
                scope_written_cols[@ontology.ColRef::new(
                  d.target_ent,
                  cdecl.name,
                )] = true
            }
          }
        None => ()
      }
    }
    if d.pure_born || d.key_or_born {
      scope_written_cols[@ontology.ColRef::new(d.target_ent, "id")] = true
      match engine.entity_map.get(d.target_ent) {
        Some(sp) =>
          for dd in sp.derived() {
            active_derived_cols[@ontology.ColRef::new(dd.entity(), dd.col())] = true
          }
        None => ()
      }
    }
    for rc, _ in d.r_cols {
      if engine.derived_defs.contains(rc) {
        active_derived_cols[rc] = true
      }
    }
    match d.order {
      Some(@ontology.OrderSpec::TargetColOrder(col~)) => {
        let cr = @ontology.ColRef::new(d.target_ent, col)
        if engine.derived_defs.contains(cr) {
          active_derived_cols[cr] = true
        }
      }
      Some(@ontology.OrderSpec::CauseColOrder(col~)) =>
        if d.cause_ent.length() > 0 {
          let cr = @ontology.ColRef::new(d.cause_ent, col)
          if engine.derived_defs.contains(cr) {
            active_derived_cols[cr] = true
          }
        }
      _ => ()
    }
  }
  for wc, _ in scope_written_cols {
    for dcr in engine.plan.derived_graph().closure_of(wc) {
      forward_derived_cols[dcr] = true
      active_derived_cols[dcr] = true
    }
  }
  for col_ref, ddef in engine.derived_defs {
    match ddef {
      @ontology.DerivedDef::KeyedProjection(source_entity~, extra_sources~, ..) => {
        let mut src_written = scope_written_ents.contains(source_entity)
        if !src_written {
          for es in extra_sources {
            if scope_written_ents.contains(es.source_entity) {
              src_written = true
              break
            }
          }
        }
        if src_written {
          forward_derived_cols[col_ref] = true
          active_derived_cols[col_ref] = true
          for dcr in engine.plan.derived_graph().closure_of(col_ref) {
            forward_derived_cols[dcr] = true
            active_derived_cols[dcr] = true
          }
        }
      }
      _ => ()
    }
  }
  let mut active_changed = true
  while active_changed {
    active_changed = false
    for cr, _ in active_derived_cols {
      match engine.derived_defs.get(cr) {
        Some(
          @ontology.DerivedDef::GroupAggregate(source_entity~, ..)
          | @ontology.DerivedDef::Extremum(source_entity~, ..),
        ) =>
          match engine.entity_map.get(source_entity) {
            Some(sp) =>
              for dd in sp.derived() {
                let sub = @ontology.ColRef::new(dd.entity(), dd.col())
                if !active_derived_cols.contains(sub) {
                  active_derived_cols[sub] = true
                  active_changed = true
                }
              }
            None => ()
          }
        Some(@ontology.DerivedDef::Lookup(target_entity~, target_col~, ..)) => {
          // Skip expanding a strictly read-only `Lookup` target's derived column when
          // `ReadCommitted + Shared` did not prelock `target_entity` (`eval_cell_on_state`
          // reads the PG-materialized `Lookup` cell directly without locking `target_entity`).
          let skip_ro_target = !forward_derived_cols.contains(cr) &&
            (match prelocked_pks_by_ent {
              Some(pmap) => !pmap.contains(target_entity)
              None => false
            })
          if !skip_ro_target {
            let tcr = @ontology.ColRef::new(target_entity, target_col)
            if engine.derived_defs.contains(tcr) &&
              !active_derived_cols.contains(tcr) {
              active_derived_cols[tcr] = true
              active_changed = true
            }
          }
        }
        Some(@ontology.DerivedDef::SameRowScalar(..)) =>
          match engine.entity_map.get(cr.entity) {
            Some(sp) =>
              for dd in sp.derived() {
                let sub = @ontology.ColRef::new(dd.entity(), dd.col())
                if !active_derived_cols.contains(sub) {
                  active_derived_cols[sub] = true
                  active_changed = true
                }
              }
            None => ()
          }
        Some(
          @ontology.DerivedDef::KeyedProjection(
            source_entity~,
            extra_sources~,
            ..
          ),
        ) => {
          match engine.entity_map.get(source_entity) {
            Some(sp) =>
              for dd in sp.derived() {
                let sub = @ontology.ColRef::new(dd.entity(), dd.col())
                if !active_derived_cols.contains(sub) {
                  active_derived_cols[sub] = true
                  active_changed = true
                }
              }
            None => ()
          }
          for es in extra_sources {
            match engine.entity_map.get(es.source_entity) {
              Some(sp) =>
                for dd in sp.derived() {
                  let sub = @ontology.ColRef::new(dd.entity(), dd.col())
                  if !active_derived_cols.contains(sub) {
                    active_derived_cols[sub] = true
                    active_changed = true
                  }
                }
              None => ()
            }
          }
        }
        None => ()
      }
    }
  }

  let full_load_ents : Map[String, Bool] = Map([])
  let pks_by_ent : Map[String, Array[String]] = Map([])
  let pk_seen_by_ent : Map[String, Map[String, Bool]] = Map([])
  let extra_where_by_ent : Map[String, Array[String]] = Map([])
  let binder_by_ent : Map[String, ParamBinder] = Map([])

  fn add_pk(ent : String, pk : String) -> Unit {
    let seen = match pk_seen_by_ent.get(ent) {
      Some(m) => m
      None => {
        let m : Map[String, Bool] = Map([])
        pk_seen_by_ent[ent] = m
        m
      }
    }
    if !seen.contains(pk) {
      seen[pk] = true
      match pks_by_ent.get(ent) {
        Some(arr) => arr.push(pk)
        None => pks_by_ent[ent] = [pk]
      }
    }
  }

  fn get_binder(ent : String) -> ParamBinder {
    match binder_by_ent.get(ent) {
      Some(b) => b
      None => {
        let b = ParamBinder::new(2)
        binder_by_ent[ent] = b
        b
      }
    }
  }

  fn add_where(ent : String, pred : String) -> Unit {
    match extra_where_by_ent.get(ent) {
      Some(arr) => {
        for existing in arr {
          if existing == pred {
            return
          }
        }
        arr.push(pred)
      }
      None => extra_where_by_ent[ent] = [pred]
    }
  }

  // `D-08.3` / `D-08.6` / `DEF-M03-S2-01` / `D-05` (`REQ-06`) / `N-03`:
  // Under `ReadCommitted + Shared`, Mode D MUST NEVER full-table lock or lock unprelocked root
  // anchor rows after `UnifiedPrelockPhase`.
  // Merge `prelocked_pks_by_ent` with statically evaluable `MatchBorn` / `MatchKeyOrBorn` PKs
  // from `active_decls` BEFORE `try_scope_agg_or_ext_by_prelock` and `DerivedDef::Lookup`
  // scoping, preserving empty `pmap` entries and Fail-Closed removing any entity with a non-static
  // or unresolvable birth declaration.
  let empty_state = MemState::new()
  let empty_view : CheckedView = {
    engine,
    s0: empty_state,
    base_cur: empty_state,
    derived_cur: empty_state,
    live_base_cells: Map([]),
    live_derived_cells: Map([]),
    allowed_reads: None,
    obs_derived_reads: Map([]),
    obs_base_reads: Map([]),
  }

  let prelock_ext_scoped_ents : Map[(String, String), Bool] = Map([])
  let prelock_rev_lookup_scoped_ents : Map[(String, String), Bool] = Map([])
  let scope_anchor_pks_opt : Map[String, Array[String]]? = match
    prelocked_pks_by_ent {
    Some(pmap) => {
      let merged : Map[String, Array[String]] = Map([])
      let merged_seen : Map[(String, String), Bool] = Map([])
      for pent, pks in pmap {
        let copy : Array[String] = []
        for pk in pks {
          add_pk(pent, pk)
          if !merged_seen.contains((pent, pk)) {
            merged_seen[(pent, pk)] = true
            copy.push(pk)
          }
        }
        merged[pent] = copy
      }
      let born_pks_by_ent : Map[String, Array[String]] = Map([])
      let has_born_ent : Map[String, Bool] = Map([])
      let unscoped_ents : Map[String, Bool] = Map([])
      for ad in active_decls {
        let d = ad.decl
        let ent = d.target_ent
        let items : Array[Map[String, @driver.SqlValue]] = if d.is_batch {
          input.batch_items.get(d.name).unwrap_or([])
        } else {
          match input.batch_items.get(d.name) {
            Some(arr) => if arr.length() > 0 { [arr[0]] } else { [Map([])] }
            None => [Map([])]
          }
        }
        let cause_list : Array[String] = if ad.cause_pks.length() > 0 {
          ad.cause_pks
        } else {
          [""]
        }
        match d.match_spec {
          @ontology.MatchSpec::MatchBorn(id_expr~)
          | @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) => {
            has_born_ent[ent] = true
            if expr_has_row_or_db_dep(id_expr) {
              unscoped_ents[ent] = true
            } else {
              if !born_pks_by_ent.contains(ent) {
                born_pks_by_ent[ent] = []
              }
              let bpks = born_pks_by_ent[ent]
              for cpk in cause_list {
                for item in items {
                  let ectx : EvalCtx = {
                    own_ent: ent,
                    own_pk: "",
                    cause_pk: cpk,
                    params: input.params,
                    array_params: input.array_params,
                    param_types,
                    arg_fields: item,
                    caller_id: input.caller_id,
                    now_ms: input.now_ms,
                  }
                  let v = eval_expr_checked(empty_view, id_expr, ectx)
                  match sql_value_as_string(v) {
                    Some(pk) => {
                      add_pk(ent, pk)
                      bpks.push(pk)
                    }
                    None => unscoped_ents[ent] = true
                  }
                }
              }
            }
          }
          @ontology.MatchSpec::MatchConst(..) => ()
          @ontology.MatchSpec::MatchByColEq(target_col="id", ..) => ()
          _ => if !pmap.contains(ent) { unscoped_ents[ent] = true }
        }
      }
      for bent, bpks in born_pks_by_ent {
        if unscoped_ents.contains(bent) {
          continue
        }
        match merged.get(bent) {
          Some(arr) =>
            for pk in bpks {
              if !merged_seen.contains((bent, pk)) {
                merged_seen[(bent, pk)] = true
                arr.push(pk)
              }
            }
          None => {
            let arr : Array[String] = []
            for pk in bpks {
              if !merged_seen.contains((bent, pk)) {
                merged_seen[(bent, pk)] = true
                arr.push(pk)
              }
            }
            merged[bent] = arr
          }
        }
      }
      for uent, _ in unscoped_ents {
        if has_born_ent.contains(uent) {
          merged.remove(uent)
        }
      }
      Some(merged)
    }
    None => None
  }

  // Helper: scope a single-FK `GroupAggregate` / `Extremum` host & source under `prelocked_pks_by_ent`,
  // supporting both direct root-anchor hosts (`pmap[host]`) and 1-hop anchor children (`pmap[gp]`).
  fn try_scope_agg_or_ext_by_prelock(
    pmap : Map[String, Array[String]],
    host_ent : String,
    source_entity : String,
    fk_col : String,
    tag : String,
  ) -> Bool {
    match pmap.get(host_ent) {
      Some(host_pks) => {
        if host_pks.length() > 0 {
          let sb = get_binder(source_entity)
          let arr_slot = sb.bind_text_array(
            "__pre_\{tag}_\{host_ent}_\{fk_col}",
            host_pks,
          )
          let fk_q = @sql_compiler.quote_pg_ident(fk_col)
          add_where(source_entity, "\{fk_q} = ANY(\{arr_slot})")
        }
        return true
      }
      None => ()
    }
    // Check 1-hop immutable non-null anchor parent `gp` of `host_ent` present in `pmap`
    match engine.entity_map.get(host_ent) {
      Some(hspec) =>
        for hfk in hspec.foreign_keys() {
          if hfk.parent_ref_col != "id" {
            continue
          }
          let mut is_immut_nn = false
          for cdecl in hspec.columns() {
            if cdecl.name == hfk.child_fk_col {
              is_immut_nn = !cdecl.nullable &&
                (match cdecl.role {
                  @ontology.ColumnRoleKind::Fact
                  | @ontology.ColumnRoleKind::ImmutableRef(..) => true
                  _ => false
                })
              break
            }
          }
          if !is_immut_nn {
            continue
          }
          match pmap.get(hfk.target_entity) {
            Some(gp_pks) => {
              if gp_pks.length() > 0 {
                let gp_fk_q = @sql_compiler.quote_pg_ident(hfk.child_fk_col)
                let hb = get_binder(host_ent)
                let h_slot = hb.bind_text_array(
                  "__pre_\{tag}_gp_\{hfk.target_entity}_\{hfk.child_fk_col}",
                  gp_pks,
                )
                add_where(host_ent, "\{gp_fk_q} = ANY(\{h_slot})")
                let sb = get_binder(source_entity)
                let s_slot = sb.bind_text_array(
                  "__pre_\{tag}_gps_\{host_ent}_\{fk_col}",
                  gp_pks,
                )
                let htbl = @sql_compiler.quote_pg_ident(host_ent)
                let fk_q = @sql_compiler.quote_pg_ident(fk_col)
                add_where(
                  source_entity,
                  "\{fk_q} = ANY(ARRAY(SELECT _p.\"id\" FROM \{htbl} AS _p WHERE _p.\{gp_fk_q} = ANY(\{s_slot})))",
                )
              }
              return true
            }
            None => ()
          }
        }
      None => ()
    }
    false
  }

  for cr, _ in active_derived_cols {
    let is_fwd = forward_derived_cols.contains(cr)
    match engine.derived_defs.get(cr) {
      Some(
        @ontology.DerivedDef::GroupAggregate(
          source_entity~,
          group_by_fks~,
          agg~,
          filter~,
        ),
      ) =>
        if !can_delta_scope_group_agg(
            cr.entity,
            cr.col,
            source_entity,
            group_by_fks,
            agg,
            filter,
          ) {
          let mut scoped_by_anchor = false
          match scope_anchor_pks_opt {
            Some(pmap) if group_by_fks.length() == 1 &&
              group_by_fks[0].parent_ref_col == "id" =>
              scoped_by_anchor = try_scope_agg_or_ext_by_prelock(
                pmap,
                cr.entity,
                source_entity,
                group_by_fks[0].child_fk_col,
                "ga",
              )
            _ => ()
          }
          if !scoped_by_anchor {
            full_load_ents[source_entity] = true
            if is_fwd {
              full_load_ents[cr.entity] = true
            }
          }
        }
      Some(@ontology.DerivedDef::Extremum(source_entity~, group_by_fks~, ..)) => {
        let mut scoped_by_anchor = false
        match scope_anchor_pks_opt {
          Some(pmap) if group_by_fks.length() == 1 &&
            group_by_fks[0].parent_ref_col == "id" =>
            if try_scope_agg_or_ext_by_prelock(
                pmap,
                cr.entity,
                source_entity,
                group_by_fks[0].child_fk_col,
                "ext",
              ) {
              scoped_by_anchor = true
              prelock_ext_scoped_ents[(cr.entity, source_entity)] = true
            }
          _ => ()
        }
        if !scoped_by_anchor {
          full_load_ents[source_entity] = true
          if is_fwd {
            full_load_ents[cr.entity] = true
          }
        }
      }
      Some(
        @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, target_col~),
      ) => {
        let target_mutated = scope_written_ents.contains(target_entity) ||
          forward_derived_cols.contains(
            @ontology.ColRef::new(target_entity, target_col),
          )
        let mut tgt_scoped = false
        let mut host_scoped = !is_fwd
        match scope_anchor_pks_opt {
          Some(pmap) =>
            if !is_fwd {
              // Strictly read-only `Lookup` under `ReadCommitted + Shared`:
              // `eval_cell_on_state` reads the PG-materialized `Lookup` value on `s0[cr.entity]`
              // directly; never full-table lock or lock unprelocked `target_entity` rows!
              tgt_scoped = true
              host_scoped = true
            } else if !target_mutated {
              // Forward-only `Lookup` (`cr.entity` born or `pointer_fk` updated; `target_entity`
              // untouched): touched `cr.entity` rows are already scoped by `active_decls` and any
              // parent `GroupAggregate`/`Extremum` anchor scope; never full-table lock `cr.entity`!
              host_scoped = true
              if pointer_fk.parent_ref_col == "id" &&
                pmap.contains(target_entity) {
                // `UnifiedPrelockPhase` already prelocked every new `pointer_fk` target row
                // (or `[]` when `pointer_fk := NULL`); `eval_cell_on_state` resolves unchanged
                // sibling/branch rows from PG-materialized `s0` without locking old targets.
                tgt_scoped = true
              }
            } else if pointer_fk.parent_ref_col == "id" {
              // Reverse `Lookup` refresh (`target_entity` directly written or `target_col` pushed):
              // ALWAYS scope `cr.entity` by `fk_col = ANY(tgt_pks)` (never short-circuit on
              // `pmap.contains(cr.entity)`!) so EVERY host row pointing to mutated targets is loaded.
              match pmap.get(target_entity) {
                Some(tgt_pks) => {
                  tgt_scoped = true
                  if tgt_pks.length() > 0 {
                    let hb = get_binder(cr.entity)
                    let fk_col = pointer_fk.child_fk_col
                    let arr_slot = hb.bind_text_array(
                      "__pre_lkp_\{target_entity}_\{fk_col}",
                      tgt_pks,
                    )
                    let fk_q = @sql_compiler.quote_pg_ident(fk_col)
                    add_where(cr.entity, "\{fk_q} = ANY(\{arr_slot})")
                  }
                  prelock_rev_lookup_scoped_ents[(cr.entity, target_entity)] = true
                  host_scoped = true
                }
                None => ()
              }
            }
          None => ()
        }
        if !tgt_scoped {
          full_load_ents[target_entity] = true
        }
        if !host_scoped {
          full_load_ents[cr.entity] = true
        }
      }
      Some(
        @ontology.DerivedDef::KeyedProjection(
          source_entity~,
          value_expr~,
          reducer~,
          filter~,
          extra_sources~,
          ..
        ),
      ) =>
        if !can_delta_scope_kp(
            cr.entity,
            source_entity,
            value_expr,
            reducer,
            filter,
            extra_sources,
          ) {
          full_load_ents[source_entity] = true
          for es in extra_sources {
            full_load_ents[es.source_entity] = true
          }
          if is_fwd {
            full_load_ents[cr.entity] = true
          }
        }
      Some(@ontology.DerivedDef::SameRowScalar(..)) | None => ()
    }
  }

  fn scan_expr_entity_cols(
    expr : @ontology.Expr,
    ectx : EvalCtx,
    ad_idx : Int32,
    cause_ent : String,
    cause_pks : Array[String],
  ) -> Unit raise EngineError {
    match expr {
      @ontology.Expr::EntityCol(entity~, row_id_expr~, ..) => {
        scan_expr_entity_cols(row_id_expr, ectx, ad_idx, cause_ent, cause_pks)
        match row_id_expr {
          @ontology.Expr::CauseCol(entity=ce, col=cc) if ce == cause_ent &&
            cause_ent.length() > 0 =>
            if cause_pks.length() > 0 {
              let b = get_binder(entity)
              let arr_slot = b.bind_text_array(
                "__sc_ccol_\{ad_idx}_\{ce}_\{cc}",
                cause_pks,
              )
              let ctbl = @sql_compiler.quote_pg_ident(ce)
              let ccol_q = @sql_compiler.quote_pg_ident(cc)
              add_where(
                entity,
                "\"id\" = ANY(ARRAY(SELECT _c.\{ccol_q} FROM \{ctbl} AS _c WHERE _c.\"id\" = ANY(\{arr_slot}) AND _c.\{ccol_q} IS NOT NULL))",
              )
            }
          _ =>
            if expr_has_row_or_db_dep(row_id_expr) {
              full_load_ents[entity] = true
            } else {
              let v = eval_expr_checked(empty_view, row_id_expr, ectx)
              match sql_value_as_string(v) {
                Some(pk) => add_pk(entity, pk)
                None => full_load_ents[entity] = true
              }
            }
        }
      }
      @ontology.Expr::Unary(_, inner) =>
        scan_expr_entity_cols(inner, ectx, ad_idx, cause_ent, cause_pks)
      @ontology.Expr::Binary(_, l, r) => {
        scan_expr_entity_cols(l, ectx, ad_idx, cause_ent, cause_pks)
        scan_expr_entity_cols(r, ectx, ad_idx, cause_ent, cause_pks)
      }
      @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
        scan_expr_entity_cols(cond, ectx, ad_idx, cause_ent, cause_pks)
        scan_expr_entity_cols(then_expr, ectx, ad_idx, cause_ent, cause_pks)
        scan_expr_entity_cols(else_expr, ectx, ad_idx, cause_ent, cause_pks)
      }
      @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
        scan_expr_entity_cols(col_expr, ectx, ad_idx, cause_ent, cause_pks)
        scan_expr_entity_cols(fallback, ectx, ad_idx, cause_ent, cause_pks)
      }
      @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
        scan_expr_entity_cols(lhs, ectx, ad_idx, cause_ent, cause_pks)
        scan_expr_entity_cols(rhs, ectx, ad_idx, cause_ent, cause_pks)
      }
      @ontology.Expr::JsonObject(fields~) =>
        for kv in fields {
          scan_expr_entity_cols(kv.1, ectx, ad_idx, cause_ent, cause_pks)
        }
      @ontology.Expr::InParam(expr~, ..)
      | @ontology.Expr::NotInParam(expr~, ..) =>
        scan_expr_entity_cols(expr, ectx, ad_idx, cause_ent, cause_pks)
      @ontology.Expr::StartsWith(expr~, prefix~) => {
        scan_expr_entity_cols(expr, ectx, ad_idx, cause_ent, cause_pks)
        scan_expr_entity_cols(prefix, ectx, ad_idx, cause_ent, cause_pks)
      }
      _ => ()
    }
  }

  fn scan_stmt_entity_cols(
    stmt : @ontology.TransitionStmt,
    ectx : EvalCtx,
    ad_idx : Int32,
    cause_ent : String,
    cause_pks : Array[String],
  ) -> Unit raise EngineError {
    match stmt {
      @ontology.TransitionStmt::Skip
      | @ontology.TransitionStmt::Refuse(..)
      | @ontology.TransitionStmt::Delete(_) => ()
      @ontology.TransitionStmt::Patch(patches) =>
        for p in patches {
          match p.kind() {
            @ontology.FieldPatchKind::Set(expr~, ..) =>
              scan_expr_entity_cols(expr, ectx, ad_idx, cause_ent, cause_pks)
            @ontology.FieldPatchKind::AddDelta(delta~) =>
              scan_expr_entity_cols(delta, ectx, ad_idx, cause_ent, cause_pks)
            @ontology.FieldPatchKind::SetState(..) => ()
          }
        }
      @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
        scan_expr_entity_cols(cond, ectx, ad_idx, cause_ent, cause_pks)
        scan_stmt_entity_cols(then_branch, ectx, ad_idx, cause_ent, cause_pks)
        scan_stmt_entity_cols(else_branch, ectx, ad_idx, cause_ent, cause_pks)
      }
      @ontology.TransitionStmt::KeyOrBornBranch(on_existing~, on_born~) => {
        scan_stmt_entity_cols(on_existing, ectx, ad_idx, cause_ent, cause_pks)
        scan_stmt_entity_cols(on_born, ectx, ad_idx, cause_ent, cause_pks)
      }
    }
  }

  for ad_idx = 0; ad_idx < active_decls.length(); ad_idx = ad_idx + 1 {
    let ad = active_decls[ad_idx]
    let d = ad.decl
    let ent = d.target_ent
    if d.cause_ent.length() > 0 {
      for cpk in ad.cause_pks {
        add_pk(d.cause_ent, cpk)
      }
    }
    let items : Array[Map[String, @driver.SqlValue]] = if d.is_batch {
      input.batch_items.get(d.name).unwrap_or([])
    } else {
      match input.batch_items.get(d.name) {
        Some(arr) => if arr.length() > 0 { [arr[0]] } else { [Map([])] }
        None => [Map([])]
      }
    }
    let cause_list : Array[String] = if ad.cause_pks.length() > 0 {
      ad.cause_pks
    } else {
      [""]
    }
    for cpk in cause_list {
      for item in items {
        let ectx : EvalCtx = {
          own_ent: ent,
          own_pk: "",
          cause_pk: cpk,
          params: input.params,
          array_params: input.array_params,
          param_types,
          arg_fields: item,
          caller_id: input.caller_id,
          now_ms: input.now_ms,
        }
        scan_stmt_entity_cols(d.body, ectx, ad_idx, d.cause_ent, ad.cause_pks)
        match d.order {
          Some(@ontology.OrderSpec::ArgOrder(expr~)) =>
            scan_expr_entity_cols(expr, ectx, ad_idx, d.cause_ent, ad.cause_pks)
          _ => ()
        }
        match d.match_spec {
          @ontology.MatchSpec::MatchConst(const_pk~) => add_pk(ent, const_pk)
          @ontology.MatchSpec::MatchBorn(id_expr~)
          | @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) => {
            scan_expr_entity_cols(
              id_expr,
              ectx,
              ad_idx,
              d.cause_ent,
              ad.cause_pks,
            )
            if expr_has_row_or_db_dep(id_expr) {
              full_load_ents[ent] = true
            } else {
              let v = eval_expr_checked(empty_view, id_expr, ectx)
              match sql_value_as_string(v) {
                Some(pk) => add_pk(ent, pk)
                None => full_load_ents[ent] = true
              }
            }
          }
          @ontology.MatchSpec::MatchByColEq(target_col~, scalar~, extra_filter~) => {
            match extra_filter {
              Some(ef) =>
                scan_expr_entity_cols(
                  ef,
                  ectx,
                  ad_idx,
                  d.cause_ent,
                  ad.cause_pks,
                )
              None => ()
            }
            if target_col == "id" {
              match scalar {
                @ontology.ScalarRef::ConstScalar(c) => add_pk(ent, c)
                @ontology.ScalarRef::ParamScalar(p) =>
                  match
                    sql_value_as_string(
                      input.params.get(p).unwrap_or(@driver.SqlValue::Null),
                    ) {
                    Some(pk) => add_pk(ent, pk)
                    None => ()
                  }
                @ontology.ScalarRef::CausePkScalar => add_pk(ent, cpk)
              }
            } else {
              let b = get_binder(ent)
              let col_q = @sql_compiler.quote_pg_ident(target_col)
              match scalar {
                @ontology.ScalarRef::ConstScalar(c) => {
                  let slot = b.bind_value(
                    "__sc_c_\{target_col}_\{c}",
                    @driver.SqlValue::Text(c),
                    hint_ty=Some(@ontology.ColumnValueType::Text),
                  )
                  add_where(ent, "\{col_q} = \{slot}")
                }
                @ontology.ScalarRef::ParamScalar(p) => {
                  let pval = input.params
                    .get(p)
                    .unwrap_or(@driver.SqlValue::Null)
                  let hint_ty = match param_types.get(p) {
                    Some(t) => Some(t)
                    None =>
                      engine.col_types.get(
                        @ontology.ColRef::new(ent, target_col),
                      )
                  }
                  let slot = b.bind_value(p, pval, hint_ty~)
                  add_where(ent, "\{col_q} = \{slot}")
                }
                @ontology.ScalarRef::CausePkScalar => {
                  let arr_slot = b.bind_text_array(
                    "__sc_cpks_\{target_col}",
                    ad.cause_pks,
                  )
                  add_where(ent, "\{col_q} = ANY(\{arr_slot})")
                }
              }
            }
          }
          @ontology.MatchSpec::MatchUpFk(fk_col~, parent_ref_col~) =>
            if d.cause_ent.length() > 0 && ad.cause_pks.length() > 0 {
              let b = get_binder(ent)
              let arr_slot = b.bind_text_array(
                "__sc_upfk_\{d.cause_ent}_\{fk_col}",
                ad.cause_pks,
              )
              let pref_q = @sql_compiler.quote_pg_ident(parent_ref_col)
              let cfk_q = @sql_compiler.quote_pg_ident(fk_col)
              let ctbl = @sql_compiler.quote_pg_ident(d.cause_ent)
              add_where(
                ent,
                "\{pref_q} = ANY(ARRAY(SELECT _c.\{cfk_q} FROM \{ctbl} AS _c WHERE _c.\"id\" = ANY(\{arr_slot}) AND _c.\{cfk_q} IS NOT NULL))",
              )
            } else {
              full_load_ents[ent] = true
            }
          _ => full_load_ents[ent] = true
        }
      }
    }
  }

  // `DEF-C47-02` / `DEF-C48-01` Mode D unified low-rank IVM host completeness pre-lock:
  // Any non-`full_load` entity `ent` driven by a write in this Mode D segment whose `G_tbl`
  // rank is strictly lower than `max_pre_ent` (the highest-rank entity acquiring any row lock
  // before `refresh_layer_ivm_in_tx`, including `full_load`, scoped `pks`/`extra_where`, and
  // all `active_decls` write targets) MUST have ALL of its affected host rows pre-locked in
  // `load_s0_snapshot_in_tx` AT `ent`'s `G_tbl` rank — regardless of whether `pks_by_ent[ent]`
  // or `extra_where_by_ent[ent]` is already non-empty (`c48_probe_2`), covering EVERY
  // `DerivedDef` on `ent` independently without `added_any` masking (`c49`), and covering
  // mutable `Registered` FK writes & births (`c48_probe_1`)!
  let scope_lock_ord : Map[String, Int32] = Map([])
  for pair in engine.plan.table_write_graph().entity_lock_order {
    scope_lock_ord[pair.0] = pair.1
  }
  fn scope_rank_gt(a : String, b : String) -> Bool {
    let oa = scope_lock_ord.get(a).unwrap_or(999999)
    let ob = scope_lock_ord.get(b).unwrap_or(999999)
    if oa != ob {
      oa > ob
    } else {
      a.lexical_compare(b) > 0
    }
  }

  let written_ents : Map[String, Bool] = Map([])
  let driven_sources : Map[String, Bool] = Map([])
  for ad in active_decls {
    let d = ad.decl
    written_ents[d.target_ent] = true
    driven_sources[d.target_ent] = true
    for wc, _ in d.w_cols {
      for dcr in engine.plan.derived_graph().closure_of(wc) {
        driven_sources[dcr.entity] = true
      }
    }
    for fc, _ in d.fact_init_cols {
      for dcr in engine.plan.derived_graph().closure_of(fc) {
        driven_sources[dcr.entity] = true
      }
    }
    if d.pure_born || d.key_or_born || d.deletes_row {
      for
        dcr in engine.plan
        .derived_graph()
        .closure_of(@ontology.ColRef::new(d.target_ent, "id")) {
        driven_sources[dcr.entity] = true
      }
    }
    if d.deletes_row {
      match engine.entity_map.get(d.target_ent) {
        Some(sp) =>
          for cdecl in sp.columns() {
            match cdecl.role {
              @ontology.ColumnRoleKind::Derived => ()
              _ =>
                for
                  dcr in engine.plan
                  .derived_graph()
                  .closure_of(@ontology.ColRef::new(d.target_ent, cdecl.name)) {
                  driven_sources[dcr.entity] = true
                }
            }
          }
        None => ()
      }
    }
  }

  let mut max_pre_ent : String? = None
  fn consider_pre_ent(ent : String) -> Unit {
    match max_pre_ent {
      None => max_pre_ent = Some(ent)
      Some(cur) => if scope_rank_gt(ent, cur) { max_pre_ent = Some(ent) }
    }
  }

  for ent in needed_ents {
    let acquires_pre_lock = full_load_ents.contains(ent) ||
      written_ents.contains(ent) ||
      pks_by_ent.get(ent).unwrap_or([]).length() > 0 ||
      extra_where_by_ent.get(ent).unwrap_or([]).length() > 0
    if acquires_pre_lock {
      consider_pre_ent(ent)
    }
  }
  for went, _ in written_ents {
    consider_pre_ent(went)
  }

  // Helper: collects all statically/index-boundable target host PKs assigned to `fk_col`
  // inside `stmt` across all branches; handles pure expressions (`Literal`/`Param`/`ArgField`)
  // AND previous-layer `CauseCol(cause_ent, cc)` via indexed PK subquery (`payment_s33` `s13`);
  // returns `false` if any assignment requires any other DB read, `AddDelta`, or non-Text value
  // (forcing safe `full_load` fallback).
  fn collect_static_fk_pks_from_stmt(
    stmt : @ontology.TransitionStmt,
    fk_col : String,
    ectx : EvalCtx,
    has_own_pk : Bool,
    host_ent : String,
    cause_ent : String,
    cause_pks : Array[String],
    ad_idx : Int32,
  ) -> Bool raise EngineError {
    match stmt {
      @ontology.TransitionStmt::Skip
      | @ontology.TransitionStmt::Refuse(..)
      | @ontology.TransitionStmt::Delete(_) => true
      @ontology.TransitionStmt::Patch(patches) => {
        for p in patches {
          if p.col() != fk_col {
            continue
          }
          match p.kind() {
            @ontology.FieldPatchKind::Set(expr~, ..) =>
              match expr {
                @ontology.Expr::CauseCol(entity=ce, col=cc) if ce == cause_ent &&
                  cause_ent.length() > 0 &&
                  cause_pks.length() > 0 &&
                  !written_ents.contains(ce) => {
                  let hb = get_binder(host_ent)
                  let arr_slot = hb.bind_text_array(
                    "__dh_ccol_\{ad_idx}_\{ce}_\{cc}",
                    cause_pks,
                  )
                  let ctbl = @sql_compiler.quote_pg_ident(ce)
                  let ccol_q = @sql_compiler.quote_pg_ident(cc)
                  add_where(
                    host_ent,
                    "\"id\" = ANY(ARRAY(SELECT _c.\{ccol_q} FROM \{ctbl} AS _c WHERE _c.\"id\" = ANY(\{arr_slot}) AND _c.\{ccol_q} IS NOT NULL))",
                  )
                }
                _ => {
                  if expr_has_db_read(expr) ||
                    (!has_own_pk && expr_uses_target_pk(expr)) {
                    return false
                  }
                  let v = eval_expr_checked(empty_view, expr, ectx)
                  match v {
                    @driver.SqlValue::Text(hid) => add_pk(host_ent, hid)
                    @driver.SqlValue::Null => ()
                    _ => return false
                  }
                }
              }
            @ontology.FieldPatchKind::AddDelta(..) => return false
            @ontology.FieldPatchKind::SetState(..) => ()
          }
        }
        true
      }
      @ontology.TransitionStmt::Branch(then_branch~, else_branch~, ..) =>
        collect_static_fk_pks_from_stmt(
          then_branch, fk_col, ectx, has_own_pk, host_ent, cause_ent, cause_pks,
          ad_idx,
        ) &&
        collect_static_fk_pks_from_stmt(
          else_branch, fk_col, ectx, has_own_pk, host_ent, cause_ent, cause_pks,
          ad_idx,
        )
      @ontology.TransitionStmt::KeyOrBornBranch(on_existing~, on_born~) =>
        collect_static_fk_pks_from_stmt(
          on_existing, fk_col, ectx, has_own_pk, host_ent, cause_ent, cause_pks,
          ad_idx,
        ) &&
        collect_static_fk_pks_from_stmt(
          on_born, fk_col, ectx, has_own_pk, host_ent, cause_ent, cause_pks, ad_idx,
        )
    }
  }

  match max_pre_ent {
    Some(hi_pre) =>
      for ent in needed_ents {
        if full_load_ents.contains(ent) {
          continue
        }
        if !scope_rank_gt(hi_pre, ent) {
          continue
        }
        // `ent` has strictly lower `G_tbl` rank than `hi_pre`: verify EVERY `DerivedDef`
        // targeting `ent` driven by this Mode D segment independently (zero bypass for
        // partially scoped `pks`/`extra_where`, zero `added_any` masking across defs!).
        let mut all_defs_covered = true
        for cr, ddef in engine.derived_defs {
          if cr.entity != ent {
            continue
          }
          match ddef {
            @ontology.DerivedDef::GroupAggregate(
              source_entity~,
              group_by_fks~,
              ..
            ) =>
              if driven_sources.contains(source_entity) {
                if group_by_fks.length() != 1 ||
                  group_by_fks[0].parent_ref_col != "id" ||
                  full_load_ents.contains(source_entity) ||
                  !written_ents.contains(source_entity) {
                  all_defs_covered = false
                  break
                }
                let fk_col = group_by_fks[0].child_fk_col
                let fk_cr = @ontology.ColRef::new(source_entity, fk_col)
                let mut has_existing_upd = false
                let mut def_ok = true
                for ad_i = 0; ad_i < active_decls.length(); ad_i = ad_i + 1 {
                  let ad = active_decls[ad_i]
                  if ad.decl.target_ent != source_entity {
                    continue
                  }
                  if !ad.decl.pure_born {
                    has_existing_upd = true
                  }
                  let writes_fk = ad.decl.w_cols.contains(fk_cr) ||
                    ad.decl.fact_init_cols.contains(fk_cr) ||
                    ad.decl.pure_born ||
                    ad.decl.key_or_born
                  if writes_fk {
                    let items : Array[Map[String, @driver.SqlValue]] = if ad.decl.is_batch {
                      input.batch_items.get(ad.decl.name).unwrap_or([])
                    } else {
                      match input.batch_items.get(ad.decl.name) {
                        Some(arr) =>
                          if arr.length() > 0 {
                            [arr[0]]
                          } else {
                            [Map([])]
                          }
                        None => [Map([])]
                      }
                    }
                    let cause_list : Array[String] = if ad.cause_pks.length() >
                      0 {
                      ad.cause_pks
                    } else {
                      [""]
                    }
                    for cpk in cause_list {
                      for item in items {
                        let base_ectx : EvalCtx = {
                          own_ent: ent,
                          own_pk: "",
                          cause_pk: cpk,
                          params: input.params,
                          array_params: input.array_params,
                          param_types,
                          arg_fields: item,
                          caller_id: input.caller_id,
                          now_ms: input.now_ms,
                        }
                        let (resolved_own_pk, has_own_pk) : (String, Bool) = match
                          ad.decl.match_spec {
                          @ontology.MatchSpec::MatchConst(const_pk~) =>
                            (const_pk, true)
                          @ontology.MatchSpec::MatchBorn(id_expr~)
                          | @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) =>
                            if !expr_has_row_or_db_dep(id_expr) {
                              match
                                sql_value_as_string(
                                  eval_expr_checked(
                                    empty_view, id_expr, base_ectx,
                                  ),
                                ) {
                                Some(pk) => (pk, true)
                                None => ("", false)
                              }
                            } else {
                              ("", false)
                            }
                          _ => ("", false)
                        }
                        let ectx : EvalCtx = {
                          ..base_ectx,
                          own_pk: resolved_own_pk,
                        }
                        if !collect_static_fk_pks_from_stmt(
                            ad.decl.body,
                            fk_col,
                            ectx,
                            has_own_pk,
                            ent,
                            ad.decl.cause_ent,
                            ad.cause_pks,
                            ad_i,
                          ) {
                          def_ok = false
                          break
                        }
                      }
                      if !def_ok {
                        break
                      }
                    }
                  }
                  if !def_ok {
                    break
                  }
                }
                if !def_ok {
                  all_defs_covered = false
                  break
                }
                if has_existing_upd {
                  let src_pks = pks_by_ent.get(source_entity).unwrap_or([])
                  let src_extras = extra_where_by_ent
                    .get(source_entity)
                    .unwrap_or([])
                  if src_pks.length() == 0 && src_extras.length() == 0 {
                    all_defs_covered = false
                    break
                  }
                  let stbl = @sql_compiler.quote_pg_ident(source_entity)
                  let cfk_q = @sql_compiler.quote_pg_ident(fk_col)
                  let hb = get_binder(ent)
                  if src_pks.length() > 0 {
                    let s_slot = hb.bind_text_array(
                      "__dh_pks_\{source_entity}_\{fk_col}",
                      src_pks,
                    )
                    add_where(
                      ent,
                      "\"id\" = ANY(ARRAY(SELECT _s.\{cfk_q} FROM \{stbl} AS _s WHERE _s.\"id\" = ANY(\{s_slot}) AND _s.\{cfk_q} IS NOT NULL))",
                    )
                  }
                  if src_extras.length() > 0 {
                    let src_params = match binder_by_ent.get(source_entity) {
                      Some(sb) => sb.params
                      None => []
                    }
                    let slot_offset = hb.start_slot + hb.params.length() - 2
                    for sp in src_params {
                      hb.params.push(sp)
                    }
                    for ew in src_extras {
                      let shifted = if slot_offset == 0 {
                        ew
                      } else {
                        let rbuf = StringBuilder()
                        let mut idx = 0
                        while idx < ew.length() {
                          if ew.code_unit_at(idx) == '$' {
                            let mut j = idx + 1
                            let mut num = 0
                            while j < ew.length() &&
                                  ew.code_unit_at(j) >= '0' &&
                                  ew.code_unit_at(j) <= '9' {
                              num = num * 10 +
                                (ew.code_unit_at(j).to_int() - '0'.to_int())
                              j = j + 1
                            }
                            if j > idx + 1 && num >= 2 {
                              rbuf.write_string("$\{num + slot_offset}")
                              idx = j
                            } else {
                              rbuf.write_char('$')
                              idx = idx + 1
                            }
                          } else {
                            rbuf.write_char(
                              Int32::unsafe_to_char(
                                ew.code_unit_at(idx).to_int(),
                              ),
                            )
                            idx = idx + 1
                          }
                        }
                        rbuf.to_string()
                      }
                      add_where(
                        ent,
                        "\"id\" = ANY(ARRAY(SELECT _s.\{cfk_q} FROM \{stbl} AS _s WHERE (\{shifted}) AND _s.\{cfk_q} IS NOT NULL))",
                      )
                    }
                  }
                }
              }
            @ontology.DerivedDef::KeyedProjection(
              source_entity~,
              extra_sources~,
              ..
            ) => {
              let mut hit = driven_sources.contains(source_entity)
              for es in extra_sources {
                if driven_sources.contains(es.source_entity) {
                  hit = true
                }
              }
              if hit {
                all_defs_covered = false
                break
              }
            }
            @ontology.DerivedDef::Extremum(source_entity~, ..) =>
              if driven_sources.contains(source_entity) &&
                !prelock_ext_scoped_ents.contains((ent, source_entity)) {
                all_defs_covered = false
                break
              }
            @ontology.DerivedDef::Lookup(target_entity~, ..) =>
              if driven_sources.contains(target_entity) &&
                !prelock_rev_lookup_scoped_ents.contains((ent, target_entity)) {
                all_defs_covered = false
                break
              }
            @ontology.DerivedDef::SameRowScalar(..) => ()
          }
        }
        if !all_defs_covered {
          full_load_ents[ent] = true
        }
      }
    None => ()
  }

  let scopes : Map[String, (String, Array[@driver.SqlValue])] = Map([])
  for ent in needed_ents {
    if full_load_ents.contains(ent) {
      continue
    }
    let pks = pks_by_ent.get(ent).unwrap_or([])
    pks.sort_by(String::lexical_compare)
    let extras = extra_where_by_ent.get(ent).unwrap_or([])
    let wbuf = StringBuilder()
    wbuf.write_string("\"id\" = ANY($1::text[])")
    for ew in extras {
      wbuf.write_string(" OR (\{ew})")
    }
    let params : Array[@driver.SqlValue] = [
      @driver.SqlValue::Text(encode_pg_text_array(pks)),
    ]
    match binder_by_ent.get(ent) {
      Some(b) =>
        for p in b.params {
          params.push(p)
        }
      None => ()
    }
    scopes[ent] = (wbuf.to_string(), params)
  }
  scopes
}

///|
/// Mechanical fail-closed static-vs-runtime lock footprint inclusion invariant (`D-03.4`):
/// Before Mode B or Mode D executes `load_s0_snapshot_in_tx`, verifies that every entity `E`
/// about to acquire a PostgreSQL `FOR NO KEY UPDATE` row lock satisfies EITHER:
///   (a) `E ∈ F_k` (static `CompiledLayerPlan.lock_footprint` used by `G_tbl` & SCC gates), OR
///   (b) `layer >= 1`, `E` is a read-only `cause_ent` of `active_decls`, AND `scopes[E]` is
///       strictly `WHERE "id" = ANY($1::text[])` with `params == [pks]` where every `pk` is in
///       `ad.cause_pks` (rows already exclusively locked by Layer `layer - 1`).
/// Any drift immediately fails closed with `EngineError::SafetyViolation("LOCK_FOOTPRINT_VIOLATION", ...)`.
fn verify_runtime_layer_lock_footprint(
  layer : Int32,
  lp_opt : @plan.CompiledLayerPlan?,
  active_decls : Array[ActiveLayerDecl],
  needed_ents : Array[String],
  scopes : Map[String, (String, Array[@driver.SqlValue])],
) -> Unit raise EngineError {
  if needed_ents.length() == 0 {
    return
  }
  let lp = match lp_opt {
    Some(p) => p
    None =>
      raise EngineError::SafetyViolation(
        kind="LOCK_FOOTPRINT_VIOLATION",
        detail="layer \{layer} missing CompiledLayerPlan for \{needed_ents.length()} needed entities",
      )
  }
  let static_fp : Map[String, Bool] = Map([])
  for e in lp.lock_footprint {
    static_fp[e] = true
  }
  let allowed_cause_pks : Map[String, Map[String, Bool]] = Map([])
  if layer >= 1 {
    for ad in active_decls {
      if ad.decl.cause_ent.length() > 0 {
        let pk_set = match allowed_cause_pks.get(ad.decl.cause_ent) {
          Some(m) => m
          None => {
            let m : Map[String, Bool] = Map([])
            allowed_cause_pks[ad.decl.cause_ent] = m
            m
          }
        }
        for cpk in ad.cause_pks {
          pk_set[cpk] = true
        }
      }
    }
  }
  for ent in needed_ents {
    if static_fp.contains(ent) {
      continue
    }
    if layer == 0 {
      raise EngineError::SafetyViolation(
        kind="LOCK_FOOTPRINT_VIOLATION",
        detail="layer 0 entity '\{ent}' is not in static lock_footprint F_0",
      )
    }
    let allowed_pks = match allowed_cause_pks.get(ent) {
      Some(m) => m
      None =>
        raise EngineError::SafetyViolation(
          kind="LOCK_FOOTPRINT_VIOLATION",
          detail="layer \{layer} entity '\{ent}' is neither in static lock_footprint F_\{layer} nor an active cause_ent",
        )
    }
    let (where_sql, params) = match scopes.get(ent) {
      Some(sc) => sc
      None =>
        raise EngineError::SafetyViolation(
          kind="LOCK_FOOTPRINT_VIOLATION",
          detail="layer \{layer} read-only cause_ent '\{ent}' (not in F_\{layer}) attempted full-table FOR NO KEY UPDATE",
        )
    }
    if where_sql != "\"id\" = ANY($1::text[])" || params.length() != 1 {
      raise EngineError::SafetyViolation(
        kind="LOCK_FOOTPRINT_VIOLATION",
        detail="layer \{layer} read-only cause_ent '\{ent}' (not in F_\{layer}) attempted non-cause_pks scope '\{where_sql}' (params=\{params.length()})",
      )
    }
    let pks = match params[0] {
      @driver.SqlValue::Text(arr_str) =>
        match decode_pg_text_array(arr_str) {
          Some(xs) => xs
          None =>
            raise EngineError::SafetyViolation(
              kind="LOCK_FOOTPRINT_VIOLATION",
              detail="layer \{layer} read-only cause_ent '\{ent}' has malformed PG text array parameter '\{arr_str}'",
            )
        }
      _ =>
        raise EngineError::SafetyViolation(
          kind="LOCK_FOOTPRINT_VIOLATION",
          detail="layer \{layer} read-only cause_ent '\{ent}' has non-Text array parameter",
        )
    }
    for pk in pks {
      if !allowed_pks.contains(pk) {
        raise EngineError::SafetyViolation(
          kind="LOCK_FOOTPRINT_VIOLATION",
          detail="layer \{layer} read-only cause_ent '\{ent}' attempted to lock pk '\{pk}' outside Layer \{layer - 1} cause_pks",
        )
      }
    }
  }
}

///|
/// Mechanical fail-closed static-vs-runtime lock footprint check for Mode C flat entity plans (`D-03.4`).
fn verify_runtime_mode_c_lock_footprint(
  layer : Int32,
  lp_opt : @plan.CompiledLayerPlan?,
  c_plans : Array[FlatEntityExecPlan],
  lock_ord : Map[String, Int32],
) -> Unit raise EngineError {
  if c_plans.length() == 0 {
    return
  }
  let lp = match lp_opt {
    Some(p) => p
    None =>
      raise EngineError::SafetyViolation(
        kind="LOCK_FOOTPRINT_VIOLATION",
        detail="layer \{layer} Mode C missing CompiledLayerPlan",
      )
  }
  let static_fp : Map[String, Bool] = Map([])
  for e in lp.lock_footprint {
    static_fp[e] = true
  }
  for ep in c_plans {
    let c_fp = flat_plan_lock_footprint(ep, lock_ord)
    for ent, _ in c_fp {
      if !static_fp.contains(ent) {
        raise EngineError::SafetyViolation(
          kind="LOCK_FOOTPRINT_VIOLATION",
          detail="layer \{layer} Mode C locked entity '\{ent}' not in static lock_footprint F_\{layer}",
        )
      }
    }
  }
}
