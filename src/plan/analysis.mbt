///|
/// Builds table-level lock/write precedence graph `G_tbl` including forward cascades,
/// Lookup target version-bumps, reverse post-write Lookup/IVM refreshes, and single-table
/// self-referential reverse maintenance self-loops (`emp.mgr_id -> emp.name`).
fn build_table_write_graph(
  ctx : CompileCtx,
  rule_decls : Array[NormDecl],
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

  // Forward cascades: cause_ent -> target_ent
  for r in rule_decls {
    add_edge(r.cause_ent, r.target_ent)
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
      @ontology.DerivedDef::KeyedProjection(source_entity~, ..) =>
        if source_entity == host_ent {
          self_reverse_loop[host_ent] = true
        } else {
          add_edge(source_entity, host_ent)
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

  let raw_sccs = tarjan_scc_int(n, adj)
  let scc_infos : Array[TableSccInfo] = []
  let entity_gates : Map[String, Array[Int64]] = Map([])
  let entity_lock_ord : Array[(String, Int32)] = []

  // Sort SCCs canonically by smallest entity name for deterministic advisory_gate_id assignment.
  let canon_sccs : Array[(String, Array[String])] = []
  for comp in raw_sccs {
    let ents : Array[String] = []
    for idx in comp {
      ents.push(ctx.entity_names[idx])
    }
    ents.sort()
    canon_sccs.push((ents[0], ents))
  }
  canon_sccs.sort_by(fn(a, b) { a.0.compare(b.0) })

  let mut next_gate_id : Int64 = 10001L
  let mut lock_ord_counter = 0
  for sid = 0; sid < canon_sccs.length(); sid = sid + 1 {
    let ents = canon_sccs[sid].1
    let mut has_self_loop = false
    for e in ents {
      entity_lock_ord.push((e, lock_ord_counter))
      lock_ord_counter = lock_ord_counter + 1
      if self_reverse_loop.contains(e) {
        has_self_loop = true
      }
    }
    let needs_gate = ents.length() >= 2 || (ents.length() == 1 && has_self_loop)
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
/// Computes full write/lock footprint (direct writes + cascades + IVM/Lookup targets & hosts)
/// and derives sorted `required_scc_gates` for an interaction.
fn compute_required_scc_gates(
  ctx : CompileCtx,
  touched_entities : Array[String],
  table_graph : TableWriteGraphPlan,
  self_reverse_loop : Map[String, Bool],
) -> Array[Int64] {
  let footprint : Map[String, Bool] = Map([])
  let queue : Array[String] = []
  for e in touched_entities {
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
        | @ontology.DerivedDef::Extremum(source_entity~, ..)
        | @ontology.DerivedDef::KeyedProjection(source_entity~, ..) =>
          if source_entity == cur && !footprint.contains(host_ent) {
            footprint[host_ent] = true
            queue.push(host_ent)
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
        if (scc.entities.length() >= 2 && hit_count >= 2) ||
          (scc.entities.length() == 1 && hit_self_loop) {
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
/// Static 4-condition isolation level derivation (D-04.1):
/// Default is `Serializable`; downgrades to `ReadCommitted` ONLY when ALL 4 conditions hold:
/// 1. Single-entity, single-row immutable PK point write (`is_batch=false`, 0 cascade layers,
///    `MatchBorn` or `MatchConst` or `MatchByColEq(target_col="id")`, reads ONLY own target row).
/// 2. Zero cross-table IVM / materialized projection involvement on target entity.
/// 3. Zero DEFERRABLE foreign key involvement (neither outgoing nor incoming) on target entity.
/// 4. Zero `Serializable` predicate/gate read overlap with any column written by this interaction.
fn derive_isolation_levels(
  ctx : CompileCtx,
  interaction_actions : Array[Array[NormDecl]],
  interaction_layers : Array[Array[CompiledLayerPlan]],
) -> Array[IsolationLevel] {
  let cross_table_ivm_entities : Map[String, Bool] = Map([])
  for col_ref, def in ctx.derived_defs {
    let host_ent = col_ref.entity
    match def {
      @ontology.DerivedDef::SameRowScalar(..) => ()
      @ontology.DerivedDef::GroupAggregate(source_entity~, ..)
      | @ontology.DerivedDef::Extremum(source_entity~, ..)
      | @ontology.DerivedDef::KeyedProjection(source_entity~, ..) => {
        cross_table_ivm_entities[host_ent] = true
        cross_table_ivm_entities[source_entity] = true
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
    if acts.length() != 1 || layers.length() != 1 || inter.reverify_caller_in_tx {
      continue
    }
    let act = acts[0]
    if act.is_batch {
      continue
    }
    let ent = act.target_ent
    // Condition 1: immutable PK point operation reading only own row on single entity.
    let pk_point_match = match act.match_spec {
      @ontology.MatchSpec::MatchBorn(..) => true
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
    // Check body has no cross-row EntityCol read even on same entity.
    let body_has_cross_row = stmt_has_cross_row_read(
      inter.actions[0].body(),
      ent,
    )
    if body_has_cross_row {
      continue
    }
    // Condition 2: zero cross-table IVM involvement.
    if cross_table_ivm_entities.contains(ent) {
      continue
    }
    // Condition 3: zero DEFERRABLE FK involvement.
    if fk_entities.contains(ent) {
      continue
    }
    levels[i] = IsolationLevel::ReadCommitted
  }

  // Pass 2: Condition 4 fixpoint — any column read by a `Serializable` interaction or `gate`
  // upgrades overlapping `ReadCommitted` writers to `Serializable`.
  let mut changed = true
  while changed {
    changed = false
    let ser_reads : Map[@ontology.ColRef, Bool] = Map([])
    for cr, _ in gate_read_cols {
      ser_reads[cr] = true
    }
    for i = 0; i < num_int; i = i + 1 {
      if levels[i] == IsolationLevel::Serializable {
        for act in interaction_actions[i] {
          for rc in act.effective_r_cols {
            ser_reads[rc] = true
          }
        }
      }
    }
    for i = 0; i < num_int; i = i + 1 {
      if levels[i] == IsolationLevel::ReadCommitted {
        let mut overlaps = false
        for act in interaction_actions[i] {
          for wc in act.w_cols {
            if ser_reads.contains(wc) {
              overlaps = true
              break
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
    @ontology.TransitionStmt::Skip | @ontology.TransitionStmt::Refuse(..) =>
      false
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
/// IVM definitions, foreign keys, match predicates, queries, and internal `_Change_`.
fn synthesize_indexes(
  ctx : CompileCtx,
  all_decls : Array[NormDecl],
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
      @ontology.DerivedDef::KeyedProjection(source_entity~, key_cols~, ..) => {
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

  // 4. Query order_by and vector HNSW indexes
  for q in ctx.all_queries {
    if q.order_by.length() > 0 {
      let cols : Array[(String, @ontology.SortDir)] = []
      for ob in q.order_by {
        cols.push(ob)
      }
      cols.push(("id", @ontology.SortDir::AscNullsFirst))
      add_idx({
        name: "idx_\{q.entity}_qry_\{q.name}",
        entity: q.entity,
        cols: ReadOnlyArray::from_array(cols),
        unique: false,
        partial_where: None,
        vector_metric: None,
        reason: "query_cursor:\{q.name}",
      })
    }
    match q.nearest {
      Some(ns) =>
        add_idx({
          name: "idx_\{q.entity}_hnsw_\{ns.vector_col}",
          entity: q.entity,
          cols: ReadOnlyArray::from_array([
            (ns.vector_col, @ontology.SortDir::AscNullsFirst),
          ]),
          unique: false,
          partial_where: None,
          vector_metric: Some(ns.metric),
          reason: "query_nearest:\{q.name}",
        })
      None => ()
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
      @ontology.FieldSensitivity::Personal(..) => {
        has_personal = true
        break
      }
      _ => ()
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
  }

  out
}
