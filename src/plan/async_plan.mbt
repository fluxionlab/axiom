///|
fn is_secret_sensitivity(s : @ontology.FieldSensitivity) -> Bool {
  match s {
    @ontology.FieldSensitivity::Secret
    | @ontology.FieldSensitivity::SecretPersonal(..) => true
    @ontology.FieldSensitivity::Public
    | @ontology.FieldSensitivity::Personal(..) => false
  }
}

///|
fn is_timestamp_or_int64(ty : @ontology.ColumnValueType) -> Bool {
  match ty {
    @ontology.ColumnValueType::TimestampMs | @ontology.ColumnValueType::Int64 =>
      true
    @ontology.ColumnValueType::Text
    | @ontology.ColumnValueType::Bool
    | @ontology.ColumnValueType::Decimal(..)
    | @ontology.ColumnValueType::Bytes
    | @ontology.ColumnValueType::Json
    | @ontology.ColumnValueType::Vector(..)
    | @ontology.ColumnValueType::TextArray
    | @ontology.ColumnValueType::IntArray => false
  }
}

///|
fn is_text_col_type(ty : @ontology.ColumnValueType) -> Bool {
  match ty {
    @ontology.ColumnValueType::Text => true
    @ontology.ColumnValueType::Int64
    | @ontology.ColumnValueType::Bool
    | @ontology.ColumnValueType::Decimal(..)
    | @ontology.ColumnValueType::Bytes
    | @ontology.ColumnValueType::TimestampMs
    | @ontology.ColumnValueType::Json
    | @ontology.ColumnValueType::Vector(..)
    | @ontology.ColumnValueType::TextArray
    | @ontology.ColumnValueType::IntArray => false
  }
}

///|
fn is_registered_role(role : @ontology.ColumnRoleKind) -> Bool {
  match role {
    @ontology.ColumnRoleKind::Registered => true
    @ontology.ColumnRoleKind::Fact
    | @ontology.ColumnRoleKind::ImmutableRef(..)
    | @ontology.ColumnRoleKind::Derived
    | @ontology.ColumnRoleKind::State(..) => false
  }
}

///|
fn entity_has_declared_state(
  ctx : CompileCtx,
  entity : String,
  state : String,
) -> Bool {
  match ctx.entity_states.get(entity) {
    Some(st_map) => st_map.contains(state)
    None => false
  }
}

///|
/// Exhaustively validates `OutboxDecl.trigger_pred` / `ExternalProcessDecl.trigger_pred` (`F-08`, `D-07.3`):
/// allows only pure same-entity scalar non-Secret host row expressions (`TargetCol` on `host_entity`,
/// `TargetPk`, literals, `Unary`/`Binary`/`IfElse`/`RoundDiv`/`StartsWith`); rejects cross-entity `TargetCol`,
/// `EntityCol`, `JoinCol`, `Param`, `ArgField`, `CauseCol`, `CausePk`, `CallerId`, `NowMs`, `TargetVersion`,
/// `VisibleOr`, `JsonObject`, `InParam`, `NotInParam`, `Secret`/`SecretPersonal` columns, non-scalar column types,
/// and `Personal` columns when `subject_id_col` is absent.
fn validate_async_trigger_pred_expr(
  ctx : CompileCtx,
  host_entity : String,
  is_ep : Bool,
  port_name : String,
  expr : @ontology.Expr,
  has_subject_id_col : Bool,
) -> Unit raise PlanError {
  let ctx_label = if is_ep {
    "external_process_trigger_pred:\{port_name}"
  } else {
    "outbox_trigger_pred:\{port_name}"
  }
  fn fail_spec(reason : String) -> Unit raise PlanError {
    if is_ep {
      raise PlanError::InvalidExternalProcessSpec(process=port_name, reason~)
    } else {
      raise PlanError::InvalidOutboxSpec(outbox=port_name, reason~)
    }
  }
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::TargetPk => ()
    @ontology.Expr::TargetCol(entity~, col~) => {
      if entity != host_entity {
        fail_spec(
          "trigger_pred TargetCol entity '\{entity}' does not match host entity '\{host_entity}'",
        )
      }
      if col != "id" {
        match ctx.columns.get(@ontology.ColRef::new(entity, col)) {
          None =>
            raise PlanError::UnknownColumn(entity~, col~, context=ctx_label)
          Some(cdecl) => {
            if is_secret_sensitivity(cdecl.sensitivity) {
              raise PlanError::SecretColumnProjectionForbidden(
                context=ctx_label,
                entity~,
                col~,
              )
            }
            if !is_partial_unique_scalar_col_type(cdecl.value_type) {
              fail_spec(
                "trigger_pred column '\{entity}.\{col}' must have a scalar column type",
              )
            }
            match cdecl.sensitivity {
              @ontology.FieldSensitivity::Personal(..) =>
                if !has_subject_id_col {
                  fail_spec(
                    "trigger_pred referencing Personal column '\{col}' must declare subject_id_col for subject erasure",
                  )
                }
              @ontology.FieldSensitivity::Public
              | @ontology.FieldSensitivity::Secret
              | @ontology.FieldSensitivity::SecretPersonal(..) => ()
            }
          }
        }
      }
    }
    @ontology.Expr::TargetVersion =>
      fail_spec("trigger_pred cannot reference TargetVersion")
    @ontology.Expr::EntityCol(entity~, col~, ..) =>
      fail_spec("trigger_pred cannot reference EntityCol '\{entity}.\{col}'")
    @ontology.Expr::JoinCol(join_alias~, col~) =>
      fail_spec("trigger_pred cannot reference JoinCol '\{join_alias}.\{col}'")
    @ontology.Expr::Param(p) =>
      fail_spec("trigger_pred cannot reference Param '\{p}'")
    @ontology.Expr::ArgField(f) =>
      fail_spec("trigger_pred cannot reference ArgField '\{f}'")
    @ontology.Expr::CauseCol(entity~, col~) =>
      fail_spec("trigger_pred cannot reference CauseCol '\{entity}.\{col}'")
    @ontology.Expr::CausePk =>
      fail_spec("trigger_pred cannot reference CausePk")
    @ontology.Expr::CallerId =>
      fail_spec("trigger_pred cannot reference CallerId")
    @ontology.Expr::NowMs => fail_spec("trigger_pred cannot reference NowMs")
    @ontology.Expr::VisibleOr(..) =>
      fail_spec("trigger_pred cannot reference VisibleOr")
    @ontology.Expr::JsonObject(..) =>
      fail_spec("trigger_pred cannot reference JsonObject")
    @ontology.Expr::InParam(param~, ..) =>
      fail_spec("trigger_pred cannot reference InParam '\{param}'")
    @ontology.Expr::NotInParam(param~, ..) =>
      fail_spec("trigger_pred cannot reference NotInParam '\{param}'")
    @ontology.Expr::RoundDiv(lhs~, rhs~, out_scale~, ..) => {
      if out_scale < 0 || out_scale > 18 {
        fail_spec("trigger_pred RoundDiv out_scale must be in [0, 18]")
      }
      validate_async_trigger_pred_expr(
        ctx, host_entity, is_ep, port_name, lhs, has_subject_id_col,
      )
      validate_async_trigger_pred_expr(
        ctx, host_entity, is_ep, port_name, rhs, has_subject_id_col,
      )
    }
    @ontology.Expr::StartsWith(expr=s_expr, prefix~) => {
      validate_async_trigger_pred_expr(
        ctx, host_entity, is_ep, port_name, s_expr, has_subject_id_col,
      )
      validate_async_trigger_pred_expr(
        ctx, host_entity, is_ep, port_name, prefix, has_subject_id_col,
      )
      match check_starts_with_types(ctx, s_expr, prefix, Map([]), Map([])) {
        Some(reason) => fail_spec(reason)
        None => ()
      }
    }
    @ontology.Expr::Unary(_, inner) =>
      validate_async_trigger_pred_expr(
        ctx, host_entity, is_ep, port_name, inner, has_subject_id_col,
      )
    @ontology.Expr::Binary(_, lhs, rhs) => {
      validate_async_trigger_pred_expr(
        ctx, host_entity, is_ep, port_name, lhs, has_subject_id_col,
      )
      validate_async_trigger_pred_expr(
        ctx, host_entity, is_ep, port_name, rhs, has_subject_id_col,
      )
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      validate_async_trigger_pred_expr(
        ctx, host_entity, is_ep, port_name, cond, has_subject_id_col,
      )
      validate_async_trigger_pred_expr(
        ctx, host_entity, is_ep, port_name, then_expr, has_subject_id_col,
      )
      validate_async_trigger_pred_expr(
        ctx, host_entity, is_ep, port_name, else_expr, has_subject_id_col,
      )
    }
  }
}

