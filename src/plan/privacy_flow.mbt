///|
/// Subject ownership key for the write-side orthogonal product confidentiality lattice
/// (`R2-C-02`, `D-04.2`, `L-01`):
/// - `SameRowOwner`: data belonging to the current target row's subject along canonical `path_key`;
/// - `UnprovenSubject`: data from another row/entity without a proven same-row path equivalence
///   (never matches any target column's `SameRowOwner`, so un-declassified cross-row PII cannot flow).
#derive(Eq, Hash)
priv enum SubjectOwnerKey {
  SameRowOwner(entity~ : String, subject_entity~ : String, path_key~ : String)
  UnprovenSubject(
    source_entity~ : String,
    subject_entity~ : String,
    path_key~ : String,
  )
}

///|
/// Orthogonal product confidentiality lattice (`R2-C-02`, `D-04.2`, `L-01`):
/// - `vis_level`: `0 = Public/Visible`, `1 = Policy-hidden (shows_cols / CountOnly / restricted existence)`, `2 = Secret`;
/// - `owners`: set of subject ownership keys tainted into this value/control-flow (`∅` for non-Personal).
/// Lattice order: `src ⊑ dst ⇔ src.vis_level <= dst.vis_level && src.owners ⊆ dst.owners`.
priv struct ConfLabel {
  vis_level : Int32
  owners : Map[SubjectOwnerKey, Bool]
}

///|
fn ConfLabel::bottom() -> ConfLabel {
  { vis_level: 0, owners: Map([]), }
}

///|
fn ConfLabel::from_vis(vis_level : Int32) -> ConfLabel {
  { vis_level, owners: Map([]), }
}

///|
fn ConfLabel::is_bottom(self : ConfLabel) -> Bool {
  self.vis_level == 0 && self.owners.length() == 0
}

///|
fn ConfLabel::join(self : ConfLabel, other : ConfLabel) -> ConfLabel {
  let vis = max_level(self.vis_level, other.vis_level)
  let owners : Map[SubjectOwnerKey, Bool] = Map([])
  for k, _ in self.owners {
    owners[k] = true
  }
  for k, _ in other.owners {
    owners[k] = true
  }
  { vis_level: vis, owners, }
}

///|
fn ConfLabel::flows_to(self : ConfLabel, dst : ConfLabel) -> Bool {
  if self.vis_level > dst.vis_level {
    return false
  }
  for k, _ in self.owners {
    if !dst.owners.contains(k) {
      return false
    }
  }
  true
}

///|
fn ConfLabel::describe(self : ConfLabel) -> String {
  if self.owners.length() == 0 {
    return "(vis=\{self.vis_level}, owners={})"
  }
  let parts : Array[String] = []
  for k, _ in self.owners {
    match k {
      SubjectOwnerKey::SameRowOwner(entity~, subject_entity~, path_key~) =>
        parts.push("SameRow(\{entity},\{subject_entity},\{path_key})")
      SubjectOwnerKey::UnprovenSubject(
        source_entity~,
        subject_entity~,
        path_key~,
      ) =>
        parts.push("Unproven(\{source_entity},\{subject_entity},\{path_key})")
    }
  }
  parts.sort_by(String::lexical_compare)
  let buf = StringBuilder()
  buf.write_string("(vis=\{self.vis_level}, owners={")
  for i = 0; i < parts.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(", ")
    }
    buf.write_string(parts[i])
  }
  buf.write_string("})")
  buf.to_string()
}

///|
/// Context for transporting cause-row subject ownership across a cascade rule's `MatchSpec` (`D-04.2`).
priv struct CauseTransportCtx {
  cause_ent : String
  target_ent : String
  match_spec : @ontology.MatchSpec
}

///|
fn degrade_owners_to_unproven(lbl : ConfLabel) -> ConfLabel {
  if lbl.owners.length() == 0 {
    return lbl
  }
  let owners : Map[SubjectOwnerKey, Bool] = Map([])
  for k, _ in lbl.owners {
    match k {
      SubjectOwnerKey::SameRowOwner(entity~, subject_entity~, path_key~) =>
        owners[SubjectOwnerKey::UnprovenSubject(
          source_entity=entity,
          subject_entity~,
          path_key~,
        )] = true
      SubjectOwnerKey::UnprovenSubject(..) => owners[k] = true
    }
  }
  { vis_level: lbl.vis_level, owners, }
}

///|
fn transport_label_from_cause(
  tctx : CauseTransportCtx,
  src_lbl : ConfLabel,
) -> ConfLabel {
  if src_lbl.owners.length() == 0 {
    return src_lbl
  }
  let owners : Map[SubjectOwnerKey, Bool] = Map([])
  for k, _ in src_lbl.owners {
    match k {
      SubjectOwnerKey::UnprovenSubject(..) => owners[k] = true
      SubjectOwnerKey::SameRowOwner(entity~, subject_entity~, path_key~) =>
        if entity != tctx.cause_ent {
          owners[SubjectOwnerKey::UnprovenSubject(
            source_entity=entity,
            subject_entity~,
            path_key~,
          )] = true
        } else {
          match tctx.match_spec {
            @ontology.MatchSpec::MatchSelf =>
              owners[SubjectOwnerKey::SameRowOwner(
                entity=tctx.target_ent,
                subject_entity~,
                path_key~,
              )] = true
            @ontology.MatchSpec::MatchUpFk(fk_col~, parent_ref_col~) => {
              let prefix_hop = "\{tctx.cause_ent}.\{fk_col}->\{tctx.target_ent}.\{parent_ref_col}"
              let prefix_slash = "\{prefix_hop}/"
              if path_key == prefix_hop {
                owners[SubjectOwnerKey::SameRowOwner(
                  entity=tctx.target_ent,
                  subject_entity~,
                  path_key="",
                )] = true
              } else if path_key.has_prefix(prefix_slash) {
                let rest = path_key.unsafe_substring(
                  start=prefix_slash.length(),
                  end=path_key.length(),
                )
                owners[SubjectOwnerKey::SameRowOwner(
                  entity=tctx.target_ent,
                  subject_entity~,
                  path_key=rest,
                )] = true
              } else {
                owners[SubjectOwnerKey::UnprovenSubject(
                  source_entity=entity,
                  subject_entity~,
                  path_key~,
                )] = true
              }
            }
            @ontology.MatchSpec::MatchByColEq(
              target_col~,
              scalar=@ontology.ScalarRef::CausePkScalar,
              ..
            ) =>
              if tctx.target_ent == tctx.cause_ent && target_col == "id" {
                owners[SubjectOwnerKey::SameRowOwner(
                  entity=tctx.target_ent,
                  subject_entity~,
                  path_key~,
                )] = true
              } else {
                let prep_hop = "\{tctx.target_ent}.\{target_col}->\{tctx.cause_ent}.id"
                let new_pk = if path_key.length() == 0 {
                  prep_hop
                } else {
                  "\{prep_hop}/\{path_key}"
                }
                owners[SubjectOwnerKey::SameRowOwner(
                  entity=tctx.target_ent,
                  subject_entity~,
                  path_key=new_pk,
                )] = true
              }
            @ontology.MatchSpec::MatchByColEq(..)
            | @ontology.MatchSpec::MatchBorn(..)
            | @ontology.MatchSpec::MatchKeyOrBorn(..)
            | @ontology.MatchSpec::MatchConst(..) =>
              owners[SubjectOwnerKey::UnprovenSubject(
                source_entity=entity,
                subject_entity~,
                path_key~,
              )] = true
          }
        }
    }
  }
  { vis_level: src_lbl.vis_level, owners, }
}

///|
/// Returns true iff `(entity, col)` is statically immutable (`Fact` or `ImmutableRef`
/// and not in `ctx.mutable_cols`), ensuring a `subject_path` hop cannot mutate across subjects (`R3-C-01`).
fn is_immutable_subject_hop_col(
  ctx : CompileCtx,
  entity : String,
  col : String,
) -> Bool {
  let cr = @ontology.ColRef::new(entity, col)
  match ctx.columns.get(cr) {
    None => false
    Some(cdecl) => {
      let role_ok = match cdecl.role {
        @ontology.ColumnRoleKind::Fact
        | @ontology.ColumnRoleKind::ImmutableRef(..) => true
        @ontology.ColumnRoleKind::Registered
        | @ontology.ColumnRoleKind::State(..)
        | @ontology.ColumnRoleKind::Derived => false
      }
      role_ok && !ctx.mutable_cols.contains(cr)
    }
  }
}

///|
/// Resolves canonical `SubjectPathHop` chain for a `Personal(subject_entity, subject_path)` column
/// using the exact same single-source hop resolution as `build_subject_erasure_plans`.
fn resolve_personal_subject_hops(
  ctx : CompileCtx,
  ent_name : String,
  subject_entity : String,
  subject_path : ReadOnlyArray[String],
) -> Array[SubjectPathHop]? {
  if subject_path.length() == 0 {
    return None
  }
  let hops : Array[SubjectPathHop] = []
  if ent_name == subject_entity &&
    subject_path.length() == 1 &&
    subject_path[0] == "id" {
    return Some(hops)
  }
  let mut cur_ent = ent_name
  for h_idx = 0; h_idx < subject_path.length(); h_idx = h_idx + 1 {
    let hop_col = subject_path[h_idx]
    if cur_ent == subject_entity && hop_col == "id" {
      break
    }
    let cr = @ontology.ColRef::new(cur_ent, hop_col)
    if !ctx.columns.contains(cr) {
      return None
    }
    if !is_immutable_subject_hop_col(ctx, cur_ent, hop_col) {
      return None
    }
    match resolve_fk_target_entity(ctx, cur_ent, hop_col) {
      Some((next_ent, pref)) => {
        if pref != "id" && !is_immutable_subject_hop_col(ctx, next_ent, pref) {
          return None
        }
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
          hops.push({
            from_entity: cur_ent,
            fk_col: hop_col,
            to_entity: subject_entity,
            parent_ref_col: "id",
          })
          cur_ent = subject_entity
        } else {
          return None
        }
    }
  }
  if cur_ent != subject_entity {
    None
  } else {
    Some(hops)
  }
}

///|
/// Confidentiality lattice levels for visibility dimension:
/// `0 = Public/Visible`, `1 = Policy-hidden (shows_cols / CountOnly)`, `2 = Secret`.
fn max_level(a : Int32, b : Int32) -> Int32 {
  if a >= b {
    a
  } else {
    b
  }
}

