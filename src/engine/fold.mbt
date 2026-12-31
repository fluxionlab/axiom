///|
priv struct RuntimeDecl {
  name : String
  cause_ent : String
  cause_state : String
  cause_on_born : Bool
  target_ent : String
  match_spec : @ontology.MatchSpec
  from_states : ReadOnlyArray[String]?
  from_state_col : String
  valid_from_states : ReadOnlyArray[String]?
  valid_from_state_col : String
  to_states : ReadOnlyArray[String]
  transition_tag : String?
  reached_state : String?
  reached_state_col : String
  shared_handle_id : Int32?
  w_cols : Map[@ontology.ColRef, Bool]
  fact_init_cols : Map[@ontology.ColRef, Bool]
  all_w_cols : Map[@ontology.ColRef, Bool]
  f_cols : Map[@ontology.ColRef, Bool]
  r_cols : Map[@ontology.ColRef, Bool]
  pure_add : Bool
  deletes_row : Bool
  pure_born : Bool
  key_or_born : Bool
  order : @ontology.OrderSpec?
  binding_ordinal : Int32
  decl_ordinal : Int32
  is_batch : Bool
  on_zero_match_refuse : String?
  body : @ontology.TransitionStmt
}

///|
fn build_runtime_decl(
  engine : Engine,
  _uid : String,
  name : String,
  is_action : Bool,
  cause_ent : String,
  cause_state : String,
  cause_on_born : Bool,
  owner_id : Int32,
  target_ent : String,
  match_spec : @ontology.MatchSpec,
  from_states : ReadOnlyArray[String]?,
  valid_from_states : ReadOnlyArray[String]?,
  transition_tag : String?,
  reached_state : String?,
  shared_transition : @ontology.SharedTransitionSpec?,
  order : @ontology.OrderSpec?,
  binding_ordinal : Int32,
  decl_ordinal : Int32,
  is_batch : Bool,
  param_expr : @ontology.Expr?,
  body : @ontology.TransitionStmt,
  on_zero_match_refuse~ : String? = None,
) -> RuntimeDecl {
  let pure_born = match match_spec {
    @ontology.MatchSpec::MatchBorn(..) => true
    _ => false
  }
  let key_or_born = match match_spec {
    @ontology.MatchSpec::MatchKeyOrBorn(..) => true
    _ => false
  }
  let state_cols : Array[String] = engine.entity_state_cols
    .get(target_ent)
    .unwrap_or([])
  let default_state_col = state_cols.get(0).unwrap_or("state")
  let from_state_col = match from_states {
    Some(fs) if fs.length() > 0 =>
      engine.state_col_by_state
      .get((target_ent, fs[0]))
      .unwrap_or(default_state_col)
    _ => default_state_col
  }
  let valid_from_state_col = match valid_from_states {
    Some(vfs) if vfs.length() > 0 =>
      engine.state_col_by_state
      .get((target_ent, vfs[0]))
      .unwrap_or(default_state_col)
    _ => default_state_col
  }
  let reached_state_col = match reached_state {
    Some(rs) =>
      engine.state_col_by_state
      .get((target_ent, rs))
      .unwrap_or(default_state_col)
    None => default_state_col
  }
  let effects = @ontology.extract_body_effects(
    owner_id,
    target_ent,
    body,
    is_pure_born=pure_born,
    is_key_or_born=key_or_born,
    state_cols~,
  )
  let w_cols : Map[@ontology.ColRef, Bool] = Map([])
  let fact_init_cols : Map[@ontology.ColRef, Bool] = Map([])
  let all_w_cols : Map[@ontology.ColRef, Bool] = Map([])
  let f_cols : Map[@ontology.ColRef, Bool] = Map([])
  let r_cols : Map[@ontology.ColRef, Bool] = Map([])

  for wc in effects.w_cols {
    w_cols[wc] = true
    all_w_cols[wc] = true
    for fc in engine.plan.derived_graph().closure_of(wc) {
      f_cols[fc] = true
    }
  }
  for fic in effects.fact_init_cols {
    fact_init_cols[fic] = true
    all_w_cols[fic] = true
    for fc in engine.plan.derived_graph().closure_of(fic) {
      f_cols[fc] = true
    }
  }
  if pure_born || key_or_born {
    let id_cr = @ontology.ColRef::new(target_ent, "id")
    all_w_cols[id_cr] = true
    for fc in engine.plan.derived_graph().closure_of(id_cr) {
      f_cols[fc] = true
    }
    match engine.entity_map.get(target_ent) {
      Some(sp) =>
        for cdecl in sp.columns() {
          if cdecl.nullable {
            match cdecl.role {
              @ontology.ColumnRoleKind::Derived => ()
              _ => {
                let cr = @ontology.ColRef::new(target_ent, cdecl.name)
                if !all_w_cols.contains(cr) {
                  for fc in engine.plan.derived_graph().closure_of(cr) {
                    f_cols[fc] = true
                  }
                }
              }
            }
          }
        }
      None => ()
    }
  }
  if effects.deletes_row {
    let id_cr = @ontology.ColRef::new(target_ent, "id")
    all_w_cols[id_cr] = true
    for fc in engine.plan.derived_graph().closure_of(id_cr) {
      f_cols[fc] = true
    }
    match engine.entity_map.get(target_ent) {
      Some(sp) =>
        for cdecl in sp.columns() {
          match cdecl.role {
            @ontology.ColumnRoleKind::Derived => ()
            _ => {
              let cr = @ontology.ColRef::new(target_ent, cdecl.name)
              all_w_cols[cr] = true
              for fc in engine.plan.derived_graph().closure_of(cr) {
                f_cols[fc] = true
              }
            }
          }
        }
      None => ()
    }
  }
  for rc in effects.r_cols {
    r_cols[rc] = true
  }
  match match_spec {
    @ontology.MatchSpec::MatchUpFk(fk_col~, ..) =>
      if !is_action {
        r_cols[@ontology.ColRef::new(cause_ent, fk_col)] = true
      }
    @ontology.MatchSpec::MatchByColEq(target_col~, extra_filter~, ..) => {
      r_cols[@ontology.ColRef::new(target_ent, target_col)] = true
      match extra_filter {
        Some(ef) => {
          for rc in @ontology.extract_expr_reads(ef) {
            r_cols[rc] = true
          }
          if @ontology.expr_uses_target_version(ef) {
            r_cols[@ontology.ColRef::new(target_ent, "_version")] = true
          }
        }
        None => ()
      }
    }
    @ontology.MatchSpec::MatchBorn(id_expr~)
    | @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) => {
      for rc in @ontology.extract_expr_reads(id_expr) {
        r_cols[rc] = true
      }
      if @ontology.expr_uses_target_version(id_expr) {
        r_cols[@ontology.ColRef::new(target_ent, "_version")] = true
      }
    }
    _ => ()
  }
  if from_states is Some(_) || valid_from_states is Some(_) {
    for sc in state_cols {
      r_cols[@ontology.ColRef::new(target_ent, sc)] = true
    }
  }
  match order {
    Some(@ontology.OrderSpec::TargetColOrder(col~)) =>
      r_cols[@ontology.ColRef::new(target_ent, col)] = true
    Some(@ontology.OrderSpec::CauseColOrder(col~)) =>
      r_cols[@ontology.ColRef::new(cause_ent, col)] = true
    Some(@ontology.OrderSpec::ArgOrder(expr~)) => {
      for rc in @ontology.extract_expr_reads(expr) {
        r_cols[rc] = true
      }
      if @ontology.expr_uses_target_version(expr) {
        r_cols[@ontology.ColRef::new(target_ent, "_version")] = true
      }
    }
    _ => ()
  }
  match param_expr {
    Some(pe) => {
      for rc in @ontology.extract_expr_reads(pe) {
        r_cols[rc] = true
      }
      if @ontology.expr_uses_target_version(pe) {
        r_cols[@ontology.ColRef::new(target_ent, "_version")] = true
      }
    }
    None => ()
  }

  let shared_handle_id = match shared_transition {
    Some(st) => Some(st.handle_id)
    None => None
  }

  {
    name,
    cause_ent,
    cause_state,
    cause_on_born,
    target_ent,
    match_spec,
    from_states,
    from_state_col,
    valid_from_states,
    valid_from_state_col,
    to_states: effects.to_states,
    transition_tag,
    reached_state,
    reached_state_col,
    shared_handle_id,
    w_cols,
    fact_init_cols,
    all_w_cols,
    f_cols,
    r_cols,
    pure_add: effects.pure_add && !pure_born && !key_or_born,
    deletes_row: effects.deletes_row,
    pure_born,
    key_or_born,
    order,
    binding_ordinal,
    decl_ordinal,
    is_batch,
    on_zero_match_refuse,
    body,
  }
}

///|
priv struct Invocation {
  decl : RuntimeDecl
  cause_ent : String
  cause_pk : String
  target_pk : String
  payload_index : Int32
  priority : @driver.SqlValue?
  arg_fields : Map[String, @driver.SqlValue]
}

///|
#derive(Eq, Hash)
priv struct ReachedKey {
  transition_tag : String
  entity : String
  row_id : String
  target_state : String
}

///|
priv struct EmittedTrigger {
  is_born : Bool
  entity : String
  state : String
  row_id : String
}

///|
#derive(Eq)
priv struct RefusalKey {
  decl_ordinal : Int32
  decl_name : String
  branch_ordinal : Int32
  payload_index : Int32
  code : String
}

