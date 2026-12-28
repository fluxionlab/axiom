///|
/// Confidentiality lattice levels for static explicit + implicit control-flow
/// non-interference (`D-09.2` Q11, O2, `codex-review-r4 #9`):
/// `0 = Public`, `1 = Restricted (Personal or Policy-hidden)`, `2 = Secret`.
fn max_level(a : Int32, b : Int32) -> Int32 {
  if a >= b {
    a
  } else {
    b
  }
}

///|
/// Resolves the static confidentiality level of `(entity, col)` under `all_policies`.
/// Returns `0` (`Public`) when `col` is explicitly listed in `declassified`.
fn col_confidentiality_level(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  entity : String,
  col : String,
  declassified : Map[@ontology.ColRef, Bool],
) -> Int32 {
  let cr = @ontology.ColRef::new(entity, col)
  if declassified.contains(cr) {
    return 0
  }
  if col == "id" || col == "_version" {
    let (count_only, vis) = compute_entity_visible_cols(all_policies, entity)
    if count_only {
      return 1
    }
    if col == "_version" {
      match vis {
        Some(allowed) => if !allowed.contains("_version") { return 1 }
        None => ()
      }
    }
    return 0
  }
  match ctx.columns.get(cr) {
    None => 0
    Some(cdecl) =>
      match cdecl.sensitivity {
        @ontology.FieldSensitivity::Secret => 2
        @ontology.FieldSensitivity::Personal(..) => 1
        @ontology.FieldSensitivity::Public => {
          let (count_only, vis) = compute_entity_visible_cols(
            all_policies, entity,
          )
          if count_only {
            return 1
          }
          match vis {
            Some(allowed) => if !allowed.contains(col) { 1 } else { 0 }
            None => 0
          }
        }
      }
  }
}

///|
/// Returns the target write sensitivity level of `(entity, col)` WITHOUT applying
/// read-side declassification (declassification allows reading a source column into
/// a public branch/target, it does not inflate a public target's confidentiality).
fn target_col_confidentiality_level(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  entity : String,
  col : String,
) -> Int32 {
  let empty : Map[@ontology.ColRef, Bool] = Map([])
  col_confidentiality_level(ctx, all_policies, entity, col, empty)
}

///|
/// Computes the confidentiality level of an `@ontology.Expr` (exhaustive, zero wildcards, `N-14`).
fn expr_confidentiality_level(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  expr : @ontology.Expr,
  declassified : Map[@ontology.ColRef, Bool],
) -> Int32 {
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::Param(_)
    | @ontology.Expr::ArgField(_)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::CausePk
    | @ontology.Expr::CallerId
    | @ontology.Expr::NowMs
    | @ontology.Expr::JoinCol(..) => 0
    @ontology.Expr::TargetCol(entity~, col~)
    | @ontology.Expr::CauseCol(entity~, col~) =>
      col_confidentiality_level(ctx, all_policies, entity, col, declassified)
    @ontology.Expr::EntityCol(entity~, row_id_expr~, col~) =>
      max_level(
        expr_confidentiality_level(ctx, all_policies, row_id_expr, declassified),
        col_confidentiality_level(ctx, all_policies, entity, col, declassified),
      )
    @ontology.Expr::Unary(_, inner) =>
      expr_confidentiality_level(ctx, all_policies, inner, declassified)
    @ontology.Expr::Binary(_, lhs, rhs) =>
      max_level(
        expr_confidentiality_level(ctx, all_policies, lhs, declassified),
        expr_confidentiality_level(ctx, all_policies, rhs, declassified),
      )
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      max_level(
        expr_confidentiality_level(ctx, all_policies, cond, declassified),
        max_level(
          expr_confidentiality_level(ctx, all_policies, then_expr, declassified),
          expr_confidentiality_level(ctx, all_policies, else_expr, declassified),
        ),
      )
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      // `VisibleOr` is a policy-guarded projection; its confidentiality is bounded by
      // `fallback` unless `col_expr` illegally touches a `Secret` column.
      let mut sec_lvl = 0
      for cr in @ontology.extract_expr_reads(col_expr) {
        match ctx.columns.get(cr) {
          Some(cdecl) =>
            match cdecl.sensitivity {
              @ontology.FieldSensitivity::Secret => sec_lvl = 2
              @ontology.FieldSensitivity::Public
              | @ontology.FieldSensitivity::Personal(..) => ()
            }
          None => ()
        }
      }
      max_level(
        sec_lvl,
        expr_confidentiality_level(ctx, all_policies, fallback, declassified),
      )
    }
  }
}

///|
/// Returns true iff every execution path through `stmt` performs a `Patch` on the target row
/// (i.e. neither `Skip` nor `Refuse` is reachable, so `_version` always increments symmetrically).
fn stmt_always_patches_target(stmt : @ontology.TransitionStmt) -> Bool {
  match stmt {
    @ontology.TransitionStmt::Skip | @ontology.TransitionStmt::Refuse(..) =>
      false
    @ontology.TransitionStmt::Patch(patches) => patches.length() > 0
    @ontology.TransitionStmt::Branch(then_branch~, else_branch~, ..) =>
      stmt_always_patches_target(then_branch) &&
      stmt_always_patches_target(else_branch)
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) =>
      stmt_always_patches_target(on_born) &&
      stmt_always_patches_target(on_existing)
  }
}

