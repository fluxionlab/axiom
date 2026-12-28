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
  derived_defs : Map[@ontology.ColRef, @ontology.DerivedDef]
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
  valid_from_states : ReadOnlyArray[String]?
  to_states : ReadOnlyArray[String]
  shared_transition : @ontology.SharedTransitionSpec?
  w_cols : ReadOnlyArray[@ontology.ColRef]
  fact_init_cols : ReadOnlyArray[@ontology.ColRef]
  effective_r_cols : ReadOnlyArray[@ontology.ColRef]
  pure_add : Bool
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
fn validate_and_build_graph1(
  ctx : CompileCtx,
) -> (
  DerivedGraphPlan,
  Map[@ontology.ColRef, Array[@ontology.ColRef]],
  Map[@ontology.ColRef, Array[@ontology.ColRef]],
) raise PlanError {
  let direct_deps_map : Map[@ontology.ColRef, Array[@ontology.ColRef]] = Map([])
  let derived_nodes : Array[@ontology.ColRef] = []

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
      match d.def() {
        @ontology.DerivedDef::SameRowScalar(expr~) => {
          if @ontology.expr_has_cross_row_or_entity_read(expr, d.entity()) {
            raise PlanError::SameRowScalarViolation(
              entity=d.entity(),
              col=d.col(),
              reason="same_row_scalar cannot read cross-row or cross-entity columns",
            )
          }
          add_expr_cols_if_new(seen, deps, expr)
          for dep in deps {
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
            if !ctx.columns.contains(src_fk) {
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
            | @ontology.AggOp::Every(e) => add_expr_cols_if_new(seen, deps, e)
            @ontology.AggOp::WeightedSum(value~, weight~) => {
              add_expr_cols_if_new(seen, deps, value)
              add_expr_cols_if_new(seen, deps, weight)
            }
          }
          match filter {
            Some(f) => add_expr_cols_if_new(seen, deps, f)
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
            if !ctx.columns.contains(src_fk) {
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
          add_col_if_new(
            seen,
            deps,
            @ontology.ColRef::new(source_entity, order_col),
          )
          add_col_if_new(
            seen,
            deps,
            @ontology.ColRef::new(source_entity, value_col),
          )
          match filter {
            Some(f) => add_expr_cols_if_new(seen, deps, f)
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
          if !ctx.columns.contains(ptr_cr) {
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
          add_col_if_new(seen, deps, ptr_cr)
          add_col_if_new(
            seen,
            deps,
            @ontology.ColRef::new(target_entity, target_col),
          )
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
        ) => {
          if !ctx.entities.contains(source_entity) {
            raise PlanError::UnknownEntity(
              entity=source_entity,
              context="KeyedProjection(\{d.entity()}.\{d.col()})",
            )
          }
          for kcol in key_cols {
            let kcr = @ontology.ColRef::new(source_entity, kcol)
            if !ctx.columns.contains(kcr) {
              raise PlanError::UnknownColumn(
                entity=source_entity,
                col=kcol,
                context="KeyedProjection.key_col",
              )
            }
            if !is_immutable_non_null_col(ctx, source_entity, kcol) {
              raise PlanError::MutableKeyInKeyedProjection(
                entity=d.entity(),
                col=d.col(),
                key_col=kcol,
              )
            }
            add_col_if_new(seen, deps, kcr)
          }
          add_expr_cols_if_new(seen, deps, value_expr)
          match reducer {
            Some(@ontology.ProjectionReducer::Sum(e)) =>
              add_expr_cols_if_new(seen, deps, e)
            _ => ()
          }
        }
      }

      for dep in deps {
        if !ctx.columns.contains(dep) {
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
      derived_nodes.push(target_cr)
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

  let plan : DerivedGraphPlan = {
    topo_order: ReadOnlyArray::from_array(topo),
    direct_deps: ReadOnlyArray::from_array(direct_entries),
    transitive_closure: ReadOnlyArray::from_array(closure_entries),
  }
  (plan, direct_deps_map, closure_map)
}
