///|
/// Internal normalized compilation context shared across static passes.
priv struct CompileCtx {
  entities : Map[String, @ontology.EntitySpec]
  entity_names : Array[String]
  columns : Map[@ontology.ColRef, @ontology.ColumnDecl]
  nullable_cols : Map[@ontology.ColRef, Bool]
  mutable_cols : Map[@ontology.ColRef, Bool]
  immediate_single_unique : Map[@ontology.ColRef, Bool]
  unique_constraints : Array[CompiledUniqueConstraint]
  neq_checks : Map[(String, String, String), Bool]
  entity_states : Map[String, Map[String, Bool]]
  entity_state_cols : Map[String, Array[String]]
  state_col_states : Map[(String, String), Map[String, Bool]]
  state_col_initial_states : Map[(String, String), Map[String, Bool]]
  state_col_by_state : Map[(String, String), String]
  derived_defs : Map[@ontology.ColRef, @ontology.DerivedDef]
  lookup_forward_active : Map[@ontology.ColRef, Bool]
  lookup_reverse_active : Map[@ontology.ColRef, Bool]
  all_gates : Array[@ontology.GateDecl]
  all_interactions : Array[@ontology.InteractionDecl]
  all_rules : Array[@ontology.CascadeRuleDecl]
  all_queries : Array[@ontology.QuerySpec]
  listing_items : Array[ListingItem]
}

///|
/// Normalized representation of either an `ActionDecl` or a `CascadeRuleDecl`
/// whose static `W`, `R`, `fact_init_cols`, `to_states`, and `pure_add` are
/// mechanically extracted from the single-source closed `TransitionStmt` AST.
priv struct NormDecl {
  uid : String
  name : String
  is_action : Bool
  cause_ent : String
  cause_state : String
  cause_on_born : Bool
  target_ent : String
  match_spec : @ontology.MatchSpec
  from_states : ReadOnlyArray[String]?
  from_state_col : String?
  valid_from_states : ReadOnlyArray[String]?
  valid_from_state_col : String?
  to_states : ReadOnlyArray[String]
  born_to_states : ReadOnlyArray[String]
  existing_to_states : ReadOnlyArray[String]
  shared_transition : @ontology.SharedTransitionSpec?
  w_cols : ReadOnlyArray[@ontology.ColRef]
  fact_init_cols : ReadOnlyArray[@ontology.ColRef]
  effective_r_cols : ReadOnlyArray[@ontology.ColRef]
  entity_col_read_ents : ReadOnlyArray[String]
  pure_add : Bool
  deletes_row : Bool
  order : @ontology.OrderSpec?
  binding_ordinal : Int32
  is_batch : Bool
  param_expr : @ontology.Expr?
}

///|
fn NormDecl::pure_born(self : NormDecl) -> Bool {
  match self.match_spec {
    @ontology.MatchSpec::MatchBorn(..) => true
    _ => false
  }
}

///|
fn NormDecl::key_or_born(self : NormDecl) -> Bool {
  match self.match_spec {
    @ontology.MatchSpec::MatchKeyOrBorn(..) => true
    _ => false
  }
}

///|
fn NormDecl::cause_trigger_node(self : NormDecl) -> TriggerNode {
  if self.cause_on_born {
    TriggerNode::Born(entity=self.cause_ent)
  } else {
    TriggerNode::Enters(entity=self.cause_ent, state=self.cause_state)
  }
}

///|
fn NormDecl::emitted_trigger_nodes(self : NormDecl) -> Array[TriggerNode] {
  let out : Array[TriggerNode] = []
  if self.pure_born() || self.key_or_born() {
    out.push(TriggerNode::Born(entity=self.target_ent))
  }
  for ts in self.to_states {
    out.push(TriggerNode::Enters(entity=self.target_ent, state=ts))
  }
  out
}

///|
fn NormDecl::target_mult(self : NormDecl, ctx : CompileCtx) -> Multiplicity {
  match self.match_spec {
    @ontology.MatchSpec::MatchUpFk(parent_ref_col~, ..) =>
      if parent_ref_col != "id" &&
        !is_valid_fk_parent_col(ctx, self.target_ent, parent_ref_col) {
        Multiplicity::Many
      } else {
        Multiplicity::One
      }
    @ontology.MatchSpec::MatchByColEq(target_col~, ..) =>
      if target_col == "id" {
        Multiplicity::One
      } else {
        let cr = @ontology.ColRef::new(self.target_ent, target_col)
        if ctx.immediate_single_unique.contains(cr) &&
          !ctx.mutable_cols.contains(cr) {
          Multiplicity::One
        } else {
          Multiplicity::Many
        }
      }
    _ => Multiplicity::One
  }
}

///|
fn is_immutable_non_null_col(
  ctx : CompileCtx,
  ent : String,
  col : String,
) -> Bool {
  let cr = @ontology.ColRef::new(ent, col)
  match ctx.columns.get(cr) {
    None => false
    Some(decl) =>
      if decl.nullable {
        false
      } else {
        match decl.role {
          @ontology.ColumnRoleKind::Fact
          | @ontology.ColumnRoleKind::ImmutableRef(..) =>
            !ctx.mutable_cols.contains(cr)
          _ => false
        }
      }
  }
}

///|
fn is_valid_fk_parent_col(
  ctx : CompileCtx,
  target_ent : String,
  parent_ref_col : String,
) -> Bool {
  if parent_ref_col == "id" {
    return ctx.entities.contains(target_ent)
  }
  let cr = @ontology.ColRef::new(target_ent, parent_ref_col)
  ctx.immediate_single_unique.contains(cr) &&
  is_immutable_non_null_col(ctx, target_ent, parent_ref_col)
}

///|
fn is_valid_group_by_parent_cols(
  ctx : CompileCtx,
  target_ent : String,
  group_by_fks : ReadOnlyArray[@ontology.FkPair],
) -> (Bool, String) {
  if group_by_fks.length() == 0 {
    return (false, "")
  }
  if group_by_fks.length() == 1 {
    let pref = group_by_fks[0].parent_ref_col
    return (is_valid_fk_parent_col(ctx, target_ent, pref), pref)
  }
  for fk in group_by_fks {
    let pref = fk.parent_ref_col
    if pref == "id" {
      if !ctx.entities.contains(target_ent) {
        return (false, pref)
      }
    } else if !is_immutable_non_null_col(ctx, target_ent, pref) {
      return (false, pref)
    }
  }
  (true, "")
}

///|
fn add_col_if_new(
  seen : Map[@ontology.ColRef, Bool],
  out : Array[@ontology.ColRef],
  c : @ontology.ColRef,
) -> Unit {
  if !seen.contains(c) {
    seen[c] = true
    out.push(c)
  }
}

///|
fn add_expr_cols_if_new(
  seen : Map[@ontology.ColRef, Bool],
  out : Array[@ontology.ColRef],
  expr : @ontology.Expr,
) -> Unit {
  for c in @ontology.extract_expr_reads(expr) {
    add_col_if_new(seen, out, c)
  }
}

///|
fn add_state_to_entity(ctx : CompileCtx, ent : String, st : String) -> Unit {
  match ctx.entity_states.get(ent) {
    Some(m) => m[st] = true
    None => {
      let m : Map[String, Bool] = Map([])
      m[st] = true
      ctx.entity_states[ent] = m
    }
  }
}

///|
fn is_immediate_immutable_superkey(
  ctx : CompileCtx,
  source_ent : String,
  key_set : Map[String, Bool],
) -> Bool {
  if key_set.contains("id") {
    return true
  }
  for uq in ctx.unique_constraints {
    if uq.entity == source_ent &&
      uq.partial_where is None &&
      uq.mode == UniqueMode::ImmediateImmutable &&
      uq.cols.length() > 0 {
      let mut all_in = true
      for c in uq.cols {
        if !key_set.contains(c) {
          all_in = false
          break
        }
      }
      if all_in {
        return true
      }
    }
  }
  false
}

