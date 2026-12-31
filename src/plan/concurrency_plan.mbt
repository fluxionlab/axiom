///|
/// Step-2 Concurrency & Isolation Planner (`D-06`, `D-07`, `D-08`, `D-11`, `N-04`):
/// - Complete column-level `WW ∪ RW ∪ WR` undirected conflict graph & connected conflict groups;
/// - Mechanical `_Gate_Erasure_` table-lock isolation verifier (`D-06.2`);
/// - Complete hook (`Outbox`/`Timer`/`ExternalProcess`) & activated `GateDecl` read attribution (`D-06.3`);
/// - Refined `Lookup` write-graph edge directionality (`D-06.5`);
/// - Group-level single-anchor tree & anchor-ownership skeleton, two-level `NoGate | Shared | Exclusive`
///   group gates, unified `G_tbl`-ordered exclusive `PreLockSet(I)`, and `N-04` child-order guard (`D-07`);
/// - Two-layer Fail-Closed D.1–D.7 whitelist + Layer-2 fixed-point $G_{\text{SDG}}(C_k)$ dangerous
///   cycle filter covering 2-cycle Write Skew, 3-cycle `G-SIb`, and self-`rw` multi-instance cycles (`D-08`).

///|
/// Computes the complete set of physically deletable entities across the compiled plan (`D-08.4`):
/// an entity is deletable iff either an explicit reachable/declared `TransitionStmt::Delete` targets it
/// OR it is a `KeyedProjection` host (subject to implicit `IvmKeyedProjectionDeleteZero`).
fn compute_deletable_entities(
  ctx : CompileCtx,
  all_norm_decls : Array[NormDecl],
) -> Map[String, Bool] {
  let deletable : Map[String, Bool] = Map([])
  for d in all_norm_decls {
    if d.deletes_row {
      deletable[d.target_ent] = true
    }
  }
  for col_ref, def in ctx.derived_defs {
    match def {
      @ontology.DerivedDef::KeyedProjection(..) =>
        deletable[col_ref.entity] = true
      _ => ()
    }
  }
  deletable
}

///|
/// Returns true iff `child_ent` declares a physical `ForeignKeyConstraint` on
/// `(child_fk_col -> target_entity.parent_ref_col)`.
fn entity_has_physical_fk(
  ctx : CompileCtx,
  child_ent : String,
  child_fk_col : String,
  target_entity : String,
  parent_ref_col : String,
) -> Bool {
  match ctx.entities.get(child_ent) {
    Some(spec) => {
      for fk in spec.foreign_keys() {
        if fk.child_fk_col == child_fk_col &&
          fk.target_entity == target_entity &&
          fk.parent_ref_col == parent_ref_col {
          return true
        }
      }
      false
    }
    None => false
  }
}

///|
/// Returns true iff `ent` is a `KeyedProjection` host entity.
fn entity_is_kp_host(ctx : CompileCtx, ent : String) -> Bool {
  for col_ref, def in ctx.derived_defs {
    if col_ref.entity == ent {
      match def {
        @ontology.DerivedDef::KeyedProjection(..) => return true
        _ => ()
      }
    }
  }
  false
}

///|
/// Populates `ctx.lookup_forward_active` and `ctx.lookup_reverse_active` (`D-06.5`):
/// - Forward edge `host -> target` is active ONLY when a writer/birther touches `pointer_fk`
///   on `host` (or `host` is a `KeyedProjection` host).
/// - Reverse edge `target -> host` is active ONLY when:
///   (1) `target_col` or `parent_ref_col` is mutable after birth (directly or via derived push), OR
///   (2) `target_entity` is physically deletable (explicit `Delete` or `KeyedProjection` host), OR
///   (3) `target_entity` can be born AND `host` has NO physical `ForeignKeyConstraint` preventing
///       pre-existing host rows from pointing to an unborn target row (`m02_s22` backfill path).
fn populate_lookup_edge_activity(
  ctx : CompileCtx,
  all_norm_decls : Array[NormDecl],
  closure_map : Map[@ontology.ColRef, Array[@ontology.ColRef]],
) -> Unit {
  let deletable = compute_deletable_entities(ctx, all_norm_decls)

  // Track which entities have any birth declaration and which columns can ever change after birth
  // (including derived columns pushed by any declaration's write/birth/delete).
  let entity_has_birth : Map[String, Bool] = Map([])
  let post_birth_changed_cols : Map[@ontology.ColRef, Bool] = Map([])
  for mc, _ in ctx.mutable_cols {
    post_birth_changed_cols[mc] = true
    for pushed in closure_map.get(mc).unwrap_or([]) {
      post_birth_changed_cols[pushed] = true
    }
  }
  for d in all_norm_decls {
    if d.pure_born() || d.key_or_born() {
      entity_has_birth[d.target_ent] = true
      // Birth of a source entity changes downstream GroupAggregate/Extremum/KeyedProjection cols!
      for col_ref, def in ctx.derived_defs {
        let mut src_hit = false
        match def {
          @ontology.DerivedDef::GroupAggregate(source_entity~, ..)
          | @ontology.DerivedDef::Extremum(source_entity~, ..) =>
            if source_entity == d.target_ent {
              src_hit = true
            }
          @ontology.DerivedDef::KeyedProjection(
            source_entity~,
            extra_sources~,
            ..
          ) =>
            if source_entity == d.target_ent {
              src_hit = true
            } else {
              for es in extra_sources {
                if es.source_entity == d.target_ent {
                  src_hit = true
                  break
                }
              }
            }
          _ => ()
        }
        if src_hit {
          post_birth_changed_cols[col_ref] = true
          for pushed in closure_map.get(col_ref).unwrap_or([]) {
            post_birth_changed_cols[pushed] = true
          }
        }
      }
    }
    if d.deletes_row {
      match ctx.entities.get(d.target_ent) {
        Some(spec) =>
          for c in spec.columns() {
            let cr = @ontology.ColRef::new(d.target_ent, c.name)
            post_birth_changed_cols[cr] = true
            for pushed in closure_map.get(cr).unwrap_or([]) {
              post_birth_changed_cols[pushed] = true
            }
          }
        None => ()
      }
    }
  }

  for col_ref, def in ctx.derived_defs {
    match def {
      @ontology.DerivedDef::Lookup(pointer_fk~, ..) => {
        let host_ent = col_ref.entity
        let ptr_cr = @ontology.ColRef::new(host_ent, pointer_fk.child_fk_col)
        let mut fwd = entity_is_kp_host(ctx, host_ent)
        if !fwd {
          for d in all_norm_decls {
            if d.target_ent == host_ent {
              if d.pure_born() ||
                d.key_or_born() ||
                d.w_cols.contains(ptr_cr) ||
                d.fact_init_cols.contains(ptr_cr) {
                fwd = true
                break
              }
            }
          }
        }
        ctx.lookup_forward_active[col_ref] = fwd
      }
      _ => ()
    }
  }

  // `D-06` (`REQ-07`): Fixed-point propagation of active reverse `Lookup` edges (including
  // unguarded no-physical-FK target births) back into `post_birth_changed_cols` + `closure_map`
  // so multi-hop chains `A <- B <- C` never drop downstream reverse Lookup activity.
  let mut changed = true
  while changed {
    changed = false
    for col_ref, def in ctx.derived_defs {
      match def {
        @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, target_col~) => {
          let host_ent = col_ref.entity
          let tgt_cr = @ontology.ColRef::new(target_entity, target_col)
          let pref_cr = @ontology.ColRef::new(
            target_entity,
            pointer_fk.parent_ref_col,
          )
          let has_fk = entity_has_physical_fk(
            ctx,
            host_ent,
            pointer_fk.child_fk_col,
            target_entity,
            pointer_fk.parent_ref_col,
          )
          let tgt_can_birth = entity_has_birth.contains(target_entity) ||
            entity_is_kp_host(ctx, target_entity)
          let rev = deletable.contains(target_entity) ||
            post_birth_changed_cols.contains(tgt_cr) ||
            post_birth_changed_cols.contains(pref_cr) ||
            (tgt_can_birth && !has_fk)
          let had_entry = ctx.lookup_reverse_active.contains(col_ref)
          let prev_rev = ctx.lookup_reverse_active.get(col_ref).unwrap_or(false)
          if !had_entry || rev != prev_rev {
            ctx.lookup_reverse_active[col_ref] = rev
            if rev {
              changed = true
            }
          }
          if rev {
            if !post_birth_changed_cols.contains(col_ref) {
              post_birth_changed_cols[col_ref] = true
              changed = true
            }
            for pushed in closure_map.get(col_ref).unwrap_or([]) {
              if !post_birth_changed_cols.contains(pushed) {
                post_birth_changed_cols[pushed] = true
                changed = true
              }
            }
          }
        }
        _ => ()
      }
    }
  }
}

///|
/// Mirrors `@sql_compiler.effective_where_policies(..., is_count_query=false)` (`D-03`, `REQ-04`):
/// returns the exact subset of `PolicySpec` on `entity` evaluated by `OutcomeSpec::Projected`
/// at runtime (unconditional `Allow(AllowAll)` short-circuits `Allow`/`OnlyBy` while preserving
/// all `OnlyToExclude`; `CountOnly` is always ignored on row-returning projections).
fn effective_projected_policies(
  all_policies : Array[@ontology.PolicySpec],
  entity : String,
) -> Array[@ontology.PolicySpec] {
  let mut has_unconditional_allow = false
  for pol in all_policies {
    if pol.entity != entity {
      continue
    }
    match pol.mode {
      @ontology.PolicyMode::Allow =>
        if pol.predicate == @ontology.PolicyExpr::AllowAll {
          has_unconditional_allow = true
          break
        }
      @ontology.PolicyMode::CountOnly
      | @ontology.PolicyMode::OnlyBy(..)
      | @ontology.PolicyMode::OnlyToExclude => ()
    }
  }
  let out : Array[@ontology.PolicySpec] = []
  for pol in all_policies {
    if pol.entity != entity {
      continue
    }
    match pol.mode {
      @ontology.PolicyMode::OnlyToExclude => out.push(pol)
      @ontology.PolicyMode::Allow | @ontology.PolicyMode::OnlyBy(..) =>
        if !has_unconditional_allow {
          out.push(pol)
        }
      @ontology.PolicyMode::CountOnly => ()
    }
  }
  out
}

///|
/// Returns `true` iff `inter.outcome` is `OutcomeSpec::Projected` and any effective row-level
/// policy on its projected entity performs a cross-row or foreign-entity read relative to `own_ent`.
fn projected_has_cross_row_policy(
  ctx : CompileCtx,
  subject_entities : Array[String],
  all_policies : Array[@ontology.PolicySpec],
  inter : @ontology.InteractionDecl,
  own_ent : String,
) -> Bool {
  match inter.outcome {
    @ontology.OutcomeSpec::Projected(entity~, ..) => {
      for pol in effective_projected_policies(all_policies, entity) {
        if policy_has_cross_row_or_entity_read(pol.predicate, own_ent) {
          return true
        }
        let cp_reads : Map[@ontology.ColRef, Bool] = Map([])
        collect_policy_reads_into(
          ctx,
          subject_entities,
          pol.predicate,
          Some(entity),
          cp_reads,
        )
        for cr, _ in cp_reads {
          if cr.entity != own_ent {
            return true
          }
        }
      }
      false
    }
    _ => false
  }
}

///|
fn col_maps_intersect(
  a : Map[@ontology.ColRef, Bool],
  b : Map[@ontology.ColRef, Bool],
) -> Bool {
  for k, _ in a {
    if b.contains(k) {
      return true
    }
  }
  false
}

///|
fn add_expr_reads_with_meta(
  expr : @ontology.Expr,
  own_ent : String?,
  out : Map[@ontology.ColRef, Bool],
) -> Unit {
  for cr in @ontology.extract_expr_reads(expr) {
    out[cr] = true
  }
  match own_ent {
    Some(oe) => {
      if expr_uses_target_pk(expr) {
        out[@ontology.ColRef::new(oe, "id")] = true
      }
      if @ontology.expr_uses_target_version(expr) {
        out[@ontology.ColRef::new(oe, "_version")] = true
      }
    }
    None => ()
  }
}

///|
/// Adds all column reads required to compute derived column `(host_ent, def)` during IVM refresh.
fn add_derived_def_reads(
  host_ent : String,
  def : @ontology.DerivedDef,
  out : Map[@ontology.ColRef, Bool],
) -> Unit {
  match def {
    @ontology.DerivedDef::SameRowScalar(expr~) =>
      add_expr_reads_with_meta(expr, Some(host_ent), out)
    @ontology.DerivedDef::GroupAggregate(
      source_entity~,
      group_by_fks~,
      agg~,
      filter~,
    ) => {
      out[@ontology.ColRef::new(source_entity, "id")] = true
      for fk in group_by_fks {
        out[@ontology.ColRef::new(source_entity, fk.child_fk_col)] = true
        out[@ontology.ColRef::new(host_ent, fk.parent_ref_col)] = true
      }
      match agg {
        @ontology.AggOp::Count => ()
        @ontology.AggOp::Sum(e)
        | @ontology.AggOp::Average(expr=e, ..)
        | @ontology.AggOp::Any(e)
        | @ontology.AggOp::Every(e) =>
          add_expr_reads_with_meta(e, Some(source_entity), out)
        @ontology.AggOp::WeightedSum(value~, weight~) => {
          add_expr_reads_with_meta(value, Some(source_entity), out)
          add_expr_reads_with_meta(weight, Some(source_entity), out)
        }
      }
      match filter {
        Some(fe) => add_expr_reads_with_meta(fe, Some(source_entity), out)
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
      out[@ontology.ColRef::new(source_entity, "id")] = true
      out[@ontology.ColRef::new(source_entity, order_col)] = true
      out[@ontology.ColRef::new(source_entity, value_col)] = true
      for fk in group_by_fks {
        out[@ontology.ColRef::new(source_entity, fk.child_fk_col)] = true
        out[@ontology.ColRef::new(host_ent, fk.parent_ref_col)] = true
      }
      match filter {
        Some(fe) => add_expr_reads_with_meta(fe, Some(source_entity), out)
        None => ()
      }
    }
    @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, target_col~) => {
      out[@ontology.ColRef::new(host_ent, pointer_fk.child_fk_col)] = true
      out[@ontology.ColRef::new(target_entity, pointer_fk.parent_ref_col)] = true
      out[@ontology.ColRef::new(target_entity, target_col)] = true
    }
    @ontology.DerivedDef::KeyedProjection(
      source_entity~,
      key_cols~,
      value_expr~,
      reducer~,
      filter~,
      extra_sources~,
    ) => {
      out[@ontology.ColRef::new(source_entity, "id")] = true
      for k in key_cols {
        out[@ontology.ColRef::new(source_entity, k)] = true
      }
      add_expr_reads_with_meta(value_expr, Some(source_entity), out)
      match reducer {
        Some(@ontology.ProjectionReducer::Sum(e)) =>
          add_expr_reads_with_meta(e, Some(source_entity), out)
        _ => ()
      }
      match filter {
        Some(fe) => add_expr_reads_with_meta(fe, Some(source_entity), out)
        None => ()
      }
      for es in extra_sources {
        out[@ontology.ColRef::new(es.source_entity, "id")] = true
        for k in es.key_cols {
          out[@ontology.ColRef::new(es.source_entity, k)] = true
        }
        add_expr_reads_with_meta(es.value_expr, Some(es.source_entity), out)
        match es.reducer {
          Some(@ontology.ProjectionReducer::Sum(e)) =>
            add_expr_reads_with_meta(e, Some(es.source_entity), out)
          _ => ()
        }
        match es.filter {
          Some(fe) => add_expr_reads_with_meta(fe, Some(es.source_entity), out)
          None => ()
        }
      }
    }
  }
}