///|
/// Validates all declarative transactional `OutboxDecl` specifications at compile time:
/// - Unique non-empty outbox names and non-empty topics
/// - Known `source_entity` and at least one trigger (`trigger_on_born`, `trigger_state`, or `trigger_pred`)
/// - Declared `trigger_state` exists on `source_entity`'s state column
/// - `trigger_interactions` (if non-empty) reference declared interaction names
/// - `declassified_cols` belong to `source_entity`, exist, and NEVER reference `Secret`/`SecretPersonal`
/// - `trigger_pred` (if present) is a pure host-row scalar non-Secret expression
/// - `payload_cols`, `dedup_key_cols`, and `subject_id_col` exist on `source_entity`
///   and NEVER reference `FieldSensitivity::Secret`/`SecretPersonal` columns
/// - Valid retry/backoff bounds (`max_attempts >= 1`, `0 <= base_backoff_ms <= max_backoff_ms`)
fn validate_outboxes(
  ctx : CompileCtx,
  outboxes : Array[@ontology.OutboxDecl],
  all_policies : Array[@ontology.PolicySpec],
  known_interactions : Map[String, Bool],
) -> Array[CompiledOutboxPlan] raise PlanError {
  let seen_names : Map[String, Bool] = Map([])
  let compiled : Array[CompiledOutboxPlan] = []
  for ob in outboxes {
    if ob.name.length() == 0 {
      raise PlanError::InvalidOutboxSpec(
        outbox=ob.name,
        reason="outbox name must not be empty",
      )
    }
    if seen_names.contains(ob.name) {
      raise PlanError::DuplicateOutboxDeclaration(outbox=ob.name)
    }
    seen_names[ob.name] = true
    if ob.topic.length() == 0 {
      raise PlanError::InvalidOutboxSpec(
        outbox=ob.name,
        reason="outbox topic must not be empty",
      )
    }
    if !ctx.entities.contains(ob.source_entity) {
      raise PlanError::UnknownEntity(
        entity=ob.source_entity,
        context="outbox:\{ob.name}",
      )
    }
    if !ob.trigger_on_born &&
      ob.trigger_state is None &&
      ob.trigger_pred is None {
      raise PlanError::InvalidOutboxSpec(
        outbox=ob.name,
        reason="outbox must specify trigger_on_born=true, a trigger_state, or a trigger_pred",
      )
    }
    for iname in ob.trigger_interactions {
      if iname.length() == 0 {
        raise PlanError::InvalidOutboxSpec(
          outbox=ob.name,
          reason="trigger_interactions must not contain an empty interaction name",
        )
      }
      if !known_interactions.contains(iname) {
        raise PlanError::InvalidOutboxSpec(
          outbox=ob.name,
          reason="unknown trigger_interaction '\{iname}'",
        )
      }
    }
    let bound_state_col : String? = match ob.trigger_state {
      Some(st) => {
        if st.length() == 0 {
          raise PlanError::InvalidOutboxSpec(
            outbox=ob.name,
            reason="trigger_state must not be empty",
          )
        }
        if !entity_has_declared_state(ctx, ob.source_entity, st) {
          raise PlanError::InvalidOutboxSpec(
            outbox=ob.name,
            reason="unknown trigger_state '\{st}' on entity '\{ob.source_entity}'",
          )
        }
        ctx.state_col_by_state.get((ob.source_entity, st))
      }
      None => None
    }
    if ob.max_attempts < 1 {
      raise PlanError::InvalidOutboxSpec(
        outbox=ob.name,
        reason="max_attempts must be >= 1",
      )
    }
    if ob.base_backoff_ms < 0L {
      raise PlanError::InvalidOutboxSpec(
        outbox=ob.name,
        reason="base_backoff_ms must be >= 0",
      )
    }
    if ob.max_backoff_ms < ob.base_backoff_ms {
      raise PlanError::InvalidOutboxSpec(
        outbox=ob.name,
        reason="max_backoff_ms must be >= base_backoff_ms",
      )
    }

    // `F-08` (`D-07.3`): Validate `declassified_cols` (belong to source_entity, exist, strictly forbid Secret/SecretPersonal)
    let declass_set : Map[String, Bool] = Map([])
    for dcr in ob.declassified_cols {
      if dcr.entity != ob.source_entity {
        raise PlanError::InvalidOutboxSpec(
          outbox=ob.name,
          reason="declassified column '\{dcr.entity}.\{dcr.col}' does not belong to source_entity '\{ob.source_entity}'",
        )
      }
      if dcr.col == "id" {
        declass_set["id"] = true
      } else {
        match ctx.columns.get(dcr) {
          None =>
            raise PlanError::UnknownColumn(
              entity=ob.source_entity,
              col=dcr.col,
              context="outbox_declassified:\{ob.name}",
            )
          Some(cdecl) => {
            if is_secret_sensitivity(cdecl.sensitivity) {
              raise PlanError::SecretColumnProjectionForbidden(
                context="outbox_declassified:\{ob.name}",
                entity=ob.source_entity,
                col=dcr.col,
              )
            }
            declass_set[dcr.col] = true
          }
        }
      }
    }

    // Validate `trigger_pred` (pure host-row scalar non-Secret expression)
    match ob.trigger_pred {
      Some(pred) =>
        validate_async_trigger_pred_expr(
          ctx,
          ob.source_entity,
          false,
          ob.name,
          pred,
          ob.subject_id_col is Some(_),
        )
      None => ()
    }

    // Validate payload_cols: entity ownership, column existence, strict Secret prohibition,
    // policy visibility (`O4`, respecting `declassified_cols`), and Personal column erasure subject attribution.
    let (src_count_only, src_vis) = compute_entity_visible_cols(
      all_policies,
      ob.source_entity,
    )
    for pcol in ob.payload_cols {
      if is_secret_sensitivity(pcol.sensitivity()) {
        raise PlanError::SecretColumnProjectionForbidden(
          context="outbox_payload:\{ob.name}",
          entity=pcol.entity(),
          col=pcol.col(),
        )
      }
      if pcol.entity() != ob.source_entity {
        raise PlanError::InvalidOutboxSpec(
          outbox=ob.name,
          reason="payload column '\{pcol.entity()}.\{pcol.col()}' does not belong to source_entity '\{ob.source_entity}'",
        )
      }
      let is_declass = declass_set.contains(pcol.col())
      if src_count_only && !is_declass {
        raise PlanError::OutboxColumnNotVisible(
          outbox=ob.name,
          entity=ob.source_entity,
          col=pcol.col(),
        )
      }
      if pcol.col() != "id" {
        let cr = @ontology.ColRef::new(ob.source_entity, pcol.col())
        match ctx.columns.get(cr) {
          None =>
            raise PlanError::UnknownColumn(
              entity=ob.source_entity,
              col=pcol.col(),
              context="outbox_payload:\{ob.name}",
            )
          Some(cdecl) => {
            if is_secret_sensitivity(cdecl.sensitivity) {
              raise PlanError::SecretColumnProjectionForbidden(
                context="outbox_payload:\{ob.name}",
                entity=ob.source_entity,
                col=pcol.col(),
              )
            }
            if !is_declass {
              match src_vis {
                Some(allowed) =>
                  if !allowed.contains(pcol.col()) {
                    raise PlanError::OutboxColumnNotVisible(
                      outbox=ob.name,
                      entity=ob.source_entity,
                      col=pcol.col(),
                    )
                  }
                None => ()
              }
            }
            match cdecl.sensitivity {
              @ontology.FieldSensitivity::Personal(..) =>
                if ob.subject_id_col is None {
                  raise PlanError::InvalidOutboxSpec(
                    outbox=ob.name,
                    reason="outbox projecting Personal column '\{pcol.col()}' must declare subject_id_col for subject erasure (O4)",
                  )
                }
              @ontology.FieldSensitivity::Public
              | @ontology.FieldSensitivity::Secret
              | @ontology.FieldSensitivity::SecretPersonal(..) => ()
            }
          }
        }
      }
    }

    // Validate dedup_key_cols: column existence, strict Secret prohibition, & policy visibility (`O4`, respecting `declassified_cols`)
    for dk in ob.dedup_key_cols {
      let is_declass = declass_set.contains(dk)
      if src_count_only && !is_declass {
        raise PlanError::OutboxColumnNotVisible(
          outbox=ob.name,
          entity=ob.source_entity,
          col=dk,
        )
      }
      if dk != "id" {
        let cr = @ontology.ColRef::new(ob.source_entity, dk)
        match ctx.columns.get(cr) {
          None =>
            raise PlanError::UnknownColumn(
              entity=ob.source_entity,
              col=dk,
              context="outbox_dedup:\{ob.name}",
            )
          Some(cdecl) => {
            if is_secret_sensitivity(cdecl.sensitivity) {
              raise PlanError::SecretColumnProjectionForbidden(
                context="outbox_dedup:\{ob.name}",
                entity=ob.source_entity,
                col=dk,
              )
            }
            if !is_declass {
              match src_vis {
                Some(allowed) =>
                  if !allowed.contains(dk) {
                    raise PlanError::OutboxColumnNotVisible(
                      outbox=ob.name,
                      entity=ob.source_entity,
                      col=dk,
                    )
                  }
                None => ()
              }
            }
          }
        }
      }
    }

    // Validate subject_id_col: existence, Text type, strict Secret prohibition, & policy visibility (`C-03`, respecting `declassified_cols`)
    match ob.subject_id_col {
      Some(scol) => {
        let is_declass = declass_set.contains(scol)
        if src_count_only && !is_declass {
          raise PlanError::OutboxColumnNotVisible(
            outbox=ob.name,
            entity=ob.source_entity,
            col=scol,
          )
        }
        if scol != "id" {
          let cr = @ontology.ColRef::new(ob.source_entity, scol)
          match ctx.columns.get(cr) {
            None =>
              raise PlanError::UnknownColumn(
                entity=ob.source_entity,
                col=scol,
                context="outbox_subject:\{ob.name}",
              )
            Some(cdecl) => {
              if is_secret_sensitivity(cdecl.sensitivity) {
                raise PlanError::SecretColumnProjectionForbidden(
                  context="outbox_subject:\{ob.name}",
                  entity=ob.source_entity,
                  col=scol,
                )
              }
              if !is_declass {
                match src_vis {
                  Some(allowed) =>
                    if !allowed.contains(scol) {
                      raise PlanError::OutboxColumnNotVisible(
                        outbox=ob.name,
                        entity=ob.source_entity,
                        col=scol,
                      )
                    }
                  None => ()
                }
              }
              if !is_text_col_type(cdecl.value_type) {
                raise PlanError::InvalidOutboxSpec(
                  outbox=ob.name,
                  reason="subject_id_col '\{scol}' must have Text column type",
                )
              }
            }
          }
        }
      }
      None => ()
    }
    compiled.push({
      name: ob.name,
      source_entity: ob.source_entity,
      state_col: bound_state_col,
    })
  }
  compiled
}