///|
fn validate_derived_expr_purity(
  ctx : CompileCtx,
  expr : @ontology.Expr,
  expected_entity : String,
) -> String? {
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull
    | @ontology.Expr::TargetPk => None
    @ontology.Expr::TargetCol(entity~, col~) =>
      if entity != expected_entity {
        Some(
          "cross-entity TargetCol '\{entity}.\{col}' (expected '\{expected_entity}')",
        )
      } else {
        None
      }
    @ontology.Expr::Param(p) =>
      Some("derived expression cannot reference Param('\{p}')")
    @ontology.Expr::ArgField(f) =>
      Some("derived expression cannot reference ArgField('\{f}')")
    @ontology.Expr::CausePk =>
      Some("derived expression cannot reference CausePk")
    @ontology.Expr::TargetVersion =>
      Some("derived expression cannot reference write-side TargetVersion")
    @ontology.Expr::CauseCol(entity~, col~) =>
      Some("derived expression cannot reference CauseCol('\{entity}.\{col}')")
    @ontology.Expr::CallerId =>
      Some("derived expression cannot reference runtime context CallerId")
    @ontology.Expr::NowMs =>
      Some("derived expression cannot reference runtime context NowMs")
    @ontology.Expr::VisibleOr(..) =>
      Some("derived expression cannot reference runtime context VisibleOr")
    @ontology.Expr::EntityCol(entity~, col~, ..) =>
      Some(
        "derived expression cannot read cross-row EntityCol('\{entity}.\{col}')",
      )
    @ontology.Expr::JoinCol(join_alias~, col~) =>
      Some(
        "derived expression cannot read query JoinCol('\{join_alias}.\{col}')",
      )
    @ontology.Expr::Unary(_, inner) =>
      validate_derived_expr_purity(ctx, inner, expected_entity)
    @ontology.Expr::Binary(_, lhs, rhs) =>
      match validate_derived_expr_purity(ctx, lhs, expected_entity) {
        Some(err) => Some(err)
        None => validate_derived_expr_purity(ctx, rhs, expected_entity)
      }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      match validate_derived_expr_purity(ctx, cond, expected_entity) {
        Some(err) => Some(err)
        None =>
          match validate_derived_expr_purity(ctx, then_expr, expected_entity) {
            Some(err) => Some(err)
            None =>
              validate_derived_expr_purity(ctx, else_expr, expected_entity)
          }
      }
    @ontology.Expr::RoundDiv(lhs~, rhs~, out_scale~, ..) =>
      match check_round_div_scale(out_scale) {
        Some(err) => Some(err)
        None =>
          match validate_derived_expr_purity(ctx, lhs, expected_entity) {
            Some(err) => Some(err)
            None => validate_derived_expr_purity(ctx, rhs, expected_entity)
          }
      }
    @ontology.Expr::JsonObject(fields~) =>
      match check_json_object_keys(fields) {
        Some(err) => Some(err)
        None => {
          for kv in fields {
            match validate_derived_expr_purity(ctx, kv.1, expected_entity) {
              Some(err) => return Some(err)
              None => ()
            }
          }
          None
        }
      }
    @ontology.Expr::InParam(param~, ..)
    | @ontology.Expr::NotInParam(param~, ..) =>
      Some("derived expression cannot reference array parameter '\{param}'")
    @ontology.Expr::StartsWith(expr~, prefix~) =>
      match validate_derived_expr_purity(ctx, expr, expected_entity) {
        Some(err) => Some(err)
        None =>
          match validate_derived_expr_purity(ctx, prefix, expected_entity) {
            Some(err) => Some(err)
            None => check_starts_with_types(ctx, expr, prefix, Map([]), Map([]))
          }
      }
  }
}

///|
fn is_col_determined_by_keys_on_source(
  ctx : CompileCtx,
  source_ent : String,
  col : String,
  key_set : Map[String, Bool],
  visiting : Map[String, Bool],
) -> Bool {
  if key_set.contains(col) {
    return true
  }
  if visiting.contains(col) {
    return false
  }
  match ctx.entities.get(source_ent) {
    None => false
    Some(sp) => {
      for d in sp.derived() {
        if d.col() == col {
          match d.def() {
            @ontology.DerivedDef::SameRowScalar(expr~) => {
              visiting[col] = true
              let ok = expr_trivially_fd_by_keys_rec(
                ctx, source_ent, expr, key_set, visiting,
              )
              visiting.remove(col)
              return ok
            }
            _ => return false
          }
        }
      }
      false
    }
  }
}

///|
fn expr_trivially_fd_by_keys_rec(
  ctx : CompileCtx,
  source_ent : String,
  expr : @ontology.Expr,
  key_set : Map[String, Bool],
  visiting : Map[String, Bool],
) -> Bool {
  match expr {
    @ontology.Expr::LitInt(_)
    | @ontology.Expr::LitDecimal(..)
    | @ontology.Expr::LitString(_)
    | @ontology.Expr::LitBool(_)
    | @ontology.Expr::LitNull => true
    @ontology.Expr::TargetPk => key_set.contains("id")
    @ontology.Expr::TargetCol(entity~, col~) =>
      entity == source_ent &&
      is_col_determined_by_keys_on_source(
        ctx, source_ent, col, key_set, visiting,
      )
    @ontology.Expr::Unary(_, inner) =>
      expr_trivially_fd_by_keys_rec(ctx, source_ent, inner, key_set, visiting)
    @ontology.Expr::Binary(_, lhs, rhs) =>
      expr_trivially_fd_by_keys_rec(ctx, source_ent, lhs, key_set, visiting) &&
      expr_trivially_fd_by_keys_rec(ctx, source_ent, rhs, key_set, visiting)
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      expr_trivially_fd_by_keys_rec(ctx, source_ent, cond, key_set, visiting) &&
      expr_trivially_fd_by_keys_rec(
        ctx, source_ent, then_expr, key_set, visiting,
      ) &&
      expr_trivially_fd_by_keys_rec(
        ctx, source_ent, else_expr, key_set, visiting,
      )
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      expr_trivially_fd_by_keys_rec(ctx, source_ent, lhs, key_set, visiting) &&
      expr_trivially_fd_by_keys_rec(ctx, source_ent, rhs, key_set, visiting)
    @ontology.Expr::JsonObject(fields~) => {
      for kv in fields {
        if !expr_trivially_fd_by_keys_rec(
            ctx,
            source_ent,
            kv.1,
            key_set,
            visiting,
          ) {
          return false
        }
      }
      true
    }
    @ontology.Expr::StartsWith(expr=inner, prefix~) =>
      expr_trivially_fd_by_keys_rec(ctx, source_ent, inner, key_set, visiting) &&
      expr_trivially_fd_by_keys_rec(ctx, source_ent, prefix, key_set, visiting)
    _ => false
  }
}

///|
fn expr_trivially_fd_by_keys(
  ctx : CompileCtx,
  source_ent : String,
  expr : @ontology.Expr,
  key_set : Map[String, Bool],
) -> Bool {
  let visiting : Map[String, Bool] = Map([])
  expr_trivially_fd_by_keys_rec(ctx, source_ent, expr, key_set, visiting)
}