///|
/// Computes complete column-level read set `R` and write set `W` for a set of declarations
/// (regular interaction or synthetic timer), including:
/// - direct & cascade `effective_r_cols`, `w_cols`, `fact_init_cols`, `_version`, birth/delete cols;
/// - `caller_policy` + `caller_guards` & `OutcomeSpec` reads;
/// - precise `GateDecl` reads ONLY for gates activated by `d.to_states` (`D-06.3`);
/// - full transitive derived push writes `F(W)` + IVM computation reads;
/// - `CheckConstraint` & `UniqueConstraint` reads on written entities;
/// - `OutboxDecl` / `TimerDecl` / `ExternalProcessDecl` hook reads (`D-06.3`).
fn collect_full_rw_sets(
  ctx : CompileCtx,
  subject_entities : Array[String],
  closure_map : Map[@ontology.ColRef, Array[@ontology.ColRef]],
  inter_name : String,
  inter_opt : @ontology.InteractionDecl?,
  root_decls : Array[NormDecl],
  reachable_rules : Array[NormDecl],
  all_policies : Array[@ontology.PolicySpec],
  all_outboxes : Array[@ontology.OutboxDecl],
  all_timers : Array[@ontology.TimerDecl],
  all_external_processes : Array[@ontology.ExternalProcessDecl],
) -> (Map[@ontology.ColRef, Bool], Map[@ontology.ColRef, Bool]) {
  let reads : Map[@ontology.ColRef, Bool] = Map([])
  let writes : Map[@ontology.ColRef, Bool] = Map([])
  let all_decls : Array[NormDecl] = []
  for d in root_decls {
    all_decls.push(d)
  }
  for r in reachable_rules {
    all_decls.push(r)
  }

  let written_ents : Map[String, Bool] = Map([])
  let born_ents : Map[String, Bool] = Map([])
  let entered_states_by_ent : Map[String, Map[String, Bool]] = Map([])

  for d in all_decls {
    for rc in d.effective_r_cols {
      reads[rc] = true
    }
    let mut mutates_target = false
    for wc in d.w_cols {
      writes[wc] = true
      mutates_target = true
    }
    for fc in d.fact_init_cols {
      writes[fc] = true
      mutates_target = true
    }
    if d.pure_born() || d.key_or_born() {
      mutates_target = true
      born_ents[d.target_ent] = true
      writes[@ontology.ColRef::new(d.target_ent, "id")] = true
      match ctx.entities.get(d.target_ent) {
        Some(spec) => {
          for cdecl in spec.columns() {
            match cdecl.role {
              @ontology.ColumnRoleKind::Derived =>
                writes[@ontology.ColRef::new(d.target_ent, cdecl.name)] = true
              _ =>
                if cdecl.nullable {
                  writes[@ontology.ColRef::new(d.target_ent, cdecl.name)] = true
                }
            }
          }
          for dd in spec.derived() {
            add_derived_def_reads(dd.entity(), dd.def(), reads)
          }
        }
        None => ()
      }
    }
    if d.deletes_row {
      mutates_target = true
      writes[@ontology.ColRef::new(d.target_ent, "id")] = true
      match ctx.entities.get(d.target_ent) {
        Some(spec) =>
          for cdecl in spec.columns() {
            writes[@ontology.ColRef::new(d.target_ent, cdecl.name)] = true
          }
        None => ()
      }
    }
    if mutates_target {
      written_ents[d.target_ent] = true
      writes[@ontology.ColRef::new(d.target_ent, "_version")] = true
    }
    if d.to_states.length() > 0 {
      let sm = match entered_states_by_ent.get(d.target_ent) {
        Some(m) => m
        None => {
          let m : Map[String, Bool] = Map([])
          entered_states_by_ent[d.target_ent] = m
          m
        }
      }
      for ts in d.to_states {
        sm[ts] = true
      }
      // Precise `GateDecl` attribution (`D-06.3`): only gates activated by `d.to_states`.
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
            add_expr_reads_with_meta(g.predicate(), Some(g.entity()), reads)
          }
        }
      }
    }
  }

  // Caller policy / caller guards / outcome reads
  match inter_opt {
    Some(inter) => {
      for cp in collect_all_interaction_caller_policies(inter) {
        if root_decls.length() == 0 {
          collect_policy_reads_into(ctx, subject_entities, cp, None, reads)
        } else {
          for act in root_decls {
            collect_policy_reads_into(
              ctx,
              subject_entities,
              cp,
              Some(act.target_ent),
              reads,
            )
          }
        }
      }
      match inter.outcome {
        @ontology.OutcomeSpec::Unit => ()
        @ontology.OutcomeSpec::CreatedIds(entity~) =>
          reads[@ontology.ColRef::new(entity, "id")] = true
        @ontology.OutcomeSpec::UpdatedVersion(entity~) => {
          reads[@ontology.ColRef::new(entity, "id")] = true
          reads[@ontology.ColRef::new(entity, "_version")] = true
        }
        @ontology.OutcomeSpec::Projected(entity~, cols~) => {
          reads[@ontology.ColRef::new(entity, "id")] = true
          for pcol in cols {
            reads[@ontology.ColRef::new(pcol.entity(), pcol.col())] = true
          }
          // `D-03` (`REQ-04`): include effective row-level `PolicySpec` reads evaluated by
          // `OutcomeSpec::Projected` (closing conflict graph, `_Gate_Erasure_`, and Layer-2 SDG).
          for pol in effective_projected_policies(all_policies, entity) {
            collect_policy_reads_into(
              ctx,
              subject_entities,
              pol.predicate,
              Some(entity),
              reads,
            )
            match pol.mode {
              @ontology.PolicyMode::OnlyBy(col~) =>
                reads[@ontology.ColRef::new(entity, col)] = true
              _ => ()
            }
          }
        }
      }
    }
    None => ()
  }

  // Expand writes across derived push closure `F(W)` & KeyedProjection / GroupAggregate / Extremum
  // births & deletes, recording both pushed derived writes and IVM computation reads.
  let pushed_derived : Map[@ontology.ColRef, Bool] = Map([])
  let init_writes : Array[@ontology.ColRef] = []
  for wc, _ in writes {
    init_writes.push(wc)
  }
  for wc in init_writes {
    for p in closure_map.get(wc).unwrap_or([]) {
      writes[p] = true
      writes[@ontology.ColRef::new(p.entity, "_version")] = true
      written_ents[p.entity] = true
      pushed_derived[p] = true
    }
  }
  // Birth or deletion of a source entity triggers GroupAggregate/Extremum/KeyedProjection IVM
  // even if the specific derived column had no non-id col in `writes`.
  for col_ref, def in ctx.derived_defs {
    let mut triggered = false
    let mut is_kp = false
    match def {
      @ontology.DerivedDef::GroupAggregate(source_entity~, ..)
      | @ontology.DerivedDef::Extremum(source_entity~, ..) =>
        if written_ents.contains(source_entity) {
          triggered = true
        }
      @ontology.DerivedDef::KeyedProjection(source_entity~, extra_sources~, ..) => {
        is_kp = true
        if written_ents.contains(source_entity) {
          triggered = true
        } else {
          for es in extra_sources {
            if written_ents.contains(es.source_entity) {
              triggered = true
              break
            }
          }
        }
      }
      @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, target_col~) => {
        let ptr_cr = @ontology.ColRef::new(
          col_ref.entity,
          pointer_fk.child_fk_col,
        )
        let tgt_cr = @ontology.ColRef::new(target_entity, target_col)
        let pref_cr = @ontology.ColRef::new(
          target_entity,
          pointer_fk.parent_ref_col,
        )
        if writes.contains(ptr_cr) ||
          writes.contains(tgt_cr) ||
          writes.contains(pref_cr) ||
          born_ents.contains(col_ref.entity) {
          triggered = true
        }
      }
      @ontology.DerivedDef::SameRowScalar(..) => ()
    }
    if triggered {
      writes[col_ref] = true
      writes[@ontology.ColRef::new(col_ref.entity, "_version")] = true
      if is_kp {
        writes[@ontology.ColRef::new(col_ref.entity, "id")] = true
      }
      written_ents[col_ref.entity] = true
      pushed_derived[col_ref] = true
      for p in closure_map.get(col_ref).unwrap_or([]) {
        writes[p] = true
        writes[@ontology.ColRef::new(p.entity, "_version")] = true
        written_ents[p.entity] = true
        pushed_derived[p] = true
      }
    }
  }
  for pd, _ in pushed_derived {
    match ctx.derived_defs.get(pd) {
      Some(def) => add_derived_def_reads(pd.entity, def, reads)
      None => ()
    }
  }

  // CheckConstraint & UniqueConstraint reads on written/born entities
  for we, _ in written_ents {
    match ctx.entities.get(we) {
      Some(spec) => {
        for chk in spec.checks() {
          match chk {
            @ontology.CheckConstraint::NeqCols(col_a~, col_b~, ..) => {
              reads[@ontology.ColRef::new(we, col_a)] = true
              reads[@ontology.ColRef::new(we, col_b)] = true
            }
            @ontology.CheckConstraint::Predicate(expr~, ..) =>
              add_expr_reads_with_meta(expr, Some(we), reads)
          }
        }
        for uq in spec.uniques() {
          match uq {
            @ontology.UniqueConstraint::UniqueCols(cols~, ..) =>
              for c in cols {
                reads[@ontology.ColRef::new(we, c)] = true
              }
            @ontology.UniqueConstraint::SymmetricUnique(col_a~, col_b~, ..) => {
              reads[@ontology.ColRef::new(we, col_a)] = true
              reads[@ontology.ColRef::new(we, col_b)] = true
            }
            @ontology.UniqueConstraint::PartialUnique(cols~, where_expr~, ..) => {
              for c in cols {
                reads[@ontology.ColRef::new(we, c)] = true
              }
              add_expr_reads_with_meta(where_expr, Some(we), reads)
            }
          }
        }
      }
      None => ()
    }
  }

  // Async hook reads (`D-06.3`): OutboxDecl, TimerDecl, ExternalProcessDecl
  for ob in all_outboxes {
    if written_ents.contains(ob.source_entity) {
      let inter_matches = ob.trigger_interactions.length() == 0 ||
        ob.trigger_interactions.contains(inter_name)
      let event_matches = if !ob.trigger_on_born && ob.trigger_state is None {
        true
      } else {
        let born_hit = ob.trigger_on_born &&
          born_ents.contains(ob.source_entity)
        let st_hit = match ob.trigger_state {
          Some(ts) =>
            match entered_states_by_ent.get(ob.source_entity) {
              Some(sm) => sm.contains(ts)
              None => false
            }
          None => false
        }
        born_hit || st_hit
      }
      if inter_matches && event_matches {
        reads[@ontology.ColRef::new(ob.source_entity, "id")] = true
        match ob.trigger_pred {
          Some(tp) =>
            add_expr_reads_with_meta(tp, Some(ob.source_entity), reads)
          None => ()
        }
        for pcol in ob.payload_cols {
          reads[@ontology.ColRef::new(pcol.entity(), pcol.col())] = true
        }
        for dk in ob.dedup_key_cols {
          reads[@ontology.ColRef::new(ob.source_entity, dk)] = true
        }
        match ob.subject_id_col {
          Some(sc) => reads[@ontology.ColRef::new(ob.source_entity, sc)] = true
          None => ()
        }
        match ob.trigger_state {
          Some(ts) =>
            match ctx.state_col_by_state.get((ob.source_entity, ts)) {
              Some(sc) =>
                reads[@ontology.ColRef::new(ob.source_entity, sc)] = true
              None => ()
            }
          None => ()
        }
      }
    }
  }
  for tm in all_timers {
    if written_ents.contains(tm.host_entity) {
      reads[@ontology.ColRef::new(tm.host_entity, "id")] = true
      reads[@ontology.ColRef::new(tm.host_entity, tm.due_at_col)] = true
      match tm.schedule {
        @ontology.TimerSchedule::DirectDueCol => ()
        @ontology.TimerSchedule::DelayFromSource(source_ts_col~, ..) =>
          reads[@ontology.ColRef::new(tm.host_entity, source_ts_col)] = true
        @ontology.TimerSchedule::CalendarDayCutover(
          source_ts_col~,
          timezone_col~,
          ..
        ) => {
          reads[@ontology.ColRef::new(tm.host_entity, source_ts_col)] = true
          match timezone_col {
            Some(tzc) =>
              reads[@ontology.ColRef::new(tm.host_entity, tzc)] = true
            None => ()
          }
        }
      }
      match tm.causal_root_col {
        Some(crc) => reads[@ontology.ColRef::new(tm.host_entity, crc)] = true
        None => ()
      }
      for st in tm.active_states {
        match ctx.state_col_by_state.get((tm.host_entity, st)) {
          Some(sc) => reads[@ontology.ColRef::new(tm.host_entity, sc)] = true
          None => ()
        }
      }
    }
  }
  for ep in all_external_processes {
    if written_ents.contains(ep.host_entity) {
      reads[@ontology.ColRef::new(ep.host_entity, "id")] = true
      match ep.trigger_pred {
        Some(tp) => add_expr_reads_with_meta(tp, Some(ep.host_entity), reads)
        None => ()
      }
      for pcol in ep.input_cols {
        reads[@ontology.ColRef::new(pcol.entity(), pcol.col())] = true
      }
      match ep.causal_root_col {
        Some(crc) => reads[@ontology.ColRef::new(ep.host_entity, crc)] = true
        None => ()
      }
      match ep.subject_id_col {
        Some(sc) => reads[@ontology.ColRef::new(ep.host_entity, sc)] = true
        None => ()
      }
      match ep.trigger_state {
        Some(ts) =>
          match ctx.state_col_by_state.get((ep.host_entity, ts)) {
            Some(sc) => reads[@ontology.ColRef::new(ep.host_entity, sc)] = true
            None => ()
          }
        None => ()
      }
      for st in ep.active_states {
        match ctx.state_col_by_state.get((ep.host_entity, st)) {
          Some(sc) => reads[@ontology.ColRef::new(ep.host_entity, sc)] = true
          None => ()
        }
      }
      for st in ep.late_success_host_states {
        match ctx.state_col_by_state.get((ep.host_entity, st)) {
          Some(sc) => reads[@ontology.ColRef::new(ep.host_entity, sc)] = true
          None => ()
        }
      }
    }
  }

  (reads, writes)
}

///|
/// Independent mechanical verifier for `D-06.2`:
/// Checks that for every `SubjectErasurePlan`, every non-system interaction/timer node touching
/// or reading ANY column of ANY entity in `ep.covered_entities` includes `ep.erasure_gate_id`
/// in its `required_erasure_gates`. Returns the list of `SubjectErasurePlan`s with ANY gap
/// (which Fail-Closed must be modeled as blocking `Serializable` conflict-graph nodes).
fn verify_erasure_gate_isolation_for_nodes(
  erasure_plans : Array[SubjectErasurePlan],
  node_reads : Array[Map[@ontology.ColRef, Bool]],
  node_writes : Array[Map[@ontology.ColRef, Bool]],
  node_required_erasure_gates : Array[Array[Int64]],
) -> Array[SubjectErasurePlan] {
  let unisolated : Array[SubjectErasurePlan] = []
  for ep in erasure_plans {
    let cov_set : Map[String, Bool] = Map([])
    for e in ep.covered_entities {
      cov_set[e] = true
    }
    let mut all_covered = true
    let count = node_required_erasure_gates.length()
    for u = 0; u < count; u = u + 1 {
      let mut touches_cov = false
      for cr, _ in node_reads[u] {
        if cov_set.contains(cr.entity) {
          touches_cov = true
          break
        }
      }
      if !touches_cov {
        for cr, _ in node_writes[u] {
          if cov_set.contains(cr.entity) {
            touches_cov = true
            break
          }
        }
      }
      if touches_cov &&
        !node_required_erasure_gates[u].contains(ep.erasure_gate_id) {
        all_covered = false
        break
      }
    }
    if !all_covered {
      unisolated.push(ep)
    }
  }
  unisolated
}

