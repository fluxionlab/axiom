///|
/// Per-interaction static lock execution plan consumed by `build_table_write_graph` (`D-03`, `N-04`):
/// - `caller_locked_ents`: entities actually locked by `OrderedLateralLock` in Step 1c
///   when `reverify_caller_in_tx && caller_policy is Some(_)` (strictly static `EntityCol` targets;
///   excludes non-locking `Has` / `IsLive` / `IsLiveEntity` predicates per `N-04`).
/// - `layer_decls`: active `NormDecl`s at each simulated cascade layer `0, 1, ...`
///   (covers both regular interactions and synthetic `TimerDecl` interactions per `N-04`).
priv struct InteractionLockSpec {
  caller_locked_ents : Array[String]
  layer_footprints : Array[ReadOnlyArray[String]]
  layer_decls : Array[Array[NormDecl]]
}

///|
/// Mirrors runtime `expr_has_row_or_db_dep || expr_uses_cause_pk` in `enforce_caller_policy_in_tx`
/// so static `G_tbl` Step 1c edges match the exact set of `EntityCol` targets locked by
/// `OrderedLateralLock` (`D-03`, `N-04`).
fn expr_has_dynamic_row_dep(expr : @ontology.Expr) -> Bool {
  match expr {
    @ontology.Expr::TargetCol(..)
    | @ontology.Expr::CauseCol(..)
    | @ontology.Expr::EntityCol(..)
    | @ontology.Expr::JoinCol(..)
    | @ontology.Expr::TargetPk
    | @ontology.Expr::TargetVersion
    | @ontology.Expr::CausePk => true
    @ontology.Expr::Unary(_, inner) => expr_has_dynamic_row_dep(inner)
    @ontology.Expr::Binary(_, lhs, rhs) =>
      expr_has_dynamic_row_dep(lhs) || expr_has_dynamic_row_dep(rhs)
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      expr_has_dynamic_row_dep(cond) ||
      expr_has_dynamic_row_dep(then_expr) ||
      expr_has_dynamic_row_dep(else_expr)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_has_dynamic_row_dep(col_expr) || expr_has_dynamic_row_dep(fallback)
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      expr_has_dynamic_row_dep(lhs) || expr_has_dynamic_row_dep(rhs)
    @ontology.Expr::JsonObject(fields~) => {
      for kv in fields {
        if expr_has_dynamic_row_dep(kv.1) {
          return true
        }
      }
      false
    }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) => expr_has_dynamic_row_dep(expr)
    @ontology.Expr::StartsWith(expr~, prefix~) =>
      expr_has_dynamic_row_dep(expr) || expr_has_dynamic_row_dep(prefix)
    _ => false
  }
}

///|
/// Collects the exact sorted list of entities locked by `OrderedLateralLock` inside
/// `enforce_caller_policy_in_tx` for a given `caller_policy` (`N-04`).
fn collect_caller_policy_locked_entities(
  pe : @ontology.PolicyExpr,
) -> Array[String] {
  let seen : Map[String, Bool] = Map([])
  let out : Array[String] = []
  fn record_ent(ent : String) -> Unit {
    if !seen.contains(ent) {
      seen[ent] = true
      out.push(ent)
    }
  }
  fn walk_expr(expr : @ontology.Expr) -> Unit {
    match expr {
      @ontology.Expr::EntityCol(entity~, row_id_expr~, ..) => {
        walk_expr(row_id_expr)
        if !expr_has_dynamic_row_dep(row_id_expr) {
          record_ent(entity)
        }
      }
      @ontology.Expr::Unary(_, inner) => walk_expr(inner)
      @ontology.Expr::Binary(_, lhs, rhs) => {
        walk_expr(lhs)
        walk_expr(rhs)
      }
      @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
        walk_expr(cond)
        walk_expr(then_expr)
        walk_expr(else_expr)
      }
      @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
        walk_expr(col_expr)
        walk_expr(fallback)
      }
      @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
        walk_expr(lhs)
        walk_expr(rhs)
      }
      @ontology.Expr::JsonObject(fields~) =>
        for kv in fields {
          walk_expr(kv.1)
        }
      @ontology.Expr::InParam(expr~, ..)
      | @ontology.Expr::NotInParam(expr~, ..) => walk_expr(expr)
      @ontology.Expr::StartsWith(expr~, prefix~) => {
        walk_expr(expr)
        walk_expr(prefix)
      }
      _ => ()
    }
  }
  fn walk_policy(p : @ontology.PolicyExpr) -> Unit {
    match p {
      @ontology.PolicyExpr::AllowAll
      | @ontology.PolicyExpr::DenyAll
      | @ontology.PolicyExpr::OnlyBy(..)
      | @ontology.PolicyExpr::OnlyToExclude => ()
      @ontology.PolicyExpr::Predicate(expr)
      | @ontology.PolicyExpr::IsLive(subject_expr=expr, ..)
      | @ontology.PolicyExpr::IsLiveEntity(subject_expr=expr, ..) =>
        walk_expr(expr)
      @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) => {
        walk_policy(a)
        walk_policy(b)
      }
      @ontology.PolicyExpr::Not(a) => walk_policy(a)
      @ontology.PolicyExpr::Has(predicate~, ..) => walk_policy(predicate)
    }
  }
  walk_policy(pe)
  out.sort_by(String::lexical_compare)
  out
}

///|
/// Returns all caller-admission `PolicyExpr`s declared on `inter` (`caller_policy` + ordered `caller_guards`).
fn collect_all_interaction_caller_policies(
  inter : @ontology.InteractionDecl,
) -> Array[@ontology.PolicyExpr] {
  let out : Array[@ontology.PolicyExpr] = []
  match inter.caller_policy {
    Some(cp) => out.push(cp)
    None => ()
  }
  for g in inter.caller_guards {
    out.push(g.1)
  }
  out
}

///|
/// Collects the deduplicated sorted list of entities locked by `OrderedLateralLock` in Step 1c
/// across BOTH `caller_policy` and all `caller_guards` (`F-02`, `L-03`).
fn collect_interaction_caller_locked_entities(
  inter : @ontology.InteractionDecl,
) -> Array[String] {
  let seen : Map[String, Bool] = Map([])
  let out : Array[String] = []
  for pe in collect_all_interaction_caller_policies(inter) {
    for ent in collect_caller_policy_locked_entities(pe) {
      if !seen.contains(ent) {
        seen[ent] = true
        out.push(ent)
      }
    }
  }
  out.sort_by(String::lexical_compare)
  out
}

///|
/// Computes the transitive IVM & Lookup host/target write-lock closure starting from a set of
/// written entities. Shared between `build_table_write_graph` and `compute_required_scc_gates`
/// so both use identical lock footprints (`D-03`).
fn expand_ivm_lookup_closure(
  ctx : CompileCtx,
  written_entities : Array[String],
) -> Map[String, Bool] {
  let footprint : Map[String, Bool] = Map([])
  let queue : Array[String] = []
  for e in written_entities {
    if !footprint.contains(e) {
      footprint[e] = true
      queue.push(e)
    }
  }
  while queue.length() > 0 {
    let cur = queue.pop().unwrap()
    for col_ref, def in ctx.derived_defs {
      let host_ent = col_ref.entity
      match def {
        @ontology.DerivedDef::GroupAggregate(source_entity~, ..)
        | @ontology.DerivedDef::Extremum(source_entity~, ..) =>
          if source_entity == cur && !footprint.contains(host_ent) {
            footprint[host_ent] = true
            queue.push(host_ent)
          }
        @ontology.DerivedDef::KeyedProjection(
          source_entity~,
          extra_sources~,
          ..
        ) => {
          if source_entity == cur && !footprint.contains(host_ent) {
            footprint[host_ent] = true
            queue.push(host_ent)
          }
          for es in extra_sources {
            if es.source_entity == cur && !footprint.contains(host_ent) {
              footprint[host_ent] = true
              queue.push(host_ent)
            }
          }
        }
        @ontology.DerivedDef::Lookup(target_entity~, ..) => {
          if host_ent == cur && !footprint.contains(target_entity) {
            footprint[target_entity] = true
            queue.push(target_entity)
          }
          if target_entity == cur && !footprint.contains(host_ent) {
            footprint[host_ent] = true
            queue.push(host_ent)
          }
        }
        @ontology.DerivedDef::SameRowScalar(..) => ()
      }
    }
  }
  footprint
}

