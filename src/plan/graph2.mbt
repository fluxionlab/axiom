///|
#derive(Eq)
priv enum CascadeHop {
  SelfHop
  FkToTarget(String, String)
  FkFromTarget(String)
  ConstHop(String)
  ArbitraryHop
}

///|
fn CascadeHop::label(self : CascadeHop) -> String {
  match self {
    SelfHop => "self"
    FkToTarget(fk, pref) => "fk_to_target(\{fk}->\{pref})"
    FkFromTarget(fk) => "fk_from_target(\{fk})"
    ConstHop(pk) => "const(\{pk})"
    ArbitraryHop => "arbitrary"
  }
}

///|
priv struct CascadeEdge {
  src : TriggerNode
  dst : TriggerNode
  hop : CascadeHop
  dst_non_reentrant : Bool
}

///|
/// Computes per-`(entity, state_col, state)` non-reentrancy strictly over all declared transitions
/// (`R2-A-01`). Each target `StateRole` column `dst_col` has its own scoped state graph:
/// - `from_states` applies ONLY when `d.from_state_col == Some(dst_col)`;
/// - `valid_from_states` applies ONLY when `d.valid_from_state_col == Some(dst_col)`;
/// - when neither constrains `dst_col`, conservatively add edges from EVERY declared state
///   `s_from != s_to` in `(entity, dst_col)`.
fn compute_entity_non_reentrant_states(
  ctx : CompileCtx,
  all_decls : Array[NormDecl],
) -> Map[(String, String, String), Bool] raise PlanError {
  let state_edges : Map[(String, String), Map[String, Array[String]]] = Map([])

  for d in all_decls {
    // `R3-A-08`: For `MatchKeyOrBorn`, only `existing_to_states` can execute on an already-existing
    // row; `KeyOrBornBranch.on_born` initializes newly born rows and cannot create existing-row
    // reentrancy back-edges.
    let eff_to_states = if d.key_or_born() {
      d.existing_to_states
    } else {
      d.to_states
    }
    if eff_to_states.length() == 0 || d.pure_born() {
      continue
    }
    let ent = d.target_ent
    // Partition `eff_to_states` by each target state's owning `StateRole` column.
    let to_by_col : Map[String, Array[String]] = Map([])
    let dst_cols_order : Array[String] = []
    for ts in eff_to_states {
      match ctx.state_col_by_state.get((ent, ts)) {
        Some(dst_col) =>
          match to_by_col.get(dst_col) {
            Some(arr) => arr.push(ts)
            None => {
              to_by_col[dst_col] = [ts]
              dst_cols_order.push(dst_col)
            }
          }
        None => ()
      }
    }

    for dst_col in dst_cols_order {
      let col_to_states = to_by_col[dst_col]
      let eff_from : ReadOnlyArray[String]? = match
        (d.from_states, d.from_state_col) {
        (Some(fs), Some(fcol)) if fcol == dst_col => Some(fs)
        _ => None
      }
      let eff_valid_from : ReadOnlyArray[String]? = match
        (d.valid_from_states, d.valid_from_state_col) {
        (Some(vfs), Some(vfcol)) if vfcol == dst_col => Some(vfs)
        _ => None
      }
      let srcs : Array[String] = []
      match (eff_from, eff_valid_from) {
        (Some(fs), Some(vfs)) => {
          let vf_set : Map[String, Bool] = Map([])
          for s in vfs {
            vf_set[s] = true
          }
          for s in fs {
            if vf_set.contains(s) {
              srcs.push(s)
            }
          }
        }
        (Some(fs), None) =>
          for s in fs {
            srcs.push(s)
          }
        (None, Some(vfs)) =>
          for s in vfs {
            srcs.push(s)
          }
        (None, None) => {
          let col_states = ctx.state_col_states.get((ent, dst_col))
          match col_states {
            None =>
              raise PlanError::IncompleteStateMetadataForUnrestrictedTransition(
                entity=ent,
                decl=d.name,
              )
            Some(st_map) => {
              if st_map.length() < 2 {
                raise PlanError::IncompleteStateMetadataForUnrestrictedTransition(
                  entity=ent,
                  decl=d.name,
                )
              }
              for st, _ in st_map {
                srcs.push(st)
              }
            }
          }
        }
      }

      let g = match state_edges.get((ent, dst_col)) {
        Some(existing) => existing
        None => {
          let fresh : Map[String, Array[String]] = Map([])
          state_edges[(ent, dst_col)] = fresh
          fresh
        }
      }
      for s_from in srcs {
        for s_to in col_to_states {
          if s_from != s_to {
            match g.get(s_from) {
              Some(arr) => arr.push(s_to)
              None => g[s_from] = [s_to]
            }
          }
        }
      }
    }
  }

  let result : Map[(String, String, String), Bool] = Map([])
  for key, st_map in ctx.state_col_states {
    let (ent, scol) = key
    let g = state_edges.get((ent, scol))
    for st, _ in st_map {
      let mut reentrant = false
      match g {
        Some(adj) => {
          let vis : Map[String, Bool] = Map([])
          let work : Array[String] = []
          match adj.get(st) {
            Some(nexts) =>
              for n in nexts {
                work.push(n)
              }
            None => ()
          }
          while work.length() > 0 {
            let cur = work.pop().unwrap()
            if cur == st {
              reentrant = true
              break
            }
            if !vis.contains(cur) {
              vis[cur] = true
              match adj.get(cur) {
                Some(nexts) =>
                  for n in nexts {
                    work.push(n)
                  }
                None => ()
              }
            }
          }
        }
        None => ()
      }
      result[(ent, scol, st)] = !reentrant
    }
  }
  result
}