///|
fn expr_uses_arg_field(expr : @ontology.Expr) -> Bool {
  match expr {
    @ontology.Expr::ArgField(_) => true
    @ontology.Expr::Unary(_, inner) => expr_uses_arg_field(inner)
    @ontology.Expr::Binary(_, l, r) =>
      expr_uses_arg_field(l) || expr_uses_arg_field(r)
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) =>
      expr_uses_arg_field(cond) ||
      expr_uses_arg_field(then_expr) ||
      expr_uses_arg_field(else_expr)
    @ontology.Expr::VisibleOr(col_expr~, fallback~) =>
      expr_uses_arg_field(col_expr) || expr_uses_arg_field(fallback)
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) =>
      expr_uses_arg_field(lhs) || expr_uses_arg_field(rhs)
    @ontology.Expr::JsonObject(fields~) => {
      for kv in fields {
        if expr_uses_arg_field(kv.1) {
          return true
        }
      }
      false
    }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) => expr_uses_arg_field(expr)
    @ontology.Expr::StartsWith(expr~, prefix~) =>
      expr_uses_arg_field(expr) || expr_uses_arg_field(prefix)
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      expr_uses_arg_field(row_id_expr)
    _ => false
  }
}

///|
/// Extracts all pure input expressions assigned to column `(ent, col)` across all reachable
/// `Patch` branches of a birth `TransitionStmt`. Returns `None` if any live `Patch` branch
/// omits the column or assigns an expression with dynamic row dependencies (or `ArgField` when
/// `!is_batch`).
fn extract_static_birth_col_exprs(
  stmt : @ontology.TransitionStmt,
  ent : String,
  col : String,
  is_batch : Bool,
) -> Array[@ontology.Expr]? {
  match stmt {
    @ontology.TransitionStmt::Skip | @ontology.TransitionStmt::Refuse(..) =>
      Some([])
    @ontology.TransitionStmt::Delete(_) => None
    @ontology.TransitionStmt::Patch(patches) => {
      for p in patches {
        if p.entity() == ent && p.col() == col {
          match p.kind() {
            @ontology.FieldPatchKind::Set(expr~, ..) => {
              match expr {
                @ontology.Expr::LitNull => return None
                _ => ()
              }
              if expr_has_dynamic_row_dep(expr) {
                return None
              }
              if !is_batch && expr_uses_arg_field(expr) {
                return None
              }
              return Some([expr])
            }
            _ => return None
          }
        }
      }
      None
    }
    @ontology.TransitionStmt::Branch(then_branch~, else_branch~, ..) =>
      match
        (
          extract_static_birth_col_exprs(then_branch, ent, col, is_batch),
          extract_static_birth_col_exprs(else_branch, ent, col, is_batch),
        ) {
        (Some(a), Some(b)) => {
          let out : Array[@ontology.Expr] = []
          for e in a {
            if !out.contains(e) {
              out.push(e)
            }
          }
          for e in b {
            if !out.contains(e) {
              out.push(e)
            }
          }
          Some(out)
        }
        _ => None
      }
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, ..) =>
      extract_static_birth_col_exprs(on_born, ent, col, is_batch)
  }
}

///|
/// Extracts all non-null pure input expressions assigned to column `(ent, col)` by `Patch`
/// statements in a `TransitionStmt`.
/// - When `for_on_born == true`, recurses into `KeyOrBornBranch.on_born` (used for nullable
///   `Lookup` pointers during birth, where omitting the column or setting `LitNull` leaves the
///   pointer NULL and requires no target row lock).
/// - When `for_on_born == false`, recurses into `KeyOrBornBranch.on_existing` (used for
///   non-birth updates of mutable `Lookup` pointers).
/// Returns `None` if any `Patch` touching `(ent, col)` uses a non-`Set` patch or a dynamic
/// row-dependent expression (or `ArgField` when `!is_batch`).
fn extract_static_patch_col_exprs(
  stmt : @ontology.TransitionStmt,
  ent : String,
  col : String,
  is_batch : Bool,
  for_on_born : Bool,
) -> Array[@ontology.Expr]? {
  match stmt {
    @ontology.TransitionStmt::Skip
    | @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::Delete(_) => Some([])
    @ontology.TransitionStmt::Patch(patches) => {
      let out : Array[@ontology.Expr] = []
      for p in patches {
        if p.entity() == ent && p.col() == col {
          match p.kind() {
            @ontology.FieldPatchKind::Set(expr~, ..) =>
              match expr {
                @ontology.Expr::LitNull => ()
                _ => {
                  if expr_has_dynamic_row_dep(expr) {
                    return None
                  }
                  if !is_batch && expr_uses_arg_field(expr) {
                    return None
                  }
                  if !out.contains(expr) {
                    out.push(expr)
                  }
                }
              }
            _ => return None
          }
        }
      }
      Some(out)
    }
    @ontology.TransitionStmt::Branch(then_branch~, else_branch~, ..) =>
      match
        (
          extract_static_patch_col_exprs(
            then_branch, ent, col, is_batch, for_on_born,
          ),
          extract_static_patch_col_exprs(
            else_branch, ent, col, is_batch, for_on_born,
          ),
        ) {
        (Some(a), Some(b)) => {
          let out : Array[@ontology.Expr] = []
          for e in a {
            if !out.contains(e) {
              out.push(e)
            }
          }
          for e in b {
            if !out.contains(e) {
              out.push(e)
            }
          }
          Some(out)
        }
        _ => None
      }
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) =>
      if for_on_born {
        extract_static_patch_col_exprs(on_born, ent, col, is_batch, true)
      } else {
        extract_static_patch_col_exprs(on_existing, ent, col, is_batch, false)
      }
  }
}

///|
/// Extracts a pure input expression that a `PolicyExpr` equality-narrows `(entity, fk_col)` to
/// (conjunctive `And` only — `Or`/`Not` do not guarantee narrowing!).
fn extract_has_fk_anchor_expr(
  pe : @ontology.PolicyExpr,
  entity : String,
  fk_col : String,
  is_batch : Bool,
) -> @ontology.Expr? {
  fn extract_from_expr(e : @ontology.Expr) -> @ontology.Expr? {
    match e {
      @ontology.Expr::Binary(@ontology.BinaryOp::And, l, r) =>
        match extract_from_expr(l) {
          Some(x) => Some(x)
          None => extract_from_expr(r)
        }
      @ontology.Expr::Binary(@ontology.BinaryOp::Eq, l, r) =>
        match (l, r) {
          (@ontology.Expr::TargetCol(entity=e1, col=c1), rhs) if e1 == entity &&
            c1 == fk_col &&
            !expr_has_dynamic_row_dep(rhs) &&
            (is_batch || !expr_uses_arg_field(rhs)) => Some(rhs)
          (lhs, @ontology.Expr::TargetCol(entity=e2, col=c2)) if e2 == entity &&
            c2 == fk_col &&
            !expr_has_dynamic_row_dep(lhs) &&
            (is_batch || !expr_uses_arg_field(lhs)) => Some(lhs)
          _ => None
        }
      _ => None
    }
  }
  match pe {
    @ontology.PolicyExpr::Predicate(e) => extract_from_expr(e)
    @ontology.PolicyExpr::And(a, b) =>
      match extract_has_fk_anchor_expr(a, entity, fk_col, is_batch) {
        Some(x) => Some(x)
        None => extract_has_fk_anchor_expr(b, entity, fk_col, is_batch)
      }
    _ => None
  }
}

///|
/// Collects all `EntityCol(entity, row_id_expr, col)` occurrences inside an expression.
fn collect_entity_col_exprs(
  expr : @ontology.Expr,
  out : Array[(String, @ontology.Expr, String)],
) -> Unit {
  match expr {
    @ontology.Expr::EntityCol(entity~, row_id_expr~, col~) => {
      collect_entity_col_exprs(row_id_expr, out)
      out.push((entity, row_id_expr, col))
    }
    @ontology.Expr::Unary(_, inner) => collect_entity_col_exprs(inner, out)
    @ontology.Expr::Binary(_, l, r) => {
      collect_entity_col_exprs(l, out)
      collect_entity_col_exprs(r, out)
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      collect_entity_col_exprs(cond, out)
      collect_entity_col_exprs(then_expr, out)
      collect_entity_col_exprs(else_expr, out)
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      collect_entity_col_exprs(col_expr, out)
      collect_entity_col_exprs(fallback, out)
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
      collect_entity_col_exprs(lhs, out)
      collect_entity_col_exprs(rhs, out)
    }
    @ontology.Expr::JsonObject(fields~) =>
      for kv in fields {
        collect_entity_col_exprs(kv.1, out)
      }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) =>
      collect_entity_col_exprs(expr, out)
    @ontology.Expr::StartsWith(expr~, prefix~) => {
      collect_entity_col_exprs(expr, out)
      collect_entity_col_exprs(prefix, out)
    }
    _ => ()
  }
}

///|
fn collect_stmt_entity_col_exprs(
  stmt : @ontology.TransitionStmt,
  out : Array[(String, @ontology.Expr, String)],
) -> Unit {
  match stmt {
    @ontology.TransitionStmt::Skip
    | @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::Delete(_) => ()
    @ontology.TransitionStmt::Patch(patches) =>
      for p in patches {
        match p.kind() {
          @ontology.FieldPatchKind::Set(expr~, ..) =>
            collect_entity_col_exprs(expr, out)
          @ontology.FieldPatchKind::AddDelta(delta~) =>
            collect_entity_col_exprs(delta, out)
          @ontology.FieldPatchKind::SetState(..) => ()
        }
      }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
      collect_entity_col_exprs(cond, out)
      collect_stmt_entity_col_exprs(then_branch, out)
      collect_stmt_entity_col_exprs(else_branch, out)
    }
    @ontology.TransitionStmt::KeyOrBornBranch(on_born~, on_existing~) => {
      collect_stmt_entity_col_exprs(on_born, out)
      collect_stmt_entity_col_exprs(on_existing, out)
    }
  }
}

///|
/// Immutable non-null FK parent link on `child_ent` pointing to `parent_ent.id`.
priv struct ImmutableParentLink {
  fk_col : String
  parent_ent : String
}

///|
/// Returns all immutable non-null single-column FK/`ImmutableRef` links on `ent` whose
/// target `parent_ent` is in `group_ents`, `parent_ent != ent`, and `parent_ref_col == "id"`.
fn collect_immutable_id_parent_links(
  ctx : CompileCtx,
  ent : String,
  group_ents : Map[String, Bool],
) -> Array[ImmutableParentLink] {
  let out : Array[ImmutableParentLink] = []
  let seen : Map[(String, String), Bool] = Map([])
  match ctx.entities.get(ent) {
    Some(spec) => {
      for c in spec.columns() {
        if c.nullable ||
          ctx.mutable_cols.contains(@ontology.ColRef::new(ent, c.name)) {
          continue
        }
        match c.role {
          @ontology.ColumnRoleKind::ImmutableRef(
            target_entity~,
            parent_ref_col~,
          ) =>
            if parent_ref_col == "id" &&
              target_entity != ent &&
              group_ents.contains(target_entity) &&
              !seen.contains((c.name, target_entity)) {
              seen[(c.name, target_entity)] = true
              out.push({ fk_col: c.name, parent_ent: target_entity, })
            }
          _ => ()
        }
      }
      for fk in spec.foreign_keys() {
        if fk.parent_ref_col == "id" &&
          fk.target_entity != ent &&
          group_ents.contains(fk.target_entity) &&
          !seen.contains((fk.child_fk_col, fk.target_entity)) {
          let cr = @ontology.ColRef::new(ent, fk.child_fk_col)
          match ctx.columns.get(cr) {
            Some(cdecl) =>
              if !cdecl.nullable && !ctx.mutable_cols.contains(cr) {
                seen[(fk.child_fk_col, fk.target_entity)] = true
                out.push({
                  fk_col: fk.child_fk_col,
                  parent_ent: fk.target_entity,
                })
              }
            None => ()
          }
        }
      }
    }
    None => ()
  }
  out
}

///|
/// Per-interaction concurrency plan output produced by `derive_concurrency_and_isolation_plan`.
priv struct InteractionConcurrencyOutcome {
  isolation : IsolationLevel
  conflict_group_id : Int32
  group_gate_mode : GroupGateMode
  unified_prelocks : ReadOnlyArray[UnifiedPrelockSpec]
  requires_step2_runtime_protocol : Bool
}

