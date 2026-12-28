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
/// Computes the static confidentiality level of a `PolicyExpr` (exhaustive, zero wildcards, `N-14`).
/// Used to enforce `Q11`/`O2` non-interference on `InteractionDecl.caller_policy` so reading
/// `Secret` or policy-hidden columns without `declassified_cols` cannot create a public admission oracle.
fn policy_expr_confidentiality_level(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  pe : @ontology.PolicyExpr,
  declassified : Map[@ontology.ColRef, Bool],
) -> Int32 {
  match pe {
    @ontology.PolicyExpr::AllowAll
    | @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::OnlyToExclude
    | @ontology.PolicyExpr::OnlyBy(..) => 0
    @ontology.PolicyExpr::Predicate(expr)
    | @ontology.PolicyExpr::IsLive(subject_expr=expr, ..)
    | @ontology.PolicyExpr::IsLiveEntity(subject_expr=expr, ..) =>
      expr_confidentiality_level(ctx, all_policies, expr, declassified)
    @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) =>
      max_level(
        policy_expr_confidentiality_level(ctx, all_policies, a, declassified),
        policy_expr_confidentiality_level(ctx, all_policies, b, declassified),
      )
    @ontology.PolicyExpr::Not(inner) =>
      policy_expr_confidentiality_level(ctx, all_policies, inner, declassified)
    @ontology.PolicyExpr::Has(entity~, predicate~) =>
      max_level(
        entity_existence_level(all_policies, entity),
        policy_expr_confidentiality_level(
          ctx, all_policies, predicate, declassified,
        ),
      )
  }
}