///|
/// Resolves the static visibility level of `(entity, col)` under `all_policies` (`0`, `1`, or `2`).
/// Both `Public` and `Personal` columns are governed by `shows_cols` / `CountOnly` for `vis_level`
/// (`D-04.2`), while `Secret` always has `vis_level = 2`.
fn col_vis_level(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  entity : String,
  col : String,
) -> Int32 {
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
  let cr = @ontology.ColRef::new(entity, col)
  match ctx.columns.get(cr) {
    None => 0
    Some(cdecl) =>
      match cdecl.sensitivity {
        @ontology.FieldSensitivity::Secret
        | @ontology.FieldSensitivity::SecretPersonal(..) => 2
        @ontology.FieldSensitivity::Personal(..)
        | @ontology.FieldSensitivity::Public => {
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
/// Resolves the static product-lattice confidentiality label of `(entity, col)` under `all_policies`.
/// Returns `ConfLabel::bottom()` (`(0, ∅)`) when `col` is explicitly listed in `declassified`.
fn col_confidentiality_label(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  entity : String,
  col : String,
  declassified : Map[@ontology.ColRef, Bool],
) -> ConfLabel {
  let cr = @ontology.ColRef::new(entity, col)
  if declassified.contains(cr) {
    return ConfLabel::bottom()
  }
  let vis = col_vis_level(ctx, all_policies, entity, col)
  match ctx.columns.get(cr) {
    None => ConfLabel::from_vis(vis)
    Some(cdecl) =>
      match cdecl.sensitivity {
        @ontology.FieldSensitivity::Personal(subject_entity~, subject_path~)
        | @ontology.FieldSensitivity::SecretPersonal(
          subject_entity~,
          subject_path~,
        ) => {
          let pk = match
            resolve_personal_subject_hops(
              ctx, entity, subject_entity, subject_path,
            ) {
            Some(hops) => encode_subject_path_key(hops)
            None => ""
          }
          {
            vis_level: vis,
            owners: Map([
              (
                SubjectOwnerKey::SameRowOwner(
                  entity~,
                  subject_entity~,
                  path_key=pk,
                ),
                true,
              ),
            ]),
          }
        }
        @ontology.FieldSensitivity::Public
        | @ontology.FieldSensitivity::Secret => ConfLabel::from_vis(vis)
      }
  }
}

///|
/// Returns the target write sensitivity label of `(entity, col)` WITHOUT applying
/// read-side declassification (declassification allows reading a source column into
/// a public branch/target, it does not inflate a public target's confidentiality).
fn target_col_confidentiality_label(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  entity : String,
  col : String,
) -> ConfLabel {
  let empty : Map[@ontology.ColRef, Bool] = Map([])
  col_confidentiality_label(ctx, all_policies, entity, col, empty)
}

///|
/// Computes the product-lattice confidentiality label of an `@ontology.Expr` (exhaustive, zero wildcards, `N-14`).
/// `arg_field_lbl` carries the confidentiality label of the enclosing declaration's `param_expr`
/// (`bottom` when `param_expr` is `None`, i.e., external caller-supplied batch field, `C-01`).
fn expr_confidentiality_label(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  expr : @ontology.Expr,
  declassified : Map[@ontology.ColRef, Bool],
  arg_field_lbl~ : ConfLabel = ConfLabel::bottom(),
  cause_ctx~ : CauseTransportCtx? = None,
  target_ent~ : String? = None,
) -> ConfLabel {
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::Param(_)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::CausePk
    | @ontology.Expr::CallerId
    | @ontology.Expr::NowMs
    | @ontology.Expr::JoinCol(..) => ConfLabel::bottom()
    @ontology.Expr::TargetVersion =>
      match target_ent {
        Some(te) =>
          col_confidentiality_label(
            ctx, all_policies, te, "_version", declassified,
          )
        None => ConfLabel::bottom()
      }
    @ontology.Expr::ArgField(_) => arg_field_lbl
    @ontology.Expr::TargetCol(entity~, col~) =>
      col_confidentiality_label(ctx, all_policies, entity, col, declassified)
    @ontology.Expr::CauseCol(entity~, col~) => {
      let raw = col_confidentiality_label(
        ctx, all_policies, entity, col, declassified,
      )
      match cause_ctx {
        Some(tc) => transport_label_from_cause(tc, raw)
        None => degrade_owners_to_unproven(raw)
      }
    }
    @ontology.Expr::EntityCol(entity~, row_id_expr~, col~) => {
      let row_lbl : ConfLabel = if declassified.contains(
          @ontology.ColRef::new(entity, col),
        ) {
        ConfLabel::bottom()
      } else if entity_blocks_unfiltered_entity_col(all_policies, entity) {
        ConfLabel::from_vis(1)
      } else {
        ConfLabel::bottom()
      }
      let col_lbl = degrade_owners_to_unproven(
        col_confidentiality_label(ctx, all_policies, entity, col, declassified),
      )
      expr_confidentiality_label(
        ctx,
        all_policies,
        row_id_expr,
        declassified,
        arg_field_lbl~,
        cause_ctx~,
        target_ent~,
      )
      .join(col_lbl)
      .join(row_lbl)
    }
    @ontology.Expr::Unary(_, inner) =>
      expr_confidentiality_label(
        ctx,
        all_policies,
        inner,
        declassified,
        arg_field_lbl~,
        cause_ctx~,
        target_ent~,
      )
    @ontology.Expr::Binary(_, lhs, rhs) =>
      expr_confidentiality_label(
        ctx,
        all_policies,
        lhs,
        declassified,
        arg_field_lbl~,
        cause_ctx~,
        target_ent~,
      ).join(
        expr_confidentiality_label(
          ctx,
          all_policies,
          rhs,
          declassified,
          arg_field_lbl~,
          cause_ctx~,
          target_ent~,
        ),
      )
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      expr_confidentiality_label(
        ctx,
        all_policies,
        cond,
        declassified,
        arg_field_lbl~,
        cause_ctx~,
        target_ent~,
      )
      .join(
        expr_confidentiality_label(
          ctx,
          all_policies,
          then_expr,
          declassified,
          arg_field_lbl~,
          cause_ctx~,
          target_ent~,
        ),
      )
      .join(
        expr_confidentiality_label(
          ctx,
          all_policies,
          else_expr,
          declassified,
          arg_field_lbl~,
          cause_ctx~,
          target_ent~,
        ),
      )
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      // `C-05`: Write-side `VisibleOr` MUST propagate full confidentiality of BOTH `col_expr`
      // and `fallback` (covering `Secret`, `Personal`, `shows_cols`-hidden, `CountOnly`,
      // row-policy `EntityCol`, and `ArgField`) so `Personal` or restricted data can never
      // be downgraded into a `Public` column via write-side `VisibleOr`.
      expr_confidentiality_label(
        ctx,
        all_policies,
        col_expr,
        declassified,
        arg_field_lbl~,
        cause_ctx~,
        target_ent~,
      ).join(
        expr_confidentiality_label(
          ctx,
          all_policies,
          fallback,
          declassified,
          arg_field_lbl~,
          cause_ctx~,
          target_ent~,
        ),
      )
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      expr_confidentiality_label(
        ctx,
        all_policies,
        lhs,
        declassified,
        arg_field_lbl~,
        cause_ctx~,
        target_ent~,
      ).join(
        expr_confidentiality_label(
          ctx,
          all_policies,
          rhs,
          declassified,
          arg_field_lbl~,
          cause_ctx~,
          target_ent~,
        ),
      )
    @ontology.Expr::JsonObject(fields~) => {
      let mut acc = ConfLabel::bottom()
      for kv in fields {
        acc = acc.join(
          expr_confidentiality_label(
            ctx,
            all_policies,
            kv.1,
            declassified,
            arg_field_lbl~,
            cause_ctx~,
            target_ent~,
          ),
        )
      }
      acc
    }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) =>
      expr_confidentiality_label(
        ctx,
        all_policies,
        expr,
        declassified,
        arg_field_lbl~,
        cause_ctx~,
        target_ent~,
      )
    @ontology.Expr::StartsWith(expr~, prefix~) =>
      expr_confidentiality_label(
        ctx,
        all_policies,
        expr,
        declassified,
        arg_field_lbl~,
        cause_ctx~,
        target_ent~,
      ).join(
        expr_confidentiality_label(
          ctx,
          all_policies,
          prefix,
          declassified,
          arg_field_lbl~,
          cause_ctx~,
          target_ent~,
        ),
      )
  }
}

///|
/// Returns true iff every execution path through `stmt` performs a `Patch` on the target row
/// (i.e. neither `Skip` nor `Refuse` is reachable, so `_version` always increments symmetrically).
fn stmt_always_patches_target(stmt : @ontology.TransitionStmt) -> Bool {
  match stmt {
    @ontology.TransitionStmt::Skip
    | @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::Delete(_) => false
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
/// Computes the static confidentiality label of a `PolicyExpr` (exhaustive, zero wildcards, `N-14`).
/// Used to enforce `Q11`/`O2` non-interference on `InteractionDecl.caller_policy` so reading
/// `Secret` or policy-hidden/`Personal` columns without `declassified_cols` cannot create a public admission oracle.
fn policy_expr_confidentiality_label(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  pe : @ontology.PolicyExpr,
  declassified : Map[@ontology.ColRef, Bool],
  host_entity~ : String? = None,
) -> ConfLabel {
  match pe {
    @ontology.PolicyExpr::AllowAll
    | @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::OnlyToExclude
    | @ontology.PolicyExpr::OnlyBy(..) => ConfLabel::bottom()
    @ontology.PolicyExpr::Predicate(expr)
    | @ontology.PolicyExpr::IsLive(subject_expr=expr, ..)
    | @ontology.PolicyExpr::IsLiveEntity(subject_expr=expr, ..) =>
      expr_confidentiality_label(
        ctx,
        all_policies,
        expr,
        declassified,
        target_ent=host_entity,
      )
    @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) =>
      policy_expr_confidentiality_label(
        ctx,
        all_policies,
        a,
        declassified,
        host_entity~,
      ).join(
        policy_expr_confidentiality_label(
          ctx,
          all_policies,
          b,
          declassified,
          host_entity~,
        ),
      )
    @ontology.PolicyExpr::Not(inner) =>
      policy_expr_confidentiality_label(
        ctx,
        all_policies,
        inner,
        declassified,
        host_entity~,
      )
    @ontology.PolicyExpr::Has(entity~, predicate~) => {
      let ent_lbl : ConfLabel = if entity_blocks_unfiltered_entity_col(
          all_policies, entity,
        ) &&
        !declassified.contains(@ontology.ColRef::new(entity, "id")) {
        ConfLabel::from_vis(1)
      } else {
        ConfLabel::bottom()
      }
      ent_lbl.join(
        policy_expr_confidentiality_label(
          ctx,
          all_policies,
          predicate,
          declassified,
          host_entity=Some(entity),
        ),
      )
    }
  }
}

///|
/// Computes the confidentiality label of an entity's row existence under disjunctive `OR` policies
/// (`DEF-C40-03`):
/// - `(0, ∅)` (Public) when there are no positive row policies OR AT LEAST ONE positive `Allow` / `CountOnly`
///   policy grants `AllowAll` (so public readers can observe row existence or count);
/// - `(1, ∅)` (Restricted) when every positive policy restricts rows via a predicate or `OnlyBy`.
fn entity_existence_label(
  all_policies : Array[@ontology.PolicySpec],
  entity : String,
) -> ConfLabel {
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
    ConfLabel::bottom()
  } else {
    ConfLabel::from_vis(1)
  }
}

///|
/// Returns `true` iff `entity` lacks unrestricted row-read authorization so an unfiltered
/// write-side `Expr::EntityCol` or `caller_policy` `PolicyExpr::Has` would bypass row access
/// control (`C-04` + `N-01`, `DEF-C8-01`):
/// - Returns `false` ONLY when `entity` has zero policies, OR has at least one
///   `PolicyMode::Allow(predicate == AllowAll)` AND zero `PolicyMode::OnlyToExclude` policies
///   (e.g. `deact_user` with `Allow(AllowAll) + Allow(self)`).
/// - Returns `true` for ANY `OnlyToExclude` (even alongside `Allow(AllowAll)`), and for
///   `Allow(restricted) + CountOnly(AllowAll)`, `OnlyBy + CountOnly(AllowAll)`, `CountOnly`,
///   `OnlyBy`, or restricted `Allow` without `Allow(AllowAll)`.
fn entity_blocks_unfiltered_entity_col(
  all_policies : Array[@ontology.PolicySpec],
  entity : String,
) -> Bool {
  let mut has_any_policy = false
  let mut has_allow_all = false
  for pol in all_policies {
    if pol.entity != entity {
      continue
    }
    has_any_policy = true
    match pol.mode {
      @ontology.PolicyMode::Allow =>
        if pol.predicate == @ontology.PolicyExpr::AllowAll {
          has_allow_all = true
        }
      @ontology.PolicyMode::OnlyToExclude => return true
      @ontology.PolicyMode::OnlyBy(..) | @ontology.PolicyMode::CountOnly => ()
    }
  }
  has_any_policy && !has_allow_all
}

///|
/// Exhaustively rejects any un-declassified write-side `Expr::EntityCol` targeting either:
/// - a row-policy / `OnlyToExclude` / `CountOnly` protected entity (`C-04` + `N-01`), OR
/// - a `Personal` / `shows_cols`-hidden column (`level == 1`) on an `AllowAll` entity,
/// blocking cross-tenant / cross-subject reads even when writing into same-level (`level 1 -> 1`)
/// or higher-level (`level 1 -> 2`) columns.
fn check_no_unfiltered_entity_col_in_expr(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  inter_name : String,
  decl_name : String,
  expr : @ontology.Expr,
  declassified : Map[@ontology.ColRef, Bool],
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
    | @ontology.Expr::Param(_)
    | @ontology.Expr::ArgField(_)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::TargetVersion
    | @ontology.Expr::CausePk
    | @ontology.Expr::CallerId
    | @ontology.Expr::NowMs => ()
    @ontology.Expr::EntityCol(entity~, row_id_expr~, col~) => {
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, row_id_expr, declassified,
      )
      let cr = @ontology.ColRef::new(entity, col)
      if !declassified.contains(cr) {
        if entity_blocks_unfiltered_entity_col(all_policies, entity) {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter_name,
            reason="decl '\{decl_name}' reads policy-restricted entity '\{entity}.\{col}' via write-side EntityCol without explicit declassification (cross-tenant row-policy bypass, C-04/N-01)",
          )
        }
        let col_lbl = col_confidentiality_label(
          ctx, all_policies, entity, col, declassified,
        )
        if col_lbl.vis_level == 1 || col_lbl.owners.length() > 0 {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter_name,
            reason="decl '\{decl_name}' reads Personal/policy-hidden column '\{entity}.\{col}' via write-side EntityCol without explicit declassification (cross-subject/column-policy bypass, C-04/N-01)",
          )
        }
      }
    }
    @ontology.Expr::Unary(_, inner) =>
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, inner, declassified,
      )
    @ontology.Expr::Binary(_, lhs, rhs) => {
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, lhs, declassified,
      )
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, rhs, declassified,
      )
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, cond, declassified,
      )
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, then_expr, declassified,
      )
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, else_expr, declassified,
      )
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, col_expr, declassified,
      )
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, fallback, declassified,
      )
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, lhs, declassified,
      )
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, rhs, declassified,
      )
    }
    @ontology.Expr::JsonObject(fields~) =>
      for kv in fields {
        check_no_unfiltered_entity_col_in_expr(
          ctx,
          all_policies,
          inter_name,
          decl_name,
          kv.1,
          declassified,
        )
      }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) =>
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, expr, declassified,
      )
    @ontology.Expr::StartsWith(expr~, prefix~) => {
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, expr, declassified,
      )
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, prefix, declassified,
      )
    }
  }
}

///|
fn check_no_unfiltered_entity_col_in_policy_expr(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  inter_name : String,
  decl_name : String,
  pe : @ontology.PolicyExpr,
  declassified : Map[@ontology.ColRef, Bool],
) -> Unit raise PlanError {
  match pe {
    @ontology.PolicyExpr::AllowAll
    | @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::OnlyToExclude
    | @ontology.PolicyExpr::OnlyBy(..) => ()
    @ontology.PolicyExpr::Predicate(expr)
    | @ontology.PolicyExpr::IsLive(subject_expr=expr, ..)
    | @ontology.PolicyExpr::IsLiveEntity(subject_expr=expr, ..) =>
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, expr, declassified,
      )
    @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) => {
      check_no_unfiltered_entity_col_in_policy_expr(
        ctx, all_policies, inter_name, decl_name, a, declassified,
      )
      check_no_unfiltered_entity_col_in_policy_expr(
        ctx, all_policies, inter_name, decl_name, b, declassified,
      )
    }
    @ontology.PolicyExpr::Not(inner) =>
      check_no_unfiltered_entity_col_in_policy_expr(
        ctx, all_policies, inter_name, decl_name, inner, declassified,
      )
    @ontology.PolicyExpr::Has(predicate~, ..) =>
      check_no_unfiltered_entity_col_in_policy_expr(
        ctx, all_policies, inter_name, decl_name, predicate, declassified,
      )
  }
}

///|
fn check_no_unfiltered_entity_col_in_stmt(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  inter_name : String,
  decl_name : String,
  stmt : @ontology.TransitionStmt,
  declassified : Map[@ontology.ColRef, Bool],
) -> Unit raise PlanError {
  match stmt {
    @ontology.TransitionStmt::Skip
    | @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::Delete(_) => ()
    @ontology.TransitionStmt::Patch(patches) =>
      for p in patches {
        match p.kind() {
          @ontology.FieldPatchKind::Set(expr~, ..) =>
            check_no_unfiltered_entity_col_in_expr(
              ctx, all_policies, inter_name, decl_name, expr, declassified,
            )
          @ontology.FieldPatchKind::AddDelta(delta~) =>
            check_no_unfiltered_entity_col_in_expr(
              ctx, all_policies, inter_name, decl_name, delta, declassified,
            )
          @ontology.FieldPatchKind::SetState(..) => ()
        }
      }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, cond, declassified,
      )
      check_no_unfiltered_entity_col_in_stmt(
        ctx, all_policies, inter_name, decl_name, then_branch, declassified,
      )
      check_no_unfiltered_entity_col_in_stmt(
        ctx, all_policies, inter_name, decl_name, else_branch, declassified,
      )
    }
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) => {
      check_no_unfiltered_entity_col_in_stmt(
        ctx, all_policies, inter_name, decl_name, on_born, declassified,
      )
      check_no_unfiltered_entity_col_in_stmt(
        ctx, all_policies, inter_name, decl_name, on_existing, declassified,
      )
    }
  }
}

///|
fn check_no_unfiltered_entity_col_in_decl(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  inter_name : String,
  decl_name : String,
  match_spec : @ontology.MatchSpec,
  order : @ontology.OrderSpec?,
  param_expr : @ontology.Expr?,
  body : @ontology.TransitionStmt,
  declassified : Map[@ontology.ColRef, Bool],
) -> Unit raise PlanError {
  match match_spec {
    @ontology.MatchSpec::MatchByColEq(extra_filter=Some(ef), ..) =>
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, ef, declassified,
      )
    @ontology.MatchSpec::MatchBorn(id_expr~)
    | @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) =>
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, id_expr, declassified,
      )
    @ontology.MatchSpec::MatchByColEq(extra_filter=None, ..)
    | @ontology.MatchSpec::MatchUpFk(..)
    | @ontology.MatchSpec::MatchSelf
    | @ontology.MatchSpec::MatchConst(..) => ()
  }
  match order {
    Some(@ontology.OrderSpec::ArgOrder(expr~)) =>
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, expr, declassified,
      )
    Some(@ontology.OrderSpec::ConstOrder(_))
    | Some(@ontology.OrderSpec::TargetColOrder(..))
    | Some(@ontology.OrderSpec::CauseColOrder(..))
    | None => ()
  }
  match param_expr {
    Some(pe) =>
      check_no_unfiltered_entity_col_in_expr(
        ctx, all_policies, inter_name, decl_name, pe, declassified,
      )
    None => ()
  }
  check_no_unfiltered_entity_col_in_stmt(
    ctx, all_policies, inter_name, decl_name, body, declassified,
  )
}

///|
/// Returns the confidentiality label of an entity's `_version` column.
fn entity_version_label(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  entity : String,
) -> ConfLabel {
  ConfLabel::from_vis(col_vis_level(ctx, all_policies, entity, "_version"))
}

///|
/// Accumulator tracking joined `ConfLabel` `pc` reaching each entity's birth/update/state-entry/column-write
/// during static non-interference analysis of one interaction (`R2-C-02`).
priv struct FlowAcc {
  entity_born_pc : Map[String, ConfLabel]
  entity_update_pc : Map[String, ConfLabel]
  trigger_pc : Map[TriggerNode, ConfLabel]
  col_write_pc : Map[@ontology.ColRef, ConfLabel]
}