///|
/// Exhaustively validates that an `@ontology.Expr` used inside a timer target action/interaction
/// never references undeclared `Expr::Param`, `Expr::CallerId`, or bare `Expr::ArgField` without `param_expr`
/// (`DEF-C33-03`, zero wildcards).
fn validate_timer_expr_refs(
  timer_name : String,
  expr : @ontology.Expr,
  allowed_params : Map[String, Bool],
  allow_arg_field : Bool,
) -> Unit raise PlanError {
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::TargetCol(..)
    | @ontology.Expr::CauseCol(..)
    | @ontology.Expr::JoinCol(..)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::TargetVersion
    | @ontology.Expr::CausePk
    | @ontology.Expr::NowMs => ()
    @ontology.Expr::Param(p) =>
      if !allowed_params.contains(p) {
        raise PlanError::InvalidTimerSpec(
          timer=timer_name,
          reason="timer target references undeclared parameter '\{p}'",
        )
      }
    @ontology.Expr::CallerId =>
      raise PlanError::InvalidTimerSpec(
        timer=timer_name,
        reason="timer target cannot reference Expr::CallerId (system-driven execution has no caller)",
      )
    @ontology.Expr::ArgField(f) =>
      if !allow_arg_field {
        raise PlanError::InvalidTimerSpec(
          timer=timer_name,
          reason="timer target references Expr::ArgField('\{f}') without a bound param_expr",
        )
      }
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      validate_timer_expr_refs(
        timer_name, row_id_expr, allowed_params, allow_arg_field,
      )
    @ontology.Expr::Unary(_, inner) =>
      validate_timer_expr_refs(
        timer_name, inner, allowed_params, allow_arg_field,
      )
    @ontology.Expr::Binary(_, lhs, rhs) => {
      validate_timer_expr_refs(timer_name, lhs, allowed_params, allow_arg_field)
      validate_timer_expr_refs(timer_name, rhs, allowed_params, allow_arg_field)
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      validate_timer_expr_refs(
        timer_name, cond, allowed_params, allow_arg_field,
      )
      validate_timer_expr_refs(
        timer_name, then_expr, allowed_params, allow_arg_field,
      )
      validate_timer_expr_refs(
        timer_name, else_expr, allowed_params, allow_arg_field,
      )
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      validate_timer_expr_refs(
        timer_name, col_expr, allowed_params, allow_arg_field,
      )
      validate_timer_expr_refs(
        timer_name, fallback, allowed_params, allow_arg_field,
      )
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
      validate_timer_expr_refs(timer_name, lhs, allowed_params, allow_arg_field)
      validate_timer_expr_refs(timer_name, rhs, allowed_params, allow_arg_field)
    }
    @ontology.Expr::JsonObject(fields~) =>
      for kv in fields {
        validate_timer_expr_refs(
          timer_name,
          kv.1,
          allowed_params,
          allow_arg_field,
        )
      }
    @ontology.Expr::InParam(param~, ..)
    | @ontology.Expr::NotInParam(param~, ..) =>
      raise PlanError::InvalidTimerSpec(
        timer=timer_name,
        reason="timer target cannot reference array parameter '\{param}'",
      )
    @ontology.Expr::StartsWith(expr~, prefix~) => {
      validate_timer_expr_refs(
        timer_name, expr, allowed_params, allow_arg_field,
      )
      validate_timer_expr_refs(
        timer_name, prefix, allowed_params, allow_arg_field,
      )
    }
  }
}

///|
/// Exhaustively validates all expressions inside a timer target `TransitionStmt` (`DEF-C33-03`, zero wildcards).
fn validate_timer_stmt_refs(
  timer_name : String,
  stmt : @ontology.TransitionStmt,
  allowed_params : Map[String, Bool],
  allow_arg_field : Bool,
) -> Unit raise PlanError {
  match stmt {
    @ontology.TransitionStmt::Skip
    | @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::Delete(_) => ()
    @ontology.TransitionStmt::Patch(patches) =>
      for p in patches {
        match p.kind() {
          @ontology.FieldPatchKind::Set(expr~, ..) =>
            validate_timer_expr_refs(
              timer_name, expr, allowed_params, allow_arg_field,
            )
          @ontology.FieldPatchKind::AddDelta(delta~) =>
            validate_timer_expr_refs(
              timer_name, delta, allowed_params, allow_arg_field,
            )
          @ontology.FieldPatchKind::SetState(..) => ()
        }
      }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
      validate_timer_expr_refs(
        timer_name, cond, allowed_params, allow_arg_field,
      )
      validate_timer_stmt_refs(
        timer_name, then_branch, allowed_params, allow_arg_field,
      )
      validate_timer_stmt_refs(
        timer_name, else_branch, allowed_params, allow_arg_field,
      )
    }
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) => {
      validate_timer_stmt_refs(
        timer_name, on_born, allowed_params, allow_arg_field,
      )
      validate_timer_stmt_refs(
        timer_name, on_existing, allowed_params, allow_arg_field,
      )
    }
  }
}

///|
/// Shared Fail-Closed validator for BOTH `target_action` and `target_interaction` timer bindings (`DEF-C33-03`):
/// - Host ownership (`target_ent` + `owner_id`)
/// - Non-batch single-host PK matching (`MatchByColEq(target_col="id", scalar=ParamScalar(host_id_param))`)
/// - Exhaustive parameter / `CallerId` / `ArgField` safety across body, extra_filter, param_expr, and order.
fn validate_timer_bound_action(
  tm : @ontology.TimerDecl,
  host_ent : @ontology.EntitySpec,
  act : @ontology.ActionDecl,
  allowed_params : Map[String, Bool],
) -> Unit raise PlanError {
  if act.target_ent() != tm.host_entity {
    raise PlanError::TargetOwnershipViolation(
      decl="timer:\{tm.name}",
      expected_entity=tm.host_entity,
      actual_entity=act.target_ent(),
    )
  }
  if act.owner_id() != host_ent.owner_id() {
    raise PlanError::OwnerMismatch(
      entity=tm.host_entity,
      expected_owner_id=host_ent.owner_id(),
      actual_owner_id=act.owner_id(),
    )
  }
  if act.is_batch() {
    raise PlanError::InvalidTimerSpec(
      timer=tm.name,
      reason="timer target action '\{act.name()}' must not be a batch action",
    )
  }
  match act.match_spec() {
    @ontology.MatchSpec::MatchBorn(..)
    | @ontology.MatchSpec::MatchKeyOrBorn(..) =>
      raise PlanError::InvalidTimerSpec(
        timer=tm.name,
        reason="timer target action '\{act.name()}' must target an existing host row, not MatchBorn/MatchKeyOrBorn",
      )
    @ontology.MatchSpec::MatchByColEq(target_col~, scalar~, extra_filter~) => {
      if target_col != "id" ||
        scalar != @ontology.ScalarRef::ParamScalar(tm.host_id_param) {
        raise PlanError::InvalidTimerSpec(
          timer=tm.name,
          reason="timer target action '\{act.name()}' MatchByColEq must match id = ParamScalar('\{tm.host_id_param}')",
        )
      }
      match extra_filter {
        Some(ef) => validate_timer_expr_refs(tm.name, ef, allowed_params, false)
        None => ()
      }
    }
    @ontology.MatchSpec::MatchSelf
    | @ontology.MatchSpec::MatchConst(..)
    | @ontology.MatchSpec::MatchUpFk(..) =>
      raise PlanError::InvalidTimerSpec(
        timer=tm.name,
        reason="timer target action '\{act.name()}' must use MatchByColEq(target_col=\"id\", scalar=ParamScalar('\{tm.host_id_param}'))",
      )
  }
  match act.param_expr() {
    Some(pe) => validate_timer_expr_refs(tm.name, pe, allowed_params, false)
    None => ()
  }
  match act.order() {
    Some(@ontology.OrderSpec::ArgOrder(expr~)) =>
      validate_timer_expr_refs(
        tm.name,
        expr,
        allowed_params,
        act.param_expr() is Some(_),
      )
    Some(@ontology.OrderSpec::ConstOrder(_))
    | Some(@ontology.OrderSpec::TargetColOrder(..))
    | Some(@ontology.OrderSpec::CauseColOrder(..))
    | None => ()
  }
  validate_timer_stmt_refs(
    tm.name,
    act.body(),
    allowed_params,
    act.param_expr() is Some(_),
  )
}