///|
/// Complete Step-2 concurrency & isolation derivation (`D-06`, `D-07`, `D-08`, `D-11`, `N-04`).
/// Returns `(conflict_groups, per_interaction_outcomes, per_syn_timer_group_ids)`.
fn derive_concurrency_and_isolation_plan(
  ctx : CompileCtx,
  subject_entities : Array[String],
  erasure_plans : Array[SubjectErasurePlan],
  all_norm_decls : Array[NormDecl],
  interaction_actions : Array[Array[NormDecl]],
  interaction_layers : Array[Array[CompiledLayerPlan]],
  interaction_reachable_rules : Array[Array[NormDecl]],
  rule_by_uid : Map[String, @ontology.CascadeRuleDecl],
  closure_map : Map[@ontology.ColRef, Array[@ontology.ColRef]],
  table_write_graph : TableWriteGraphPlan,
  self_reverse_loop : Map[String, Bool],
  timer_targets : Array[ValidatedTimerTarget],
  timer_syn_reach : Map[String, Array[NormDecl]],
  all_policies : Array[@ontology.PolicySpec],
  all_outboxes : Array[@ontology.OutboxDecl],
  all_timers : Array[@ontology.TimerDecl],
  all_external_processes : Array[@ontology.ExternalProcessDecl],
  inter_required_erasure_gates : Array[Array[Int64]],
  timer_syn_required_erasure_gates : Map[String, Array[Int64]],
) -> (
  Array[ConflictGroupPlan],
  Array[InteractionConcurrencyOutcome],
  Map[String, Int32],
) {
  let num_int = ctx.all_interactions.length()
  let deletable = compute_deletable_entities(ctx, all_norm_decls)

  let lock_order_by_ent : Map[String, Int32] = Map([])
  for entry in table_write_graph.entity_lock_order {
    lock_order_by_ent[entry.0] = entry.1
  }

  let timer_by_name : Map[String, @ontology.TimerDecl] = Map([])
  for tm in all_timers {
    timer_by_name[tm.name] = tm
  }

  // Mark regular interactions directly invoked by `TimerDecl` or `ExternalProcessDecl`
  // as blocking `Serializable` system entries (`D-06.1`, `D-08.1`).
  let inter_is_blocking_sys : Array[Bool] = Array::make(num_int, false)
  let inter_idx_by_name : Map[String, Int32] = Map([])
  for i = 0; i < num_int; i = i + 1 {
    inter_idx_by_name[ctx.all_interactions[i].name] = i
  }
  for tt in timer_targets {
    match tt.existing_inter_idx {
      Some(idx) => inter_is_blocking_sys[idx] = true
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
            Some(idx) => inter_is_blocking_sys[idx] = true
            None => ()
          }
        None => ()
      }
    }
  }

  // Build conflict-graph node tables:
  //   0 .. num_int - 1 : regular interactions
  //   next             : synthetic TimerDecl interactions
  //   next             : ExternalProcessDecl implicit Serializable system nodes
  //   next             : any failed `_Gate_Erasure_` SubjectErasurePlan blocking nodes (`D-06.2`)
  let node_names : Array[String] = []
  let node_is_regular : Array[Bool] = []
  let node_regular_idx : Array[Int32] = []
  let node_syn_timer_name : Array[String?] = []
  let node_is_blocking_sys : Array[Bool] = []
  let node_reads : Array[Map[@ontology.ColRef, Bool]] = []
  let node_writes : Array[Map[@ontology.ColRef, Bool]] = []
  let node_req_erasure : Array[Array[Int64]] = []

  // 1. Regular interactions
  for i = 0; i < num_int; i = i + 1 {
    let inter = ctx.all_interactions[i]
    let (r, w) = collect_full_rw_sets(
      ctx,
      subject_entities,
      closure_map,
      inter.name,
      Some(inter),
      interaction_actions[i],
      interaction_reachable_rules[i],
      all_policies,
      all_outboxes,
      all_timers,
      all_external_processes,
    )
    // If bound to a TimerDecl, include the timer host's due/state/causal_root reads & writes
    for tt in timer_targets {
      if tt.existing_inter_idx == Some(i) {
        match timer_by_name.get(tt.timer_name) {
          Some(tm) => {
            r[@ontology.ColRef::new(tm.host_entity, "id")] = true
            r[@ontology.ColRef::new(tm.host_entity, tm.due_at_col)] = true
            w[@ontology.ColRef::new(tm.host_entity, "_version")] = true
            match tm.causal_root_col {
              Some(crc) => r[@ontology.ColRef::new(tm.host_entity, crc)] = true
              None => ()
            }
            for st in tm.active_states {
              match ctx.state_col_by_state.get((tm.host_entity, st)) {
                Some(sc) => r[@ontology.ColRef::new(tm.host_entity, sc)] = true
                None => ()
              }
            }
          }
          None => ()
        }
      }
    }
    node_names.push(inter.name)
    node_is_regular.push(true)
    node_regular_idx.push(i)
    node_syn_timer_name.push(None)
    node_is_blocking_sys.push(inter_is_blocking_sys[i])
    node_reads.push(r)
    node_writes.push(w)
    node_req_erasure.push(inter_required_erasure_gates[i])
  }

  // 2. Synthetic TimerDecl interactions (blocking Serializable system entries)
  for tt in timer_targets {
    match tt.synthetic {
      Some((syn_inter, norm_act)) => {
        let reach = timer_syn_reach.get(tt.timer_name).unwrap_or([])
        let (r, w) = collect_full_rw_sets(
          ctx,
          subject_entities,
          closure_map,
          syn_inter.name,
          Some(syn_inter),
          [norm_act],
          reach,
          all_policies,
          all_outboxes,
          all_timers,
          all_external_processes,
        )
        match timer_by_name.get(tt.timer_name) {
          Some(tm) => {
            r[@ontology.ColRef::new(tm.host_entity, "id")] = true
            r[@ontology.ColRef::new(tm.host_entity, tm.due_at_col)] = true
            w[@ontology.ColRef::new(tm.host_entity, "_version")] = true
            match tm.causal_root_col {
              Some(crc) => r[@ontology.ColRef::new(tm.host_entity, crc)] = true
              None => ()
            }
            for st in tm.active_states {
              match ctx.state_col_by_state.get((tm.host_entity, st)) {
                Some(sc) => r[@ontology.ColRef::new(tm.host_entity, sc)] = true
                None => ()
              }
            }
          }
          None => ()
        }
        node_names.push(syn_inter.name)
        node_is_regular.push(false)
        node_regular_idx.push(-1)
        node_syn_timer_name.push(Some(tt.timer_name))
        node_is_blocking_sys.push(true)
        node_reads.push(r)
        node_writes.push(w)
        node_req_erasure.push(
          timer_syn_required_erasure_gates.get(tt.timer_name).unwrap_or([]),
        )
      }
      None => ()
    }
  }

  // Mechanical `_Gate_Erasure_` isolation check (`D-06.2`) over all regular + synthetic timer nodes.
  let unisolated_erasure_plans = verify_erasure_gate_isolation_for_nodes(
    erasure_plans, node_reads, node_writes, node_req_erasure,
  )

  // 3. Implicit `ExternalProcessDecl` Serializable system nodes (`D-06.1`)
  for ep in all_external_processes {
    let r : Map[@ontology.ColRef, Bool] = Map([])
    let w : Map[@ontology.ColRef, Bool] = Map([])
    r[@ontology.ColRef::new(ep.host_entity, "id")] = true
    r[@ontology.ColRef::new(ep.host_entity, "_version")] = true
    w[@ontology.ColRef::new(ep.host_entity, "_version")] = true
    match ep.trigger_pred {
      Some(tp) => add_expr_reads_with_meta(tp, Some(ep.host_entity), r)
      None => ()
    }
    for pcol in ep.input_cols {
      r[@ontology.ColRef::new(pcol.entity(), pcol.col())] = true
    }
    match ep.causal_root_col {
      Some(crc) => r[@ontology.ColRef::new(ep.host_entity, crc)] = true
      None => ()
    }
    match ep.subject_id_col {
      Some(sc) => r[@ontology.ColRef::new(ep.host_entity, sc)] = true
      None => ()
    }
    match ep.trigger_state {
      Some(ts) =>
        match ctx.state_col_by_state.get((ep.host_entity, ts)) {
          Some(sc) => {
            r[@ontology.ColRef::new(ep.host_entity, sc)] = true
            w[@ontology.ColRef::new(ep.host_entity, sc)] = true
          }
          None => ()
        }
      None => ()
    }
    for st in ep.active_states {
      match ctx.state_col_by_state.get((ep.host_entity, st)) {
        Some(sc) => {
          r[@ontology.ColRef::new(ep.host_entity, sc)] = true
          w[@ontology.ColRef::new(ep.host_entity, sc)] = true
        }
        None => ()
      }
    }
    for st in ep.late_success_host_states {
      match ctx.state_col_by_state.get((ep.host_entity, st)) {
        Some(sc) => r[@ontology.ColRef::new(ep.host_entity, sc)] = true
        None => ()
      }
    }
    node_names.push("__ep__:\{ep.name}")
    node_is_regular.push(false)
    node_regular_idx.push(-1)
    node_syn_timer_name.push(None)
    node_is_blocking_sys.push(true)
    node_reads.push(r)
    node_writes.push(w)
  }

  // 4. Any unisolated `SubjectErasurePlan` becomes a blocking `Serializable` node (`D-06.2`).
  let unisolated_erasure_node_start = node_names.length()
  for ep in unisolated_erasure_plans {
    let r : Map[@ontology.ColRef, Bool] = Map([])
    let w : Map[@ontology.ColRef, Bool] = Map([])
    for ent in ep.covered_entities {
      r[@ontology.ColRef::new(ent, "id")] = true
      w[@ontology.ColRef::new(ent, "id")] = true
      w[@ontology.ColRef::new(ent, "_version")] = true
      match ctx.entities.get(ent) {
        Some(spec) =>
          for c in spec.columns() {
            r[@ontology.ColRef::new(ent, c.name)] = true
            w[@ontology.ColRef::new(ent, c.name)] = true
          }
        None => ()
      }
    }
    node_names.push("__erase__:\{ep.subject_entity}")
    node_is_regular.push(false)
    node_regular_idx.push(-1)
    node_syn_timer_name.push(None)
    node_is_blocking_sys.push(true)
    node_reads.push(r)
    node_writes.push(w)
  }

  // Build undirected `WW ∪ RW ∪ WR` conflict graph and find connected components.
  let total_nodes = node_names.length()
  let undir_adj : Array[Array[Int32]] = Array::makei(total_nodes, fn(_) { [] })
  for u = 0; u < total_nodes; u = u + 1 {
    for v = u + 1; v < total_nodes; v = v + 1 {
      let conflict = col_maps_intersect(node_writes[u], node_writes[v]) ||
        col_maps_intersect(node_reads[u], node_writes[v]) ||
        col_maps_intersect(node_writes[u], node_reads[v])
      if conflict {
        undir_adj[u].push(v)
        undir_adj[v].push(u)
      }
    }
  }

  let visited : Array[Bool] = Array::make(total_nodes, false)
  let components : Array[Array[Int32]] = []
  for u = 0; u < total_nodes; u = u + 1 {
    if visited[u] {
      continue
    }
    let comp : Array[Int32] = []
    let stack : Array[Int32] = [u]
    visited[u] = true
    while stack.length() > 0 {
      let cur = stack.pop().unwrap()
      comp.push(cur)
      for nxt in undir_adj[cur] {
        if !visited[nxt] {
          visited[nxt] = true
          stack.push(nxt)
        }
      }
    }
    comp.sort()
    components.push(comp)
  }

  // Precompute cross-table IVM entities & incoming/outgoing FKs for Layer 2 eligibility.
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
  let has_incoming_fk : Map[String, Bool] = Map([])
  let has_deletable_outgoing_fk : Map[String, Bool] = Map([])
  for ent_name in ctx.entity_names {
    let spec = ctx.entities[ent_name]
    for fk in spec.foreign_keys() {
      has_incoming_fk[fk.target_entity] = true
      if deletable.contains(fk.target_entity) {
        has_deletable_outgoing_fk[ent_name] = true
      }
    }
  }

  let outcomes : Array[InteractionConcurrencyOutcome] = Array::makei(num_int, fn(
    _,
  ) {
    {
      isolation: IsolationLevel::Serializable,
      conflict_group_id: -1,
      group_gate_mode: GroupGateMode::NoGate,
      unified_prelocks: ReadOnlyArray::from_array([]),
      requires_step2_runtime_protocol: false,
    }
  })
  let syn_timer_group_ids : Map[String, Int32] = Map([])
  let conflict_groups : Array[ConflictGroupPlan] = []
  let mut next_group_gate_id : Int64 = 20001L
  let mut next_group_id : Int32 = 0

  for comp in components {
    // Skip components containing ONLY implicit EP/erasure system nodes with 0 regular/timer interactions
    let reg_nodes : Array[Int32] = []
    let mut has_any_timer = false
    for u in comp {
      if node_is_regular[u] {
        reg_nodes.push(u)
      }
      if node_syn_timer_name[u] is Some(_) {
        has_any_timer = true
      }
    }
    if reg_nodes.length() == 0 && !has_any_timer {
      continue
    }

    let gid = next_group_id
    next_group_id = next_group_id + 1

    for u in comp {
      match node_syn_timer_name[u] {
        Some(tname) => syn_timer_group_ids[tname] = gid
        None => ()
      }
    }

    let group_inter_names : Array[String] = []
    let mut has_blocking_sys = false
    let mut erasure_ok = true
    for u in comp {
      if node_is_regular[u] || node_syn_timer_name[u] is Some(_) {
        group_inter_names.push(node_names[u])
      }
      if node_is_blocking_sys[u] {
        has_blocking_sys = true
      }
      if u >= unisolated_erasure_node_start {
        erasure_ok = false
      }
    }

    // Collect group entity set `G_ents(C_k)`
    let group_ents : Map[String, Bool] = Map([])
    for u in comp {
      for cr, _ in node_reads[u] {
        group_ents[cr.entity] = true
      }
      for cr, _ in node_writes[u] {
        group_ents[cr.entity] = true
      }
      if node_is_regular[u] {
        let i = node_regular_idx[u]
        for lp in interaction_layers[i] {
          for e in lp.lock_footprint {
            group_ents[e] = true
          }
        }
      }
    }
    let group_ent_list : Array[String] = []
    for e, _ in group_ents {
      group_ent_list.push(e)
    }
    group_ent_list.sort_by(String::lexical_compare)

    // Collect all immutable non-null FK parent links inside `G_ents(C_k)`
    let all_imm_links : Map[String, Array[ImmutableParentLink]] = Map([])
    for e in group_ent_list {
      all_imm_links[e] = collect_immutable_id_parent_links(ctx, e, group_ents)
    }

    // Identify active anchor ownership edges `(child_ent, fk_col) -> parent_ent` required by
    // cross-row coupling in `C_k` (GroupAggregate, Extremum, downward/upward cascade, Lookup,
    // deletable FK parent, or `PolicyExpr::Has`).
    let anchor_parents : Map[String, Array[ImmutableParentLink]] = Map([])
    let anchor_parent_seen : Map[(String, String, String), Bool] = Map([])
    let unanchorable_ents : Map[String, Bool] = Map([])
    for e in group_ent_list {
      anchor_parents[e] = []
    }
    fn add_anchor_link(
      child : String,
      fk_col : String,
      parent : String,
    ) -> Unit {
      if !group_ents.contains(child) || !group_ents.contains(parent) {
        return
      }
      // Verify `(child.fk_col -> parent.id)` is an immutable non-null link
      let mut is_imm = false
      for lk in all_imm_links.get(child).unwrap_or([]) {
        if lk.fk_col == fk_col && lk.parent_ent == parent {
          is_imm = true
          break
        }
      }
      if !is_imm {
        unanchorable_ents[child] = true
        return
      }
      if !anchor_parent_seen.contains((child, fk_col, parent)) {
        anchor_parent_seen[(child, fk_col, parent)] = true
        match anchor_parents.get(child) {
          Some(arr) => arr.push({ fk_col, parent_ent: parent, })
          None => anchor_parents[child] = [{ fk_col, parent_ent: parent, }]
        }
      }
    }

    // 1. DerivedDef couplings in `G_ents(C_k)`
    for col_ref, def in ctx.derived_defs {
      let host_ent = col_ref.entity
      if !group_ents.contains(host_ent) {
        continue
      }
      match def {
        @ontology.DerivedDef::GroupAggregate(source_entity~, group_by_fks~, ..)
        | @ontology.DerivedDef::Extremum(source_entity~, group_by_fks~, ..) =>
          if group_ents.contains(source_entity) {
            if source_entity == host_ent ||
              group_by_fks.length() != 1 ||
              group_by_fks[0].parent_ref_col != "id" {
              unanchorable_ents[source_entity] = true
            } else {
              add_anchor_link(
                source_entity,
                group_by_fks[0].child_fk_col,
                host_ent,
              )
            }
          }
        @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, ..) =>
          if group_ents.contains(target_entity) {
            if target_entity == host_ent {
              unanchorable_ents[host_ent] = true
            } else if pointer_fk.parent_ref_col == "id" {
              // If pointer_fk is immutable non-null and reverse lookup is active, anchor host -> target
              let rev_act = ctx.lookup_reverse_active
                .get(col_ref)
                .unwrap_or(true)
              if rev_act {
                add_anchor_link(
                  host_ent,
                  pointer_fk.child_fk_col,
                  target_entity,
                )
              }
            } else {
              // `D-06` (`REQ-07`): non-`"id"` active reverse Lookup cannot be anchored by PK -> Fail-Closed!
              let rev_act = ctx.lookup_reverse_active
                .get(col_ref)
                .unwrap_or(true)
              if rev_act {
                unanchorable_ents[host_ent] = true
              }
            }
          }
        _ => ()
      }
    }
    // 2. Reachable cascade rule couplings in `C_k`
    for u in comp {
      if !node_is_regular[u] {
        continue
      }
      let i = node_regular_idx[u]
      for r in interaction_reachable_rules[i] {
        match r.match_spec {
          @ontology.MatchSpec::MatchUpFk(fk_col~, parent_ref_col~) =>
            if parent_ref_col == "id" && r.cause_ent != r.target_ent {
              add_anchor_link(r.cause_ent, fk_col, r.target_ent)
            } else {
              unanchorable_ents[r.cause_ent] = true
            }
          @ontology.MatchSpec::MatchByColEq(
            target_col~,
            scalar=@ontology.ScalarRef::CausePkScalar,
            ..
          ) =>
            if r.cause_ent != r.target_ent {
              add_anchor_link(r.target_ent, target_col, r.cause_ent)
            }
          _ => ()
        }
      }
    }
    // 3. Deletable FK parent links (`D-08.4`)
    for e in group_ent_list {
      match ctx.entities.get(e) {
        Some(spec) =>
          for fk in spec.foreign_keys() {
            if group_ents.contains(fk.target_entity) &&
              deletable.contains(fk.target_entity) {
              if fk.parent_ref_col == "id" && fk.target_entity != e {
                add_anchor_link(e, fk.child_fk_col, fk.target_entity)
              } else {
                unanchorable_ents[e] = true
              }
            }
          }
        None => ()
      }
    }
    // 4. `PolicyExpr::Has` couplings in `C_k`
    fn scan_policy_has_anchors(pe : @ontology.PolicyExpr) -> Unit {
      match pe {
        @ontology.PolicyExpr::Has(entity~, predicate~) => {
          if group_ents.contains(entity) {
            for lk in all_imm_links.get(entity).unwrap_or([]) {
              if extract_has_fk_anchor_expr(predicate, entity, lk.fk_col, true)
                is Some(_) {
                add_anchor_link(entity, lk.fk_col, lk.parent_ent)
              }
            }
          }
          scan_policy_has_anchors(predicate)
        }
        @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) => {
          scan_policy_has_anchors(a)
          scan_policy_has_anchors(b)
        }
        @ontology.PolicyExpr::Not(inner) => scan_policy_has_anchors(inner)
        _ => ()
      }
    }
    for u in comp {
      if node_is_regular[u] {
        let i = node_regular_idx[u]
        let inter = ctx.all_interactions[i]
        for cp in collect_all_interaction_caller_policies(inter) {
          scan_policy_has_anchors(cp)
        }
        match inter.outcome {
          @ontology.OutcomeSpec::Projected(entity~, ..) =>
            for pol in effective_projected_policies(all_policies, entity) {
              scan_policy_has_anchors(pol.predicate)
            }
          _ => ()
        }
      }
    }

    // Detect true structural self-referential cycles on entities in `G_ents(C_k)`:
    // - self-referential `DerivedDef` (`GroupAggregate`/`Extremum`/`KeyedProjection`/`Lookup`
    //   where `source_entity == host_ent` or `target_entity == host_ent`), OR
    // - reachable non-`MatchSelf` self-cascade (`cause_ent == target_ent`).
    // (Do NOT conflate `G_tbl.self_reverse_loop` caused by Step 1c `caller_locked_ents == full_fp`
    // or same-anchor cross-layer IVM refresh such as `close_slot`: those operate on prelocked
    // root anchors ordered by `id COLLATE "C" ASC` under `D-07.4`.)
    let has_anchor_cycle : Map[String, Bool] = Map([])
    for col_ref, def in ctx.derived_defs {
      let host_ent = col_ref.entity
      if !group_ents.contains(host_ent) {
        continue
      }
      match def {
        @ontology.DerivedDef::GroupAggregate(source_entity~, ..)
        | @ontology.DerivedDef::Extremum(source_entity~, ..) =>
          if source_entity == host_ent {
            has_anchor_cycle[host_ent] = true
          }
        @ontology.DerivedDef::KeyedProjection(
          source_entity~,
          extra_sources~,
          ..
        ) => {
          if source_entity == host_ent {
            has_anchor_cycle[host_ent] = true
          }
          for es in extra_sources {
            if es.source_entity == host_ent {
              has_anchor_cycle[host_ent] = true
            }
          }
        }
        @ontology.DerivedDef::Lookup(target_entity~, ..) =>
          if target_entity == host_ent &&
            (
              ctx.lookup_forward_active.get(col_ref).unwrap_or(true) ||
              ctx.lookup_reverse_active.get(col_ref).unwrap_or(true)
            ) {
            has_anchor_cycle[host_ent] = true
          }
        @ontology.DerivedDef::SameRowScalar(..) => ()
      }
    }
    for u in comp {
      if !node_is_regular[u] {
        continue
      }
      let i = node_regular_idx[u]
      for r in interaction_reachable_rules[i] {
        if r.cause_ent == r.target_ent &&
          r.match_spec != @ontology.MatchSpec::MatchSelf {
          has_anchor_cycle[r.target_ent] = true
        }
      }
    }
    let _ = self_reverse_loop
    let root_chains_by_ent : Map[String, Array[(String, Array[SubjectPathHop])]] = Map([],
    )
    fn compute_root_chains(
      cur : String,
      visiting : Map[String, Bool],
      path : Array[SubjectPathHop],
      out : Array[(String, Array[SubjectPathHop])],
    ) -> Bool {
      if visiting.contains(cur) ||
        has_anchor_cycle.contains(cur) ||
        unanchorable_ents.contains(cur) {
        return false
      }
      let parents = anchor_parents.get(cur).unwrap_or([])
      if parents.length() == 0 {
        out.push((cur, path.copy()))
        return true
      }
      visiting[cur] = true
      for lk in parents {
        path.push({
          from_entity: cur,
          fk_col: lk.fk_col,
          to_entity: lk.parent_ent,
          parent_ref_col: "id",
        })
        let ok = compute_root_chains(lk.parent_ent, visiting, path, out)
        let _ = path.pop()
        if !ok {
          visiting.remove(cur)
          return false
        }
      }
      visiting.remove(cur)
      true
    }
    for e in group_ent_list {
      let chains : Array[(String, Array[SubjectPathHop])] = []
      if !compute_root_chains(e, Map([]), [], chains) {
        has_anchor_cycle[e] = true
      } else {
        root_chains_by_ent[e] = chains
      }
    }

    let root_anchors : Array[String] = []
    let is_root_anchor : Map[String, Bool] = Map([])
    for e in group_ent_list {
      if !has_anchor_cycle.contains(e) &&
        !unanchorable_ents.contains(e) &&
        anchor_parents.get(e).unwrap_or([]).length() == 0 {
        root_anchors.push(e)
        is_root_anchor[e] = true
      }
    }
    root_anchors.sort_by(String::lexical_compare)

    // Check strict single-anchor tree skeleton (`D-07.2`):
    // - Exact 1 root anchor `R`, 0 anchor cycles, 0 unanchorable entities, 0 KP hosts;
    // - Every entity `E != R` has exact 1 FK/ImmutableRef/mutable_ref/Lookup pointer in `G_ents`
    //   and it is an immutable non-null single-column FK (`parent_ref_col == "id"`) leading to `R`;
    // - `R` itself has 0 FKs/refs/Lookup pointers to entities in `G_ents`.
    let mut is_single_anchor_tree = root_anchors.length() == 1 &&
      has_anchor_cycle.length() == 0 &&
      unanchorable_ents.length() == 0
    if is_single_anchor_tree {
      let root_ent = root_anchors[0]
      for e in group_ent_list {
        if entity_is_kp_host(ctx, e) {
          is_single_anchor_tree = false
          break
        }
        // Count ALL distinct parent references (FKs, ImmutableRef, mutable_ref_target, Lookup) in `G_ents`
        let ref_targets : Map[(String, String), Bool] = Map([])
        match ctx.entities.get(e) {
          Some(spec) => {
            for c in spec.columns() {
              match c.role {
                @ontology.ColumnRoleKind::ImmutableRef(target_entity~, ..) =>
                  if group_ents.contains(target_entity) {
                    ref_targets[(c.name, target_entity)] = true
                  }
                _ => ()
              }
              match c.mutable_ref_target {
                Some((te, _)) =>
                  if group_ents.contains(te) {
                    ref_targets[(c.name, te)] = true
                  }
                None => ()
              }
            }
            for fk in spec.foreign_keys() {
              if group_ents.contains(fk.target_entity) {
                ref_targets[(fk.child_fk_col, fk.target_entity)] = true
              }
            }
            for dd in spec.derived() {
              match dd.def() {
                @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, ..) =>
                  if group_ents.contains(target_entity) {
                    ref_targets[(pointer_fk.child_fk_col, target_entity)] = true
                  }
                _ => ()
              }
            }
          }
          None => ()
        }
        if e == root_ent {
          if ref_targets.length() > 0 {
            is_single_anchor_tree = false
            break
          }
        } else {
          let imm_links = all_imm_links.get(e).unwrap_or([])
          if ref_targets.length() != 1 || imm_links.length() != 1 {
            is_single_anchor_tree = false
            break
          }
          let chains = root_chains_by_ent.get(e).unwrap_or([])
          if chains.length() != 1 || chains[0].0 != root_ent {
            is_single_anchor_tree = false
            break
          }
        }
      }
    }

    // Check which entities in `C_k` have any birth interaction (used for `escalate_on_missing` & `D-07.2`)
    let group_born_ents : Map[String, Bool] = Map([])
    let mut group_has_root_birth = false
    let mut group_has_kob = false
    for u in reg_nodes {
      let i = node_regular_idx[u]
      for act in interaction_actions[i] {
        if act.pure_born() || act.key_or_born() {
          group_born_ents[act.target_ent] = true
          if is_root_anchor.contains(act.target_ent) {
            group_has_root_birth = true
          }
          if act.key_or_born() {
            group_has_kob = true
          }
        }
      }
      for r in interaction_reachable_rules[i] {
        if r.pure_born() || r.key_or_born() {
          group_born_ents[r.target_ent] = true
          if is_root_anchor.contains(r.target_ent) {
            group_has_root_birth = true
          }
          if r.key_or_born() {
            group_has_kob = true
          }
        }
      }
    }

    // =========================================================================
    // LAYER 1: Attempt whole-group `ReadCommitted` under D.1–D.6 (`D-07`, `D-08`, `D-12`)
    // =========================================================================
    let mut whole_group_rc = false
    let mut fail_closed_reason : String? = None

    // `D-12`: Any conflict group containing a cross-table WAR cycle (`has_cross_table_war_cycle`)
    // fails closed to `Serializable` so Mode A (`CrossTableWarSiblingCte`) remains exclusively
    // under `Serializable` while `ReadCommitted` strictly forbids Mode A (`D-08.6`).
    let mut group_has_war_cycle = false
    for u in reg_nodes {
      let i = node_regular_idx[u]
      for lp in interaction_layers[i] {
        if lp.has_cross_table_war_cycle {
          group_has_war_cycle = true
          break
        }
      }
      if group_has_war_cycle {
        break
      }
    }

    if has_blocking_sys {
      fail_closed_reason = Some(
        if !erasure_ok {
          "unverified_erasure_gate_isolation"
        } else {
          "blocking_serializable_system_entry"
        },
      )
    } else if group_has_war_cycle {
      fail_closed_reason = Some("has_cross_table_war_cycle")
    } else if reg_nodes.length() > 0 {
      let per_node_is_shared : Array[Bool] = Array::make(
        reg_nodes.length(),
        false,
      )
      let per_node_prelocks : Array[Array[UnifiedPrelockSpec]] = Array::makei(
        reg_nodes.length(),
        fn(_) { [] },
      )
      let mut group_has_child_reverse_lookup = false
      let mut shared_count = 0
      let mut exclusive_count = 0

      for rn_pos = 0; rn_pos < reg_nodes.length(); rn_pos = rn_pos + 1 {
        let u = reg_nodes[rn_pos]
        let i = node_regular_idx[u]
        let inter = ctx.all_interactions[i]
        let acts = interaction_actions[i]
        let reach_rules = interaction_reachable_rules[i]

        let mut can_be_shared = true
        let mut used_child_rev_lookup = false
        let prelock_sources : Map[String, Array[PrelockRowIdSource]] = Map([])
        let prelock_escalate : Map[String, Bool] = Map([])
        // Action-level tracking strictly separated from `caller_policy`/`EntityCol` prelocks
        // (`DEF-M03-S1-01`: prevents entity-level `prelock_sources.contains(ent)` Fail-Open).
        let action_locked_roots : Map[String, Bool] = Map([])
        let root_pure_born_ents : Map[String, Bool] = Map([])
        let resolved_action_lookup_fwd : Map[(Int32, @ontology.ColRef), Bool] = Map([],
        )

        fn is_anchor_parent(
          child_ent : String,
          fk_col : String,
          parent_ent : String,
        ) -> Bool {
          for lk in anchor_parents.get(child_ent).unwrap_or([]) {
            if lk.fk_col == fk_col && lk.parent_ent == parent_ent {
              return true
            }
          }
          false
        }

        fn add_prelock(
          ent : String,
          src : PrelockRowIdSource,
          escalate : Bool,
        ) -> Unit {
          match prelock_sources.get(ent) {
            Some(arr) => if !arr.contains(src) { arr.push(src) }
            None => prelock_sources[ent] = [src]
          }
          if escalate {
            prelock_escalate[ent] = true
          } else if !prelock_escalate.contains(ent) {
            prelock_escalate[ent] = false
          }
        }

        // Check (a): no anchor cycle / self_reverse_loop / unanchorable entity in footprint
        for lp in interaction_layers[i] {
          for e in lp.lock_footprint {
            if has_anchor_cycle.contains(e) || unanchorable_ents.contains(e) {
              can_be_shared = false
              break
            }
          }
          if !can_be_shared {
            break
          }
        }

        let acts_birthing_ent : Map[String, Bool] = Map([])
        for a in acts {
          if a.pure_born() || a.key_or_born() {
            acts_birthing_ent[a.target_ent] = true
          }
        }

        // Helper: resolve birth anchors & forward lookup pointers for birthing `child_ent`
        // (covers both `MatchBorn` and the `on_born` branch of root-anchor `MatchKeyOrBorn`).
        fn resolve_birth_target(
          a_idx : Int32,
          child_ent : String,
          stmt : @ontology.TransitionStmt,
          is_batch : Bool,
        ) -> Bool {
          if has_anchor_cycle.contains(child_ent) ||
            unanchorable_ents.contains(child_ent) {
            return false
          }
          // 1. Anchor parent chains (includes GroupAggregate/Extremum/cascade/deletable-FK parents)
          for lk in anchor_parents.get(child_ent).unwrap_or([]) {
            if acts_birthing_ent.contains(lk.parent_ent) {
              // Interaction simultaneously births parent and child in same tx -> Fail-Closed Exclusive
              return false
            }
            match
              extract_static_birth_col_exprs(
                stmt,
                child_ent,
                lk.fk_col,
                is_batch,
              ) {
              None => return false
              Some(exprs) => {
                if exprs.length() == 0 {
                  return false
                }
                if is_root_anchor.contains(lk.parent_ent) {
                  action_locked_roots[lk.parent_ent] = true
                  for e in exprs {
                    add_prelock(
                      lk.parent_ent,
                      PrelockRowIdSource::ExprSource(
                        expr=e,
                        is_batch_arg=is_batch && expr_uses_arg_field(e),
                      ),
                      true,
                    )
                  }
                } else {
                  let chains = root_chains_by_ent
                    .get(lk.parent_ent)
                    .unwrap_or([])
                  if chains.length() == 0 {
                    return false
                  }
                  for ch in chains {
                    // D-07.3: reverse lookup strictly limited to a single immutable non-null FK hop
                    if ch.1.length() != 1 {
                      return false
                    }
                    action_locked_roots[ch.0] = true
                    for e in exprs {
                      used_child_rev_lookup = true
                      add_prelock(
                        ch.0,
                        PrelockRowIdSource::ChildFkReverseLookup(
                          child_entity=lk.parent_ent,
                          child_id_expr=e,
                          fk_hops=ReadOnlyArray::from_array(ch.1),
                          is_batch_arg=is_batch && expr_uses_arg_field(e),
                        ),
                        true,
                      )
                    }
                  }
                }
              }
            }
          }
          // 2. Forward `Lookup` pointers (`D-08.6` / E4: prelock lookup target to prevent EPQ stale overwrite)
          match ctx.entities.get(child_ent) {
            Some(spec) =>
              for dd in spec.derived() {
                match dd.def() {
                  @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, ..) => {
                    let lcr = @ontology.ColRef::new(child_ent, dd.col())
                    if ctx.lookup_forward_active.get(lcr).unwrap_or(true) {
                      if pointer_fk.parent_ref_col != "id" ||
                        !is_root_anchor.contains(target_entity) ||
                        acts_birthing_ent.contains(target_entity) {
                        return false
                      }
                      let ptr_cr = @ontology.ColRef::new(
                        child_ent,
                        pointer_fk.child_fk_col,
                      )
                      let ptr_nullable = match ctx.columns.get(ptr_cr) {
                        Some(cd) => cd.nullable
                        None => false
                      }
                      let extracted = if ptr_nullable {
                        extract_static_patch_col_exprs(
                          stmt,
                          child_ent,
                          pointer_fk.child_fk_col,
                          is_batch,
                          true,
                        )
                      } else {
                        extract_static_birth_col_exprs(
                          stmt,
                          child_ent,
                          pointer_fk.child_fk_col,
                          is_batch,
                        )
                      }
                      match extracted {
                        None => return false
                        Some(exprs) => {
                          if !ptr_nullable && exprs.length() == 0 {
                            return false
                          }
                          for e in exprs {
                            add_prelock(
                              target_entity,
                              PrelockRowIdSource::ExprSource(
                                expr=e,
                                is_batch_arg=is_batch && expr_uses_arg_field(e),
                              ),
                              true,
                            )
                          }
                          resolved_action_lookup_fwd[(a_idx, lcr)] = true
                        }
                      }
                    }
                  }
                  _ => ()
                }
              }
            None => ()
          }
          true
        }

        // Helper: resolve non-birth / `on_existing` updates to mutable forward `Lookup` pointers
        // (`DEF-M03-S1-01` Probe 1 & Probe 2: extract exact new `pointer_fk` expressions into
        // `prelock_sources[target_entity]`; Fail-Closed to `Exclusive` on dynamic row deps).
        fn resolve_mutable_lookup_updates(
          a_idx : Int32,
          host_ent : String,
          stmt : @ontology.TransitionStmt,
          w_cols : ReadOnlyArray[@ontology.ColRef],
          is_batch : Bool,
        ) -> Bool {
          match ctx.entities.get(host_ent) {
            Some(spec) =>
              for dd in spec.derived() {
                match dd.def() {
                  @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, ..) => {
                    let lcr = @ontology.ColRef::new(host_ent, dd.col())
                    let ptr_cr = @ontology.ColRef::new(
                      host_ent,
                      pointer_fk.child_fk_col,
                    )
                    if ctx.lookup_forward_active.get(lcr).unwrap_or(true) &&
                      w_cols.contains(ptr_cr) {
                      if pointer_fk.parent_ref_col != "id" ||
                        !is_root_anchor.contains(target_entity) ||
                        acts_birthing_ent.contains(target_entity) {
                        return false
                      }
                      match
                        extract_static_patch_col_exprs(
                          stmt,
                          host_ent,
                          pointer_fk.child_fk_col,
                          is_batch,
                          false,
                        ) {
                        None => return false
                        Some(exprs) => {
                          for e in exprs {
                            add_prelock(
                              target_entity,
                              PrelockRowIdSource::ExprSource(
                                expr=e,
                                is_batch_arg=is_batch && expr_uses_arg_field(e),
                              ),
                              true,
                            )
                          }
                          resolved_action_lookup_fwd[(a_idx, lcr)] = true
                        }
                      }
                    }
                  }
                  _ => ()
                }
              }
            None => ()
          }
          true
        }

        // Check (c): resolve root action anchors & exact forward Lookup targets
        if can_be_shared {
          for a_idx = 0; a_idx < acts.length(); a_idx = a_idx + 1 {
            let norm_a = acts[a_idx]
            let raw_a = inter.actions[a_idx]
            let ent = norm_a.target_ent
            if has_anchor_cycle.contains(ent) || unanchorable_ents.contains(ent) {
              can_be_shared = false
              break
            }
            match norm_a.match_spec {
              @ontology.MatchSpec::MatchBorn(id_expr~) => {
                if expr_has_dynamic_row_dep(id_expr) ||
                  (!norm_a.is_batch && expr_uses_arg_field(id_expr)) {
                  can_be_shared = false
                  break
                }
                if is_root_anchor.contains(ent) {
                  root_pure_born_ents[ent] = true
                }
                if !resolve_birth_target(
                    a_idx,
                    ent,
                    raw_a.body(),
                    norm_a.is_batch,
                  ) {
                  can_be_shared = false
                  break
                }
              }
              @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) => {
                if expr_has_dynamic_row_dep(id_expr) ||
                  (!norm_a.is_batch && expr_uses_arg_field(id_expr)) {
                  can_be_shared = false
                  break
                }
                if is_root_anchor.contains(ent) {
                  action_locked_roots[ent] = true
                  add_prelock(
                    ent,
                    PrelockRowIdSource::ExprSource(
                      expr=id_expr,
                      is_batch_arg=norm_a.is_batch &&
                        expr_uses_arg_field(id_expr),
                    ),
                    true,
                  )
                  // Probe 2 (`DEF-M03-S1-01`): root-anchor `MatchKeyOrBorn` MUST resolve BOTH
                  // `on_born` forward `Lookup` pointers AND `on_existing` mutable `Lookup` updates.
                  if !resolve_birth_target(
                      a_idx,
                      ent,
                      raw_a.body(),
                      norm_a.is_batch,
                    ) ||
                    !resolve_mutable_lookup_updates(
                      a_idx,
                      ent,
                      raw_a.body(),
                      norm_a.w_cols,
                      norm_a.is_batch,
                    ) {
                    can_be_shared = false
                    break
                  }
                } else {
                  // Non-root child MatchKeyOrBorn: `on_existing` could belong to a different parent
                  // than `on_born`'s FK param -> Fail-Closed Exclusive.
                  can_be_shared = false
                  break
                }
              }
              @ontology.MatchSpec::MatchConst(const_pk~) => {
                let pk_expr = @ontology.Expr::LitString(const_pk)
                if is_root_anchor.contains(ent) {
                  action_locked_roots[ent] = true
                  let esc = raw_a.on_zero_match_refuse() is Some(_) ||
                    group_born_ents.contains(ent)
                  add_prelock(
                    ent,
                    PrelockRowIdSource::ExprSource(
                      expr=pk_expr,
                      is_batch_arg=false,
                    ),
                    esc,
                  )
                } else {
                  let chains = root_chains_by_ent.get(ent).unwrap_or([])
                  if chains.length() == 0 {
                    can_be_shared = false
                    break
                  }
                  for ch in chains {
                    if ch.1.length() != 1 {
                      can_be_shared = false
                      break
                    }
                    used_child_rev_lookup = true
                    action_locked_roots[ch.0] = true
                    add_prelock(
                      ch.0,
                      PrelockRowIdSource::ChildFkReverseLookup(
                        child_entity=ent,
                        child_id_expr=pk_expr,
                        fk_hops=ReadOnlyArray::from_array(ch.1),
                        is_batch_arg=false,
                      ),
                      true,
                    )
                  }
                }
                if can_be_shared &&
                  !resolve_mutable_lookup_updates(
                    a_idx,
                    ent,
                    raw_a.body(),
                    norm_a.w_cols,
                    norm_a.is_batch,
                  ) {
                  can_be_shared = false
                  break
                }
              }
              @ontology.MatchSpec::MatchByColEq(
                target_col~,
                scalar~,
                extra_filter~,
              ) => {
                let scalar_expr_opt : @ontology.Expr? = match scalar {
                  @ontology.ScalarRef::ParamScalar(p) =>
                    Some(@ontology.Expr::Param(p))
                  @ontology.ScalarRef::ConstScalar(c) =>
                    Some(@ontology.Expr::LitString(c))
                  @ontology.ScalarRef::CausePkScalar => None
                }
                match scalar_expr_opt {
                  None => {
                    can_be_shared = false
                    break
                  }
                  Some(sc_expr) =>
                    if target_col == "id" {
                      if is_root_anchor.contains(ent) {
                        action_locked_roots[ent] = true
                        let esc = raw_a.on_zero_match_refuse() is Some(_) ||
                          extra_filter is Some(_) ||
                          group_born_ents.contains(ent)
                        add_prelock(
                          ent,
                          PrelockRowIdSource::ExprSource(
                            expr=sc_expr,
                            is_batch_arg=false,
                          ),
                          esc,
                        )
                      } else {
                        let chains = root_chains_by_ent.get(ent).unwrap_or([])
                        if chains.length() == 0 {
                          can_be_shared = false
                          break
                        }
                        for ch in chains {
                          if ch.1.length() != 1 {
                            can_be_shared = false
                            break
                          }
                          used_child_rev_lookup = true
                          action_locked_roots[ch.0] = true
                          add_prelock(
                            ch.0,
                            PrelockRowIdSource::ChildFkReverseLookup(
                              child_entity=ent,
                              child_id_expr=sc_expr,
                              fk_hops=ReadOnlyArray::from_array(ch.1),
                              is_batch_arg=false,
                            ),
                            true,
                          )
                        }
                      }
                    } else {
                      // D.5: non-PK `MatchByColEq` is a predicate scan; allowed as Shared ONLY
                      // if `target_col` is the UNIQUE immutable non-null anchor FK to a single root anchor!
                      let ap = anchor_parents.get(ent).unwrap_or([])
                      let chains = root_chains_by_ent.get(ent).unwrap_or([])
                      if ap.length() == 1 &&
                        ap[0].fk_col == target_col &&
                        is_root_anchor.contains(ap[0].parent_ent) &&
                        chains.length() == 1 &&
                        chains[0].0 == ap[0].parent_ent {
                        action_locked_roots[ap[0].parent_ent] = true
                        add_prelock(
                          ap[0].parent_ent,
                          PrelockRowIdSource::ExprSource(
                            expr=sc_expr,
                            is_batch_arg=false,
                          ),
                          true,
                        )
                      } else {
                        can_be_shared = false
                        break
                      }
                    }
                }
                if can_be_shared &&
                  !resolve_mutable_lookup_updates(
                    a_idx,
                    ent,
                    raw_a.body(),
                    norm_a.w_cols,
                    norm_a.is_batch,
                  ) {
                  can_be_shared = false
                  break
                }
              }
              _ => {
                can_be_shared = false
                break
              }
            }
            if !can_be_shared {
              break
            }
          }
        }

        // Check (d): all `EntityCol`, `caller_policy` / `caller_guards`, `GateDecl`, `param_expr`,
        // `order`, `extra_filter`, and `OutcomeSpec` reads
        if can_be_shared {
          let ec_reads : Array[(String, @ontology.Expr, String)] = []
          for a_idx = 0; a_idx < acts.length(); a_idx = a_idx + 1 {
            let raw_a = inter.actions[a_idx]
            let norm_a = acts[a_idx]
            collect_stmt_entity_col_exprs(raw_a.body(), ec_reads)
            match norm_a.param_expr {
              Some(pe) => collect_entity_col_exprs(pe, ec_reads)
              None => ()
            }
            match norm_a.order {
              Some(@ontology.OrderSpec::ArgOrder(expr~)) =>
                collect_entity_col_exprs(expr, ec_reads)
              _ => ()
            }
            match norm_a.match_spec {
              @ontology.MatchSpec::MatchByColEq(extra_filter=Some(ef), ..) =>
                collect_entity_col_exprs(ef, ec_reads)
              _ => ()
            }
            if norm_a.to_states.length() > 0 {
              for g in ctx.all_gates {
                if g.entity() == norm_a.target_ent &&
                  norm_a.to_states.contains(g.entered_state()) {
                  collect_entity_col_exprs(g.predicate(), ec_reads)
                }
              }
            }
          }
          for r in reach_rules {
            match rule_by_uid.get(r.uid) {
              Some(raw_r) =>
                collect_stmt_entity_col_exprs(raw_r.body(), ec_reads)
              None => ()
            }
            match r.param_expr {
              Some(pe) => collect_entity_col_exprs(pe, ec_reads)
              None => ()
            }
            match r.order {
              Some(@ontology.OrderSpec::ArgOrder(expr~)) =>
                collect_entity_col_exprs(expr, ec_reads)
              _ => ()
            }
            match r.match_spec {
              @ontology.MatchSpec::MatchByColEq(extra_filter=Some(ef), ..) =>
                collect_entity_col_exprs(ef, ec_reads)
              _ => ()
            }
            if r.to_states.length() > 0 {
              for g in ctx.all_gates {
                if g.entity() == r.target_ent &&
                  r.to_states.contains(g.entered_state()) {
                  collect_entity_col_exprs(g.predicate(), ec_reads)
                }
              }
            }
          }

          let any_batch = acts.iter().any(fn(a) { a.is_batch })

          // Check caller_policy + caller_guards (`D-08.5`)
          fn check_policy_shared(pe : @ontology.PolicyExpr) -> Bool {
            match pe {
              @ontology.PolicyExpr::AllowAll
              | @ontology.PolicyExpr::DenyAll
              | @ontology.PolicyExpr::OnlyBy(..)
              | @ontology.PolicyExpr::OnlyToExclude => true
              @ontology.PolicyExpr::Predicate(e) => {
                collect_entity_col_exprs(e, ec_reads)
                true
              }
              @ontology.PolicyExpr::And(a, b)
              | @ontology.PolicyExpr::Or(a, b) =>
                check_policy_shared(a) && check_policy_shared(b)
              @ontology.PolicyExpr::Not(inner) => check_policy_shared(inner)
              @ontology.PolicyExpr::Has(entity~, predicate~) => {
                // D.5: `Has` predicate read must be narrowed to a single root anchor in PreLockSet!
                let ap = anchor_parents.get(entity).unwrap_or([])
                let chains = root_chains_by_ent.get(entity).unwrap_or([])
                if ap.length() == 1 &&
                  is_root_anchor.contains(ap[0].parent_ent) &&
                  chains.length() == 1 &&
                  chains[0].0 == ap[0].parent_ent {
                  match
                    extract_has_fk_anchor_expr(
                      predicate,
                      entity,
                      ap[0].fk_col,
                      any_batch,
                    ) {
                    Some(anchor_expr) => {
                      // Ensure nested predicate itself has no uncovered Has/IsLive/dynamic EntityCol
                      if !check_policy_shared(predicate) {
                        return false
                      }
                      add_prelock(
                        ap[0].parent_ent,
                        PrelockRowIdSource::ExprSource(
                          expr=anchor_expr,
                          is_batch_arg=any_batch &&
                            expr_uses_arg_field(anchor_expr),
                        ),
                        true,
                      )
                      true
                    }
                    None => false
                  }
                } else {
                  false
                }
              }
              @ontology.PolicyExpr::IsLive(subject_expr~, ..) => {
                collect_entity_col_exprs(subject_expr, ec_reads)
                if expr_has_dynamic_row_dep(subject_expr) ||
                  (!any_batch && expr_uses_arg_field(subject_expr)) {
                  return false
                }
                if subject_entities.length() != 1 {
                  return false
                }
                let se = subject_entities[0]
                if !is_root_anchor.contains(se) {
                  return false
                }
                add_prelock(
                  se,
                  PrelockRowIdSource::ExprSource(
                    expr=subject_expr,
                    is_batch_arg=any_batch && expr_uses_arg_field(subject_expr),
                  ),
                  true,
                )
                true
              }
              @ontology.PolicyExpr::IsLiveEntity(
                subject_entity~,
                subject_expr~,
                ..
              ) => {
                collect_entity_col_exprs(subject_expr, ec_reads)
                if expr_has_dynamic_row_dep(subject_expr) ||
                  (!any_batch && expr_uses_arg_field(subject_expr)) {
                  return false
                }
                if !is_root_anchor.contains(subject_entity) {
                  return false
                }
                add_prelock(
                  subject_entity,
                  PrelockRowIdSource::ExprSource(
                    expr=subject_expr,
                    is_batch_arg=any_batch && expr_uses_arg_field(subject_expr),
                  ),
                  true,
                )
                true
              }
            }
          }

          for cp in collect_all_interaction_caller_policies(inter) {
            if !check_policy_shared(cp) {
              can_be_shared = false
              break
            }
          }

          // `D-03` + `N-01`: Validate effective `OutcomeSpec::Projected` row-level policies
          // STRICTLY BEFORE `for ec in ec_reads` so any `EntityCol` inside a Projected policy
          // is checked for root-anchorability & prelocked (or rejected for non-anchor children).
          if can_be_shared {
            match inter.outcome {
              @ontology.OutcomeSpec::Projected(entity~, ..) =>
                for pol in effective_projected_policies(all_policies, entity) {
                  if !check_policy_shared(pol.predicate) {
                    can_be_shared = false
                    break
                  }
                  match pol.mode {
                    @ontology.PolicyMode::OnlyBy(col~) =>
                      if !check_policy_shared(
                          @ontology.PolicyExpr::OnlyBy(col~),
                        ) {
                        can_be_shared = false
                        break
                      }
                    _ => ()
                  }
                }
              _ => ()
            }
          }

          // Validate every collected `EntityCol(ent, row_id_expr, col)` (`D-08.5`, `N-04`)
          if can_be_shared {
            for ec in ec_reads {
              let ec_ent = ec.0
              let re = ec.1
              if expr_has_dynamic_row_dep(re) ||
                (!any_batch && expr_uses_arg_field(re)) {
                can_be_shared = false
                break
              }
              if is_root_anchor.contains(ec_ent) {
                add_prelock(
                  ec_ent,
                  PrelockRowIdSource::ExprSource(
                    expr=re,
                    is_batch_arg=any_batch && expr_uses_arg_field(re),
                  ),
                  true,
                )
              } else {
                // `N-04`: non-anchor child table MUST NOT be prelocked ahead of its anchor!
                can_be_shared = false
                break
              }
            }
          }

          // Check OutcomeSpec::Projected references an entity mutated by this interaction
          // (`DEF-M03-S1-01`: never satisfy via unrelated `caller_policy`/`EntityCol` prelock)
          if can_be_shared {
            match inter.outcome {
              @ontology.OutcomeSpec::Projected(entity~, cols~) => {
                let mut ok_ent = false
                for a in acts {
                  if a.target_ent == entity {
                    ok_ent = true
                    break
                  }
                }
                if !ok_ent {
                  for r in reach_rules {
                    if r.target_ent == entity {
                      ok_ent = true
                      break
                    }
                  }
                }
                if !ok_ent {
                  can_be_shared = false
                } else {
                  for pcol in cols {
                    if pcol.entity() != entity {
                      can_be_shared = false
                      break
                    }
                  }
                }
              }
              _ => ()
            }
          }
        }

        // Check (e): verify all reachable cascades & IVM refreshes stay strictly within held anchors
        // (`D-08.3`, `D-08.4`, `D-08.6`, `DEF-M03-S1-01`)
        if can_be_shared {
          for r in reach_rules {
            match r.match_spec {
              @ontology.MatchSpec::MatchSelf => ()
              @ontology.MatchSpec::MatchUpFk(fk_col~, parent_ref_col~) => {
                // Upward FK cascade `cause_ent -> target_ent`: safe ONLY if `(fk_col, target_ent)`
                // is an immutable non-null anchor parent of `cause_ent`, `target_ent` is not
                // simultaneously born, and every root chain of `target_ent` is action-locked
                // (never borrowed from an unrelated `caller_policy`/`EntityCol` prelock).
                let mut parent_covered = false
                if parent_ref_col == "id" &&
                  is_anchor_parent(r.cause_ent, fk_col, r.target_ent) &&
                  !acts_birthing_ent.contains(r.target_ent) {
                  let chains = root_chains_by_ent
                    .get(r.target_ent)
                    .unwrap_or([])
                  if chains.length() > 0 {
                    parent_covered = true
                    for ch in chains {
                      if !action_locked_roots.contains(ch.0) ||
                        root_pure_born_ents.contains(ch.0) {
                        parent_covered = false
                        break
                      }
                    }
                  }
                }
                if !parent_covered {
                  can_be_shared = false
                  break
                }
              }
              @ontology.MatchSpec::MatchByColEq(
                target_col~,
                scalar=@ontology.ScalarRef::CausePkScalar,
                ..
              ) => {
                // Downward fan-out `cause_ent -> target_ent` (`DEF-M03-S1-01` Probe 3):
                // safe ONLY if `cause_ent` is an action-locked root anchor (NOT pure `MatchBorn`
                // and NEVER borrowed from an unrelated `caller_policy`/`EntityCol` prelock) AND
                // `target_ent` has ONLY `cause_ent` via `target_col` as its anchor!
                let ap = anchor_parents.get(r.target_ent).unwrap_or([])
                let chains = root_chains_by_ent.get(r.target_ent).unwrap_or([])
                if !(is_root_anchor.contains(r.cause_ent) &&
                  action_locked_roots.contains(r.cause_ent) &&
                  !root_pure_born_ents.contains(r.cause_ent) &&
                  ap.length() == 1 &&
                  ap[0].fk_col == target_col &&
                  ap[0].parent_ent == r.cause_ent &&
                  chains.length() == 1 &&
                  chains[0].0 == r.cause_ent) {
                  can_be_shared = false
                  break
                }
              }
              _ => {
                can_be_shared = false
                break
              }
            }
          }
        }

        // Verify all IVM & Lookup refreshes triggered by writes in `i` (`D-08.6`, `DEF-M03-S1-01`)
        if can_be_shared {
          let i_all_decls : Array[NormDecl] = []
          for a in acts {
            i_all_decls.push(a)
          }
          for r in reach_rules {
            i_all_decls.push(r)
          }
          let i_written_ents : Map[String, Bool] = Map([])
          let i_born_ents : Map[String, Bool] = Map([])
          for d in i_all_decls {
            i_written_ents[d.target_ent] = true
            if d.pure_born() || d.key_or_born() {
              i_born_ents[d.target_ent] = true
            }
          }
          for col_ref, def in ctx.derived_defs {
            let host_ent = col_ref.entity
            match def {
              @ontology.DerivedDef::SameRowScalar(..) => ()
              @ontology.DerivedDef::GroupAggregate(
                source_entity~,
                group_by_fks~,
                ..
              )
              | @ontology.DerivedDef::Extremum(
                source_entity~,
                group_by_fks~,
                ..
              ) =>
                if i_written_ents.contains(source_entity) {
                  if group_by_fks.length() != 1 ||
                    group_by_fks[0].parent_ref_col != "id" ||
                    !is_anchor_parent(
                      source_entity,
                      group_by_fks[0].child_fk_col,
                      host_ent,
                    ) ||
                    i_born_ents.contains(host_ent) {
                    can_be_shared = false
                    break
                  }
                  let chains = root_chains_by_ent.get(host_ent).unwrap_or([])
                  if chains.length() == 0 {
                    can_be_shared = false
                    break
                  }
                  for ch in chains {
                    if !action_locked_roots.contains(ch.0) ||
                      root_pure_born_ents.contains(ch.0) {
                      can_be_shared = false
                      break
                    }
                  }
                }
              @ontology.DerivedDef::KeyedProjection(
                source_entity~,
                extra_sources~,
                ..
              ) => {
                let mut hit = i_written_ents.contains(source_entity)
                if !hit {
                  for es in extra_sources {
                    if i_written_ents.contains(es.source_entity) {
                      hit = true
                      break
                    }
                  }
                }
                if hit {
                  // KeyedProjection hosts have synthetic keys & implicit delete-zero; Fail-Closed Exclusive
                  can_be_shared = false
                  break
                }
              }
              @ontology.DerivedDef::Lookup(
                pointer_fk~,
                target_entity~,
                target_col~,
              ) => {
                let ptr_cr = @ontology.ColRef::new(
                  host_ent,
                  pointer_fk.child_fk_col,
                )
                let tgt_cr = @ontology.ColRef::new(target_entity, target_col)
                let pref_cr = @ontology.ColRef::new(
                  target_entity,
                  pointer_fk.parent_ref_col,
                )
                // Forward Lookup refresh (`DEF-M03-S1-01` Probes 1 & 2, E4 / D.6):
                // EVERY action writing/birthing `ptr_cr` must have explicitly resolved its exact
                // `pointer_fk` expression(s) into `prelock_sources[target_entity]`, and NO cascade
                // rule may mutate `ptr_cr` or birth `host_ent`.
                if ctx.lookup_forward_active.get(col_ref).unwrap_or(true) &&
                  (
                    node_writes[u].contains(ptr_cr) ||
                    i_born_ents.contains(host_ent)
                  ) {
                  let mut fwd_ok = true
                  for r in reach_rules {
                    if r.target_ent == host_ent &&
                      (
                        r.w_cols.contains(ptr_cr) ||
                        r.fact_init_cols.contains(ptr_cr) ||
                        r.pure_born() ||
                        r.key_or_born()
                      ) {
                      fwd_ok = false
                      break
                    }
                  }
                  if fwd_ok {
                    let mut matched_writer = false
                    for a_idx = 0; a_idx < acts.length(); a_idx = a_idx + 1 {
                      let a = acts[a_idx]
                      if a.target_ent == host_ent &&
                        (
                          a.w_cols.contains(ptr_cr) ||
                          a.fact_init_cols.contains(ptr_cr) ||
                          a.pure_born() ||
                          a.key_or_born()
                        ) {
                        matched_writer = true
                        if !resolved_action_lookup_fwd.contains(
                            (a_idx, col_ref),
                          ) {
                          fwd_ok = false
                          break
                        }
                      }
                    }
                    if !matched_writer {
                      fwd_ok = false
                    }
                  }
                  if !fwd_ok {
                    can_be_shared = false
                    break
                  }
                }
                // Reverse Lookup refresh (`DEF-M03-S1-01` Probe 4):
                // target modifies target_col/parent_ref or births/deletes target ->
                // safe as Shared ONLY if `target_entity` is an action-locked root anchor (NOT
                // pure `MatchBorn` and NEVER borrowed from an unrelated `caller_policy` prelock)
                // AND `host_ent` is exclusively anchored to `target_entity` via immutable non-null FK!
                if ctx.lookup_reverse_active.get(col_ref).unwrap_or(true) &&
                  (
                    node_writes[u].contains(tgt_cr) ||
                    node_writes[u].contains(pref_cr) ||
                    i_born_ents.contains(target_entity)
                  ) {
                  let ap = anchor_parents.get(host_ent).unwrap_or([])
                  let chains = root_chains_by_ent.get(host_ent).unwrap_or([])
                  if !(is_root_anchor.contains(target_entity) &&
                    action_locked_roots.contains(target_entity) &&
                    !root_pure_born_ents.contains(target_entity) &&
                    ap.length() == 1 &&
                    ap[0].fk_col == pointer_fk.child_fk_col &&
                    ap[0].parent_ent == target_entity &&
                    chains.length() == 1 &&
                    chains[0].0 == target_entity) {
                    can_be_shared = false
                    break
                  }
                }
              }
            }
            if !can_be_shared {
              break
            }
          }

          // D.4: verify every deletable FK parent of any written/born child is action-locked via
          // an immutable non-null anchor link (never borrowed from unrelated `caller_policy` prelock)
          if can_be_shared {
            for we, _ in i_written_ents {
              match ctx.entities.get(we) {
                Some(spec) =>
                  for fk in spec.foreign_keys() {
                    if deletable.contains(fk.target_entity) {
                      if !is_anchor_parent(
                          we,
                          fk.child_fk_col,
                          fk.target_entity,
                        ) ||
                        i_born_ents.contains(fk.target_entity) {
                        can_be_shared = false
                        break
                      }
                      let chains = root_chains_by_ent
                        .get(fk.target_entity)
                        .unwrap_or([])
                      if chains.length() == 0 {
                        can_be_shared = false
                        break
                      }
                      for ch in chains {
                        if !action_locked_roots.contains(ch.0) ||
                          root_pure_born_ents.contains(ch.0) {
                          can_be_shared = false
                          break
                        }
                      }
                      if !can_be_shared {
                        break
                      }
                    }
                  }
                None => ()
              }
              if !can_be_shared {
                break
              }
            }
          }
        }

        // Check (f): `N-04` static order verification & build `G_tbl`-sorted `UnifiedPrelockSpec` list
        if can_be_shared {
          let prelock_ents : Array[String] = []
          for pe, _ in prelock_sources {
            // `N-04`: verify no prelocked entity is a non-anchor child placed ahead of its anchor
            if !is_root_anchor.contains(pe) {
              can_be_shared = false
              break
            }
            for lk in anchor_parents.get(pe).unwrap_or([]) {
              let ord_pe = lock_order_by_ent.get(pe).unwrap_or(0)
              let ord_par = lock_order_by_ent.get(lk.parent_ent).unwrap_or(0)
              if ord_pe < ord_par {
                can_be_shared = false
                break
              }
            }
            if !can_be_shared {
              break
            }
            prelock_ents.push(pe)
          }

          if can_be_shared {
            prelock_ents.sort_by(fn(a, b) {
              let oa = lock_order_by_ent.get(a).unwrap_or(0)
              let ob = lock_order_by_ent.get(b).unwrap_or(0)
              if oa != ob {
                oa.compare(ob)
              } else {
                a.lexical_compare(b)
              }
            })

            // Single-row zero-extra-lock protection (`D-07.4`, `phase3_r2_b03_b04_deadlock_test:641-652`):
            // Skip redundant `OrderedLateralLock` when interaction is a pure single-entity,
            // single-row, zero-cascade, zero-IVM, zero-caller-policy, zero-deletable-FK,
            // zero-cross-row-read, non-MatchKeyOrBorn write whose PreLockSet has <= 1 entry (itself).
            let mut skip_redundant_prelock = false
            if acts.length() == 1 &&
              interaction_layers[i].length() == 1 &&
              reach_rules.length() == 0 &&
              !acts[0].is_batch &&
              !acts[0].key_or_born() &&
              !inter.reverify_caller_in_tx &&
              collect_all_interaction_caller_policies(inter).length() == 0 &&
              !projected_has_cross_row_policy(
                ctx,
                subject_entities,
                all_policies,
                inter,
                acts[0].target_ent,
              ) &&
              !used_child_rev_lookup &&
              !cross_table_ivm_entities.contains(acts[0].target_ent) &&
              !has_deletable_outgoing_fk.contains(acts[0].target_ent) &&
              !stmt_has_cross_row_read(
                inter.actions[0].body(),
                acts[0].target_ent,
              ) &&
              (
                prelock_ents.length() == 0 ||
                (
                  prelock_ents.length() == 1 &&
                  prelock_ents[0] == acts[0].target_ent &&
                  prelock_sources.get(prelock_ents[0]).unwrap_or([]).length() <=
                  1
                )
              ) {
              let mut has_gate_cross = false
              for g in ctx.all_gates {
                if g.entity() == acts[0].target_ent &&
                  acts[0].to_states.contains(g.entered_state()) &&
                  @ontology.expr_has_cross_row_or_entity_read(
                    g.predicate(),
                    acts[0].target_ent,
                  ) {
                  has_gate_cross = true
                  break
                }
              }
              let mut has_param_or_order_cross = false
              match acts[0].param_expr {
                Some(pe) =>
                  if @ontology.expr_has_cross_row_or_entity_read(
                      pe,
                      acts[0].target_ent,
                    ) {
                    has_param_or_order_cross = true
                  }
                None => ()
              }
              match acts[0].order {
                Some(@ontology.OrderSpec::ArgOrder(expr~)) =>
                  if @ontology.expr_has_cross_row_or_entity_read(
                      expr,
                      acts[0].target_ent,
                    ) {
                    has_param_or_order_cross = true
                  }
                _ => ()
              }
              match acts[0].match_spec {
                @ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  extra_filter=Some(ef),
                  ..
                ) =>
                  if @ontology.expr_has_cross_row_or_entity_read(
                      ef,
                      acts[0].target_ent,
                    ) {
                    has_param_or_order_cross = true
                  }
                @ontology.MatchSpec::MatchByColEq(target_col~, ..) =>
                  if target_col != "id" {
                    has_param_or_order_cross = true
                  }
                _ => ()
              }
              if !has_gate_cross && !has_param_or_order_cross {
                skip_redundant_prelock = true
              }
            }

            let specs : Array[UnifiedPrelockSpec] = []
            if !skip_redundant_prelock {
              for pe in prelock_ents {
                let srcs = prelock_sources.get(pe).unwrap_or([])
                let esc = prelock_escalate.get(pe).unwrap_or(false)
                let strength = if deletable.contains(pe) {
                  PrelockStrength::ForUpdate
                } else {
                  PrelockStrength::ForNoKeyUpdate
                }
                specs.push({
                  entity: pe,
                  lock_order: lock_order_by_ent.get(pe).unwrap_or(0),
                  strength,
                  row_id_sources: ReadOnlyArray::from_array(srcs),
                  escalate_on_missing: esc,
                })
              }
            }
            per_node_is_shared[rn_pos] = true
            per_node_prelocks[rn_pos] = specs
            shared_count = shared_count + 1
            if used_child_rev_lookup {
              group_has_child_reverse_lookup = true
            }
          }
        }

        if !can_be_shared {
          per_node_is_shared[rn_pos] = false
          per_node_prelocks[rn_pos] = []
          exclusive_count = exclusive_count + 1
        }
      }

      // D-08.5: if EVERY interaction in the group degraded to `Exclusive` (0 `Shared` interactions),
      // Fail-Closed fall back to Layer 2 (`Serializable` + SDG cycle rescue).
      if shared_count == 0 {
        whole_group_rc = false
        fail_closed_reason = Some("all_interactions_require_exclusive")
      } else {
        whole_group_rc = true
        // D-07.2 group-level 3 conditions for `NoGate`:
        // (1) strict single-anchor tree, (2) 0 `Exclusive` interactions,
        // (3) 0 root births AND 0 child-row parent-anchor reverse lookups
        //     (special trivial case: a 1-interaction isolated pure single-row MatchBorn with 0
        //      prelocks and 0 other interactions has nothing to synchronize against).
        let is_trivial_single_birth = reg_nodes.length() == 1 &&
          !group_has_kob &&
          per_node_prelocks[0].length() == 0 &&
          interaction_actions[node_regular_idx[reg_nodes[0]]].length() == 1 &&
          interaction_actions[node_regular_idx[reg_nodes[0]]][0].pure_born() &&
          interaction_reachable_rules[node_regular_idx[reg_nodes[0]]].length() ==
          0 &&
          !ctx.all_interactions[node_regular_idx[reg_nodes[0]]].reverify_caller_in_tx &&
          collect_all_interaction_caller_policies(
            ctx.all_interactions[node_regular_idx[reg_nodes[0]]],
          ).length() ==
          0 &&
          !projected_has_cross_row_policy(
            ctx,
            subject_entities,
            all_policies,
            ctx.all_interactions[node_regular_idx[reg_nodes[0]]],
            interaction_actions[node_regular_idx[reg_nodes[0]]][0].target_ent,
          )
        // Plan 1A (`D-01`): any conflict group containing an interaction with
        // `allow_external_receipt == true` MUST allocate `"_Gate_Group_<gid>"` (never `NoGate`)
        // so `Engine::settle_external_receipt` can acquire `EXCLUSIVE` group gate BEFORE
        // `"_CausalRoot_"` UPSERT freezes its `SERIALIZABLE` snapshot.
        let mut group_has_external_receipt = false
        for u in reg_nodes {
          let i = node_regular_idx[u]
          if ctx.all_interactions[i].allow_external_receipt {
            group_has_external_receipt = true
            break
          }
        }
        let use_no_gate = is_single_anchor_tree &&
          exclusive_count == 0 &&
          !group_has_child_reverse_lookup &&
          !group_has_external_receipt &&
          (!group_has_root_birth || is_trivial_single_birth)

        let group_gate_id_opt : Int64? = if use_no_gate {
          None
        } else {
          let g = next_group_gate_id
          next_group_gate_id = next_group_gate_id + 1L
          Some(g)
        }

        for rn_pos = 0; rn_pos < reg_nodes.length(); rn_pos = rn_pos + 1 {
          let u = reg_nodes[rn_pos]
          let i = node_regular_idx[u]
          let mode = match group_gate_id_opt {
            None => GroupGateMode::NoGate
            Some(ggid) =>
              if per_node_is_shared[rn_pos] {
                GroupGateMode::Shared(gate_id=ggid)
              } else {
                GroupGateMode::Exclusive(gate_id=ggid)
              }
          }
          // `DEF-M03-S1-02` (`D-07.3` static invariant):
          // Under `GroupGateMode::NoGate` (`ConflictGroupPlan.gate_id == None`), there is no
          // group gate table to escalate to — and `use_no_gate` has already proved zero root
          // births, zero child reverse lookups, and zero `Exclusive` interactions in the single-
          // anchor tree — so `escalate_on_missing` MUST be `false` on every `UnifiedPrelockSpec`.
          let prelocks : Array[UnifiedPrelockSpec] = match mode {
            GroupGateMode::NoGate => {
              let cleared : Array[UnifiedPrelockSpec] = []
              for pl in per_node_prelocks[rn_pos] {
                cleared.push({ ..pl, escalate_on_missing: false, })
              }
              cleared
            }
            GroupGateMode::Shared(..) | GroupGateMode::Exclusive(..) =>
              per_node_prelocks[rn_pos]
          }
          // D-11: determine whether this interaction relies on M-03-S2 runtime protocol
          let mut has_war_cycle = false
          for lp in interaction_layers[i] {
            if lp.has_cross_table_war_cycle {
              has_war_cycle = true
              break
            }
          }
          let inter = ctx.all_interactions[i]
          let acts = interaction_actions[i]
          let is_legacy_single_row_atomic = acts.length() == 1 &&
            interaction_layers[i].length() == 1 &&
            interaction_reachable_rules[i].length() == 0 &&
            !acts[0].is_batch &&
            !acts[0].key_or_born() &&
            !inter.reverify_caller_in_tx &&
            collect_all_interaction_caller_policies(inter).length() == 0 &&
            !projected_has_cross_row_policy(
              ctx,
              subject_entities,
              all_policies,
              inter,
              acts[0].target_ent,
            ) &&
            !cross_table_ivm_entities.contains(acts[0].target_ent) &&
            !has_deletable_outgoing_fk.contains(acts[0].target_ent) &&
            !stmt_has_cross_row_read(
              inter.actions[0].body(),
              acts[0].target_ent,
            ) &&
            !has_war_cycle
          let needs_step2 = mode != GroupGateMode::NoGate ||
            prelocks.length() > 0 ||
            !is_legacy_single_row_atomic

          outcomes[i] = {
            isolation: IsolationLevel::ReadCommitted,
            conflict_group_id: gid,
            group_gate_mode: mode,
            unified_prelocks: ReadOnlyArray::from_array(prelocks),
            requires_step2_runtime_protocol: needs_step2,
          }
        }

        conflict_groups.push({
          group_id: gid,
          gate_id: group_gate_id_opt,
          interactions: ReadOnlyArray::from_array(group_inter_names),
          is_single_anchor_tree,
          anchor_entities: ReadOnlyArray::from_array(root_anchors),
          whole_group_rc: true,
          has_blocking_system_entry: false,
          erasure_isolation_verified: erasure_ok,
          fail_closed_reason: None,
        })
      }
    }

    // =========================================================================
    // LAYER 2: Fail-Closed conflict group — fixed-point $G_{\text{SDG}}(C_k)$
    // dangerous cycle filter (`D-08` Second Layer, 2-cycle & 3-cycle G-SIb & self-rw)
    // =========================================================================
    if !whole_group_rc {
      let c_len = comp.length()
      let in_core : Array[Bool] = Array::make(c_len, true)

      // Determine which regular interactions in `comp` satisfy single-entity atomic write
      // eligibility (with D.4 relaxed non-deletable FK Condition 3) as Layer-2 candidates.
      for ci = 0; ci < c_len; ci = ci + 1 {
        let u = comp[ci]
        if !node_is_regular[u] || node_is_blocking_sys[u] {
          in_core[ci] = true
          continue
        }
        let i = node_regular_idx[u]
        let inter = ctx.all_interactions[i]
        // Plan 1A (`D-01`): interactions declaring `allow_external_receipt == true`
        // MUST NOT be rescued by Layer 2 into gate-less `ReadCommitted + NoGate`.
        if inter.allow_external_receipt {
          continue
        }
        let acts = interaction_actions[i]
        let layers = interaction_layers[i]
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
                Some(ef) =>
                  !@ontology.expr_has_cross_row_or_entity_read(ef, ent)
              }
            }
          _ => false
        }
        if !pk_point_match {
          continue
        }
        let mut only_own = true
        for rcol in act.effective_r_cols {
          if rcol.entity != ent {
            only_own = false
            break
          }
        }
        if !only_own || stmt_has_cross_row_read(inter.actions[0].body(), ent) {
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
          collect_policy_reads_into(
            ctx,
            subject_entities,
            cp,
            Some(ent),
            cp_reads,
          )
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
        let mut gate_cross = false
        for g in ctx.all_gates {
          if g.entity() == ent && act.to_states.contains(g.entered_state()) {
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
        if gate_cross {
          continue
        }
        if cross_table_ivm_entities.contains(ent) {
          continue
        }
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
            if !foreign &&
              projected_has_cross_row_policy(
                ctx, subject_entities, all_policies, inter, ent,
              ) {
              foreign = true
            }
            foreign
          }
          _ => false
        }
        if outcome_foreign {
          continue
        }
        // D-08.4 relaxed Condition 3: allow non-deletable FK parents; block only deletable FK conflicts
        if has_deletable_outgoing_fk.contains(ent) ||
          (deletable.contains(ent) && has_incoming_fk.contains(ent)) {
          continue
        }
        in_core[ci] = false
      }

      // Build column-level directed SDG $G_{\text{SDG}}(C_k)$ over `0 .. c_len - 1`
      let sdg_adj : Array[Array[Int32]] = Array::makei(c_len, fn(_) { [] })
      let sdg_ww : Array[Array[Bool]] = Array::makei(c_len, fn(_) {
        Array::make(c_len, false)
      })
      let sdg_rw : Array[Array[Bool]] = Array::makei(c_len, fn(_) {
        Array::make(c_len, false)
      })
      let self_rw_possible : Array[Bool] = Array::make(c_len, false)

      for a = 0; a < c_len; a = a + 1 {
        let ua = comp[a]
        if col_maps_intersect(node_reads[ua], node_writes[ua]) {
          self_rw_possible[a] = true
        }
        for b = 0; b < c_len; b = b + 1 {
          if a == b {
            continue
          }
          let ub = comp[b]
          let is_ww = col_maps_intersect(node_writes[ua], node_writes[ub])
          let is_wr = col_maps_intersect(node_writes[ua], node_reads[ub])
          let is_rw = col_maps_intersect(node_reads[ua], node_writes[ub])
          sdg_ww[a][b] = is_ww
          sdg_rw[a][b] = is_rw
          if is_ww || is_wr || is_rw {
            sdg_adj[a].push(b)
          }
        }
      }

      // Precompute Tarjan SCCs of $G_{\text{SDG}}(C_k)$
      let sdg_sccs = tarjan_scc_int(c_len, sdg_adj)
      let node_to_sdg_scc : Array[Int32] = Array::make(c_len, -1)
      for sid = 0; sid < sdg_sccs.length(); sid = sid + 1 {
        for v in sdg_sccs[sid] {
          node_to_sdg_scc[v] = sid
        }
      }

      // Fixed-point iteration: promote any candidate `t` not in `in_core` that:
      //   (1) has a `WW` conflict with any node currently in `in_core`, OR
      //   (2) lies in an SDG SCC intersecting `in_core` that contains `>= 2` distinct
      //       directed `rw` edges (including self-`rw` edges `(s, s)` for `s in in_core`
      //       with `R(s) ∩ W(s) != ∅`, capturing 2-cycle Write Skew & 3-cycle G-SIb).
      let mut changed = true
      while changed {
        changed = false
        for t = 0; t < c_len; t = t + 1 {
          if in_core[t] {
            continue
          }
          // Rule (1): WW conflict with current `S_k`
          let mut promote = false
          for s = 0; s < c_len; s = s + 1 {
            if in_core[s] && sdg_ww[t][s] {
              promote = true
              break
            }
          }
          // Rule (2): Direct self-`rw` 3-cycle G-SIb with a core neighbor `s in S_k`
          // (`s1 --rw--> t --wr--> s2 --rw--> s1` or `t --rw--> s1 --rw--> s2 --wr--> t`)
          if !promote {
            for s = 0; s < c_len; s = s + 1 {
              if in_core[s] && self_rw_possible[s] {
                let t_to_s = sdg_rw[t][s] ||
                  col_maps_intersect(node_writes[comp[t]], node_reads[comp[s]])
                let s_to_t = sdg_rw[s][t] ||
                  col_maps_intersect(node_writes[comp[s]], node_reads[comp[t]])
                if t_to_s && s_to_t && (sdg_rw[t][s] || sdg_rw[s][t]) {
                  promote = true
                  break
                }
              }
            }
          }
          // Rule (3): Dangerous cycle in $G_{\text{SDG}}(C_k)$ through `t` & `S_k` with
          // `>= 2` distinct non-self `rw` edges (captures 2-cycle Write Skew & k-cycle G-SIb
          // without spuriously counting unrelated self-`rw` loops attached only via `ww`).
          if !promote {
            let sid = node_to_sdg_scc[t]
            let members = sdg_sccs[sid]
            let mut has_core_in_scc = false
            for m in members {
              if in_core[m] {
                has_core_in_scc = true
                break
              }
            }
            if has_core_in_scc {
              let mut rw_edge_count = 0
              for m1 in members {
                for m2 in members {
                  if m1 != m2 && sdg_rw[m1][m2] {
                    rw_edge_count = rw_edge_count + 1
                  }
                }
              }
              if rw_edge_count >= 2 {
                promote = true
              }
            }
          }
          if promote {
            in_core[t] = true
            changed = true
          }
        }
      }

      for ci = 0; ci < c_len; ci = ci + 1 {
        let u = comp[ci]
        if !node_is_regular[u] {
          continue
        }
        let i = node_regular_idx[u]
        outcomes[i] = {
          isolation: if in_core[ci] {
            IsolationLevel::Serializable
          } else {
            IsolationLevel::ReadCommitted
          },
          conflict_group_id: gid,
          group_gate_mode: GroupGateMode::NoGate,
          unified_prelocks: ReadOnlyArray::from_array([]),
          requires_step2_runtime_protocol: false,
        }
      }

      conflict_groups.push({
        group_id: gid,
        gate_id: None,
        interactions: ReadOnlyArray::from_array(group_inter_names),
        is_single_anchor_tree,
        anchor_entities: ReadOnlyArray::from_array(root_anchors),
        whole_group_rc: false,
        has_blocking_system_entry: has_blocking_sys,
        erasure_isolation_verified: erasure_ok,
        fail_closed_reason,
      })
    }
  }

  // Post-construction static invariant guard (`DEF-M03-S1-02`, `D-07.3`):
  // Enforce `escalate_on_missing == true ==> group_gate_mode != GroupGateMode::NoGate`
  // AND `group_gate_mode != NoGate ==> ConflictGroupPlan.gate_id is Some(_)` across ALL
  // compiled interactions; any unexpected violation fails closed to `Serializable`.
  let group_gate_by_id : Map[Int32, Int64?] = Map([])
  for cg in conflict_groups {
    group_gate_by_id[cg.group_id] = cg.gate_id
  }
  for i = 0; i < num_int; i = i + 1 {
    let o = outcomes[i]
    let gate_opt = group_gate_by_id.get(o.conflict_group_id).unwrap_or(None)
    let mut invariant_ok = true
    match o.group_gate_mode {
      GroupGateMode::NoGate => {
        if gate_opt is Some(_) {
          invariant_ok = false
        }
        if ctx.all_interactions[i].allow_external_receipt &&
          o.isolation == IsolationLevel::ReadCommitted {
          invariant_ok = false
        }
        for pl in o.unified_prelocks {
          if pl.escalate_on_missing {
            invariant_ok = false
            break
          }
        }
      }
      GroupGateMode::Shared(gate_id~) | GroupGateMode::Exclusive(gate_id~) =>
        if gate_opt != Some(gate_id) {
          invariant_ok = false
        }
    }
    if !invariant_ok {
      outcomes[i] = {
        isolation: IsolationLevel::Serializable,
        conflict_group_id: o.conflict_group_id,
        group_gate_mode: GroupGateMode::NoGate,
        unified_prelocks: ReadOnlyArray::from_array([]),
        requires_step2_runtime_protocol: false,
      }
    }
  }

  (conflict_groups, outcomes, syn_timer_group_ids)
}