///|
impl Compare for RefusalKey with fn compare(self, other) {
  let c0 = self.decl_ordinal.compare(other.decl_ordinal)
  if c0 != 0 {
    return c0
  }
  let c1 = self.decl_name.lexical_compare(other.decl_name)
  if c1 != 0 {
    return c1
  }
  let c2 = self.branch_ordinal.compare(other.branch_ordinal)
  if c2 != 0 {
    return c2
  }
  let c3 = self.payload_index.compare(other.payload_index)
  if c3 != 0 {
    return c3
  }
  self.code.lexical_compare(other.code)
}

///|
priv struct FoldPriority {
  val : @driver.SqlValue?
}

///|
fn fold_priority_compare(a : @driver.SqlValue?, b : @driver.SqlValue?) -> Int32 {
  match (a, b) {
    (Some(va), Some(vb)) =>
      if va.is_null() && !vb.is_null() {
        1
      } else if !va.is_null() && vb.is_null() {
        -1
      } else if va.is_null() && vb.is_null() {
        0
      } else {
        sql_value_compare_semantic(va, vb)
      }
    (Some(_), None) => -1
    (None, Some(_)) => 1
    (None, None) => 0
  }
}

///|
impl Eq for FoldPriority with fn equal(self, other) {
  fold_priority_compare(self.val, other.val) == 0
}

///|
impl Compare for FoldPriority with fn compare(self, other) {
  fold_priority_compare(self.val, other.val)
}

///|
#derive(Eq)
priv struct FoldSortKey {
  priority : FoldPriority
  binding_ordinal : Int32
  decl_ordinal : Int32
  decl_name : String
  payload_index : Int32
  cause_pk : String
  target_pk : String
}

///|
impl Compare for FoldSortKey with fn compare(self, other) {
  let c0 = Compare::compare(self.priority, other.priority)
  if c0 != 0 {
    return c0
  }
  let c1 = self.binding_ordinal.compare(other.binding_ordinal)
  if c1 != 0 {
    return c1
  }
  let c2 = self.decl_ordinal.compare(other.decl_ordinal)
  if c2 != 0 {
    return c2
  }
  let c3 = self.decl_name.lexical_compare(other.decl_name)
  if c3 != 0 {
    return c3
  }
  let c4 = self.payload_index.compare(other.payload_index)
  if c4 != 0 {
    return c4
  }
  let c5 = self.cause_pk.lexical_compare(other.cause_pk)
  if c5 != 0 {
    return c5
  }
  self.target_pk.lexical_compare(other.target_pk)
}

///|
#derive(Eq)
priv struct NormOrderKey {
  priority : FoldPriority
  binding_ordinal : Int32
  decl_ordinal : Int32
  decl_name : String
  payload_index : Int32
  cause_pk : String
  target_pk : String
}

///|
impl Compare for NormOrderKey with fn compare(self, other) {
  let c0 = Compare::compare(self.priority, other.priority)
  if c0 != 0 {
    return c0
  }
  let c1 = self.binding_ordinal.compare(other.binding_ordinal)
  if c1 != 0 {
    return c1
  }
  let c2 = self.decl_ordinal.compare(other.decl_ordinal)
  if c2 != 0 {
    return c2
  }
  let c3 = self.decl_name.lexical_compare(other.decl_name)
  if c3 != 0 {
    return c3
  }
  let c4 = self.payload_index.compare(other.payload_index)
  if c4 != 0 {
    return c4
  }
  let c5 = self.cause_pk.lexical_compare(other.cause_pk)
  if c5 != 0 {
    return c5
  }
  self.target_pk.lexical_compare(other.target_pk)
}

///|
fn fold_sort_key(inv : Invocation) -> FoldSortKey {
  {
    priority: { val: inv.priority, },
    binding_ordinal: inv.decl.binding_ordinal,
    decl_ordinal: inv.decl.decl_ordinal,
    decl_name: inv.decl.name,
    payload_index: inv.payload_index,
    cause_pk: inv.cause_pk,
    target_pk: inv.target_pk,
  }
}

///|
fn norm_order_key(inv : Invocation) -> NormOrderKey {
  {
    priority: { val: inv.priority, },
    binding_ordinal: inv.decl.binding_ordinal,
    decl_ordinal: inv.decl.decl_ordinal,
    decl_name: inv.decl.name,
    payload_index: inv.payload_index,
    cause_pk: inv.cause_pk,
    target_pk: inv.target_pk,
  }
}

///|
fn string_in_ro(arr : ReadOnlyArray[String], s : String) -> Bool {
  for x in arr {
    if x == s {
      return true
    }
  }
  false
}

///|
fn string_ro_disjoint(
  a : ReadOnlyArray[String],
  b : ReadOnlyArray[String],
) -> Bool {
  for x in a {
    if string_in_ro(b, x) {
      return false
    }
  }
  true
}

///|
fn col_map_intersects(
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
fn row_col_str(row : Map[String, @driver.SqlValue]?, col : String) -> String? {
  match row {
    None => None
    Some(r) =>
      match r.get(col) {
        Some(@driver.SqlValue::Text(s)) => Some(s)
        _ => None
      }
  }
}

///|
fn allows_candidate_row(
  _engine : Engine,
  decl : RuntimeDecl,
  rid : String,
  row : Map[String, @driver.SqlValue],
  reached : Map[ReachedKey, Array[ReachedCauseRecord]],
) -> Bool {
  match decl.from_states {
    None => true
    Some(fs) => {
      let cur_st = row_col_str(Some(row), decl.from_state_col)
      match cur_st {
        Some(s) => {
          if string_in_ro(fs, s) {
            return true
          }
          // Rule 6: retain candidate if already reached in this transaction and still in reached_state
          match (decl.transition_tag, decl.reached_state) {
            (Some(tag), Some(rs)) => {
              let r_cur = row_col_str(Some(row), decl.reached_state_col)
              if r_cur == Some(rs) &&
                reached.contains({
                  transition_tag: tag,
                  entity: decl.target_ent,
                  row_id: rid,
                  target_state: rs,
                }) {
                return true
              }
            }
            _ => ()
          }
          false
        }
        None => false
      }
    }
  }
}

///|
fn instantiate_decl_against_s0(
  engine : Engine,
  s0 : MemState,
  reached : Map[ReachedKey, Array[ReachedCauseRecord]],
  decl : RuntimeDecl,
  cause_ent : String,
  cause_pk : String,
  payload_index : Int32,
  arg_fields : Map[String, @driver.SqlValue],
  input : DispatchInput,
  param_types~ : Map[String, @ontology.ColumnValueType] = Map([]),
) -> Array[Invocation] raise EngineError {
  let eval_ctx_base : EvalCtx = {
    own_ent: decl.target_ent,
    own_pk: "",
    cause_pk,
    params: input.params,
    array_params: input.array_params,
    param_types,
    arg_fields,
    caller_id: input.caller_id,
    now_ms: input.now_ms,
  }
  let s0_view : CheckedView = {
    engine,
    s0,
    base_cur: s0,
    derived_cur: s0,
    live_base_cells: Map([]),
    live_derived_cells: Map([]),
    allowed_reads: Some(decl.r_cols),
    obs_derived_reads: Map([]),
    obs_base_reads: Map([]),
  }

  let targets : Array[String] = []
  match decl.match_spec {
    @ontology.MatchSpec::MatchBorn(id_expr~) => {
      let id_v = eval_expr_checked(s0_view, id_expr, eval_ctx_base)
      match sql_value_as_string(id_v) {
        Some(id_s) => targets.push(id_s)
        None =>
          raise EngineError::InvalidParam(
            name=decl.name,
            reason="MatchBorn id_expr evaluated to NULL",
          )
      }
    }
    @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) => {
      let id_v = eval_expr_checked(s0_view, id_expr, eval_ctx_base)
      match sql_value_as_string(id_v) {
        Some(key_id) =>
          match s0.get_row(decl.target_ent, key_id) {
            Some(row_cur) =>
              if allows_candidate_row(engine, decl, key_id, row_cur, reached) {
                targets.push(key_id)
              }
            None => targets.push(key_id)
          }
        None =>
          raise EngineError::InvalidParam(
            name=decl.name,
            reason="MatchKeyOrBorn id_expr evaluated to NULL",
          )
      }
    }
    @ontology.MatchSpec::MatchConst(const_pk~) =>
      match s0.get_row(decl.target_ent, const_pk) {
        Some(row_cur) =>
          if allows_candidate_row(engine, decl, const_pk, row_cur, reached) {
            targets.push(const_pk)
          }
        None => if decl.pure_born { targets.push(const_pk) }
      }
    @ontology.MatchSpec::MatchSelf =>
      match s0.get_row(decl.target_ent, cause_pk) {
        Some(row_cur) =>
          if allows_candidate_row(engine, decl, cause_pk, row_cur, reached) {
            targets.push(cause_pk)
          }
        None => ()
      }
    @ontology.MatchSpec::MatchUpFk(fk_col~, parent_ref_col~) => {
      let fk_val = eval_cell_on_state(engine, s0, cause_ent, cause_pk, fk_col)
      if !fk_val.is_null() {
        if parent_ref_col == "id" {
          match sql_value_as_string(fk_val) {
            Some(pid) =>
              match s0.get_row(decl.target_ent, pid) {
                Some(row_cur) =>
                  if allows_candidate_row(engine, decl, pid, row_cur, reached) {
                    targets.push(pid)
                  }
                None => ()
              }
            None => ()
          }
        } else {
          for p_rid in s0.sorted_row_ids(decl.target_ent) {
            let pv = eval_cell_on_state(
              engine,
              s0,
              decl.target_ent,
              p_rid,
              parent_ref_col,
            )
            if !pv.is_null() && sql_value_eq_semantic(pv, fk_val) {
              match s0.get_row(decl.target_ent, p_rid) {
                Some(row_cur) =>
                  if allows_candidate_row(engine, decl, p_rid, row_cur, reached) {
                    targets.push(p_rid)
                  }
                None => ()
              }
            }
          }
        }
      }
    }
    @ontology.MatchSpec::MatchByColEq(target_col~, scalar~, extra_filter~) => {
      let match_val : @driver.SqlValue = match scalar {
        @ontology.ScalarRef::ParamScalar(p) =>
          input.params.get(p).unwrap_or(@driver.SqlValue::Null)
        @ontology.ScalarRef::ConstScalar(c) => @driver.SqlValue::Text(c)
        @ontology.ScalarRef::CausePkScalar => @driver.SqlValue::Text(cause_pk)
      }
      if !match_val.is_null() {
        for rid in s0.sorted_row_ids(decl.target_ent) {
          let cv = eval_cell_on_state(
            engine,
            s0,
            decl.target_ent,
            rid,
            target_col,
          )
          if cv.is_null() || !sql_value_eq_semantic(cv, match_val) {
            continue
          }
          match s0.get_row(decl.target_ent, rid) {
            None => continue
            Some(row_cur) => {
              if !allows_candidate_row(engine, decl, rid, row_cur, reached) {
                continue
              }
              match extra_filter {
                Some(ef) => {
                  let filter_ctx : EvalCtx = { ..eval_ctx_base, own_pk: rid, }
                  let fv = eval_expr_checked(s0_view, ef, filter_ctx)
                  if sql_value_as_bool(fv) != Some(true) {
                    continue
                  }
                }
                None => ()
              }
              targets.push(rid)
            }
          }
        }
      }
    }
  }

  let out : Array[Invocation] = []
  for tpk in targets {
    let prio : @driver.SqlValue? = match decl.order {
      None => None
      Some(@ontology.OrderSpec::ConstOrder(p)) => Some(@driver.SqlValue::Int(p))
      Some(@ontology.OrderSpec::TargetColOrder(col~)) =>
        Some(eval_cell_on_state(engine, s0, decl.target_ent, tpk, col))
      Some(@ontology.OrderSpec::CauseColOrder(col~)) =>
        Some(eval_cell_on_state(engine, s0, cause_ent, cause_pk, col))
      Some(@ontology.OrderSpec::ArgOrder(expr~)) => {
        let arg_ctx : EvalCtx = { ..eval_ctx_base, own_pk: tpk, }
        Some(eval_expr_checked(s0_view, expr, arg_ctx))
      }
    }
    out.push({
      decl,
      cause_ent,
      cause_pk,
      target_pk: tpk,
      payload_index,
      priority: prio,
      arg_fields,
    })
  }
  out
}