///|
/// Computes the complete per-layer static lock footprint `F_k` matching runtime Mode C/D
/// (`src/engine/set_pushdown.mbt:compute_needed_fold_entities` + forward IVM/Lookup closure):
///   1. Direct write targets & their transitive forward IVM/Lookup closure;
///   2. Explicit `Expr::EntityCol` read entities in `ldecls`;
///   3. Backward transitive `DerivedDef` source closure (`GroupAggregate`, `Extremum`,
///      `KeyedProjection` primary + `extra_sources`, `Lookup`, `SameRowScalar`) for every
///      derived column read by `ldecls` (including `TargetColOrder`/`CauseColOrder`),
///      declared on born target entities, or forward-triggered by `ldecls` writes (`DEF-C4-01`).
///
/// Shared across `build_table_write_graph`, `host_prelock_edges`, and `compute_required_scc_gates`
/// so static `G_tbl` edges and SCC gate footprints have a single source of truth.
fn compute_layer_lock_footprint(
  ctx : CompileCtx,
  closure_map : Map[@ontology.ColRef, Array[@ontology.ColRef]],
  ldecls : Array[NormDecl],
) -> Array[String] {
  let layer_writes : Array[String] = []
  let layer_writes_set : Map[String, Bool] = Map([])
  let written_cols : Map[@ontology.ColRef, Bool] = Map([])
  let read_derived_cols : Map[@ontology.ColRef, Bool] = Map([])

  for d in ldecls {
    if !layer_writes_set.contains(d.target_ent) {
      layer_writes_set[d.target_ent] = true
      layer_writes.push(d.target_ent)
    }
    for wc in d.w_cols {
      written_cols[wc] = true
    }
    for fc in d.fact_init_cols {
      written_cols[fc] = true
    }
    if d.pure_born() || d.key_or_born() {
      written_cols[@ontology.ColRef::new(d.target_ent, "id")] = true
      match ctx.entities.get(d.target_ent) {
        Some(sp) =>
          for dd in sp.derived() {
            read_derived_cols[@ontology.ColRef::new(dd.entity(), dd.col())] = true
          }
        None => ()
      }
    }
    if d.deletes_row {
      written_cols[@ontology.ColRef::new(d.target_ent, "id")] = true
      match ctx.entities.get(d.target_ent) {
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
    for rc in d.effective_r_cols {
      if ctx.derived_defs.contains(rc) {
        read_derived_cols[rc] = true
      }
    }
  }

  let fp = expand_ivm_lookup_closure(ctx, layer_writes)
  for d in ldecls {
    for re in d.entity_col_read_ents {
      fp[re] = true
    }
    // R2-A-04: Include EntityCol targets & derived columns read by layer-end GateDecls
    // activated by `d.to_states` in this layer.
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
              fp[cr.entity] = true
              if ctx.derived_defs.contains(cr) {
                read_derived_cols[cr] = true
              }
            }
          }
        }
      }
    }
  }

  // Forward derived closure from written columns & KeyedProjection sources
  for wc, _ in written_cols {
    for dcr in closure_map.get(wc).unwrap_or([]) {
      fp[dcr.entity] = true
      read_derived_cols[dcr] = true
    }
  }
  for col_ref, def in ctx.derived_defs {
    match def {
      @ontology.DerivedDef::KeyedProjection(source_entity~, extra_sources~, ..) => {
        let mut src_written = layer_writes_set.contains(source_entity)
        if !src_written {
          for es in extra_sources {
            if layer_writes_set.contains(es.source_entity) {
              src_written = true
              break
            }
          }
        }
        if src_written {
          fp[col_ref.entity] = true
          read_derived_cols[col_ref] = true
        }
      }
      _ => ()
    }
  }

  // Backward transitive closure over `DerivedDef` mirroring `compute_needed_fold_entities`
  let mut changed = true
  while changed {
    changed = false
    for cr, _ in read_derived_cols {
      match ctx.derived_defs.get(cr) {
        Some(
          @ontology.DerivedDef::GroupAggregate(source_entity~, ..)
          | @ontology.DerivedDef::Extremum(source_entity~, ..),
        ) => {
          if !fp.contains(source_entity) {
            fp[source_entity] = true
            changed = true
          }
          match ctx.entities.get(source_entity) {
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
          if !fp.contains(target_entity) {
            fp[target_entity] = true
            changed = true
          }
          let tcr = @ontology.ColRef::new(target_entity, target_col)
          if ctx.derived_defs.contains(tcr) && !read_derived_cols.contains(tcr) {
            read_derived_cols[tcr] = true
            changed = true
          }
        }
        Some(@ontology.DerivedDef::SameRowScalar(..)) =>
          match ctx.entities.get(cr.entity) {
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
          if !fp.contains(source_entity) {
            fp[source_entity] = true
            changed = true
          }
          match ctx.entities.get(source_entity) {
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
            if !fp.contains(es.source_entity) {
              fp[es.source_entity] = true
              changed = true
            }
            match ctx.entities.get(es.source_entity) {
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
  for e, _ in fp {
    out.push(e)
  }
  out.sort_by(String::lexical_compare)
  out
}

///|
/// Returns true iff an entity `ent` in layer `ldecls` is touched STRICTLY via pure same-row
/// `MatchSelf` cascade rules on `ent` itself — i.e., no non-`MatchSelf` rule targeting `ent`,
/// no cross-row `EntityCol(ent, ..)` in any decl or activated `GateDecl`, and no other entity's
/// write/IVM/Lookup/KeyedProjection/backward-derived closure in `ldecls` reaches `ent` (`R2-B-02`).
fn layer_touches_entity_only_via_match_self(
  ctx : CompileCtx,
  closure_map : Map[@ontology.ColRef, Array[@ontology.ColRef]],
  ldecls : Array[NormDecl],
  ent : String,
) -> Bool {
  let e_decls : Array[NormDecl] = []
  let other_decls : Array[NormDecl] = []
  for d in ldecls {
    if d.entity_col_read_ents.contains(ent) {
      return false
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
              if cr.entity == ent &&
                @ontology.expr_has_cross_row_or_entity_read(
                  g.predicate(),
                  d.target_ent,
                ) {
                return false
              }
            }
          }
        }
      }
    }
    if d.target_ent == ent {
      if d.is_action ||
        d.cause_ent != ent ||
        d.match_spec != @ontology.MatchSpec::MatchSelf {
        return false
      }
      e_decls.push(d)
    } else {
      other_decls.push(d)
    }
  }
  if e_decls.length() == 0 {
    return false
  }
  if other_decls.length() > 0 {
    let other_fp = compute_layer_lock_footprint(ctx, closure_map, other_decls)
    if other_fp.contains(ent) {
      return false
    }
  }
  true
}

///|
/// Builds table-level lock/write precedence graph `G_tbl` including forward cascades,
/// Lookup target version-bumps, reverse post-write Lookup/IVM refreshes, single-table
/// self-referential reverse maintenance self-loops (`emp.mgr_id -> emp.name`), and static
/// per-interaction execution precedence edges (Step 1c `caller_policy` locks including same-table
/// `p == t` `R2-B-01`, cross-layer IVM/read/backward-derived-source precedence including
/// same-table non-pure-`MatchSelf` `u == v` `R2-B-02`, and host pre-lock edges across regular
/// and synthetic timer interactions, `D-03`, `N-04`, `DEF-C4-01`).
fn build_table_write_graph(
  ctx : CompileCtx,
  closure_map : Map[@ontology.ColRef, Array[@ontology.ColRef]],
  rule_decls : Array[NormDecl],
  inter_lock_specs : Array[InteractionLockSpec],
  host_prelock_edges : Array[(String, String)],
) -> (TableWriteGraphPlan, Map[String, Array[Int64]], Map[String, Bool]) {
  let n = ctx.entity_names.length()
  let ent_idx : Map[String, Int32] = Map([])
  for i = 0; i < n; i = i + 1 {
    ent_idx[ctx.entity_names[i]] = i
  }

  let adj : Array[Array[Int32]] = Array::makei(n, fn(_) { [] })
  let edge_seen : Map[(Int32, Int32), Bool] = Map([])
  let self_reverse_loop : Map[String, Bool] = Map([])

  fn add_edge(src : String, dst : String) -> Unit {
    match (ent_idx.get(src), ent_idx.get(dst)) {
      (Some(u), Some(v)) =>
        if u != v && !edge_seen.contains((u, v)) {
          edge_seen[(u, v)] = true
          adj[u].push(v)
        }
      _ => ()
    }
  }

  // Forward cascades: cause_ent -> target_ent; non-MatchSelf self-cascades set self_reverse_loop (R2-B-02)
  for r in rule_decls {
    if r.cause_ent == r.target_ent {
      match r.match_spec {
        @ontology.MatchSpec::MatchSelf => ()
        _ => self_reverse_loop[r.target_ent] = true
      }
    } else {
      add_edge(r.cause_ent, r.target_ent)
    }
  }

  // Derived IVM & Lookup bidirectional write/lock dependencies
  for col_ref, def in ctx.derived_defs {
    let host_ent = col_ref.entity
    match def {
      @ontology.DerivedDef::SameRowScalar(..) => ()
      @ontology.DerivedDef::GroupAggregate(source_entity~, ..)
      | @ontology.DerivedDef::Extremum(source_entity~, ..) =>
        if source_entity == host_ent {
          self_reverse_loop[host_ent] = true
        } else {
          add_edge(source_entity, host_ent)
        }
      @ontology.DerivedDef::KeyedProjection(source_entity~, extra_sources~, ..) => {
        if source_entity == host_ent {
          self_reverse_loop[host_ent] = true
        } else {
          add_edge(source_entity, host_ent)
        }
        for es in extra_sources {
          if es.source_entity == host_ent {
            self_reverse_loop[host_ent] = true
          } else {
            add_edge(es.source_entity, host_ent)
          }
        }
      }
      @ontology.DerivedDef::Lookup(target_entity~, ..) =>
        if target_entity == host_ent {
          self_reverse_loop[host_ent] = true
        } else {
          // Host pointer write bumps target version (host -> target),
          // and target column update reverse-refreshes hosts (target -> host).
          add_edge(host_ent, target_entity)
          add_edge(target_entity, host_ent)
        }
    }
  }

  // Static per-interaction lock acquisition precedence edges (`D-03`, `N-04`, `DEF-C4-01`, `D-03.4`):
  //   1. Cross-layer precedence: for every pair of layers `k < k'`, every entity in layer `k`'s
  //      single-source-of-truth `CompiledLayerPlan.lock_footprint` `F_k` precedes every distinct
  //      entity in `F_{k'}`.
  //   2. Step 1c `caller_policy` precedence: every entity locked by `OrderedLateralLock` in
  //      Step 1c precedes every distinct entity in the interaction's full layer footprint.
  for spec in inter_lock_specs {
    let full_fp_seen : Map[String, Bool] = Map([])
    let full_fp : Array[String] = []
    for fp_list in spec.layer_footprints {
      for e in fp_list {
        if !full_fp_seen.contains(e) {
          full_fp_seen[e] = true
          full_fp.push(e)
        }
      }
    }
    for k = 0; k < spec.layer_footprints.length(); k = k + 1 {
      for kp = k + 1; kp < spec.layer_footprints.length(); kp = kp + 1 {
        let kp_decls = if kp < spec.layer_decls.length() {
          spec.layer_decls[kp]
        } else {
          []
        }
        for u in spec.layer_footprints[k] {
          for v in spec.layer_footprints[kp] {
            if u != v {
              add_edge(u, v)
            } else if !layer_touches_entity_only_via_match_self(
                ctx, closure_map, kp_decls, u,
              ) {
              self_reverse_loop[u] = true
            }
          }
        }
      }
    }
    for p in spec.caller_locked_ents {
      for t in full_fp {
        if p == t {
          self_reverse_loop[p] = true
        } else {
          add_edge(p, t)
        }
      }
    }
  }

  // Host pre-lock edges for TimerDecl / ExternalProcessDecl (host row locked before Layer 0 reads;
  // same-table cross-row edge `edge.0 == edge.1` sets `self_reverse_loop`, `R2-B-02`)
  for edge in host_prelock_edges {
    if edge.0 == edge.1 {
      self_reverse_loop[edge.0] = true
    } else {
      add_edge(edge.0, edge.1)
    }
  }

  let raw_sccs = tarjan_scc_int(n, adj)
  let num_sccs = raw_sccs.length()
  let node_to_scc : Array[Int32] = Array::make(n, -1)
  let scc_ents : Array[Array[String]] = []
  let scc_min_name : Array[String] = []
  for cid = 0; cid < num_sccs; cid = cid + 1 {
    let ents : Array[String] = []
    for idx in raw_sccs[cid] {
      node_to_scc[idx] = cid
      ents.push(ctx.entity_names[idx])
    }
    ents.sort_by(String::lexical_compare)
    scc_ents.push(ents)
    scc_min_name.push(ents[0])
  }

  // Build condensation DAG over `raw_sccs` and compute Kahn topological order
  // with deterministic `String::lexical_compare` tie-breaking so every acyclic
  // edge `u -> v` strictly satisfies `ord(u) < ord(v)` (D-06.1).
  let cond_adj : Array[Array[Int32]] = Array::makei(num_sccs, fn(_) { [] })
  let cond_edge_seen : Map[(Int32, Int32), Bool] = Map([])
  let indeg : Array[Int32] = Array::make(num_sccs, 0)
  for u = 0; u < n; u = u + 1 {
    let cu = node_to_scc[u]
    for v in adj[u] {
      let cv = node_to_scc[v]
      if cu != cv && !cond_edge_seen.contains((cu, cv)) {
        cond_edge_seen[(cu, cv)] = true
        cond_adj[cu].push(cv)
        indeg[cv] = indeg[cv] + 1
      }
    }
  }

  let ready : Array[Int32] = []
  for cid = 0; cid < num_sccs; cid = cid + 1 {
    if indeg[cid] == 0 {
      ready.push(cid)
    }
  }
  let topo_sccs : Array[Int32] = []
  while ready.length() > 0 {
    // Pick ready SCC with lexicographically smallest minimum entity name.
    let mut best_pos = 0
    for i = 1; i < ready.length(); i = i + 1 {
      if scc_min_name[ready[i]].lexical_compare(scc_min_name[ready[best_pos]]) <
        0 {
        best_pos = i
      }
    }
    let cu = ready.remove(best_pos)
    topo_sccs.push(cu)
    for cv in cond_adj[cu] {
      indeg[cv] = indeg[cv] - 1
      if indeg[cv] == 0 {
        ready.push(cv)
      }
    }
  }

  let scc_infos : Array[TableSccInfo] = []
  let entity_gates : Map[String, Array[Int64]] = Map([])
  let entity_lock_ord : Array[(String, Int32)] = []

  let mut next_gate_id : Int64 = 10001L
  let mut lock_ord_counter = 0
  for sid = 0; sid < topo_sccs.length(); sid = sid + 1 {
    let ents = scc_ents[topo_sccs[sid]]
    let mut has_self_loop = false
    for e in ents {
      entity_lock_ord.push((e, lock_ord_counter))
      lock_ord_counter = lock_ord_counter + 1
      if self_reverse_loop.contains(e) {
        has_self_loop = true
      }
    }
    let needs_gate = ents.length() >= 2 || has_self_loop
    let gate_id : Int64? = if needs_gate {
      let gid = next_gate_id
      next_gate_id = next_gate_id + 1L
      for e in ents {
        match entity_gates.get(e) {
          Some(arr) => arr.push(gid)
          None => entity_gates[e] = [gid]
        }
      }
      Some(gid)
    } else {
      None
    }
    scc_infos.push({
      scc_id: sid,
      entities: ReadOnlyArray::from_array(ents),
      has_self_reverse_loop: has_self_loop,
      advisory_gate_id: gate_id,
    })
  }

  let plan : TableWriteGraphPlan = {
    entity_lock_order: ReadOnlyArray::from_array(entity_lock_ord),
    sccs: ReadOnlyArray::from_array(scc_infos),
  }
  (plan, entity_gates, self_reverse_loop)
}

///|
/// Computes full write/lock footprint (direct writes + cascades + IVM/Lookup targets & hosts
/// expanded ONLY from written entities, unioned with read-locked `caller_policy` & `EntityCol`
/// entities) and derives sorted `required_scc_gates` for an interaction (`D-03`, `N-04`).
fn compute_required_scc_gates(
  ctx : CompileCtx,
  written_entities : Array[String],
  locked_read_entities : Array[String],
  table_graph : TableWriteGraphPlan,
  self_reverse_loop : Map[String, Bool],
) -> Array[Int64] {
  let footprint = expand_ivm_lookup_closure(ctx, written_entities)
  for e in locked_read_entities {
    footprint[e] = true
  }

  let gate_seen : Map[Int64, Bool] = Map([])
  let gates : Array[Int64] = []
  for scc in table_graph.sccs {
    match scc.advisory_gate_id {
      None => ()
      Some(gid) => {
        let mut hit_count = 0
        let mut hit_self_loop = false
        for e in scc.entities {
          if footprint.contains(e) {
            hit_count = hit_count + 1
            if self_reverse_loop.contains(e) {
              hit_self_loop = true
            }
          }
        }
        if (scc.entities.length() >= 2 && hit_count >= 2) || hit_self_loop {
          if !gate_seen.contains(gid) {
            gate_seen[gid] = true
            gates.push(gid)
          }
        }
      }
    }
  }
  gates.sort()
  gates
}

///|
/// Computes the sorted, deduplicated set of `SubjectErasurePlan.erasure_gate_id`s (`1..9999`)
/// that an interaction must acquire in shared mode (`AdvisoryFairnessGate(exclusive=false)`)
/// BEFORE `G_tbl` SCC gates and `_CausalRoot_`, reusing the exact same static full-layer lock
/// footprint (`expand_ivm_lookup_closure(written_entities) ∪ locked_read_entities`) as
/// `compute_required_scc_gates` (`D-05.3`, `N-03`, `N-06`).
fn compute_required_erasure_gates(
  ctx : CompileCtx,
  written_entities : Array[String],
  locked_read_entities : Array[String],
  erasure_plans : Array[SubjectErasurePlan],
) -> Array[Int64] {
  if erasure_plans.length() == 0 {
    return []
  }
  let footprint = expand_ivm_lookup_closure(ctx, written_entities)
  for e in locked_read_entities {
    footprint[e] = true
  }
  let gate_seen : Map[Int64, Bool] = Map([])
  let gates : Array[Int64] = []
  for ep in erasure_plans {
    for cov in ep.covered_entities {
      if footprint.contains(cov) {
        if !gate_seen.contains(ep.erasure_gate_id) {
          gate_seen[ep.erasure_gate_id] = true
          gates.push(ep.erasure_gate_id)
        }
        break
      }
    }
  }
  gates.sort()
  gates
}

///|
fn collect_policy_reads_into(
  ctx : CompileCtx,
  subject_entities : Array[String],
  pe : @ontology.PolicyExpr,
  own_ent : String?,
  out : Map[@ontology.ColRef, Bool],
) -> Unit {
  match pe {
    @ontology.PolicyExpr::AllowAll
    | @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::OnlyToExclude => ()
    @ontology.PolicyExpr::Predicate(e) => {
      for cr in @ontology.extract_expr_reads(e) {
        out[cr] = true
      }
      if expr_uses_target_pk(e) {
        match own_ent {
          Some(oe) => out[@ontology.ColRef::new(oe, "id")] = true
          None => ()
        }
      }
      if @ontology.expr_uses_target_version(e) {
        match own_ent {
          Some(oe) => out[@ontology.ColRef::new(oe, "_version")] = true
          None => ()
        }
      }
    }
    @ontology.PolicyExpr::IsLive(subject_expr=e, ..) => {
      for cr in @ontology.extract_expr_reads(e) {
        out[cr] = true
      }
      if expr_uses_target_pk(e) {
        match own_ent {
          Some(oe) => out[@ontology.ColRef::new(oe, "id")] = true
          None => ()
        }
      }
      if @ontology.expr_uses_target_version(e) {
        match own_ent {
          Some(oe) => out[@ontology.ColRef::new(oe, "_version")] = true
          None => ()
        }
      }
      match e {
        @ontology.Expr::TargetCol(entity~, col~) =>
          match resolve_fk_target_entity(ctx, entity, col) {
            Some((tgt, _)) => out[@ontology.ColRef::new(tgt, "id")] = true
            None => ()
          }
        @ontology.Expr::CallerId =>
          for se in subject_entities {
            out[@ontology.ColRef::new(se, "id")] = true
          }
        _ => ()
      }
    }
    @ontology.PolicyExpr::IsLiveEntity(
      subject_entity~,
      subject_expr=e,
      live_col~,
      ..
    ) => {
      for cr in @ontology.extract_expr_reads(e) {
        out[cr] = true
      }
      if expr_uses_target_pk(e) {
        match own_ent {
          Some(oe) => out[@ontology.ColRef::new(oe, "id")] = true
          None => ()
        }
      }
      if @ontology.expr_uses_target_version(e) {
        match own_ent {
          Some(oe) => out[@ontology.ColRef::new(oe, "_version")] = true
          None => ()
        }
      }
      out[@ontology.ColRef::new(subject_entity, "id")] = true
      match live_col {
        Some(lc) => out[@ontology.ColRef::new(subject_entity, lc)] = true
        None => ()
      }
    }
    @ontology.PolicyExpr::Has(entity~, predicate~) => {
      out[@ontology.ColRef::new(entity, "id")] = true
      collect_policy_reads_into(
        ctx,
        subject_entities,
        predicate,
        Some(entity),
        out,
      )
    }
    @ontology.PolicyExpr::OnlyBy(col~) =>
      match own_ent {
        Some(ent) => out[@ontology.ColRef::new(ent, col)] = true
        None => ()
      }
    @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) => {
      collect_policy_reads_into(ctx, subject_entities, a, own_ent, out)
      collect_policy_reads_into(ctx, subject_entities, b, own_ent, out)
    }
    @ontology.PolicyExpr::Not(inner) =>
      collect_policy_reads_into(ctx, subject_entities, inner, own_ent, out)
  }
}

///|
fn policy_has_cross_row_or_entity_read(
  pe : @ontology.PolicyExpr,
  own_ent : String,
) -> Bool {
  match pe {
    @ontology.PolicyExpr::AllowAll
    | @ontology.PolicyExpr::DenyAll
    | @ontology.PolicyExpr::OnlyToExclude
    | @ontology.PolicyExpr::OnlyBy(..) => false
    @ontology.PolicyExpr::Predicate(e) =>
      @ontology.expr_has_cross_row_or_entity_read(e, own_ent)
    @ontology.PolicyExpr::Has(..)
    | @ontology.PolicyExpr::IsLive(..)
    | @ontology.PolicyExpr::IsLiveEntity(..) => true
    @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) =>
      policy_has_cross_row_or_entity_read(a, own_ent) ||
      policy_has_cross_row_or_entity_read(b, own_ent)
    @ontology.PolicyExpr::Not(inner) =>
      policy_has_cross_row_or_entity_read(inner, own_ent)
  }
}