///|
/// Computes the confidentiality level of an entity's row existence under disjunctive `OR` policies
/// (`DEF-C40-03`):
/// - `0` (Public) when there are no positive row policies OR AT LEAST ONE positive `Allow` / `CountOnly`
///   policy grants `AllowAll` (so public readers can observe row existence or count);
/// - `1` (Restricted) when every positive policy restricts rows via a predicate or `OnlyBy`.
fn entity_existence_level(
  all_policies : Array[@ontology.PolicySpec],
  entity : String,
) -> Int32 {
  let mut has_positive_policy = false
  let mut has_public_allow_all = false
  for pol in all_policies {
    if pol.entity != entity {
      continue
    }
    match pol.mode {
      @ontology.PolicyMode::Allow | @ontology.PolicyMode::CountOnly => {
        has_positive_policy = true
        if pol.predicate == @ontology.PolicyExpr::AllowAll {
          has_public_allow_all = true
        }
      }
      @ontology.PolicyMode::OnlyBy(..) => has_positive_policy = true
      @ontology.PolicyMode::OnlyToExclude => ()
    }
  }
  if !has_positive_policy || has_public_allow_all {
    0
  } else {
    1
  }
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
  closure_map : Map[@ontology.ColRef, Array[@ontology.ColRef]],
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
        let exist_lvl = entity_existence_level(all_policies, target_ent)
        if pc > exist_lvl {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter_name,
            reason="decl '\{decl_name}' conditionally creates row in entity '\{target_ent}' (existence level \{exist_lvl}) under confidential control-flow label L_pc=\{pc}",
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
        // `DEF-C40-03`: Also verify every downstream derived column in Graph 1 transitive closure `F(w)`
        let src_cr = @ontology.ColRef::new(target_ent, p.col())
        for dcol in closure_map.get(src_cr).unwrap_or([]) {
          let d_lvl = target_col_confidentiality_level(
            ctx,
            all_policies,
            dcol.entity,
            dcol.col,
          )
          if eff_lvl > d_lvl {
            raise PlanError::ImplicitConfidentialControlFlowLeak(
              interaction=inter_name,
              reason="decl '\{decl_name}' writes '\{target_ent}.\{p.col()}' (L=\{eff_lvl}) flowing via Graph 1 into derived column '\{dcol.entity}.\{dcol.col}' (level \{d_lvl})",
            )
          }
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
        ctx, all_policies, closure_map, inter_name, decl_name, target_ent, is_pure_born,
        is_key_or_born, row_selection_is_conditional, then_branch, next_pc, declassified,
        acc,
      )
      check_stmt_privacy_flow(
        ctx, all_policies, closure_map, inter_name, decl_name, target_ent, is_pure_born,
        is_key_or_born, row_selection_is_conditional, else_branch, next_pc, declassified,
        acc,
      )
    }
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) => {
      check_stmt_privacy_flow(
        ctx, all_policies, closure_map, inter_name, decl_name, target_ent, true,
        true, row_selection_is_conditional, on_born, pc, declassified, acc,
      )
      check_stmt_privacy_flow(
        ctx, all_policies, closure_map, inter_name, decl_name, target_ent, false,
        true, row_selection_is_conditional, on_existing, pc, declassified, acc,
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
  closure_map : Map[@ontology.ColRef, Array[@ontology.ColRef]],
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

    // `DEF-C40-03`: Include `InteractionDecl.caller_policy` in `L_pc` analysis.
    // Because `caller_policy` emits a public `AdmissionDenied` error when false, reading any
    // confidential (`Secret` or policy-hidden/`Personal`) column without `declassified_cols`
    // creates a public refusal/control-flow oracle (`Q11` + `O2`).
    let mut base_pc : Int32 = 0
    match inter.caller_policy {
      Some(cp) => {
        let cp_lvl = policy_expr_confidentiality_level(
          ctx, all_policies, cp, declassified,
        )
        if cp_lvl > 0 {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter.name,
            reason="caller_policy reads confidential column (L_pc=\{cp_lvl}) without explicit declassification, creating a public admission-denial oracle (Q11/O2)",
          )
        }
        base_pc = max_level(base_pc, cp_lvl)
      }
      None => ()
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
        closure_map,
        inter.name,
        act.name(),
        act.target_ent(),
        is_pure_born,
        is_key_or_born,
        cond_sel || base_pc > 0,
        act.body(),
        max_level(base_pc, g_pc),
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
            closure_map,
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
  subject_entities : Array[String],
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
        ctx, all_policies, subject_entities, context, host_entity, a,
      )
      validate_is_live_in_policy_expr(
        ctx, all_policies, subject_entities, context, host_entity, b,
      )
    }
    @ontology.PolicyExpr::Not(inner) =>
      validate_is_live_in_policy_expr(
        ctx, all_policies, subject_entities, context, host_entity, inner,
      )
    @ontology.PolicyExpr::Has(entity~, predicate~) =>
      validate_is_live_in_policy_expr(
        ctx,
        all_policies,
        subject_entities,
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
        @ontology.Expr::CallerId =>
          // `DEF-C40-04`: Fail-Closed whenever `subject_entities.length() != 1` (never silently
          // degrade to `IS NOT NULL` and bypass `_erased = TRUE` checks!).
          if subject_entities.length() != 1 {
            raise PlanError::CallerNamedSubjectLivenessForbidden(
              context~,
              reason="is_live(CallerId) requires exactly 1 declared Personal subject entity (found \{subject_entities.length()}); use PolicyExpr::IsLiveEntity(...) explicitly (Q5)",
            )
          }
        @ontology.Expr::TargetCol(entity~, col~) => {
          match host_entity {
            Some(he) =>
              if entity != he {
                raise PlanError::CallerNamedSubjectLivenessForbidden(
                  context~,
                  reason="is_live TargetCol '\{entity}.\{col}' does not belong to host entity '\{he}' (Q5)",
                )
              }
            None =>
              raise PlanError::CallerNamedSubjectLivenessForbidden(
                context~,
                reason="is_live TargetCol '\{entity}.\{col}' requires a host entity row (Q5)",
              )
          }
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
          match host_entity {
            Some(he) =>
              if entity != he {
                raise PlanError::CallerNamedSubjectLivenessForbidden(
                  context~,
                  reason="is_live_entity TargetCol '\{entity}.\{col}' does not belong to host entity '\{he}' (Q5)",
                )
              }
            None =>
              raise PlanError::CallerNamedSubjectLivenessForbidden(
                context~,
                reason="is_live_entity TargetCol '\{entity}.\{col}' requires a host entity row (Q5)",
              )
          }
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
fn encode_subject_path_key(hops : Array[SubjectPathHop]) -> String {
  if hops.length() == 0 {
    return ""
  }
  let buf = StringBuilder()
  for i = 0; i < hops.length(); i = i + 1 {
    if i > 0 {
      buf.write_char('/')
    }
    let h = hops[i]
    buf.write_string(
      "\{h.from_entity}.\{h.fk_col}->\{h.to_entity}.\{h.parent_ref_col}",
    )
  }
  buf.to_string()
}

///|
/// Validates all `FieldSensitivity::Personal(subject_entity~, subject_path~)` declarations
/// and compiles deterministic cross-database `SubjectErasurePlan`s (`D-09.3`, `DEF-C40-01`).
/// Targets are grouped by `(subject_entity, entity, path_key)` so distinct ownership paths on
/// the same entity (e.g., `buyer_contact -> ["buyer_id"]` vs `seller_contact -> ["seller_id"]`)
/// each receive their own exact `UPDATE` statement without losing paths or touching another subject.
fn build_subject_erasure_plans(
  ctx : CompileCtx,
) -> Array[SubjectErasurePlan] raise PlanError {
  let subject_order : Array[String] = []
  let subject_seen : Map[String, Bool] = Map([])
  let by_subject_path_cols : Map[(String, String, String), Array[String]] = Map([],
  )
  let by_subject_path_hops : Map[
    (String, String, String),
    Array[SubjectPathHop],
  ] = Map([])
  let subject_targets_map : Map[String, Array[(String, String)]] = Map([])
  let subject_targets_seen : Map[(String, String, String), Bool] = Map([])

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
            subject_targets_map[subject_entity] = []
          }
          let path_key = encode_subject_path_key(hops)
          let sep_key = (subject_entity, ent_name, path_key)
          if !subject_targets_seen.contains(sep_key) {
            subject_targets_seen[sep_key] = true
            subject_targets_map[subject_entity].push((ent_name, path_key))
            by_subject_path_cols[sep_key] = [c.name]
            by_subject_path_hops[sep_key] = hops
          } else {
            by_subject_path_cols[sep_key].push(c.name)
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
    let target_list = subject_targets_map.get(subj).unwrap_or([])
    target_list.sort_by(fn(a, b) {
      let c1 = a.0.lexical_compare(b.0)
      if c1 != 0 {
        c1
      } else {
        a.1.lexical_compare(b.1)
      }
    })
    for pair in target_list {
      let (ent_name, path_key) = pair
      let sep_key = (subj, ent_name, path_key)
      let pcols = by_subject_path_cols.get(sep_key).unwrap_or([])
      let hops = by_subject_path_hops.get(sep_key).unwrap_or([])
      targets.push({
        entity: ent_name,
        personal_cols: ReadOnlyArray::from_array(pcols),
        path_hops: ReadOnlyArray::from_array(hops),
      })
    }

    // Collect all direct (1-hop) and transitive multi-hop (k >= 1) FK/ImmutableRef/mutable_ref/Personal
    // descendant paths referencing `subj` so late writes to ANY descendant entity (2-hop, 3-hop,
    // non-Personal descendants, and `parent_ref_col != "id"`) are deterministically rejected under
    // `FOR SHARE` (`D-09.3`, `DEF-C45-01`).
    let edges_by_ent : Map[String, Array[(String, String, String)]] = Map([])
    let edge_seen : Map[(String, String, String, String), Bool] = Map([])
    fn add_fk_edge(
      from_e : String,
      fk_col : String,
      to_e : String,
      pref : String,
    ) -> Unit {
      let ek = (from_e, fk_col, to_e, pref)
      if !edge_seen.contains(ek) {
        edge_seen[ek] = true
        match edges_by_ent.get(from_e) {
          Some(arr) => arr.push((fk_col, to_e, pref))
          None => edges_by_ent[from_e] = [(fk_col, to_e, pref)]
        }
      }
    }
    for ent_name in ctx.entity_names {
      let spec = ctx.entities[ent_name]
      for fk in spec.foreign_keys() {
        add_fk_edge(
          ent_name,
          fk.child_fk_col,
          fk.target_entity,
          fk.parent_ref_col,
        )
      }
      for c in spec.columns() {
        match c.role {
          @ontology.ColumnRoleKind::ImmutableRef(
            target_entity~,
            parent_ref_col~,
          ) => add_fk_edge(ent_name, c.name, target_entity, parent_ref_col)
          @ontology.ColumnRoleKind::Fact
          | @ontology.ColumnRoleKind::Derived
          | @ontology.ColumnRoleKind::Registered
          | @ontology.ColumnRoleKind::State(..) => ()
        }
        match c.mutable_ref_target {
          Some((te, pr)) => add_fk_edge(ent_name, c.name, te, pr)
          None => ()
        }
      }
    }
    for tgt in targets {
      for h in tgt.path_hops {
        add_fk_edge(h.from_entity, h.fk_col, h.to_entity, h.parent_ref_col)
      }
    }
    for _, arr in edges_by_ent {
      arr.sort_by(fn(a, b) {
        let c1 = a.0.lexical_compare(b.0)
        if c1 != 0 {
          c1
        } else {
          let c2 = a.1.lexical_compare(b.1)
          if c2 != 0 {
            c2
          } else {
            a.2.lexical_compare(b.2)
          }
        }
      })
    }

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
      match edges_by_ent.get(ent_name) {
        Some(edges) =>
          for e in edges {
            if e.1 == subj {
              add_guard(ent_name, e.0, e.2)
            }
          }
        None => ()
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

    // Simple cycle-free DFS enumerating all 1-hop & multi-hop descendant paths to `subj`
    let desc_paths_raw : Array[(String, String, ReadOnlyArray[SubjectPathHop])] = []
    let desc_seen : Map[String, Bool] = Map([])
    fn record_desc_path(hops : Array[SubjectPathHop]) -> Unit {
      if hops.length() == 0 {
        return
      }
      let start_e = hops[0].from_entity
      if start_e == subj {
        return
      }
      let pkey = "\{start_e}|\{encode_subject_path_key(hops)}"
      if !desc_seen.contains(pkey) {
        desc_seen[pkey] = true
        desc_paths_raw.push((start_e, pkey, ReadOnlyArray::from_array(hops)))
      }
    }
    // Always include all declared `targets` paths (covering any custom last-hop Personal path)
    for tgt in targets {
      if tgt.entity != subj && tgt.path_hops.length() > 0 {
        let copy : Array[SubjectPathHop] = []
        for h in tgt.path_hops {
          copy.push(h)
        }
        record_desc_path(copy)
      }
    }
    let max_desc_depth : Int32 = 8
    fn dfs_desc_paths(
      cur_ent : String,
      visited : Map[String, Bool],
      cur_path : Array[SubjectPathHop],
    ) -> Unit {
      if cur_path.length() >= max_desc_depth {
        return
      }
      match edges_by_ent.get(cur_ent) {
        None => ()
        Some(edges) =>
          for e in edges {
            let (fk_col, to_ent, pref) = e
            let hop : SubjectPathHop = {
              from_entity: cur_ent,
              fk_col,
              to_entity: to_ent,
              parent_ref_col: pref,
            }
            cur_path.push(hop)
            if to_ent == subj {
              let snap : Array[SubjectPathHop] = []
              for h in cur_path {
                snap.push(h)
              }
              record_desc_path(snap)
            } else if !visited.contains(to_ent) {
              visited[to_ent] = true
              dfs_desc_paths(to_ent, visited, cur_path)
              visited.remove(to_ent)
            }
            let _ = cur_path.pop()
          }
      }
    }
    for ent_name in ctx.entity_names {
      if ent_name == subj {
        continue
      }
      let visited : Map[String, Bool] = Map([(ent_name, true)])
      let cur_path : Array[SubjectPathHop] = []
      dfs_desc_paths(ent_name, visited, cur_path)
    }
    desc_paths_raw.sort_by(fn(a, b) {
      let c1 = a.0.lexical_compare(b.0)
      if c1 != 0 {
        c1
      } else {
        a.1.lexical_compare(b.1)
      }
    })
    let desc_paths : Array[ReadOnlyArray[SubjectPathHop]] = []
    for item in desc_paths_raw {
      desc_paths.push(item.2)
    }

    out.push({
      subject_entity: subj,
      targets: ReadOnlyArray::from_array(targets),
      guarded_child_refs: ReadOnlyArray::from_array(guarded),
      guarded_descendant_paths: ReadOnlyArray::from_array(desc_paths),
    })
  }

  out
}