///|
priv enum AppliedStepEffect {
  Patches(Array[(String, String, String, PatchOpVal)])
  DeletedRow(entity~ : String, pk~ : String)
}

///|
/// Non-speculatively computes exact concrete derived cells `(d_ent, row_id, d_col)`
/// pushed by ALREADY-EXECUTED invocations `u in executed_indices` purely from their
/// real `applied_effects[u]` against `(s0, nxt)` (ZERO speculative `s0` pre-execution).
fn compute_executed_pushed_cells(
  engine : Engine,
  s0 : MemState,
  nxt : MemState,
  executed_indices : Array[Int32],
  applied_effects : Map[Int32, AppliedStepEffect],
  actual_written_cells : Map[Int32, Array[(String, String, String)]],
) -> Map[Int32, Map[(String, String, String), Bool]] {
  let topo = engine.plan.derived_graph().topo_order
  let pushed_map : Map[Int32, Map[(String, String, String), Bool]] = Map([])

  fn resolve_parent_pks(
    fk_val : @driver.SqlValue,
    target_ent : String,
    ref_col : String,
  ) -> Array[String] {
    if fk_val.is_null() {
      return []
    }
    if ref_col == "id" {
      match sql_value_as_string(fk_val) {
        Some(s) => return [s]
        None => return []
      }
    }
    if engine.mutable_cols.contains(@ontology.ColRef::new(target_ent, ref_col)) {
      return ["*"]
    }
    let seen : Map[String, Bool] = Map([])
    let out : Array[String] = []
    for snap in [s0, nxt] {
      match snap.tables.get(target_ent) {
        Some(rows) =>
          for p_rid, p_row in rows {
            match p_row.get(ref_col) {
              Some(pv) =>
                if !pv.is_null() &&
                  sql_value_eq_semantic(pv, fk_val) &&
                  !seen.contains(p_rid) {
                  seen[p_rid] = true
                  out.push(p_rid)
                }
              None => ()
            }
          }
        None => ()
      }
    }
    out
  }

  for u in executed_indices {
    let wcells = match actual_written_cells.get(u) {
      Some(wc) => wc
      None => {
        pushed_map[u] = Map([])
        continue
      }
    }
    let eff_u = match applied_effects.get(u) {
      Some(ef) => ef
      None => {
        pushed_map[u] = Map([])
        continue
      }
    }
    let eff_is_empty = match eff_u {
      AppliedStepEffect::Patches(ops) => ops.length() == 0
      AppliedStepEffect::DeletedRow(..) => false
    }
    if wcells.length() == 0 || eff_is_empty {
      pushed_map[u] = Map([])
      continue
    }

    let fc_u : Map[@ontology.ColRef, Bool] = Map([])
    let cell_rows : Map[@ontology.ColRef, Map[String, Bool]] = Map([])
    for cell in wcells {
      let cr = @ontology.ColRef::new(cell.0, cell.2)
      match cell_rows.get(cr) {
        Some(m) => m[cell.1] = true
        None => {
          let m : Map[String, Bool] = Map([])
          m[cell.1] = true
          cell_rows[cr] = m
        }
      }
      for dcr in engine.plan.derived_graph().closure_of(cr) {
        fc_u[dcr] = true
      }
    }
    if fc_u.length() == 0 {
      pushed_map[u] = Map([])
      continue
    }

    for d_cr in topo {
      if !fc_u.contains(d_cr) {
        continue
      }
      let def = match engine.derived_defs.get(d_cr) {
        Some(d) => d
        None => continue
      }
      let deps_opt : ReadOnlyArray[@ontology.ColRef]? = {
        let mut found : ReadOnlyArray[@ontology.ColRef]? = None
        for entry in engine.plan.derived_graph().direct_deps {
          if entry.0 == d_cr {
            found = Some(entry.1)
            break
          }
        }
        found
      }
      let deps = match deps_opt {
        Some(ds) => ds
        None => ReadOnlyArray::from_array([])
      }
      let rows_out : Map[String, Bool] = Map([])

      match def {
        @ontology.DerivedDef::SameRowScalar(..) =>
          for dep in deps {
            match cell_rows.get(dep) {
              Some(rm) =>
                for rid, _ in rm {
                  rows_out[rid] = true
                }
              None => ()
            }
          }
        @ontology.DerivedDef::GroupAggregate(source_entity~, group_by_fks~, ..)
        | @ontology.DerivedDef::Extremum(source_entity~, group_by_fks~, ..) =>
          if group_by_fks.length() == 1 {
            let fk_ent = source_entity
            let fk_col = group_by_fks[0].child_fk_col
            let pref_col = group_by_fks[0].parent_ref_col
            let mut hit_wild = false
            for dep in deps {
              if hit_wild {
                break
              }
              match cell_rows.get(dep) {
                None => continue
                Some(rm) => {
                  if dep.entity == d_cr.entity && dep.entity != fk_ent {
                    for rid, _ in rm {
                      rows_out[rid] = true
                    }
                    continue
                  }
                  if dep.entity != fk_ent {
                    rows_out["*"] = true
                    hit_wild = true
                    break
                  }
                  for src_rid, _ in rm {
                    if src_rid == "*" {
                      rows_out["*"] = true
                      hit_wild = true
                      break
                    }
                    let fk_vals : Array[@driver.SqlValue] = []
                    match s0.get_row(fk_ent, src_rid) {
                      Some(r0) =>
                        match r0.get(fk_col) {
                          Some(v) => if !v.is_null() { fk_vals.push(v) }
                          None => ()
                        }
                      None => ()
                    }
                    match nxt.get_row(fk_ent, src_rid) {
                      Some(rn) =>
                        match rn.get(fk_col) {
                          Some(v) => if !v.is_null() { fk_vals.push(v) }
                          None => ()
                        }
                      None => ()
                    }
                    match eff_u {
                      AppliedStepEffect::Patches(ops) =>
                        for op in ops {
                          if op.0 == fk_ent && op.1 == src_rid && op.2 == fk_col {
                            match op.3 {
                              PatchOpVal::SetVal(v) =>
                                if !v.is_null() {
                                  fk_vals.push(v)
                                }
                              _ => ()
                            }
                          }
                        }
                      AppliedStepEffect::DeletedRow(..) => ()
                    }
                    for fv in fk_vals {
                      for p_pk in resolve_parent_pks(fv, d_cr.entity, pref_col) {
                        rows_out[p_pk] = true
                      }
                    }
                  }
                }
              }
            }
          } else if group_by_fks.length() > 1 {
            let fk_ent = source_entity
            let mut hit_wild = false
            for dep in deps {
              if hit_wild {
                break
              }
              match cell_rows.get(dep) {
                None => continue
                Some(rm) => {
                  if dep.entity == d_cr.entity && dep.entity != fk_ent {
                    for rid, _ in rm {
                      rows_out[rid] = true
                    }
                    continue
                  }
                  if dep.entity != fk_ent {
                    rows_out["*"] = true
                    hit_wild = true
                    break
                  }
                  for src_rid, _ in rm {
                    if src_rid == "*" {
                      rows_out["*"] = true
                      hit_wild = true
                      break
                    }
                    // Extract candidate key tuples from s0 and nxt for `src_rid`
                    for snap in [s0, nxt] {
                      match snap.get_row(fk_ent, src_rid) {
                        None => ()
                        Some(srow) => {
                          let kvals : Array[@driver.SqlValue] = []
                          let mut all_nn = true
                          for fk in group_by_fks {
                            let v = srow
                              .get(fk.child_fk_col)
                              .unwrap_or(@driver.SqlValue::Null)
                            if v.is_null() {
                              all_nn = false
                              break
                            }
                            kvals.push(v)
                          }
                          if all_nn {
                            for hsnap in [s0, nxt] {
                              match hsnap.tables.get(d_cr.entity) {
                                Some(hrows) =>
                                  for h_rid, hrow in hrows {
                                    let mut hmatch = true
                                    for ki = 0
                                        ki < group_by_fks.length()
                                        ki = ki + 1 {
                                      let pref = group_by_fks[ki].parent_ref_col
                                      let hv = if pref == "id" {
                                        @driver.SqlValue::Text(h_rid)
                                      } else {
                                        hrow
                                        .get(pref)
                                        .unwrap_or(@driver.SqlValue::Null)
                                      }
                                      if hv.is_null() ||
                                        !sql_value_eq_semantic(hv, kvals[ki]) {
                                        hmatch = false
                                        break
                                      }
                                    }
                                    if hmatch {
                                      rows_out[h_rid] = true
                                    }
                                  }
                                None => ()
                              }
                            }
                          }
                        }
                      }
                    }
                  }
                }
              }
            }
          } else {
            rows_out["*"] = true
          }
        @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, ..) => {
          let host_ent = d_cr.entity
          let ptr_col = pointer_fk.child_fk_col
          let pref_col = pointer_fk.parent_ref_col
          let host_seen : Map[String, Bool] = Map([])
          let host_rids : Array[String] = []
          for snap in [s0, nxt] {
            for rid in snap.sorted_row_ids(host_ent) {
              if !host_seen.contains(rid) {
                host_seen[rid] = true
                host_rids.push(rid)
              }
            }
          }
          host_rids.sort_by(String::lexical_compare)
          let ptr_touched = cell_rows.get(
            @ontology.ColRef::new(host_ent, ptr_col),
          )
          for h_rid in host_rids {
            match ptr_touched {
              Some(pm) =>
                if pm.contains(h_rid) || pm.contains("*") {
                  rows_out[h_rid] = true
                  continue
                }
              None => ()
            }
            let ptrs : Array[@driver.SqlValue] = []
            match s0.get_row(host_ent, h_rid) {
              Some(r0) =>
                match r0.get(ptr_col) {
                  Some(v) => if !v.is_null() { ptrs.push(v) }
                  None => ()
                }
              None => ()
            }
            match nxt.get_row(host_ent, h_rid) {
              Some(rn) =>
                match rn.get(ptr_col) {
                  Some(v) => if !v.is_null() { ptrs.push(v) }
                  None => ()
                }
              None => ()
            }
            let mut matched_host = false
            for pv in ptrs {
              if matched_host {
                break
              }
              for t_rid in resolve_parent_pks(pv, target_entity, pref_col) {
                for dep in deps {
                  if dep.entity == target_entity {
                    match cell_rows.get(dep) {
                      Some(tm) =>
                        if tm.contains(t_rid) || tm.contains("*") {
                          rows_out[h_rid] = true
                          matched_host = true
                          break
                        }
                      None => ()
                    }
                  }
                }
                if matched_host {
                  break
                }
              }
            }
          }
        }
        @ontology.DerivedDef::KeyedProjection(
          source_entity~,
          key_cols~,
          extra_sources~,
          ..
        ) => {
          let src_ents : Array[String] = [source_entity]
          for es in extra_sources {
            src_ents.push(es.source_entity)
          }
          let mut hit_wildcard = false
          for src_ent in src_ents {
            let touched_srows : Map[String, Bool] = Map([])
            for dep in deps {
              if dep.entity == src_ent {
                match cell_rows.get(dep) {
                  Some(sm) =>
                    for rid, _ in sm {
                      if rid == "*" {
                        hit_wildcard = true
                      } else {
                        touched_srows[rid] = true
                      }
                    }
                  None => ()
                }
              }
            }
            if hit_wildcard {
              break
            }
            for s_rid, _ in touched_srows {
              for snap in [s0, nxt] {
                match snap.get_row(src_ent, s_rid) {
                  Some(srow) => {
                    let parts : Array[String] = []
                    let mut all_ok = true
                    for kc in key_cols {
                      let v = if kc == "id" {
                        @driver.SqlValue::Text(s_rid)
                      } else {
                        srow.get(kc).unwrap_or(@driver.SqlValue::Null)
                      }
                      let kty = engine.col_types.get(
                        @ontology.ColRef::new(d_cr.entity, kc),
                      )
                      match sql_value_as_canonical_key_string(v, kty) {
                        Some(ps) => parts.push(ps)
                        None => {
                          all_ok = false
                          break
                        }
                      }
                    }
                    if all_ok {
                      let kp_id = kp_deterministic_row_id(key_cols, parts)
                      rows_out[kp_id] = true
                    }
                  }
                  None => ()
                }
              }
            }
          }
          if hit_wildcard {
            rows_out["*"] = true
          }
        }
      }

      if rows_out.contains("*") {
        let w : Map[String, Bool] = Map([])
        w["*"] = true
        cell_rows[d_cr] = w
      } else {
        cell_rows[d_cr] = rows_out
      }
    }

    let u_pushed : Map[(String, String, String), Bool] = Map([])
    for d_cr, _ in fc_u {
      match cell_rows.get(d_cr) {
        Some(rm) =>
          for rid, _ in rm {
            u_pushed[(d_cr.entity, rid, d_cr.col)] = true
          }
        None => ()
      }
    }
    pushed_map[u] = u_pushed
  }
  pushed_map
}

