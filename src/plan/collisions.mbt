///|
priv struct ActiveItem {
  uid : String
  decl : NormDecl
  cause_key : TriggerNode?
  cause_mult : Multiplicity
}

///|
priv struct ExpandedItem {
  uid : String
  copy_id : Int32
  decl : NormDecl
  cause_key : TriggerNode?
  cause_mult : Multiplicity
  distinct_target_key : Bool
}

///|
#derive(Eq)
priv enum ScalarIdToken {
  ParamTok(String)
  ConstTok(String)
  CauseOneTok(TriggerNode?)
}

///|
fn static_scalar_identity(
  decl : NormDecl,
  cause_key : TriggerNode?,
  cause_mult : Multiplicity,
) -> ScalarIdToken? {
  match decl.match_spec {
    @ontology.MatchSpec::MatchByColEq(scalar~, ..) =>
      match scalar {
        @ontology.ScalarRef::ParamScalar(p) => Some(ScalarIdToken::ParamTok(p))
        @ontology.ScalarRef::ConstScalar(c) => Some(ScalarIdToken::ConstTok(c))
        @ontology.ScalarRef::CausePkScalar =>
          match cause_mult {
            Multiplicity::One => Some(ScalarIdToken::CauseOneTok(cause_key))
            Multiplicity::Many => None
          }
      }
    _ => None
  }
}

///|
fn static_neq_check_disjoint(
  ctx : CompileCtx,
  decl_a : NormDecl,
  cause_a : TriggerNode?,
  cmult_a : Multiplicity,
  decl_b : NormDecl,
  cause_b : TriggerNode?,
  cmult_b : Multiplicity,
) -> Bool {
  if decl_a.target_ent != decl_b.target_ent {
    return false
  }
  match (decl_a.match_spec, decl_b.match_spec) {
    (
      @ontology.MatchSpec::MatchByColEq(target_col=ca, ..),
      @ontology.MatchSpec::MatchByColEq(target_col=cb, ..),
    ) => {
      if ca == cb {
        return false
      }
      let ent = decl_a.target_ent
      if ctx.nullable_cols.contains(@ontology.ColRef::new(ent, ca)) ||
        ctx.nullable_cols.contains(@ontology.ColRef::new(ent, cb)) {
        return false
      }
      let has_chk = ctx.neq_checks.contains((ent, ca, cb)) ||
        ctx.neq_checks.contains((ent, cb, ca))
      if !has_chk {
        return false
      }
      match
        (
          static_scalar_identity(decl_a, cause_a, cmult_a),
          static_scalar_identity(decl_b, cause_b, cmult_b),
        ) {
        (Some(ia), Some(ib)) => ia == ib
        _ => false
      }
    }
    _ => false
  }
}

///|
fn string_sets_disjoint(
  a : ReadOnlyArray[String],
  b : ReadOnlyArray[String],
) -> Bool {
  let set_a : Map[String, Bool] = Map([])
  for s in a {
    set_a[s] = true
  }
  for s in b {
    if set_a.contains(s) {
      return false
    }
  }
  true
}