///|
fn FlowAcc::bump_ent(
  m : Map[String, ConfLabel],
  ent : String,
  lbl : ConfLabel,
) -> Unit {
  match m.get(ent) {
    None => m[ent] = lbl
    Some(prev) => m[ent] = prev.join(lbl)
  }
}

///|
fn FlowAcc::bump_col(
  self : FlowAcc,
  cr : @ontology.ColRef,
  lbl : ConfLabel,
) -> Unit {
  match self.col_write_pc.get(cr) {
    None => self.col_write_pc[cr] = lbl
    Some(prev) => self.col_write_pc[cr] = prev.join(lbl)
  }
}

///|
fn FlowAcc::bump_trigger(
  self : FlowAcc,
  node : TriggerNode,
  lbl : ConfLabel,
) -> Unit {
  match self.trigger_pc.get(node) {
    None => self.trigger_pc[node] = lbl
    Some(prev) => self.trigger_pc[node] = prev.join(lbl)
  }
}

///|
/// Builds the direct reverse Graph-1 adjacency map (`src_col -> direct derived dependents`)
/// from `ctx.derived_defs` (matching `validate_and_build_graph1`, including KP row-existence
/// edges) so `propagate_derived_privacy_flow` propagates confidentiality labels step-by-step
/// across multi-hop derived chains (`#68`).
fn build_derived_reverse_adj(
  ctx : CompileCtx,
) -> Map[@ontology.ColRef, Array[@ontology.ColRef]] {
  let host_kp_cols : Map[String, Array[@ontology.ColRef]] = Map([])
  for dcol, def in ctx.derived_defs {
    match def {
      @ontology.DerivedDef::KeyedProjection(..) =>
        match host_kp_cols.get(dcol.entity) {
          Some(arr) => arr.push(dcol)
          None => host_kp_cols[dcol.entity] = [dcol]
        }
      _ => ()
    }
  }
  let rev_adj : Map[@ontology.ColRef, Array[@ontology.ColRef]] = Map([])
  let rev_seen : Map[(@ontology.ColRef, @ontology.ColRef), Bool] = Map([])
  fn add_edge(src : @ontology.ColRef, dst : @ontology.ColRef) -> Unit {
    let k = (src, dst)
    if !rev_seen.contains(k) {
      rev_seen[k] = true
      match rev_adj.get(src) {
        Some(arr) => arr.push(dst)
        None => rev_adj[src] = [dst]
      }
    }
  }
  fn add_expr_edges(
    expr : @ontology.Expr,
    expr_ent : String,
    dst : @ontology.ColRef,
  ) -> Unit {
    for cr in @ontology.extract_expr_reads(expr) {
      add_edge(cr, dst)
    }
    if expr_uses_target_pk(expr) {
      add_edge(@ontology.ColRef::new(expr_ent, "id"), dst)
    }
  }
  fn add_kp_stream_edges(
    s_ent : String,
    key_cols : ReadOnlyArray[String],
    value_expr : @ontology.Expr,
    reducer : @ontology.ProjectionReducer?,
    filter : @ontology.Expr?,
    dst : @ontology.ColRef,
  ) -> Unit {
    for kc in key_cols {
      add_edge(@ontology.ColRef::new(s_ent, kc), dst)
    }
    add_expr_edges(value_expr, s_ent, dst)
    match reducer {
      Some(@ontology.ProjectionReducer::Sum(re)) =>
        add_expr_edges(re, s_ent, dst)
      Some(@ontology.ProjectionReducer::Count) | None => ()
    }
    match filter {
      Some(f) => add_expr_edges(f, s_ent, dst)
      None => ()
    }
  }
  for dcol, def in ctx.derived_defs {
    match def {
      @ontology.DerivedDef::SameRowScalar(expr~) =>
        add_expr_edges(expr, dcol.entity, dcol)
      @ontology.DerivedDef::GroupAggregate(
        source_entity~,
        group_by_fks~,
        agg~,
        filter~,
      ) => {
        for fk in group_by_fks {
          add_edge(@ontology.ColRef::new(source_entity, fk.child_fk_col), dcol)
          if fk.parent_ref_col != "id" {
            add_edge(
              @ontology.ColRef::new(dcol.entity, fk.parent_ref_col),
              dcol,
            )
          }
        }
        match agg {
          @ontology.AggOp::Count => ()
          @ontology.AggOp::Sum(e)
          | @ontology.AggOp::Average(expr=e, ..)
          | @ontology.AggOp::Any(e)
          | @ontology.AggOp::Every(e) => add_expr_edges(e, source_entity, dcol)
          @ontology.AggOp::WeightedSum(value~, weight~) => {
            add_expr_edges(value, source_entity, dcol)
            add_expr_edges(weight, source_entity, dcol)
          }
        }
        match filter {
          Some(f) => add_expr_edges(f, source_entity, dcol)
          None => ()
        }
        if source_entity != dcol.entity {
          for kp_cr in host_kp_cols.get(source_entity).unwrap_or([]) {
            add_edge(kp_cr, dcol)
          }
        }
      }
      @ontology.DerivedDef::Extremum(
        source_entity~,
        group_by_fks~,
        order_col~,
        value_col~,
        filter~,
        ..
      ) => {
        for fk in group_by_fks {
          add_edge(@ontology.ColRef::new(source_entity, fk.child_fk_col), dcol)
          if fk.parent_ref_col != "id" {
            add_edge(
              @ontology.ColRef::new(dcol.entity, fk.parent_ref_col),
              dcol,
            )
          }
        }
        add_edge(@ontology.ColRef::new(source_entity, order_col), dcol)
        add_edge(@ontology.ColRef::new(source_entity, value_col), dcol)
        match filter {
          Some(f) => add_expr_edges(f, source_entity, dcol)
          None => ()
        }
        if source_entity != dcol.entity {
          for kp_cr in host_kp_cols.get(source_entity).unwrap_or([]) {
            add_edge(kp_cr, dcol)
          }
        }
      }
      @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, target_col~) => {
        add_edge(
          @ontology.ColRef::new(dcol.entity, pointer_fk.child_fk_col),
          dcol,
        )
        add_edge(@ontology.ColRef::new(target_entity, target_col), dcol)
        if pointer_fk.parent_ref_col != "id" {
          add_edge(
            @ontology.ColRef::new(target_entity, pointer_fk.parent_ref_col),
            dcol,
          )
        }
        if target_entity != dcol.entity {
          for kp_cr in host_kp_cols.get(target_entity).unwrap_or([]) {
            add_edge(kp_cr, dcol)
          }
        }
      }
      @ontology.DerivedDef::KeyedProjection(
        source_entity~,
        key_cols~,
        value_expr~,
        reducer~,
        filter~,
        extra_sources~,
      ) => {
        add_kp_stream_edges(
          source_entity, key_cols, value_expr, reducer, filter, dcol,
        )
        if source_entity != dcol.entity {
          for kp_cr in host_kp_cols.get(source_entity).unwrap_or([]) {
            add_edge(kp_cr, dcol)
          }
        }
        for es in extra_sources {
          add_kp_stream_edges(
            es.source_entity,
            es.key_cols,
            es.value_expr,
            es.reducer,
            es.filter,
            dcol,
          )
          if es.source_entity != dcol.entity {
            for kp_cr in host_kp_cols.get(es.source_entity).unwrap_or([]) {
              add_edge(kp_cr, dcol)
            }
          }
        }
      }
    }
  }
  for _, arr in rev_adj {
    arr.sort()
  }
  rev_adj
}

///|
/// Projects a column's confidentiality label onto its visibility dimension (`vis_level`) for
/// intrinsic `DerivedDef` control-flow propagation (`#68`).
/// - Respects per-interaction `declassified` opt-in;
/// - Matches `graph1.mbt` O1 by exempting pure structural addressing keys (`group_by_fks` /
///   `pointer_fk` / `key_cols`) that are `Public` `ImmutableRef` from `shows_cols`/`CountOnly`
///   visibility inflation;
/// - Projects to `vis_level` (`Secret`/`SecretPersonal` -> `2`, `shows_cols`-hidden/`CountOnly`
///   -> `1`, publicly visible `Public`/`Personal` -> `0`) because `Personal` erasure-ownership
///   attribution on derived columns is already enforced by Graph-1 O1, while observable `_version`
///   and KP row-existence side channels depend on hidden confidentiality (`vis_level >= 1`).
fn derived_col_vis_label(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  entity : String,
  col : String,
  declassified : Map[@ontology.ColRef, Bool],
  is_addressing_key~ : Bool = false,
) -> ConfLabel {
  let cr = @ontology.ColRef::new(entity, col)
  if declassified.contains(cr) {
    return ConfLabel::bottom()
  }
  if is_addressing_key {
    match ctx.columns.get(cr) {
      Some(cdecl) =>
        match (cdecl.role, cdecl.sensitivity) {
          (
            @ontology.ColumnRoleKind::ImmutableRef(..),
            @ontology.FieldSensitivity::Public,
          ) => return ConfLabel::bottom()
          _ => ()
        }
      None => ()
    }
  }
  ConfLabel::from_vis(col_vis_level(ctx, all_policies, entity, col))
}

///|
/// Joins visibility confidentiality labels (`vis_level`) of all columns referenced by `expr`
/// other than `trigger_cr` (or including `trigger_cr` when `include_trigger == true`).
fn expr_other_cols_confidentiality_label(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  expr : @ontology.Expr,
  trigger_cr : @ontology.ColRef,
  include_trigger : Bool,
  declassified : Map[@ontology.ColRef, Bool],
  target_ent : String,
) -> ConfLabel {
  let mut lbl = ConfLabel::bottom()
  for cr in @ontology.extract_expr_reads(expr) {
    if include_trigger || cr != trigger_cr {
      lbl = lbl.join(
        derived_col_vis_label(
          ctx,
          all_policies,
          cr.entity,
          cr.col,
          declassified,
        ),
      )
    }
  }
  if expr_uses_target_pk(expr) {
    let id_cr = @ontology.ColRef::new(target_ent, "id")
    if include_trigger || id_cr != trigger_cr {
      lbl = lbl.join(
        derived_col_vis_label(ctx, all_policies, target_ent, "id", declassified),
      )
    }
  }
  lbl
}

///|
/// Computes the intrinsic control-flow confidentiality label contributed by one Graph-1
/// derivation step `trigger_cr -> dcol` (`#68`):
/// - `GroupAggregate`: `filter`, `group_by_fks`, and cross-column confidential reads in `agg`;
/// - `KeyedProjection`: `filter`, `key_cols`, and cross-column confidential reads in `value_expr` / `reducer`
///   across primary & `extra_sources`;
/// - `Extremum`: `filter`, `order_col`, and `group_by_fks`;
/// - `Lookup`: `pointer_fk` (`child_fk_col` and non-`"id"` `parent_ref_col`);
/// - `SameRowScalar`: cross-column confidential reads in `expr` (propagated to any downstream
///   cross-entity derived column).
fn derived_step_control_label(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  trigger_cr : @ontology.ColRef,
  dcol : @ontology.ColRef,
  op_kind : String,
  declassified : Map[@ontology.ColRef, Bool],
) -> ConfLabel {
  let is_delete = op_kind == "deletes"
  match ctx.derived_defs.get(dcol) {
    None => ConfLabel::bottom()
    Some(@ontology.DerivedDef::SameRowScalar(expr~)) =>
      if is_delete || @ontology.extract_expr_reads(expr).contains(trigger_cr) {
        expr_other_cols_confidentiality_label(
          ctx,
          all_policies,
          expr,
          trigger_cr,
          is_delete,
          declassified,
          dcol.entity,
        )
      } else {
        ConfLabel::bottom()
      }
    Some(
      @ontology.DerivedDef::GroupAggregate(
        source_entity~,
        group_by_fks~,
        agg~,
        filter~,
      ),
    ) => {
      let mut lbl = ConfLabel::bottom()
      for fk in group_by_fks {
        lbl = lbl.join(
          derived_col_vis_label(
            ctx,
            all_policies,
            source_entity,
            fk.child_fk_col,
            declassified,
            is_addressing_key=true,
          ),
        )
        if fk.parent_ref_col != "id" {
          lbl = lbl.join(
            derived_col_vis_label(
              ctx,
              all_policies,
              dcol.entity,
              fk.parent_ref_col,
              declassified,
              is_addressing_key=true,
            ),
          )
        }
      }
      match filter {
        Some(f) => {
          let flbl = expr_confidentiality_label(
            ctx,
            all_policies,
            f,
            declassified,
            target_ent=Some(source_entity),
          )
          lbl = lbl.join(ConfLabel::from_vis(flbl.vis_level))
        }
        None => ()
      }
      match agg {
        @ontology.AggOp::Count => ()
        @ontology.AggOp::Sum(e)
        | @ontology.AggOp::Average(expr=e, ..)
        | @ontology.AggOp::Any(e)
        | @ontology.AggOp::Every(e) =>
          if is_delete || @ontology.extract_expr_reads(e).contains(trigger_cr) {
            lbl = lbl.join(
              expr_other_cols_confidentiality_label(
                ctx, all_policies, e, trigger_cr, is_delete, declassified, source_entity,
              ),
            )
          }
        @ontology.AggOp::WeightedSum(value~, weight~) =>
          if is_delete ||
            @ontology.extract_expr_reads(value).contains(trigger_cr) ||
            @ontology.extract_expr_reads(weight).contains(trigger_cr) {
            lbl = lbl.join(
              expr_other_cols_confidentiality_label(
                ctx, all_policies, value, trigger_cr, is_delete, declassified, source_entity,
              ),
            )
            lbl = lbl.join(
              expr_other_cols_confidentiality_label(
                ctx, all_policies, weight, trigger_cr, is_delete, declassified, source_entity,
              ),
            )
          }
      }
      lbl
    }
    Some(
      @ontology.DerivedDef::Extremum(
        source_entity~,
        group_by_fks~,
        order_col~,
        filter~,
        ..
      ),
    ) => {
      let mut lbl = ConfLabel::bottom()
      for fk in group_by_fks {
        lbl = lbl.join(
          derived_col_vis_label(
            ctx,
            all_policies,
            source_entity,
            fk.child_fk_col,
            declassified,
            is_addressing_key=true,
          ),
        )
        if fk.parent_ref_col != "id" {
          lbl = lbl.join(
            derived_col_vis_label(
              ctx,
              all_policies,
              dcol.entity,
              fk.parent_ref_col,
              declassified,
              is_addressing_key=true,
            ),
          )
        }
      }
      lbl = lbl.join(
        derived_col_vis_label(
          ctx, all_policies, source_entity, order_col, declassified,
        ),
      )
      match filter {
        Some(f) => {
          let flbl = expr_confidentiality_label(
            ctx,
            all_policies,
            f,
            declassified,
            target_ent=Some(source_entity),
          )
          lbl = lbl.join(ConfLabel::from_vis(flbl.vis_level))
        }
        None => ()
      }
      lbl
    }
    Some(@ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, ..)) => {
      let mut lbl = derived_col_vis_label(
        ctx,
        all_policies,
        dcol.entity,
        pointer_fk.child_fk_col,
        declassified,
        is_addressing_key=true,
      )
      if pointer_fk.parent_ref_col != "id" {
        lbl = lbl.join(
          derived_col_vis_label(
            ctx,
            all_policies,
            target_entity,
            pointer_fk.parent_ref_col,
            declassified,
            is_addressing_key=true,
          ),
        )
      }
      lbl
    }
    Some(
      @ontology.DerivedDef::KeyedProjection(
        source_entity~,
        key_cols~,
        value_expr~,
        reducer~,
        filter~,
        extra_sources~,
      ),
    ) => {
      let mut lbl = ConfLabel::bottom()
      fn join_stream(
        s_ent : String,
        s_keys : ReadOnlyArray[String],
        s_val : @ontology.Expr,
        s_red : @ontology.ProjectionReducer?,
        s_filt : @ontology.Expr?,
      ) -> Unit {
        for kc in s_keys {
          if kc != "id" {
            lbl = lbl.join(
              derived_col_vis_label(
                ctx,
                all_policies,
                s_ent,
                kc,
                declassified,
                is_addressing_key=true,
              ),
            )
          }
        }
        match s_filt {
          Some(f) => {
            let flbl = expr_confidentiality_label(
              ctx,
              all_policies,
              f,
              declassified,
              target_ent=Some(s_ent),
            )
            lbl = lbl.join(ConfLabel::from_vis(flbl.vis_level))
          }
          None => ()
        }
        if s_ent == trigger_cr.entity {
          if is_delete ||
            @ontology.extract_expr_reads(s_val).contains(trigger_cr) {
            lbl = lbl.join(
              expr_other_cols_confidentiality_label(
                ctx, all_policies, s_val, trigger_cr, is_delete, declassified, s_ent,
              ),
            )
          }
          match s_red {
            Some(@ontology.ProjectionReducer::Sum(re)) =>
              if is_delete ||
                @ontology.extract_expr_reads(re).contains(trigger_cr) {
                lbl = lbl.join(
                  expr_other_cols_confidentiality_label(
                    ctx, all_policies, re, trigger_cr, is_delete, declassified, s_ent,
                  ),
                )
              }
            Some(@ontology.ProjectionReducer::Count) | None => ()
          }
        }
      }
      join_stream(source_entity, key_cols, value_expr, reducer, filter)
      for es in extra_sources {
        join_stream(
          es.source_entity,
          es.key_cols,
          es.value_expr,
          es.reducer,
          es.filter,
        )
      }
      lbl
    }
  }
}