///|
/// Returns true iff an entity's row existence or `_version` is observable to public readers.
fn entity_existence_or_version_is_public(
  all_policies : Array[@ontology.PolicySpec],
  entity : String,
) -> Bool {
  let mut has_restrictive_policy = false
  for pol in all_policies {
    if pol.entity != entity {
      continue
    }
    match pol.mode {
      @ontology.PolicyMode::Allow =>
        if pol.predicate != @ontology.PolicyExpr::AllowAll {
          has_restrictive_policy = true
        }
      @ontology.PolicyMode::OnlyBy(..)
      | @ontology.PolicyMode::CountOnly
      | @ontology.PolicyMode::OnlyToExclude => has_restrictive_policy = true
    }
  }
  !has_restrictive_policy
}

///|
/// Returns true iff an entity's `_version` column is observable at level 0 (Public).
fn entity_version_level(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  entity : String,
) -> Int32 {
  let empty : Map[@ontology.ColRef, Bool] = Map([])
  col_confidentiality_level(ctx, all_policies, entity, "_version", empty)
}

///|
/// Accumulator tracking maximum `pc` reaching each entity's birth/update/state-entry
/// during static non-interference analysis of one interaction.
priv struct FlowAcc {
  entity_born_pc : Map[String, Int32]
  entity_update_pc : Map[String, Int32]
  trigger_pc : Map[TriggerNode, Int32]
}

///|
fn FlowAcc::bump_ent(m : Map[String, Int32], ent : String, lvl : Int32) -> Unit {
  let prev = m.get(ent).unwrap_or(0)
  if lvl > prev {
    m[ent] = lvl
  }
}

///|
fn FlowAcc::bump_trigger(
  self : FlowAcc,
  node : TriggerNode,
  lvl : Int32,
) -> Unit {
  match self.trigger_pc.get(node) {
    None => self.trigger_pc[node] = lvl
    Some(prev) => if lvl > prev { self.trigger_pc[node] = lvl }
  }
}

///|
/// Checks a `TransitionStmt` under ambient control-flow confidentiality label `pc`,
/// enforcing `L_pc ⊔ L_rhs ⊑ L_target` on every field write, refusal code, birth existence,
/// observable `_version` increment, and downstream trigger emission (`D-09.2` Q11, O2).
fn check_stmt_privacy_flow(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  inter_name : String,
  decl_name : String,
  target_ent : String,
  is_pure_born : Bool,
  is_key_or_born : Bool,
  row_selection_is_conditional : Bool,
  stmt : @ontology.TransitionStmt,
  pc : Int32,
  declassified : Map[@ontology.ColRef, Bool],
  acc : FlowAcc,
) -> Unit raise PlanError {
  match stmt {
    @ontology.TransitionStmt::Skip => ()
    @ontology.TransitionStmt::Refuse(code~, ..) =>
      // Public refusal codes are observable at level 0 (`O2` + `Q11`).
      if pc > 0 {
        raise PlanError::ImplicitConfidentialControlFlowLeak(
          interaction=inter_name,
          reason="decl '\{decl_name}' emits public refusal code '\{code}' under confidential control-flow label L_pc=\{pc}",
        )
      }
    @ontology.TransitionStmt::Patch(patches) => {
      if patches.length() == 0 {
        return
      }
      if is_pure_born {
        FlowAcc::bump_ent(acc.entity_born_pc, target_ent, pc)
        acc.bump_trigger(TriggerNode::Born(entity=target_ent), pc)
        if pc > 0 &&
          entity_existence_or_version_is_public(all_policies, target_ent) {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter_name,
            reason="decl '\{decl_name}' conditionally creates row in public entity '\{target_ent}' under confidential control-flow label L_pc=\{pc}",
          )
        }
      } else {
        FlowAcc::bump_ent(acc.entity_update_pc, target_ent, pc)
        if pc > 0 && row_selection_is_conditional {
          let ver_lvl = entity_version_level(ctx, all_policies, target_ent)
          if pc > ver_lvl {
            raise PlanError::ImplicitConfidentialControlFlowLeak(
              interaction=inter_name,
              reason="decl '\{decl_name}' conditionally increments observable _version on '\{target_ent}' under confidential control-flow label L_pc=\{pc}",
            )
          }
        }
      }
      for p in patches {
        let tgt_lvl = target_col_confidentiality_level(
          ctx,
          all_policies,
          target_ent,
          p.col(),
        )
        let rhs_lvl = match p.kind() {
          @ontology.FieldPatchKind::Set(expr~, ..) =>
            expr_confidentiality_level(ctx, all_policies, expr, declassified)
          @ontology.FieldPatchKind::AddDelta(delta~) =>
            expr_confidentiality_level(ctx, all_policies, delta, declassified)
          @ontology.FieldPatchKind::SetState(state~) => {
            acc.bump_trigger(TriggerNode::Enters(entity=target_ent, state~), pc)
            0
          }
        }
        let eff_lvl = max_level(pc, rhs_lvl)
        if eff_lvl > tgt_lvl {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter_name,
            reason="decl '\{decl_name}' writes to '\{target_ent}.\{p.col()}' (level \{tgt_lvl}) with L_pc=\{pc} ⊔ L_rhs=\{rhs_lvl} = \{eff_lvl} without explicit declassification",
          )
        }
        // Check literal state write via Set(LitString(st)) on a state column
        match p.kind() {
          @ontology.FieldPatchKind::Set(expr=@ontology.Expr::LitString(st), ..) => {
            let st_cols = ctx.entity_state_cols.get(target_ent).unwrap_or([])
            for sc in st_cols {
              if sc == p.col() {
                acc.bump_trigger(
                  TriggerNode::Enters(entity=target_ent, state=st),
                  pc,
                )
              }
            }
          }
          @ontology.FieldPatchKind::Set(..)
          | @ontology.FieldPatchKind::AddDelta(..)
          | @ontology.FieldPatchKind::SetState(..) => ()
        }
      }
    }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
      let c_lvl = expr_confidentiality_level(
        ctx, all_policies, cond, declassified,
      )
      let next_pc = max_level(pc, c_lvl)
      // If a confidential condition decides between patching and skipping/refusing,
      // observable `_version` increment leaks the confidential branch even when the
      // patch only mutates a confidential column (`codex-review-r4 #9`).
      if c_lvl > 0 && !is_pure_born {
        let both_patch = stmt_always_patches_target(then_branch) &&
          stmt_always_patches_target(else_branch)
        if !both_patch {
          let ver_lvl = entity_version_level(ctx, all_policies, target_ent)
          if c_lvl > ver_lvl {
            raise PlanError::ImplicitConfidentialControlFlowLeak(
              interaction=inter_name,
              reason="decl '\{decl_name}' branches asymmetrically (patch vs skip/refuse) on confidential guard (L_pc=\{c_lvl}), leaking observable _version on '\{target_ent}'",
            )
          }
        }
      }
      check_stmt_privacy_flow(
        ctx, all_policies, inter_name, decl_name, target_ent, is_pure_born, is_key_or_born,
        row_selection_is_conditional, then_branch, next_pc, declassified, acc,
      )
      check_stmt_privacy_flow(
        ctx, all_policies, inter_name, decl_name, target_ent, is_pure_born, is_key_or_born,
        row_selection_is_conditional, else_branch, next_pc, declassified, acc,
      )
    }
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) => {
      check_stmt_privacy_flow(
        ctx, all_policies, inter_name, decl_name, target_ent, true, true, row_selection_is_conditional,
        on_born, pc, declassified, acc,
      )
      check_stmt_privacy_flow(
        ctx, all_policies, inter_name, decl_name, target_ent, false, true, row_selection_is_conditional,
        on_existing, pc, declassified, acc,
      )
    }
  }
}