///|
fn expand_same_row_scalars_rec(
  ctx : CompileCtx,
  source_ent : String,
  expr : @ontology.Expr,
  visiting : Map[String, Bool],
) -> @ontology.Expr {
  match expr {
    @ontology.Expr::TargetCol(entity~, col~) if entity == source_ent =>
      if visiting.contains(col) {
        expr
      } else {
        match ctx.entities.get(source_ent) {
          None => expr
          Some(sp) => {
            for d in sp.derived() {
              if d.col() == col {
                match d.def() {
                  @ontology.DerivedDef::SameRowScalar(expr=def_expr) => {
                    visiting[col] = true
                    let expanded = expand_same_row_scalars_rec(
                      ctx, source_ent, def_expr, visiting,
                    )
                    visiting.remove(col)
                    return expanded
                  }
                  _ => return expr
                }
              }
            }
            expr
          }
        }
      }
    @ontology.Expr::Unary(op, inner) =>
      @ontology.Expr::Unary(
        op,
        expand_same_row_scalars_rec(ctx, source_ent, inner, visiting),
      )
    @ontology.Expr::Binary(op, lhs, rhs) =>
      @ontology.Expr::Binary(
        op,
        expand_same_row_scalars_rec(ctx, source_ent, lhs, visiting),
        expand_same_row_scalars_rec(ctx, source_ent, rhs, visiting),
      )
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      @ontology.Expr::IfElse(
        cond=expand_same_row_scalars_rec(ctx, source_ent, cond, visiting),
        then_expr=expand_same_row_scalars_rec(
          ctx, source_ent, then_expr, visiting,
        ),
        else_expr=expand_same_row_scalars_rec(
          ctx, source_ent, else_expr, visiting,
        ),
      )
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      @ontology.Expr::VisibleOr(
        col_expr=expand_same_row_scalars_rec(
          ctx, source_ent, col_expr, visiting,
        ),
        fallback=expand_same_row_scalars_rec(
          ctx, source_ent, fallback, visiting,
        ),
      )
    @ontology.Expr::RoundDiv(lhs~, rhs~, rounding~, out_scale~) =>
      @ontology.Expr::RoundDiv(
        lhs=expand_same_row_scalars_rec(ctx, source_ent, lhs, visiting),
        rhs=expand_same_row_scalars_rec(ctx, source_ent, rhs, visiting),
        rounding~,
        out_scale~,
      )
    @ontology.Expr::JsonObject(fields~) => {
      let out : Array[(String, @ontology.Expr)] = []
      for kv in fields {
        out.push(
          (kv.0, expand_same_row_scalars_rec(ctx, source_ent, kv.1, visiting)),
        )
      }
      @ontology.Expr::JsonObject(fields=ReadOnlyArray::from_array(out))
    }
    @ontology.Expr::InParam(expr=inner, param~) =>
      @ontology.Expr::InParam(
        expr=expand_same_row_scalars_rec(ctx, source_ent, inner, visiting),
        param~,
      )
    @ontology.Expr::NotInParam(expr=inner, param~) =>
      @ontology.Expr::NotInParam(
        expr=expand_same_row_scalars_rec(ctx, source_ent, inner, visiting),
        param~,
      )
    @ontology.Expr::StartsWith(expr=inner, prefix~) =>
      @ontology.Expr::StartsWith(
        expr=expand_same_row_scalars_rec(ctx, source_ent, inner, visiting),
        prefix=expand_same_row_scalars_rec(ctx, source_ent, prefix, visiting),
      )
    _ => expr
  }
}

///|
fn expand_same_row_scalars(
  ctx : CompileCtx,
  source_ent : String,
  expr : @ontology.Expr,
) -> @ontology.Expr {
  let visiting : Map[String, Bool] = Map([])
  expand_same_row_scalars_rec(ctx, source_ent, expr, visiting)
}

///|
fn expr_eq_modulo_entity(a : @ontology.Expr, b : @ontology.Expr) -> Bool {
  match (a, b) {
    (
      @ontology.Expr::TargetCol(col=ca, ..),
      @ontology.Expr::TargetCol(col=cb, ..),
    ) => ca == cb
    (@ontology.Expr::Unary(oa, ea), @ontology.Expr::Unary(ob, eb)) =>
      oa == ob && expr_eq_modulo_entity(ea, eb)
    (@ontology.Expr::Binary(oa, la, ra), @ontology.Expr::Binary(ob, lb, rb)) =>
      oa == ob && expr_eq_modulo_entity(la, lb) && expr_eq_modulo_entity(ra, rb)
    (
      @ontology.Expr::IfElse(cond=ca, then_expr=ta, else_expr=ea),
      @ontology.Expr::IfElse(cond=cb, then_expr=tb, else_expr=eb),
    ) =>
      expr_eq_modulo_entity(ca, cb) &&
      expr_eq_modulo_entity(ta, tb) &&
      expr_eq_modulo_entity(ea, eb)
    (
      @ontology.Expr::VisibleOr(col_expr=ca, fallback=fa),
      @ontology.Expr::VisibleOr(col_expr=cb, fallback=fb),
    ) => expr_eq_modulo_entity(ca, cb) && expr_eq_modulo_entity(fa, fb)
    (
      @ontology.Expr::RoundDiv(lhs=la, rhs=ra, rounding=rnd_a, out_scale=sa),
      @ontology.Expr::RoundDiv(lhs=lb, rhs=rb, rounding=rnd_b, out_scale=sb),
    ) =>
      rnd_a == rnd_b &&
      sa == sb &&
      expr_eq_modulo_entity(la, lb) &&
      expr_eq_modulo_entity(ra, rb)
    (
      @ontology.Expr::JsonObject(fields=fa),
      @ontology.Expr::JsonObject(fields=fb),
    ) => {
      if fa.length() != fb.length() {
        return false
      }
      for i = 0; i < fa.length(); i = i + 1 {
        if fa[i].0 != fb[i].0 || !expr_eq_modulo_entity(fa[i].1, fb[i].1) {
          return false
        }
      }
      true
    }
    (
      @ontology.Expr::InParam(expr=ea, param=pa),
      @ontology.Expr::InParam(expr=eb, param=pb),
    )
    | (
      @ontology.Expr::NotInParam(expr=ea, param=pa),
      @ontology.Expr::NotInParam(expr=eb, param=pb),
    ) => pa == pb && expr_eq_modulo_entity(ea, eb)
    (
      @ontology.Expr::StartsWith(expr=ea, prefix=pa),
      @ontology.Expr::StartsWith(expr=eb, prefix=pb),
    ) => expr_eq_modulo_entity(ea, eb) && expr_eq_modulo_entity(pa, pb)
    _ => a == b
  }
}

///|
fn hops_tail_equal(
  a : Array[SubjectPathHop],
  a_start : Int32,
  b : Array[SubjectPathHop],
  b_start : Int32,
) -> Bool {
  let len_a = a.length() - a_start
  let len_b = b.length() - b_start
  if len_a != len_b {
    return false
  }
  for i = 0; i < len_a; i = i + 1 {
    if a[a_start + i] != b[b_start + i] {
      return false
    }
  }
  true
}

///|
/// Enforces `R2-C-02` (`D-04.2`) & `L-06` subject-path composition compatibility for
/// `KeyedProjection` (both derived columns and verbatim-copied host key columns):
/// - Non-empty `src_hops`: `src_hops[0].fk_col` MUST be in `key_cols` (otherwise multi-subject
///   source rows merge onto one host row, `L-06`), and `tgt_hops` must match `src_hops[0]`'s
///   `(fk_col, to_entity, parent_ref_col)` and identical tail hops (or `key_cols` contains `"id"`
///   on same entity with identical hops);
/// - Empty `src_hops` (`source_entity == src_subj`): host must either be same entity with empty
///   hops, or navigate via a single hop whose `fk_col` is in `key_cols` and matches `parent_ref_col`.
fn kp_personal_paths_compatible(
  ctx : CompileCtx,
  source_entity : String,
  key_cols : ReadOnlyArray[String],
  host_ent : String,
  src_subj : String,
  src_path : ReadOnlyArray[String],
  tgt_subj : String,
  tgt_path : ReadOnlyArray[String],
) -> Bool {
  if tgt_subj != src_subj {
    return false
  }
  let (src_hops, tgt_hops) = match
    (
      resolve_personal_subject_hops(ctx, source_entity, src_subj, src_path),
      resolve_personal_subject_hops(ctx, host_ent, tgt_subj, tgt_path),
    ) {
    (Some(sh), Some(th)) => (sh, th)
    _ => return false
  }
  let key_set : Map[String, Bool] = Map([])
  for kc in key_cols {
    key_set[kc] = true
  }
  if src_hops.length() > 0 {
    let first = src_hops[0]
    if key_set.contains(first.fk_col) {
      tgt_hops.length() == src_hops.length() &&
      tgt_hops[0].fk_col == first.fk_col &&
      tgt_hops[0].to_entity == first.to_entity &&
      tgt_hops[0].parent_ref_col == first.parent_ref_col &&
      hops_tail_equal(src_hops, 1, tgt_hops, 1)
    } else if key_set.contains("id") {
      host_ent == source_entity && hops_tail_equal(src_hops, 0, tgt_hops, 0)
    } else {
      false
    }
  } else if host_ent == source_entity && tgt_hops.length() == 0 {
    true
  } else {
    tgt_hops.length() == 1 &&
    tgt_hops[0].to_entity == src_subj &&
    key_set.contains(tgt_hops[0].fk_col) &&
    tgt_hops[0].parent_ref_col == tgt_hops[0].fk_col
  }
}