///|
/// Propagates confidentiality label `eff_lbl` step-by-step across Graph 1 from
/// `(target_ent, src_col)` to every downstream derived column `dcol` (`DEF-C40-03`, `R3-C-02`, `#68`):
/// - At each direct Graph-1 edge `u -> dcol`, joins `derived_step_control_label(u -> dcol)`
///   (`filter`, `group_by_fks`, `key_cols`, `order_col`, `pointer_fk`, cross-col exprs) into
///   the propagated label and carries the joined label transitively to downstream derived columns;
/// - Updates `acc.col_write_pc[dcol]` and `acc.entity_update_pc[dcol.entity]`;
/// - Enforces derived column sensitivity/visibility monotonicity;
/// - If `dcol` is a `KeyedProjection` derived column, also bumps `acc.entity_born_pc[dcol.entity]`
///   and verifies `step_lbl.flows_to(entity_existence_label(all_policies, dcol.entity))`;
/// - For cross-row / cross-entity derived columns (`dcol.entity != target_ent || !is_same_row_scalar`)
///   with `!step_lbl.is_bottom()`, verifies `step_lbl.flows_to(entity_version_label(ctx, all_policies, dcol.entity))`.
fn propagate_derived_privacy_flow(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  closure_map : Map[@ontology.ColRef, Array[@ontology.ColRef]],
  derived_rev_adj : Map[@ontology.ColRef, Array[@ontology.ColRef]],
  inter_name : String,
  decl_name : String,
  target_ent : String,
  src_col : String,
  eff_lbl : ConfLabel,
  op_kind : String,
  declassified : Map[@ontology.ColRef, Bool],
  acc : FlowAcc,
) -> Unit raise PlanError {
  let src_cr = @ontology.ColRef::new(target_ent, src_col)
  let reached_lbl : Map[@ontology.ColRef, ConfLabel] = Map([])
  let queue : Array[(@ontology.ColRef, ConfLabel)] = [(src_cr, eff_lbl)]
  let mut q_head : Int32 = 0
  while q_head < queue.length() {
    let (u_cr, in_lbl) = queue[q_head]
    q_head = q_head + 1
    for dcol in derived_rev_adj.get(u_cr).unwrap_or([]) {
      let ctrl_lbl = derived_step_control_label(
        ctx, all_policies, u_cr, dcol, op_kind, declassified,
      )
      let step_lbl = in_lbl.join(ctrl_lbl)
      let merged_lbl = match reached_lbl.get(dcol) {
        None => step_lbl
        Some(prev) =>
          if step_lbl.flows_to(prev) {
            continue
          } else {
            prev.join(step_lbl)
          }
      }
      reached_lbl[dcol] = merged_lbl
      queue.push((dcol, merged_lbl))
    }
  }
  // Defense-in-depth: ensure every node in precomputed `closure_map[src_cr]` is covered
  for dcol in closure_map.get(src_cr).unwrap_or([]) {
    if !reached_lbl.contains(dcol) {
      let ctrl_lbl = derived_step_control_label(
        ctx, all_policies, src_cr, dcol, op_kind, declassified,
      )
      reached_lbl[dcol] = eff_lbl.join(ctrl_lbl)
    }
  }
  let ordered_dcols : Array[@ontology.ColRef] = []
  for dcol, _ in reached_lbl {
    ordered_dcols.push(dcol)
  }
  ordered_dcols.sort()
  for dcol in ordered_dcols {
    let step_lbl = reached_lbl[dcol]
    acc.bump_col(dcol, step_lbl)
    FlowAcc::bump_ent(acc.entity_update_pc, dcol.entity, step_lbl)
    let d_lbl = target_col_confidentiality_label(
      ctx,
      all_policies,
      dcol.entity,
      dcol.col,
    )
    if step_lbl.vis_level > d_lbl.vis_level ||
      (step_lbl.owners.length() > 0 && d_lbl.owners.length() == 0) {
      raise PlanError::ImplicitConfidentialControlFlowLeak(
        interaction=inter_name,
        reason="decl '\{decl_name}' \{op_kind} '\{target_ent}.\{src_col}' (L=\{step_lbl.describe()}) flowing via Graph 1 into derived column '\{dcol.entity}.\{dcol.col}' (\{d_lbl.describe()})",
      )
    }
    let is_kp = match ctx.derived_defs.get(dcol) {
      Some(@ontology.DerivedDef::KeyedProjection(..)) => true
      _ => false
    }
    let is_same_row_scalar = match ctx.derived_defs.get(dcol) {
      Some(@ontology.DerivedDef::SameRowScalar(..)) => true
      _ => false
    }
    if is_kp {
      FlowAcc::bump_ent(acc.entity_born_pc, dcol.entity, step_lbl)
      if !step_lbl.is_bottom() {
        let kp_exist_lbl = entity_existence_label(all_policies, dcol.entity)
        if !step_lbl.flows_to(kp_exist_lbl) {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter_name,
            reason="decl '\{decl_name}' \{op_kind} '\{target_ent}.\{src_col}' (L=\{step_lbl.describe()}) flowing via Graph 1 into KeyedProjection host '\{dcol.entity}' (existence label \{kp_exist_lbl.describe()})",
          )
        }
      }
    }
    if (dcol.entity != target_ent || !is_same_row_scalar) &&
      !step_lbl.is_bottom() {
      let host_ver_lbl = entity_version_label(ctx, all_policies, dcol.entity)
      if !step_lbl.flows_to(host_ver_lbl) {
        raise PlanError::ImplicitConfidentialControlFlowLeak(
          interaction=inter_name,
          reason="decl '\{decl_name}' \{op_kind} '\{target_ent}.\{src_col}' (L=\{step_lbl.describe()}) flowing via Graph 1 into cross-entity derived column '\{dcol.entity}.\{dcol.col}', leaking observable _version on '\{dcol.entity}' (\{host_ver_lbl.describe()})",
        )
      }
    }
  }
}

///|
/// Checks a `TransitionStmt` under ambient control-flow confidentiality label `pc`,
/// enforcing `L_pc ⊔ L_rhs ⊑ L_target` on every field write, refusal code, birth existence,
/// observable `_version` increment, and downstream trigger emission (`D-09.2` Q11, O2, `DEF-C8-02`,
/// `R2-C-02`, `R2-C-03`).
/// `can_born` and `can_update` explicitly model the dual execution tracks:
/// - `MatchBorn` / `KeyOrBornBranch.on_born`: `(can_born=true, can_update=false)`
/// - `MatchKeyOrBorn` (outside `KeyOrBornBranch`): `(can_born=true, can_update=true)`
/// - `KeyOrBornBranch.on_existing` / non-birth match specs: `(can_born=false, can_update=true)`
fn check_stmt_privacy_flow(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  closure_map : Map[@ontology.ColRef, Array[@ontology.ColRef]],
  derived_rev_adj : Map[@ontology.ColRef, Array[@ontology.ColRef]],
  inter_name : String,
  decl_name : String,
  target_ent : String,
  can_born : Bool,
  can_update : Bool,
  row_selection_is_conditional : Bool,
  stmt : @ontology.TransitionStmt,
  pc : ConfLabel,
  declassified : Map[@ontology.ColRef, Bool],
  arg_field_lbl : ConfLabel,
  cause_ctx : CauseTransportCtx?,
  acc : FlowAcc,
) -> Unit raise PlanError {
  match stmt {
    @ontology.TransitionStmt::Skip => ()
    @ontology.TransitionStmt::Refuse(code~, ..) =>
      // Public refusal codes are observable at bottom `(0, ∅)` (`O2` + `Q11` + `R2-C-02`/`R2-C-03`).
      if !pc.is_bottom() {
        raise PlanError::ImplicitConfidentialControlFlowLeak(
          interaction=inter_name,
          reason="decl '\{decl_name}' emits public refusal code '\{code}' under confidential control-flow label L_pc=\{pc.describe()}",
        )
      }
    @ontology.TransitionStmt::Delete(_) => {
      // `F-06`: Physical deletion destroys row existence and every non-derived column,
      // and propagates negative deltas across Graph 1 derived closure `closure_map`.
      // Ambient `L_pc` MUST flow to row existence, `"id"`, `"_version"`, every non-derived
      // column on `target_ent`, and every downstream derived column.
      FlowAcc::bump_ent(acc.entity_update_pc, target_ent, pc)
      let exist_lbl = entity_existence_label(all_policies, target_ent)
      if !pc.flows_to(exist_lbl) {
        raise PlanError::ImplicitConfidentialControlFlowLeak(
          interaction=inter_name,
          reason="decl '\{decl_name}' conditionally deletes row in entity '\{target_ent}' (existence label \{exist_lbl.describe()}) under confidential control-flow label L_pc=\{pc.describe()}",
        )
      }
      let id_lbl = target_col_confidentiality_label(
        ctx, all_policies, target_ent, "id",
      )
      if !pc.flows_to(id_lbl) {
        raise PlanError::ImplicitConfidentialControlFlowLeak(
          interaction=inter_name,
          reason="decl '\{decl_name}' deletes '\{target_ent}.id' (\{id_lbl.describe()}) under confidential control-flow label L_pc=\{pc.describe()}",
        )
      }
      let ver_lbl = entity_version_label(ctx, all_policies, target_ent)
      if !pc.flows_to(ver_lbl) {
        raise PlanError::ImplicitConfidentialControlFlowLeak(
          interaction=inter_name,
          reason="decl '\{decl_name}' deletes row affecting observable _version on '\{target_ent}' (\{ver_lbl.describe()}) under confidential control-flow label L_pc=\{pc.describe()}",
        )
      }
      let id_cr = @ontology.ColRef::new(target_ent, "id")
      acc.bump_col(id_cr, pc)
      propagate_derived_privacy_flow(
        ctx, all_policies, closure_map, derived_rev_adj, inter_name, decl_name, target_ent,
        "id", pc, "deletes", declassified, acc,
      )
      match ctx.entities.get(target_ent) {
        Some(ent_spec) =>
          for c in ent_spec.columns() {
            match c.role {
              @ontology.ColumnRoleKind::Derived => ()
              _ => {
                let tgt_lbl = target_col_confidentiality_label(
                  ctx,
                  all_policies,
                  target_ent,
                  c.name,
                )
                if !pc.flows_to(tgt_lbl) {
                  raise PlanError::ImplicitConfidentialControlFlowLeak(
                    interaction=inter_name,
                    reason="decl '\{decl_name}' deletes '\{target_ent}.\{c.name}' (\{tgt_lbl.describe()}) under confidential control-flow label L_pc=\{pc.describe()}",
                  )
                }
                let src_cr = @ontology.ColRef::new(target_ent, c.name)
                acc.bump_col(src_cr, pc)
                propagate_derived_privacy_flow(
                  ctx,
                  all_policies,
                  closure_map,
                  derived_rev_adj,
                  inter_name,
                  decl_name,
                  target_ent,
                  c.name,
                  pc,
                  "deletes",
                  declassified,
                  acc,
                )
              }
            }
          }
        None => ()
      }
    }
    @ontology.TransitionStmt::Patch(patches) => {
      // `DEF-C8-02`: Even an empty `Patch([])` on a birth-capable track (`MatchBorn` or
      // `MatchKeyOrBorn` outside `KeyOrBornBranch`) inserts a new row and triggers `Born` /
      // `Outbox` / `ExternalProcess` / `Timer` / `CreatedIds` / `on_born` cascades / Graph-1 IVM.
      if can_born {
        FlowAcc::bump_ent(acc.entity_born_pc, target_ent, pc)
        acc.bump_trigger(TriggerNode::Born(entity=target_ent), pc)
        let exist_lbl = entity_existence_label(all_policies, target_ent)
        if !pc.flows_to(exist_lbl) {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter_name,
            reason="decl '\{decl_name}' conditionally creates row in entity '\{target_ent}' (existence label \{exist_lbl.describe()}) under confidential control-flow label L_pc=\{pc.describe()}",
          )
        }
        let id_cr = @ontology.ColRef::new(target_ent, "id")
        acc.bump_col(id_cr, pc)
        propagate_derived_privacy_flow(
          ctx, all_policies, closure_map, derived_rev_adj, inter_name, decl_name,
          target_ent, "id", pc, "creates", declassified, acc,
        )
      }
      if patches.length() == 0 {
        return
      }
      if can_update {
        FlowAcc::bump_ent(acc.entity_update_pc, target_ent, pc)
        if !pc.is_bottom() && row_selection_is_conditional {
          let ver_lbl = entity_version_label(ctx, all_policies, target_ent)
          if !pc.flows_to(ver_lbl) {
            raise PlanError::ImplicitConfidentialControlFlowLeak(
              interaction=inter_name,
              reason="decl '\{decl_name}' conditionally increments observable _version on '\{target_ent}' (\{ver_lbl.describe()}) under confidential control-flow label L_pc=\{pc.describe()}",
            )
          }
        }
      }
      for p in patches {
        let tgt_lbl = target_col_confidentiality_label(
          ctx,
          all_policies,
          target_ent,
          p.col(),
        )
        let rhs_lbl = match p.kind() {
          @ontology.FieldPatchKind::Set(expr~, ..) =>
            expr_confidentiality_label(
              ctx,
              all_policies,
              expr,
              declassified,
              arg_field_lbl~,
              cause_ctx~,
              target_ent=Some(target_ent),
            )
          @ontology.FieldPatchKind::AddDelta(delta~) =>
            expr_confidentiality_label(
              ctx,
              all_policies,
              delta,
              declassified,
              arg_field_lbl~,
              cause_ctx~,
              target_ent=Some(target_ent),
            )
          @ontology.FieldPatchKind::SetState(state~) => {
            acc.bump_trigger(TriggerNode::Enters(entity=target_ent, state~), pc)
            ConfLabel::bottom()
          }
        }
        let eff_lbl = pc.join(rhs_lbl)
        let src_cr = @ontology.ColRef::new(target_ent, p.col())
        acc.bump_col(src_cr, eff_lbl)
        if !eff_lbl.flows_to(tgt_lbl) {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter_name,
            reason="decl '\{decl_name}' writes to '\{target_ent}.\{p.col()}' (\{tgt_lbl.describe()}) with L_pc=\{pc.describe()} ⊔ L_rhs=\{rhs_lbl.describe()} = \{eff_lbl.describe()} without explicit declassification",
          )
        }
        // `DEF-C40-03` + `R3-C-02` + `#68`: Propagate `eff_lbl` across Graph 1 transitive closure `F(w)`
        // into derived columns, cross-entity `entity_update_pc` / KP `entity_born_pc` / `_version`.
        propagate_derived_privacy_flow(
          ctx,
          all_policies,
          closure_map,
          derived_rev_adj,
          inter_name,
          decl_name,
          target_ent,
          p.col(),
          eff_lbl,
          "writes",
          declassified,
          acc,
        )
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
      let c_lbl = expr_confidentiality_label(
        ctx,
        all_policies,
        cond,
        declassified,
        arg_field_lbl~,
        cause_ctx~,
        target_ent=Some(target_ent),
      )
      let next_pc = pc.join(c_lbl)
      // If a confidential condition or ambient `L_pc` decides between patching and skipping/refusing,
      // observable `_version` increment leaks the confidential branch even when the
      // patch only mutates a confidential column (`codex-review-r4 #9`, `C-01`).
      if !next_pc.is_bottom() && can_update {
        let both_patch = stmt_always_patches_target(then_branch) &&
          stmt_always_patches_target(else_branch)
        if !both_patch {
          let ver_lbl = entity_version_label(ctx, all_policies, target_ent)
          if !next_pc.flows_to(ver_lbl) {
            raise PlanError::ImplicitConfidentialControlFlowLeak(
              interaction=inter_name,
              reason="decl '\{decl_name}' branches asymmetrically (patch vs skip/refuse) under confidential label (L_pc=\{next_pc.describe()}), leaking observable _version on '\{target_ent}' (\{ver_lbl.describe()})",
            )
          }
        }
      }
      check_stmt_privacy_flow(
        ctx, all_policies, closure_map, derived_rev_adj, inter_name, decl_name, target_ent,
        can_born, can_update, row_selection_is_conditional, then_branch, next_pc,
        declassified, arg_field_lbl, cause_ctx, acc,
      )
      check_stmt_privacy_flow(
        ctx, all_policies, closure_map, derived_rev_adj, inter_name, decl_name, target_ent,
        can_born, can_update, row_selection_is_conditional, else_branch, next_pc,
        declassified, arg_field_lbl, cause_ctx, acc,
      )
    }
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) => {
      // `R2-C-03`: Branching on row existence (`on_born` vs `on_existing`) incorporates target
      // entity existence & `"id"` confidentiality unless `(target_ent, "id")` is declassified.
      let exist_id_lbl = if declassified.contains(
          @ontology.ColRef::new(target_ent, "id"),
        ) {
        ConfLabel::bottom()
      } else {
        entity_existence_label(all_policies, target_ent).join(
          col_confidentiality_label(
            ctx, all_policies, target_ent, "id", declassified,
          ),
        )
      }
      let branch_pc = pc.join(exist_id_lbl)
      let branch_cond_sel = row_selection_is_conditional ||
        !exist_id_lbl.is_bottom()
      check_stmt_privacy_flow(
        ctx, all_policies, closure_map, derived_rev_adj, inter_name, decl_name, target_ent,
        true, false, branch_cond_sel, on_born, branch_pc, declassified, arg_field_lbl,
        cause_ctx, acc,
      )
      check_stmt_privacy_flow(
        ctx, all_policies, closure_map, derived_rev_adj, inter_name, decl_name, target_ent,
        false, true, branch_cond_sel, on_existing, branch_pc, declassified, arg_field_lbl,
        cause_ctx, acc,
      )
    }
  }
}