///|
/// Static 4-condition isolation level derivation (D-04.1):
/// Default is `Serializable`; downgrades to `ReadCommitted` ONLY when ALL 4 conditions hold:
/// 1. Single-entity, single-row immutable PK point write (`is_batch=false`, 0 cascade layers,
///    `MatchBorn` or `MatchConst` or `MatchByColEq(target_col="id")`, reads ONLY own target row
///    across body, extra_filter, param_expr, id_expr, ArgOrder, caller_policy, and activated gates).
/// 2. Zero cross-table IVM / materialized projection involvement on target entity.
/// 3. Zero DEFERRABLE foreign key involvement (neither outgoing nor incoming) on target entity.
/// 4. Zero `Serializable` read overlap (root actions + all reachable cascade layers + caller_policy
///    + all gates) with any written column (`w_cols ∪ fact_init_cols` + `MatchBorn` `"id"`) or its
///    derived push closure `F(w)`.
fn derive_isolation_levels(
  ctx : CompileCtx,
  subject_entities : Array[String],
  interaction_actions : Array[Array[NormDecl]],
  interaction_layers : Array[Array[CompiledLayerPlan]],
  interaction_reachable_rules : Array[Array[NormDecl]],
  closure_map : Map[@ontology.ColRef, Array[@ontology.ColRef]],
  extra_serializable_decls~ : Array[NormDecl] = [],
) -> Array[IsolationLevel] {
  let cross_table_ivm_entities : Map[String, Bool] = Map([])
  for col_ref, def in ctx.derived_defs {
    let host_ent = col_ref.entity
    match def {
      @ontology.DerivedDef::SameRowScalar(..) => ()
      @ontology.DerivedDef::GroupAggregate(source_entity~, ..)
      | @ontology.DerivedDef::Extremum(source_entity~, ..) => {
        cross_table_ivm_entities[host_ent] = true
        cross_table_ivm_entities[source_entity] = true
      }
      @ontology.DerivedDef::KeyedProjection(source_entity~, extra_sources~, ..) => {
        cross_table_ivm_entities[host_ent] = true
        cross_table_ivm_entities[source_entity] = true
        for es in extra_sources {
          cross_table_ivm_entities[es.source_entity] = true
        }
      }
      @ontology.DerivedDef::Lookup(target_entity~, ..) => {
        cross_table_ivm_entities[host_ent] = true
        cross_table_ivm_entities[target_entity] = true
      }
    }
  }

  let fk_entities : Map[String, Bool] = Map([])
  for ent_name in ctx.entity_names {
    let spec = ctx.entities[ent_name]
    for fk in spec.foreign_keys() {
      fk_entities[ent_name] = true
      fk_entities[fk.target_entity] = true
    }
  }

  let gate_read_cols : Map[@ontology.ColRef, Bool] = Map([])
  for g in ctx.all_gates {
    for cr in @ontology.extract_expr_reads(g.predicate()) {
      gate_read_cols[cr] = true
    }
    if expr_uses_target_pk(g.predicate()) {
      gate_read_cols[@ontology.ColRef::new(g.entity(), "id")] = true
    }
    if @ontology.expr_uses_target_version(g.predicate()) {
      gate_read_cols[@ontology.ColRef::new(g.entity(), "_version")] = true
    }
  }

  let num_int = ctx.all_interactions.length()
  let levels : Array[IsolationLevel] = Array::make(
    num_int,
    IsolationLevel::Serializable,
  )

  // Pass 1: evaluate Conditions 1, 2, 3 per interaction.
  for i = 0; i < num_int; i = i + 1 {
    let acts = interaction_actions[i]
    let layers = interaction_layers[i]
    let inter = ctx.all_interactions[i]
    if acts.length() != 1 ||
      layers.length() != 1 ||
      interaction_reachable_rules[i].length() > 0 ||
      inter.reverify_caller_in_tx {
      continue
    }
    let act = acts[0]
    if act.is_batch {
      continue
    }
    let ent = act.target_ent
    // Condition 1: immutable PK point operation reading only own row on single entity.
    let pk_point_match = match act.match_spec {
      @ontology.MatchSpec::MatchBorn(id_expr~) =>
        !@ontology.expr_has_cross_row_or_entity_read(id_expr, ent)
      @ontology.MatchSpec::MatchConst(..) => true
      @ontology.MatchSpec::MatchByColEq(target_col~, extra_filter~, ..) =>
        if target_col != "id" {
          false
        } else {
          match extra_filter {
            None => true
            Some(ef) => !@ontology.expr_has_cross_row_or_entity_read(ef, ent)
          }
        }
      _ => false
    }
    if !pk_point_match {
      continue
    }
    let mut only_own_entity_reads = true
    for rcol in act.effective_r_cols {
      if rcol.entity != ent {
        only_own_entity_reads = false
        break
      }
    }
    if !only_own_entity_reads {
      continue
    }
    // Check body, param_expr, ArgOrder, and caller_policy for any cross-row or cross-entity read.
    if stmt_has_cross_row_read(inter.actions[0].body(), ent) {
      continue
    }
    match act.param_expr {
      Some(pe) =>
        if @ontology.expr_has_cross_row_or_entity_read(pe, ent) {
          continue
        }
      None => ()
    }
    match act.order {
      Some(@ontology.OrderSpec::ArgOrder(expr~)) =>
        if @ontology.expr_has_cross_row_or_entity_read(expr, ent) {
          continue
        }
      _ => ()
    }
    let mut cp_foreign = false
    for cp in collect_all_interaction_caller_policies(inter) {
      if policy_has_cross_row_or_entity_read(cp, ent) {
        cp_foreign = true
        break
      }
      let cp_reads : Map[@ontology.ColRef, Bool] = Map([])
      collect_policy_reads_into(ctx, subject_entities, cp, Some(ent), cp_reads)
      for cr, _ in cp_reads {
        if cr.entity != ent {
          cp_foreign = true
          break
        }
      }
      if cp_foreign {
        break
      }
    }
    if cp_foreign {
      continue
    }
    // Check any layer-end GateDecl activated by this interaction's `to_states`.
    let mut gate_cross = false
    for g in ctx.all_gates {
      if g.entity() == ent {
        let mut activated = false
        for ts in act.to_states {
          if ts == g.entered_state() {
            activated = true
            break
          }
        }
        if activated {
          if @ontology.expr_has_cross_row_or_entity_read(g.predicate(), ent) {
            gate_cross = true
            break
          }
          for cr in @ontology.extract_expr_reads(g.predicate()) {
            if cr.entity != ent {
              gate_cross = true
              break
            }
          }
          if gate_cross {
            break
          }
        }
      }
    }
    if gate_cross {
      continue
    }
    // Condition 2: zero cross-table IVM involvement.
    if cross_table_ivm_entities.contains(ent) {
      continue
    }
    // Check OutcomeSpec::Projected does not read a foreign entity
    let outcome_foreign = match inter.outcome {
      @ontology.OutcomeSpec::Projected(entity~, cols~) => {
        let mut foreign = entity != ent
        if !foreign {
          for pcol in cols {
            if pcol.entity() != ent {
              foreign = true
              break
            }
          }
        }
        foreign
      }
      _ => false
    }
    if outcome_foreign {
      continue
    }
    // Condition 3: zero DEFERRABLE FK involvement.
    if fk_entities.contains(ent) {
      continue
    }
    levels[i] = IsolationLevel::ReadCommitted
  }

  // Pass 2: Condition 4 fixpoint — any column read by a `Serializable` interaction
  // (root actions + all reachable cascade layers + caller_policy) or any `gate` upgrades
  // overlapping `ReadCommitted` writers (covering `w_cols ∪ fact_init_cols ∪ F(w)` + birth `"id"`)
  // to `Serializable`.
  let mut changed = true
  while changed {
    changed = false
    let ser_reads : Map[@ontology.ColRef, Bool] = Map([])
    for cr, _ in gate_read_cols {
      ser_reads[cr] = true
    }
    for ed in extra_serializable_decls {
      for rc in ed.effective_r_cols {
        ser_reads[rc] = true
      }
    }
    for i = 0; i < num_int; i = i + 1 {
      if levels[i] == IsolationLevel::Serializable {
        for act in interaction_actions[i] {
          for rc in act.effective_r_cols {
            ser_reads[rc] = true
          }
        }
        for r in interaction_reachable_rules[i] {
          for rc in r.effective_r_cols {
            ser_reads[rc] = true
          }
        }
        for
          cp in collect_all_interaction_caller_policies(ctx.all_interactions[i]) {
          if interaction_actions[i].length() == 0 {
            collect_policy_reads_into(
              ctx,
              subject_entities,
              cp,
              None,
              ser_reads,
            )
          } else {
            for act in interaction_actions[i] {
              collect_policy_reads_into(
                ctx,
                subject_entities,
                cp,
                Some(act.target_ent),
                ser_reads,
              )
            }
          }
        }
        match ctx.all_interactions[i].outcome {
          @ontology.OutcomeSpec::Projected(entity~, cols~) => {
            ser_reads[@ontology.ColRef::new(entity, "id")] = true
            for pcol in cols {
              ser_reads[@ontology.ColRef::new(pcol.entity(), pcol.col())] = true
            }
          }
          _ => ()
        }
      }
    }
    for i = 0; i < num_int; i = i + 1 {
      if levels[i] == IsolationLevel::ReadCommitted {
        let mut overlaps = false
        fn check_col_and_push(c : @ontology.ColRef) -> Bool {
          if ser_reads.contains(c) {
            return true
          }
          match closure_map.get(c) {
            Some(pushed) =>
              for p in pushed {
                if ser_reads.contains(p) {
                  return true
                }
              }
            None => ()
          }
          false
        }
        for act in interaction_actions[i] {
          for wc in act.w_cols {
            if check_col_and_push(wc) {
              overlaps = true
              break
            }
          }
          if !overlaps {
            for fc in act.fact_init_cols {
              if check_col_and_push(fc) {
                overlaps = true
                break
              }
            }
          }
          if !overlaps &&
            (
              act.w_cols.length() > 0 ||
              act.fact_init_cols.length() > 0 ||
              act.pure_born() ||
              act.key_or_born() ||
              act.deletes_row
            ) {
            if check_col_and_push(
                @ontology.ColRef::new(act.target_ent, "_version"),
              ) {
              overlaps = true
            }
          }
          if !overlaps && act.deletes_row {
            if check_col_and_push(@ontology.ColRef::new(act.target_ent, "id")) {
              overlaps = true
            }
            if !overlaps {
              match ctx.entities.get(act.target_ent) {
                Some(ent_spec) =>
                  for cdecl in ent_spec.columns() {
                    match cdecl.role {
                      @ontology.ColumnRoleKind::Derived => ()
                      _ => {
                        let dcr = @ontology.ColRef::new(
                          act.target_ent,
                          cdecl.name,
                        )
                        if check_col_and_push(dcr) {
                          overlaps = true
                          break
                        }
                      }
                    }
                  }
                None => ()
              }
            }
          }
          if !overlaps && (act.pure_born() || act.key_or_born()) {
            if check_col_and_push(@ontology.ColRef::new(act.target_ent, "id")) {
              overlaps = true
            }
            if !overlaps {
              match ctx.entities.get(act.target_ent) {
                Some(ent_spec) =>
                  for cdecl in ent_spec.columns() {
                    if cdecl.nullable {
                      match cdecl.role {
                        @ontology.ColumnRoleKind::Derived => ()
                        _ => {
                          let ncr = @ontology.ColRef::new(
                            act.target_ent,
                            cdecl.name,
                          )
                          if check_col_and_push(ncr) {
                            overlaps = true
                            break
                          }
                        }
                      }
                    }
                  }
                None => ()
              }
            }
          }
          if overlaps {
            break
          }
        }
        if overlaps {
          levels[i] = IsolationLevel::Serializable
          changed = true
        }
      }
    }
  }

  levels
}