///|
/// Normalized target resolution for a validated `TimerDecl`.
priv struct ValidatedTimerTarget {
  timer_name : String
  /// Some((synthetic_inter_decl, normalized_action)) when bound via `target_action`,
  /// or None when referencing an existing named `InteractionDecl`.
  synthetic : (@ontology.InteractionDecl, NormDecl)?
  /// Existing interaction index in `ctx.all_interactions` when `synthetic is None`.
  existing_inter_idx : Int32?
}

///|
/// Validates all `TimerDecl` specifications at compile time:
/// - Unique non-empty timer names and unique `(host_entity, due_at_col)` pairs
/// - No column name collision with synthesized `"_timer_gen_<name>"`
/// - Known `host_entity`, nullable `Registered` `TimestampMs`/`Int64` `due_at_col` (non-Secret)
/// - Valid `active_states` on `host_entity`
/// - Schedule validation (`DelayFromSource`, `CalendarDayCutover` with `@calendar.is_valid_zone`)
/// - Target transition/interaction ownership on `host_entity` and parameter type compatibility
fn validate_timers(
  ctx : CompileCtx,
  timers : Array[@ontology.TimerDecl],
  shared_tag_registry : Map[Int32, (String?, String?)],
) -> (Array[ValidatedTimerTarget], Array[CompiledTimerPlan]) raise PlanError {
  let seen_names : Map[String, Bool] = Map([])
  let seen_due_cols : Map[(String, String), String] = Map([])
  let targets : Array[ValidatedTimerTarget] = []
  let compiled : Array[CompiledTimerPlan] = []

  for t_idx = 0; t_idx < timers.length(); t_idx = t_idx + 1 {
    let tm = timers[t_idx]
    if tm.name.length() == 0 {
      raise PlanError::InvalidTimerSpec(
        timer=tm.name,
        reason="timer name must not be empty",
      )
    }
    if seen_names.contains(tm.name) {
      raise PlanError::DuplicateTimerDeclaration(timer=tm.name)
    }
    seen_names[tm.name] = true

    let host_ent = match ctx.entities.get(tm.host_entity) {
      Some(e) => e
      None =>
        raise PlanError::UnknownEntity(
          entity=tm.host_entity,
          context="timer:\{tm.name}",
        )
    }

    // Reject collision between synthesized `_timer_gen_<name>` and any user column
    let gen_col = "_timer_gen_\{tm.name}"
    if ctx.columns.contains(@ontology.ColRef::new(tm.host_entity, gen_col)) {
      raise PlanError::InvalidTimerSpec(
        timer=tm.name,
        reason="synthesized fence column '\{gen_col}' collides with declared column on '\{tm.host_entity}'",
      )
    }

    // Reject two timers sharing the same `due_at_col` on the same host entity
    match seen_due_cols.get((tm.host_entity, tm.due_at_col)) {
      Some(prev_timer) =>
        raise PlanError::InvalidTimerSpec(
          timer=tm.name,
          reason="due_at_col '\{tm.due_at_col}' on '\{tm.host_entity}' is already owned by timer '\{prev_timer}'",
        )
      None => seen_due_cols[(tm.host_entity, tm.due_at_col)] = tm.name
    }

    // Validate `due_at_col`: exists, Registered, nullable=true, TimestampMs|Int64, non-Secret
    let due_cr = @ontology.ColRef::new(tm.host_entity, tm.due_at_col)
    match ctx.columns.get(due_cr) {
      None =>
        raise PlanError::UnknownColumn(
          entity=tm.host_entity,
          col=tm.due_at_col,
          context="timer_due_at:\{tm.name}",
        )
      Some(cdecl) => {
        if is_secret_sensitivity(cdecl.sensitivity) {
          raise PlanError::SecretColumnProjectionForbidden(
            context="timer_due_at:\{tm.name}",
            entity=tm.host_entity,
            col=tm.due_at_col,
          )
        }
        if !is_timestamp_or_int64(cdecl.value_type) {
          raise PlanError::InvalidTimerSpec(
            timer=tm.name,
            reason="due_at_col '\{tm.due_at_col}' must have TimestampMs or Int64 type",
          )
        }
        if !is_registered_role(cdecl.role) {
          raise PlanError::InvalidTimerSpec(
            timer=tm.name,
            reason="due_at_col '\{tm.due_at_col}' must be a RegisteredRole column",
          )
        }
        if !cdecl.nullable {
          raise PlanError::InvalidTimerSpec(
            timer=tm.name,
            reason="due_at_col '\{tm.due_at_col}' must be nullable so disarming clears it to NULL",
          )
        }
      }
    }

    // Validate `active_states` and bind to a single `StateRole` column (`R4-BLK-02`)
    let mut bound_state_col : String? = None
    for st in tm.active_states {
      if !entity_has_declared_state(ctx, tm.host_entity, st) {
        raise PlanError::InvalidTimerSpec(
          timer=tm.name,
          reason="unknown active_state '\{st}' on entity '\{tm.host_entity}'",
        )
      }
      match ctx.state_col_by_state.get((tm.host_entity, st)) {
        Some(sc) =>
          match bound_state_col {
            None => bound_state_col = Some(sc)
            Some(prev_sc) =>
              if prev_sc != sc {
                raise PlanError::InvalidTimerSpec(
                  timer=tm.name,
                  reason="active_states must belong to a single StateRole column on entity '\{tm.host_entity}' (found both '\{prev_sc}' and '\{sc}')",
                )
              }
          }
        None => ()
      }
    }

    // Validate top-level optional `timezone` if specified
    match tm.timezone {
      Some(tz) =>
        if !@calendar.is_valid_zone(tz) {
          raise PlanError::InvalidTimerTimezone(timer=tm.name, timezone=tz)
        }
      None => ()
    }

    // Validate optional causal root correlation (`D-08.2`)
    match tm.causal_root_entity {
      Some(re) =>
        if re.length() == 0 || !ctx.entities.contains(re) {
          raise PlanError::UnknownEntity(
            entity=re,
            context="timer_causal_root:\{tm.name}",
          )
        }
      None => ()
    }
    match tm.causal_root_col {
      Some(rcol) =>
        if rcol.length() == 0 {
          raise PlanError::InvalidTimerSpec(
            timer=tm.name,
            reason="causal_root_col must not be empty",
          )
        } else if rcol != "id" {
          let rcr = @ontology.ColRef::new(tm.host_entity, rcol)
          match ctx.columns.get(rcr) {
            None =>
              raise PlanError::UnknownColumn(
                entity=tm.host_entity,
                col=rcol,
                context="timer_causal_root:\{tm.name}",
              )
            Some(cdecl) => {
              if is_secret_sensitivity(cdecl.sensitivity) {
                raise PlanError::SecretColumnProjectionForbidden(
                  context="timer_causal_root:\{tm.name}",
                  entity=tm.host_entity,
                  col=rcol,
                )
              }
              if !is_text_col_type(cdecl.value_type) {
                raise PlanError::InvalidTimerSpec(
                  timer=tm.name,
                  reason="causal_root_col '\{rcol}' must have Text column type",
                )
              }
            }
          }
        }
      None => ()
    }

    // Exhaustively validate `TimerSchedule` (zero wildcard arms)
    match tm.schedule {
      @ontology.TimerSchedule::DirectDueCol => ()
      @ontology.TimerSchedule::DelayFromSource(source_ts_col~, delay_ms~) => {
        if delay_ms < 0L {
          raise PlanError::InvalidTimerSpec(
            timer=tm.name,
            reason="delay_ms must be >= 0",
          )
        }
        let src_cr = @ontology.ColRef::new(tm.host_entity, source_ts_col)
        match ctx.columns.get(src_cr) {
          None =>
            raise PlanError::UnknownColumn(
              entity=tm.host_entity,
              col=source_ts_col,
              context="timer_source_ts:\{tm.name}",
            )
          Some(cdecl) => {
            if is_secret_sensitivity(cdecl.sensitivity) {
              raise PlanError::SecretColumnProjectionForbidden(
                context="timer_source_ts:\{tm.name}",
                entity=tm.host_entity,
                col=source_ts_col,
              )
            }
            if !is_timestamp_or_int64(cdecl.value_type) {
              raise PlanError::InvalidTimerSpec(
                timer=tm.name,
                reason="source_ts_col '\{source_ts_col}' must have TimestampMs or Int64 type",
              )
            }
          }
        }
      }
      @ontology.TimerSchedule::CalendarDayCutover(
        source_ts_col~,
        fixed_timezone~,
        timezone_col~,
        day_offset=_,
        cutover_minute~,
      ) => {
        if cutover_minute < 0L || cutover_minute >= 1440L {
          raise PlanError::InvalidTimerSpec(
            timer=tm.name,
            reason="cutover_minute must be in [0, 1439]",
          )
        }
        let src_cr = @ontology.ColRef::new(tm.host_entity, source_ts_col)
        match ctx.columns.get(src_cr) {
          None =>
            raise PlanError::UnknownColumn(
              entity=tm.host_entity,
              col=source_ts_col,
              context="timer_source_ts:\{tm.name}",
            )
          Some(cdecl) => {
            if is_secret_sensitivity(cdecl.sensitivity) {
              raise PlanError::SecretColumnProjectionForbidden(
                context="timer_source_ts:\{tm.name}",
                entity=tm.host_entity,
                col=source_ts_col,
              )
            }
            if !is_timestamp_or_int64(cdecl.value_type) {
              raise PlanError::InvalidTimerSpec(
                timer=tm.name,
                reason="source_ts_col '\{source_ts_col}' must have TimestampMs or Int64 type",
              )
            }
          }
        }
        if fixed_timezone is None && timezone_col is None && tm.timezone is None {
          raise PlanError::InvalidTimerSpec(
            timer=tm.name,
            reason="CalendarDayCutover requires fixed_timezone or timezone_col",
          )
        }
        match fixed_timezone {
          Some(tz) =>
            if !@calendar.is_valid_zone(tz) {
              raise PlanError::InvalidTimerTimezone(timer=tm.name, timezone=tz)
            }
          None => ()
        }
        match timezone_col {
          Some(tzc) => {
            let tz_cr = @ontology.ColRef::new(tm.host_entity, tzc)
            match ctx.columns.get(tz_cr) {
              None =>
                raise PlanError::UnknownColumn(
                  entity=tm.host_entity,
                  col=tzc,
                  context="timer_timezone_col:\{tm.name}",
                )
              Some(cdecl) => {
                if is_secret_sensitivity(cdecl.sensitivity) {
                  raise PlanError::SecretColumnProjectionForbidden(
                    context="timer_timezone_col:\{tm.name}",
                    entity=tm.host_entity,
                    col=tzc,
                  )
                }
                if !is_text_col_type(cdecl.value_type) {
                  raise PlanError::InvalidTimerSpec(
                    timer=tm.name,
                    reason="timezone_col '\{tzc}' must have Text column type",
                  )
                }
              }
            }
          }
          None => ()
        }
      }
    }

    if tm.host_id_param.length() == 0 {
      raise PlanError::InvalidTimerSpec(
        timer=tm.name,
        reason="host_id_param must not be empty",
      )
    }

    // `F-02` (`D-05.2`): Validate `TimerDecl.declassified_cols` entity & column existence.
    let tm_declass_arr : Array[@ontology.ColRef] = []
    for dcr in tm.declassified_cols {
      if !ctx.entities.contains(dcr.entity) {
        raise PlanError::UnknownEntity(
          entity=dcr.entity,
          context="timer_declassified:\{tm.name}",
        )
      }
      if dcr.col != "id" && dcr.col != "_version" && !ctx.columns.contains(dcr) {
        raise PlanError::UnknownColumn(
          entity=dcr.entity,
          col=dcr.col,
          context="timer_declassified:\{tm.name}",
        )
      }
      tm_declass_arr.push(dcr)
    }

    // Validate target transition / interaction binding (unified Fail-Closed checks across both paths, DEF-C33-03)
    match tm.target_action {
      Some(act) => {
        let allowed_params : Map[String, Bool] = Map([(tm.host_id_param, true)])
        validate_timer_bound_action(tm, host_ent, act, allowed_params)
        let norm_act = normalize_and_validate_decl(
          ctx,
          "timer_act:\{t_idx}:\{tm.name}:\{act.name()}",
          act.name(),
          true,
          "",
          "",
          false,
          act.owner_id(),
          act.target_ent(),
          act.match_spec(),
          act.from_states(),
          act.valid_from_states(),
          act.transition_tag(),
          act.reached_state(),
          act.shared_transition(),
          act.shared_claims(),
          act.body(),
          act.order(),
          act.binding_ordinal(),
          false,
          act.param_expr(),
          act.from_birth_handle(),
          shared_tag_registry,
          on_zero_match_refuse=act.on_zero_match_refuse(),
        )
        let syn_inter = @ontology.InteractionDecl::new(
          "__timer__:\{tm.name}",
          params=[
            {
              name: tm.host_id_param,
              value_type: @ontology.ColumnValueType::Text,
              required: true,
            },
          ],
          actions=[act],
          outcome=@ontology.OutcomeSpec::Unit,
          declassified_cols=tm_declass_arr,
        )
        targets.push({
          timer_name: tm.name,
          synthetic: Some((syn_inter, norm_act)),
          existing_inter_idx: None,
        })
      }
      None => {
        if tm.declassified_cols.length() > 0 {
          raise PlanError::InvalidTimerSpec(
            timer=tm.name,
            reason="declassified_cols is only supported on synthetic TimerDecl (target_action); declare declassified_cols on the target InteractionDecl instead",
          )
        }
        let target_inter_name = match tm.target_interaction {
          Some(nm) => nm
          None => tm.target_transition_name
        }
        if target_inter_name.length() == 0 {
          raise PlanError::InvalidTimerSpec(
            timer=tm.name,
            reason="timer must declare target_action, target_interaction, or target_transition_name",
          )
        }
        let mut found_idx : Int32? = None
        for i = 0; i < ctx.all_interactions.length(); i = i + 1 {
          if ctx.all_interactions[i].name == target_inter_name {
            found_idx = Some(i)
            break
          }
        }
        match found_idx {
          None =>
            raise PlanError::InvalidTimerSpec(
              timer=tm.name,
              reason="unknown target interaction '\{target_inter_name}'",
            )
          Some(i_idx) => {
            let idecl = ctx.all_interactions[i_idx]
            if idecl.caller_policy is Some(_) ||
              idecl.caller_guards.length() > 0 ||
              idecl.reverify_caller_in_tx {
              raise PlanError::InvalidTimerSpec(
                timer=tm.name,
                reason="target interaction '\{target_inter_name}' must not declare caller_policy, caller_guards, or reverify_caller_in_tx",
              )
            }
            if idecl.actions.length() == 0 {
              raise PlanError::InvalidTimerSpec(
                timer=tm.name,
                reason="target interaction '\{target_inter_name}' has no root actions",
              )
            }
            // Parameter type matching: host_id_param must exist as Text, no other required params
            let mut found_host_param = false
            let allowed_params : Map[String, Bool] = Map([])
            for p in idecl.params {
              if p.name == tm.host_id_param {
                found_host_param = true
                if !is_text_col_type(p.value_type) {
                  raise PlanError::InvalidTimerSpec(
                    timer=tm.name,
                    reason="host_id_param '\{tm.host_id_param}' on interaction '\{target_inter_name}' must have Text type",
                  )
                }
                allowed_params[p.name] = true
              } else if p.required {
                raise PlanError::InvalidTimerSpec(
                  timer=tm.name,
                  reason="target interaction '\{target_inter_name}' requires unsupported parameter '\{p.name}'",
                )
              } else {
                allowed_params[p.name] = true
              }
            }
            if !found_host_param {
              raise PlanError::InvalidTimerSpec(
                timer=tm.name,
                reason="target interaction '\{target_inter_name}' is missing Text parameter '\{tm.host_id_param}'",
              )
            }
            let mut matched_tr_name = tm.target_transition_name.length() == 0 ||
              tm.target_interaction is None
            for act in idecl.actions {
              validate_timer_bound_action(tm, host_ent, act, allowed_params)
              if act.name() == tm.target_transition_name {
                matched_tr_name = true
              }
            }
            if !matched_tr_name {
              raise PlanError::InvalidTimerSpec(
                timer=tm.name,
                reason="target interaction '\{target_inter_name}' does not bind transition '\{tm.target_transition_name}'",
              )
            }
            targets.push({
              timer_name: tm.name,
              synthetic: None,
              existing_inter_idx: Some(i_idx),
            })
          }
        }
      }
    }
    compiled.push({
      name: tm.name,
      host_entity: tm.host_entity,
      state_col: bound_state_col,
    })
  }

  (targets, compiled)
}