///|
/// Computes the confidentiality label contributed by an `OrderSpec` (`C-01`, exhaustive over all 4 variants).
fn decl_order_pc(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  target_ent : String,
  cause_ent : String,
  is_action : Bool,
  order : @ontology.OrderSpec?,
  declassified : Map[@ontology.ColRef, Bool],
  arg_field_lbl : ConfLabel,
  cause_ctx : CauseTransportCtx?,
) -> ConfLabel {
  match order {
    None | Some(@ontology.OrderSpec::ConstOrder(_)) => ConfLabel::bottom()
    Some(@ontology.OrderSpec::TargetColOrder(col~)) =>
      col_confidentiality_label(
        ctx, all_policies, target_ent, col, declassified,
      )
    Some(@ontology.OrderSpec::CauseColOrder(col~)) =>
      if is_action {
        ConfLabel::bottom()
      } else {
        let raw = col_confidentiality_label(
          ctx, all_policies, cause_ent, col, declassified,
        )
        match cause_ctx {
          Some(tc) => transport_label_from_cause(tc, raw)
          None => degrade_owners_to_unproven(raw)
        }
      }
    Some(@ontology.OrderSpec::ArgOrder(expr~)) =>
      expr_confidentiality_label(
        ctx,
        all_policies,
        expr,
        declassified,
        arg_field_lbl~,
        cause_ctx~,
        target_ent=Some(target_ent),
      )
  }
}

///|
/// Computes the match/guard confidentiality label `pc` for a root action or cascade rule
/// (`R2-C-02`, `R2-C-03`).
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
  arg_field_lbl : ConfLabel,
  cause_ctx : CauseTransportCtx?,
) -> (ConfLabel, Bool) {
  let mut pc = ConfLabel::bottom()
  let mut conditional_sel = false
  if from_states is Some(_) || valid_from_states is Some(_) {
    conditional_sel = true
    for sc in ctx.entity_state_cols.get(target_ent).unwrap_or([]) {
      pc = pc.join(
        col_confidentiality_label(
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
        let col_lbl = col_confidentiality_label(
          ctx, all_policies, target_ent, target_col, declassified,
        )
        if !col_lbl.is_bottom() {
          pc = pc.join(col_lbl)
          conditional_sel = true
        }
      }
      match extra_filter {
        Some(ef) => {
          let ef_lbl = expr_confidentiality_label(
            ctx,
            all_policies,
            ef,
            declassified,
            arg_field_lbl~,
            cause_ctx~,
            target_ent=Some(target_ent),
          )
          if !ef_lbl.is_bottom() {
            pc = pc.join(ef_lbl)
            conditional_sel = true
          }
        }
        None => ()
      }
    }
    @ontology.MatchSpec::MatchUpFk(fk_col~, parent_ref_col~) => {
      if !is_action {
        let raw_f = col_confidentiality_label(
          ctx, all_policies, cause_ent, fk_col, declassified,
        )
        let f_lbl = match cause_ctx {
          Some(tc) => transport_label_from_cause(tc, raw_f)
          None => degrade_owners_to_unproven(raw_f)
        }
        if !f_lbl.is_bottom() {
          pc = pc.join(f_lbl)
          conditional_sel = true
        }
      }
      let p_lbl = col_confidentiality_label(
        ctx, all_policies, target_ent, parent_ref_col, declassified,
      )
      if !p_lbl.is_bottom() {
        pc = pc.join(p_lbl)
        conditional_sel = true
      }
    }
    @ontology.MatchSpec::MatchBorn(id_expr~) => {
      let id_lbl = expr_confidentiality_label(
        ctx,
        all_policies,
        id_expr,
        declassified,
        arg_field_lbl~,
        cause_ctx~,
        target_ent=Some(target_ent),
      )
      if !id_lbl.is_bottom() {
        pc = pc.join(id_lbl)
        conditional_sel = true
      }
    }
    @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) => {
      let id_lbl = expr_confidentiality_label(
        ctx,
        all_policies,
        id_expr,
        declassified,
        arg_field_lbl~,
        cause_ctx~,
        target_ent=Some(target_ent),
      )
      if !id_lbl.is_bottom() {
        pc = pc.join(id_lbl)
        conditional_sel = true
      }
      // `R2-C-03`: MatchKeyOrBorn branches on whether `id_expr` already exists in `target_ent`.
      if !declassified.contains(@ontology.ColRef::new(target_ent, "id")) {
        let exist_id_lbl = entity_existence_label(all_policies, target_ent).join(
          col_confidentiality_label(
            ctx, all_policies, target_ent, "id", declassified,
          ),
        )
        if !exist_id_lbl.is_bottom() {
          pc = pc.join(exist_id_lbl)
          conditional_sel = true
        }
      }
    }
    @ontology.MatchSpec::MatchConst(..) =>
      // `R2-C-03`: MatchConst executes iff `const_pk` exists in `target_ent`.
      if !declassified.contains(@ontology.ColRef::new(target_ent, "id")) {
        let exist_id_lbl = entity_existence_label(all_policies, target_ent).join(
          col_confidentiality_label(
            ctx, all_policies, target_ent, "id", declassified,
          ),
        )
        if !exist_id_lbl.is_bottom() {
          pc = pc.join(exist_id_lbl)
          conditional_sel = true
        }
      }
    @ontology.MatchSpec::MatchSelf => ()
  }
  (pc, conditional_sel)
}

///|
/// Exhaustively collects deduplicated host column names referenced by `Expr::TargetCol` on `host_entity`.
fn collect_expr_host_cols(
  expr : @ontology.Expr,
  host_entity : String,
  seen : Map[String, Bool],
  out : Array[String],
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
    | @ontology.Expr::NowMs
    | @ontology.Expr::CauseCol(..)
    | @ontology.Expr::JoinCol(..) => ()
    @ontology.Expr::TargetCol(entity~, col~) =>
      if entity == host_entity && !seen.contains(col) {
        seen[col] = true
        out.push(col)
      }
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      collect_expr_host_cols(row_id_expr, host_entity, seen, out)
    @ontology.Expr::Unary(_, inner) =>
      collect_expr_host_cols(inner, host_entity, seen, out)
    @ontology.Expr::Binary(_, lhs, rhs) => {
      collect_expr_host_cols(lhs, host_entity, seen, out)
      collect_expr_host_cols(rhs, host_entity, seen, out)
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      collect_expr_host_cols(cond, host_entity, seen, out)
      collect_expr_host_cols(then_expr, host_entity, seen, out)
      collect_expr_host_cols(else_expr, host_entity, seen, out)
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      collect_expr_host_cols(col_expr, host_entity, seen, out)
      collect_expr_host_cols(fallback, host_entity, seen, out)
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
      collect_expr_host_cols(lhs, host_entity, seen, out)
      collect_expr_host_cols(rhs, host_entity, seen, out)
    }
    @ontology.Expr::JsonObject(fields~) =>
      for kv in fields {
        collect_expr_host_cols(kv.1, host_entity, seen, out)
      }
    @ontology.Expr::InParam(expr=inner, ..)
    | @ontology.Expr::NotInParam(expr=inner, ..) =>
      collect_expr_host_cols(inner, host_entity, seen, out)
    @ontology.Expr::StartsWith(expr=inner, prefix~) => {
      collect_expr_host_cols(inner, host_entity, seen, out)
      collect_expr_host_cols(prefix, host_entity, seen, out)
    }
  }
}

///|
/// Exhaustively checks whether `expr` references `Expr::TargetPk`.
fn expr_contains_target_pk(expr : @ontology.Expr) -> Bool {
  match expr {
    @ontology.Expr::TargetPk => true
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::Param(_)
    | @ontology.Expr::ArgField(_)
    | @ontology.Expr::TargetCol(..)
    | @ontology.Expr::TargetVersion
    | @ontology.Expr::CauseCol(..)
    | @ontology.Expr::JoinCol(..)
    | @ontology.Expr::CausePk
    | @ontology.Expr::CallerId
    | @ontology.Expr::NowMs => false
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      expr_contains_target_pk(row_id_expr)
    @ontology.Expr::Unary(_, inner) => expr_contains_target_pk(inner)
    @ontology.Expr::Binary(_, lhs, rhs) =>
      expr_contains_target_pk(lhs) || expr_contains_target_pk(rhs)
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      expr_contains_target_pk(cond) ||
      expr_contains_target_pk(then_expr) ||
      expr_contains_target_pk(else_expr)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_contains_target_pk(col_expr) || expr_contains_target_pk(fallback)
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      expr_contains_target_pk(lhs) || expr_contains_target_pk(rhs)
    @ontology.Expr::JsonObject(fields~) => {
      for kv in fields {
        if expr_contains_target_pk(kv.1) {
          return true
        }
      }
      false
    }
    @ontology.Expr::InParam(expr=inner, ..)
    | @ontology.Expr::NotInParam(expr=inner, ..) =>
      expr_contains_target_pk(inner)
    @ontology.Expr::StartsWith(expr=inner, prefix~) =>
      expr_contains_target_pk(inner) || expr_contains_target_pk(prefix)
  }
}

///|
/// Checks that every state column on `entity` declaring `state_val` has bottom confidentiality `(0, ∅)`
/// (respecting optional channel-level `declassified` columns).
fn check_state_val_col_public(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  entity : String,
  state_val : String,
  context : String,
  declassified~ : Map[@ontology.ColRef, Bool] = Map([]),
) -> Unit raise PlanError {
  for sc in ctx.entity_state_cols.get(entity).unwrap_or([]) {
    let matches_st = match ctx.state_col_states.get((entity, sc)) {
      Some(st_set) => st_set.contains(state_val)
      None => true
    }
    if matches_st {
      let lbl = col_confidentiality_label(
        ctx, all_policies, entity, sc, declassified,
      )
      if !lbl.is_bottom() {
        raise PlanError::ImplicitConfidentialControlFlowLeak(
          interaction=context,
          reason="\{context} depends on confidential/hidden state column '\{entity}.\{sc}' (\{lbl.describe()}) for state '\{state_val}' (C-03)",
        )
      }
    }
  }
}