///|
/// Computes the match/guard confidentiality label `pc` for a root action or cascade rule.
fn decl_guard_pc(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  target_ent : String,
  cause_ent : String,
  is_action : Bool,
  match_spec : @ontology.MatchSpec,
  from_states : ReadOnlyArray[String]?,
  valid_from_states : ReadOnlyArray[String]?,
  declassified : Map[@ontology.ColRef, Bool],
) -> (Int32, Bool) {
  let mut pc : Int32 = 0
  let mut conditional_sel = false
  if from_states is Some(_) || valid_from_states is Some(_) {
    conditional_sel = true
    for sc in ctx.entity_state_cols.get(target_ent).unwrap_or([]) {
      pc = max_level(
        pc,
        col_confidentiality_level(
          ctx, all_policies, target_ent, sc, declassified,
        ),
      )
    }
  }
  match match_spec {
    @ontology.MatchSpec::MatchByColEq(target_col~, extra_filter~, ..) => {
      // Pure structural `ImmutableRef` with `FieldSensitivity::Public` is a relational addressing key
      // analogous to primary key `"id"`, not a confidential predicate (avoids false rejections on
      // parent-child `MatchByColEq(parent_id = $pid)` under `shows_cols` policies).
      let is_public_structural_ref = match
        ctx.columns.get(@ontology.ColRef::new(target_ent, target_col)) {
        Some(cdecl) =>
          match (cdecl.role, cdecl.sensitivity) {
            (
              @ontology.ColumnRoleKind::ImmutableRef(..),
              @ontology.FieldSensitivity::Public,
            ) => true
            _ => false
          }
        None => false
      }
      if !is_public_structural_ref {
        let col_lvl = col_confidentiality_level(
          ctx, all_policies, target_ent, target_col, declassified,
        )
        if col_lvl > 0 {
          pc = max_level(pc, col_lvl)
          conditional_sel = true
        }
      }
      match extra_filter {
        Some(ef) => {
          let ef_lvl = expr_confidentiality_level(
            ctx, all_policies, ef, declassified,
          )
          if ef_lvl > 0 {
            pc = max_level(pc, ef_lvl)
            conditional_sel = true
          }
        }
        None => ()
      }
    }
    @ontology.MatchSpec::MatchUpFk(fk_col~, parent_ref_col~) => {
      if !is_action {
        let f_lvl = col_confidentiality_level(
          ctx, all_policies, cause_ent, fk_col, declassified,
        )
        if f_lvl > 0 {
          pc = max_level(pc, f_lvl)
          conditional_sel = true
        }
      }
      let p_lvl = col_confidentiality_level(
        ctx, all_policies, target_ent, parent_ref_col, declassified,
      )
      if p_lvl > 0 {
        pc = max_level(pc, p_lvl)
        conditional_sel = true
      }
    }
    @ontology.MatchSpec::MatchBorn(id_expr~)
    | @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) => {
      let id_lvl = expr_confidentiality_level(
        ctx, all_policies, id_expr, declassified,
      )
      if id_lvl > 0 {
        pc = max_level(pc, id_lvl)
        conditional_sel = true
      }
    }
    @ontology.MatchSpec::MatchSelf | @ontology.MatchSpec::MatchConst(..) => ()
  }
  (pc, conditional_sel)
}