///|
/// Exhaustively validates expressions inside an `ExternalProcessDecl` settlement interaction
/// (`D-08.3`, zero wildcard arms over `@ontology.Expr`).
fn validate_ep_expr_refs(
  proc_name : String,
  expr : @ontology.Expr,
  allowed_params : Map[String, Bool],
  allow_arg_field : Bool,
) -> Unit raise PlanError {
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::TargetCol(..)
    | @ontology.Expr::CauseCol(..)
    | @ontology.Expr::JoinCol(..)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::TargetVersion
    | @ontology.Expr::CausePk
    | @ontology.Expr::NowMs => ()
    @ontology.Expr::Param(p) =>
      if !allowed_params.contains(p) {
        raise PlanError::InvalidExternalProcessSpec(
          process=proc_name,
          reason="settlement interaction references undeclared parameter '\{p}'",
        )
      }
    @ontology.Expr::CallerId =>
      raise PlanError::InvalidExternalProcessSpec(
        process=proc_name,
        reason="settlement interaction cannot reference Expr::CallerId (system-driven settlement has no caller)",
      )
    @ontology.Expr::ArgField(f) =>
      if !allow_arg_field {
        raise PlanError::InvalidExternalProcessSpec(
          process=proc_name,
          reason="settlement interaction references Expr::ArgField('\{f}') without a bound param_expr",
        )
      }
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      validate_ep_expr_refs(
        proc_name, row_id_expr, allowed_params, allow_arg_field,
      )
    @ontology.Expr::Unary(_, inner) =>
      validate_ep_expr_refs(proc_name, inner, allowed_params, allow_arg_field)
    @ontology.Expr::Binary(_, lhs, rhs) => {
      validate_ep_expr_refs(proc_name, lhs, allowed_params, allow_arg_field)
      validate_ep_expr_refs(proc_name, rhs, allowed_params, allow_arg_field)
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      validate_ep_expr_refs(proc_name, cond, allowed_params, allow_arg_field)
      validate_ep_expr_refs(
        proc_name, then_expr, allowed_params, allow_arg_field,
      )
      validate_ep_expr_refs(
        proc_name, else_expr, allowed_params, allow_arg_field,
      )
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      validate_ep_expr_refs(
        proc_name, col_expr, allowed_params, allow_arg_field,
      )
      validate_ep_expr_refs(
        proc_name, fallback, allowed_params, allow_arg_field,
      )
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
      validate_ep_expr_refs(proc_name, lhs, allowed_params, allow_arg_field)
      validate_ep_expr_refs(proc_name, rhs, allowed_params, allow_arg_field)
    }
    @ontology.Expr::JsonObject(fields~) =>
      for kv in fields {
        validate_ep_expr_refs(proc_name, kv.1, allowed_params, allow_arg_field)
      }
    @ontology.Expr::InParam(expr~, param~)
    | @ontology.Expr::NotInParam(expr~, param~) => {
      if !allowed_params.contains(param) {
        raise PlanError::InvalidExternalProcessSpec(
          process=proc_name,
          reason="external process settlement references undeclared parameter '\{param}'",
        )
      }
      validate_ep_expr_refs(proc_name, expr, allowed_params, allow_arg_field)
    }
    @ontology.Expr::StartsWith(expr~, prefix~) => {
      validate_ep_expr_refs(proc_name, expr, allowed_params, allow_arg_field)
      validate_ep_expr_refs(proc_name, prefix, allowed_params, allow_arg_field)
    }
  }
}