///|
/// Commutative `AddDelta` accumulator matching PostgreSQL Mode C SQL
/// `COALESCE(t."col", 0) + d1 + d2 + ...` (`R2-B-05`):
/// - Unpoisoned `cur_v == Null` (initial `s0` NULL or after `SetVal(Null)`) starts at `0`,
///   so `AddDelta(dv)` yields `dv` (or `Null` + poisoned if `dv` is `Null`).
/// - Once poisoned by any `AddDelta(Null)` in the layer, subsequent `AddDelta` operations
///   stay `Null` regardless of application order (cleared only by an explicit `SetVal`).
fn apply_add_delta_value(
  cur_v : @driver.SqlValue,
  dv : @driver.SqlValue,
  is_poisoned : Bool,
) -> (@driver.SqlValue, Bool) {
  if is_poisoned {
    return (@driver.SqlValue::Null, true)
  }
  match (cur_v, dv) {
    (_, @driver.SqlValue::Null) => (@driver.SqlValue::Null, true)
    (@driver.SqlValue::Null, _) => (dv, false)
    (@driver.SqlValue::Int(a), @driver.SqlValue::Int(b)) =>
      (@driver.SqlValue::Int(a + b), false)
    _ =>
      match (sql_value_as_decimal_pair(cur_v), sql_value_as_decimal_pair(dv)) {
        (Some((ua, sa)), Some((ub, sb))) => {
          let (u, s) = decimal_add(ua, sa, ub, sb)
          (@driver.SqlValue::decimal_from_unscaled(u, scale=s), false)
        }
        _ => (dv, false)
      }
  }
}