///|
/// Validates static explicit + implicit control-flow confidentiality (`L_pc`) across all
/// interactions, reachable cascade rules, activated `GateDecl`s, and all non-Unit `OutcomeSpec`
/// constructors (`D-09.2` Q11, O2, `codex-review-r4 #9`).
fn validate_all_interactions_privacy_flow(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
) -> Unit raise PlanError {
  // Index cascade rules by cause trigger node for fixed-point label propagation
  let rules_by_trigger : Map[TriggerNode, Array[@ontology.CascadeRuleDecl]] = Map([],
  )
  for r in ctx.all_rules {
    let trig = if r.cause_on_born() {
      TriggerNode::Born(entity=r.cause_ent())
    } else {
      TriggerNode::Enters(entity=r.cause_ent(), state=r.cause_state())
    }
    match rules_by_trigger.get(trig) {
      Some(arr) => arr.push(r)
      None => rules_by_trigger[trig] = [r]
    }
  }

  for inter in ctx.all_interactions {
    let declassified : Map[@ontology.ColRef, Bool] = Map([])
    for dcr in inter.declassified_cols {
      declassified[dcr] = true
    }

    let acc : FlowAcc = {
      entity_born_pc: Map([]),
      entity_update_pc: Map([]),
      trigger_pc: Map([]),
    }

    // 1. Validate every root action on the interaction
    for act in inter.actions {
      let is_pure_born = match act.match_spec() {
        @ontology.MatchSpec::MatchBorn(..) => true
        @ontology.MatchSpec::MatchKeyOrBorn(..)
        | @ontology.MatchSpec::MatchByColEq(..)
        | @ontology.MatchSpec::MatchUpFk(..)
        | @ontology.MatchSpec::MatchSelf
        | @ontology.MatchSpec::MatchConst(..) => false
      }
      let is_key_or_born = match act.match_spec() {
        @ontology.MatchSpec::MatchKeyOrBorn(..) => true
        @ontology.MatchSpec::MatchBorn(..)
        | @ontology.MatchSpec::MatchByColEq(..)
        | @ontology.MatchSpec::MatchUpFk(..)
        | @ontology.MatchSpec::MatchSelf
        | @ontology.MatchSpec::MatchConst(..) => false
      }
      let (g_pc, cond_sel) = decl_guard_pc(
        ctx,
        all_policies,
        act.target_ent(),
        "",
        true,
        act.match_spec(),
        act.from_states(),
        act.valid_from_states(),
        declassified,
      )
      check_stmt_privacy_flow(
        ctx,
        all_policies,
        inter.name,
        act.name(),
        act.target_ent(),
        is_pure_born,
        is_key_or_born,
        cond_sel,
        act.body(),
        g_pc,
        declassified,
        acc,
      )
    }

    // 2. Fixed-point propagate `trigger_pc` across reachable cascade rules
    let processed_lvl : Map[TriggerNode, Int32] = Map([])
    let mut changed = true
    let mut rounds : Int32 = 0
    while changed && rounds <= MAX_COMPILED_CASCADE_LAYERS {
      changed = false
      rounds = rounds + 1
      let snapshot : Array[(TriggerNode, Int32)] = []
      for k, v in acc.trigger_pc {
        snapshot.push((k, v))
      }
      for entry in snapshot {
        let (node, cur_lvl) = entry
        let prev_seen = processed_lvl.get(node).unwrap_or(-1)
        if cur_lvl <= prev_seen {
          continue
        }
        processed_lvl[node] = cur_lvl
        changed = true
        for r in rules_by_trigger.get(node).unwrap_or([]) {
          let is_pure_born = match r.match_spec() {
            @ontology.MatchSpec::MatchBorn(..) => true
            @ontology.MatchSpec::MatchKeyOrBorn(..)
            | @ontology.MatchSpec::MatchByColEq(..)
            | @ontology.MatchSpec::MatchUpFk(..)
            | @ontology.MatchSpec::MatchSelf
            | @ontology.MatchSpec::MatchConst(..) => false
          }
          let is_key_or_born = match r.match_spec() {
            @ontology.MatchSpec::MatchKeyOrBorn(..) => true
            @ontology.MatchSpec::MatchBorn(..)
            | @ontology.MatchSpec::MatchByColEq(..)
            | @ontology.MatchSpec::MatchUpFk(..)
            | @ontology.MatchSpec::MatchSelf
            | @ontology.MatchSpec::MatchConst(..) => false
          }
          let (g_pc, cond_sel) = decl_guard_pc(
            ctx,
            all_policies,
            r.target_ent(),
            r.cause_ent(),
            false,
            r.match_spec(),
            r.from_states(),
            r.valid_from_states(),
            declassified,
          )
          let eff_pc = max_level(cur_lvl, g_pc)
          check_stmt_privacy_flow(
            ctx,
            all_policies,
            inter.name,
            r.name(),
            r.target_ent(),
            is_pure_born,
            is_key_or_born,
            cond_sel || cur_lvl > 0,
            r.body(),
            eff_pc,
            declassified,
            acc,
          )
        }
      }
    }

    // 3. Validate all activated `GateDecl`s (public refusal code cannot depend on confidential data, `O2`)
    for g in ctx.all_gates {
      let trig = TriggerNode::Enters(entity=g.entity(), state=g.entered_state())
      if acc.trigger_pc.contains(trig) {
        let pred_lvl = expr_confidentiality_level(
          ctx,
          all_policies,
          g.predicate(),
          declassified,
        )
        let enter_lvl = acc.trigger_pc.get(trig).unwrap_or(0)
        if pred_lvl > 0 || enter_lvl > 0 {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter.name,
            reason="gate '\{g.name()}' (refusal_code='\{g.refusal_code()}') on '\{g.entity()}' depends on confidential column or trigger (pred_lvl=\{pred_lvl}, enter_lvl=\{enter_lvl})",
          )
        }
      }
    }

    // 4. Validate ALL non-Unit `OutcomeSpec` constructors against `L_pc` (`Q11`)
    match inter.outcome {
      @ontology.OutcomeSpec::Unit => ()
      @ontology.OutcomeSpec::CreatedIds(entity~) => {
        let b_pc = acc.entity_born_pc.get(entity).unwrap_or(0)
        if b_pc > 0 {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter.name,
            reason="OutcomeSpec::CreatedIds('\{entity}') exposes row creation driven by confidential control flow (L_pc=\{b_pc})",
          )
        }
      }
      @ontology.OutcomeSpec::UpdatedVersion(entity~) => {
        let u_pc = max_level(
          acc.entity_born_pc.get(entity).unwrap_or(0),
          acc.entity_update_pc.get(entity).unwrap_or(0),
        )
        if u_pc > 0 {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter.name,
            reason="OutcomeSpec::UpdatedVersion('\{entity}') exposes version change driven by confidential control flow (L_pc=\{u_pc})",
          )
        }
      }
      @ontology.OutcomeSpec::Projected(entity~, cols=_) => {
        let p_pc = max_level(
          acc.entity_born_pc.get(entity).unwrap_or(0),
          acc.entity_update_pc.get(entity).unwrap_or(0),
        )
        if p_pc > 0 {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter.name,
            reason="OutcomeSpec::Projected('\{entity}') exposes projected rows driven by confidential control flow (L_pc=\{p_pc})",
          )
        }
      }
    }
  }

  // O2 global gate check: reject any GateDecl reading a `Secret` column if not declassified
  // (catches timer-only or unreferenced gates too).
  let empty_declass : Map[@ontology.ColRef, Bool] = Map([])
  for g in ctx.all_gates {
    let pred_lvl = expr_confidentiality_level(
      ctx,
      all_policies,
      g.predicate(),
      empty_declass,
    )
    if pred_lvl >= 2 {
      // Allow only if at least one interaction explicitly declassifies every secret read by `g`
      let mut has_declass_inter = false
      for inter in ctx.all_interactions {
        let dm : Map[@ontology.ColRef, Bool] = Map([])
        for dcr in inter.declassified_cols {
          dm[dcr] = true
        }
        if expr_confidentiality_level(ctx, all_policies, g.predicate(), dm) == 0 {
          has_declass_inter = true
          break
        }
      }
      if !has_declass_inter {
        raise PlanError::ImplicitConfidentialControlFlowLeak(
          interaction="gate:\{g.name()}",
          reason="gate '\{g.name()}' (refusal_code='\{g.refusal_code()}') on '\{g.entity()}' reads a Secret column without explicit declassification (O2)",
        )
      }
    }
  }
}