///|
fn stmt_has_cross_row_read(
  stmt : @ontology.TransitionStmt,
  own_ent : String,
) -> Bool {
  match stmt {
    @ontology.TransitionStmt::Skip
    | @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::Delete(_) => false
    @ontology.TransitionStmt::Patch(patches) => {
      for p in patches {
        match p.kind() {
          @ontology.FieldPatchKind::Set(expr~, ..) =>
            if @ontology.expr_has_cross_row_or_entity_read(expr, own_ent) {
              return true
            }
          @ontology.FieldPatchKind::AddDelta(delta~) =>
            if @ontology.expr_has_cross_row_or_entity_read(delta, own_ent) {
              return true
            }
          @ontology.FieldPatchKind::SetState(..) => ()
        }
      }
      false
    }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) =>
      @ontology.expr_has_cross_row_or_entity_read(cond, own_ent) ||
      stmt_has_cross_row_read(then_branch, own_ent) ||
      stmt_has_cross_row_read(else_branch, own_ent)
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) =>
      stmt_has_cross_row_read(on_born, own_ent) ||
      stmt_has_cross_row_read(on_existing, own_ent)
  }
}

///|
/// Automatically synthesizes and deduplicates composite secondary indexes from
/// IVM definitions, foreign keys, match predicates, explicit vector indexes,
/// compiled read queries (strictly respecting Mode A vs Mode B `#12`), and internal `_Change_`.
fn synthesize_indexes(
  ctx : CompileCtx,
  all_decls : Array[NormDecl],
  compiled_queries : Array[CompiledQueryPlan],
  all_outboxes : Array[@ontology.OutboxDecl],
  all_timers : Array[@ontology.TimerDecl],
  all_external_processes : Array[@ontology.ExternalProcessDecl],
) -> Array[CompiledIndexSpec] {
  let out : Array[CompiledIndexSpec] = []
  let seen : Map[String, Bool] = Map([])

  fn add_idx(spec : CompiledIndexSpec) -> Unit {
    let key = StringBuilder()
    key.write_string(spec.entity)
    key.write_string("|")
    key.write_string(if spec.unique { "U|" } else { "I|" })
    for c in spec.cols {
      key.write_string(c.0)
      key.write_string(
        match c.1 {
          @ontology.SortDir::AscNullsFirst => ":A,"
          @ontology.SortDir::DescNullsLast => ":D,"
        },
      )
    }
    match spec.vector_metric {
      Some(@ontology.VectorMetric::Cosine) => key.write_string("|V:cos")
      Some(@ontology.VectorMetric::L2) => key.write_string("|V:l2")
      None => ()
    }
    match spec.partial_where {
      Some(pw) => key.write_string("|W:\{pw}")
      None => ()
    }
    let k = key.to_string()
    if !seen.contains(k) {
      seen[k] = true
      out.push(spec)
    }
  }

  // 1. Foreign key child indexes
  for ent_name in ctx.entity_names {
    let spec = ctx.entities[ent_name]
    for fk in spec.foreign_keys() {
      add_idx({
        name: "idx_\{ent_name}_fk_\{fk.child_fk_col}",
        entity: ent_name,
        cols: ReadOnlyArray::from_array([
          (fk.child_fk_col, @ontology.SortDir::AscNullsFirst),
          ("id", @ontology.SortDir::AscNullsFirst),
        ]),
        unique: false,
        partial_where: None,
        vector_metric: None,
        reason: "foreign_key:\{fk.name}",
      })
    }
  }

  // 2. Derived IVM indexes (GroupAggregate, Extremum with explicit NULLS ordering, Lookup)
  for col_ref, def in ctx.derived_defs {
    match def {
      @ontology.DerivedDef::GroupAggregate(source_entity~, group_by_fks~, ..) => {
        let cols : Array[(String, @ontology.SortDir)] = []
        for fk in group_by_fks {
          cols.push((fk.child_fk_col, @ontology.SortDir::AscNullsFirst))
        }
        cols.push(("id", @ontology.SortDir::AscNullsFirst))
        add_idx({
          name: "idx_\{source_entity}_grp_\{col_ref.entity}_\{col_ref.col}",
          entity: source_entity,
          cols: ReadOnlyArray::from_array(cols),
          unique: false,
          partial_where: None,
          vector_metric: None,
          reason: "ivm_group_aggregate:\{col_ref.entity}.\{col_ref.col}",
        })
        if group_by_fks.length() > 1 ||
          (group_by_fks.length() == 1 && group_by_fks[0].parent_ref_col != "id") {
          let hcols : Array[(String, @ontology.SortDir)] = []
          for fk in group_by_fks {
            hcols.push((fk.parent_ref_col, @ontology.SortDir::AscNullsFirst))
          }
          hcols.push(("id", @ontology.SortDir::AscNullsFirst))
          add_idx({
            name: "idx_\{col_ref.entity}_hgrp_\{col_ref.col}",
            entity: col_ref.entity,
            cols: ReadOnlyArray::from_array(hcols),
            unique: false,
            partial_where: None,
            vector_metric: None,
            reason: "ivm_group_aggregate_host:\{col_ref.entity}.\{col_ref.col}",
          })
        }
      }
      @ontology.DerivedDef::Extremum(
        source_entity~,
        group_by_fks~,
        kind~,
        order_col~,
        ..
      ) => {
        let cols : Array[(String, @ontology.SortDir)] = []
        for fk in group_by_fks {
          cols.push((fk.child_fk_col, @ontology.SortDir::AscNullsFirst))
        }
        let dir = match kind {
          @ontology.ExtremumKind::Latest => @ontology.SortDir::DescNullsLast
          @ontology.ExtremumKind::Earliest => @ontology.SortDir::AscNullsFirst
        }
        cols.push((order_col, dir))
        cols.push(("id", @ontology.SortDir::AscNullsFirst))
        add_idx({
          name: "idx_\{source_entity}_ext_\{col_ref.entity}_\{col_ref.col}",
          entity: source_entity,
          cols: ReadOnlyArray::from_array(cols),
          unique: false,
          partial_where: None,
          vector_metric: None,
          reason: "ivm_extremum:\{col_ref.entity}.\{col_ref.col}",
        })
        if group_by_fks.length() > 1 ||
          (group_by_fks.length() == 1 && group_by_fks[0].parent_ref_col != "id") {
          let hcols : Array[(String, @ontology.SortDir)] = []
          for fk in group_by_fks {
            hcols.push((fk.parent_ref_col, @ontology.SortDir::AscNullsFirst))
          }
          hcols.push(("id", @ontology.SortDir::AscNullsFirst))
          add_idx({
            name: "idx_\{col_ref.entity}_hext_\{col_ref.col}",
            entity: col_ref.entity,
            cols: ReadOnlyArray::from_array(hcols),
            unique: false,
            partial_where: None,
            vector_metric: None,
            reason: "ivm_extremum_host:\{col_ref.entity}.\{col_ref.col}",
          })
        }
      }
      @ontology.DerivedDef::Lookup(pointer_fk~, ..) =>
        add_idx({
          name: "idx_\{col_ref.entity}_lkp_\{pointer_fk.child_fk_col}",
          entity: col_ref.entity,
          cols: ReadOnlyArray::from_array([
            (pointer_fk.child_fk_col, @ontology.SortDir::AscNullsFirst),
            ("id", @ontology.SortDir::AscNullsFirst),
          ]),
          unique: false,
          partial_where: None,
          vector_metric: None,
          reason: "ivm_lookup:\{col_ref.entity}.\{col_ref.col}",
        })
      @ontology.DerivedDef::KeyedProjection(
        source_entity~,
        key_cols~,
        extra_sources~,
        ..
      ) => {
        let cols : Array[(String, @ontology.SortDir)] = []
        for k in key_cols {
          cols.push((k, @ontology.SortDir::AscNullsFirst))
        }
        cols.push(("id", @ontology.SortDir::AscNullsFirst))
        add_idx({
          name: "idx_\{source_entity}_kp_\{col_ref.entity}_\{col_ref.col}",
          entity: source_entity,
          cols: ReadOnlyArray::from_array(cols),
          unique: false,
          partial_where: None,
          vector_metric: None,
          reason: "ivm_keyed_projection:\{col_ref.entity}.\{col_ref.col}",
        })
        for es_idx = 0; es_idx < extra_sources.length(); es_idx = es_idx + 1 {
          let es = extra_sources[es_idx]
          let ecols : Array[(String, @ontology.SortDir)] = []
          for k in es.key_cols {
            ecols.push((k, @ontology.SortDir::AscNullsFirst))
          }
          ecols.push(("id", @ontology.SortDir::AscNullsFirst))
          add_idx({
            name: "idx_\{es.source_entity}_kp\{es_idx}_\{col_ref.entity}_\{col_ref.col}",
            entity: es.source_entity,
            cols: ReadOnlyArray::from_array(ecols),
            unique: false,
            partial_where: None,
            vector_metric: None,
            reason: "ivm_keyed_projection:\{col_ref.entity}.\{col_ref.col}",
          })
        }
      }
      @ontology.DerivedDef::SameRowScalar(..) => ()
    }
  }

  // 3. MatchByColEq target indexes
  for d in all_decls {
    match d.match_spec {
      @ontology.MatchSpec::MatchByColEq(target_col~, ..) =>
        if target_col != "id" {
          add_idx({
            name: "idx_\{d.target_ent}_match_\{target_col}",
            entity: d.target_ent,
            cols: ReadOnlyArray::from_array([
              (target_col, @ontology.SortDir::AscNullsFirst),
              ("id", @ontology.SortDir::AscNullsFirst),
            ]),
            unique: false,
            partial_where: None,
            vector_metric: None,
            reason: "match_predicate:\{d.name}",
          })
        }
      _ => ()
    }
  }

  // 4. Explicit entity-declared VectorIndexDecls (global or per-partition partial HNSW)
  for ent_name in ctx.entity_names {
    let ent = ctx.entities[ent_name]
    for vi in ent.vector_indexes() {
      let pwhere = match vi.partition_pred {
        Some((pcol, plit)) => Some(format_partition_where(pcol, plit))
        None => None
      }
      add_idx({
        name: vi.name,
        entity: ent_name,
        cols: ReadOnlyArray::from_array([
          (vi.vector_col, @ontology.SortDir::AscNullsFirst),
        ]),
        unique: false,
        partial_where: pwhere,
        vector_metric: Some(vi.metric),
        reason: "declared_vector_index:\{ent_name}.\{vi.vector_col}",
      })
    }
  }

  // 5. Query composite B-Tree indexes & Mode B-only HNSW indexes (`codex-review-r4 #12`)
  let cq_map : Map[String, CompiledQueryPlan] = Map([])
  for cq in compiled_queries {
    cq_map[cq.name] = cq
  }
  for q in ctx.all_queries {
    let cq_opt = cq_map.get(q.name)
    // Extract per-disjunctive-branch equality filter & policy columns (including `PolicyMode::OnlyBy`
    // and separate branches for `OR` / multiple disjunctive policies, `DEF-C31-02`).
    let pol_branches = match cq_opt {
      Some(cq) =>
        collect_eq_branches_from_policies(cq.applicable_policies, q.entity)
      None => [[]]
    }
    let flt_branches = match q.filter {
      Some(qf) => collect_eq_branches_from_expr(qf.expr(), q.entity)
      None => [[]]
    }
    let eq_branches = combine_conjunctive_eq_branches(
      pol_branches, flt_branches,
    )

    // Join target reference column indexes (if not PK `"id"`)
    for hop in q.joins {
      if hop.target_ref_col != "id" {
        add_idx({
          name: "idx_\{hop.target_entity}_jref_\{hop.target_ref_col}",
          entity: hop.target_entity,
          cols: ReadOnlyArray::from_array([
            (hop.target_ref_col, @ontology.SortDir::AscNullsFirst),
            ("id", @ontology.SortDir::AscNullsFirst),
          ]),
          unique: false,
          partial_where: None,
          vector_metric: None,
          reason: "query_join_ref:\{q.name}",
        })
      }
    }

    // Query ORDER BY / GROUP BY / Filter composite B-Tree indexes (one per disjunctive branch!)
    if q.order_by.length() > 0 {
      for b_idx = 0; b_idx < eq_branches.length(); b_idx = b_idx + 1 {
        let eq_cols = eq_branches[b_idx]
        let cols : Array[(String, @ontology.SortDir)] = []
        let used : Map[String, Bool] = Map([])
        for ec in eq_cols {
          if !used.contains(ec) {
            used[ec] = true
            cols.push((ec, @ontology.SortDir::AscNullsFirst))
          }
        }
        for ob in q.order_by {
          if ob.0 != "id" && !used.contains(ob.0) {
            used[ob.0] = true
            cols.push(ob)
          }
        }
        cols.push(("id", @ontology.SortDir::AscNullsFirst))
        let suf = if b_idx == 0 { "" } else { "_b\{b_idx}" }
        add_idx({
          name: "idx_\{q.entity}_qry_\{q.name}\{suf}",
          entity: q.entity,
          cols: ReadOnlyArray::from_array(cols),
          unique: false,
          partial_where: None,
          vector_metric: None,
          reason: "query_cursor:\{q.name}",
        })
      }
    } else if q.group_by.length() > 0 {
      for b_idx = 0; b_idx < eq_branches.length(); b_idx = b_idx + 1 {
        let eq_cols = eq_branches[b_idx]
        let cols : Array[(String, @ontology.SortDir)] = []
        let used : Map[String, Bool] = Map([])
        for ec in eq_cols {
          if !used.contains(ec) {
            used[ec] = true
            cols.push((ec, @ontology.SortDir::AscNullsFirst))
          }
        }
        for gc in q.group_by {
          if gc != "id" && !used.contains(gc) {
            used[gc] = true
            cols.push((gc, @ontology.SortDir::AscNullsFirst))
          }
        }
        cols.push(("id", @ontology.SortDir::AscNullsFirst))
        let suf = if b_idx == 0 { "" } else { "_b\{b_idx}" }
        add_idx({
          name: "idx_\{q.entity}_grp_\{q.name}\{suf}",
          entity: q.entity,
          cols: ReadOnlyArray::from_array(cols),
          unique: false,
          partial_where: None,
          vector_metric: None,
          reason: "query_group_by:\{q.name}",
        })
      }
    } else {
      for b_idx = 0; b_idx < eq_branches.length(); b_idx = b_idx + 1 {
        let eq_cols = eq_branches[b_idx]
        if eq_cols.length() > 0 {
          let cols : Array[(String, @ontology.SortDir)] = []
          for ec in eq_cols {
            cols.push((ec, @ontology.SortDir::AscNullsFirst))
          }
          cols.push(("id", @ontology.SortDir::AscNullsFirst))
          let suf = if b_idx == 0 { "" } else { "_b\{b_idx}" }
          add_idx({
            name: "idx_\{q.entity}_flt_\{q.name}\{suf}",
            entity: q.entity,
            cols: ReadOnlyArray::from_array(cols),
            unique: false,
            partial_where: None,
            vector_metric: None,
            reason: "query_filter_policy:\{q.name}",
          })
        }
      }
    }

    // Nearest index synthesis: STRICTLY Mode B only (NEVER synthesize global HNSW for Mode A!)
    match (q.nearest, cq_opt) {
      (Some(ns), Some(cq)) =>
        match cq.nearest_mode {
          Some(NearestExecutionMode::HnswApprox(index_name~, partition_where~)) =>
            add_idx({
              name: index_name,
              entity: q.entity,
              cols: ReadOnlyArray::from_array([
                (ns.vector_col, @ontology.SortDir::AscNullsFirst),
              ]),
              unique: false,
              partial_where: partition_where,
              vector_metric: Some(ns.metric),
              reason: "query_nearest_mode_b:\{q.name}",
            })
          Some(NearestExecutionMode::AuthorizedExact) =>
            // Synthesize per-disjunctive-branch policy/filter B-Tree indexes for Mode A
            // `WITH "auth_rows" AS MATERIALIZED (...)` (`DEF-C31-02`).
            for b_idx = 0; b_idx < eq_branches.length(); b_idx = b_idx + 1 {
              let eq_cols = eq_branches[b_idx]
              let pcols : Array[(String, @ontology.SortDir)] = []
              let pused : Map[String, Bool] = Map([])
              for ec in eq_cols {
                if !pused.contains(ec) {
                  pused[ec] = true
                  pcols.push((ec, @ontology.SortDir::AscNullsFirst))
                }
              }
              match ns.partition_literal {
                Some((pc, _)) =>
                  if !pused.contains(pc) {
                    pused[pc] = true
                    pcols.push((pc, @ontology.SortDir::AscNullsFirst))
                  }
                None => ()
              }
              if pcols.length() > 0 {
                pcols.push(("id", @ontology.SortDir::AscNullsFirst))
                let suf = if b_idx == 0 { "" } else { "_b\{b_idx}" }
                add_idx({
                  name: "idx_\{q.entity}_auth_\{q.name}\{suf}",
                  entity: q.entity,
                  cols: ReadOnlyArray::from_array(pcols),
                  unique: false,
                  partial_where: None,
                  vector_metric: None,
                  reason: "query_nearest_mode_a_policy_btree:\{q.name}",
                })
              }
            }
          None => ()
        }
      _ => ()
    }
  }

  // 5. Internal `_Change_` composite index (+ subject_id index if Personal columns exist)
  add_idx({
    name: "idx__Change__tx_layer_entity_row",
    entity: "_Change_",
    cols: ReadOnlyArray::from_array([
      ("tx_id", @ontology.SortDir::AscNullsFirst),
      ("layer", @ontology.SortDir::AscNullsFirst),
      ("entity", @ontology.SortDir::AscNullsFirst),
      ("row_id", @ontology.SortDir::AscNullsFirst),
    ]),
    unique: false,
    partial_where: None,
    vector_metric: None,
    reason: "internal_change_audit",
  })
  let mut has_personal = false
  for _, col in ctx.columns {
    match col.sensitivity {
      @ontology.FieldSensitivity::Personal(..)
      | @ontology.FieldSensitivity::SecretPersonal(..) => {
        has_personal = true
        break
      }
      @ontology.FieldSensitivity::Public | @ontology.FieldSensitivity::Secret =>
        ()
    }
  }
  if has_personal {
    add_idx({
      name: "idx__Change__subject_id",
      entity: "_Change_",
      cols: ReadOnlyArray::from_array([
        ("subject_id", @ontology.SortDir::AscNullsFirst),
      ]),
      unique: false,
      partial_where: None,
      vector_metric: None,
      reason: "internal_change_subject_erasure",
    })
    add_idx({
      name: "idx__Change__entity_row",
      entity: "_Change_",
      cols: ReadOnlyArray::from_array([
        ("entity", @ontology.SortDir::AscNullsFirst),
        ("row_id", @ontology.SortDir::AscNullsFirst),
      ]),
      unique: false,
      partial_where: None,
      vector_metric: None,
      reason: "internal_change_entity_row_erasure",
    })
    // Synthesize B-Tree indexes along every `Personal(subject_entity, subject_path)` FK hop
    // so 5,000-row `Engine::erase_subject` executes with 0 Seq Scan (`D-09.3`).
    for ent_name in ctx.entity_names {
      let spec = ctx.entities[ent_name]
      for c in spec.columns() {
        match c.sensitivity {
          @ontology.FieldSensitivity::Personal(subject_entity~, subject_path~)
          | @ontology.FieldSensitivity::SecretPersonal(
            subject_entity~,
            subject_path~,
          ) => {
            let mut cur_ent = ent_name
            for hop_col in subject_path {
              if cur_ent == subject_entity && hop_col == "id" {
                break
              }
              if hop_col != "id" {
                add_idx({
                  name: "idx_\{cur_ent}_subj_\{hop_col}",
                  entity: cur_ent,
                  cols: ReadOnlyArray::from_array([
                    (hop_col, @ontology.SortDir::AscNullsFirst),
                    ("id", @ontology.SortDir::AscNullsFirst),
                  ]),
                  unique: false,
                  partial_where: None,
                  vector_metric: None,
                  reason: "personal_subject_erasure_path:\{ent_name}.\{c.name}",
                })
              }
              match resolve_fk_target_entity(ctx, cur_ent, hop_col) {
                Some((next_ent, _)) => cur_ent = next_ent
                None => break
              }
            }
          }
          @ontology.FieldSensitivity::Public
          | @ontology.FieldSensitivity::Secret => ()
        }
      }
    }
  }

  // Permanent `"_Idempotency_"` indexes for `O3` replay & `D-09.3` subject erasure
  add_idx({
    name: "idx__Idempotency__subject_id",
    entity: "_Idempotency_",
    cols: ReadOnlyArray::from_array([
      ("subject_id", @ontology.SortDir::AscNullsFirst),
    ]),
    unique: false,
    partial_where: Some("\"subject_id\" IS NOT NULL"),
    vector_metric: None,
    reason: "internal_idempotency_subject_erasure",
  })
  add_idx({
    name: "idx__Idempotency__caller_id",
    entity: "_Idempotency_",
    cols: ReadOnlyArray::from_array([
      ("caller_id", @ontology.SortDir::AscNullsFirst),
    ]),
    unique: false,
    partial_where: None,
    vector_metric: None,
    reason: "internal_idempotency_caller_erasure",
  })

  // 6. Transactional `"_Outbox_"` partial indexes (pending claim, lease reclaim, dedup, subject erasure)
  if all_outboxes.length() > 0 {
    add_idx({
      name: "idx__Outbox__pending_claim",
      entity: "_Outbox_",
      cols: ReadOnlyArray::from_array([
        ("topic", @ontology.SortDir::AscNullsFirst),
        ("next_attempt_at_ms", @ontology.SortDir::AscNullsFirst),
        ("id", @ontology.SortDir::AscNullsFirst),
      ]),
      unique: false,
      partial_where: Some("\"status\" = 'pending'"),
      vector_metric: None,
      reason: "internal_outbox_pending_claim",
    })
    add_idx({
      name: "idx__Outbox__processing_lease",
      entity: "_Outbox_",
      cols: ReadOnlyArray::from_array([
        ("lease_until_ms", @ontology.SortDir::AscNullsFirst),
        ("id", @ontology.SortDir::AscNullsFirst),
      ]),
      unique: false,
      partial_where: Some("\"status\" = 'processing'"),
      vector_metric: None,
      reason: "internal_outbox_lease_reclaim",
    })
    add_idx({
      name: "idx__Outbox__topic_dedup",
      entity: "_Outbox_",
      cols: ReadOnlyArray::from_array([
        ("topic", @ontology.SortDir::AscNullsFirst),
        ("dedup_key", @ontology.SortDir::AscNullsFirst),
      ]),
      unique: true,
      partial_where: Some("\"dedup_key\" IS NOT NULL"),
      vector_metric: None,
      reason: "internal_outbox_dedup_key",
    })
    let mut has_ob_subject = has_personal
    for ob in all_outboxes {
      if ob.subject_id_col is Some(_) {
        has_ob_subject = true
        break
      }
    }
    if has_ob_subject {
      add_idx({
        name: "idx__Outbox__subject_id",
        entity: "_Outbox_",
        cols: ReadOnlyArray::from_array([
          ("subject_id", @ontology.SortDir::AscNullsFirst),
        ]),
        unique: false,
        partial_where: Some("\"subject_id\" IS NOT NULL"),
        vector_metric: None,
        reason: "internal_outbox_subject_erasure",
      })
      add_idx({
        name: "idx__Outbox__src_entity_row",
        entity: "_Outbox_",
        cols: ReadOnlyArray::from_array([
          ("source_entity", @ontology.SortDir::AscNullsFirst),
          ("source_row_id", @ontology.SortDir::AscNullsFirst),
        ]),
        unique: false,
        partial_where: None,
        vector_metric: None,
        reason: "internal_outbox_entity_row_erasure",
      })
    }
  }

  // 7. Host entity partial composite indexes for column-fenced timers (`0 Seq Scan` due & causal-root scans)
  for tm in all_timers {
    let q_due = StringBuilder()
    q_due.write_char('"')
    for ch in tm.due_at_col {
      if ch == '"' {
        q_due.write_string("\"\"")
      } else {
        q_due.write_char(ch)
      }
    }
    q_due.write_char('"')
    let due_ident = q_due.to_string()
    add_idx({
      name: "idx_\{tm.host_entity}_timer_\{tm.name}_due",
      entity: tm.host_entity,
      cols: ReadOnlyArray::from_array([
        (tm.due_at_col, @ontology.SortDir::AscNullsFirst),
        ("id", @ontology.SortDir::AscNullsFirst),
      ]),
      unique: false,
      partial_where: Some("\{due_ident} IS NOT NULL"),
      vector_metric: None,
      reason: "timer_due_scan:\{tm.name}",
    })
    match tm.causal_root_col {
      Some(rcol) =>
        if rcol != "id" {
          let q_rc = StringBuilder()
          q_rc.write_char('"')
          for ch in rcol {
            if ch == '"' {
              q_rc.write_string("\"\"")
            } else {
              q_rc.write_char(ch)
            }
          }
          q_rc.write_char('"')
          let rc_ident = q_rc.to_string()
          add_idx({
            name: "idx_\{tm.host_entity}_timer_\{tm.name}_root_due",
            entity: tm.host_entity,
            cols: ReadOnlyArray::from_array([
              (rcol, @ontology.SortDir::AscNullsFirst),
              (tm.due_at_col, @ontology.SortDir::AscNullsFirst),
              ("id", @ontology.SortDir::AscNullsFirst),
            ]),
            unique: false,
            partial_where: Some(
              "\{due_ident} IS NOT NULL AND \{rc_ident} IS NOT NULL",
            ),
            vector_metric: None,
            reason: "timer_causal_root_due_scan:\{tm.name}",
          })
        }
      None => ()
    }
  }

  // 8. Permanent `"_ExternalReceipt_"` composite & partial indexes (`D-08.2` 5-tuple arbitration & `D-09.3` erasure)
  add_idx({
    name: "idx__ExternalReceipt__root_status_recv",
    entity: "_ExternalReceipt_",
    cols: ReadOnlyArray::from_array([
      ("causal_root_key", @ontology.SortDir::AscNullsFirst),
      ("status", @ontology.SortDir::AscNullsFirst),
      ("received_at_ms", @ontology.SortDir::AscNullsFirst),
      ("receipt_seq", @ontology.SortDir::AscNullsFirst),
    ]),
    unique: false,
    partial_where: None,
    vector_metric: None,
    reason: "internal_external_receipt_causal_order",
  })
  add_idx({
    name: "idx__ExternalReceipt__provider_dedup",
    entity: "_ExternalReceipt_",
    cols: ReadOnlyArray::from_array([
      ("port_name", @ontology.SortDir::AscNullsFirst),
      ("provider_receipt_id", @ontology.SortDir::AscNullsFirst),
    ]),
    unique: true,
    partial_where: Some("\"provider_receipt_id\" IS NOT NULL"),
    vector_metric: None,
    reason: "internal_external_receipt_provider_dedup",
  })
  add_idx({
    name: "idx__ExternalReceipt__subject_id",
    entity: "_ExternalReceipt_",
    cols: ReadOnlyArray::from_array([
      ("subject_entity", @ontology.SortDir::AscNullsFirst),
      ("subject_id", @ontology.SortDir::AscNullsFirst),
    ]),
    unique: false,
    partial_where: Some("\"subject_id\" IS NOT NULL"),
    vector_metric: None,
    reason: "internal_external_receipt_subject_erasure",
  })

  // 9. Fenced `"_ExternalProcessAttempt_"` partial & lookup indexes (`D-08.3`, `R-06`, `0 Seq Scan`)
  if all_external_processes.length() > 0 {
    add_idx({
      name: "idx__ExternalProcessAttempt__pending_claim",
      entity: "_ExternalProcessAttempt_",
      cols: ReadOnlyArray::from_array([
        ("process_name", @ontology.SortDir::AscNullsFirst),
        ("next_attempt_at_ms", @ontology.SortDir::AscNullsFirst),
        ("id", @ontology.SortDir::AscNullsFirst),
      ]),
      unique: false,
      partial_where: Some("\"status\" = 'pending'"),
      vector_metric: None,
      reason: "internal_ep_pending_claim",
    })
    add_idx({
      name: "idx__ExternalProcessAttempt__processing_lease",
      entity: "_ExternalProcessAttempt_",
      cols: ReadOnlyArray::from_array([
        ("lease_until_ms", @ontology.SortDir::AscNullsFirst),
        ("id", @ontology.SortDir::AscNullsFirst),
      ]),
      unique: false,
      partial_where: Some("\"status\" = 'processing'"),
      vector_metric: None,
      reason: "internal_ep_processing_lease",
    })
    add_idx({
      name: "idx__ExternalProcessAttempt__claim_token",
      entity: "_ExternalProcessAttempt_",
      cols: ReadOnlyArray::from_array([
        ("claim_lease_token", @ontology.SortDir::AscNullsFirst),
        ("id", @ontology.SortDir::AscNullsFirst),
      ]),
      unique: false,
      partial_where: Some("\"claim_lease_token\" IS NOT NULL"),
      vector_metric: None,
      reason: "internal_ep_fault_domain_a_claim_reconcile",
    })
    add_idx({
      name: "idx__ExternalProcessAttempt__host_fence",
      entity: "_ExternalProcessAttempt_",
      cols: ReadOnlyArray::from_array([
        ("process_name", @ontology.SortDir::AscNullsFirst),
        ("host_entity", @ontology.SortDir::AscNullsFirst),
        ("host_id", @ontology.SortDir::AscNullsFirst),
        ("attempt_fence", @ontology.SortDir::AscNullsFirst),
      ]),
      unique: false,
      partial_where: None,
      vector_metric: None,
      reason: "internal_ep_host_fence_settlement",
    })
    add_idx({
      name: "idx__ExternalProcessAttempt__subject_id",
      entity: "_ExternalProcessAttempt_",
      cols: ReadOnlyArray::from_array([
        ("subject_id", @ontology.SortDir::AscNullsFirst),
      ]),
      unique: false,
      partial_where: Some("\"subject_id\" IS NOT NULL"),
      vector_metric: None,
      reason: "internal_ep_subject_erasure",
    })
    add_idx({
      name: "idx__ExternalProcessAttempt__host_entity_id",
      entity: "_ExternalProcessAttempt_",
      cols: ReadOnlyArray::from_array([
        ("host_entity", @ontology.SortDir::AscNullsFirst),
        ("host_id", @ontology.SortDir::AscNullsFirst),
      ]),
      unique: false,
      partial_where: if has_personal {
        None
      } else {
        Some(
          "\"status\" IN ('pending', 'processing', 'awaiting_reconciliation')",
        )
      },
      vector_metric: None,
      reason: if has_personal {
        "internal_ep_host_entity_row_erasure"
      } else {
        "internal_ep_host_entity_active_termination"
      },
    })
  }

  out
}