///|
fn col_sets_intersect(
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
fn derived_clash_exists(
  fa : Map[@ontology.ColRef, Bool],
  fb : Map[@ontology.ColRef, Bool],
  ra : Map[@ontology.ColRef, Bool],
  rb : Map[@ontology.ColRef, Bool],
) -> Bool {
  for col, _ in fa {
    if fb.contains(col) && (ra.contains(col) || rb.contains(col)) {
      return true
    }
  }
  false
}

///|
fn compute_layer_war_order(active : Array[ActiveItem]) -> (Bool, Array[String]) {
  // Entities written in this layer
  let ent_seen : Map[String, Bool] = Map([])
  let ent_list : Array[String] = []
  for item in active {
    let e = item.decl.target_ent
    if !ent_seen.contains(e) {
      ent_seen[e] = true
      ent_list.push(e)
    }
  }
  ent_list.sort()
  let n = ent_list.length()
  if n <= 1 {
    return (false, ent_list)
  }
  let ent_idx : Map[String, Int32] = Map([])
  for i = 0; i < n; i = i + 1 {
    ent_idx[ent_list[i]] = i
  }

  // WAR edge `reader_target -> writer_target` when a rule targeting `reader_target`
  // reads a column of `writer_target` (so `reader_target` should execute before `writer_target`
  // unless there is a cycle, in which case PG 18 sibling CTEs share statement snapshot s0).
  let adj : Array[Array[Int32]] = Array::makei(n, fn(_) { [] })
  let indeg : Array[Int32] = Array::make(n, 0)
  let edge_seen : Map[(Int32, Int32), Bool] = Map([])
  for item in active {
    let u = ent_idx[item.decl.target_ent]
    for rcol in item.decl.effective_r_cols {
      match ent_idx.get(rcol.entity) {
        Some(v) =>
          if u != v && !edge_seen.contains((u, v)) {
            edge_seen[(u, v)] = true
            adj[u].push(v)
            indeg[v] = indeg[v] + 1
          }
        None => ()
      }
    }
  }

  // Kahn's topological sort
  let ready : Array[Int32] = []
  for i = 0; i < n; i = i + 1 {
    if indeg[i] == 0 {
      ready.push(i)
    }
  }
  let ordered : Array[String] = []
  let mut cursor = 0
  while cursor < ready.length() {
    let u = ready[cursor]
    cursor = cursor + 1
    ordered.push(ent_list[u])
    for v in adj[u] {
      indeg[v] = indeg[v] - 1
      if indeg[v] == 0 {
        ready.push(v)
      }
    }
  }
  if ordered.length() < n {
    (true, ent_list)
  } else {
    (false, ordered)
  }
}

///|
fn check_abstract_layer(
  ctx : CompileCtx,
  layer_index : Int32,
  active_decls : Array[ActiveItem],
  closure_map : Map[@ontology.ColRef, Array[@ontology.ColRef]],
) -> CompiledLayerPlan raise PlanError {
  let expanded : Array[ExpandedItem] = []
  for item in active_decls {
    expanded.push({
      uid: item.uid,
      copy_id: 0,
      decl: item.decl,
      cause_key: item.cause_key,
      cause_mult: item.cause_mult,
      distinct_target_key: false,
    })
    let tmult = item.decl.target_mult(ctx)
    if tmult == Multiplicity::Many {
      expanded.push({
        uid: item.uid,
        copy_id: 1,
        decl: item.decl,
        cause_key: item.cause_key,
        cause_mult: item.cause_mult,
        distinct_target_key: true,
      })
    }
    if item.cause_mult == Multiplicity::Many {
      let inj_per_cause = match item.decl.match_spec {
        @ontology.MatchSpec::MatchSelf => true
        @ontology.MatchSpec::MatchByColEq(
          scalar=@ontology.ScalarRef::CausePkScalar,
          ..
        ) => true
        _ => false
      }
      expanded.push({
        uid: item.uid,
        copy_id: 2,
        decl: item.decl,
        cause_key: item.cause_key,
        cause_mult: item.cause_mult,
        distinct_target_key: inj_per_cause,
      })
    }
  }

  let m = expanded.length()
  let active_names_seen : Map[String, Bool] = Map([])
  let active_names : Array[String] = []
  let unique_uid_seen : Map[String, Bool] = Map([])
  let unique_decls : Array[NormDecl] = []
  for item in active_decls {
    if !active_names_seen.contains(item.decl.name) {
      active_names_seen[item.decl.name] = true
      active_names.push(item.decl.name)
    }
    if !unique_uid_seen.contains(item.decl.uid) {
      unique_uid_seen[item.decl.uid] = true
      unique_decls.push(item.decl)
    }
  }
  active_names.sort()
  let lock_footprint = ReadOnlyArray::from_array(
    compute_layer_lock_footprint(ctx, closure_map, unique_decls),
  )

  let (has_war_cycle, war_order) = compute_layer_war_order(active_decls)

  if m <= 1 {
    let set_ents : Array[String] = []
    if active_decls.length() == 1 {
      set_ents.push(active_decls[0].decl.target_ent)
    }
    return {
      layer_index,
      active_decl_names: ReadOnlyArray::from_array(active_names),
      collision_groups: ReadOnlyArray::from_array([]),
      fold_entities: ReadOnlyArray::from_array([]),
      set_entities: ReadOnlyArray::from_array(set_ents),
      mixed_fold_set_entities: ReadOnlyArray::from_array([]),
      has_cross_table_war_cycle: has_war_cycle,
      war_entity_order: ReadOnlyArray::from_array(war_order),
      lock_footprint,
    }
  }

  let w_sets : Array[Map[@ontology.ColRef, Bool]] = []
  let f_sets : Array[Map[@ontology.ColRef, Bool]] = []
  let r_sets : Array[Map[@ontology.ColRef, Bool]] = []
  let all_reads : Map[@ontology.ColRef, Bool] = Map([])

  for ex in expanded {
    let ws : Map[@ontology.ColRef, Bool] = Map([])
    let fs : Map[@ontology.ColRef, Bool] = Map([])
    let rs : Map[@ontology.ColRef, Bool] = Map([])
    for w in ex.decl.w_cols {
      ws[w] = true
      match closure_map.get(w) {
        Some(closed) =>
          for c in closed {
            fs[c] = true
          }
        None => ()
      }
    }
    for fcol in ex.decl.fact_init_cols {
      ws[fcol] = true
      match closure_map.get(fcol) {
        Some(closed) =>
          for c in closed {
            fs[c] = true
          }
        None => ()
      }
    }
    if ex.decl.pure_born() || ex.decl.key_or_born() {
      let id_cr = @ontology.ColRef::new(ex.decl.target_ent, "id")
      ws[id_cr] = true
      match closure_map.get(id_cr) {
        Some(closed) =>
          for c in closed {
            fs[c] = true
          }
        None => ()
      }
      match ctx.entities.get(ex.decl.target_ent) {
        Some(ent_spec) =>
          for cdecl in ent_spec.columns() {
            if cdecl.nullable {
              match cdecl.role {
                @ontology.ColumnRoleKind::Derived => ()
                _ => {
                  let cr = @ontology.ColRef::new(ex.decl.target_ent, cdecl.name)
                  if !ws.contains(cr) {
                    match closure_map.get(cr) {
                      Some(closed) =>
                        for c in closed {
                          fs[c] = true
                        }
                      None => ()
                    }
                  }
                }
              }
            }
          }
        None => ()
      }
    }
    if ex.decl.deletes_row {
      let id_cr = @ontology.ColRef::new(ex.decl.target_ent, "id")
      ws[id_cr] = true
      match closure_map.get(id_cr) {
        Some(closed) =>
          for c in closed {
            fs[c] = true
          }
        None => ()
      }
      match ctx.entities.get(ex.decl.target_ent) {
        Some(ent_spec) =>
          for cdecl in ent_spec.columns() {
            match cdecl.role {
              @ontology.ColumnRoleKind::Derived => ()
              _ => {
                let cr = @ontology.ColRef::new(ex.decl.target_ent, cdecl.name)
                ws[cr] = true
                match closure_map.get(cr) {
                  Some(closed) =>
                    for c in closed {
                      fs[c] = true
                    }
                  None => ()
                }
              }
            }
          }
        None => ()
      }
    }
    for r in ex.decl.effective_r_cols {
      rs[r] = true
      all_reads[r] = true
    }
    w_sets.push(ws)
    f_sets.push(fs)
    r_sets.push(rs)
  }

  // Union-find across expanded symbolic instances.
  let parent : Array[Int32] = Array::makei(m, fn(i) { i })
  fn find(x : Int32) -> Int32 {
    let mut cur = x
    while parent[cur] != cur {
      cur = parent[cur]
    }
    cur
  }

  for a = 0; a < m; a = a + 1 {
    for b = a + 1; b < m; b = b + 1 {
      let ea = expanded[a]
      let eb = expanded[b]
      let da = ea.decl
      let db = eb.decl

      let w_clash = if da.pure_born() && db.pure_born() {
        false
      } else if ea.uid == eb.uid && ea.copy_id != eb.copy_id {
        if (ea.copy_id == 0 && eb.distinct_target_key) ||
          (ea.copy_id == 1 && eb.copy_id == 2 && eb.distinct_target_key) {
          false
        } else {
          col_sets_intersect(w_sets[a], w_sets[b])
        }
      } else {
        let const_disjoint = match (da.match_spec, db.match_spec) {
          (
            @ontology.MatchSpec::MatchConst(const_pk=ca),
            @ontology.MatchSpec::MatchConst(const_pk=cb),
          ) => ca != cb
          _ => false
        }
        let from_states_disjoint = if da.target_ent == db.target_ent {
          match
            (
              da.from_state_col,
              db.from_state_col,
              da.from_states,
              db.from_states,
            ) {
            (Some(col_a), Some(col_b), Some(fa), Some(fb)) if col_a == col_b =>
              string_sets_disjoint(fa, fb)
            _ => false
          }
        } else {
          false
        }
        if const_disjoint ||
          from_states_disjoint ||
          static_neq_check_disjoint(
            ctx,
            da,
            ea.cause_key,
            ea.cause_mult,
            db,
            eb.cause_key,
            eb.cause_mult,
          ) {
          false
        } else {
          col_sets_intersect(w_sets[a], w_sets[b])
        }
      }

      let d_clash = derived_clash_exists(
        f_sets[a],
        f_sets[b],
        r_sets[a],
        r_sets[b],
      )
      if w_clash || d_clash {
        let ra = find(a)
        let rb = find(b)
        if ra != rb {
          parent[ra] = rb
        }
      }
    }
  }

  let groups_map : Map[Int32, Array[Int32]] = Map([])
  for i = 0; i < m; i = i + 1 {
    let root = find(i)
    match groups_map.get(root) {
      Some(arr) => arr.push(i)
      None => groups_map[root] = [i]
    }
  }

  let collision_groups : Array[LayerCollisionGroup] = []
  let fold_ent_set : Map[String, Bool] = Map([])
  let set_ent_set : Map[String, Bool] = Map([])

  for _, g in groups_map {
    if g.length() <= 1 {
      let ent = expanded[g[0]].decl.target_ent
      set_ent_set[ent] = true
      continue
    }

    let group_names_seen : Map[String, Bool] = Map([])
    let group_names : Array[String] = []
    for idx in g {
      let n = expanded[idx].decl.name
      if !group_names_seen.contains(n) {
        group_names_seen[n] = true
        group_names.push(n)
      }
    }
    group_names.sort()

    // Check Exemption 1: pure blind addition unobserved by any read in the entire layer.
    let mut all_pure_add = true
    let ws_g : Map[@ontology.ColRef, Bool] = Map([])
    let ps_g : Map[@ontology.ColRef, Bool] = Map([])
    let rs_g : Map[@ontology.ColRef, Bool] = Map([])
    for idx in g {
      if !expanded[idx].decl.pure_add {
        all_pure_add = false
      }
      for k, _ in w_sets[idx] {
        ws_g[k] = true
      }
      for k, _ in f_sets[idx] {
        ps_g[k] = true
      }
      for k, _ in r_sets[idx] {
        rs_g[k] = true
      }
    }
    let observed_any = col_sets_intersect(ws_g, all_reads) ||
      col_sets_intersect(ps_g, all_reads)
    if all_pure_add && !observed_any {
      collision_groups.push({
        decl_names: ReadOnlyArray::from_array(group_names),
        exempt_pure_add: true,
        exempt_shared_transition: false,
        requires_fold: false,
      })
      for idx in g {
        set_ent_set[expanded[idx].decl.target_ent] = true
      }
      continue
    }

    // Check Exemption 2: same target-owned parameterless `SharedTransition` handle on a single row.
    let first_st = expanded[g[0]].decl.shared_transition
    let mut all_same_shared = false
    match first_st {
      Some(st0) => {
        all_same_shared = true
        for idx in g {
          match expanded[idx].decl.shared_transition {
            Some(sti) =>
              if sti.handle_id != st0.handle_id {
                all_same_shared = false
                break
              }
            None => {
              all_same_shared = false
              break
            }
          }
        }
      }
      None => ()
    }
    if all_same_shared {
      let mut any_born = false
      let mut same_single_const = true
      let mut first_const : String? = None
      for idx in g {
        let d = expanded[idx].decl
        if d.pure_born() || d.key_or_born() {
          any_born = true
        }
        match d.match_spec {
          @ontology.MatchSpec::MatchConst(const_pk~) =>
            match first_const {
              None => first_const = Some(const_pk)
              Some(prev) => if prev != const_pk { same_single_const = false }
            }
          _ => same_single_const = false
        }
      }
      let same_const_row = same_single_const && first_const is Some(_)
      let no_derived_read_push = !col_sets_intersect(ps_g, rs_g)
      if !any_born && (same_const_row || no_derived_read_push) {
        collision_groups.push({
          decl_names: ReadOnlyArray::from_array(group_names),
          exempt_pure_add: false,
          exempt_shared_transition: true,
          requires_fold: true,
        })
        for idx in g {
          fold_ent_set[expanded[idx].decl.target_ent] = true
        }
        continue
      }
    }

    // Otherwise: every colliding declaration MUST declare an explicit `OrderSpec`
    // and pairwise distinct declarations must satisfy static injectivity.
    for idx in g {
      if expanded[idx].decl.order is None {
        raise PlanError::CompileNeedsOrder(
          decls=ReadOnlyArray::from_array(group_names),
          reason="missing_order_on_colliding_group",
        )
      }
    }
    for i = 0; i < g.length(); i = i + 1 {
      for j = i + 1; j < g.length(); j = j + 1 {
        let ea = expanded[g[i]]
        let eb = expanded[g[j]]
        if ea.uid == eb.uid {
          continue
        }
        let unequal_const_prio = match (ea.decl.order, eb.decl.order) {
          (
            Some(@ontology.OrderSpec::ConstOrder(pa)),
            Some(@ontology.OrderSpec::ConstOrder(pb)),
          ) => pa != pb
          _ => false
        }
        if !unequal_const_prio &&
          ea.decl.binding_ordinal == eb.decl.binding_ordinal {
          raise PlanError::CompileNeedsOrder(
            decls=ReadOnlyArray::from_array([ea.decl.name, eb.decl.name]),
            reason="non_injective_static_order",
          )
        }
      }
    }

    collision_groups.push({
      decl_names: ReadOnlyArray::from_array(group_names),
      exempt_pure_add: false,
      exempt_shared_transition: false,
      requires_fold: true,
    })
    for idx in g {
      fold_ent_set[expanded[idx].decl.target_ent] = true
    }
    ctx.listing_items.push({
      category: "fold_order",
      subject: "layer_\{layer_index}",
      detail: "ordered fold group \{group_names.length()} decls (ties broken by canonical primary key)",
    })
  }

  let fold_entities : Array[String] = []
  let set_entities : Array[String] = []
  let mixed_entities : Array[String] = []
  for e, _ in fold_ent_set {
    fold_entities.push(e)
    if set_ent_set.contains(e) {
      mixed_entities.push(e)
    }
  }
  for e, _ in set_ent_set {
    set_entities.push(e)
  }
  fold_entities.sort()
  set_entities.sort()
  mixed_entities.sort()

  {
    layer_index,
    active_decl_names: ReadOnlyArray::from_array(active_names),
    collision_groups: ReadOnlyArray::from_array(collision_groups),
    fold_entities: ReadOnlyArray::from_array(fold_entities),
    set_entities: ReadOnlyArray::from_array(set_entities),
    mixed_fold_set_entities: ReadOnlyArray::from_array(mixed_entities),
    has_cross_table_war_cycle: has_war_cycle,
    war_entity_order: ReadOnlyArray::from_array(war_order),
    lock_footprint,
  }
}

///|
fn mult_join(a : Multiplicity, b : Multiplicity) -> Multiplicity {
  match (a, b) {
    (Multiplicity::One, Multiplicity::One) => Multiplicity::One
    _ => Multiplicity::Many
  }
}

///|
fn snapshot_equals(
  a : Map[TriggerNode, Multiplicity],
  b : Map[TriggerNode, Multiplicity],
) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for k, v in a {
    match b.get(k) {
      None => return false
      Some(bv) => if bv != v { return false }
    }
  }
  true
}