///|
/// Inspects whether `expr` carries any caller-supplied parameter or literal constant
/// (prohibited as the source of `PolicyExpr::IsLive` / `IsLiveEntity`, `D-09.2` Q5).
fn expr_has_caller_param_or_literal(expr : @ontology.Expr) -> Bool {
  match expr {
    @ontology.Expr::Param(_)
    | @ontology.Expr::ArgField(_)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull => true
    @ontology.Expr::TargetCol(..)
    | @ontology.Expr::CauseCol(..)
    | @ontology.Expr::JoinCol(..)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::CausePk
    | @ontology.Expr::CallerId
    | @ontology.Expr::NowMs => false
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      expr_has_caller_param_or_literal(row_id_expr)
    @ontology.Expr::Unary(_, inner) => expr_has_caller_param_or_literal(inner)
    @ontology.Expr::Binary(_, lhs, rhs) =>
      expr_has_caller_param_or_literal(lhs) ||
      expr_has_caller_param_or_literal(rhs)
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      expr_has_caller_param_or_literal(cond) ||
      expr_has_caller_param_or_literal(then_expr) ||
      expr_has_caller_param_or_literal(else_expr)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_has_caller_param_or_literal(col_expr) ||
      expr_has_caller_param_or_literal(fallback)
  }
}

///|
/// Resolves the target entity of a foreign-key column `(entity, fk_col)` via
/// `ImmutableRef`, `mutable_ref_target`, or `ForeignKeyConstraint`.
fn resolve_fk_target_entity(
  ctx : CompileCtx,
  entity : String,
  fk_col : String,
) -> (String, String)? {
  let cr = @ontology.ColRef::new(entity, fk_col)
  match ctx.columns.get(cr) {
    Some(cdecl) => {
      match cdecl.role {
        @ontology.ColumnRoleKind::ImmutableRef(target_entity~, parent_ref_col~) =>
          return Some((target_entity, parent_ref_col))
        @ontology.ColumnRoleKind::Fact
        | @ontology.ColumnRoleKind::Derived
        | @ontology.ColumnRoleKind::Registered
        | @ontology.ColumnRoleKind::State(..) => ()
      }
      match cdecl.mutable_ref_target {
        Some(pair) => return Some(pair)
        None => ()
      }
    }
    None => ()
  }
  match ctx.entities.get(entity) {
    Some(spec) =>
      for fk in spec.foreign_keys() {
        if fk.child_fk_col == fk_col {
          return Some((fk.target_entity, fk.parent_ref_col))
        }
      }
    None => ()
  }
  None
}