///|
/// Applies a validated patch to `st`, enforcing target ownership, pure birth PK uniqueness,
/// `from_states` / `valid_from_states`, `fact_init_cols` immutability on existing rows,
/// `pure_add`, and `to_states`, returning `true` iff this patch genuinely entered `reached_state`.
fn apply_validated_effect(
  engine : Engine,
  decl : RuntimeDecl,
  target_pk : String,
  st : MemState,
  ops : Array[(String, String, PatchOpVal)],
) -> Bool raise EngineError {
  for op in ops {
    if op.0 != decl.target_ent {
      raise EngineError::SafetyViolation(
        kind="TARGET_OWNERSHIP",
        detail="\{decl.name} wrote (\{op.0}, \{op.1}), expected \{decl.target_ent}",
      )
    }
  }
  let existing = st.get_row(decl.target_ent, target_pk)
  if decl.pure_born && existing is Some(_) {
    raise EngineError::Refused(code="DUPLICATE_PRIMARY_KEY:\{decl.target_ent}")
  }
  let target_state_cols = engine.entity_state_cols
    .get(decl.target_ent)
    .unwrap_or([])
  let before_from_state = row_col_str(existing, decl.from_state_col)
  let before_valid_from_state = row_col_str(existing, decl.valid_from_state_col)
  let before_reached_state = row_col_str(existing, decl.reached_state_col)
  let is_birth_write = existing is None && (decl.pure_born || decl.key_or_born)

  let mut writes_state = false
  for op in ops {
    for sc in target_state_cols {
      if op.1 == sc {
        writes_state = true
        break
      }
    }
  }
  if !is_birth_write && writes_state {
    match decl.from_states {
      Some(fs) =>
        match before_from_state {
          Some(bs) =>
            if !string_in_ro(fs, bs) {
              raise EngineError::SafetyViolation(
                kind="FROM_STATES_VIOLATION",
                detail="\{decl.name} transitioned from \{bs}",
              )
            }
          None =>
            raise EngineError::SafetyViolation(
              kind="FROM_STATES_VIOLATION",
              detail="\{decl.name} transitioned from NULL",
            )
        }
      None => ()
    }
    match decl.valid_from_states {
      Some(vfs) =>
        match before_valid_from_state {
          Some(bs) =>
            if !string_in_ro(vfs, bs) {
              raise EngineError::SafetyViolation(
                kind="VALID_FROM_STATES_VIOLATION",
                detail="\{decl.name} transitioned from \{bs}",
              )
            }
          None =>
            raise EngineError::SafetyViolation(
              kind="VALID_FROM_STATES_VIOLATION",
              detail="\{decl.name} transitioned from NULL",
            )
        }
      None => ()
    }
  }

  let row = st.ensure_row(decl.target_ent, target_pk)
  for op in ops {
    let col = op.1
    let cr = @ontology.ColRef::new(decl.target_ent, col)
    let allowed = if is_birth_write {
      decl.w_cols.contains(cr) || decl.fact_init_cols.contains(cr)
    } else {
      decl.w_cols.contains(cr)
    }
    if !allowed {
      if existing is Some(_) && decl.fact_init_cols.contains(cr) {
        raise EngineError::SafetyViolation(
          kind="FACT_COL_IMMUTABLE_ON_UPDATE",
          detail="\{decl.name} tried to mutate (\{decl.target_ent}, \{col}) on existing row \{target_pk}",
        )
      }
      raise EngineError::SafetyViolation(
        kind="UNDECLARED_WRITE",
        detail="\{decl.name} wrote (\{decl.target_ent}, \{col})",
      )
    }
    match op.2 {
      PatchOpVal::SetVal(v) => {
        if decl.pure_add {
          raise EngineError::SafetyViolation(
            kind="PURE_ADD_VIOLATION",
            detail="\{decl.name} wrote non-Add value",
          )
        }
        let mut is_st_col = false
        for sc in target_state_cols {
          if col == sc {
            is_st_col = true
            break
          }
        }
        if is_st_col {
          match v {
            @driver.SqlValue::Text(sv) =>
              if !string_in_ro(decl.to_states, sv) {
                raise EngineError::SafetyViolation(
                  kind="UNDECLARED_TO_STATE",
                  detail="\{decl.name} entered \{sv}",
                )
              }
            _ => ()
          }
        }
        row[col] = v
        st.null_poisoned_add_cols.remove((decl.target_ent, target_pk, col))
      }
      PatchOpVal::AddVal(dv) => {
        let pkey = (decl.target_ent, target_pk, col)
        let cur_v = row.get(col).unwrap_or(@driver.SqlValue::Null)
        let (next_v, next_poison) = apply_add_delta_value(
          cur_v,
          dv,
          st.null_poisoned_add_cols.contains(pkey),
        )
        row[col] = next_v
        if next_poison {
          st.null_poisoned_add_cols[pkey] = true
        } else {
          st.null_poisoned_add_cols.remove(pkey)
        }
      }
    }
  }

  let after_reached_state = row_col_str(Some(row), decl.reached_state_col)
  match decl.reached_state {
    Some(rs) =>
      after_reached_state == Some(rs) && before_reached_state != Some(rs)
    None => false
  }
}

///|
priv struct LayerFoldResult {
  nxt : MemState
  net_births : Map[String, Array[(String, Map[String, @driver.SqlValue])]]
  net_updates : Map[String, Array[(String, Map[String, @driver.SqlValue])]]
  net_deletes : Map[String, Array[(String, Map[String, @driver.SqlValue])]]
  key_or_born_birth_ents : Map[String, Bool]
  pure_born_birth_ents : Map[String, Bool]
  birth_is_kob_by_row : Map[(String, String), Bool]
  new_reached_keys : Array[ReachedKey]
  new_reached_causes : Array[ReachedCauseRecord]
  emitted_triggers : Array[EmittedTrigger]
  entered_states : Array[(String, String, String)]
  touched_entities : Array[String]
  refusals : Array[(RefusalKey, String)]
}

///|
priv enum RunStepKind {
  Reached
  Skipped
  RefusedStep(code~ : String, branch_ordinal~ : Int32)
  Effect(Array[(String, String, PatchOpVal)])
  DeleteRow(entity~ : String)
}