///|
/// Enforces `R2-C-02` (`D-04.2`, `L-06`) Graph 1 `O1` subject-path composition across ALL 5
/// `DerivedDef` kinds (`SameRowScalar`, `GroupAggregate`, `Extremum`, `Lookup`, `KeyedProjection`).
fn derived_personal_paths_compatible(
  ctx : CompileCtx,
  dn : @ontology.ColRef,
  src : @ontology.ColRef,
  src_subj : String,
  src_path : ReadOnlyArray[String],
  tgt_subj : String,
  tgt_path : ReadOnlyArray[String],
) -> Bool {
  if tgt_subj != src_subj {
    return false
  }
  let (src_hops, tgt_hops) = match
    (
      resolve_personal_subject_hops(ctx, src.entity, src_subj, src_path),
      resolve_personal_subject_hops(ctx, dn.entity, tgt_subj, tgt_path),
    ) {
    (Some(sh), Some(th)) => (sh, th)
    _ => return false
  }
  match ctx.derived_defs.get(dn) {
    Some(@ontology.DerivedDef::SameRowScalar(..)) =>
      hops_tail_equal(src_hops, 0, tgt_hops, 0)
    Some(
      @ontology.DerivedDef::GroupAggregate(source_entity~, group_by_fks~, ..),
    )
    | Some(@ontology.DerivedDef::Extremum(source_entity~, group_by_fks~, ..)) => {
      if src.entity == dn.entity && src.entity != source_entity {
        return hops_tail_equal(src_hops, 0, tgt_hops, 0)
      }
      for fk in group_by_fks {
        // Case A: child `src_hops` starts with `(source_entity, fk.child_fk_col -> dn.entity, fk.parent_ref_col)` + `tgt_hops`
        if src_hops.length() >= 1 &&
          src_hops[0].from_entity == source_entity &&
          src_hops[0].fk_col == fk.child_fk_col &&
          src_hops[0].to_entity == dn.entity &&
          src_hops[0].parent_ref_col == fk.parent_ref_col &&
          hops_tail_equal(src_hops, 1, tgt_hops, 0) {
          return true
        }
        // Case B: shared natural-key hop aligned by `group_by_fks` (`src.child_fk == host.parent_ref`)
        if src_hops.length() >= 1 &&
          tgt_hops.length() >= 1 &&
          src_hops[0].fk_col == fk.child_fk_col &&
          tgt_hops[0].fk_col == fk.parent_ref_col &&
          src_hops[0].to_entity == tgt_hops[0].to_entity &&
          src_hops[0].parent_ref_col == tgt_hops[0].parent_ref_col &&
          hops_tail_equal(src_hops, 1, tgt_hops, 1) {
          return true
        }
        // Case C: aggregating subject rows directly via `child_fk_col == "id"`
        if src_hops.length() == 0 &&
          tgt_hops.length() == 1 &&
          fk.child_fk_col == "id" &&
          tgt_hops[0].from_entity == dn.entity &&
          tgt_hops[0].fk_col == fk.parent_ref_col &&
          tgt_hops[0].to_entity == src_subj &&
          tgt_hops[0].parent_ref_col == "id" {
          return true
        }
      }
      false
    }
    Some(@ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, ..)) => {
      if src.entity == dn.entity && src.col == pointer_fk.child_fk_col {
        return hops_tail_equal(src_hops, 0, tgt_hops, 0)
      }
      // Case A: host `tgt_hops` starts with `(dn.entity, pointer_fk -> target_entity)` + `src_hops`
      if tgt_hops.length() >= 1 &&
        tgt_hops[0].from_entity == dn.entity &&
        tgt_hops[0].fk_col == pointer_fk.child_fk_col &&
        tgt_hops[0].to_entity == target_entity &&
        tgt_hops[0].parent_ref_col == pointer_fk.parent_ref_col &&
        hops_tail_equal(tgt_hops, 1, src_hops, 0) {
        return true
      }
      // Case B: shared unique natural-key hop aligned by `pointer_fk`
      if tgt_hops.length() >= 1 &&
        src_hops.length() >= 1 &&
        tgt_hops[0].fk_col == pointer_fk.child_fk_col &&
        src_hops[0].fk_col == pointer_fk.parent_ref_col &&
        tgt_hops[0].to_entity == src_hops[0].to_entity &&
        tgt_hops[0].parent_ref_col == src_hops[0].parent_ref_col &&
        hops_tail_equal(tgt_hops, 1, src_hops, 1) {
        return true
      }
      false
    }
    Some(@ontology.DerivedDef::KeyedProjection(key_cols~, ..)) =>
      if src.entity == dn.entity {
        hops_tail_equal(src_hops, 0, tgt_hops, 0)
      } else {
        kp_personal_paths_compatible(
          ctx,
          src.entity,
          key_cols,
          dn.entity,
          src_subj,
          src_path,
          tgt_subj,
          tgt_path,
        )
      }
    None => false
  }
}