///|
/// Validates `PolicyExpr::IsLive` and `PolicyExpr::IsLiveEntity` against Q5 dual-layer lock:
/// 1. Unconditionally rejects caller-named subject liveness probes (`is_caller_param_derived=true`,
///    or `subject_expr` referencing `Param`/`ArgField`/literal/non-FK expression) ->
///    `PlanError::CallerNamedSubjectLivenessForbidden`.
/// 2. When navigated via a visible FK column on an authorized row, verifies BOTH the FK column
///    and the target subject entity's liveness/state column are visible under `all_policies` ->
///    otherwise `PlanError::UnauthorizedLivenessDependency`.
fn validate_is_live_in_policy_expr(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  context : String,
  host_entity : String?,
  pe : @ontology.PolicyExpr,
) -> Unit raise PlanError {
  match pe {
    @ontology.PolicyExpr::AllowAll
    | @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::Predicate(_)
    | @ontology.PolicyExpr::OnlyBy(..)
    | @ontology.PolicyExpr::OnlyToExclude => ()
    @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) => {
      validate_is_live_in_policy_expr(
        ctx, all_policies, context, host_entity, a,
      )
      validate_is_live_in_policy_expr(
        ctx, all_policies, context, host_entity, b,
      )
    }
    @ontology.PolicyExpr::Not(inner) =>
      validate_is_live_in_policy_expr(
        ctx, all_policies, context, host_entity, inner,
      )
    @ontology.PolicyExpr::Has(entity~, predicate~) =>
      validate_is_live_in_policy_expr(
        ctx,
        all_policies,
        context,
        Some(entity),
        predicate,
      )
    @ontology.PolicyExpr::IsLive(subject_expr~, is_caller_param_derived~) => {
      if is_caller_param_derived ||
        expr_has_caller_param_or_literal(subject_expr) {
        raise PlanError::CallerNamedSubjectLivenessForbidden(
          context~,
          reason="is_live(subject_expr) forbids caller-named parameter or literal subject probes (Q5)",
        )
      }
      match subject_expr {
        @ontology.Expr::CallerId => ()
        @ontology.Expr::TargetCol(entity~, col~) => {
          let (_, host_vis) = compute_entity_visible_cols(all_policies, entity)
          // Check FK column itself is non-Secret and visible
          match ctx.columns.get(@ontology.ColRef::new(entity, col)) {
            None => raise PlanError::UnknownColumn(entity~, col~, context~)
            Some(cdecl) => {
              if is_secret_sensitivity(cdecl.sensitivity) {
                raise PlanError::UnauthorizedLivenessDependency(
                  context~,
                  entity~,
                  col~,
                )
              }
              match host_vis {
                Some(allowed) =>
                  if !allowed.contains(col) {
                    raise PlanError::UnauthorizedLivenessDependency(
                      context~,
                      entity~,
                      col~,
                    )
                  }
                None => ()
              }
            }
          }
          // Must be a declared FK navigation to a target entity
          match resolve_fk_target_entity(ctx, entity, col) {
            None =>
              raise PlanError::CallerNamedSubjectLivenessForbidden(
                context~,
                reason="is_live target column '\{entity}.\{col}' is not a declared foreign-key navigation (Q5)",
              )
            Some((target_ent, _)) => {
              let (t_count_only, target_vis) = compute_entity_visible_cols(
                all_policies, target_ent,
              )
              if t_count_only {
                raise PlanError::UnauthorizedLivenessDependency(
                  context~,
                  entity=target_ent,
                  col="_erased",
                )
              }
              // Check target entity state columns (liveness columns) are visible and non-Secret
              for sc in ctx.entity_state_cols.get(target_ent).unwrap_or([]) {
                match ctx.columns.get(@ontology.ColRef::new(target_ent, sc)) {
                  Some(sc_decl) =>
                    if is_secret_sensitivity(sc_decl.sensitivity) {
                      raise PlanError::UnauthorizedLivenessDependency(
                        context~,
                        entity=target_ent,
                        col=sc,
                      )
                    }
                  None => ()
                }
                match target_vis {
                  Some(allowed) =>
                    if !allowed.contains(sc) {
                      raise PlanError::UnauthorizedLivenessDependency(
                        context~,
                        entity=target_ent,
                        col=sc,
                      )
                    }
                  None => ()
                }
              }
            }
          }
        }
        _ =>
          raise PlanError::CallerNamedSubjectLivenessForbidden(
            context~,
            reason="is_live(subject_expr) must navigate via an authorized visible FK column or CallerId (Q5)",
          )
      }
    }
    @ontology.PolicyExpr::IsLiveEntity(
      subject_entity~,
      subject_expr~,
      live_col~,
      live_states~,
    ) => {
      if !ctx.entities.contains(subject_entity) {
        raise PlanError::UnknownEntity(entity=subject_entity, context~)
      }
      if expr_has_caller_param_or_literal(subject_expr) {
        raise PlanError::CallerNamedSubjectLivenessForbidden(
          context~,
          reason="is_live_entity('\{subject_entity}') forbids caller-named parameter or literal subject probes (Q5)",
        )
      }
      match subject_expr {
        @ontology.Expr::CallerId => ()
        @ontology.Expr::TargetCol(entity~, col~) => {
          let (_, host_vis) = compute_entity_visible_cols(all_policies, entity)
          match ctx.columns.get(@ontology.ColRef::new(entity, col)) {
            None => raise PlanError::UnknownColumn(entity~, col~, context~)
            Some(cdecl) => {
              if is_secret_sensitivity(cdecl.sensitivity) {
                raise PlanError::UnauthorizedLivenessDependency(
                  context~,
                  entity~,
                  col~,
                )
              }
              match host_vis {
                Some(allowed) =>
                  if !allowed.contains(col) {
                    raise PlanError::UnauthorizedLivenessDependency(
                      context~,
                      entity~,
                      col~,
                    )
                  }
                None => ()
              }
            }
          }
          match resolve_fk_target_entity(ctx, entity, col) {
            Some((target_ent, _)) =>
              if target_ent != subject_entity {
                raise PlanError::CallerNamedSubjectLivenessForbidden(
                  context~,
                  reason="is_live_entity FK '\{entity}.\{col}' targets '\{target_ent}', not '\{subject_entity}'",
                )
              }
            None =>
              raise PlanError::CallerNamedSubjectLivenessForbidden(
                context~,
                reason="is_live_entity column '\{entity}.\{col}' is not a declared foreign-key navigation to '\{subject_entity}'",
              )
          }
        }
        _ =>
          raise PlanError::CallerNamedSubjectLivenessForbidden(
            context~,
            reason="is_live_entity('\{subject_entity}') must navigate via an authorized visible FK column or CallerId (Q5)",
          )
      }
      // Verify liveness column visibility on `subject_entity`
      let (t_count_only, target_vis) = compute_entity_visible_cols(
        all_policies, subject_entity,
      )
      if t_count_only {
        raise PlanError::UnauthorizedLivenessDependency(
          context~,
          entity=subject_entity,
          col="_erased",
        )
      }
      match live_col {
        Some(lc) => {
          match ctx.columns.get(@ontology.ColRef::new(subject_entity, lc)) {
            None =>
              raise PlanError::UnknownColumn(
                entity=subject_entity,
                col=lc,
                context~,
              )
            Some(cdecl) =>
              if is_secret_sensitivity(cdecl.sensitivity) {
                raise PlanError::UnauthorizedLivenessDependency(
                  context~,
                  entity=subject_entity,
                  col=lc,
                )
              }
          }
          match target_vis {
            Some(allowed) =>
              if !allowed.contains(lc) {
                raise PlanError::UnauthorizedLivenessDependency(
                  context~,
                  entity=subject_entity,
                  col=lc,
                )
              }
            None => ()
          }
          let _ = live_states
        }
        None =>
          for sc in ctx.entity_state_cols.get(subject_entity).unwrap_or([]) {
            match ctx.columns.get(@ontology.ColRef::new(subject_entity, sc)) {
              Some(cdecl) =>
                if is_secret_sensitivity(cdecl.sensitivity) {
                  raise PlanError::UnauthorizedLivenessDependency(
                    context~,
                    entity=subject_entity,
                    col=sc,
                  )
                }
              None => ()
            }
            match target_vis {
              Some(allowed) =>
                if !allowed.contains(sc) {
                  raise PlanError::UnauthorizedLivenessDependency(
                    context~,
                    entity=subject_entity,
                    col=sc,
                  )
                }
              None => ()
            }
          }
      }
    }
  }
}