///|
/// Executes one stratified layer using the exact non-speculative canonical-order `FoldOp`
/// algorithm (100% aligned with `reference/stratified_semantics_oracle.py`).
fn execute_layer_fold(
  engine : Engine,
  s0 : MemState,
  reached : Map[ReachedKey, Array[ReachedCauseRecord]],
  invs : Array[Invocation],
  input : DispatchInput,
  layer_index : Int32,
  defer_refusals~ : Bool = false,
  param_types~ : Map[String, @ontology.ColumnValueType] = Map([]),
) -> LayerFoldResult raise EngineError {
  if invs.length() == 0 {
    return {
      nxt: s0.clone(),
      net_births: Map([]),
      net_updates: Map([]),
      net_deletes: Map([]),
      key_or_born_birth_ents: Map([]),
      pure_born_birth_ents: Map([]),
      birth_is_kob_by_row: Map([]),
      new_reached_keys: [],
      new_reached_causes: [],
      emitted_triggers: [],
      entered_states: [],
      touched_entities: [],
      refusals: [],
    }
  }

  // Optional deterministic shuffle of candidate invocations to prove shuffle invariance!
  match input.shuffle_seed {
    Some(seed) => det_shuffle(invs, seed + layer_index.to_int64() * 7919L)
    None => ()
  }

  let n = invs.length()
  let all_layer_reads : Map[@ontology.ColRef, Bool] = Map([])
  for inv in invs {
    for rc, _ in inv.decl.r_cols {
      all_layer_reads[rc] = true
    }
  }

  let nxt = s0.clone()
  let layer_born_owners : Map[(String, String), Invocation] = Map([])
  let layer_refusals : Array[(RefusalKey, String)] = []
  let new_reached_keys : Array[ReachedKey] = []
  let new_reached_causes : Array[ReachedCauseRecord] = []

  fn refusal_key_for(
    inv : Invocation,
    code : String,
    branch_ordinal : Int32,
  ) -> RefusalKey {
    {
      decl_ordinal: inv.decl.decl_ordinal,
      decl_name: inv.decl.name,
      branch_ordinal,
      payload_index: inv.payload_index,
      code,
    }
  }

  fn record_refusal(
    inv : Invocation,
    code : String,
    branch_ordinal : Int32,
  ) -> Unit {
    let mut key = refusal_key_for(inv, code, branch_ordinal)
    if inv.decl.pure_born &&
      code == "DUPLICATE_PRIMARY_KEY:\{inv.decl.target_ent}" &&
      s0.get_row(inv.decl.target_ent, inv.target_pk) is None {
      match layer_born_owners.get((inv.decl.target_ent, inv.target_pk)) {
        Some(prev_owner) => {
          let prev_key = refusal_key_for(prev_owner, code, branch_ordinal)
          if prev_key > key {
            key = prev_key
          }
        }
        None => ()
      }
    }
    layer_refusals.push((key, code))
  }

  fn static_w_clash(a : Int32, b : Int32) -> Bool {
    let ia = invs[a]
    let ib = invs[b]
    let da = ia.decl
    let db = ib.decl
    if da.pure_born && db.pure_born {
      return false
    }
    if da.target_ent == db.target_ent && ia.target_pk == ib.target_pk {
      if !da.pure_born && !db.pure_born && !da.key_or_born && !db.key_or_born {
        if da.from_state_col == db.from_state_col {
          match (da.from_states, db.from_states) {
            (Some(fa), Some(fb)) =>
              if string_ro_disjoint(fa, fb) {
                return false
              }
            _ => ()
          }
        }
      }
      return col_map_intersects(da.all_w_cols, db.all_w_cols)
    }
    false
  }

  fn static_d_col_clash_cols(
    a : Int32,
    b : Int32,
  ) -> Map[@ontology.ColRef, Bool] {
    let da = invs[a].decl
    let db = invs[b].decl
    let out : Map[@ontology.ColRef, Bool] = Map([])
    for col, _ in da.f_cols {
      if db.f_cols.contains(col) &&
        (da.r_cols.contains(col) || db.r_cols.contains(col)) {
        out[col] = true
      }
    }
    out
  }

  fn is_exempt_pure_add(a : Int32, b : Int32) -> Bool {
    let da = invs[a].decl
    let db = invs[b].decl
    if !da.pure_add || !db.pure_add {
      return false
    }
    !col_map_intersects(da.all_w_cols, all_layer_reads) &&
    !col_map_intersects(db.all_w_cols, all_layer_reads) &&
    !col_map_intersects(da.f_cols, all_layer_reads) &&
    !col_map_intersects(db.f_cols, all_layer_reads)
  }

  fn is_same_cert_pair(a : Int32, b : Int32) -> Bool {
    let ia = invs[a]
    let ib = invs[b]
    let da = ia.decl
    let db = ib.decl
    match (da.shared_handle_id, db.shared_handle_id) {
      (Some(ha), Some(hb)) =>
        ha == hb &&
        !da.pure_born &&
        !db.pure_born &&
        da.target_ent == db.target_ent &&
        ia.target_pk == ib.target_pk
      _ => false
    }
  }

  let direct_w_preds : Array[Map[Int32, Bool]] = Array::makei(n, fn(_) {
    Map([])
  })
  let unordered_dup_born_pairs : Array[(Int32, Int32)] = []

  for a = 0; a < n; a = a + 1 {
    for b = a + 1; b < n; b = b + 1 {
      let ia = invs[a]
      let ib = invs[b]
      let da = ia.decl
      let db = ib.decl
      let wc_ab = static_w_clash(a, b)
      let dc_ab = static_d_col_clash_cols(a, b)
      if !wc_ab && dc_ab.length() == 0 {
        continue
      }
      if is_exempt_pure_add(a, b) {
        continue
      }
      if da.pure_born &&
        db.pure_born &&
        da.target_ent == db.target_ent &&
        ia.target_pk == ib.target_pk &&
        s0.get_row(da.target_ent, ia.target_pk) is None &&
        (ia.priority is None || ib.priority is None) {
        unordered_dup_born_pairs.push((a, b))
        continue
      }
      if wc_ab {
        if is_same_cert_pair(a, b) {
          if fold_sort_key(ia) < fold_sort_key(ib) {
            direct_w_preds[b][a] = true
          } else {
            direct_w_preds[a][b] = true
          }
          continue
        }
        if norm_order_key(ia) < norm_order_key(ib) {
          direct_w_preds[b][a] = true
        } else {
          direct_w_preds[a][b] = true
        }
      }
    }
  }

  let aborted_dup_indices : Map[Int32, Bool] = Map([])
  for pair in unordered_dup_born_pairs {
    let a = pair.0
    let b = pair.1
    aborted_dup_indices[a] = true
    aborted_dup_indices[b] = true
    let ia = invs[a]
    let ib = invs[b]
    let cmp_ord = ia.decl.decl_ordinal.compare(ib.decl.decl_ordinal)
    let cmp_ab = if cmp_ord != 0 {
      cmp_ord
    } else {
      let cmp_name = ia.decl.name.lexical_compare(ib.decl.name)
      if cmp_name != 0 {
        cmp_name
      } else {
        ia.payload_index.compare(ib.payload_index)
      }
    }
    let inv_hi = if cmp_ab >= 0 { ia } else { ib }
    let dup_code = "DUPLICATE_PRIMARY_KEY:\{inv_hi.decl.target_ent}"
    layer_refusals.push((refusal_key_for(inv_hi, dup_code, 0), dup_code))
  }

  let order_indices : Array[Int32] = Array::makei(n, fn(i) { i })
  order_indices.sort_by(fn(a, b) {
    Compare::compare(fold_sort_key(invs[a]), fold_sort_key(invs[b]))
  })

  let base_anc_sets : Map[Int32, Map[Int32, Bool]] = Map([])
  let derived_anc_sets : Map[Int32, Map[Int32, Bool]] = Map([])
  let applied_effects : Map[Int32, AppliedStepEffect] = Map([])
  let actual_written_cells : Map[Int32, Array[(String, String, String)]] = Map([])
  let executed_so_far : Array[Int32] = []
  let aborted_by_refusal : Map[Int32, Bool] = Map([])
  for k, _ in aborted_dup_indices {
    aborted_by_refusal[k] = true
  }

  // Track exact columns modified / rows born / rows deleted per (entity, row_id) across the layer
  let born_row_ids_by_ent : Map[String, Map[String, Bool]] = Map([])
  let deleted_row_ids_by_ent : Map[String, Map[String, Bool]] = Map([])
  let modified_cols_by_row : Map[(String, String), Map[String, Bool]] = Map([])
  let key_or_born_birth_ents : Map[String, Bool] = Map([])
  let pure_born_birth_ents : Map[String, Bool] = Map([])
  let birth_is_kob_by_row : Map[(String, String), Bool] = Map([])

  for idx in order_indices {
    if aborted_dup_indices.contains(idx) {
      base_anc_sets[idx] = Map([])
      derived_anc_sets[idx] = Map([])
      continue
    }

    let inv = invs[idx]
    let decl = inv.decl

    let mut pred_refused = false
    for u, _ in direct_w_preds[idx] {
      if aborted_by_refusal.contains(u) {
        pred_refused = true
        break
      }
    }
    if !pred_refused {
      for u_ref, _ in aborted_by_refusal {
        if aborted_dup_indices.contains(u_ref) {
          continue
        }
        let dc = static_d_col_clash_cols(u_ref, idx)
        if dc.length() > 0 &&
          col_map_intersects(invs[u_ref].decl.f_cols, decl.r_cols) &&
          !is_exempt_pure_add(u_ref, idx) &&
          invs[u_ref].priority is Some(_) &&
          inv.priority is Some(_) &&
          norm_order_key(invs[u_ref]) < norm_order_key(inv) {
          pred_refused = true
          break
        }
      }
    }
    if pred_refused {
      aborted_by_refusal[idx] = true
      base_anc_sets[idx] = Map([])
      derived_anc_sets[idx] = Map([])
      continue
    }

    let mut base_anc : Map[Int32, Bool] = Map([])
    let mut derived_anc : Map[Int32, Bool] = Map([])
    for u, _ in direct_w_preds[idx] {
      if applied_effects.contains(u) {
        base_anc[u] = true
        match base_anc_sets.get(u) {
          Some(s) =>
            for k, _ in s {
              base_anc[k] = true
            }
          None => ()
        }
        derived_anc[u] = true
        match derived_anc_sets.get(u) {
          Some(s) =>
            for k, _ in s {
              derived_anc[k] = true
            }
          None => ()
        }
      }
    }

    let cand_d_preds : Array[Int32] = []
    for u in executed_so_far {
      if applied_effects.contains(u) &&
        static_d_col_clash_cols(u, idx).length() > 0 &&
        !is_exempt_pure_add(u, idx) {
        cand_d_preds.push(u)
      }
    }

    let actual_pushed_cells : Map[Int32, Map[(String, String, String), Bool]] = if cand_d_preds.length() >
      0 ||
      derived_anc.length() > 0 {
      let needed_seen : Map[Int32, Bool] = Map([])
      let needed_u : Array[Int32] = []
      for u in cand_d_preds {
        if !needed_seen.contains(u) {
          needed_seen[u] = true
          needed_u.push(u)
        }
      }
      for u, _ in derived_anc {
        if !needed_seen.contains(u) {
          needed_seen[u] = true
          needed_u.push(u)
        }
      }
      needed_u.sort_by(fn(a, b) {
        Compare::compare(fold_sort_key(invs[a]), fold_sort_key(invs[b]))
      })
      compute_executed_pushed_cells(
        engine, s0, nxt, needed_u, applied_effects, actual_written_cells,
      )
    } else {
      Map([])
    }

    fn build_state_for(anc : Map[Int32, Bool]) -> MemState raise EngineError {
      if anc.length() == 0 {
        return s0
      }
      if anc.length() == applied_effects.length() {
        return nxt
      }
      let st_tmp = s0.clone()
      let anc_list : Array[Int32] = []
      for u_i, _ in anc {
        anc_list.push(u_i)
      }
      anc_list.sort_by(fn(a, b) {
        Compare::compare(fold_sort_key(invs[a]), fold_sort_key(invs[b]))
      })
      for u_i in anc_list {
        match applied_effects.get(u_i) {
          Some(AppliedStepEffect::Patches(u_eff)) => {
            let stripped : Array[(String, String, PatchOpVal)] = []
            for op in u_eff {
              stripped.push((op.0, op.2, op.3))
            }
            let _ = apply_validated_effect(
              engine,
              invs[u_i].decl,
              invs[u_i].target_pk,
              st_tmp,
              stripped,
            )
          }
          Some(AppliedStepEffect::DeletedRow(entity~, pk~)) =>
            st_tmp.remove_row(entity, pk)
          None => ()
        }
      }
      st_tmp
    }

    fn maps_equal_i32(a : Map[Int32, Bool], b : Map[Int32, Bool]) -> Bool {
      if a.length() != b.length() {
        return false
      }
      for k, _ in a {
        if !b.contains(k) {
          return false
        }
      }
      true
    }

    fn run_with_anc(
      b_anc : Map[Int32, Bool],
      d_anc : Map[Int32, Bool],
    ) -> (
      RunStepKind,
      Map[(String, String, String), Bool],
      Map[(String, String, String), Bool],
      MemState,
    ) raise EngineError {
      let in_f = b_anc.length() > 0 || d_anc.length() > 0
      let b_state = build_state_for(b_anc)
      let d_state = if maps_equal_i32(b_anc, d_anc) {
        b_state
      } else {
        build_state_for(d_anc)
      }

      let lb_cells : Map[(String, String, String), Bool] = Map([])
      if in_f {
        for u, _ in b_anc {
          let iu = invs[u]
          if iu.decl.pure_born || iu.decl.key_or_born {
            lb_cells[(iu.decl.target_ent, iu.target_pk, "id")] = true
          }
          for wc, _ in iu.decl.all_w_cols {
            if wc.entity == iu.decl.target_ent {
              lb_cells[(wc.entity, iu.target_pk, wc.col)] = true
            }
          }
        }
        for wc, _ in decl.all_w_cols {
          if wc.entity == decl.target_ent {
            lb_cells[(wc.entity, inv.target_pk, wc.col)] = true
          }
        }
      }

      let p_cells : Map[(String, String, String), Bool] = Map([])
      for u, _ in d_anc {
        match actual_pushed_cells.get(u) {
          Some(pu) =>
            for cell, _ in pu {
              p_cells[cell] = true
            }
          None => ()
        }
      }

      // Non-mutating Rule-6 already-reached check on `b_state`
      match (decl.transition_tag, decl.reached_state) {
        (Some(tag), Some(rs)) => {
          let rkey : ReachedKey = {
            transition_tag: tag,
            entity: decl.target_ent,
            row_id: inv.target_pk,
            target_state: rs,
          }
          if reached.contains(rkey) &&
            row_col_str(
              b_state.get_row(decl.target_ent, inv.target_pk),
              decl.reached_state_col,
            ) ==
            Some(rs) {
            return (RunStepKind::Reached, Map([]), Map([]), b_state)
          }
        }
        _ => ()
      }

      // If an earlier ordered invocation in this layer deleted the target row, non-birth
      // transitions skip cleanly instead of resurrecting the row (`F-06`).
      if !decl.pure_born &&
        !decl.key_or_born &&
        b_state.get_row(decl.target_ent, inv.target_pk) is None {
        return (RunStepKind::Skipped, Map([]), Map([]), b_state)
      }

      // Re-check `from_states` against `b_state`
      if !decl.pure_born {
        match decl.from_states {
          Some(fs) => {
            let row_chk = b_state.get_row(decl.target_ent, inv.target_pk)
            if row_chk is Some(_) || !decl.key_or_born {
              match row_col_str(row_chk, decl.from_state_col) {
                Some(st_chk) =>
                  if !string_in_ro(fs, st_chk) {
                    return (RunStepKind::Skipped, Map([]), Map([]), b_state)
                  }
                None => return (RunStepKind::Skipped, Map([]), Map([]), b_state)
              }
            }
          }
          None => ()
        }
      }

      let view : CheckedView = {
        engine,
        s0,
        base_cur: b_state,
        derived_cur: d_state,
        live_base_cells: lb_cells,
        live_derived_cells: p_cells,
        allowed_reads: Some(decl.r_cols),
        obs_derived_reads: Map([]),
        obs_base_reads: Map([]),
      }
      let ctx : EvalCtx = {
        own_ent: decl.target_ent,
        own_pk: inv.target_pk,
        cause_pk: inv.cause_pk,
        params: input.params,
        array_params: input.array_params,
        param_types,
        arg_fields: inv.arg_fields,
        caller_id: input.caller_id,
        now_ms: input.now_ms,
      }
      let row_exists = b_state.get_row(decl.target_ent, inv.target_pk)
        is Some(_)
      match eval_stmt_checked(view, decl.body, ctx, row_exists) {
        StmtEvalOutcome::Skipped =>
          (
            RunStepKind::Skipped,
            view.obs_derived_reads,
            view.obs_base_reads,
            b_state,
          )
        StmtEvalOutcome::Refused(code~, branch_ordinal~) =>
          (
            RunStepKind::RefusedStep(code~, branch_ordinal~),
            view.obs_derived_reads,
            view.obs_base_reads,
            b_state,
          )
        StmtEvalOutcome::Applied(ops) =>
          (
            RunStepKind::Effect(ops),
            view.obs_derived_reads,
            view.obs_base_reads,
            b_state,
          )
        StmtEvalOutcome::Deleted(entity~) =>
          (
            RunStepKind::DeleteRow(entity~),
            view.obs_derived_reads,
            view.obs_base_reads,
            b_state,
          )
      }
    }

    // Non-speculative causal ancestor convergence loop
    let mut final_kind : RunStepKind = RunStepKind::Skipped
    let mut final_b_state : MemState = s0
    while true {
      let (res_kind, obs_d_reads, obs_b_reads, b_state_out) = run_with_anc(
        base_anc, derived_anc,
      )
      final_kind = res_kind
      final_b_state = b_state_out

      let mut newly_added = false
      for u in cand_d_preds {
        let pu = match actual_pushed_cells.get(u) {
          Some(m) => m
          None => continue
        }
        if pu.length() == 0 {
          continue
        }
        let d_cols_uv = static_d_col_clash_cols(u, idx)
        let mut concrete_hit = false
        let mut wildcard_hit = false
        for rd, _ in obs_d_reads {
          let rd_cr = @ontology.ColRef::new(rd.0, rd.2)
          if d_cols_uv.contains(rd_cr) {
            if pu.contains(rd) {
              concrete_hit = true
              break
            }
          }
        }
        if !concrete_hit {
          for rd, _ in obs_d_reads {
            let rd_cr = @ontology.ColRef::new(rd.0, rd.2)
            if d_cols_uv.contains(rd_cr) && pu.contains((rd.0, "*", rd.2)) {
              wildcard_hit = true
              break
            }
          }
        }
        if concrete_hit || wildcard_hit {
          if !derived_anc.contains(u) {
            derived_anc[u] = true
            match derived_anc_sets.get(u) {
              Some(s) =>
                for k, _ in s {
                  derived_anc[k] = true
                }
              None => ()
            }
            newly_added = true
          }
          if concrete_hit && !base_anc.contains(u) {
            base_anc[u] = true
            match base_anc_sets.get(u) {
              Some(s) =>
                for k, _ in s {
                  base_anc[k] = true
                }
              None => ()
            }
            newly_added = true
          }
        }
      }

      if newly_added {
        let missing_u : Array[Int32] = []
        for u, _ in derived_anc {
          if !actual_pushed_cells.contains(u) {
            missing_u.push(u)
          }
        }
        if missing_u.length() > 0 {
          let extra = compute_executed_pushed_cells(
            engine, s0, nxt, missing_u, applied_effects, actual_written_cells,
          )
          for k, v in extra {
            actual_pushed_cells[k] = v
          }
        }
        continue
      }

      // Short-circuit boolean guard check (Scenario 84)
      let mut short_circuit_added = false
      for u in cand_d_preds {
        if base_anc.contains(u) {
          continue
        }
        let mut b_hit = false
        match actual_written_cells.get(u) {
          Some(uwc) =>
            for cell in uwc {
              if obs_b_reads.contains(cell) {
                b_hit = true
                break
              }
            }
          None => ()
        }
        if !b_hit {
          continue
        }
        let pu = match actual_pushed_cells.get(u) {
          Some(m) => m
          None => continue
        }
        let d_cols_uv = static_d_col_clash_cols(u, idx)
        let mut has_concrete_pu = false
        for pcell, _ in pu {
          if pcell.1 != "*" &&
            d_cols_uv.contains(@ontology.ColRef::new(pcell.0, pcell.2)) {
            has_concrete_pu = true
            break
          }
        }
        if !has_concrete_pu {
          continue
        }
        let test_b : Map[Int32, Bool] = Map([])
        for k, _ in base_anc {
          test_b[k] = true
        }
        test_b[u] = true
        match base_anc_sets.get(u) {
          Some(s) =>
            for k, _ in s {
              test_b[k] = true
            }
          None => ()
        }
        let test_d : Map[Int32, Bool] = Map([])
        for k, _ in derived_anc {
          test_d[k] = true
        }
        test_d[u] = true
        match derived_anc_sets.get(u) {
          Some(s) =>
            for k, _ in s {
              test_d[k] = true
            }
          None => ()
        }
        let missing_t : Array[Int32] = []
        for m_u, _ in test_d {
          if !actual_pushed_cells.contains(m_u) {
            missing_t.push(m_u)
          }
        }
        if missing_t.length() > 0 {
          let extra = compute_executed_pushed_cells(
            engine, s0, nxt, missing_t, applied_effects, actual_written_cells,
          )
          for k, v in extra {
            actual_pushed_cells[k] = v
          }
        }
        let (_, test_obs_d, _, _) = run_with_anc(test_b, test_d)
        let mut confirmed = false
        for rd, _ in test_obs_d {
          if d_cols_uv.contains(@ontology.ColRef::new(rd.0, rd.2)) &&
            pu.contains(rd) {
            confirmed = true
            break
          }
        }
        if confirmed {
          base_anc = test_b
          derived_anc = test_d
          short_circuit_added = true
          break
        }
      }
      if short_circuit_added {
        continue
      }
      break
    }

    base_anc_sets[idx] = base_anc
    derived_anc_sets[idx] = derived_anc
    let in_fold = base_anc.length() > 0 || derived_anc.length() > 0

    match final_kind {
      RunStepKind::Reached =>
        match (decl.transition_tag, decl.reached_state) {
          (Some(tag), Some(rs)) => {
            let rkey : ReachedKey = {
              transition_tag: tag,
              entity: decl.target_ent,
              row_id: inv.target_pk,
              target_state: rs,
            }
            let rec : ReachedCauseRecord = {
              transition_name: tag,
              entity: decl.target_ent,
              row_id: inv.target_pk,
              target_state: rs,
              cause_name: decl.name,
              cause_ent: inv.cause_ent,
              cause_pk: inv.cause_pk,
              payload_index: inv.payload_index,
            }
            match reached.get(rkey) {
              Some(arr) => arr.push(rec)
              None => reached[rkey] = [rec]
            }
            new_reached_causes.push(rec)
          }
          _ => ()
        }
      RunStepKind::Skipped => ()
      RunStepKind::RefusedStep(code~, branch_ordinal~) => {
        aborted_by_refusal[idx] = true
        record_refusal(inv, code, branch_ordinal)
      }
      RunStepKind::DeleteRow(entity~) => {
        if entity != decl.target_ent {
          raise EngineError::SafetyViolation(
            kind="TARGET_OWNERSHIP",
            detail="\{decl.name} deleted \{entity}, expected \{decl.target_ent}",
          )
        }
        if nxt.get_row(entity, inv.target_pk) is Some(_) {
          nxt.remove_row(entity, inv.target_pk)
          match born_row_ids_by_ent.get(entity) {
            Some(bm) => bm.remove(inv.target_pk)
            None => ()
          }
          birth_is_kob_by_row.remove((entity, inv.target_pk))
          modified_cols_by_row.remove((entity, inv.target_pk))
          if s0.get_row(entity, inv.target_pk) is Some(_) {
            match deleted_row_ids_by_ent.get(entity) {
              Some(dm) => dm[inv.target_pk] = true
              None => {
                let dm : Map[String, Bool] = Map([])
                dm[inv.target_pk] = true
                deleted_row_ids_by_ent[entity] = dm
              }
            }
          }
          let wcells_rec : Array[(String, String, String)] = [
            (entity, inv.target_pk, "id"),
          ]
          match engine.entity_map.get(entity) {
            Some(sp) =>
              for cdecl in sp.columns() {
                match cdecl.role {
                  @ontology.ColumnRoleKind::Derived => ()
                  _ => wcells_rec.push((entity, inv.target_pk, cdecl.name))
                }
              }
            None => ()
          }
          applied_effects[idx] = AppliedStepEffect::DeletedRow(
            entity~,
            pk=inv.target_pk,
          )
          actual_written_cells[idx] = wcells_rec
          executed_so_far.push(idx)
        }
      }
      RunStepKind::Effect(ops) => {
        let apply_result : Result[Bool, EngineError] = try {
          if in_fold {
            let _ = apply_validated_effect(
              engine,
              decl,
              inv.target_pk,
              final_b_state.clone(),
              ops,
            )
          }
          let entered = apply_validated_effect(
            engine,
            decl,
            inv.target_pk,
            nxt,
            ops,
          )
          Ok(entered)
        } catch {
          err => Err(err)
        }
        match apply_result {
          Err(EngineError::Refused(code~)) => {
            aborted_by_refusal[idx] = true
            record_refusal(inv, code, 0)
          }
          Err(other) => raise other
          Ok(entered) => {
            let eff_rec : Array[(String, String, String, PatchOpVal)] = []
            let wcells_rec : Array[(String, String, String)] = []
            let was_deleted_in_layer = match
              deleted_row_ids_by_ent.get(decl.target_ent) {
              Some(dm) => dm.contains(inv.target_pk)
              None => false
            }
            let already_born_in_layer = match
              born_row_ids_by_ent.get(decl.target_ent) {
              Some(bm) => bm.contains(inv.target_pk)
              None => false
            }
            let is_new_birth = (
                s0.get_row(decl.target_ent, inv.target_pk) is None ||
                was_deleted_in_layer
              ) &&
              !already_born_in_layer
            if is_new_birth {
              if decl.pure_born {
                pure_born_birth_ents[decl.target_ent] = true
                birth_is_kob_by_row[(decl.target_ent, inv.target_pk)] = false
              } else if decl.key_or_born {
                key_or_born_birth_ents[decl.target_ent] = true
                birth_is_kob_by_row[(decl.target_ent, inv.target_pk)] = true
              }
              match born_row_ids_by_ent.get(decl.target_ent) {
                Some(m) => m[inv.target_pk] = true
                None => {
                  let m : Map[String, Bool] = Map([])
                  m[inv.target_pk] = true
                  born_row_ids_by_ent[decl.target_ent] = m
                }
              }
            }
            let row_mod_cols = match
              modified_cols_by_row.get((decl.target_ent, inv.target_pk)) {
              Some(m) => m
              None => {
                let m : Map[String, Bool] = Map([])
                modified_cols_by_row[(decl.target_ent, inv.target_pk)] = m
                m
              }
            }
            for op in ops {
              eff_rec.push((op.0, inv.target_pk, op.1, op.2))
              wcells_rec.push((op.0, inv.target_pk, op.1))
              row_mod_cols[op.1] = true
            }
            applied_effects[idx] = AppliedStepEffect::Patches(eff_rec)
            actual_written_cells[idx] = wcells_rec
            executed_so_far.push(idx)
            if decl.pure_born {
              layer_born_owners[(decl.target_ent, inv.target_pk)] = inv
            }
            if entered {
              match (decl.transition_tag, decl.reached_state) {
                (Some(tag), Some(rs)) => {
                  let rkey : ReachedKey = {
                    transition_tag: tag,
                    entity: decl.target_ent,
                    row_id: inv.target_pk,
                    target_state: rs,
                  }
                  let rec : ReachedCauseRecord = {
                    transition_name: tag,
                    entity: decl.target_ent,
                    row_id: inv.target_pk,
                    target_state: rs,
                    cause_name: decl.name,
                    cause_ent: inv.cause_ent,
                    cause_pk: inv.cause_pk,
                    payload_index: inv.payload_index,
                  }
                  if !reached.contains(rkey) {
                    new_reached_keys.push(rkey)
                    reached[rkey] = [rec]
                  } else {
                    reached[rkey].push(rec)
                  }
                  new_reached_causes.push(rec)
                }
                _ => ()
              }
            }
          }
        }
      }
    }
  }

  if layer_refusals.length() > 0 {
    layer_refusals.sort_by(fn(a, b) { Compare::compare(a.0, b.0) })
    if defer_refusals {
      return {
        nxt,
        net_births: Map([]),
        net_updates: Map([]),
        net_deletes: Map([]),
        key_or_born_birth_ents: Map([]),
        pure_born_birth_ents: Map([]),
        birth_is_kob_by_row: Map([]),
        new_reached_keys: [],
        new_reached_causes: [],
        emitted_triggers: [],
        entered_states: [],
        touched_entities: [],
        refusals: layer_refusals,
      }
    }
    raise EngineError::Refused(code=layer_refusals[0].1)
  }

  // Build net births, net updates, net deletes, emitted triggers, and entered states
  let net_births : Map[String, Array[(String, Map[String, @driver.SqlValue])]] = Map([],
  )
  let net_updates : Map[String, Array[(String, Map[String, @driver.SqlValue])]] = Map([],
  )
  let net_deletes : Map[String, Array[(String, Map[String, @driver.SqlValue])]] = Map([],
  )
  let touched_seen : Map[String, Bool] = Map([])
  let touched_entities : Array[String] = []
  let emitted_triggers : Array[EmittedTrigger] = []
  let entered_states : Array[(String, String, String)] = []

  for ent_spec in engine.plan.entities() {
    let ent = ent_spec.name()
    let scs = engine.entity_state_cols.get(ent).unwrap_or([])
    let rids = nxt.sorted_row_ids(ent)
    for rid in rids {
      let o_row = s0.get_row(ent, rid)
      let r_row = match nxt.get_row(ent, rid) {
        Some(r) => r
        None => continue
      }
      let was_deleted_then_reborn = match deleted_row_ids_by_ent.get(ent) {
        Some(dm) => dm.contains(rid)
        None => false
      }
      if o_row is None || was_deleted_then_reborn {
        emitted_triggers.push({
          is_born: true,
          entity: ent,
          state: "*",
          row_id: rid,
        })
        match net_births.get(ent) {
          Some(arr) => arr.push((rid, r_row))
          None => net_births[ent] = [(rid, r_row)]
        }
        if was_deleted_then_reborn {
          match o_row {
            Some(old_row) =>
              match net_deletes.get(ent) {
                Some(arr) => arr.push((rid, old_row))
                None => net_deletes[ent] = [(rid, old_row)]
              }
            None => ()
          }
        }
        if !touched_seen.contains(ent) {
          touched_seen[ent] = true
          touched_entities.push(ent)
        }
      } else {
        match modified_cols_by_row.get((ent, rid)) {
          Some(mod_cols) =>
            if mod_cols.length() > 0 {
              let patch_map : Map[String, @driver.SqlValue] = Map([])
              for c_name, _ in mod_cols {
                patch_map[c_name] = r_row
                  .get(c_name)
                  .unwrap_or(@driver.SqlValue::Null)
              }
              match net_updates.get(ent) {
                Some(arr) => arr.push((rid, patch_map))
                None => net_updates[ent] = [(rid, patch_map)]
              }
              if !touched_seen.contains(ent) {
                touched_seen[ent] = true
                touched_entities.push(ent)
              }
            }
          None => ()
        }
      }
      for sc in scs {
        let new_st = match r_row.get(sc) {
          Some(@driver.SqlValue::Text(s)) => Some(s)
          _ => None
        }
        let old_st = row_col_str(o_row, sc)
        match new_st {
          Some(ns) =>
            if o_row is None || was_deleted_then_reborn || old_st != Some(ns) {
              emitted_triggers.push({
                is_born: false,
                entity: ent,
                state: ns,
                row_id: rid,
              })
              entered_states.push((ent, ns, rid))
            }
          None => ()
        }
      }
    }
    let s0_rids = s0.sorted_row_ids(ent)
    for s_rid in s0_rids {
      if nxt.get_row(ent, s_rid) is None {
        match s0.get_row(ent, s_rid) {
          Some(old_row) => {
            match net_deletes.get(ent) {
              Some(arr) => arr.push((s_rid, old_row))
              None => net_deletes[ent] = [(s_rid, old_row)]
            }
            if !touched_seen.contains(ent) {
              touched_seen[ent] = true
              touched_entities.push(ent)
            }
          }
          None => ()
        }
      }
    }
  }
  touched_entities.sort_by(String::lexical_compare)

  {
    nxt,
    net_births,
    net_updates,
    net_deletes,
    key_or_born_birth_ents,
    pure_born_birth_ents,
    birth_is_kob_by_row,
    new_reached_keys,
    new_reached_causes,
    emitted_triggers,
    entered_states,
    touched_entities,
    refusals: [],
  }
}