///|
fn simulate_interaction_layers(
  ctx : CompileCtx,
  root_actions : Array[NormDecl],
  rule_decls : Array[NormDecl],
  scc_infos : Array[CascadeSccInfo],
  max_layers : Int32,
  closure_map : Map[@ontology.ColRef, Array[@ontology.ColRef]],
) -> (
  Array[CompiledLayerPlan],
  Int32,
  Array[String],
  Array[NormDecl],
  Array[Array[NormDecl]],
) raise PlanError {
  let layer_plans : Array[CompiledLayerPlan] = []
  let layer_decls : Array[Array[NormDecl]] = []
  let touched_ent_set : Map[String, Bool] = Map([])
  let reachable_seen : Map[String, Bool] = Map([])
  let reachable_rules : Array[NormDecl] = []
  let mut checks_visited = 0

  // Layer 0: driven strictly by schema-level `act.is_batch` (never runtime data!).
  let layer0_items : Array[ActiveItem] = []
  for act in root_actions {
    touched_ent_set[act.target_ent] = true
    let slots = if act.is_batch { [0, 1] } else { [0] }
    for _slot in slots {
      layer0_items.push({
        uid: act.uid,
        decl: act,
        cause_key: None,
        cause_mult: Multiplicity::One,
      })
    }
  }
  let l0 = check_abstract_layer(ctx, 0, layer0_items, closure_map)
  layer_plans.push(l0)
  layer_decls.push(root_actions.copy())
  checks_visited = checks_visited + 1

  if rule_decls.length() == 0 {
    let touched : Array[String] = []
    for e, _ in touched_ent_set {
      touched.push(e)
    }
    touched.sort_by(String::lexical_compare)
    return (layer_plans, checks_visited, touched, reachable_rules, layer_decls)
  }

  // Index nontrivial SCCs for dual-window saturation `(scc_one_rem, scc_many_rem)`.
  let nt_sccs : Array[CascadeSccInfo] = []
  let node_to_nt_scc : Map[TriggerNode, Int32] = Map([])
  for info in scc_infos {
    if info.is_nontrivial {
      let s_idx = nt_sccs.length()
      nt_sccs.push(info)
      for cn in info.nodes {
        node_to_nt_scc[cn] = s_idx
      }
    }
  }

  let scc_one_rem : Array[Int32] = Array::make(nt_sccs.length(), 0)
  let scc_many_rem : Array[Int32] = Array::make(nt_sccs.length(), 0)

  fn apply_external_entries_and_saturate(
    ext_entries : Map[TriggerNode, Multiplicity],
    ext_scc_decl_counts : Map[Int32, Int32],
    ext_scc_has_many : Map[Int32, Bool],
  ) -> Map[TriggerNode, Multiplicity] {
    let out : Map[TriggerNode, Multiplicity] = Map([])
    for k, v in ext_entries {
      out[k] = v
    }
    for s_idx, decl_cnt in ext_scc_decl_counts {
      if decl_cnt <= 0 {
        continue
      }
      let info = nt_sccs[s_idx]
      let b0 = info.layer_bound
      let has_many = ext_scc_has_many.contains(s_idx) || info.has_intra_down
      let was_active = scc_one_rem[s_idx] > 0
      if was_active || decl_cnt >= 2 || has_many {
        if b0 > scc_many_rem[s_idx] {
          scc_many_rem[s_idx] = b0
        }
      }
      if b0 > scc_one_rem[s_idx] {
        scc_one_rem[s_idx] = b0
      }
    }
    for s_idx = 0; s_idx < nt_sccs.length(); s_idx = s_idx + 1 {
      let info = nt_sccs[s_idx]
      if scc_many_rem[s_idx] > 0 ||
        (scc_one_rem[s_idx] > 0 && info.has_intra_down) {
        for cn in info.nodes {
          out[cn] = Multiplicity::Many
        }
      } else if scc_one_rem[s_idx] > 0 {
        let mut any_many = false
        for cn in info.nodes {
          if out.get(cn) == Some(Multiplicity::Many) {
            any_many = true
            break
          }
        }
        let cm = if any_many { Multiplicity::Many } else { Multiplicity::One }
        for cn in info.nodes {
          let prev = out.get(cn).unwrap_or(Multiplicity::One)
          out[cn] = mult_join(prev, cm)
        }
      }
    }
    out
  }

  let seed_ext : Map[TriggerNode, Multiplicity] = Map([])
  let seed_scc_counts : Map[Int32, Int32] = Map([])
  let seed_scc_many : Map[Int32, Bool] = Map([])
  for act in root_actions {
    let mult = if act.is_batch || act.target_mult(ctx) == Multiplicity::Many {
      Multiplicity::Many
    } else {
      Multiplicity::One
    }
    let entered_sccs : Map[Int32, Bool] = Map([])
    for tnode in act.emitted_trigger_nodes() {
      let next_m = if seed_ext.contains(tnode) || mult == Multiplicity::Many {
        Multiplicity::Many
      } else {
        Multiplicity::One
      }
      seed_ext[tnode] = next_m
      match node_to_nt_scc.get(tnode) {
        Some(s_dst) => entered_sccs[s_dst] = true
        None => ()
      }
    }
    for s_dst, _ in entered_sccs {
      let add = if act.is_batch { 2 } else { 1 }
      seed_scc_counts[s_dst] = seed_scc_counts.get(s_dst).unwrap_or(0) + add
      if mult == Multiplicity::Many {
        seed_scc_many[s_dst] = true
      }
    }
  }

  let mut active = apply_external_entries_and_saturate(
    seed_ext, seed_scc_counts, seed_scc_many,
  )
  let checked_exact : Array[
    (Map[TriggerNode, Multiplicity], CompiledLayerPlan, Array[NormDecl]),
  ] = []

  for step = 0; step < max_layers; step = step + 1 {
    if active.length() == 0 {
      break
    }
    let mut cached_entry : (CompiledLayerPlan, Array[NormDecl])? = None
    for entry in checked_exact {
      if snapshot_equals(active, entry.0) {
        cached_entry = Some((entry.1, entry.2))
        break
      }
    }
    match cached_entry {
      Some((prev_lp, prev_decls)) => {
        layer_plans.push({ ..prev_lp, layer_index: step + 1, })
        layer_decls.push(prev_decls)
      }
      None => {
        let layer_items : Array[ActiveItem] = []
        let step_decls : Array[NormDecl] = []
        for r in rule_decls {
          let ckey = r.cause_trigger_node()
          match active.get(ckey) {
            Some(cmult) => {
              touched_ent_set[r.target_ent] = true
              step_decls.push(r)
              layer_items.push({
                uid: r.uid,
                decl: r,
                cause_key: Some(ckey),
                cause_mult: cmult,
              })
            }
            None => ()
          }
        }
        if layer_items.length() > 0 {
          let lp = check_abstract_layer(ctx, step + 1, layer_items, closure_map)
          layer_plans.push(lp)
          layer_decls.push(step_decls)
          checks_visited = checks_visited + 1
          checked_exact.push((active, lp, step_decls))
        }
      }
    }

    for s_idx = 0; s_idx < nt_sccs.length(); s_idx = s_idx + 1 {
      if scc_one_rem[s_idx] > 0 {
        scc_one_rem[s_idx] = scc_one_rem[s_idx] - 1
      }
      if scc_many_rem[s_idx] > 0 {
        scc_many_rem[s_idx] = scc_many_rem[s_idx] - 1
      }
    }

    let nxt_ext : Map[TriggerNode, Multiplicity] = Map([])
    let nxt_scc_counts : Map[Int32, Int32] = Map([])
    let nxt_scc_many : Map[Int32, Bool] = Map([])
    for r in rule_decls {
      let ckey = r.cause_trigger_node()
      match active.get(ckey) {
        None => ()
        Some(cmult) => {
          touched_ent_set[r.target_ent] = true
          if !reachable_seen.contains(r.uid) {
            reachable_seen[r.uid] = true
            reachable_rules.push(r)
          }
          let s_src = node_to_nt_scc.get(ckey)
          let out_mult = mult_join(cmult, r.target_mult(ctx))
          let entered_sccs : Map[Int32, Bool] = Map([])
          for tnode in r.emitted_trigger_nodes() {
            let s_dst = node_to_nt_scc.get(tnode)
            match (s_src, s_dst) {
              (Some(a), Some(b)) if a == b => continue
              _ => ()
            }
            let next_m = if nxt_ext.contains(tnode) ||
              out_mult == Multiplicity::Many {
              Multiplicity::Many
            } else {
              Multiplicity::One
            }
            nxt_ext[tnode] = next_m
            match s_dst {
              Some(sd) => entered_sccs[sd] = true
              None => ()
            }
          }
          for s_dst, _ in entered_sccs {
            nxt_scc_counts[s_dst] = nxt_scc_counts.get(s_dst).unwrap_or(0) + 1
            if out_mult == Multiplicity::Many {
              nxt_scc_many[s_dst] = true
            }
          }
        }
      }
    }
    active = apply_external_entries_and_saturate(
      nxt_ext, nxt_scc_counts, nxt_scc_many,
    )
  }

  let touched : Array[String] = []
  for e, _ in touched_ent_set {
    touched.push(e)
  }
  touched.sort_by(String::lexical_compare)
  (layer_plans, checks_visited, touched, reachable_rules, layer_decls)
}