///|
/// Validates all `FieldSensitivity::Personal(subject_entity~, subject_path~)` declarations
/// and compiles deterministic cross-database `SubjectErasurePlan`s (`D-09.3`).
fn build_subject_erasure_plans(
  ctx : CompileCtx,
) -> Array[SubjectErasurePlan] raise PlanError {
  // subject_entity -> (entity -> (personal_cols, path_hops))
  let subject_order : Array[String] = []
  let subject_seen : Map[String, Bool] = Map([])
  let by_subject_ent_cols : Map[(String, String), Array[String]] = Map([])
  let by_subject_ent_hops : Map[(String, String), Array[SubjectPathHop]] = Map([])
  let subject_ents_map : Map[String, Array[String]] = Map([])
  let subject_ents_seen : Map[(String, String), Bool] = Map([])

  for ent_name in ctx.entity_names {
    let spec = ctx.entities[ent_name]
    for c in spec.columns() {
      match c.sensitivity {
        @ontology.FieldSensitivity::Personal(subject_entity~, subject_path~) => {
          if !ctx.entities.contains(subject_entity) {
            raise PlanError::InvalidPersonalSubjectPath(
              entity=ent_name,
              col=c.name,
              subject_entity~,
              reason="unknown subject_entity '\{subject_entity}'",
            )
          }
          if subject_path.length() == 0 {
            raise PlanError::InvalidPersonalSubjectPath(
              entity=ent_name,
              col=c.name,
              subject_entity~,
              reason="subject_path must not be empty",
            )
          }
          // Resolve and verify every hop in `subject_path`
          let hops : Array[SubjectPathHop] = []
          if ent_name == subject_entity &&
            subject_path.length() == 1 &&
            subject_path[0] == "id" {
            // Direct ownership on the subject entity itself
            ()
          } else {
            let mut cur_ent = ent_name
            for h_idx = 0; h_idx < subject_path.length(); h_idx = h_idx + 1 {
              let hop_col = subject_path[h_idx]
              if cur_ent == subject_entity && hop_col == "id" {
                break
              }
              let cr = @ontology.ColRef::new(cur_ent, hop_col)
              if !ctx.columns.contains(cr) {
                raise PlanError::InvalidPersonalSubjectPath(
                  entity=ent_name,
                  col=c.name,
                  subject_entity~,
                  reason="subject_path hop column '\{cur_ent}.\{hop_col}' does not exist",
                )
              }
              match resolve_fk_target_entity(ctx, cur_ent, hop_col) {
                Some((next_ent, pref)) => {
                  hops.push({
                    from_entity: cur_ent,
                    fk_col: hop_col,
                    to_entity: next_ent,
                    parent_ref_col: pref,
                  })
                  cur_ent = next_ent
                }
                None =>
                  if h_idx == subject_path.length() - 1 {
                    // Single-hop convention where `hop_col` holds the `subject_entity.id` directly
                    hops.push({
                      from_entity: cur_ent,
                      fk_col: hop_col,
                      to_entity: subject_entity,
                      parent_ref_col: "id",
                    })
                    cur_ent = subject_entity
                  } else {
                    raise PlanError::InvalidPersonalSubjectPath(
                      entity=ent_name,
                      col=c.name,
                      subject_entity~,
                      reason="intermediate subject_path column '\{cur_ent}.\{hop_col}' is not a declared foreign key",
                    )
                  }
              }
            }
            if cur_ent != subject_entity {
              raise PlanError::InvalidPersonalSubjectPath(
                entity=ent_name,
                col=c.name,
                subject_entity~,
                reason="subject_path resolves to '\{cur_ent}', expected '\{subject_entity}'",
              )
            }
          }

          if !subject_seen.contains(subject_entity) {
            subject_seen[subject_entity] = true
            subject_order.push(subject_entity)
            subject_ents_map[subject_entity] = []
          }
          let se_key = (subject_entity, ent_name)
          if !subject_ents_seen.contains(se_key) {
            subject_ents_seen[se_key] = true
            subject_ents_map[subject_entity].push(ent_name)
            by_subject_ent_cols[se_key] = [c.name]
            by_subject_ent_hops[se_key] = hops
          } else {
            by_subject_ent_cols[se_key].push(c.name)
          }
        }
        @ontology.FieldSensitivity::Public
        | @ontology.FieldSensitivity::Secret => ()
      }
    }
  }

  subject_order.sort_by(String::lexical_compare)
  let out : Array[SubjectErasurePlan] = []

  for subj in subject_order {
    let targets : Array[SubjectErasureTarget] = []
    let ent_list = subject_ents_map.get(subj).unwrap_or([])
    ent_list.sort_by(String::lexical_compare)
    for ent_name in ent_list {
      let se_key = (subj, ent_name)
      let pcols = by_subject_ent_cols.get(se_key).unwrap_or([])
      let hops = by_subject_ent_hops.get(se_key).unwrap_or([])
      targets.push({
        entity: ent_name,
        personal_cols: ReadOnlyArray::from_array(pcols),
        path_hops: ReadOnlyArray::from_array(hops),
      })
    }

    // Collect all direct child `(child_entity, child_fk_col, parent_ref_col)` referencing `subj`
    // so late writes referencing an erased subject are deterministically rejected under `FOR SHARE`.
    let guarded : Array[(String, String, String)] = []
    let g_seen : Map[(String, String, String), Bool] = Map([])
    fn add_guard(child : String, fk_col : String, pref : String) -> Unit {
      let k = (child, fk_col, pref)
      if !g_seen.contains(k) {
        g_seen[k] = true
        guarded.push(k)
      }
    }
    for ent_name in ctx.entity_names {
      let spec = ctx.entities[ent_name]
      for fk in spec.foreign_keys() {
        if fk.target_entity == subj {
          add_guard(ent_name, fk.child_fk_col, fk.parent_ref_col)
        }
      }
      for c in spec.columns() {
        match c.role {
          @ontology.ColumnRoleKind::ImmutableRef(
            target_entity~,
            parent_ref_col~,
          ) =>
            if target_entity == subj {
              add_guard(ent_name, c.name, parent_ref_col)
            }
          @ontology.ColumnRoleKind::Fact
          | @ontology.ColumnRoleKind::Derived
          | @ontology.ColumnRoleKind::Registered
          | @ontology.ColumnRoleKind::State(..) => ()
        }
        match c.mutable_ref_target {
          Some((te, pr)) => if te == subj { add_guard(ent_name, c.name, pr) }
          None => ()
        }
      }
    }
    for tgt in targets {
      if tgt.path_hops.length() == 1 && tgt.path_hops[0].to_entity == subj {
        let h = tgt.path_hops[0]
        add_guard(h.from_entity, h.fk_col, h.parent_ref_col)
      }
    }
    guarded.sort_by(fn(a, b) {
      let c1 = a.0.lexical_compare(b.0)
      if c1 != 0 {
        c1
      } else {
        a.1.lexical_compare(b.1)
      }
    })

    out.push({
      subject_entity: subj,
      targets: ReadOnlyArray::from_array(targets),
      guarded_child_refs: ReadOnlyArray::from_array(guarded),
    })
  }

  out
}