///|
/// Exhaustively validates all statements inside an `ExternalProcessDecl` settlement interaction
/// (zero wildcard arms over `@ontology.TransitionStmt` / `FieldPatchKind`).
fn validate_ep_stmt_refs(
  proc_name : String,
  stmt : @ontology.TransitionStmt,
  allowed_params : Map[String, Bool],
  allow_arg_field : Bool,
) -> Unit raise PlanError {
  match stmt {
    @ontology.TransitionStmt::Skip
    | @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::Delete(_) => ()
    @ontology.TransitionStmt::Patch(patches) =>
      for p in patches {
        match p.kind() {
          @ontology.FieldPatchKind::Set(expr~, ..) =>
            validate_ep_expr_refs(
              proc_name, expr, allowed_params, allow_arg_field,
            )
          @ontology.FieldPatchKind::AddDelta(delta~) =>
            validate_ep_expr_refs(
              proc_name, delta, allowed_params, allow_arg_field,
            )
          @ontology.FieldPatchKind::SetState(..) => ()
        }
      }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
      validate_ep_expr_refs(proc_name, cond, allowed_params, allow_arg_field)
      validate_ep_stmt_refs(
        proc_name, then_branch, allowed_params, allow_arg_field,
      )
      validate_ep_stmt_refs(
        proc_name, else_branch, allowed_params, allow_arg_field,
      )
    }
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) => {
      validate_ep_stmt_refs(proc_name, on_born, allowed_params, allow_arg_field)
      validate_ep_stmt_refs(
        proc_name, on_existing, allowed_params, allow_arg_field,
      )
    }
  }
}

///|
/// Validates a settlement interaction (`on_success` / `on_failure` / `on_late_success`)
/// bound on an `ExternalProcessDecl` at `validate_timer_bound_action` strictness.
fn validate_ep_settlement_interaction(
  ctx : CompileCtx,
  ep : @ontology.ExternalProcessDecl,
  host_ent : @ontology.EntitySpec,
  role_label : String,
  inter_name : String,
) -> Unit raise PlanError {
  if inter_name.length() == 0 {
    raise PlanError::InvalidExternalProcessSpec(
      process=ep.name,
      reason="\{role_label} must not be empty",
    )
  }
  let mut found : @ontology.InteractionDecl? = None
  for idecl in ctx.all_interactions {
    if idecl.name == inter_name {
      found = Some(idecl)
      break
    }
  }
  let idecl = match found {
    Some(d) => d
    None =>
      raise PlanError::InvalidExternalProcessSpec(
        process=ep.name,
        reason="unknown \{role_label} interaction '\{inter_name}'",
      )
  }
  if idecl.caller_policy is Some(_) ||
    idecl.caller_guards.length() > 0 ||
    idecl.reverify_caller_in_tx {
    raise PlanError::InvalidExternalProcessSpec(
      process=ep.name,
      reason="\{role_label} interaction '\{inter_name}' must not declare caller_policy, caller_guards, or reverify_caller_in_tx",
    )
  }
  if idecl.actions.length() == 0 {
    raise PlanError::InvalidExternalProcessSpec(
      process=ep.name,
      reason="\{role_label} interaction '\{inter_name}' has no root actions",
    )
  }
  let mut found_host_param = false
  let allowed_params : Map[String, Bool] = Map([])
  for p in idecl.params {
    if p.name == ep.host_id_param {
      found_host_param = true
      if !is_text_col_type(p.value_type) {
        raise PlanError::InvalidExternalProcessSpec(
          process=ep.name,
          reason="host_id_param '\{ep.host_id_param}' on \{role_label} interaction '\{inter_name}' must have Text type",
        )
      }
      allowed_params[p.name] = true
    } else if p.required {
      raise PlanError::InvalidExternalProcessSpec(
        process=ep.name,
        reason="\{role_label} interaction '\{inter_name}' requires unsupported parameter '\{p.name}'",
      )
    } else {
      allowed_params[p.name] = true
    }
  }
  if !found_host_param {
    raise PlanError::InvalidExternalProcessSpec(
      process=ep.name,
      reason="\{role_label} interaction '\{inter_name}' is missing Text parameter '\{ep.host_id_param}'",
    )
  }
  for act in idecl.actions {
    if act.target_ent() != ep.host_entity {
      raise PlanError::TargetOwnershipViolation(
        decl="external_process:\{ep.name}:\{role_label}",
        expected_entity=ep.host_entity,
        actual_entity=act.target_ent(),
      )
    }
    if act.owner_id() != host_ent.owner_id() {
      raise PlanError::OwnerMismatch(
        entity=ep.host_entity,
        expected_owner_id=host_ent.owner_id(),
        actual_owner_id=act.owner_id(),
      )
    }
    if act.is_batch() {
      raise PlanError::InvalidExternalProcessSpec(
        process=ep.name,
        reason="\{role_label} action '\{act.name()}' must not be a batch action",
      )
    }
    match act.match_spec() {
      @ontology.MatchSpec::MatchByColEq(target_col~, scalar~, extra_filter~) => {
        if target_col != "id" ||
          scalar != @ontology.ScalarRef::ParamScalar(ep.host_id_param) {
          raise PlanError::InvalidExternalProcessSpec(
            process=ep.name,
            reason="\{role_label} action '\{act.name()}' MatchByColEq must match id = ParamScalar('\{ep.host_id_param}')",
          )
        }
        match extra_filter {
          Some(ef) => validate_ep_expr_refs(ep.name, ef, allowed_params, false)
          None => ()
        }
      }
      @ontology.MatchSpec::MatchBorn(..)
      | @ontology.MatchSpec::MatchKeyOrBorn(..)
      | @ontology.MatchSpec::MatchSelf
      | @ontology.MatchSpec::MatchConst(..)
      | @ontology.MatchSpec::MatchUpFk(..) =>
        raise PlanError::InvalidExternalProcessSpec(
          process=ep.name,
          reason="\{role_label} action '\{act.name()}' must use MatchByColEq(target_col=\"id\", scalar=ParamScalar('\{ep.host_id_param}'))",
        )
    }
    match act.param_expr() {
      Some(pe) => validate_ep_expr_refs(ep.name, pe, allowed_params, false)
      None => ()
    }
    match act.order() {
      Some(@ontology.OrderSpec::ArgOrder(expr~)) =>
        validate_ep_expr_refs(
          ep.name,
          expr,
          allowed_params,
          act.param_expr() is Some(_),
        )
      Some(@ontology.OrderSpec::ConstOrder(_))
      | Some(@ontology.OrderSpec::TargetColOrder(..))
      | Some(@ontology.OrderSpec::CauseColOrder(..))
      | None => ()
    }
    validate_ep_stmt_refs(
      ep.name,
      act.body(),
      allowed_params,
      act.param_expr() is Some(_),
    )
  }
}