///|
/// Flat integer-indexed Tarjan SCC decomposition (Perceus-acyclic).
fn tarjan_scc_int(n : Int32, adj : Array[Array[Int32]]) -> Array[Array[Int32]] {
  let index_ref : Ref[Int32] = Ref(0)
  let indices : Array[Int32] = Array::make(n, -1)
  let lowlink : Array[Int32] = Array::make(n, 0)
  let on_stack : Array[Bool] = Array::make(n, false)
  let stack : Array[Int32] = []
  let sccs : Array[Array[Int32]] = []

  fn strongconnect(v : Int32) -> Unit {
    let idx = index_ref.val
    index_ref.val = idx + 1
    indices[v] = idx
    lowlink[v] = idx
    stack.push(v)
    on_stack[v] = true
    for w in adj[v] {
      if indices[w] == -1 {
        strongconnect(w)
        if lowlink[w] < lowlink[v] {
          lowlink[v] = lowlink[w]
        }
      } else if on_stack[w] {
        if indices[w] < lowlink[v] {
          lowlink[v] = indices[w]
        }
      }
    }
    if lowlink[v] == indices[v] {
      let comp : Array[Int32] = []
      while true {
        let w = stack.pop().unwrap()
        on_stack[w] = false
        comp.push(w)
        if w == v {
          break
        }
      }
      sccs.push(comp)
    }
  }

  for v = 0; v < n; v = v + 1 {
    if indices[v] == -1 {
      strongconnect(v)
    }
  }
  sccs
}