///|
fn validate_kp_source_stream(
  ctx : CompileCtx,
  host_ent : String,
  host_col : String,
  source_entity : String,
  key_cols : ReadOnlyArray[String],
  value_expr : @ontology.Expr,
  reducer : @ontology.ProjectionReducer?,
  filter : @ontology.Expr?,
  has_multiple_sources : Bool,
  seen : Map[@ontology.ColRef, Bool],
  deps : Array[@ontology.ColRef],
  val_deps : Map[@ontology.ColRef, Bool],
) -> Unit raise PlanError {
  if !ctx.entities.contains(source_entity) {
    raise PlanError::UnknownEntity(
      entity=source_entity,
      context="KeyedProjection(\{host_ent}.\{host_col})",
    )
  }
  if key_cols.length() == 0 {
    raise PlanError::EmptyKeyInKeyedProjection(entity=host_ent, col=host_col)
  }
  let key_set : Map[String, Bool] = Map([])
  for kcol in key_cols {
    if key_set.contains(kcol) {
      raise PlanError::KeyedProjectionKeyAlignmentError(
        entity=host_ent,
        col=host_col,
        key_col=kcol,
        reason="duplicate key column in KeyedProjection",
      )
    }
    key_set[kcol] = true
    if kcol != "id" {
      let kcr = @ontology.ColRef::new(source_entity, kcol)
      let sdecl = match ctx.columns.get(kcr) {
        Some(c) => c
        None =>
          raise PlanError::UnknownColumn(
            entity=source_entity,
            col=kcol,
            context="KeyedProjection.key_col",
          )
      }
      if !is_immutable_non_null_col(ctx, source_entity, kcol) {
        raise PlanError::MutableKeyInKeyedProjection(
          entity=host_ent,
          col=host_col,
          key_col=kcol,
        )
      }
      // Verify host table key column alignment (exists, immutable non-null, identical value_type)
      let hcr = @ontology.ColRef::new(host_ent, kcol)
      let hdecl = match ctx.columns.get(hcr) {
        Some(c) => c
        None =>
          raise PlanError::KeyedProjectionKeyAlignmentError(
            entity=host_ent,
            col=host_col,
            key_col=kcol,
            reason="host projection entity missing aligned key column",
          )
      }
      if !is_immutable_non_null_col(ctx, host_ent, kcol) {
        raise PlanError::KeyedProjectionKeyAlignmentError(
          entity=host_ent,
          col=host_col,
          key_col=kcol,
          reason="host projection key column must be immutable non-null Fact or ImmutableRef",
        )
      }
      if hdecl.value_type != sdecl.value_type {
        raise PlanError::KeyedProjectionKeyAlignmentError(
          entity=host_ent,
          col=host_col,
          key_col=kcol,
          reason="host projection key column value_type mismatch with source",
        )
      }
      // O1: Enforce sensitivity inheritance on verbatim-copied KeyedProjection host key columns (`C-06`, `F-04`)
      match sdecl.sensitivity {
        @ontology.FieldSensitivity::Secret =>
          match hdecl.sensitivity {
            @ontology.FieldSensitivity::Secret
            | @ontology.FieldSensitivity::SecretPersonal(..) => ()
            @ontology.FieldSensitivity::Public
            | @ontology.FieldSensitivity::Personal(..) =>
              raise PlanError::DerivedSensitivityLeak(
                entity=host_ent,
                col=kcol,
                source_entity~,
                source_col=kcol,
                required_sensitivity="Secret",
              )
          }
        @ontology.FieldSensitivity::Personal(
          subject_entity=src_subj,
          subject_path=src_path,
        ) =>
          match hdecl.sensitivity {
            @ontology.FieldSensitivity::Personal(
              subject_entity=tgt_subj,
              subject_path=tgt_path,
            )
            | @ontology.FieldSensitivity::SecretPersonal(
              subject_entity=tgt_subj,
              subject_path=tgt_path,
            ) =>
              if !kp_personal_paths_compatible(
                  ctx, source_entity, key_cols, host_ent, src_subj, src_path, tgt_subj,
                  tgt_path,
                ) {
                raise PlanError::DerivedSensitivityLeak(
                  entity=host_ent,
                  col=kcol,
                  source_entity~,
                  source_col=kcol,
                  required_sensitivity="Personal(\{src_subj})",
                )
              }
            @ontology.FieldSensitivity::Public
            | @ontology.FieldSensitivity::Secret =>
              raise PlanError::DerivedSensitivityLeak(
                entity=host_ent,
                col=kcol,
                source_entity~,
                source_col=kcol,
                required_sensitivity="Personal(\{src_subj})",
              )
          }
        @ontology.FieldSensitivity::SecretPersonal(
          subject_entity=src_subj,
          subject_path=src_path,
        ) =>
          match hdecl.sensitivity {
            @ontology.FieldSensitivity::SecretPersonal(
              subject_entity=tgt_subj,
              subject_path=tgt_path,
            ) =>
              if !kp_personal_paths_compatible(
                  ctx, source_entity, key_cols, host_ent, src_subj, src_path, tgt_subj,
                  tgt_path,
                ) {
                raise PlanError::DerivedSensitivityLeak(
                  entity=host_ent,
                  col=kcol,
                  source_entity~,
                  source_col=kcol,
                  required_sensitivity="SecretPersonal(\{src_subj})",
                )
              }
            @ontology.FieldSensitivity::Public
            | @ontology.FieldSensitivity::Personal(..)
            | @ontology.FieldSensitivity::Secret =>
              raise PlanError::DerivedSensitivityLeak(
                entity=host_ent,
                col=kcol,
                source_entity~,
                source_col=kcol,
                required_sensitivity="SecretPersonal(\{src_subj})",
              )
          }
        @ontology.FieldSensitivity::Public => ()
      }
      add_col_if_new(seen, deps, kcr)
    } else {
      add_col_if_new(seen, deps, @ontology.ColRef::new(source_entity, "id"))
    }
  }
  // Validate value_expr has no cross-row/cross-entity reads, external inputs, or runtime context
  match validate_derived_expr_purity(ctx, value_expr, source_entity) {
    Some(reason) =>
      raise PlanError::KeyedProjectionFdViolation(
        entity=host_ent,
        col=host_col,
        reason="KeyedProjection.value_expr: \{reason}",
      )
    None => ()
  }
  add_expr_cols_if_new(seen, deps, value_expr)
  if expr_uses_target_pk(value_expr) {
    add_col_if_new(seen, deps, @ontology.ColRef::new(source_entity, "id"))
  }
  for vc in @ontology.extract_expr_reads(value_expr) {
    val_deps[vc] = true
  }
  match filter {
    Some(f) => {
      match validate_derived_expr_purity(ctx, f, source_entity) {
        Some(reason) =>
          raise PlanError::KeyedProjectionFdViolation(
            entity=host_ent,
            col=host_col,
            reason="KeyedProjection.filter: \{reason}",
          )
        None => ()
      }
      add_expr_cols_if_new(seen, deps, f)
      if expr_uses_target_pk(f) {
        add_col_if_new(seen, deps, @ontology.ColRef::new(source_entity, "id"))
      }
      for fc in @ontology.extract_expr_reads(f) {
        val_deps[fc] = true
      }
    }
    None => ()
  }
  match reducer {
    Some(@ontology.ProjectionReducer::Count) => ()
    Some(@ontology.ProjectionReducer::Sum(e)) => {
      match validate_derived_expr_purity(ctx, e, source_entity) {
        Some(reason) =>
          raise PlanError::KeyedProjectionFdViolation(
            entity=host_ent,
            col=host_col,
            reason="KeyedProjection.Sum reducer: \{reason}",
          )
        None => ()
      }
      add_expr_cols_if_new(seen, deps, e)
      if expr_uses_target_pk(e) {
        add_col_if_new(seen, deps, @ontology.ColRef::new(source_entity, "id"))
      }
      for sc in @ontology.extract_expr_reads(e) {
        val_deps[sc] = true
      }
    }
    None => {
      // Non-reduced value_expr MUST be functionally determined by immediate immutable `key_cols`
      // (strictly excluding `DeferredMutable` unique constraints as FD basis, D-05.3).
      let trivial_fd = expr_trivially_fd_by_keys(
        ctx, source_entity, value_expr, key_set,
      )
      if has_multiple_sources {
        if !trivial_fd {
          raise PlanError::KeyedProjectionFdViolation(
            entity=host_ent,
            col=host_col,
            reason="multi-source KeyedProjection with reducer=None requires key-only functional dependency",
          )
        }
      } else if !trivial_fd &&
        !is_immediate_immutable_superkey(ctx, source_entity, key_set) {
        raise PlanError::KeyedProjectionFdViolation(
          entity=host_ent,
          col=host_col,
          reason="value_expr with reducer=None is not functionally determined by an immediate immutable key on \{source_entity} (DeferredMutable unique keys are forbidden)",
        )
      }
    }
  }
}