///|
/// Validates static explicit + implicit control-flow confidentiality (`L_pc`) across all
/// interactions (including synthetic `TimerDecl` interactions, `C-02`), reachable cascade rules,
/// activated `GateDecl`s, all non-Unit `OutcomeSpec` constructors, and all async ports
/// (`OutboxDecl`, `ExternalProcessDecl`, `TimerDecl`, `C-03`) (`D-09.2` Q11, O2, `D-04`).
fn validate_all_interactions_privacy_flow(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
  closure_map : Map[@ontology.ColRef, Array[@ontology.ColRef]],
  timer_targets : Array[ValidatedTimerTarget],
  all_outboxes : Array[@ontology.OutboxDecl],
  all_timers : Array[@ontology.TimerDecl],
  all_external_processes : Array[@ontology.ExternalProcessDecl],
) -> Unit raise PlanError {
  let derived_rev_adj = build_derived_reverse_adj(ctx)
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

  // Include both declared interactions AND synthetic `TimerDecl` interactions (`C-02`).
  let checked_interactions : Array[@ontology.InteractionDecl] = []
  for inter in ctx.all_interactions {
    checked_interactions.push(inter)
  }
  for tt in timer_targets {
    match tt.synthetic {
      Some((syn_inter, _)) => checked_interactions.push(syn_inter)
      None => ()
    }
  }

  for inter in checked_interactions {
    let declassified : Map[@ontology.ColRef, Bool] = Map([])
    for dcr in inter.declassified_cols {
      declassified[dcr] = true
    }

    // `DEF-C40-03` + `C-04` + `F-02`: Include `InteractionDecl.caller_policy` AND ordered
    // `caller_guards` in `L_pc` & EntityCol analysis. Because a failing policy/guard emits a
    // public refusal error, reading any confidential (`Secret` or policy-hidden/`Personal`)
    // column or row-policy-protected entity without `declassified_cols` creates a public
    // refusal/control-flow oracle (`Q11` + `O2`).
    let mut base_pc = ConfLabel::bottom()
    match inter.caller_policy {
      Some(cp) => {
        check_no_unfiltered_entity_col_in_policy_expr(
          ctx,
          all_policies,
          inter.name,
          "caller_policy",
          cp,
          declassified,
        )
        let cp_lbl = policy_expr_confidentiality_label(
          ctx, all_policies, cp, declassified,
        )
        if !cp_lbl.is_bottom() {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter.name,
            reason="caller_policy reads confidential column (L_pc=\{cp_lbl.describe()}) without explicit declassification, creating a public admission-denial oracle (Q11/O2)",
          )
        }
        base_pc = base_pc.join(cp_lbl)
      }
      None => ()
    }
    for cg in inter.caller_guards {
      let (guard_code, gp) = cg
      check_no_unfiltered_entity_col_in_policy_expr(
        ctx,
        all_policies,
        inter.name,
        "caller_guard:\{guard_code}",
        gp,
        declassified,
      )
      let gp_lbl = policy_expr_confidentiality_label(
        ctx, all_policies, gp, declassified,
      )
      if !gp_lbl.is_bottom() {
        raise PlanError::ImplicitConfidentialControlFlowLeak(
          interaction=inter.name,
          reason="caller_guard '\{guard_code}' reads confidential column (L_pc=\{gp_lbl.describe()}) without explicit declassification, creating a public admission-denial oracle (Q11/O2)",
        )
      }
      base_pc = base_pc.join(gp_lbl)
    }

    let acc : FlowAcc = {
      entity_born_pc: Map([]),
      entity_update_pc: Map([]),
      trigger_pc: Map([]),
      col_write_pc: Map([]),
    }

    // 1. Validate every root action on the interaction
    for act in inter.actions {
      check_no_unfiltered_entity_col_in_decl(
        ctx,
        all_policies,
        inter.name,
        act.name(),
        act.match_spec(),
        act.order(),
        act.param_expr(),
        act.body(),
        declassified,
      )
      let (can_born, can_update) = match act.match_spec() {
        @ontology.MatchSpec::MatchBorn(..) => (true, false)
        @ontology.MatchSpec::MatchKeyOrBorn(..) => (true, true)
        @ontology.MatchSpec::MatchByColEq(..)
        | @ontology.MatchSpec::MatchUpFk(..)
        | @ontology.MatchSpec::MatchSelf
        | @ontology.MatchSpec::MatchConst(..) => (false, true)
      }
      let arg_field_lbl = match act.param_expr() {
        Some(pe) =>
          expr_confidentiality_label(
            ctx,
            all_policies,
            pe,
            declassified,
            target_ent=Some(act.target_ent()),
          )
        None => ConfLabel::bottom()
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
        arg_field_lbl,
        None,
      )
      // `F-02` (`D-05.2`): `ActionDecl.on_zero_match_refuse` exposes whether >=1 row matched;
      // enforce that its match predicate AND target-entity row existence flow to bottom `(0, ∅)`
      // unless explicitly declassified via `declassified_cols` (blocking CountOnly/OnlyBy oracles).
      match act.on_zero_match_refuse() {
        Some(refuse_code) => {
          let mut zero_match_pc = base_pc.join(g_pc)
          if !declassified.contains(
              @ontology.ColRef::new(act.target_ent(), "id"),
            ) {
            let exist_id_lbl = entity_existence_label(
              all_policies,
              act.target_ent(),
            ).join(
              col_confidentiality_label(
                ctx,
                all_policies,
                act.target_ent(),
                "id",
                declassified,
              ),
            )
            zero_match_pc = zero_match_pc.join(exist_id_lbl)
            if entity_blocks_unfiltered_entity_col(
                all_policies,
                act.target_ent(),
              ) {
              zero_match_pc = zero_match_pc.join(ConfLabel::from_vis(1))
            }
          }
          match act.match_spec() {
            @ontology.MatchSpec::MatchByColEq(target_col~, ..) =>
              zero_match_pc = zero_match_pc.join(
                col_confidentiality_label(
                  ctx,
                  all_policies,
                  act.target_ent(),
                  target_col,
                  declassified,
                ),
              )
            _ => ()
          }
          if !zero_match_pc.is_bottom() {
            raise PlanError::ImplicitConfidentialControlFlowLeak(
              interaction=inter.name,
              reason="action '\{act.name()}' declares on_zero_match_refuse='\{refuse_code}' under confidential match/existence label L_pc=\{zero_match_pc.describe()} without explicit declassification (existence oracle, F-02)",
            )
          }
        }
        None => ()
      }
      let order_pc = decl_order_pc(
        ctx,
        all_policies,
        act.target_ent(),
        "",
        true,
        act.order(),
        declassified,
        arg_field_lbl,
        None,
      )
      let eff_pc = base_pc.join(g_pc).join(order_pc)
      check_stmt_privacy_flow(
        ctx,
        all_policies,
        closure_map,
        derived_rev_adj,
        inter.name,
        act.name(),
        act.target_ent(),
        can_born,
        can_update,
        cond_sel || !base_pc.is_bottom() || !order_pc.is_bottom(),
        act.body(),
        eff_pc,
        declassified,
        arg_field_lbl,
        None,
        acc,
      )
    }

    // 2. Fixed-point propagate `trigger_pc` across reachable cascade rules
    let processed_lbl : Map[TriggerNode, ConfLabel] = Map([])
    let mut changed = true
    let mut rounds : Int32 = 0
    while changed && rounds <= MAX_COMPILED_CASCADE_LAYERS {
      changed = false
      rounds = rounds + 1
      let snapshot : Array[(TriggerNode, ConfLabel)] = []
      for k, v in acc.trigger_pc {
        snapshot.push((k, v))
      }
      for entry in snapshot {
        let (node, cur_lbl) = entry
        let already_covered = match processed_lbl.get(node) {
          None => false
          Some(prev) => cur_lbl.flows_to(prev)
        }
        if already_covered {
          continue
        }
        processed_lbl[node] = match processed_lbl.get(node) {
          None => cur_lbl
          Some(prev) => prev.join(cur_lbl)
        }
        changed = true
        for r in rules_by_trigger.get(node).unwrap_or([]) {
          check_no_unfiltered_entity_col_in_decl(
            ctx,
            all_policies,
            inter.name,
            r.name(),
            r.match_spec(),
            r.order(),
            r.param_expr(),
            r.body(),
            declassified,
          )
          let (can_born, can_update) = match r.match_spec() {
            @ontology.MatchSpec::MatchBorn(..) => (true, false)
            @ontology.MatchSpec::MatchKeyOrBorn(..) => (true, true)
            @ontology.MatchSpec::MatchByColEq(..)
            | @ontology.MatchSpec::MatchUpFk(..)
            | @ontology.MatchSpec::MatchSelf
            | @ontology.MatchSpec::MatchConst(..) => (false, true)
          }
          let tctx : CauseTransportCtx = {
            cause_ent: r.cause_ent(),
            target_ent: r.target_ent(),
            match_spec: r.match_spec(),
          }
          let transported_cur = transport_label_from_cause(tctx, cur_lbl)
          let arg_field_lbl = match r.param_expr() {
            Some(pe) =>
              expr_confidentiality_label(
                ctx,
                all_policies,
                pe,
                declassified,
                cause_ctx=Some(tctx),
                target_ent=Some(r.target_ent()),
              )
            None => ConfLabel::bottom()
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
            arg_field_lbl,
            Some(tctx),
          )
          let order_pc = decl_order_pc(
            ctx,
            all_policies,
            r.target_ent(),
            r.cause_ent(),
            false,
            r.order(),
            declassified,
            arg_field_lbl,
            Some(tctx),
          )
          let eff_pc = transported_cur.join(g_pc).join(order_pc)
          check_stmt_privacy_flow(
            ctx,
            all_policies,
            closure_map,
            derived_rev_adj,
            inter.name,
            r.name(),
            r.target_ent(),
            can_born,
            can_update,
            cond_sel || !transported_cur.is_bottom() || !order_pc.is_bottom(),
            r.body(),
            eff_pc,
            declassified,
            arg_field_lbl,
            Some(tctx),
            acc,
          )
        }
      }
    }

    // 3. Validate all activated `GateDecl`s (public refusal code cannot depend on confidential data, `O2`)
    for g in ctx.all_gates {
      let trig = TriggerNode::Enters(entity=g.entity(), state=g.entered_state())
      if acc.trigger_pc.contains(trig) {
        check_no_unfiltered_entity_col_in_expr(
          ctx,
          all_policies,
          inter.name,
          "gate:\{g.name()}",
          g.predicate(),
          declassified,
        )
        let pred_lbl = expr_confidentiality_label(
          ctx,
          all_policies,
          g.predicate(),
          declassified,
          target_ent=Some(g.entity()),
        )
        let enter_lbl = acc.trigger_pc.get(trig).unwrap_or(ConfLabel::bottom())
        if !pred_lbl.is_bottom() || !enter_lbl.is_bottom() {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter.name,
            reason="gate '\{g.name()}' (refusal_code='\{g.refusal_code()}') on '\{g.entity()}' depends on confidential column or trigger (pred=\{pred_lbl.describe()}, enter=\{enter_lbl.describe()})",
          )
        }
      }
    }

    // 4. Validate ALL non-Unit `OutcomeSpec` constructors against `L_pc` (`Q11`)
    match inter.outcome {
      @ontology.OutcomeSpec::Unit => ()
      @ontology.OutcomeSpec::CreatedIds(entity~) => {
        let b_pc = acc.entity_born_pc.get(entity).unwrap_or(ConfLabel::bottom())
        if !b_pc.is_bottom() {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter.name,
            reason="OutcomeSpec::CreatedIds('\{entity}') exposes row creation driven by confidential control flow (L_pc=\{b_pc.describe()})",
          )
        }
      }
      @ontology.OutcomeSpec::UpdatedVersion(entity~) => {
        let u_pc = acc.entity_born_pc
          .get(entity)
          .unwrap_or(ConfLabel::bottom())
          .join(acc.entity_update_pc.get(entity).unwrap_or(ConfLabel::bottom()))
        if !u_pc.is_bottom() {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter.name,
            reason="OutcomeSpec::UpdatedVersion('\{entity}') exposes version change driven by confidential control flow (L_pc=\{u_pc.describe()})",
          )
        }
      }
      @ontology.OutcomeSpec::Projected(entity~, cols=_) => {
        let p_pc = acc.entity_born_pc
          .get(entity)
          .unwrap_or(ConfLabel::bottom())
          .join(acc.entity_update_pc.get(entity).unwrap_or(ConfLabel::bottom()))
        if !p_pc.is_bottom() {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter.name,
            reason="OutcomeSpec::Projected('\{entity}') exposes projected rows driven by confidential control flow (L_pc=\{p_pc.describe()})",
          )
        }
      }
    }

    // 5. Validate async port trigger paths (`OutboxDecl`, `ExternalProcessDecl`, `TimerDecl`)
    //    require `L_pc == (0, ∅)` so confidential control flow cannot drive externally observable
    //    side effects (`C-03`, `F-08`).
    for ob in all_outboxes {
      // `F-08` (`D-07.3`): Scoped `trigger_interactions` restrict which interactions can trigger `ob`
      if ob.trigger_interactions.length() > 0 &&
        !ob.trigger_interactions.contains(inter.name) {
        continue
      }
      if ob.trigger_on_born ||
        (ob.trigger_state is None && ob.trigger_pred is Some(_)) {
        let b_pc = acc.entity_born_pc
          .get(ob.source_entity)
          .unwrap_or(ConfLabel::bottom())
        if !b_pc.is_bottom() {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter.name,
            reason="outbox '\{ob.name}' on '\{ob.source_entity}' triggered on birth under confidential control-flow label L_pc=\{b_pc.describe()} (C-03)",
          )
        }
      }
      match ob.trigger_state {
        Some(st) => {
          let t_pc = acc.trigger_pc
            .get(TriggerNode::Enters(entity=ob.source_entity, state=st))
            .unwrap_or(ConfLabel::bottom())
          if !t_pc.is_bottom() {
            raise PlanError::ImplicitConfidentialControlFlowLeak(
              interaction=inter.name,
              reason="outbox '\{ob.name}' on '\{ob.source_entity}' triggered on state '\{st}' under confidential control-flow label L_pc=\{t_pc.describe()} (C-03)",
            )
          }
          if !ob.trigger_on_enter_only {
            let u_pc = acc.entity_update_pc
              .get(ob.source_entity)
              .unwrap_or(ConfLabel::bottom())
            if !u_pc.is_bottom() {
              raise PlanError::ImplicitConfidentialControlFlowLeak(
                interaction=inter.name,
                reason="outbox '\{ob.name}' on '\{ob.source_entity}' (trigger_on_enter_only=false) triggered on update under confidential control-flow label L_pc=\{u_pc.describe()} (C-03)",
              )
            }
          }
        }
        None =>
          if !ob.trigger_on_born &&
            ob.trigger_pred is Some(_) &&
            !ob.trigger_on_enter_only {
            let u_pc = acc.entity_update_pc
              .get(ob.source_entity)
              .unwrap_or(ConfLabel::bottom())
            if !u_pc.is_bottom() {
              raise PlanError::ImplicitConfidentialControlFlowLeak(
                interaction=inter.name,
                reason="outbox '\{ob.name}' on '\{ob.source_entity}' (trigger_on_enter_only=false) triggered on update under confidential control-flow label L_pc=\{u_pc.describe()} (F-08)",
              )
            }
          }
      }
      match ob.trigger_pred {
        Some(pred) => {
          let pcols : Array[String] = []
          collect_expr_host_cols(pred, ob.source_entity, Map([]), pcols)
          for pcol in pcols {
            let w_pc = acc.col_write_pc
              .get(@ontology.ColRef::new(ob.source_entity, pcol))
              .unwrap_or(ConfLabel::bottom())
            if !w_pc.is_bottom() {
              raise PlanError::ImplicitConfidentialControlFlowLeak(
                interaction=inter.name,
                reason="outbox '\{ob.name}' trigger_pred column '\{ob.source_entity}.\{pcol}' written under confidential label L=\{w_pc.describe()} (F-08)",
              )
            }
          }
        }
        None => ()
      }
    }

    for ep in all_external_processes {
      // `F-08` (`D-07.3`): Scoped `trigger_interactions` restrict which interactions can arm `ep`
      if ep.trigger_interactions.length() > 0 &&
        !ep.trigger_interactions.contains(inter.name) {
        continue
      }
      if ep.trigger_on_born ||
        (ep.trigger_state is None && ep.trigger_pred is Some(_)) {
        let b_pc = acc.entity_born_pc
          .get(ep.host_entity)
          .unwrap_or(ConfLabel::bottom())
        if !b_pc.is_bottom() {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter.name,
            reason="external process '\{ep.name}' on '\{ep.host_entity}' triggered on birth under confidential control-flow label L_pc=\{b_pc.describe()} (C-03)",
          )
        }
      }
      match ep.trigger_state {
        Some(st) => {
          let t_pc = acc.trigger_pc
            .get(TriggerNode::Enters(entity=ep.host_entity, state=st))
            .unwrap_or(ConfLabel::bottom())
          if !t_pc.is_bottom() {
            raise PlanError::ImplicitConfidentialControlFlowLeak(
              interaction=inter.name,
              reason="external process '\{ep.name}' on '\{ep.host_entity}' triggered on state '\{st}' under confidential control-flow label L_pc=\{t_pc.describe()} (C-03)",
            )
          }
          if !ep.trigger_on_enter_only {
            let u_pc = acc.entity_update_pc
              .get(ep.host_entity)
              .unwrap_or(ConfLabel::bottom())
            if !u_pc.is_bottom() {
              raise PlanError::ImplicitConfidentialControlFlowLeak(
                interaction=inter.name,
                reason="external process '\{ep.name}' on '\{ep.host_entity}' (trigger_on_enter_only=false) triggered on update under confidential control-flow label L_pc=\{u_pc.describe()} (C-03)",
              )
            }
          }
        }
        None =>
          if !ep.trigger_on_born &&
            ep.trigger_pred is Some(_) &&
            !ep.trigger_on_enter_only {
            let u_pc = acc.entity_update_pc
              .get(ep.host_entity)
              .unwrap_or(ConfLabel::bottom())
            if !u_pc.is_bottom() {
              raise PlanError::ImplicitConfidentialControlFlowLeak(
                interaction=inter.name,
                reason="external process '\{ep.name}' on '\{ep.host_entity}' (trigger_on_enter_only=false) triggered on update under confidential control-flow label L_pc=\{u_pc.describe()} (F-08)",
              )
            }
          }
      }
      match ep.trigger_pred {
        Some(pred) => {
          let pcols : Array[String] = []
          collect_expr_host_cols(pred, ep.host_entity, Map([]), pcols)
          for pcol in pcols {
            let w_pc = acc.col_write_pc
              .get(@ontology.ColRef::new(ep.host_entity, pcol))
              .unwrap_or(ConfLabel::bottom())
            if !w_pc.is_bottom() {
              raise PlanError::ImplicitConfidentialControlFlowLeak(
                interaction=inter.name,
                reason="external process '\{ep.name}' trigger_pred column '\{ep.host_entity}.\{pcol}' written under confidential label L=\{w_pc.describe()} (F-08)",
              )
            }
          }
        }
        None => ()
      }
    }

    for tm in all_timers {
      let b_pc = acc.entity_born_pc
        .get(tm.host_entity)
        .unwrap_or(ConfLabel::bottom())
      if !b_pc.is_bottom() {
        raise PlanError::ImplicitConfidentialControlFlowLeak(
          interaction=inter.name,
          reason="timer '\{tm.name}' on '\{tm.host_entity}' armed on host birth under confidential control-flow label L_pc=\{b_pc.describe()} (C-03)",
        )
      }
      for st in tm.active_states {
        let t_pc = acc.trigger_pc
          .get(TriggerNode::Enters(entity=tm.host_entity, state=st))
          .unwrap_or(ConfLabel::bottom())
        if !t_pc.is_bottom() {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter.name,
            reason="timer '\{tm.name}' on '\{tm.host_entity}' enters active state '\{st}' under confidential control-flow label L_pc=\{t_pc.describe()} (C-03)",
          )
        }
      }
      if tm.active_states.length() > 0 {
        for sc in ctx.entity_state_cols.get(tm.host_entity).unwrap_or([]) {
          let mut owns_active = false
          match ctx.state_col_states.get((tm.host_entity, sc)) {
            Some(st_set) =>
              for ast in tm.active_states {
                if st_set.contains(ast) {
                  owns_active = true
                  break
                }
              }
            None => owns_active = true
          }
          if !owns_active {
            continue
          }
          let w_pc = acc.col_write_pc
            .get(@ontology.ColRef::new(tm.host_entity, sc))
            .unwrap_or(ConfLabel::bottom())
          if !w_pc.is_bottom() {
            raise PlanError::ImplicitConfidentialControlFlowLeak(
              interaction=inter.name,
              reason="timer '\{tm.name}' on '\{tm.host_entity}' mutates state column '\{sc}' under confidential control-flow label L_pc=\{w_pc.describe()} (C-03)",
            )
          }
        }
      }
      let timing_cols : Array[String] = [tm.due_at_col]
      match tm.schedule {
        @ontology.TimerSchedule::DirectDueCol => ()
        @ontology.TimerSchedule::DelayFromSource(source_ts_col~, ..) =>
          timing_cols.push(source_ts_col)
        @ontology.TimerSchedule::CalendarDayCutover(
          source_ts_col~,
          timezone_col~,
          ..
        ) => {
          timing_cols.push(source_ts_col)
          match timezone_col {
            Some(tzc) => timing_cols.push(tzc)
            None => ()
          }
        }
      }
      for tcol in timing_cols {
        let w_pc = acc.col_write_pc
          .get(@ontology.ColRef::new(tm.host_entity, tcol))
          .unwrap_or(ConfLabel::bottom())
        if !w_pc.is_bottom() {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction=inter.name,
            reason="timer '\{tm.name}' timing column '\{tm.host_entity}.\{tcol}' written under confidential label L=\{w_pc.describe()} (C-03)",
          )
        }
      }
    }
  }

  // 6. Static confidentiality checks on async port trigger/schedule/correlation columns (`C-03`, `R2-C-01`, `F-08`)
  let empty_declass : Map[@ontology.ColRef, Bool] = Map([])
  for ob in all_outboxes {
    let ob_declass : Map[@ontology.ColRef, Bool] = Map([])
    for dcr in ob.declassified_cols {
      ob_declass[dcr] = true
    }
    match ob.trigger_state {
      Some(st) =>
        check_state_val_col_public(
          ctx,
          all_policies,
          ob.source_entity,
          st,
          "outbox:\{ob.name}",
          declassified=ob_declass,
        )
      None => ()
    }
    match ob.trigger_pred {
      Some(pred) => {
        let mut pred_lbl = expr_confidentiality_label(
          ctx,
          all_policies,
          pred,
          ob_declass,
          target_ent=Some(ob.source_entity),
        )
        if expr_contains_target_pk(pred) {
          pred_lbl = pred_lbl.join(
            col_confidentiality_label(
              ctx,
              all_policies,
              ob.source_entity,
              "id",
              ob_declass,
            ),
          )
        }
        if !pred_lbl.is_bottom() {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction="outbox:\{ob.name}",
            reason="outbox '\{ob.name}' trigger_pred has non-bottom confidentiality label \{pred_lbl.describe()} without declassified_cols (F-08)",
          )
        }
      }
      None => ()
    }
  }
  for ep in all_external_processes {
    let ep_declass : Map[@ontology.ColRef, Bool] = Map([])
    for dcr in ep.declassified_cols {
      ep_declass[dcr] = true
    }
    match ep.trigger_state {
      Some(st) =>
        check_state_val_col_public(
          ctx,
          all_policies,
          ep.host_entity,
          st,
          "external_process:\{ep.name}",
          declassified=ep_declass,
        )
      None => ()
    }
    for st in ep.active_states {
      check_state_val_col_public(
        ctx,
        all_policies,
        ep.host_entity,
        st,
        "external_process:\{ep.name}",
        declassified=ep_declass,
      )
    }
    for st in ep.late_success_host_states {
      check_state_val_col_public(
        ctx,
        all_policies,
        ep.host_entity,
        st,
        "external_process:\{ep.name}",
        declassified=ep_declass,
      )
    }
    match ep.trigger_pred {
      Some(pred) => {
        let mut pred_lbl = expr_confidentiality_label(
          ctx,
          all_policies,
          pred,
          ep_declass,
          target_ent=Some(ep.host_entity),
        )
        if expr_contains_target_pk(pred) {
          pred_lbl = pred_lbl.join(
            col_confidentiality_label(
              ctx,
              all_policies,
              ep.host_entity,
              "id",
              ep_declass,
            ),
          )
        }
        if !pred_lbl.is_bottom() {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction="external_process:\{ep.name}",
            reason="external process '\{ep.name}' trigger_pred has non-bottom confidentiality label \{pred_lbl.describe()} without declassified_cols (F-08)",
          )
        }
      }
      None => ()
    }
    // `R2-C-01` (`D-04.1`): `ExternalProcessDecl.causal_root_col` MUST have bottom confidentiality
    // `(0, ∅)` (forbidding `Personal`/`Secret`/hidden/`CountOnly`, isomorphic to `TimerDecl.causal_root_col`).
    match ep.causal_root_col {
      Some(rcol) => {
        let lbl = col_confidentiality_label(
          ctx,
          all_policies,
          ep.host_entity,
          rcol,
          empty_declass,
        )
        if !lbl.is_bottom() {
          raise PlanError::ImplicitConfidentialControlFlowLeak(
            interaction="external_process:\{ep.name}",
            reason="external process '\{ep.name}' causal_root_col '\{ep.host_entity}.\{rcol}' has non-bottom confidentiality label \{lbl.describe()} (Personal/Secret/hidden/CountOnly forbidden, R2-C-01)",
          )
        }
      }
      None => ()
    }
  }
  for tm in all_timers {
    let check_tm_col = fn(
      col : String,
      label : String,
    ) -> Unit raise PlanError {
      let lbl = col_confidentiality_label(
        ctx,
        all_policies,
        tm.host_entity,
        col,
        empty_declass,
      )
      if !lbl.is_bottom() {
        raise PlanError::ImplicitConfidentialControlFlowLeak(
          interaction="timer:\{tm.name}",
          reason="timer '\{tm.name}' \{label} column '\{tm.host_entity}.\{col}' has non-bottom confidentiality label \{lbl.describe()} (Personal/Secret/hidden/CountOnly forbidden, C-03)",
        )
      }
    }
    check_tm_col(tm.due_at_col, "due_at_col")
    match tm.schedule {
      @ontology.TimerSchedule::DirectDueCol => ()
      @ontology.TimerSchedule::DelayFromSource(source_ts_col~, ..) =>
        check_tm_col(source_ts_col, "source_ts_col")
      @ontology.TimerSchedule::CalendarDayCutover(
        source_ts_col~,
        timezone_col~,
        ..
      ) => {
        check_tm_col(source_ts_col, "source_ts_col")
        match timezone_col {
          Some(tzc) => check_tm_col(tzc, "timezone_col")
          None => ()
        }
      }
    }
    match tm.causal_root_col {
      Some(rcol) => check_tm_col(rcol, "causal_root_col")
      None => ()
    }
    for st in tm.active_states {
      check_state_val_col_public(
        ctx,
        all_policies,
        tm.host_entity,
        st,
        "timer:\{tm.name}",
      )
    }
  }

  // O2 global gate check: reject any GateDecl reading a `Secret` column or un-declassified
  // row-policy `EntityCol` if not declassified (catches timer-only or unreferenced gates too).
  for g in ctx.all_gates {
    let pred_lbl = expr_confidentiality_label(
      ctx,
      all_policies,
      g.predicate(),
      empty_declass,
      target_ent=Some(g.entity()),
    )
    let mut has_unfiltered_ec = false
    let _ : Unit = check_no_unfiltered_entity_col_in_expr(
      ctx,
      all_policies,
      "gate:\{g.name()}",
      "gate:\{g.name()}",
      g.predicate(),
      empty_declass,
    ) catch {
      _ => has_unfiltered_ec = true
    }
    if pred_lbl.vis_level >= 2 || has_unfiltered_ec {
      // Allow only if at least one interaction (including synthetic timer interactions)
      // explicitly declassifies every secret / EntityCol read by `g`
      let mut has_declass_inter = false
      for inter in checked_interactions {
        let dm : Map[@ontology.ColRef, Bool] = Map([])
        for dcr in inter.declassified_cols {
          dm[dcr] = true
        }
        let mut ec_ok = true
        let _ : Unit = check_no_unfiltered_entity_col_in_expr(
          ctx,
          all_policies,
          inter.name,
          "gate:\{g.name()}",
          g.predicate(),
          dm,
        ) catch {
          _ => ec_ok = false
        }
        if ec_ok &&
          expr_confidentiality_label(
            ctx,
            all_policies,
            g.predicate(),
            dm,
            target_ent=Some(g.entity()),
          ).is_bottom() {
          has_declass_inter = true
          break
        }
      }
      if !has_declass_inter {
        raise PlanError::ImplicitConfidentialControlFlowLeak(
          interaction="gate:\{g.name()}",
          reason="gate '\{g.name()}' (refusal_code='\{g.refusal_code()}') on '\{g.entity()}' reads a Secret column or policy-restricted EntityCol without explicit declassification (O2/C-04)",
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
    | @ontology.Expr::TargetVersion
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
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      expr_has_caller_param_or_literal(lhs) ||
      expr_has_caller_param_or_literal(rhs)
    @ontology.Expr::JsonObject(fields~) => {
      if fields.length() == 0 {
        return true
      }
      for kv in fields {
        if expr_has_caller_param_or_literal(kv.1) {
          return true
        }
      }
      false
    }
    @ontology.Expr::InParam(..) | @ontology.Expr::NotInParam(..) => true
    @ontology.Expr::StartsWith(expr~, prefix~) =>
      expr_has_caller_param_or_literal(expr) ||
      expr_has_caller_param_or_literal(prefix)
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
          if live_states.length() == 0 {
            raise PlanError::CallerNamedSubjectLivenessForbidden(
              context~,
              reason="is_live_entity('\{subject_entity}') with live_col '\{lc}' must declare at least one live_state (Q5)",
            )
          }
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
        }
        None => {
          if live_states.length() > 0 {
            raise PlanError::CallerNamedSubjectLivenessForbidden(
              context~,
              reason="is_live_entity('\{subject_entity}') with live_col=None must not declare non-empty live_states (Q5)",
            )
          }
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
fn is_low_cardinality_erasure_type(vt : @ontology.ColumnValueType) -> Bool {
  match vt {
    @ontology.ColumnValueType::Bool => true
    @ontology.ColumnValueType::Decimal(precision~, ..) => precision <= 2
    _ => false
  }
}

///|
fn collect_entity_neq_col_edges(
  spec : @ontology.EntitySpec,
) -> Array[(String, String)] {
  let edges : Array[(String, String)] = []
  fn scan_expr(expr : @ontology.Expr) -> Unit {
    match expr {
      @ontology.Expr::Binary(@ontology.BinaryOp::Neq, lhs, rhs) =>
        match (lhs, rhs) {
          (
            @ontology.Expr::TargetCol(col=ca, ..),
            @ontology.Expr::TargetCol(col=cb, ..),
          ) => edges.push((ca, cb))
          _ => {
            scan_expr(lhs)
            scan_expr(rhs)
          }
        }
      @ontology.Expr::Unary(
        @ontology.UnaryOp::Not,
        @ontology.Expr::Binary(@ontology.BinaryOp::Eq, lhs, rhs),
      ) =>
        match (lhs, rhs) {
          (
            @ontology.Expr::TargetCol(col=ca, ..),
            @ontology.Expr::TargetCol(col=cb, ..),
          ) => edges.push((ca, cb))
          _ => {
            scan_expr(lhs)
            scan_expr(rhs)
          }
        }
      @ontology.Expr::Binary(_, lhs, rhs) => {
        scan_expr(lhs)
        scan_expr(rhs)
      }
      @ontology.Expr::Unary(_, inner) => scan_expr(inner)
      @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
        scan_expr(cond)
        scan_expr(then_expr)
        scan_expr(else_expr)
      }
      @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
        scan_expr(col_expr)
        scan_expr(fallback)
      }
      @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
        scan_expr(lhs)
        scan_expr(rhs)
      }
      @ontology.Expr::JsonObject(fields~) =>
        for kv in fields {
          scan_expr(kv.1)
        }
      @ontology.Expr::InParam(expr~, ..)
      | @ontology.Expr::NotInParam(expr~, ..) => scan_expr(expr)
      @ontology.Expr::StartsWith(expr~, prefix~) => {
        scan_expr(expr)
        scan_expr(prefix)
      }
      _ => ()
    }
  }
  for chk in spec.checks() {
    match chk {
      @ontology.CheckConstraint::NeqCols(col_a~, col_b~, ..) =>
        edges.push((col_a, col_b))
      @ontology.CheckConstraint::Predicate(expr~, ..) => scan_expr(expr)
    }
  }
  edges
}

///|
/// Validates `R2-C-05` (`D-04.4`, `L-02`) scoped to one `SubjectErasureTarget.personal_cols`:
/// 1. Any `UniqueCols`, `SymmetricUnique`, or `KeyedProjection` natural key containing `>= 1`
///    column from `target.personal_cols`, where none of those columns is nullable and ALL of
///    them have low-cardinality type (`Bool` or `Decimal(p <= 2)`), is rejected at compile time.
/// 2. On the undirected `NeqCols` / `TargetCol <> TargetCol` graph over `Bool` columns, every
///    connected component of non-null erased `Bool` columns in `target.personal_cols` MUST be
///    bipartite (no self-loops or odd cycles) and adjacent to at most 1 distinct non-erased `Bool`
///    column (and if 1, only adjacent to nodes of a single parity color).
fn validate_erasure_target_cardinality_and_neq_bool(
  spec : @ontology.EntitySpec,
  subject_entity : String,
  target_personal_cols : ReadOnlyArray[String],
) -> Unit raise PlanError {
  let ent_name = spec.name()
  let col_by_name : Map[String, @ontology.ColumnDecl] = Map([])
  for c in spec.columns() {
    col_by_name[c.name] = c
  }
  let target_set : Map[String, Bool] = Map([])
  for cname in target_personal_cols {
    target_set[cname] = true
  }

  // 1. Composite & single-column unique low-cardinality check (`R2-C-05`, `C-07`)
  let unique_sets : Array[(String, Array[String])] = []
  for uq in spec.uniques() {
    match uq {
      @ontology.UniqueConstraint::UniqueCols(name~, cols~) => {
        let arr : Array[String] = []
        for c in cols {
          arr.push(c)
        }
        unique_sets.push(("UniqueCols(\{name})", arr))
      }
      @ontology.UniqueConstraint::SymmetricUnique(name~, col_a~, col_b~) =>
        unique_sets.push(("SymmetricUnique(\{name})", [col_a, col_b]))
      @ontology.UniqueConstraint::PartialUnique(name~, cols~, ..) => {
        let arr : Array[String] = []
        for c in cols {
          arr.push(c)
        }
        unique_sets.push(("PartialUnique(\{name})", arr))
      }
    }
  }
  for d in spec.derived() {
    match d.def() {
      @ontology.DerivedDef::KeyedProjection(key_cols~, ..) => {
        let arr : Array[String] = []
        for kc in key_cols {
          if kc != "id" {
            arr.push(kc)
          }
        }
        if arr.length() > 0 {
          unique_sets.push(("KeyedProjection(\{d.col()})", arr))
        }
      }
      _ => ()
    }
  }
  for uq_entry in unique_sets {
    let (uq_label, cols) = uq_entry
    let erased_in_uq : Array[@ontology.ColumnDecl] = []
    for cname in cols {
      if target_set.contains(cname) {
        match col_by_name.get(cname) {
          Some(cdecl) => erased_in_uq.push(cdecl)
          None => ()
        }
      }
    }
    if erased_in_uq.length() > 0 {
      let mut has_nullable = false
      let mut has_high_card = false
      for cdecl in erased_in_uq {
        if cdecl.nullable {
          has_nullable = true
          break
        }
        if !is_low_cardinality_erasure_type(cdecl.value_type) {
          has_high_card = true
          break
        }
      }
      if !has_nullable && !has_high_card {
        raise PlanError::InvalidPersonalSubjectPath(
          entity=ent_name,
          col=erased_in_uq[0].name,
          subject_entity~,
          reason="\{uq_label} contains non-null low-cardinality Personal column(s) (Bool / Decimal(p<=2)) with no nullable or high-cardinality Personal column in the same erasure target (R2-C-05/C-07)",
        )
      }
    }
  }

  // 2. Scoped `NeqCols` non-null `Personal Bool` bipartiteness & `<= 1` external neighbor check (`R2-C-05`, `L-02`)
  let erased_nonnull_bools : Array[String] = []
  let erased_nonnull_set : Map[String, Bool] = Map([])
  let erased_nullable_set : Map[String, Bool] = Map([])
  for cname in target_personal_cols {
    match col_by_name.get(cname) {
      Some(cdecl) =>
        if cdecl.nullable {
          erased_nullable_set[cname] = true
        } else if cdecl.value_type == @ontology.ColumnValueType::Bool {
          erased_nonnull_bools.push(cname)
          erased_nonnull_set[cname] = true
        }
      None => ()
    }
  }
  if erased_nonnull_bools.length() == 0 {
    return
  }
  erased_nonnull_bools.sort_by(String::lexical_compare)

  let adj : Map[String, Array[String]] = Map([])
  let ext_adj : Map[String, Array[String]] = Map([])
  for b in erased_nonnull_bools {
    adj[b] = []
    ext_adj[b] = []
  }
  let is_bool_col = fn(name : String) -> Bool {
    match col_by_name.get(name) {
      Some(cdecl) => cdecl.value_type == @ontology.ColumnValueType::Bool
      None => false
    }
  }
  for edge in collect_entity_neq_col_edges(spec) {
    let (ca, cb) = edge
    if !is_bool_col(ca) || !is_bool_col(cb) {
      continue
    }
    let a_in = erased_nonnull_set.contains(ca)
    let b_in = erased_nonnull_set.contains(cb)
    if a_in && b_in {
      if ca == cb {
        raise PlanError::InvalidPersonalSubjectPath(
          entity=ent_name,
          col=ca,
          subject_entity~,
          reason="NeqCols self-loop on non-null Personal Bool column '\{ca}' is unsatisfiable during erasure (R2-C-05)",
        )
      }
      if !adj[ca].contains(cb) {
        adj[ca].push(cb)
      }
      if !adj[cb].contains(ca) {
        adj[cb].push(ca)
      }
    } else if a_in && !erased_nullable_set.contains(cb) {
      if !ext_adj[ca].contains(cb) {
        ext_adj[ca].push(cb)
      }
    } else if b_in && !erased_nullable_set.contains(ca) {
      if !ext_adj[cb].contains(ca) {
        ext_adj[cb].push(ca)
      }
    }
  }
  for b in erased_nonnull_bools {
    adj[b].sort_by(String::lexical_compare)
    ext_adj[b].sort_by(String::lexical_compare)
  }

  let color : Map[String, Int32] = Map([])
  for root in erased_nonnull_bools {
    if color.contains(root) {
      continue
    }
    color[root] = 0
    let queue : Array[String] = [root]
    let mut head : Int32 = 0
    let comp_nodes : Array[String] = []
    while head < queue.length() {
      let u = queue[head]
      head = head + 1
      comp_nodes.push(u)
      let cu = color[u]
      for w in adj[u] {
        match color.get(w) {
          None => {
            color[w] = 1 - cu
            queue.push(w)
          }
          Some(cw) =>
            if cw == cu {
              raise PlanError::InvalidPersonalSubjectPath(
                entity=ent_name,
                col=u,
                subject_entity~,
                reason="NeqCols non-null Personal Bool constraint graph contains an odd cycle (non-bipartite) involving '\{u}' and '\{w}' (R2-C-05)",
              )
            }
        }
      }
    }
    // Check distinct non-erased external Bool neighbors in this connected component (`L-02`)
    let ext_seen : Map[String, Int32] = Map([])
    let ext_list : Array[String] = []
    for u in comp_nodes {
      let cu = color[u]
      for ext_col in ext_adj[u] {
        match ext_seen.get(ext_col) {
          None => {
            ext_seen[ext_col] = cu
            ext_list.push(ext_col)
          }
          Some(prev_c) =>
            if prev_c != cu {
              raise PlanError::InvalidPersonalSubjectPath(
                entity=ent_name,
                col=u,
                subject_entity~,
                reason="NeqCols non-null Personal Bool component forms an odd cycle with non-erased Bool column '\{ext_col}' (R2-C-05/L-02)",
              )
            }
        }
      }
    }
    if ext_list.length() > 1 {
      ext_list.sort_by(String::lexical_compare)
      raise PlanError::InvalidPersonalSubjectPath(
        entity=ent_name,
        col=comp_nodes[0],
        subject_entity~,
        reason="NeqCols non-null Personal Bool component connects to \{ext_list.length()} distinct non-erased Bool columns ('\{ext_list[0]}', '\{ext_list[1]}'); at most 1 external Bool neighbor is satisfiable during erasure (R2-C-05/L-02)",
      )
    }
  }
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
  let by_subject_path_blob_cols : Map[(String, String, String), Array[String]] = Map([],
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
        @ontology.FieldSensitivity::Personal(subject_entity~, subject_path~)
        | @ontology.FieldSensitivity::SecretPersonal(
          subject_entity~,
          subject_path~,
        ) => {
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
              // `R3-C-01`: Every non-"id" hop column in `subject_path` MUST be statically immutable
              // (`Fact | ImmutableRef` and not in `ctx.mutable_cols`) so subject ownership cannot
              // be mutated across subjects to escape `erase_subject`.
              if !is_immutable_subject_hop_col(ctx, cur_ent, hop_col) {
                raise PlanError::InvalidPersonalSubjectPath(
                  entity=ent_name,
                  col=c.name,
                  subject_entity~,
                  reason="subject_path hop column '\{cur_ent}.\{hop_col}' must be immutable (Fact or ImmutableRef and never mutated) (R3-C-01)",
                )
              }
              match resolve_fk_target_entity(ctx, cur_ent, hop_col) {
                Some((next_ent, pref)) => {
                  if pref != "id" &&
                    !is_immutable_subject_hop_col(ctx, next_ent, pref) {
                    raise PlanError::InvalidPersonalSubjectPath(
                      entity=ent_name,
                      col=c.name,
                      subject_entity~,
                      reason="subject_path target parent_ref_col '\{next_ent}.\{pref}' must be immutable (R3-C-01)",
                    )
                  }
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
            by_subject_path_blob_cols[sep_key] = if c.is_blob_ref {
              [c.name]
            } else {
              []
            }
            by_subject_path_hops[sep_key] = hops
          } else {
            by_subject_path_cols[sep_key].push(c.name)
            if c.is_blob_ref {
              by_subject_path_blob_cols[sep_key].push(c.name)
            }
          }
        }
        @ontology.FieldSensitivity::Public
        | @ontology.FieldSensitivity::Secret => ()
      }
    }
  }

  subject_order.sort_by(String::lexical_compare)
  if subject_order.length() > 9999 {
    raise PlanError::InvalidPersonalSubjectPath(
      entity=subject_order[0],
      col="id",
      subject_entity=subject_order[0],
      reason="number of Personal subject entities (\{subject_order.length()}) exceeds advisory erasure gate range 1..9999",
    )
  }
  let out : Array[SubjectErasurePlan] = []

  for subj_idx = 0; subj_idx < subject_order.length(); subj_idx = subj_idx + 1 {
    let subj = subject_order[subj_idx]
    let erasure_gate_id : Int64 = (subj_idx + 1).to_int64()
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
      let bcols = by_subject_path_blob_cols.get(sep_key).unwrap_or([])
      let hops = by_subject_path_hops.get(sep_key).unwrap_or([])
      let pcols_ro = ReadOnlyArray::from_array(pcols)
      // `R2-C-05` + `L-02`: Validate low-cardinality composite uniques & NeqCols Bool bipartiteness
      // scoped to this exact `SubjectErasureTarget.personal_cols`.
      validate_erasure_target_cardinality_and_neq_bool(
        ctx.entities[ent_name],
        subj,
        pcols_ro,
      )
      targets.push({
        entity: ent_name,
        personal_cols: pcols_ro,
        blob_ref_cols: ReadOnlyArray::from_array(bcols),
        path_hops: ReadOnlyArray::from_array(hops),
      })
    }

    // `R3-C-05`: When `(subject_entity, entity)` has `>= 2` targets (multi-path same-table erasure,
    // e.g. self-trade `buyer_id = seller_id = u1`), also validate the joint union of `personal_cols`
    // across all targets of that entity for `NeqCols` `Bool` bipartiteness & external neighbor bounds.
    let targets_by_ent : Map[String, Array[SubjectErasureTarget]] = Map([])
    let ent_order : Array[String] = []
    for tgt in targets {
      match targets_by_ent.get(tgt.entity) {
        Some(arr) => arr.push(tgt)
        None => {
          ent_order.push(tgt.entity)
          targets_by_ent[tgt.entity] = [tgt]
        }
      }
    }
    for ent_name in ent_order {
      let etgts = targets_by_ent[ent_name]
      if etgts.length() >= 2 {
        let union_cols : Array[String] = []
        let seen_uc : Map[String, Bool] = Map([])
        for t in etgts {
          for pc in t.personal_cols {
            if !seen_uc.contains(pc) {
              seen_uc[pc] = true
              union_cols.push(pc)
            }
          }
        }
        validate_erasure_target_cardinality_and_neq_bool(
          ctx.entities[ent_name],
          subj,
          ReadOnlyArray::from_array(union_cols),
        )
      }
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
    // (including 1+-hop self-referential paths starting at `subj`, never 0-hop root paths, `#67`).
    let desc_paths_raw : Array[(String, String, ReadOnlyArray[SubjectPathHop])] = []
    let desc_seen : Map[String, Bool] = Map([])
    fn record_desc_path(hops : Array[SubjectPathHop]) -> Unit {
      if hops.length() == 0 {
        return
      }
      let start_e = hops[0].from_entity
      let pkey = "\{start_e}|\{encode_subject_path_key(hops)}"
      if !desc_seen.contains(pkey) {
        desc_seen[pkey] = true
        desc_paths_raw.push((start_e, pkey, ReadOnlyArray::from_array(hops)))
      }
    }
    // Always include all declared `targets` paths with >= 1 hop (covering any custom last-hop or self-referential Personal path)
    for tgt in targets {
      if tgt.path_hops.length() > 0 {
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

    let covered_seen : Map[String, Bool] = Map([(subj, true)])
    let covered : Array[String] = [subj]
    fn add_covered(e : String) -> Unit {
      if !covered_seen.contains(e) {
        covered_seen[e] = true
        covered.push(e)
      }
    }
    for tgt in targets {
      add_covered(tgt.entity)
      for h in tgt.path_hops {
        add_covered(h.from_entity)
        add_covered(h.to_entity)
      }
    }
    for gref in guarded {
      add_covered(gref.0)
    }
    for hops in desc_paths {
      for h in hops {
        add_covered(h.from_entity)
        add_covered(h.to_entity)
      }
    }
    covered.sort_by(String::lexical_compare)

    out.push({
      subject_entity: subj,
      erasure_gate_id,
      targets: ReadOnlyArray::from_array(targets),
      guarded_child_refs: ReadOnlyArray::from_array(guarded),
      guarded_descendant_paths: ReadOnlyArray::from_array(desc_paths),
      covered_entities: ReadOnlyArray::from_array(covered),
    })
  }

  out
}