///|
/// Validates all declarative fenced `ExternalProcessDecl` specifications at compile time
/// (`D-08.3`, `R-06`):
/// - Unique non-empty process names and known `host_entity`
/// - No collision with synthesized host fence column `"_ep_fence_<name>"`
/// - Valid timeout/retry/backoff bounds
/// - Strict `FieldSensitivity::Secret` prohibition on `input_cols`, `causal_root_col`, `subject_id_col`
/// - Valid trigger conditions (or referenced as a compensation target), valid & disjoint states
/// - Valid compensation target & strict settlement interaction checks
fn validate_external_processes(
  ctx : CompileCtx,
  processes : Array[@ontology.ExternalProcessDecl],
  all_policies : Array[@ontology.PolicySpec],
  known_interactions : Map[String, Bool],
) -> Array[CompiledExternalProcessPlan] raise PlanError {
  let by_name : Map[String, @ontology.ExternalProcessDecl] = Map([])
  let comp_targets : Map[String, Bool] = Map([])
  let compiled : Array[CompiledExternalProcessPlan] = []
  for ep in processes {
    if ep.name.length() == 0 {
      raise PlanError::InvalidExternalProcessSpec(
        process=ep.name,
        reason="external process name must not be empty",
      )
    }
    if by_name.contains(ep.name) {
      raise PlanError::DuplicateExternalProcessDeclaration(process=ep.name)
    }
    by_name[ep.name] = ep
    match ep.compensation_process_name {
      Some(cpn) => comp_targets[cpn] = true
      None => ()
    }
  }

  for ep in processes {
    let host_ent = match ctx.entities.get(ep.host_entity) {
      Some(e) => e
      None =>
        raise PlanError::UnknownEntity(
          entity=ep.host_entity,
          context="external_process:\{ep.name}",
        )
    }

    // Reject collision between synthesized `"_ep_fence_<name>"` and any declared column
    let fence_col = "_ep_fence_\{ep.name}"
    if ctx.columns.contains(@ontology.ColRef::new(ep.host_entity, fence_col)) {
      raise PlanError::InvalidExternalProcessSpec(
        process=ep.name,
        reason="synthesized attempt fence column '\{fence_col}' collides with declared column on '\{ep.host_entity}'",
      )
    }

    // Trigger requirement (unless solely used as a compensation target process)
    if !ep.trigger_on_born &&
      ep.trigger_state is None &&
      ep.trigger_pred is None &&
      !comp_targets.contains(ep.name) {
      raise PlanError::InvalidExternalProcessSpec(
        process=ep.name,
        reason="external process must declare trigger_on_born=true, a trigger_state, a trigger_pred, or be referenced as a compensation_process_name",
      )
    }

    // `F-08` (`D-07.3`): Validate `trigger_interactions`
    for iname in ep.trigger_interactions {
      if iname.length() == 0 {
        raise PlanError::InvalidExternalProcessSpec(
          process=ep.name,
          reason="trigger_interactions must not contain an empty interaction name",
        )
      }
      if !known_interactions.contains(iname) {
        raise PlanError::InvalidExternalProcessSpec(
          process=ep.name,
          reason="unknown trigger_interaction '\{iname}'",
        )
      }
    }

    let mut bound_state_col : String? = None
    fn bind_ep_state(st : String) -> Unit raise PlanError {
      match ctx.state_col_by_state.get((ep.host_entity, st)) {
        Some(sc) =>
          match bound_state_col {
            None => bound_state_col = Some(sc)
            Some(prev_sc) =>
              if prev_sc != sc {
                raise PlanError::InvalidExternalProcessSpec(
                  process=ep.name,
                  reason="trigger_state, active_states, and late_success_host_states must belong to a single StateRole column on entity '\{ep.host_entity}' (found both '\{prev_sc}' and '\{sc}')",
                )
              }
          }
        None => ()
      }
    }

    match ep.trigger_state {
      Some(st) => {
        if st.length() == 0 {
          raise PlanError::InvalidExternalProcessSpec(
            process=ep.name,
            reason="trigger_state must not be empty",
          )
        }
        if !entity_has_declared_state(ctx, ep.host_entity, st) {
          raise PlanError::InvalidExternalProcessSpec(
            process=ep.name,
            reason="unknown trigger_state '\{st}' on entity '\{ep.host_entity}'",
          )
        }
        bind_ep_state(st)
      }
      None => ()
    }

    // Timeout & retry/backoff bounds
    if ep.timeout_ms <= 0L {
      raise PlanError::InvalidExternalProcessSpec(
        process=ep.name,
        reason="timeout_ms must be > 0",
      )
    }
    if ep.max_attempts < 1 {
      raise PlanError::InvalidExternalProcessSpec(
        process=ep.name,
        reason="max_attempts must be >= 1",
      )
    }
    if ep.base_backoff_ms < 0L {
      raise PlanError::InvalidExternalProcessSpec(
        process=ep.name,
        reason="base_backoff_ms must be >= 0",
      )
    }
    if ep.max_backoff_ms < ep.base_backoff_ms {
      raise PlanError::InvalidExternalProcessSpec(
        process=ep.name,
        reason="max_backoff_ms must be >= base_backoff_ms",
      )
    }
    if ep.host_id_param.length() == 0 {
      raise PlanError::InvalidExternalProcessSpec(
        process=ep.name,
        reason="host_id_param must not be empty",
      )
    }

    // Validate active_states & late_success_host_states exist, are disjoint, and share a single StateRole column (`R4-BLK-02`)
    let active_set : Map[String, Bool] = Map([])
    for st in ep.active_states {
      if !entity_has_declared_state(ctx, ep.host_entity, st) {
        raise PlanError::InvalidExternalProcessSpec(
          process=ep.name,
          reason="unknown active_state '\{st}' on entity '\{ep.host_entity}'",
        )
      }
      bind_ep_state(st)
      active_set[st] = true
    }
    for st in ep.late_success_host_states {
      if !entity_has_declared_state(ctx, ep.host_entity, st) {
        raise PlanError::InvalidExternalProcessSpec(
          process=ep.name,
          reason="unknown late_success_host_state '\{st}' on entity '\{ep.host_entity}'",
        )
      }
      bind_ep_state(st)
      if active_set.contains(st) {
        raise PlanError::InvalidExternalProcessSpec(
          process=ep.name,
          reason="state '\{st}' cannot appear in both active_states and late_success_host_states",
        )
      }
    }

    // Validate compensation binding
    if ep.late_success_host_states.length() > 0 {
      match ep.compensation_kind {
        Some(ck) =>
          if ck.length() == 0 {
            raise PlanError::InvalidExternalProcessSpec(
              process=ep.name,
              reason="compensation_kind must not be empty when late_success_host_states is declared",
            )
          }
        None =>
          raise PlanError::InvalidExternalProcessSpec(
            process=ep.name,
            reason="compensation_kind is required when late_success_host_states is declared",
          )
      }
    }
    match ep.compensation_process_name {
      Some(cpn) => {
        if cpn == ep.name {
          raise PlanError::InvalidExternalProcessSpec(
            process=ep.name,
            reason="compensation_process_name cannot reference itself ('\{cpn}')",
          )
        }
        match by_name.get(cpn) {
          None =>
            raise PlanError::InvalidExternalProcessSpec(
              process=ep.name,
              reason="unknown compensation_process_name '\{cpn}'",
            )
          Some(comp_ep) =>
            if comp_ep.host_entity != ep.host_entity {
              raise PlanError::InvalidExternalProcessSpec(
                process=ep.name,
                reason="compensation_process_name '\{cpn}' host_entity '\{comp_ep.host_entity}' must match '\{ep.host_entity}'",
              )
            }
        }
      }
      None => ()
    }

    // `F-08` (`D-07.3`): Validate `declassified_cols` (belong to host_entity, exist, strictly forbid Secret/SecretPersonal)
    let declass_set : Map[String, Bool] = Map([])
    for dcr in ep.declassified_cols {
      if dcr.entity != ep.host_entity {
        raise PlanError::InvalidExternalProcessSpec(
          process=ep.name,
          reason="declassified column '\{dcr.entity}.\{dcr.col}' does not belong to host_entity '\{ep.host_entity}'",
        )
      }
      if dcr.col == "id" {
        declass_set["id"] = true
      } else {
        match ctx.columns.get(dcr) {
          None =>
            raise PlanError::UnknownColumn(
              entity=ep.host_entity,
              col=dcr.col,
              context="external_process_declassified:\{ep.name}",
            )
          Some(cdecl) => {
            if is_secret_sensitivity(cdecl.sensitivity) {
              raise PlanError::SecretColumnProjectionForbidden(
                context="external_process_declassified:\{ep.name}",
                entity=ep.host_entity,
                col=dcr.col,
              )
            }
            declass_set[dcr.col] = true
          }
        }
      }
    }

    // Validate `trigger_pred` (pure host-row scalar non-Secret expression)
    match ep.trigger_pred {
      Some(pred) =>
        validate_async_trigger_pred_expr(
          ctx,
          ep.host_entity,
          true,
          ep.name,
          pred,
          ep.subject_id_col is Some(_),
        )
      None => ()
    }

    // Validate input_cols: belong to host_entity, exist, NEVER Secret, policy-visible (`O5`,
    // respecting `declassified_cols`), and Personal columns require `subject_id_col` for erasure.
    let (host_count_only, host_vis) = compute_entity_visible_cols(
      all_policies,
      ep.host_entity,
    )
    for pcol in ep.input_cols {
      if is_secret_sensitivity(pcol.sensitivity()) {
        raise PlanError::SecretColumnProjectionForbidden(
          context="external_process_input:\{ep.name}",
          entity=pcol.entity(),
          col=pcol.col(),
        )
      }
      if pcol.entity() != ep.host_entity {
        raise PlanError::InvalidExternalProcessSpec(
          process=ep.name,
          reason="input column '\{pcol.entity()}.\{pcol.col()}' does not belong to host_entity '\{ep.host_entity}'",
        )
      }
      let is_declass = declass_set.contains(pcol.col())
      if host_count_only && !is_declass {
        raise PlanError::ExternalProcessColumnNotVisible(
          process=ep.name,
          entity=ep.host_entity,
          col=pcol.col(),
        )
      }
      if pcol.col() != "id" {
        let cr = @ontology.ColRef::new(ep.host_entity, pcol.col())
        match ctx.columns.get(cr) {
          None =>
            raise PlanError::UnknownColumn(
              entity=ep.host_entity,
              col=pcol.col(),
              context="external_process_input:\{ep.name}",
            )
          Some(cdecl) => {
            if is_secret_sensitivity(cdecl.sensitivity) {
              raise PlanError::SecretColumnProjectionForbidden(
                context="external_process_input:\{ep.name}",
                entity=ep.host_entity,
                col=pcol.col(),
              )
            }
            if !is_declass {
              match host_vis {
                Some(allowed) =>
                  if !allowed.contains(pcol.col()) {
                    raise PlanError::ExternalProcessColumnNotVisible(
                      process=ep.name,
                      entity=ep.host_entity,
                      col=pcol.col(),
                    )
                  }
                None => ()
              }
            }
            match cdecl.sensitivity {
              @ontology.FieldSensitivity::Personal(..) =>
                if ep.subject_id_col is None {
                  raise PlanError::InvalidExternalProcessSpec(
                    process=ep.name,
                    reason="external process projecting Personal column '\{pcol.col()}' must declare subject_id_col for subject erasure (O5)",
                  )
                }
              @ontology.FieldSensitivity::Public
              | @ontology.FieldSensitivity::Secret
              | @ontology.FieldSensitivity::SecretPersonal(..) => ()
            }
          }
        }
      }
    }

    // Validate optional causal_root_entity / causal_root_col (`R2-C-01`: strict bottom confidentiality, never declassified)
    match ep.causal_root_entity {
      Some(re) =>
        if re.length() == 0 || !ctx.entities.contains(re) {
          raise PlanError::UnknownEntity(
            entity=re,
            context="external_process_causal_root:\{ep.name}",
          )
        }
      None => ()
    }
    match ep.causal_root_col {
      Some(rcol) =>
        if rcol.length() == 0 {
          raise PlanError::InvalidExternalProcessSpec(
            process=ep.name,
            reason="causal_root_col must not be empty",
          )
        } else {
          if host_count_only {
            raise PlanError::ExternalProcessColumnNotVisible(
              process=ep.name,
              entity=ep.host_entity,
              col=rcol,
            )
          }
          if rcol != "id" {
            let rcr = @ontology.ColRef::new(ep.host_entity, rcol)
            match ctx.columns.get(rcr) {
              None =>
                raise PlanError::UnknownColumn(
                  entity=ep.host_entity,
                  col=rcol,
                  context="external_process_causal_root:\{ep.name}",
                )
              Some(cdecl) => {
                if is_secret_sensitivity(cdecl.sensitivity) {
                  raise PlanError::SecretColumnProjectionForbidden(
                    context="external_process_causal_root:\{ep.name}",
                    entity=ep.host_entity,
                    col=rcol,
                  )
                }
                match host_vis {
                  Some(allowed) =>
                    if !allowed.contains(rcol) {
                      raise PlanError::ExternalProcessColumnNotVisible(
                        process=ep.name,
                        entity=ep.host_entity,
                        col=rcol,
                      )
                    }
                  None => ()
                }
                if !is_text_col_type(cdecl.value_type) {
                  raise PlanError::InvalidExternalProcessSpec(
                    process=ep.name,
                    reason="causal_root_col '\{rcol}' must have Text column type",
                  )
                }
              }
            }
          }
        }
      None => ()
    }

    // Validate optional subject_id_col (`C-03`: policy visibility & non-CountOnly, respecting `declassified_cols`)
    match ep.subject_id_col {
      Some(scol) => {
        let is_declass = declass_set.contains(scol)
        if host_count_only && !is_declass {
          raise PlanError::ExternalProcessColumnNotVisible(
            process=ep.name,
            entity=ep.host_entity,
            col=scol,
          )
        }
        if scol != "id" {
          let cr = @ontology.ColRef::new(ep.host_entity, scol)
          match ctx.columns.get(cr) {
            None =>
              raise PlanError::UnknownColumn(
                entity=ep.host_entity,
                col=scol,
                context="external_process_subject:\{ep.name}",
              )
            Some(cdecl) => {
              if is_secret_sensitivity(cdecl.sensitivity) {
                raise PlanError::SecretColumnProjectionForbidden(
                  context="external_process_subject:\{ep.name}",
                  entity=ep.host_entity,
                  col=scol,
                )
              }
              if !is_declass {
                match host_vis {
                  Some(allowed) =>
                    if !allowed.contains(scol) {
                      raise PlanError::ExternalProcessColumnNotVisible(
                        process=ep.name,
                        entity=ep.host_entity,
                        col=scol,
                      )
                    }
                  None => ()
                }
              }
              if !is_text_col_type(cdecl.value_type) {
                raise PlanError::InvalidExternalProcessSpec(
                  process=ep.name,
                  reason="subject_id_col '\{scol}' must have Text column type",
                )
              }
            }
          }
        }
      }
      None => ()
    }

    // Validate bound settlement interactions
    match ep.on_success_interaction {
      Some(nm) =>
        validate_ep_settlement_interaction(
          ctx, ep, host_ent, "on_success_interaction", nm,
        )
      None => ()
    }
    match ep.on_failure_interaction {
      Some(nm) =>
        validate_ep_settlement_interaction(
          ctx, ep, host_ent, "on_failure_interaction", nm,
        )
      None => ()
    }
    match ep.on_late_success_interaction {
      Some(nm) =>
        validate_ep_settlement_interaction(
          ctx, ep, host_ent, "on_late_success_interaction", nm,
        )
      None => ()
    }
    compiled.push({
      name: ep.name,
      host_entity: ep.host_entity,
      state_col: bound_state_col,
    })
  }
  compiled
}