///|
fn verify_scc_common_root_potential(
  ctx : CompileCtx,
  comp : Array[TriggerNode],
  internal_edges : Array[CascadeEdge],
) -> (String, Int32) raise PlanError {
  for node in comp {
    match node {
      TriggerNode::Born(entity~) => raise PlanError::BornInCascadeScc(entity~)
      TriggerNode::Enters(..) => ()
    }
  }

  for edge in internal_edges {
    if !edge.dst_non_reentrant {
      match edge.dst {
        TriggerNode::Enters(entity~, state~) =>
          raise PlanError::ReentrantStateInScc(entity~, state~)
        TriggerNode::Born(entity~) => raise PlanError::BornInCascadeScc(entity~)
      }
    }
    let u_ent = edge.src.entity()
    let v_ent = edge.dst.entity()
    if u_ent == v_ent && edge.hop != CascadeHop::SelfHop {
      raise PlanError::SelfReferentialFkInScc(
        entity=u_ent,
        hop=edge.hop.label(),
      )
    }
    match edge.hop {
      CascadeHop::SelfHop => ()
      CascadeHop::FkToTarget(fk_col, parent_ref_col) => {
        if !is_immutable_non_null_col(ctx, u_ent, fk_col) {
          raise PlanError::MutableOrNullableFkInScc(entity=u_ent, col=fk_col)
        }
        if parent_ref_col != "id" &&
          !is_valid_fk_parent_col(ctx, v_ent, parent_ref_col) {
          raise PlanError::MutableOrNullableFkInScc(
            entity=v_ent,
            col=parent_ref_col,
          )
        }
      }
      CascadeHop::FkFromTarget(fk_col) =>
        if !is_immutable_non_null_col(ctx, v_ent, fk_col) {
          raise PlanError::MutableOrNullableFkInScc(entity=v_ent, col=fk_col)
        }
      _ =>
        raise PlanError::NonFunctionalHopInScc(
          from_node=edge.src.label(),
          to_node=edge.dst.label(),
          hop=edge.hop.label(),
        )
    }
  }

  let up_adj : Map[String, Map[(String, String, String), Bool]] = Map([])
  for edge in internal_edges {
    let u_ent = edge.src.entity()
    let v_ent = edge.dst.entity()
    match edge.hop {
      CascadeHop::SelfHop => ()
      CascadeHop::FkToTarget(fk_col, parent_ref_col) => {
        let m = match up_adj.get(u_ent) {
          Some(existing) => existing
          None => {
            let fresh : Map[(String, String, String), Bool] = Map([])
            up_adj[u_ent] = fresh
            fresh
          }
        }
        m[(fk_col, v_ent, parent_ref_col)] = true
      }
      CascadeHop::FkFromTarget(fk_col) => {
        let m = match up_adj.get(v_ent) {
          Some(existing) => existing
          None => {
            let fresh : Map[(String, String, String), Bool] = Map([])
            up_adj[v_ent] = fresh
            fresh
          }
        }
        m[(fk_col, u_ent, "id")] = true
      }
      _ => ()
    }
  }

  let ent_seen : Map[String, Bool] = Map([])
  let scc_entities : Array[String] = []
  for node in comp {
    let e = node.entity()
    if !ent_seen.contains(e) {
      ent_seen[e] = true
      scc_entities.push(e)
    }
  }
  scc_entities.sort()

  for ent in scc_entities {
    match up_adj.get(ent) {
      Some(m) =>
        if m.length() > 1 {
          raise PlanError::MultiParentFkBranchInScc(entity=ent)
        }
      None => ()
    }
  }

  let roots : Array[String] = []
  for ent in scc_entities {
    match up_adj.get(ent) {
      None => roots.push(ent)
      Some(m) => if m.length() == 0 { roots.push(ent) }
    }
  }
  if roots.length() != 1 {
    raise PlanError::NoUniqueCommonRootInScc(
      roots=ReadOnlyArray::from_array(roots),
    )
  }
  let root_ent = roots[0]

  let pi_ent : Map[String, Array[(String, String, String, String)]] = Map([])
  for ent in scc_entities {
    let chain : Array[(String, String, String, String)] = []
    let mut cur = ent
    let seen : Map[String, Bool] = Map([])
    seen[cur] = true
    while true {
      match up_adj.get(cur) {
        None => break
        Some(m) => {
          if m.length() == 0 {
            break
          }
          let mut next_fk = ""
          let mut next_parent = ""
          let mut next_parent_ref = ""
          for triple, _ in m {
            next_fk = triple.0
            next_parent = triple.1
            next_parent_ref = triple.2
            break
          }
          chain.push((cur, next_fk, next_parent, next_parent_ref))
          if seen.contains(next_parent) {
            raise PlanError::EntityFkCycleInScc(entity=next_parent)
          }
          seen[next_parent] = true
          cur = next_parent
        }
      }
    }
    if cur != root_ent {
      raise PlanError::DisconnectedRootInScc(entity=ent, root=root_ent)
    }
    pi_ent[ent] = chain
  }

  fn chains_equal(
    a : Array[(String, String, String, String)],
    b : Array[(String, String, String, String)],
  ) -> Bool {
    if a.length() != b.length() {
      return false
    }
    for i = 0; i < a.length(); i = i + 1 {
      if a[i] != b[i] {
        return false
      }
    }
    true
  }

  fn chain_cons_equals(
    head : (String, String, String, String),
    tail : Array[(String, String, String, String)],
    whole : Array[(String, String, String, String)],
  ) -> Bool {
    if whole.length() != tail.length() + 1 {
      return false
    }
    if whole[0] != head {
      return false
    }
    for i = 0; i < tail.length(); i = i + 1 {
      if whole[i + 1] != tail[i] {
        return false
      }
    }
    true
  }

  for edge in internal_edges {
    let u_ent = edge.src.entity()
    let v_ent = edge.dst.entity()
    let pu = pi_ent[u_ent]
    let pv = pi_ent[v_ent]
    let ok = match edge.hop {
      CascadeHop::SelfHop => chains_equal(pu, pv)
      CascadeHop::FkToTarget(fk_col, parent_ref_col) =>
        chain_cons_equals((u_ent, fk_col, v_ent, parent_ref_col), pv, pu)
      CascadeHop::FkFromTarget(fk_col) =>
        chain_cons_equals((v_ent, fk_col, u_ent, "id"), pu, pv)
      _ => false
    }
    if !ok {
      raise PlanError::PotentialInvarianceViolated(
        from_node=edge.src.label(),
        to_node=edge.dst.label(),
      )
    }
  }

  let depth_counts : Map[Int32, Int32] = Map([])
  let mut max_depth = 0
  for node in comp {
    let d = pi_ent[node.entity()].length()
    let prev = depth_counts.get(d).unwrap_or(0)
    depth_counts[d] = prev + 1
    if d > max_depth {
      max_depth = d
    }
  }

  // Checked Int64 bottom-up inductive bound: B_{D+1} = 0, B_d = k_d + (k_d + 1) * B_{d+1}.
  let int64_max : Int64 = 9223372036854775807L
  let limit64 : Int64 = MAX_COMPILED_CASCADE_LAYERS.to_int64()
  let mut bound : Int64 = 0L
  for d = max_depth; d >= 0; d = d - 1 {
    let kd = depth_counts.get(d).unwrap_or(0).to_int64()
    let mult = kd + 1L
    if bound > (int64_max - kd) / mult {
      raise PlanError::CascadeBoundOverflow
    }
    bound = kd + mult * bound
    if bound > limit64 {
      raise PlanError::CascadeBoundExceedsLimit(
        bound=bound.to_int(),
        limit=MAX_COMPILED_CASCADE_LAYERS,
      )
    }
  }
  let final_b0 = if bound < 1L { 1 } else { bound.to_int() }
  (root_ent, final_b0)
}