///|
fn validate_and_build_graph1(
  ctx : CompileCtx,
  all_policies : Array[@ontology.PolicySpec],
) -> (
  DerivedGraphPlan,
  Map[@ontology.ColRef, Array[@ontology.ColRef]],
  Map[@ontology.ColRef, Array[@ontology.ColRef]],
) raise PlanError {
  let direct_deps_map : Map[@ontology.ColRef, Array[@ontology.ColRef]] = Map([])
  let value_deps_map : Map[@ontology.ColRef, Map[@ontology.ColRef, Bool]] = Map([],
  )
  let derived_nodes : Array[@ontology.ColRef] = []
  let host_kp_keys : Map[String, ReadOnlyArray[String]] = Map([])
  let host_kp_cols : Map[String, Array[@ontology.ColRef]] = Map([])

  for ent_name in ctx.entity_names {
    let ent_spec = ctx.entities[ent_name]
    for d in ent_spec.derived() {
      if d.owner_id() != ent_spec.owner_id() {
        raise PlanError::OwnerMismatch(
          entity=ent_name,
          expected_owner_id=ent_spec.owner_id(),
          actual_owner_id=d.owner_id(),
        )
      }
      if d.entity() != ent_name {
        raise PlanError::TargetOwnershipViolation(
          decl="derived:\{d.col()}",
          expected_entity=ent_name,
          actual_entity=d.entity(),
        )
      }
      let target_cr = @ontology.ColRef::new(d.entity(), d.col())
      if ctx.derived_defs.contains(target_cr) {
        raise PlanError::DuplicateDerivedColumnDeclaration(
          entity=d.entity(),
          col=d.col(),
        )
      }
      match ctx.columns.get(target_cr) {
        None =>
          raise PlanError::UnknownColumn(
            entity=d.entity(),
            col=d.col(),
            context="derived_def",
          )
        Some(col_decl) =>
          match col_decl.role {
            @ontology.ColumnRoleKind::Derived => ()
            _ =>
              raise PlanError::DerivedColumnWriteForbidden(
                decl="derived_def:\{d.col()}",
                entity=d.entity(),
                col=d.col(),
              )
          }
      }

      let seen : Map[@ontology.ColRef, Bool] = Map([])
      let deps : Array[@ontology.ColRef] = []
      let val_deps : Map[@ontology.ColRef, Bool] = Map([])
      match d.def() {
        @ontology.DerivedDef::SameRowScalar(expr~) => {
          match validate_derived_expr_purity(ctx, expr, d.entity()) {
            Some(reason) =>
              raise PlanError::SameRowScalarViolation(
                entity=d.entity(),
                col=d.col(),
                reason~,
              )
            None => ()
          }
          add_expr_cols_if_new(seen, deps, expr)
          if expr_uses_target_pk(expr) {
            add_col_if_new(seen, deps, @ontology.ColRef::new(d.entity(), "id"))
          }
          for dep in deps {
            val_deps[dep] = true
            if dep.entity != d.entity() {
              raise PlanError::SameRowScalarViolation(
                entity=d.entity(),
                col=d.col(),
                reason="cross-entity dependency \{dep.entity}.\{dep.col}",
              )
            }
          }
        }
        @ontology.DerivedDef::GroupAggregate(
          source_entity~,
          group_by_fks~,
          agg~,
          filter~,
        ) => {
          if !ctx.entities.contains(source_entity) {
            raise PlanError::UnknownEntity(
              entity=source_entity,
              context="GroupAggregate(\{d.entity()}.\{d.col()})",
            )
          }
          let (valid_parent_cols, bad_pref) = is_valid_group_by_parent_cols(
            ctx,
            d.entity(),
            group_by_fks,
          )
          if !valid_parent_cols {
            raise PlanError::MutableUniqueCannotBeFkTarget(
              entity=d.entity(),
              col=bad_pref,
              context="GroupAggregate(\{d.entity()}.\{d.col()})",
            )
          }
          for fk in group_by_fks {
            let src_fk = @ontology.ColRef::new(source_entity, fk.child_fk_col)
            if fk.child_fk_col != "id" && !ctx.columns.contains(src_fk) {
              raise PlanError::UnknownColumn(
                entity=source_entity,
                col=fk.child_fk_col,
                context="GroupAggregate.group_by_fk",
              )
            }
            // Grouping FK columns are unconditionally tracked in Graph 1 source dependencies (Scenario 71).
            add_col_if_new(seen, deps, src_fk)
            if fk.parent_ref_col != "id" {
              add_col_if_new(
                seen,
                deps,
                @ontology.ColRef::new(d.entity(), fk.parent_ref_col),
              )
            }
          }
          match agg {
            @ontology.AggOp::Count => ()
            @ontology.AggOp::Sum(e)
            | @ontology.AggOp::Average(expr=e, ..)
            | @ontology.AggOp::Any(e)
            | @ontology.AggOp::Every(e) => {
              match validate_derived_expr_purity(ctx, e, source_entity) {
                Some(reason) =>
                  raise PlanError::SameRowScalarViolation(
                    entity=d.entity(),
                    col=d.col(),
                    reason="GroupAggregate.agg: \{reason}",
                  )
                None => ()
              }
              add_expr_cols_if_new(seen, deps, e)
              if expr_uses_target_pk(e) {
                add_col_if_new(
                  seen,
                  deps,
                  @ontology.ColRef::new(source_entity, "id"),
                )
              }
              for vc in @ontology.extract_expr_reads(e) {
                val_deps[vc] = true
              }
            }
            @ontology.AggOp::WeightedSum(value~, weight~) => {
              match validate_derived_expr_purity(ctx, value, source_entity) {
                Some(reason) =>
                  raise PlanError::SameRowScalarViolation(
                    entity=d.entity(),
                    col=d.col(),
                    reason="GroupAggregate.WeightedSum.value: \{reason}",
                  )
                None => ()
              }
              match validate_derived_expr_purity(ctx, weight, source_entity) {
                Some(reason) =>
                  raise PlanError::SameRowScalarViolation(
                    entity=d.entity(),
                    col=d.col(),
                    reason="GroupAggregate.WeightedSum.weight: \{reason}",
                  )
                None => ()
              }
              add_expr_cols_if_new(seen, deps, value)
              add_expr_cols_if_new(seen, deps, weight)
              if expr_uses_target_pk(value) || expr_uses_target_pk(weight) {
                add_col_if_new(
                  seen,
                  deps,
                  @ontology.ColRef::new(source_entity, "id"),
                )
              }
              for vc in @ontology.extract_expr_reads(value) {
                val_deps[vc] = true
              }
              for wc in @ontology.extract_expr_reads(weight) {
                val_deps[wc] = true
              }
            }
          }
          match filter {
            Some(f) => {
              match validate_derived_expr_purity(ctx, f, source_entity) {
                Some(reason) =>
                  raise PlanError::SameRowScalarViolation(
                    entity=d.entity(),
                    col=d.col(),
                    reason="GroupAggregate.filter: \{reason}",
                  )
                None => ()
              }
              add_expr_cols_if_new(seen, deps, f)
              if expr_uses_target_pk(f) {
                add_col_if_new(
                  seen,
                  deps,
                  @ontology.ColRef::new(source_entity, "id"),
                )
              }
              for fc in @ontology.extract_expr_reads(f) {
                val_deps[fc] = true
              }
            }
            None => ()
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
          if !ctx.entities.contains(source_entity) {
            raise PlanError::UnknownEntity(
              entity=source_entity,
              context="Extremum(\{d.entity()}.\{d.col()})",
            )
          }
          let (valid_parent_cols, bad_pref) = is_valid_group_by_parent_cols(
            ctx,
            d.entity(),
            group_by_fks,
          )
          if !valid_parent_cols {
            raise PlanError::MutableUniqueCannotBeFkTarget(
              entity=d.entity(),
              col=bad_pref,
              context="Extremum(\{d.entity()}.\{d.col()})",
            )
          }
          for fk in group_by_fks {
            let src_fk = @ontology.ColRef::new(source_entity, fk.child_fk_col)
            if fk.child_fk_col != "id" && !ctx.columns.contains(src_fk) {
              raise PlanError::UnknownColumn(
                entity=source_entity,
                col=fk.child_fk_col,
                context="Extremum.group_by_fk",
              )
            }
            add_col_if_new(seen, deps, src_fk)
            if fk.parent_ref_col != "id" {
              add_col_if_new(
                seen,
                deps,
                @ontology.ColRef::new(d.entity(), fk.parent_ref_col),
              )
            }
          }
          let ord_cr = @ontology.ColRef::new(source_entity, order_col)
          let val_cr = @ontology.ColRef::new(source_entity, value_col)
          add_col_if_new(seen, deps, ord_cr)
          add_col_if_new(seen, deps, val_cr)
          val_deps[ord_cr] = true
          val_deps[val_cr] = true
          match filter {
            Some(f) => {
              match validate_derived_expr_purity(ctx, f, source_entity) {
                Some(reason) =>
                  raise PlanError::SameRowScalarViolation(
                    entity=d.entity(),
                    col=d.col(),
                    reason="Extremum.filter: \{reason}",
                  )
                None => ()
              }
              add_expr_cols_if_new(seen, deps, f)
              if expr_uses_target_pk(f) {
                add_col_if_new(
                  seen,
                  deps,
                  @ontology.ColRef::new(source_entity, "id"),
                )
              }
              for fc in @ontology.extract_expr_reads(f) {
                val_deps[fc] = true
              }
            }
            None => ()
          }
        }
        @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, target_col~) => {
          if !ctx.entities.contains(target_entity) {
            raise PlanError::UnknownEntity(
              entity=target_entity,
              context="Lookup(\{d.entity()}.\{d.col()})",
            )
          }
          let ptr_cr = @ontology.ColRef::new(
            d.entity(),
            pointer_fk.child_fk_col,
          )
          if pointer_fk.child_fk_col != "id" && !ctx.columns.contains(ptr_cr) {
            raise PlanError::UnknownColumn(
              entity=d.entity(),
              col=pointer_fk.child_fk_col,
              context="Lookup.pointer_fk",
            )
          }
          if !is_valid_fk_parent_col(
              ctx,
              target_entity,
              pointer_fk.parent_ref_col,
            ) {
            raise PlanError::MutableUniqueCannotBeFkTarget(
              entity=target_entity,
              col=pointer_fk.parent_ref_col,
              context="Lookup(\{d.entity()}.\{d.col()})",
            )
          }
          let tgt_val_cr = @ontology.ColRef::new(target_entity, target_col)
          add_col_if_new(seen, deps, ptr_cr)
          add_col_if_new(seen, deps, tgt_val_cr)
          val_deps[tgt_val_cr] = true
          if pointer_fk.parent_ref_col != "id" {
            add_col_if_new(
              seen,
              deps,
              @ontology.ColRef::new(target_entity, pointer_fk.parent_ref_col),
            )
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
          let has_multi = extra_sources.length() > 0
          validate_kp_source_stream(
            ctx,
            d.entity(),
            d.col(),
            source_entity,
            key_cols,
            value_expr,
            reducer,
            filter,
            has_multi,
            seen,
            deps,
            val_deps,
          )
          // Ensure all `KeyedProjection` columns on the same host entity align to identical `key_cols`
          match host_kp_keys.get(d.entity()) {
            None => host_kp_keys[d.entity()] = key_cols
            Some(prev_keys) => {
              let mut same = prev_keys.length() == key_cols.length()
              if same {
                for ki = 0; ki < prev_keys.length(); ki = ki + 1 {
                  if prev_keys[ki] != key_cols[ki] {
                    same = false
                    break
                  }
                }
              }
              if !same {
                raise PlanError::KeyedProjectionKeyAlignmentError(
                  entity=d.entity(),
                  col=d.col(),
                  key_col=if key_cols.length() > 0 { key_cols[0] } else { "" },
                  reason="all KeyedProjection columns on the same entity must share identical key_cols",
                )
              }
            }
          }
          // Validate all extra_sources for multi-source confluence
          for es in extra_sources {
            let mut same_keys = es.key_cols.length() == key_cols.length()
            if same_keys {
              for ki = 0; ki < key_cols.length(); ki = ki + 1 {
                if es.key_cols[ki] != key_cols[ki] {
                  same_keys = false
                  break
                }
              }
            }
            if !same_keys {
              raise PlanError::KeyedProjectionKeyAlignmentError(
                entity=d.entity(),
                col=d.col(),
                key_col=if es.key_cols.length() > 0 {
                  es.key_cols[0]
                } else {
                  ""
                },
                reason="extra_source key_cols must match primary key_cols",
              )
            }
            // Reducer kinds must match across sources
            let reducer_compatible = match (reducer, es.reducer) {
              (None, None) => true
              (
                Some(@ontology.ProjectionReducer::Count),
                Some(@ontology.ProjectionReducer::Count),
              ) => true
              (
                Some(@ontology.ProjectionReducer::Sum(_)),
                Some(@ontology.ProjectionReducer::Sum(_)),
              ) => true
              _ => false
            }
            if !reducer_compatible {
              raise PlanError::KeyedProjectionFdViolation(
                entity=d.entity(),
                col=d.col(),
                reason="extra_source reducer kind must match primary KeyedProjection reducer",
              )
            }
            if reducer is None &&
              !expr_eq_modulo_entity(
                expand_same_row_scalars(ctx, source_entity, value_expr),
                expand_same_row_scalars(ctx, es.source_entity, es.value_expr),
              ) {
              raise PlanError::KeyedProjectionFdViolation(
                entity=d.entity(),
                col=d.col(),
                reason="multi-source KeyedProjection with reducer=None requires identical key-only value_expr across sources",
              )
            }
            validate_kp_source_stream(
              ctx,
              d.entity(),
              d.col(),
              es.source_entity,
              es.key_cols,
              es.value_expr,
              es.reducer,
              es.filter,
              true,
              seen,
              deps,
              val_deps,
            )
          }
        }
      }

      for dep in deps {
        if dep.col != "id" && !ctx.columns.contains(dep) {
          raise PlanError::UnknownColumn(
            entity=dep.entity,
            col=dep.col,
            context="derived_dep(\{d.entity()}.\{d.col()})",
          )
        }
      }
      deps.sort()
      ctx.derived_defs[target_cr] = d.def()
      direct_deps_map[target_cr] = deps
      value_deps_map[target_cr] = val_deps
      derived_nodes.push(target_cr)
      match d.def() {
        @ontology.DerivedDef::KeyedProjection(..) =>
          match host_kp_cols.get(d.entity()) {
            Some(arr) => arr.push(target_cr)
            None => host_kp_cols[d.entity()] = [target_cr]
          }
        _ => ()
      }
    }
  }

  // Row-existence dependencies for `KeyedProjection` entities: any derived column
  // (`Lookup`, `GroupAggregate`, `Extremum`, or chained `KeyedProjection`) that reads
  // a `KeyedProjection` entity `P` (even via a non-derived key column like `P.sku` or `P.id`)
  // depends on `P`'s `KeyedProjection` columns so Graph 1 topological order, `closure_of`,
  // Mode C fallback, and Mode D snapshot loading all propagate KP births/deletes completely.
  if host_kp_cols.length() > 0 {
    for target_cr in derived_nodes {
      let deps = direct_deps_map[target_cr]
      let seen : Map[@ontology.ColRef, Bool] = Map([])
      for dep in deps {
        seen[dep] = true
      }
      let ref_kp_ents : Array[String] = []
      match ctx.derived_defs.get(target_cr) {
        Some(@ontology.DerivedDef::Lookup(target_entity~, ..)) =>
          if target_entity != target_cr.entity &&
            host_kp_cols.contains(target_entity) {
            ref_kp_ents.push(target_entity)
          }
        Some(
          @ontology.DerivedDef::GroupAggregate(source_entity~, ..)
          | @ontology.DerivedDef::Extremum(source_entity~, ..),
        ) =>
          if source_entity != target_cr.entity &&
            host_kp_cols.contains(source_entity) {
            ref_kp_ents.push(source_entity)
          }
        Some(
          @ontology.DerivedDef::KeyedProjection(
            source_entity~,
            extra_sources~,
            ..
          ),
        ) => {
          if source_entity != target_cr.entity &&
            host_kp_cols.contains(source_entity) {
            ref_kp_ents.push(source_entity)
          }
          for es in extra_sources {
            if es.source_entity != target_cr.entity &&
              host_kp_cols.contains(es.source_entity) {
              ref_kp_ents.push(es.source_entity)
            }
          }
        }
        _ => ()
      }
      if ref_kp_ents.length() > 0 {
        for kp_ent in ref_kp_ents {
          for kp_cr in host_kp_cols.get(kp_ent).unwrap_or([]) {
            add_col_if_new(seen, deps, kp_cr)
          }
        }
        deps.sort()
      }
    }
  }

  derived_nodes.sort()

  // 3-color DFS cycle detection and bottom-up topological ordering.
  let color : Map[@ontology.ColRef, Int32] = Map([])
  let topo : Array[@ontology.ColRef] = []
  let dfs_stack : Array[@ontology.ColRef] = []

  fn dfs(node : @ontology.ColRef) -> Unit raise PlanError {
    color[node] = 1
    dfs_stack.push(node)
    match direct_deps_map.get(node) {
      Some(deps) =>
        for dep in deps {
          if direct_deps_map.contains(dep) {
            let c = color.get(dep).unwrap_or(0)
            if c == 1 {
              let cyc : Array[String] = []
              for s in dfs_stack {
                cyc.push("\{s.entity}.\{s.col}")
              }
              cyc.push("\{dep.entity}.\{dep.col}")
              raise PlanError::DerivedCycle(
                cycle=ReadOnlyArray::from_array(cyc),
              )
            }
            if c == 0 {
              dfs(dep)
            }
          }
        }
      None => ()
    }
    let _ = dfs_stack.pop()
    color[node] = 2
    topo.push(node)
  }

  for dn in derived_nodes {
    if color.get(dn).unwrap_or(0) == 0 {
      dfs(dn)
    }
  }

  // Build reverse dependency map `src -> direct derived dependents` and full multi-hop closure `F(w)`.
  let rev_map : Map[@ontology.ColRef, Array[@ontology.ColRef]] = Map([])
  let all_srcs_seen : Map[@ontology.ColRef, Bool] = Map([])
  let all_srcs : Array[@ontology.ColRef] = []

  for dn in derived_nodes {
    add_col_if_new(all_srcs_seen, all_srcs, dn)
    for src in direct_deps_map[dn] {
      add_col_if_new(all_srcs_seen, all_srcs, src)
      match rev_map.get(src) {
        Some(arr) => arr.push(dn)
        None => rev_map[src] = [dn]
      }
    }
  }
  all_srcs.sort()

  let closure_map : Map[@ontology.ColRef, Array[@ontology.ColRef]] = Map([])
  let closure_entries : Array[
    (@ontology.ColRef, ReadOnlyArray[@ontology.ColRef]),
  ] = []
  for src in all_srcs {
    let vis : Map[@ontology.ColRef, Bool] = Map([])
    let reachable : Array[@ontology.ColRef] = []
    let work : Array[@ontology.ColRef] = []
    match rev_map.get(src) {
      Some(nexts) =>
        for n in nexts {
          work.push(n)
        }
      None => ()
    }
    while work.length() > 0 {
      let cur = work.pop().unwrap()
      if !vis.contains(cur) {
        vis[cur] = true
        reachable.push(cur)
        match rev_map.get(cur) {
          Some(nexts) =>
            for n in nexts {
              work.push(n)
            }
          None => ()
        }
      }
    }
    reachable.sort()
    closure_map[src] = reachable
    closure_entries.push((src, ReadOnlyArray::from_array(reachable)))
  }

  let direct_entries : Array[
    (@ontology.ColRef, ReadOnlyArray[@ontology.ColRef]),
  ] = []
  for dn in derived_nodes {
    direct_entries.push((dn, ReadOnlyArray::from_array(direct_deps_map[dn])))
  }

  // O1: Enforce derived column (`SameRowScalar`, `GroupAggregate`, `Extremum`, `Lookup`,
  // `KeyedProjection`) sensitivity, subject-path composition (`R2-C-02`/`L-06`), AND `shows_cols`
  // policy-visibility inheritance along the full Graph 1 topological order (`D-09.2` O1, `DEF-C40-03`).
  for dn in topo {
    let target_sens = match ctx.columns.get(dn) {
      Some(cdecl) => cdecl.sensitivity
      None => @ontology.FieldSensitivity::Public
    }
    let val_deps = value_deps_map.get(dn).unwrap_or(Map([]))
    let tgt_lvl = col_vis_level(ctx, all_policies, dn.entity, dn.col)
    for src in direct_deps_map.get(dn).unwrap_or([]) {
      let src_decl_opt = ctx.columns.get(src)
      let src_sens = match src_decl_opt {
        Some(sc) => sc.sensitivity
        None => @ontology.FieldSensitivity::Public
      }
      match src_sens {
        @ontology.FieldSensitivity::Secret =>
          match target_sens {
            @ontology.FieldSensitivity::Secret
            | @ontology.FieldSensitivity::SecretPersonal(..) => ()
            @ontology.FieldSensitivity::Public
            | @ontology.FieldSensitivity::Personal(..) =>
              raise PlanError::DerivedSensitivityLeak(
                entity=dn.entity,
                col=dn.col,
                source_entity=src.entity,
                source_col=src.col,
                required_sensitivity="Secret",
              )
          }
        @ontology.FieldSensitivity::Personal(
          subject_entity=src_subj,
          subject_path=src_path,
        ) =>
          match target_sens {
            @ontology.FieldSensitivity::Personal(
              subject_entity=tgt_subj,
              subject_path=tgt_path,
            )
            | @ontology.FieldSensitivity::SecretPersonal(
              subject_entity=tgt_subj,
              subject_path=tgt_path,
            ) =>
              if !derived_personal_paths_compatible(
                  ctx, dn, src, src_subj, src_path, tgt_subj, tgt_path,
                ) {
                raise PlanError::DerivedSensitivityLeak(
                  entity=dn.entity,
                  col=dn.col,
                  source_entity=src.entity,
                  source_col=src.col,
                  required_sensitivity="Personal(\{src_subj})",
                )
              }
            @ontology.FieldSensitivity::Secret
            | @ontology.FieldSensitivity::Public =>
              raise PlanError::DerivedSensitivityLeak(
                entity=dn.entity,
                col=dn.col,
                source_entity=src.entity,
                source_col=src.col,
                required_sensitivity="Personal(\{src_subj})",
              )
          }
        @ontology.FieldSensitivity::SecretPersonal(
          subject_entity=src_subj,
          subject_path=src_path,
        ) =>
          match target_sens {
            @ontology.FieldSensitivity::SecretPersonal(
              subject_entity=tgt_subj,
              subject_path=tgt_path,
            ) =>
              if !derived_personal_paths_compatible(
                  ctx, dn, src, src_subj, src_path, tgt_subj, tgt_path,
                ) {
                raise PlanError::DerivedSensitivityLeak(
                  entity=dn.entity,
                  col=dn.col,
                  source_entity=src.entity,
                  source_col=src.col,
                  required_sensitivity="SecretPersonal(\{src_subj})",
                )
              }
            @ontology.FieldSensitivity::Secret
            | @ontology.FieldSensitivity::Personal(..)
            | @ontology.FieldSensitivity::Public =>
              raise PlanError::DerivedSensitivityLeak(
                entity=dn.entity,
                col=dn.col,
                source_entity=src.entity,
                source_col=src.col,
                required_sensitivity="SecretPersonal(\{src_subj})",
              )
          }
        @ontology.FieldSensitivity::Public => ()
      }
      // `DEF-C41-02` + `R2-C-02`: Enforce policy-visibility confidentiality lattice (`shows_cols`
      // hidden base columns cannot flow into publicly visible derived columns, including visible
      // `Personal` columns). Exempt ONLY pure structural addressing keys (`group_by_fks` /
      // `pointer_fk` / `key_cols`) that are `Public` `ImmutableRef` AND are NEVER referenced as a
      // value, aggregate, order, or filter source (`!val_deps.contains(src)`).
      let is_pure_structural_addressing_key = if val_deps.contains(src) {
        false
      } else {
        match src_decl_opt {
          Some(sc) =>
            match (sc.role, sc.sensitivity) {
              (
                @ontology.ColumnRoleKind::ImmutableRef(..),
                @ontology.FieldSensitivity::Public,
              ) => true
              _ => false
            }
          None => false
        }
      }
      if !is_pure_structural_addressing_key {
        let src_lvl = col_vis_level(ctx, all_policies, src.entity, src.col)
        if src_lvl > tgt_lvl {
          raise PlanError::DerivedSensitivityLeak(
            entity=dn.entity,
            col=dn.col,
            source_entity=src.entity,
            source_col=src.col,
            required_sensitivity=if src_lvl >= 2 {
              "Secret"
            } else {
              "PolicyHidden"
            },
          )
        }
      }
    }
  }

  let plan : DerivedGraphPlan = {
    topo_order: ReadOnlyArray::from_array(topo),
    direct_deps: ReadOnlyArray::from_array(direct_entries),
    transitive_closure: ReadOnlyArray::from_array(closure_entries),
  }
  (plan, direct_deps_map, closure_map)
}
