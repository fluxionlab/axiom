///|
fn is_secret_sensitivity(s : @ontology.FieldSensitivity) -> Bool {
  match s {
    @ontology.FieldSensitivity::Secret => true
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
    | @ontology.ColumnValueType::Vector(..) => false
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
    | @ontology.ColumnValueType::Vector(..) => false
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
/// Validates all declarative transactional `OutboxDecl` specifications at compile time:
/// - Unique non-empty outbox names and non-empty topics
/// - Known `source_entity` and at least one trigger (`trigger_on_born` or `trigger_state`)
/// - Declared `trigger_state` exists on `source_entity`'s state column
/// - `payload_cols`, `dedup_key_cols`, and `subject_id_col` exist on `source_entity`
///   and NEVER reference `FieldSensitivity::Secret` columns
/// - Valid retry/backoff bounds (`max_attempts >= 1`, `0 <= base_backoff_ms <= max_backoff_ms`)
fn validate_outboxes(
  ctx : CompileCtx,
  outboxes : Array[@ontology.OutboxDecl],
) -> Unit raise PlanError {
  let seen_names : Map[String, Bool] = Map([])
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
    if !ob.trigger_on_born && ob.trigger_state is None {
      raise PlanError::InvalidOutboxSpec(
        outbox=ob.name,
        reason="outbox must specify trigger_on_born=true or a trigger_state",
      )
    }
    match ob.trigger_state {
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
      }
      None => ()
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

    // Validate payload_cols: entity ownership, column existence, and strict Secret prohibition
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
      if pcol.col() != "id" {
        let cr = @ontology.ColRef::new(ob.source_entity, pcol.col())
        match ctx.columns.get(cr) {
          None =>
            raise PlanError::UnknownColumn(
              entity=ob.source_entity,
              col=pcol.col(),
              context="outbox_payload:\{ob.name}",
            )
          Some(cdecl) =>
            if is_secret_sensitivity(cdecl.sensitivity) {
              raise PlanError::SecretColumnProjectionForbidden(
                context="outbox_payload:\{ob.name}",
                entity=ob.source_entity,
                col=pcol.col(),
              )
            }
        }
      }
    }

    // Validate dedup_key_cols: column existence and strict Secret prohibition
    for dk in ob.dedup_key_cols {
      if dk != "id" {
        let cr = @ontology.ColRef::new(ob.source_entity, dk)
        match ctx.columns.get(cr) {
          None =>
            raise PlanError::UnknownColumn(
              entity=ob.source_entity,
              col=dk,
              context="outbox_dedup:\{ob.name}",
            )
          Some(cdecl) =>
            if is_secret_sensitivity(cdecl.sensitivity) {
              raise PlanError::SecretColumnProjectionForbidden(
                context="outbox_dedup:\{ob.name}",
                entity=ob.source_entity,
                col=dk,
              )
            }
        }
      }
    }

    // Validate subject_id_col: existence, Text type, and strict Secret prohibition
    match ob.subject_id_col {
      Some(scol) =>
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
              if !is_text_col_type(cdecl.value_type) {
                raise PlanError::InvalidOutboxSpec(
                  outbox=ob.name,
                  reason="subject_id_col '\{scol}' must have Text column type",
                )
              }
            }
          }
        }
      None => ()
    }
  }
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
    @ontology.TransitionStmt::Skip | @ontology.TransitionStmt::Refuse(..) => ()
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
) -> Array[ValidatedTimerTarget] raise PlanError {
  let seen_names : Map[String, Bool] = Map([])
  let seen_due_cols : Map[(String, String), String] = Map([])
  let targets : Array[ValidatedTimerTarget] = []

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

    // Validate `active_states`
    for st in tm.active_states {
      if !entity_has_declared_state(ctx, tm.host_entity, st) {
        raise PlanError::InvalidTimerSpec(
          timer=tm.name,
          reason="unknown active_state '\{st}' on entity '\{tm.host_entity}'",
        )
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
        )
        targets.push({
          timer_name: tm.name,
          synthetic: Some((syn_inter, norm_act)),
          existing_inter_idx: None,
        })
      }
      None => {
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
            if idecl.caller_policy is Some(_) || idecl.reverify_caller_in_tx {
              raise PlanError::InvalidTimerSpec(
                timer=tm.name,
                reason="target interaction '\{target_inter_name}' must not declare caller_policy or reverify_caller_in_tx",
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
  }

  targets
}