///|
fn build_and_validate_graph2(
  ctx : CompileCtx,
  all_decls : Array[NormDecl],
  rule_decls : Array[NormDecl],
) -> (CascadeGraphPlan, Array[CascadeSccInfo]) raise PlanError {
  let non_reentrant = compute_entity_non_reentrant_states(ctx, all_decls)
  let edges : Array[CascadeEdge] = []

  for r in rule_decls {
    let u = r.cause_trigger_node()
    let hop = match r.match_spec {
      @ontology.MatchSpec::MatchSelf => CascadeHop::SelfHop
      @ontology.MatchSpec::MatchUpFk(fk_col~, parent_ref_col~) =>
        CascadeHop::FkToTarget(fk_col, parent_ref_col)
      @ontology.MatchSpec::MatchByColEq(
        target_col~,
        scalar=@ontology.ScalarRef::CausePkScalar,
        ..
      ) => CascadeHop::FkFromTarget(target_col)
      @ontology.MatchSpec::MatchConst(const_pk~) =>
        CascadeHop::ConstHop(const_pk)
      _ => CascadeHop::ArbitraryHop
    }

    if r.pure_born() || r.key_or_born() {
      let b_node = TriggerNode::Born(entity=r.target_ent)
      edges.push({ src: u, dst: b_node, hop, dst_non_reentrant: false, })
      for ts in r.born_to_states {
        let v = TriggerNode::Enters(entity=r.target_ent, state=ts)
        let nr = match ctx.state_col_by_state.get((r.target_ent, ts)) {
          Some(scol) =>
            non_reentrant.get((r.target_ent, scol, ts)).unwrap_or(true)
          None => true
        }
        edges.push({
          src: b_node,
          dst: v,
          hop: CascadeHop::SelfHop,
          dst_non_reentrant: nr,
        })
      }
      if r.key_or_born() {
        for ts in r.existing_to_states {
          let v = TriggerNode::Enters(entity=r.target_ent, state=ts)
          let nr = match ctx.state_col_by_state.get((r.target_ent, ts)) {
            Some(scol) =>
              non_reentrant.get((r.target_ent, scol, ts)).unwrap_or(true)
            None => true
          }
          edges.push({ src: u, dst: v, hop, dst_non_reentrant: nr, })
        }
      }
    } else {
      for ts in r.to_states {
        let v = TriggerNode::Enters(entity=r.target_ent, state=ts)
        let nr = match ctx.state_col_by_state.get((r.target_ent, ts)) {
          Some(scol) =>
            non_reentrant.get((r.target_ent, scol, ts)).unwrap_or(true)
          None => true
        }
        edges.push({ src: u, dst: v, hop, dst_non_reentrant: nr, })
      }
    }
  }

  if edges.length() == 0 {
    let empty_plan : CascadeGraphPlan = {
      max_layers: 1,
      sccs: ReadOnlyArray::from_array([]),
      total_static_checks_visited: 0,
    }
    return (empty_plan, [])
  }

  let node_seen : Map[TriggerNode, Bool] = Map([])
  let nodes : Array[TriggerNode] = []
  for e in edges {
    if !node_seen.contains(e.src) {
      node_seen[e.src] = true
      nodes.push(e.src)
    }
    if !node_seen.contains(e.dst) {
      node_seen[e.dst] = true
      nodes.push(e.dst)
    }
  }
  nodes.sort()

  let node_to_idx : Map[TriggerNode, Int32] = Map([])
  for i = 0; i < nodes.length(); i = i + 1 {
    node_to_idx[nodes[i]] = i
  }

  let adj : Array[Array[Int32]] = Array::makei(nodes.length(), fn(_) { [] })
  let out_edges : Array[Array[CascadeEdge]] = Array::makei(nodes.length(), fn(
    _,
  ) {
    []
  })
  for e in edges {
    let si = node_to_idx[e.src]
    let di = node_to_idx[e.dst]
    adj[si].push(di)
    out_edges[si].push(e)
  }

  let raw_sccs = tarjan_scc_int(nodes.length(), adj)
  let node_to_scc : Array[Int32] = Array::make(nodes.length(), -1)
  let scc_bounds : Array[Int32] = []
  let scc_infos : Array[CascadeSccInfo] = []

  for cid = 0; cid < raw_sccs.length(); cid = cid + 1 {
    let comp_ids = raw_sccs[cid]
    let comp_set : Map[Int32, Bool] = Map([])
    let comp_nodes : Array[TriggerNode] = []
    for nid in comp_ids {
      node_to_scc[nid] = cid
      comp_set[nid] = true
      comp_nodes.push(nodes[nid])
    }
    comp_nodes.sort()

    let internal_edges : Array[CascadeEdge] = []
    for nid in comp_ids {
      for e in out_edges[nid] {
        let di = node_to_idx[e.dst]
        if comp_set.contains(di) {
          internal_edges.push(e)
        }
      }
    }

    if comp_nodes.length() == 1 && internal_edges.length() == 0 {
      scc_bounds.push(1)
      scc_infos.push({
        scc_id: cid,
        nodes: ReadOnlyArray::from_array(comp_nodes),
        is_nontrivial: false,
        common_root: None,
        layer_bound: 1,
        has_intra_down: false,
      })
    } else {
      let (root_ent, b0) = verify_scc_common_root_potential(
        ctx, comp_nodes, internal_edges,
      )
      let comp_node_set : Map[TriggerNode, Bool] = Map([])
      for cn in comp_nodes {
        comp_node_set[cn] = true
      }
      let mut has_down = false
      for r in rule_decls {
        if comp_node_set.contains(r.cause_trigger_node()) &&
          r.target_mult(ctx) == Multiplicity::Many {
          for tn in r.emitted_trigger_nodes() {
            if comp_node_set.contains(tn) {
              has_down = true
              break
            }
          }
        }
        if has_down {
          break
        }
      }
      scc_bounds.push(b0)
      scc_infos.push({
        scc_id: cid,
        nodes: ReadOnlyArray::from_array(comp_nodes),
        is_nontrivial: true,
        common_root: Some(root_ent),
        layer_bound: b0,
        has_intra_down: has_down,
      })
    }
  }

  // Condensation DAG longest vertex-weighted path (Tarjan outputs reverse topological order).
  let num_sccs = raw_sccs.length()
  let cond_succs : Array[Map[Int32, Bool]] = Array::makei(num_sccs, fn(_) {
    Map([])
  })
  for e in edges {
    let cu = node_to_scc[node_to_idx[e.src]]
    let cv = node_to_scc[node_to_idx[e.dst]]
    if cu != cv {
      cond_succs[cu][cv] = true
    }
  }

  let rem_layers : Array[Int32] = Array::make(num_sccs, 0)
  let mut max_bound = 0
  for cid = 0; cid < num_sccs; cid = cid + 1 {
    let mut best_out = 0
    for nxt, _ in cond_succs[cid] {
      if rem_layers[nxt] > best_out {
        best_out = rem_layers[nxt]
      }
    }
    let cur = scc_bounds[cid] + best_out
    rem_layers[cid] = cur
    if cur > max_bound {
      max_bound = cur
    }
    if max_bound > MAX_COMPILED_CASCADE_LAYERS {
      raise PlanError::CascadeBoundExceedsLimit(
        bound=max_bound,
        limit=MAX_COMPILED_CASCADE_LAYERS,
      )
    }
  }

  let final_max = if max_bound < 1 { 1 } else { max_bound }
  let plan : CascadeGraphPlan = {
    max_layers: final_max,
    sccs: ReadOnlyArray::from_array(scc_infos),
    total_static_checks_visited: 0,
  }
  (plan, scc_infos)
}
