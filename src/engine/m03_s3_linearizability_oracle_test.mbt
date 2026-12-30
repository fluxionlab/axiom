///|
/// `M-03-S3` Randomized Concurrent Linearizability Referee & Positive/Negative Qualification Suite
/// (PG 18, `native` + `js`, `REQ-09` / `D-09` / Contract 3).
///
/// Reuses the physically isolated independent in-memory Issue #63 reference evaluator (`RefOracleDb`)
/// from `src/engine/m02_s2_oracle_ref_test.mbt` (zero calls to `@sql_compiler` compilation functions).
///
/// Contains:
///   1. `m03_s3_03_linearizability_referee_fault_injection_qualification`:
///      Positive & negative qualification of the pruning backtracking linearizability searcher
///      (genuine concurrent batch passes; return outcome perturbation, status perturbation, final
///      aggregate/column perturbation, missing row perturbation, and synthetic Write Skew history
///      are all deterministically rejected with exact `seed`; restoring passes again).
///   2. `m03_s3_04_random_concurrent_linearizability_multi_topology`:
///      126 randomized concurrent batches (`k = 4..6` concurrent PG connections, `<= 720` permutations
///      with layer-by-layer return-value pruning + lossless `(used_mask, state_key)` dead-end memoization)
///      across 5 distinct topologies covering:
///        - Topology 1: Single-anchor tree (`ReadCommitted + NoGate`), `Branch` / `GateDecl` /
///                      `GroupAggregate` / `Extremum` / `SameRowScalar` / `CreatedIds`/`Projected`/`UpdatedVersion`;
///        - Topology 2: Single-anchor tree (`ReadCommitted + Shared/Exclusive`), `PolicyExpr::Has`/`OnlyBy`,
///                      `ChildFkReverseLookup`, cascade cancellation;
///        - Topology 3: Double-parent diamond (`Demand <- BidHold -> Wallet`, `ReadCommitted + Shared/Exclusive`),
///                      `Branch` / `GateDecl` / `Lookup` / `GroupAggregate` / `Extremum` / `Exclusive` cascades;
///        - Topology 4: Mutable `Lookup` + `Branch` conditional retarget + `Delete` + `GroupAggregate` +
///                      `Extremum` + `D-07.3` missing-anchor escalation (`ReadCommitted + Shared`);
///        - Topology 5: Fail-Closed `Serializable` (cross-table WAR cycle Mode A / `D-12` +
///                      `KeyedProjection` with `DeleteZero` + `GateDecl`).

///|
priv struct LinRng {
  mut state : UInt32
}

///|
fn LinRng::new(seed : Int32) -> LinRng {
  { state: seed.reinterpret_as_uint() ^ 0x9E3779B9U, }
}

///|
fn LinRng::next_u32(self : LinRng) -> UInt32 {
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn LinRng::next_int(self : LinRng, bound : Int32) -> Int32 {
  (self.next_u32() % bound.reinterpret_as_uint()).reinterpret_as_int()
}

///|
priv struct LinCall {
  interaction : String
  input : @engine.DispatchInput
  summary : String
}

///|
priv struct LinObserved {
  status : RefOutcomeStatus
}

///|
fn lin_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
fn lin_canonical_state_key(
  oracle : RefOracleDb,
  tables : Map[String, Map[String, RefRow]],
) -> String {
  let buf = StringBuilder()
  for ent in oracle.entity_order {
    buf.write_string(ent)
    buf.write_char('{')
    let spec = oracle.entities[ent]
    let tbl = tables.get(ent).unwrap_or(Map([]))
    let pks : Array[String] = []
    for pk, _ in tbl {
      pks.push(pk)
    }
    pks.sort_by(ref_utf8_c_compare)
    for pk in pks {
      let r = tbl[pk]
      buf.write_string(pk)
      buf.write_char('@')
      buf.write_string(r.version.to_string())
      match r.kp_multiplicity {
        Some(m) => {
          buf.write_string("#")
          buf.write_string(m.to_string())
        }
        None => ()
      }
      buf.write_char('(')
      for c in spec.columns() {
        let v = r.cols.get(c.name).unwrap_or(@driver.SqlValue::Null)
        buf.write_string(ref_val_debug(v))
        buf.write_char(',')
      }
      buf.write_string(");")
    }
    buf.write_char('}')
  }
  buf.to_string()
}

///|
fn lin_clone_i64_map(
  m : Map[(String, String), Int64],
) -> Map[(String, String), Int64] {
  let out : Map[(String, String), Int64] = Map([])
  for k, v in m {
    out[k] = v
  }
  out
}

///|
fn lin_status_matches(
  expected : RefDispatchResult,
  actual : RefOutcomeStatus,
  actual_final_tables : Map[String, Map[String, RefRow]],
  ivm_slack : Map[(String, String), Int64],
  last_obs_ver : Map[String, Int64],
) -> Bool {
  match (expected.status, actual) {
    (RefOutcomeStatus::Ok(exp_out), RefOutcomeStatus::Ok(act_out)) =>
      match (exp_out, act_out) {
        (
          @engine.DispatchOutcome::UpdatedVersion(entity=ea, version=ev),
          @engine.DispatchOutcome::UpdatedVersion(entity=eb, version=av),
        ) => {
          if ea != eb {
            return false
          }
          let touched = expected.surviving_touched_by_ent.get(ea).unwrap_or([])
          if touched.length() == 0 {
            av == 0L
          } else {
            let mut max_slack : Int64 = 0L
            for tid in touched {
              let s = ivm_slack.get((ea, tid)).unwrap_or(0L)
              if s > max_slack {
                max_slack = s
              }
            }
            if max_slack == 0L {
              av == ev
            } else {
              // Under D-10 IVM multi-statement increments in the same batch, `av` must lie
              // within `[ev, ev + max_slack]`, be `<= final PG max _version`, and respect
              // monotonic version growth for repeated UpdatedVersion calls on the same entity.
              let mut max_final : Int64 = 0L
              let final_tbl = actual_final_tables.get(ea).unwrap_or(Map([]))
              for _, r in final_tbl {
                if r.version > max_final {
                  max_final = r.version
                }
              }
              let prev_obs = last_obs_ver.get(ea).unwrap_or(0L)
              av >= ev &&
              av <= ev + max_slack &&
              av >= prev_obs &&
              (max_final == 0L || av <= max_final)
            }
          }
        }
        _ => ref_outcome_equal(exp_out, act_out)
      }
    (RefOutcomeStatus::Refused(ec), RefOutcomeStatus::Refused(ac)) => ec == ac
    (RefOutcomeStatus::ConstraintRefused, RefOutcomeStatus::ConstraintRefused) =>
      true
    (
      RefOutcomeStatus::SafetyViolation(ek),
      RefOutcomeStatus::SafetyViolation(ak),
    ) => ek == ak
    (RefOutcomeStatus::InvalidParam, RefOutcomeStatus::InvalidParam) => true
    _ => false
  }
}

///|
fn lin_tables_business_equal(
  oracle : RefOracleDb,
  exp_tables : Map[String, Map[String, RefRow]],
  act_tables : Map[String, Map[String, RefRow]],
) -> Bool {
  for ent in oracle.entity_order {
    let spec = oracle.entities[ent]
    let exp_tbl = exp_tables.get(ent).unwrap_or(Map([]))
    let act_tbl = act_tables.get(ent).unwrap_or(Map([]))
    if exp_tbl.length() != act_tbl.length() {
      return false
    }
    for pk, er in exp_tbl {
      match act_tbl.get(pk) {
        None => return false
        Some(ar) => {
          if er.kp_multiplicity != ar.kp_multiplicity {
            return false
          }
          for c in spec.columns() {
            let ev = er.cols.get(c.name).unwrap_or(@driver.SqlValue::Null)
            let av = ar.cols.get(c.name).unwrap_or(@driver.SqlValue::Null)
            if !ref_values_equal(ev, av) {
              return false
            }
          }
        }
      }
    }
  }
  true
}

///|
fn lin_set_oracle_tables(
  oracle : RefOracleDb,
  src : Map[String, Map[String, RefRow]],
) -> Unit {
  let cloned = ref_clone_tables(src)
  for ent in oracle.entity_order {
    oracle.tables[ent] = cloned.get(ent).unwrap_or(Map([]))
  }
}

///|
/// Backtracking permutation linearizability search (`k <= 6`, `<= 720` permutations)
/// with immediate per-step return-value pruning AND lossless `(used_mask, state_key)`
/// dead-end memoization.
/// Returns `Ok((witness_order, witness_final_tables, explored_nodes))` or a diagnostic `Err`
/// containing exact `seed`, `batch_idx`, and `topology`.
fn lin_find_linearization(
  seed : Int32,
  batch_idx : Int32,
  topology : String,
  oracle : RefOracleDb,
  pre_tables : Map[String, Map[String, RefRow]],
  calls : Array[LinCall],
  observed : Array[LinObserved],
  actual_final_tables : Map[String, Map[String, RefRow]],
) -> Result[(Array[Int32], Map[String, Map[String, RefRow]], Int32), String] {
  let k = calls.length()
  let dead_ends : Map[(Int32, String), Bool] = Map([])
  let nodes : Ref[Int32] = { val: 0, }
  let witness_order : Array[Int32] = []
  let witness_final : Ref[Map[String, Map[String, RefRow]]?] = { val: None, }
  let oracle_err_ref : Ref[String] = { val: "", }

  fn dfs(
    used_mask : Int32,
    depth : Int32,
    cur_tables : Map[String, Map[String, RefRow]],
    cur_slack : Map[(String, String), Int64],
    cur_obs_ver : Map[String, Int64],
  ) -> Bool {
    if depth == k {
      if lin_tables_business_equal(oracle, cur_tables, actual_final_tables) {
        witness_final.val = Some(ref_clone_tables(cur_tables))
        return true
      }
      return false
    }
    let skey_buf = StringBuilder()
    skey_buf.write_string(lin_canonical_state_key(oracle, cur_tables))
    if cur_slack.length() > 0 || cur_obs_ver.length() > 0 {
      skey_buf.write_string("|s:")
      for ent in oracle.entity_order {
        let ov = cur_obs_ver.get(ent).unwrap_or(0L)
        if ov > 0L {
          skey_buf.write_string("\{ent}=\{(ov)};")
        }
        let tbl = cur_tables.get(ent).unwrap_or(Map([]))
        let pks : Array[String] = []
        for pk, _ in tbl {
          pks.push(pk)
        }
        pks.sort_by(ref_utf8_c_compare)
        for pk in pks {
          let sl = cur_slack.get((ent, pk)).unwrap_or(0L)
          if sl > 0L {
            skey_buf.write_string("\{ent}.\{pk}+\{sl},")
          }
        }
      }
    }
    let skey = skey_buf.to_string()
    if dead_ends.contains((used_mask, skey)) {
      return false
    }
    for i = 0; i < k; i = i + 1 {
      let bit = 1 << i
      if (used_mask & bit) != 0 {
        continue
      }
      nodes.val = nodes.val + 1
      lin_set_oracle_tables(oracle, cur_tables)
      let exp_res = oracle.dispatch(calls[i].interaction, input=calls[i].input) catch {
        err => {
          oracle_err_ref.val = ref_oracle_err_str(err)
          return false
        }
      }
      // Accumulate D-10 physical IVM `_version` upper-bound slack for rows refreshed by this call
      let next_slack = lin_clone_i64_map(cur_slack)
      for key, _ in exp_res.ivm_refreshed {
        let dir_layers = exp_res.direct_write_layers.get(key).unwrap_or(0L)
        let ivm_ops = exp_res.host_ivm_refresh_ops.get(key).unwrap_or(0L)
        let anchor_hits = exp_res.lookup_anchor_hits.get(key).unwrap_or(0L)
        let prev_v = exp_res.prev_versions.get(key).unwrap_or(0L)
        let cur_v = match oracle.tables.get(key.0) {
          Some(t) =>
            match t.get(key.1) {
              Some(r) => r.version
              None => prev_v
            }
          None => prev_v
        }
        let oracle_inc = cur_v - prev_v
        let max_inc = if prev_v == 0L {
          1L + ivm_ops + anchor_hits
        } else {
          dir_layers + ivm_ops + anchor_hits
        }
        let extra = if max_inc > oracle_inc { max_inc - oracle_inc } else { 0L }
        if extra > 0L {
          next_slack[key] = next_slack.get(key).unwrap_or(0L) + extra
        }
      }
      if !lin_status_matches(
          exp_res,
          observed[i].status,
          actual_final_tables,
          next_slack,
          cur_obs_ver,
        ) {
        continue
      }
      let next_obs_ver : Map[String, Int64] = Map([])
      for k_e, v_e in cur_obs_ver {
        next_obs_ver[k_e] = v_e
      }
      match observed[i].status {
        RefOutcomeStatus::Ok(
          @engine.DispatchOutcome::UpdatedVersion(entity=ea, version=av),
        ) =>
          if av > next_obs_ver.get(ea).unwrap_or(0L) {
            next_obs_ver[ea] = av
          }
        _ => ()
      }
      let next_tables = ref_clone_tables(oracle.tables)
      witness_order.push(i)
      if dfs(used_mask | bit, depth + 1, next_tables, next_slack, next_obs_ver) {
        return true
      }
      let _ = witness_order.pop()
      if oracle_err_ref.val != "" {
        return false
      }
    }
    dead_ends[(used_mask, skey)] = true
    false
  }

  let ok = dfs(0, 0, pre_tables, Map([]), Map([]))
  if oracle_err_ref.val != "" {
    lin_set_oracle_tables(oracle, pre_tables)
    return Err(
      "[seed=\{seed} batch=\{batch_idx} topo=\{topology}] ORACLE_ERROR: \{oracle_err_ref.val}",
    )
  }
  if ok {
    match witness_final.val {
      Some(wt) => {
        lin_set_oracle_tables(oracle, wt)
        Ok((witness_order, wt, nodes.val))
      }
      None => {
        lin_set_oracle_tables(oracle, pre_tables)
        Err(
          "[seed=\{seed} batch=\{batch_idx} topo=\{topology}] INTERNAL_ERROR: missing witness tables",
        )
      }
    }
  } else {
    lin_set_oracle_tables(oracle, pre_tables)
    let call_buf = StringBuilder()
    for i = 0; i < k; i = i + 1 {
      if i > 0 {
        call_buf.write_string(" | ")
      }
      call_buf.write_string(
        "#\{i}:\{calls[i].summary}=>\{ref_status_debug(observed[i].status)}",
      )
    }
    Err(
      "[seed=\{seed} batch=\{batch_idx} topo=\{topology}] LINEARIZABILITY_VIOLATION: no valid serial order among \{k} concurrent calls (explored=\{nodes.val} nodes); calls=[\{call_buf.to_string()}]",
    )
  }
}

///|
async fn lin_read_all_pg_tables(
  eng : @engine.Engine,
  oracle : RefOracleDb,
) -> Map[String, Map[String, RefRow]] {
  let out : Map[String, Map[String, RefRow]] = Map([])
  for ent in oracle.entity_order {
    let spec = oracle.entities[ent]
    let is_kp = oracle.kp_entities.contains(ent)
    let raw_rows = eng.read_table(ent)
    let m : Map[String, RefRow] = Map([])
    for r in raw_rows {
      let rr = ref_sql_row_to_ref_row(spec, r, is_kp)
      m[rr.id] = rr
    }
    out[ent] = m
  }
  out
}

///|
fn lin_sync_versions_from_pg(
  oracle : RefOracleDb,
  actual_tables : Map[String, Map[String, RefRow]],
) -> Unit {
  for ent in oracle.entity_order {
    match (oracle.tables.get(ent), actual_tables.get(ent)) {
      (Some(ot), Some(at)) =>
        for pk, orow in ot {
          match at.get(pk) {
            Some(arow) => orow.version = arow.version
            None => ()
          }
        }
      _ => ()
    }
  }
}

///|
/// Runs `calls` concurrently across `calls.length()` tasks on PG 18, collecting
/// every call's observed semantic status, any unexpected engine error (deadlock / RetryExhausted),
/// and the post-batch full-table PG snapshot.
async fn lin_run_concurrent_batch_pg(
  eng : @engine.Engine,
  oracle : RefOracleDb,
  calls : Array[LinCall],
) -> (Array[LinObserved], Map[String, Map[String, RefRow]], Int32, String) {
  let k = calls.length()
  let statuses : Array[RefOutcomeStatus] = Array::make(
    k,
    RefOutcomeStatus::Ok(@engine.DispatchOutcome::Unit),
  )
  let deadlocks : Ref[Int32] = { val: 0, }
  let unexpected : Ref[String] = { val: "", }

  @async.with_task_group(fn(group) {
    for i = 0; i < k; i = i + 1 {
      let idx = i
      let c = calls[idx]
      group.spawn_bg(async fn() {
        try {
          let res = eng.dispatch(c.interaction, input=c.input)
          statuses[idx] = RefOutcomeStatus::Ok(res.outcome)
        } catch {
          @engine.EngineError::RetryExhausted(last_sqlstate~, message~, ..) => {
            if last_sqlstate == Some("40P01") {
              deadlocks.val = deadlocks.val + 1
            }
            if unexpected.val == "" {
              let st = last_sqlstate.unwrap_or("none")
              unexpected.val = "call #\{idx} (\{c.summary}) RetryExhausted(\{st}): \{message}"
            }
          }
          err => {
            let classified = ref_engine_err_to_status(err) catch {
              e2 => {
                if unexpected.val == "" {
                  unexpected.val = "call #\{idx} (\{c.summary}) unexpected error: \{ref_oracle_err_str(e2)}"
                }
                RefOutcomeStatus::InvalidParam
              }
            }
            statuses[idx] = classified
          }
        }
      })
    }
  })

  let observed : Array[LinObserved] = []
  for i = 0; i < k; i = i + 1 {
    observed.push({ status: statuses[i], })
  }
  let actual_tables = lin_read_all_pg_tables(eng, oracle)
  (observed, actual_tables, deadlocks.val, unexpected.val)
}

///|
/// Seed a single row synchronously into both PG `Engine` and `RefOracleDb`, asserting exact parity.
async fn lin_seed_both(
  eng : @engine.Engine,
  oracle : RefOracleDb,
  interaction : String,
  input : @engine.DispatchInput,
) -> Unit {
  let _ = oracle.dispatch(interaction, input~) catch {
    err =>
      fail(
        "lin_seed_both oracle error on \{interaction}: \{ref_oracle_err_str(err)}",
      )
  }
  let _ = eng.dispatch(interaction, input~)
  let act = lin_read_all_pg_tables(eng, oracle)
  assert_true(lin_tables_business_equal(oracle, oracle.tables, act))
  lin_sync_versions_from_pg(oracle, act)
}

// ============================================================================
// Topology 1: Single-Anchor Tree (`ReadCommitted + NoGate`)
// ============================================================================

///|
priv enum LinSaVault {
  W
}

///|
priv enum LinSaEntry {
  W
}

///|
fn lin_build_topo1_single_anchor_nogate() -> @ontology.SchemaModule {
  let (v_auth, v_ent, (v_st, v_cap, v_total, v_cnt, v_latest, v_rem)) = @ontology.define_entity(
    LinSaVault::W,
    "lin_sa_vault",
    fn(m) {
      let st = m.state_col("state", states=["open", "checked"], initial_states=[
        "open",
      ])
      let cap = m.registered_int("cap_limit")
      let total = m.derived_int("total_amt")
      let cnt = m.derived_int("entry_cnt")
      let latest = m.derived_int("latest_amt")
      let rem = m.derived_int("remaining_cap")
      (st, cap, total, cnt, latest, rem)
    },
  )
  let (e_auth, _e_ent, (e_vid, e_amt, e_seq, e_st)) = @ontology.define_entity(
    LinSaEntry::W,
    "lin_sa_entry",
    fn(m) {
      let vid = m.fact_ref(v_ent, "vault_id")
      let amt = m.fact_int("amt")
      let seq = m.fact_int("seq")
      let st = m.state_col("state", states=["active", "void"], initial_states=[
        "active", "void",
      ])
      (vid, amt, seq, st)
    },
  )

  let d_total = v_auth.define_derived(
    v_total,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="lin_sa_entry",
      group_by_fks=[@ontology.FkPair::new("vault_id")],
      agg=@ontology.AggOp::Sum(@ontology.field_expr(e_amt)),
      filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(e_st),
          @ontology.Expr::LitString("active"),
        ),
      ),
    ),
  )
  let d_cnt = v_auth.define_derived(
    v_cnt,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="lin_sa_entry",
      group_by_fks=[@ontology.FkPair::new("vault_id")],
      agg=@ontology.AggOp::Count,
      filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(e_st),
          @ontology.Expr::LitString("active"),
        ),
      ),
    ),
  )
  let d_latest = v_auth.define_derived(
    v_latest,
    @ontology.DerivedDef::Extremum(
      source_entity="lin_sa_entry",
      group_by_fks=[@ontology.FkPair::new("vault_id")],
      kind=@ontology.ExtremumKind::Latest,
      order_col="seq",
      value_col="amt",
      filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(e_st),
          @ontology.Expr::LitString("active"),
        ),
      ),
    ),
  )
  let d_rem = v_auth.define_derived(
    v_rem,
    @ontology.DerivedDef::SameRowScalar(
      expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Sub,
        @ontology.field_expr(v_cap),
        @ontology.field_expr(v_total),
      ),
    ),
  )

  let b_entry_strict = e_auth.export_birth(
    "b_sa_strict",
    body=@ontology.patch_stmt([
      @ontology.birth_set(e_auth, e_vid, @ontology.Expr::Param("vault_id")),
      @ontology.birth_set(e_auth, e_amt, @ontology.Expr::Param("amt")),
      @ontology.birth_set(e_auth, e_seq, @ontology.Expr::Param("seq")),
      @ontology.birth_state(e_auth, e_st, "active"),
    ]),
  )
  let b_entry_branch = e_auth.export_birth(
    "b_sa_branch",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Binary(
        @ontology.BinaryOp::Lte,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.Expr::EntityCol(
            entity="lin_sa_vault",
            row_id_expr=@ontology.Expr::Param("vault_id"),
            col="total_amt",
          ),
          @ontology.Expr::Param("amt"),
        ),
        @ontology.Expr::EntityCol(
          entity="lin_sa_vault",
          row_id_expr=@ontology.Expr::Param("vault_id"),
          col="cap_limit",
        ),
      ),
      then_branch=@ontology.patch_stmt([
        @ontology.birth_set(e_auth, e_vid, @ontology.Expr::Param("vault_id")),
        @ontology.birth_set(e_auth, e_amt, @ontology.Expr::Param("amt")),
        @ontology.birth_set(e_auth, e_seq, @ontology.Expr::Param("seq")),
        @ontology.birth_state(e_auth, e_st, "active"),
      ]),
      else_branch=@ontology.patch_stmt([
        @ontology.birth_set(e_auth, e_vid, @ontology.Expr::Param("vault_id")),
        @ontology.birth_set(e_auth, e_amt, @ontology.Expr::Param("amt")),
        @ontology.birth_set(e_auth, e_seq, @ontology.Expr::Param("seq")),
        @ontology.birth_state(e_auth, e_st, "void"),
      ]),
    ),
  )
  let tr_bump_cap = v_auth.export_transition(
    "tr_bump_cap",
    body=@ontology.patch_stmt([
      @ontology.patch_add(v_auth, v_cap, @ontology.Expr::Param("delta")),
      @ontology.patch_state(v_auth, v_st, "checked"),
    ]),
  )

  // Same-row GateDecl on `lin_sa_vault` (refuses cap reduction below `total_amt`)
  let g_vault_cap = v_auth.define_gate(
    "g_sa_vault_cap",
    entered_state="checked",
    refusal_code="vault_cap_below_total",
    predicate=@ontology.Expr::Binary(
      @ontology.BinaryOp::Lte,
      @ontology.field_expr(v_total),
      @ontology.field_expr(v_cap),
    ),
  )

  // Static anchor-covered caller guard for `add_entry_strict` (stays `ReadCommitted + NoGate`)
  let strict_cap_guard = @ontology.PolicyExpr::Predicate(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Lte,
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Add,
        @ontology.Expr::EntityCol(
          entity="lin_sa_vault",
          row_id_expr=@ontology.Expr::Param("vault_id"),
          col="total_amt",
        ),
        @ontology.Expr::Param("amt"),
      ),
      @ontology.Expr::EntityCol(
        entity="lin_sa_vault",
        row_id_expr=@ontology.Expr::Param("vault_id"),
        col="cap_limit",
      ),
    ),
  )

  @ontology.SchemaModule::new(
    "lin_topo1_mod",
    entities=[
      v_auth.build_spec(derived=[d_total, d_cnt, d_latest, d_rem], gates=[
        g_vault_cap,
      ]),
      e_auth.build_spec(foreign_keys=[
        {
          name: "fk_lin_sa_entry_vault",
          child_fk_col: "vault_id",
          target_entity: "lin_sa_vault",
          parent_ref_col: "id",
        },
      ]),
    ],
    interactions=[
      @ontology.InteractionDecl::new(
        "add_entry_strict",
        params=[
          lin_param("entry_id", @ontology.ColumnValueType::Text),
          lin_param("vault_id", @ontology.ColumnValueType::Text),
          lin_param("amt", @ontology.ColumnValueType::Int64),
          lin_param("seq", @ontology.ColumnValueType::Int64),
        ],
        caller_guards=[("over_vault_limit", strict_cap_guard)],
        actions=[
          @ontology.bind_birth_action(
            "a_aes",
            b_entry_strict,
            id_expr=@ontology.Expr::Param("entry_id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="lin_sa_entry"),
      ),
      @ontology.InteractionDecl::new(
        "add_entry_branch",
        params=[
          lin_param("entry_id", @ontology.ColumnValueType::Text),
          lin_param("vault_id", @ontology.ColumnValueType::Text),
          lin_param("amt", @ontology.ColumnValueType::Int64),
          lin_param("seq", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_aeb",
            b_entry_branch,
            id_expr=@ontology.Expr::Param("entry_id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::Projected(
          entity="lin_sa_entry",
          cols=ReadOnlyArray::from_array([@ontology.project_field(e_st)]),
        ),
      ),
      @ontology.InteractionDecl::new(
        "bump_vault_cap",
        params=[
          lin_param("vault_id", @ontology.ColumnValueType::Text),
          lin_param("delta", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_action(
            "a_bvc",
            tr_bump_cap,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("vault_id"),
              extra_filter=None,
            ),
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="lin_sa_vault"),
      ),
    ],
  )
}

// ============================================================================
// Topology 2: Single-Anchor Tree (`ReadCommitted + Shared / Exclusive`)
// with `PolicyExpr::Has` / `OnlyBy`, `ChildFkReverseLookup`, Cascade
// ============================================================================

///|
priv enum LinRoom {
  W
}

///|
priv enum LinSeat {
  W
}

///|
fn lin_build_topo2_single_anchor_shared_excl() -> @ontology.SchemaModule {
  let (r_auth, r_ent, (r_owner, r_cap, r_st, r_booked, r_top_prio)) = @ontology.define_entity(
    LinRoom::W,
    "lin_room",
    fn(m) {
      let own = m.fact_string("owner_id")
      let cap = m.fact_int("cap")
      let st = m.state_col("state", states=["open", "closed"], initial_states=[
        "open",
      ])
      let booked = m.derived_int("booked_cnt")
      let top = m.derived_int("top_prio")
      (own, cap, st, booked, top)
    },
  )
  let (s_auth, _s_ent, (s_rid, s_guest, s_prio, s_st)) = @ontology.define_entity(
    LinSeat::W,
    "lin_seat",
    fn(m) {
      let rid = m.fact_ref(r_ent, "room_id")
      let guest = m.fact_string("guest_id")
      let prio = m.fact_int("prio")
      let st = m.state_col("state", states=["held", "declined", "cancelled"], initial_states=[
        "held", "declined",
      ])
      (rid, guest, prio, st)
    },
  )
  let d_booked = r_auth.define_derived(
    r_booked,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="lin_seat",
      group_by_fks=[@ontology.FkPair::new("room_id")],
      agg=@ontology.AggOp::Count,
      filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(s_st),
          @ontology.Expr::LitString("held"),
        ),
      ),
    ),
  )
  let d_top = r_auth.define_derived(
    r_top_prio,
    @ontology.DerivedDef::Extremum(
      source_entity="lin_seat",
      group_by_fks=[@ontology.FkPair::new("room_id")],
      kind=@ontology.ExtremumKind::Latest,
      order_col="prio",
      value_col="prio",
      filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(s_st),
          @ontology.Expr::LitString("held"),
        ),
      ),
    ),
  )

  let b_room = r_auth.export_birth(
    "b_lin_room",
    body=@ontology.patch_stmt([
      @ontology.birth_set(r_auth, r_owner, @ontology.Expr::CallerId),
      @ontology.birth_set(r_auth, r_cap, @ontology.Expr::Param("cap")),
      @ontology.birth_state(r_auth, r_st, "open"),
    ]),
  )
  let can_book = @ontology.Expr::Binary(
    @ontology.BinaryOp::And,
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::EntityCol(
        entity="lin_room",
        row_id_expr=@ontology.Expr::Param("room_id"),
        col="state",
      ),
      @ontology.Expr::LitString("open"),
    ),
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Lt,
      @ontology.Expr::EntityCol(
        entity="lin_room",
        row_id_expr=@ontology.Expr::Param("room_id"),
        col="booked_cnt",
      ),
      @ontology.Expr::EntityCol(
        entity="lin_room",
        row_id_expr=@ontology.Expr::Param("room_id"),
        col="cap",
      ),
    ),
  )
  let b_seat = s_auth.export_birth(
    "b_lin_seat",
    body=@ontology.TransitionStmt::Branch(
      cond=can_book,
      then_branch=@ontology.patch_stmt([
        @ontology.birth_set(s_auth, s_rid, @ontology.Expr::Param("room_id")),
        @ontology.birth_set(s_auth, s_guest, @ontology.Expr::CallerId),
        @ontology.birth_set(s_auth, s_prio, @ontology.Expr::Param("prio")),
        @ontology.birth_state(s_auth, s_st, "held"),
      ]),
      else_branch=@ontology.patch_stmt([
        @ontology.birth_set(s_auth, s_rid, @ontology.Expr::Param("room_id")),
        @ontology.birth_set(s_auth, s_guest, @ontology.Expr::CallerId),
        @ontology.birth_set(s_auth, s_prio, @ontology.Expr::Param("prio")),
        @ontology.birth_state(s_auth, s_st, "declined"),
      ]),
    ),
  )
  let tr_cancel_seat = s_auth.export_transition(
    "tr_lin_cancel_seat",
    from_states=Some(["held"]),
    body=@ontology.patch_stmt([@ontology.patch_state(s_auth, s_st, "cancelled")]),
  )
  let tr_close_room = r_auth.export_transition(
    "tr_lin_close_room",
    body=@ontology.patch_stmt([@ontology.patch_state(r_auth, r_st, "closed")]),
  )

  // Caller must NOT already hold an active seat in this room (`PolicyExpr::Has` anchored on `room_id`)
  let no_dup_held_guard = @ontology.PolicyExpr::Not(
    @ontology.PolicyExpr::Has(
      entity="lin_seat",
      predicate=@ontology.PolicyExpr::Predicate(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::And,
          @ontology.Expr::Binary(
            @ontology.BinaryOp::Eq,
            @ontology.field_expr(s_rid),
            @ontology.Expr::Param("room_id"),
          ),
          @ontology.Expr::Binary(
            @ontology.BinaryOp::And,
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(s_guest),
              @ontology.Expr::CallerId,
            ),
            @ontology.Expr::Binary(
              @ontology.BinaryOp::Eq,
              @ontology.field_expr(s_st),
              @ontology.Expr::LitString("held"),
            ),
          ),
        ),
      ),
    ),
  )
  let owner_only = @ontology.PolicyExpr::Predicate(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::EntityCol(
        entity="lin_room",
        row_id_expr=@ontology.Expr::Param("room_id"),
        col="owner_id",
      ),
      @ontology.Expr::CallerId,
    ),
  )

  @ontology.SchemaModule::new(
    "lin_topo2_mod",
    entities=[
      r_auth.build_spec(derived=[d_booked, d_top]),
      s_auth.build_spec(foreign_keys=[
        {
          name: "fk_lin_seat_room",
          child_fk_col: "room_id",
          target_entity: "lin_room",
          parent_ref_col: "id",
        },
      ]),
    ],
    interactions=[
      @ontology.InteractionDecl::new(
        "create_room",
        params=[
          lin_param("room_id", @ontology.ColumnValueType::Text),
          lin_param("cap", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_cr",
            b_room,
            id_expr=@ontology.Expr::Param("room_id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="lin_room"),
      ),
      @ontology.InteractionDecl::new(
        "reserve_seat",
        params=[
          lin_param("seat_id", @ontology.ColumnValueType::Text),
          lin_param("room_id", @ontology.ColumnValueType::Text),
          lin_param("prio", @ontology.ColumnValueType::Int64),
        ],
        caller_guards=[("already_holds_seat", no_dup_held_guard)],
        actions=[
          @ontology.bind_birth_action(
            "a_rs",
            b_seat,
            id_expr=@ontology.Expr::Param("seat_id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::Projected(
          entity="lin_seat",
          cols=ReadOnlyArray::from_array([@ontology.project_field(s_st)]),
        ),
      ),
      @ontology.InteractionDecl::new(
        "cancel_seat",
        params=[lin_param("seat_id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "a_cs",
            tr_cancel_seat,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("seat_id"),
              extra_filter=None,
            ),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "close_room",
        params=[lin_param("room_id", @ontology.ColumnValueType::Text)],
        caller_guards=[("not_room_owner", owner_only)],
        actions=[
          @ontology.bind_action(
            "a_clr",
            tr_close_room,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("room_id"),
              extra_filter=None,
            ),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "close_owner_rooms",
        params=[lin_param("owner_id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "a_clor",
            tr_close_room,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="owner_id",
              scalar=@ontology.ScalarRef::ParamScalar("owner_id"),
              extra_filter=None,
            ),
          ),
        ],
      ),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "r_lin_close_room_cancels",
        r_ent,
        cause_state="closed",
        tr_cancel_seat,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="room_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
    ],
  )
}

// ============================================================================
// Topology 3: Double-Parent Diamond (`ReadCommitted + Shared / Exclusive`)
// with `Branch`, `GateDecl`, `Lookup`, `GroupAggregate`, `Extremum`, Cascades
// ============================================================================

///|
priv enum LinDiaDemand {
  W
}

///|
priv enum LinDiaWallet {
  W
}

///|
priv enum LinDiaBid {
  W
}

///|
fn lin_build_topo3_diamond() -> @ontology.SchemaModule {
  let (d_auth, d_ent, (d_st, d_cap, d_tag, d_active, d_latest)) = @ontology.define_entity(
    LinDiaDemand::W,
    "lin_dia_demand",
    fn(m) {
      let st = m.state_col("state", states=["open", "closed"], initial_states=[
        "open",
      ])
      let cap = m.fact_int("cap")
      let tag = m.registered_string("tag")
      let active = m.derived_int("active_holds")
      let latest = m.derived_int("latest_bid_amt")
      (st, cap, tag, active, latest)
    },
  )
  let (w_auth, w_ent, (w_st, w_bal, w_res)) = @ontology.define_entity(
    LinDiaWallet::W,
    "lin_dia_wallet",
    fn(m) {
      let st = m.state_col("state", states=["active", "frozen"], initial_states=[
        "active",
      ])
      let bal = m.fact_int("balance")
      let res = m.derived_int("reserved")
      (st, bal, res)
    },
  )
  let (b_auth, _b_ent, (b_did, b_wid, b_amt, b_seq, b_dtag, b_st)) = @ontology.define_entity(
    LinDiaBid::W,
    "lin_dia_bid",
    fn(m) {
      let did = m.fact_ref(d_ent, "demand_id")
      let wid = m.fact_ref(w_ent, "wallet_id")
      let amt = m.fact_int("amt")
      let seq = m.fact_int("seq")
      let dtag = m.derived_string("demand_tag")
      let st = m.state_col("state", states=["held", "declined", "cancelled"], initial_states=[
        "held", "declined",
      ])
      (did, wid, amt, seq, dtag, st)
    },
  )

  let d_active_def = d_auth.define_derived(
    d_active,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="lin_dia_bid",
      group_by_fks=[@ontology.FkPair::new("demand_id")],
      agg=@ontology.AggOp::Count,
      filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(b_st),
          @ontology.Expr::LitString("held"),
        ),
      ),
    ),
  )
  let d_latest_def = d_auth.define_derived(
    d_latest,
    @ontology.DerivedDef::Extremum(
      source_entity="lin_dia_bid",
      group_by_fks=[@ontology.FkPair::new("demand_id")],
      kind=@ontology.ExtremumKind::Latest,
      order_col="seq",
      value_col="amt",
      filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(b_st),
          @ontology.Expr::LitString("held"),
        ),
      ),
    ),
  )
  let w_res_def = w_auth.define_derived(
    w_res,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="lin_dia_bid",
      group_by_fks=[@ontology.FkPair::new("wallet_id")],
      agg=@ontology.AggOp::Sum(@ontology.field_expr(b_amt)),
      filter=Some(
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Eq,
          @ontology.field_expr(b_st),
          @ontology.Expr::LitString("held"),
        ),
      ),
    ),
  )
  let b_dtag_def = b_auth.define_derived(
    b_dtag,
    @ontology.DerivedDef::Lookup(
      pointer_fk=@ontology.FkPair::new("demand_id"),
      target_entity="lin_dia_demand",
      target_col="tag",
    ),
  )

  let b_dem = d_auth.export_birth(
    "b_lin_dem",
    body=@ontology.patch_stmt([
      @ontology.birth_set(d_auth, d_cap, @ontology.Expr::Param("cap")),
      @ontology.birth_set(d_auth, d_tag, @ontology.Expr::Param("tag")),
      @ontology.birth_state(d_auth, d_st, "open"),
    ]),
  )
  let b_wal = w_auth.export_birth(
    "b_lin_wal",
    body=@ontology.patch_stmt([
      @ontology.birth_set(w_auth, w_bal, @ontology.Expr::Param("balance")),
      @ontology.birth_state(w_auth, w_st, "active"),
    ]),
  )
  let can_hold = @ontology.Expr::Binary(
    @ontology.BinaryOp::And,
    @ontology.Expr::Binary(
      @ontology.BinaryOp::And,
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::EntityCol(
          entity="lin_dia_demand",
          row_id_expr=@ontology.Expr::Param("demand_id"),
          col="state",
        ),
        @ontology.Expr::LitString("open"),
      ),
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Lt,
        @ontology.Expr::EntityCol(
          entity="lin_dia_demand",
          row_id_expr=@ontology.Expr::Param("demand_id"),
          col="active_holds",
        ),
        @ontology.Expr::EntityCol(
          entity="lin_dia_demand",
          row_id_expr=@ontology.Expr::Param("demand_id"),
          col="cap",
        ),
      ),
    ),
    @ontology.Expr::Binary(
      @ontology.BinaryOp::And,
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::EntityCol(
          entity="lin_dia_wallet",
          row_id_expr=@ontology.Expr::Param("wallet_id"),
          col="state",
        ),
        @ontology.Expr::LitString("active"),
      ),
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Lte,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.Expr::EntityCol(
            entity="lin_dia_wallet",
            row_id_expr=@ontology.Expr::Param("wallet_id"),
            col="reserved",
          ),
          @ontology.Expr::Param("amt"),
        ),
        @ontology.Expr::EntityCol(
          entity="lin_dia_wallet",
          row_id_expr=@ontology.Expr::Param("wallet_id"),
          col="balance",
        ),
      ),
    ),
  )
  let b_place_branch = b_auth.export_birth(
    "b_lin_place_branch",
    body=@ontology.TransitionStmt::Branch(
      cond=can_hold,
      then_branch=@ontology.patch_stmt([
        @ontology.birth_set(b_auth, b_did, @ontology.Expr::Param("demand_id")),
        @ontology.birth_set(b_auth, b_wid, @ontology.Expr::Param("wallet_id")),
        @ontology.birth_set(b_auth, b_amt, @ontology.Expr::Param("amt")),
        @ontology.birth_set(b_auth, b_seq, @ontology.Expr::Param("seq")),
        @ontology.birth_state(b_auth, b_st, "held"),
      ]),
      else_branch=@ontology.patch_stmt([
        @ontology.birth_set(b_auth, b_did, @ontology.Expr::Param("demand_id")),
        @ontology.birth_set(b_auth, b_wid, @ontology.Expr::Param("wallet_id")),
        @ontology.birth_set(b_auth, b_amt, @ontology.Expr::Param("amt")),
        @ontology.birth_set(b_auth, b_seq, @ontology.Expr::Param("seq")),
        @ontology.birth_state(b_auth, b_st, "declined"),
      ]),
    ),
  )
  let b_place_gated = b_auth.export_birth(
    "b_lin_place_gated",
    body=@ontology.patch_stmt([
      @ontology.birth_set(b_auth, b_did, @ontology.Expr::Param("demand_id")),
      @ontology.birth_set(b_auth, b_wid, @ontology.Expr::Param("wallet_id")),
      @ontology.birth_set(b_auth, b_amt, @ontology.Expr::Param("amt")),
      @ontology.birth_set(b_auth, b_seq, @ontology.Expr::Param("seq")),
      @ontology.birth_state(b_auth, b_st, "held"),
    ]),
  )
  let tr_cancel_bid = b_auth.export_transition(
    "tr_lin_cancel_bid",
    from_states=Some(["held"]),
    body=@ontology.patch_stmt([@ontology.patch_state(b_auth, b_st, "cancelled")]),
  )
  let tr_close_dem = d_auth.export_transition(
    "tr_lin_close_dem",
    body=@ontology.patch_stmt([@ontology.patch_state(d_auth, d_st, "closed")]),
  )
  let tr_rename_dem = d_auth.export_transition(
    "tr_lin_rename_dem",
    body=@ontology.patch_stmt([
      @ontology.patch_set(d_auth, d_tag, @ontology.Expr::Param("tag")),
    ]),
  )
  let tr_freeze_wal = w_auth.export_transition(
    "tr_lin_freeze_wal",
    body=@ontology.patch_stmt([@ontology.patch_state(w_auth, w_st, "frozen")]),
  )

  let dia_guard = @ontology.PolicyExpr::Predicate(can_hold)

  @ontology.SchemaModule::new(
    "lin_topo3_mod",
    entities=[
      d_auth.build_spec(derived=[d_active_def, d_latest_def]),
      w_auth.build_spec(derived=[w_res_def]),
      b_auth.build_spec(
        foreign_keys=[
          {
            name: "fk_lin_dia_bid_d",
            child_fk_col: "demand_id",
            target_entity: "lin_dia_demand",
            parent_ref_col: "id",
          },
          {
            name: "fk_lin_dia_bid_w",
            child_fk_col: "wallet_id",
            target_entity: "lin_dia_wallet",
            parent_ref_col: "id",
          },
        ],
        derived=[b_dtag_def],
      ),
    ],
    interactions=[
      @ontology.InteractionDecl::new(
        "create_demand",
        params=[
          lin_param("demand_id", @ontology.ColumnValueType::Text),
          lin_param("cap", @ontology.ColumnValueType::Int64),
          lin_param("tag", @ontology.ColumnValueType::Text),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_cd",
            b_dem,
            id_expr=@ontology.Expr::Param("demand_id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "create_wallet",
        params=[
          lin_param("wallet_id", @ontology.ColumnValueType::Text),
          lin_param("balance", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_cw",
            b_wal,
            id_expr=@ontology.Expr::Param("wallet_id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "place_bid",
        params=[
          lin_param("bid_id", @ontology.ColumnValueType::Text),
          lin_param("demand_id", @ontology.ColumnValueType::Text),
          lin_param("wallet_id", @ontology.ColumnValueType::Text),
          lin_param("amt", @ontology.ColumnValueType::Int64),
          lin_param("seq", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_pb",
            b_place_branch,
            id_expr=@ontology.Expr::Param("bid_id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::Projected(
          entity="lin_dia_bid",
          cols=ReadOnlyArray::from_array([
            @ontology.project_field(b_st),
            @ontology.project_field(b_dtag),
          ]),
        ),
      ),
      @ontology.InteractionDecl::new(
        "place_bid_gated",
        params=[
          lin_param("bid_id", @ontology.ColumnValueType::Text),
          lin_param("demand_id", @ontology.ColumnValueType::Text),
          lin_param("wallet_id", @ontology.ColumnValueType::Text),
          lin_param("amt", @ontology.ColumnValueType::Int64),
          lin_param("seq", @ontology.ColumnValueType::Int64),
        ],
        caller_guards=[("diamond_gate_exceeded", dia_guard)],
        actions=[
          @ontology.bind_birth_action(
            "a_pbg",
            b_place_gated,
            id_expr=@ontology.Expr::Param("bid_id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="lin_dia_bid"),
      ),
      @ontology.InteractionDecl::new(
        "cancel_bid",
        params=[lin_param("bid_id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "a_cb",
            tr_cancel_bid,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("bid_id"),
              extra_filter=None,
            ),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "close_demand",
        params=[lin_param("demand_id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "a_cld",
            tr_close_dem,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("demand_id"),
              extra_filter=None,
            ),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "rename_demand_tag",
        params=[
          lin_param("demand_id", @ontology.ColumnValueType::Text),
          lin_param("tag", @ontology.ColumnValueType::Text),
        ],
        actions=[
          @ontology.bind_action(
            "a_rnd",
            tr_rename_dem,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("demand_id"),
              extra_filter=None,
            ),
          ),
        ],
        outcome=@ontology.OutcomeSpec::UpdatedVersion(entity="lin_dia_demand"),
      ),
      @ontology.InteractionDecl::new(
        "freeze_wallet",
        params=[lin_param("wallet_id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "a_fw",
            tr_freeze_wal,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("wallet_id"),
              extra_filter=None,
            ),
          ),
        ],
      ),
    ],
    cascade_rules=[
      @ontology.bind_transition_on_enter(
        "r_lin_close_dem_bids",
        d_ent,
        cause_state="closed",
        tr_cancel_bid,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="demand_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
      @ontology.bind_transition_on_enter(
        "r_lin_freeze_wal_bids",
        w_ent,
        cause_state="frozen",
        tr_cancel_bid,
        match_spec=@ontology.MatchSpec::MatchByColEq(
          target_col="wallet_id",
          scalar=@ontology.ScalarRef::CausePkScalar,
          extra_filter=None,
        ),
      ),
    ],
  )
}

// ============================================================================
// Topology 4: Mutable `Lookup` + `Branch` + `Delete` + `GroupAggregate` +
// `Extremum` + `D-07.3` Missing-Anchor Escalation (`ReadCommitted + Shared`)
// ============================================================================

///|
priv enum LinT4Tier {
  W
}

///|
priv enum LinT4Acct {
  W
}

///|
priv enum LinT4Card {
  W
}

///|
fn lin_build_topo4_mutable_lookup_branch_delete() -> @ontology.SchemaModule {
  let (t_auth, t_ent, t_score) = @ontology.define_entity(
    LinT4Tier::W,
    "lin_t4_tier",
    fn(m) { m.fact_int("score") },
  )
  let (a_auth, a_ent, (a_st, a_sum, a_max)) = @ontology.define_entity(
    LinT4Acct::W,
    "lin_t4_acct",
    fn(m) {
      let st = m.state_col("state", states=["open"], initial_states=["open"])
      let sum = m.derived_int("sum_eff")
      let mx = m.derived_int("max_eff")
      (st, sum, mx)
    },
  )
  let (c_auth, _c_ent, (c_aid, c_tid, c_bonus, c_tscore, c_eff, c_st)) = @ontology.define_entity(
    LinT4Card::W,
    "lin_t4_card",
    fn(m) {
      let aid = m.fact_ref(a_ent, "acct_id")
      let tid = m.registered_ref(t_ent, "tier_id", nullable=true)
      let bonus = m.registered_int("bonus")
      let tscore = m.derived_int("tier_score")
      let eff = m.derived_int("eff_score")
      let st = m.state_col("state", states=["live", "tuned"], initial_states=[
        "live",
      ])
      (aid, tid, bonus, tscore, eff, st)
    },
  )

  let d_tscore = c_auth.define_derived(
    c_tscore,
    @ontology.DerivedDef::Lookup(
      pointer_fk=@ontology.FkPair::new("tier_id"),
      target_entity="lin_t4_tier",
      target_col="score",
    ),
  )
  let d_eff = c_auth.define_derived(
    c_eff,
    @ontology.DerivedDef::SameRowScalar(
      expr=@ontology.Expr::Binary(
        @ontology.BinaryOp::Add,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Coalesce,
          @ontology.field_expr(c_tscore),
          @ontology.Expr::LitInt(0L),
        ),
        @ontology.field_expr(c_bonus),
      ),
    ),
  )
  let d_sum = a_auth.define_derived(
    a_sum,
    @ontology.DerivedDef::GroupAggregate(
      source_entity="lin_t4_card",
      group_by_fks=[@ontology.FkPair::new("acct_id")],
      agg=@ontology.AggOp::Sum(@ontology.field_expr(c_eff)),
      filter=None,
    ),
  )
  let d_max = a_auth.define_derived(
    a_max,
    @ontology.DerivedDef::Extremum(
      source_entity="lin_t4_card",
      group_by_fks=[@ontology.FkPair::new("acct_id")],
      kind=@ontology.ExtremumKind::Latest,
      order_col="eff_score",
      value_col="eff_score",
      filter=None,
    ),
  )

  let b_tier = t_auth.export_birth(
    "b_t4_tier",
    body=@ontology.patch_stmt([
      @ontology.birth_set(t_auth, t_score, @ontology.Expr::Param("score")),
    ]),
  )
  let b_acct = a_auth.export_birth(
    "b_t4_acct",
    body=@ontology.patch_stmt([@ontology.birth_state(a_auth, a_st, "open")]),
  )
  let b_card = c_auth.export_birth(
    "b_t4_card",
    body=@ontology.patch_stmt([
      @ontology.birth_set(c_auth, c_aid, @ontology.Expr::Param("acct_id")),
      @ontology.birth_set(c_auth, c_tid, @ontology.Expr::Param("tier_id")),
      @ontology.birth_set(c_auth, c_bonus, @ontology.Expr::Param("bonus")),
      @ontology.birth_state(c_auth, c_st, "live"),
    ]),
  )
  // Branch: conditionally repoints `tier_id` OR leaves `tier_id` untouched & bumps `bonus`
  // (exercises both `H-M03-S2-01` & `DEF-M03-S2-01` under live concurrency!).
  let tr_tune_card = c_auth.export_transition(
    "tr_t4_tune_card",
    body=@ontology.TransitionStmt::Branch(
      cond=@ontology.Expr::Param("do_repoint"),
      then_branch=@ontology.patch_stmt([
        @ontology.patch_set(c_auth, c_tid, @ontology.Expr::Param("new_tier_id")),
        @ontology.patch_state(c_auth, c_st, "tuned"),
      ]),
      else_branch=@ontology.patch_stmt([
        @ontology.patch_add(
          c_auth,
          c_bonus,
          @ontology.Expr::Param("bonus_delta"),
        ),
        @ontology.patch_state(c_auth, c_st, "tuned"),
      ]),
    ),
  )
  let tr_del_card = c_auth.export_transition(
    "tr_t4_del_card",
    body=@ontology.delete_stmt(c_auth),
  )

  @ontology.SchemaModule::new(
    "lin_topo4_mod",
    entities=[
      t_auth.build_spec(),
      a_auth.build_spec(derived=[d_sum, d_max]),
      c_auth.build_spec(
        foreign_keys=[
          {
            name: "fk_lin_t4_card_acct",
            child_fk_col: "acct_id",
            target_entity: "lin_t4_acct",
            parent_ref_col: "id",
          },
          {
            name: "fk_lin_t4_card_tier",
            child_fk_col: "tier_id",
            target_entity: "lin_t4_tier",
            parent_ref_col: "id",
          },
        ],
        derived=[d_tscore, d_eff],
      ),
    ],
    interactions=[
      @ontology.InteractionDecl::new(
        "create_tier",
        params=[
          lin_param("tier_id", @ontology.ColumnValueType::Text),
          lin_param("score", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_ct",
            b_tier,
            id_expr=@ontology.Expr::Param("tier_id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "create_acct",
        params=[lin_param("acct_id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_birth_action(
            "a_ca",
            b_acct,
            id_expr=@ontology.Expr::Param("acct_id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="lin_t4_acct"),
      ),
      @ontology.InteractionDecl::new(
        "add_card",
        params=[
          lin_param("card_id", @ontology.ColumnValueType::Text),
          lin_param("acct_id", @ontology.ColumnValueType::Text),
          lin_param("tier_id", @ontology.ColumnValueType::Text, required=false),
          lin_param("bonus", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_ac",
            b_card,
            id_expr=@ontology.Expr::Param("card_id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::Projected(
          entity="lin_t4_card",
          cols=ReadOnlyArray::from_array([
            @ontology.project_field(c_eff),
            @ontology.project_field(c_st),
          ]),
        ),
      ),
      @ontology.InteractionDecl::new(
        "tune_card",
        params=[
          lin_param("card_id", @ontology.ColumnValueType::Text),
          lin_param("acct_id", @ontology.ColumnValueType::Text),
          lin_param("do_repoint", @ontology.ColumnValueType::Bool),
          lin_param(
            "new_tier_id",
            @ontology.ColumnValueType::Text,
            required=false,
          ),
          lin_param("bonus_delta", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_action(
            "a_tc",
            tr_tune_card,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("card_id"),
              extra_filter=Some(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(c_aid),
                  @ontology.Expr::Param("acct_id"),
                ),
              ),
            ),
          ),
        ],
        outcome=@ontology.OutcomeSpec::Projected(
          entity="lin_t4_card",
          cols=ReadOnlyArray::from_array([
            @ontology.project_field(c_eff),
            @ontology.project_field(c_st),
          ]),
        ),
      ),
      @ontology.InteractionDecl::new(
        "delete_card",
        params=[
          lin_param("card_id", @ontology.ColumnValueType::Text),
          lin_param("acct_id", @ontology.ColumnValueType::Text),
        ],
        actions=[
          @ontology.bind_action(
            "a_dc",
            tr_del_card,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("card_id"),
              extra_filter=Some(
                @ontology.Expr::Binary(
                  @ontology.BinaryOp::Eq,
                  @ontology.field_expr(c_aid),
                  @ontology.Expr::Param("acct_id"),
                ),
              ),
            ),
          ),
        ],
      ),
    ],
  )
}

// ============================================================================
// Topology 5: Fail-Closed `Serializable` (Cross-Table WAR Cycle Mode A / D-12
// + `KeyedProjection` with `DeleteZero` + `GateDecl`)
// ============================================================================

///|
priv enum LinWarA {
  W
}

///|
priv enum LinWarB {
  W
}

///|
priv enum LinKpSum {
  W
}

///|
fn lin_build_topo5_fail_closed_serializable() -> @ontology.SchemaModule {
  let (a_auth, _a_ent, (a_grp, a_val, a_st)) = @ontology.define_entity(
    LinWarA::W,
    "lin_war_a",
    fn(m) {
      let grp = m.fact_string("grp")
      let val = m.registered_int("val")
      let st = m.state_col("state", states=["live", "swapped"], initial_states=[
        "live",
      ])
      (grp, val, st)
    },
  )
  let (b_auth, _b_ent, (b_val, b_st)) = @ontology.define_entity(
    LinWarB::W,
    "lin_war_b",
    fn(m) {
      let val = m.registered_int("val")
      let st = m.state_col("state", states=["live", "swapped"], initial_states=[
        "live",
      ])
      (val, st)
    },
  )
  let (kp_auth, _kp_ent, (_kp_grp, kp_cnt, kp_sum)) = @ontology.define_entity(
    LinKpSum::W,
    "lin_kp_sum",
    fn(m) {
      let grp = m.fact_string("grp")
      let cnt = m.derived_int("row_cnt")
      let sum = m.derived_int("sum_val")
      (grp, cnt, sum)
    },
  )
  let d_kp_cnt = kp_auth.define_derived(
    kp_cnt,
    @ontology.DerivedDef::keyed_projection(
      source_entity="lin_war_a",
      key_cols=ReadOnlyArray::from_array(["grp"]),
      value_expr=@ontology.Expr::LitInt(1L),
      reducer=Some(@ontology.ProjectionReducer::Count),
    ),
  )
  let d_kp_sum = kp_auth.define_derived(
    kp_sum,
    @ontology.DerivedDef::keyed_projection(
      source_entity="lin_war_a",
      key_cols=ReadOnlyArray::from_array(["grp"]),
      value_expr=@ontology.field_expr(a_val),
      reducer=Some(
        @ontology.ProjectionReducer::Sum(@ontology.field_expr(a_val)),
      ),
    ),
  )

  let b_a = a_auth.export_birth(
    "b_lin_war_a",
    body=@ontology.patch_stmt([
      @ontology.birth_set(a_auth, a_grp, @ontology.Expr::Param("grp")),
      @ontology.birth_set(a_auth, a_val, @ontology.Expr::Param("val")),
      @ontology.birth_state(a_auth, a_st, "live"),
    ]),
  )
  let b_b = b_auth.export_birth(
    "b_lin_war_b",
    body=@ontology.patch_stmt([
      @ontology.birth_set(b_auth, b_val, @ontology.Expr::Param("val")),
      @ontology.birth_state(b_auth, b_st, "live"),
    ]),
  )
  // Cross-table WAR cycle: A reads B.val while B reads A.val in Layer 0 (Mode A -> D-12 Fail-Closed Serializable)
  let tr_swap_a = a_auth.export_transition(
    "tr_war_swap_a",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        a_auth,
        a_val,
        @ontology.Expr::EntityCol(
          entity="lin_war_b",
          row_id_expr=@ontology.Expr::LitString("b1"),
          col="val",
        ),
      ),
      @ontology.patch_state(a_auth, a_st, "swapped"),
    ]),
  )
  let tr_swap_b = b_auth.export_transition(
    "tr_war_swap_b",
    body=@ontology.patch_stmt([
      @ontology.patch_set(
        b_auth,
        b_val,
        @ontology.Expr::EntityCol(
          entity="lin_war_a",
          row_id_expr=@ontology.Expr::LitString("a1"),
          col="val",
        ),
      ),
      @ontology.patch_state(b_auth, b_st, "swapped"),
    ]),
  )
  let tr_bump_a = a_auth.export_transition(
    "tr_war_bump_a",
    body=@ontology.patch_stmt([
      @ontology.patch_add(a_auth, a_val, @ontology.Expr::Param("delta")),
      @ontology.patch_state(a_auth, a_st, "live"),
    ]),
  )
  let tr_del_a = a_auth.export_transition(
    "tr_war_del_a",
    body=@ontology.delete_stmt(a_auth),
  )

  let g_war_cap = a_auth.define_gate(
    "g_lin_war_cap",
    entered_state="live",
    refusal_code="war_sum_cap",
    predicate=@ontology.Expr::Binary(
      @ontology.BinaryOp::Lte,
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Add,
        @ontology.field_expr(a_val),
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Coalesce,
          @ontology.Expr::EntityCol(
            entity="lin_war_b",
            row_id_expr=@ontology.Expr::LitString("b1"),
            col="val",
          ),
          @ontology.Expr::LitInt(0L),
        ),
      ),
      @ontology.Expr::LitInt(50L),
    ),
  )

  @ontology.SchemaModule::new(
    "lin_topo5_mod",
    entities=[
      a_auth.build_spec(gates=[g_war_cap]),
      b_auth.build_spec(),
      kp_auth.build_spec(record_changes=false, derived=[d_kp_cnt, d_kp_sum]),
    ],
    interactions=[
      @ontology.InteractionDecl::new(
        "create_a",
        params=[
          lin_param("id", @ontology.ColumnValueType::Text),
          lin_param("grp", @ontology.ColumnValueType::Text),
          lin_param("val", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_ca",
            b_a,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::CreatedIds(entity="lin_war_a"),
      ),
      @ontology.InteractionDecl::new(
        "create_b",
        params=[
          lin_param("id", @ontology.ColumnValueType::Text),
          lin_param("val", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_birth_action(
            "a_cb",
            b_b,
            id_expr=@ontology.Expr::Param("id"),
          ),
        ],
      ),
      @ontology.InteractionDecl::new(
        "swap_ab",
        params=[],
        actions=[
          @ontology.bind_action(
            "a_sa",
            tr_swap_a,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
          ),
          @ontology.bind_action(
            "a_sb",
            tr_swap_b,
            match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
          ),
        ],
        outcome=@ontology.OutcomeSpec::Projected(
          entity="lin_war_a",
          cols=ReadOnlyArray::from_array([
            @ontology.project_field(a_val),
            @ontology.project_field(a_st),
          ]),
        ),
      ),
      @ontology.InteractionDecl::new(
        "bump_a",
        params=[
          lin_param("id", @ontology.ColumnValueType::Text),
          lin_param("delta", @ontology.ColumnValueType::Int64),
        ],
        actions=[
          @ontology.bind_action(
            "a_ba",
            tr_bump_a,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ],
        outcome=@ontology.OutcomeSpec::Projected(
          entity="lin_war_a",
          cols=ReadOnlyArray::from_array([@ontology.project_field(a_val)]),
        ),
      ),
      @ontology.InteractionDecl::new(
        "delete_a",
        params=[lin_param("id", @ontology.ColumnValueType::Text)],
        actions=[
          @ontology.bind_action(
            "a_da",
            tr_del_a,
            match_spec=@ontology.MatchSpec::MatchByColEq(
              target_col="id",
              scalar=@ontology.ScalarRef::ParamScalar("id"),
              extra_filter=None,
            ),
          ),
        ],
      ),
    ],
  )
}

///|
fn lin_format_order(order : Array[Int32]) -> String {
  let buf = StringBuilder()
  buf.write_char('[')
  for i = 0; i < order.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(", ")
    }
    buf.write_string(order[i].to_string())
  }
  buf.write_char(']')
  buf.to_string()
}

///|
/// Scenario 3 (`REQ-09` / `D-09` / Contract 3 qualification):
/// Positive & negative fault-injection qualification of the pruning backtracking linearizability
/// searcher (`lin_find_linearization`):
///   - Positive: genuine 5-way concurrent PG 18 batch on diamond topology -> `Ok(witness)`.
///   - Negative 1: Perturb one call's `DispatchOutcome::Projected` (`held` <-> `declined`) -> `Err` with exact `seed`.
///   - Negative 2: Perturb one call's status (`Ok` -> `Refused("injected_bad_code")`) -> `Err` with exact `seed`.
///   - Negative 3: Perturb final aggregate column (`active_holds += 1`) -> `Err` with exact `seed`.
///   - Negative 4: Perturb final table by dropping a committed bid row -> `Err` with exact `seed`.
///   - Negative 5: Synthetic Write Skew history (two concurrent `add_entry_strict` calls both claiming `Ok`
///                 while exceeding `cap_limit` gate) -> `Err` with exact `seed`.
///   - Restore: Unperturbed observations & final tables pass again (`Ok(witness)`).
async test "m03_s3_03_linearizability_referee_fault_injection_qualification: searcher accepts genuine concurrent history and kills outcome/state/write-skew faults with exact seed" {
  let mod_dia = lin_build_topo3_diamond()
  let plan_dia = @plan.compile_modules([mod_dia])

  @driver.with_isolated_pg_db("m3s3_03_qual", max_connections=8, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw
    let eng = @engine.Engine::open(pg, plan_dia)
    let oracle = RefOracleDb::new([mod_dia]) catch {
      err => fail("oracle init failed: \{ref_oracle_err_str(err)}")
    }

    lin_seed_both(
      eng,
      oracle,
      "create_demand",
      @engine.DispatchInput::new(
        params=Map([
          ("demand_id", @driver.SqlValue::Text("d_q")),
          ("cap", @driver.SqlValue::Int(2L)),
          ("tag", @driver.SqlValue::Text("vip")),
        ]),
      ),
    )
    lin_seed_both(
      eng,
      oracle,
      "create_wallet",
      @engine.DispatchInput::new(
        params=Map([
          ("wallet_id", @driver.SqlValue::Text("w_q")),
          ("balance", @driver.SqlValue::Int(100L)),
        ]),
      ),
    )

    let pre_tables = ref_clone_tables(oracle.tables)
    // 5 concurrent bids competing for cap=2 -> exactly 2 held, 3 declined
    let calls : Array[LinCall] = []
    for i = 0; i < 5; i = i + 1 {
      let bid = "bq_\{i}"
      calls.push({
        interaction: "place_bid",
        input: @engine.DispatchInput::new(
          params=Map([
            ("bid_id", @driver.SqlValue::Text(bid)),
            ("demand_id", @driver.SqlValue::Text("d_q")),
            ("wallet_id", @driver.SqlValue::Text("w_q")),
            ("amt", @driver.SqlValue::Int(10L)),
            ("seq", @driver.SqlValue::Int((i + 1).to_int64())),
          ]),
        ),
        summary: "place_bid(\{bid})",
      })
    }

    let (observed, actual_tables, deadlocks, unexp) = lin_run_concurrent_batch_pg(
      eng, oracle, calls,
    )
    assert_eq(deadlocks, 0)
    assert_eq(unexp, "")

    // 1. Positive control: genuine concurrent batch MUST find a valid witness order
    let qual_seed = 777
    match
      lin_find_linearization(
        qual_seed, 0, "qual_diamond", oracle, pre_tables, calls, observed, actual_tables,
      ) {
      Ok((order, _, nodes)) => {
        assert_eq(order.length(), 5)
        println(
          "[m03_s3_03][POSITIVE] genuine 5-way diamond batch linearized: order=\{lin_format_order(order)} explored=\{nodes}",
        )
      }
      Err(msg) => fail("expected positive linearization to pass, got: \{msg}")
    }

    // 2. Negative 1: Perturb one call's projected outcome (`held` <-> `declined`)
    let bad_obs_1 : Array[LinObserved] = []
    for o in observed {
      bad_obs_1.push(o)
    }
    bad_obs_1[0] = match observed[0].status {
      RefOutcomeStatus::Ok(@engine.DispatchOutcome::Projected(entity~, rows~)) => {
        let orig_st = rows[0][1].1
        let flipped = if orig_st == @driver.SqlValue::Text("held") {
          @driver.SqlValue::Text("declined")
        } else {
          @driver.SqlValue::Text("held")
        }
        let new_row : ReadOnlyArray[(String, @driver.SqlValue)] = ReadOnlyArray::from_array([
            rows[0][0],
            (rows[0][1].0, flipped),
            rows[0][2],
          ],
        )
        {
          status: RefOutcomeStatus::Ok(
            @engine.DispatchOutcome::Projected(
              entity~,
              rows=ReadOnlyArray::from_array([new_row]),
            ),
          ),
        }
      }
      _ => fail("expected Projected outcome on call 0")
    }
    match
      lin_find_linearization(
        8801, 1, "qual_fault_outcome", oracle, pre_tables, calls, bad_obs_1, actual_tables,
      ) {
      Ok(_) =>
        fail("fault-injection 1 (flipped Projected outcome) MUST be rejected")
      Err(msg) => {
        assert_true(msg.contains("seed=8801"))
        assert_true(msg.contains("LINEARIZABILITY_VIOLATION"))
        println("[m03_s3_03][NEG-1 KILLED] \{msg}")
      }
    }

    // 3. Negative 2: Perturb one call's status (`Ok` -> `Refused("injected_bad_code")`)
    let bad_obs_2 : Array[LinObserved] = []
    for o in observed {
      bad_obs_2.push(o)
    }
    bad_obs_2[2] = { status: RefOutcomeStatus::Refused("injected_bad_code"), }
    match
      lin_find_linearization(
        8802, 2, "qual_fault_status", oracle, pre_tables, calls, bad_obs_2, actual_tables,
      ) {
      Ok(_) => fail("fault-injection 2 (status Ok->Refused) MUST be rejected")
      Err(msg) => {
        assert_true(msg.contains("seed=8802"))
        assert_true(msg.contains("LINEARIZABILITY_VIOLATION"))
        println("[m03_s3_03][NEG-2 KILLED] \{msg}")
      }
    }

    // 4. Negative 3: Perturb final aggregate column (`active_holds += 1`)
    let bad_tbl_3 = ref_clone_tables(actual_tables)
    bad_tbl_3["lin_dia_demand"]["d_q"].cols["active_holds"] = @driver.SqlValue::Int(
      3L,
    )
    match
      lin_find_linearization(
        8803, 3, "qual_fault_agg", oracle, pre_tables, calls, observed, bad_tbl_3,
      ) {
      Ok(_) =>
        fail("fault-injection 3 (corrupted active_holds) MUST be rejected")
      Err(msg) => {
        assert_true(msg.contains("seed=8803"))
        assert_true(msg.contains("LINEARIZABILITY_VIOLATION"))
        println("[m03_s3_03][NEG-3 KILLED] \{msg}")
      }
    }

    // 5. Negative 4: Perturb final table by dropping a committed row
    let bad_tbl_4 = ref_clone_tables(actual_tables)
    bad_tbl_4["lin_dia_bid"].remove("bq_0")
    match
      lin_find_linearization(
        8804, 4, "qual_fault_drop_row", oracle, pre_tables, calls, observed, bad_tbl_4,
      ) {
      Ok(_) => fail("fault-injection 4 (dropped bid row) MUST be rejected")
      Err(msg) => {
        assert_true(msg.contains("seed=8804"))
        assert_true(msg.contains("LINEARIZABILITY_VIOLATION"))
        println("[m03_s3_03][NEG-4 KILLED] \{msg}")
      }
    }

    // 6. Negative 5: Synthetic Write Skew history (two concurrent gated adds both returning Ok)
    let mod_sa = lin_build_topo1_single_anchor_nogate()
    let oracle_sa = RefOracleDb::new([mod_sa]) catch {
      err => fail("sa oracle init: \{ref_oracle_err_str(err)}")
    }
    oracle_sa.tables["lin_sa_vault"]["v1"] = {
      id: "v1",
      version: 1L,
      cols: Map([
        ("state", @driver.SqlValue::Text("open")),
        ("cap_limit", @driver.SqlValue::Int(10L)),
        ("total_amt", @driver.SqlValue::Int(0L)),
        ("entry_cnt", @driver.SqlValue::Int(0L)),
        ("latest_amt", @driver.SqlValue::Null),
        ("remaining_cap", @driver.SqlValue::Int(10L)),
      ]),
      kp_multiplicity: None,
    }
    let sa_pre = ref_clone_tables(oracle_sa.tables)
    let skew_calls : Array[LinCall] = [
      {
        interaction: "add_entry_strict",
        input: @engine.DispatchInput::new(
          params=Map([
            ("entry_id", @driver.SqlValue::Text("e_sk1")),
            ("vault_id", @driver.SqlValue::Text("v1")),
            ("amt", @driver.SqlValue::Int(8L)),
            ("seq", @driver.SqlValue::Int(1L)),
          ]),
        ),
        summary: "add_entry_strict(e_sk1,8)",
      },
      {
        interaction: "add_entry_strict",
        input: @engine.DispatchInput::new(
          params=Map([
            ("entry_id", @driver.SqlValue::Text("e_sk2")),
            ("vault_id", @driver.SqlValue::Text("v1")),
            ("amt", @driver.SqlValue::Int(8L)),
            ("seq", @driver.SqlValue::Int(2L)),
          ]),
        ),
        summary: "add_entry_strict(e_sk2,8)",
      },
    ]
    // Both claim Ok (impossible under cap_limit=10 when 8+8=16!)
    let skew_obs : Array[LinObserved] = [
      {
        status: RefOutcomeStatus::Ok(
          @engine.DispatchOutcome::CreatedIds(
            entity="lin_sa_entry",
            ids=ReadOnlyArray::from_array(["e_sk1"]),
          ),
        ),
      },
      {
        status: RefOutcomeStatus::Ok(
          @engine.DispatchOutcome::CreatedIds(
            entity="lin_sa_entry",
            ids=ReadOnlyArray::from_array(["e_sk2"]),
          ),
        ),
      },
    ]
    let skew_final = ref_clone_tables(sa_pre)
    skew_final["lin_sa_vault"]["v1"].cols["total_amt"] = @driver.SqlValue::Int(
      16L,
    )
    match
      lin_find_linearization(
        8805, 5, "qual_write_skew", oracle_sa, sa_pre, skew_calls, skew_obs, skew_final,
      ) {
      Ok(_) => fail("fault-injection 5 (Write Skew history) MUST be rejected")
      Err(msg) => {
        assert_true(msg.contains("seed=8805"))
        assert_true(msg.contains("LINEARIZABILITY_VIOLATION"))
        println("[m03_s3_03][NEG-5 KILLED] \{msg}")
      }
    }

    // 7. Restore: unperturbed observations & final tables pass again
    match
      lin_find_linearization(
        qual_seed, 6, "qual_restore", oracle, pre_tables, calls, observed, actual_tables,
      ) {
      Ok((order, _, _)) => {
        assert_eq(order.length(), 5)
        println("[m03_s3_03][RESTORE OK] order=\{lin_format_order(order)}")
      }
      Err(msg) => fail("restore failed unexpectedly: \{msg}")
    }
  })
}

///|
/// Scenario 4 (`REQ-09` / `D-09` / Contract 3):
/// Randomized concurrent linearizability across 5 distinct topologies x deterministic seeds x
/// 3 sequential concurrent batches (`k = 4..6` concurrent connections per batch = 126 concurrent
/// batches / ~630 concurrent PG 18 transactions):
///   - Topology 1: Single-anchor tree (`ReadCommitted + NoGate`)
///   - Topology 2: Single-anchor tree (`ReadCommitted + Shared / Exclusive` + `PolicyExpr::Has`)
///   - Topology 3: Double-parent diamond (`ReadCommitted + Shared / Exclusive` + `Lookup` + `Gate`)
///   - Topology 4: Mutable `Lookup` + `Branch` + `Delete` + `D-07.3` missing-anchor escalation (`ReadCommitted + Shared`)
///   - Topology 5: Fail-Closed `Serializable` (Mode A cross-table WAR cycle + `KeyedProjection` + `Gate`)
/// Asserts 0 deadlocks, 0 `RetryExhausted`, 0 linearizability violations, and non-trivial coverage
/// across all gate/isolation regimes and `Refused` outcomes.
async test "m03_s3_04_random_concurrent_linearizability_multi_topology: 126 concurrent batches (k=4..6) across 5 topologies achieve 0 deadlocks and 0 linearizability violations" {
  let mut total_batches = 0
  let mut total_calls = 0
  let mut total_refused = 0
  let mut nogate_calls = 0
  let mut shared_calls = 0
  let mut exclusive_calls = 0
  let mut serializable_calls = 0

  @driver.with_isolated_pg_db("m3s3_04_lin", max_connections=8, async fn(
    pg_raw,
  ) {
    let pg : &@driver.DatabaseDriver = pg_raw

    // =========================================================================
    // Topology 1: Single-Anchor Tree (`ReadCommitted + NoGate`) — 8 seeds x 3 batches
    // =========================================================================
    let mod1 = lin_build_topo1_single_anchor_nogate()
    let plan1 = @plan.compile_modules([mod1])
    for ip in plan1.interactions() {
      assert_eq(ip.isolation, @plan.IsolationLevel::ReadCommitted)
      assert_eq(ip.group_gate_mode, @plan.GroupGateMode::NoGate)
    }
    for seed = 101; seed <= 108; seed = seed + 1 {
      let _ = pg.execute("DROP SCHEMA public CASCADE", [])
      let _ = pg.execute("CREATE SCHEMA public", [])
      let eng = @engine.Engine::open(pg, plan1)
      let oracle = RefOracleDb::new([mod1]) catch {
        err => fail("topo1 oracle init: \{ref_oracle_err_str(err)}")
      }
      // Pre-seed 2 vaults directly via SQL (since NoGate forbids root birth interaction)
      for vid in ["v0", "v1"] {
        let cap : Int64 = if vid == "v0" { 25L } else { 30L }
        let _ = pg.execute(
          "INSERT INTO \"lin_sa_vault\" (\"id\", \"state\", \"cap_limit\", \"total_amt\", \"entry_cnt\", \"latest_amt\", \"remaining_cap\") VALUES ($1, 'open', $2, 0, 0, NULL, $2)",
          [@driver.SqlValue::Text(vid), @driver.SqlValue::Int(cap)],
        )
        oracle.tables["lin_sa_vault"][vid] = {
          id: vid,
          version: 1L,
          cols: Map([
            ("state", @driver.SqlValue::Text("open")),
            ("cap_limit", @driver.SqlValue::Int(cap)),
            ("total_amt", @driver.SqlValue::Int(0L)),
            ("entry_cnt", @driver.SqlValue::Int(0L)),
            ("latest_amt", @driver.SqlValue::Null),
            ("remaining_cap", @driver.SqlValue::Int(cap)),
          ]),
          kp_multiplicity: None,
        }
      }
      let rng = LinRng::new(seed)
      let mut seq_gen : Int64 = 1L
      for b = 0; b < 3; b = b + 1 {
        let k = 4 + rng.next_int(3) // 4..6
        let calls : Array[LinCall] = []
        for j = 0; j < k; j = j + 1 {
          let vid = if rng.next_int(3) < 2 { "v0" } else { "v1" }
          let op = rng.next_int(10)
          seq_gen = seq_gen + 1L
          let eid = "e_s\{seed}_b\{b}_j\{j}"
          if op < 4 {
            let amt : Int64 = (5 + rng.next_int(12)).to_int64()
            calls.push({
              interaction: "add_entry_strict",
              input: @engine.DispatchInput::new(
                params=Map([
                  ("entry_id", @driver.SqlValue::Text(eid)),
                  ("vault_id", @driver.SqlValue::Text(vid)),
                  ("amt", @driver.SqlValue::Int(amt)),
                  ("seq", @driver.SqlValue::Int(seq_gen)),
                ]),
              ),
              summary: "add_entry_strict(\{vid},\{amt})",
            })
          } else if op < 8 {
            let amt : Int64 = (5 + rng.next_int(15)).to_int64()
            calls.push({
              interaction: "add_entry_branch",
              input: @engine.DispatchInput::new(
                params=Map([
                  ("entry_id", @driver.SqlValue::Text(eid)),
                  ("vault_id", @driver.SqlValue::Text(vid)),
                  ("amt", @driver.SqlValue::Int(amt)),
                  ("seq", @driver.SqlValue::Int(seq_gen)),
                ]),
              ),
              summary: "add_entry_branch(\{vid},\{amt})",
            })
          } else {
            // Mix positive and negative delta so `g_sa_vault_cap` GateDecl actively triggers!
            let delta : Int64 = (rng.next_int(21) - 10).to_int64()
            calls.push({
              interaction: "bump_vault_cap",
              input: @engine.DispatchInput::new(
                params=Map([
                  ("vault_id", @driver.SqlValue::Text(vid)),
                  ("delta", @driver.SqlValue::Int(delta)),
                ]),
              ),
              summary: "bump_vault_cap(\{vid},\{delta})",
            })
          }
          nogate_calls = nogate_calls + 1
        }
        let pre_tables = ref_clone_tables(oracle.tables)
        let (obs, act_tbl, deadlocks, unexp) = lin_run_concurrent_batch_pg(
          eng, oracle, calls,
        )
        assert_eq(deadlocks, 0)
        assert_eq(unexp, "")
        for o in obs {
          match o.status {
            RefOutcomeStatus::Refused(_) => total_refused = total_refused + 1
            _ => ()
          }
        }
        match
          lin_find_linearization(
            seed, b, "topo1_nogate", oracle, pre_tables, calls, obs, act_tbl,
          ) {
          Ok(_) => lin_sync_versions_from_pg(oracle, act_tbl)
          Err(msg) => fail(msg)
        }
        total_batches = total_batches + 1
        total_calls = total_calls + k
      }
    }

    // =========================================================================
    // Topology 2: Single-Anchor Tree (`ReadCommitted + Shared / Exclusive`) — 8 seeds x 3 batches
    // =========================================================================
    let mod2 = lin_build_topo2_single_anchor_shared_excl()
    let plan2 = @plan.compile_modules([mod2])
    assert_eq(
      plan2.interaction("reserve_seat").unwrap().isolation,
      @plan.IsolationLevel::ReadCommitted,
    )
    match plan2.interaction("reserve_seat").unwrap().group_gate_mode {
      @plan.GroupGateMode::Shared(..) => ()
      _ => fail("topo2 reserve_seat expected Shared")
    }
    match plan2.interaction("close_room").unwrap().group_gate_mode {
      @plan.GroupGateMode::Shared(..) => ()
      _ =>
        fail("topo2 close_room (single-anchor known room_id) expected Shared")
    }
    match plan2.interaction("close_owner_rooms").unwrap().group_gate_mode {
      @plan.GroupGateMode::Exclusive(..) => ()
      _ =>
        fail(
          "topo2 close_owner_rooms (non-PK owner_id sweep) expected Exclusive",
        )
    }
    for seed = 201; seed <= 208; seed = seed + 1 {
      let _ = pg.execute("DROP SCHEMA public CASCADE", [])
      let _ = pg.execute("CREATE SCHEMA public", [])
      let eng = @engine.Engine::open(pg, plan2)
      let oracle = RefOracleDb::new([mod2]) catch {
        err => fail("topo2 oracle init: \{ref_oracle_err_str(err)}")
      }
      lin_seed_both(
        eng,
        oracle,
        "create_room",
        @engine.DispatchInput::new(
          params=Map([
            ("room_id", @driver.SqlValue::Text("rm0")),
            ("cap", @driver.SqlValue::Int(2L)),
          ]),
          caller_id=Some("host0"),
        ),
      )
      lin_seed_both(
        eng,
        oracle,
        "create_room",
        @engine.DispatchInput::new(
          params=Map([
            ("room_id", @driver.SqlValue::Text("rm1")),
            ("cap", @driver.SqlValue::Int(3L)),
          ]),
          caller_id=Some("host1"),
        ),
      )
      let known_seats : Array[String] = []
      let rng = LinRng::new(seed)
      for b = 0; b < 3; b = b + 1 {
        let k = 4 + rng.next_int(3) // 4..6
        let calls : Array[LinCall] = []
        let new_seats : Array[String] = []
        for j = 0; j < k; j = j + 1 {
          let op = rng.next_int(12)
          if op < 7 || (op < 9 && known_seats.length() == 0) {
            let rid = if rng.next_int(3) < 2 { "rm0" } else { "rm1" }
            let sid = "st_s\{seed}_b\{b}_j\{j}"
            let guest = "g_\{rng.next_int(4)}" // deliberately repeats guests to trigger `PolicyExpr::Has`!
            let prio : Int64 = (10 + rng.next_int(50)).to_int64()
            calls.push({
              interaction: "reserve_seat",
              input: @engine.DispatchInput::new(
                params=Map([
                  ("seat_id", @driver.SqlValue::Text(sid)),
                  ("room_id", @driver.SqlValue::Text(rid)),
                  ("prio", @driver.SqlValue::Int(prio)),
                ]),
                caller_id=Some(guest),
              ),
              summary: "reserve_seat(\{rid},\{guest})",
            })
            new_seats.push(sid)
            shared_calls = shared_calls + 1
          } else if op < 10 && known_seats.length() > 0 {
            let sid = known_seats[rng.next_int(known_seats.length())]
            calls.push({
              interaction: "cancel_seat",
              input: @engine.DispatchInput::new(
                params=Map([("seat_id", @driver.SqlValue::Text(sid))]),
              ),
              summary: "cancel_seat(\{sid})",
            })
            shared_calls = shared_calls + 1
          } else if op == 10 {
            let rid = if rng.next_int(2) == 0 { "rm0" } else { "rm1" }
            let caller = if rng.next_int(4) == 0 {
              "wrong_caller"
            } else if rid == "rm0" {
              "host0"
            } else {
              "host1"
            }
            calls.push({
              interaction: "close_room",
              input: @engine.DispatchInput::new(
                params=Map([("room_id", @driver.SqlValue::Text(rid))]),
                caller_id=Some(caller),
              ),
              summary: "close_room(\{rid},\{caller})",
            })
            shared_calls = shared_calls + 1
          } else {
            let owner = if rng.next_int(2) == 0 { "host0" } else { "host1" }
            calls.push({
              interaction: "close_owner_rooms",
              input: @engine.DispatchInput::new(
                params=Map([("owner_id", @driver.SqlValue::Text(owner))]),
              ),
              summary: "close_owner_rooms(\{owner})",
            })
            exclusive_calls = exclusive_calls + 1
          }
        }
        let pre_tables = ref_clone_tables(oracle.tables)
        let (obs, act_tbl, deadlocks, unexp) = lin_run_concurrent_batch_pg(
          eng, oracle, calls,
        )
        assert_eq(deadlocks, 0)
        assert_eq(unexp, "")
        for o in obs {
          match o.status {
            RefOutcomeStatus::Refused(_) => total_refused = total_refused + 1
            _ => ()
          }
        }
        match
          lin_find_linearization(
            seed, b, "topo2_shared_excl", oracle, pre_tables, calls, obs, act_tbl,
          ) {
          Ok(_) => lin_sync_versions_from_pg(oracle, act_tbl)
          Err(msg) => fail(msg)
        }
        for s in new_seats {
          known_seats.push(s)
        }
        total_batches = total_batches + 1
        total_calls = total_calls + k
      }
    }

    // =========================================================================
    // Topology 3: Double-Parent Diamond (`ReadCommitted + Shared / Exclusive`) — 10 seeds x 3 batches
    // =========================================================================
    let mod3 = lin_build_topo3_diamond()
    let plan3 = @plan.compile_modules([mod3])
    assert_eq(
      plan3.interaction("place_bid").unwrap().isolation,
      @plan.IsolationLevel::ReadCommitted,
    )
    assert_eq(
      plan3.interaction("place_bid_gated").unwrap().isolation,
      @plan.IsolationLevel::ReadCommitted,
    )
    match plan3.interaction("place_bid").unwrap().group_gate_mode {
      @plan.GroupGateMode::Shared(..) => ()
      _ => fail("topo3 place_bid expected Shared")
    }
    match plan3.interaction("close_demand").unwrap().group_gate_mode {
      @plan.GroupGateMode::Exclusive(..) => ()
      _ => fail("topo3 close_demand expected Exclusive")
    }
    match plan3.interaction("freeze_wallet").unwrap().group_gate_mode {
      @plan.GroupGateMode::Exclusive(..) => ()
      _ => fail("topo3 freeze_wallet expected Exclusive")
    }
    assert_eq(
      plan3.interaction("rename_demand_tag").unwrap().isolation,
      @plan.IsolationLevel::ReadCommitted,
    )
    for seed = 301; seed <= 310; seed = seed + 1 {
      let _ = pg.execute("DROP SCHEMA public CASCADE", [])
      let _ = pg.execute("CREATE SCHEMA public", [])
      let eng = @engine.Engine::open(pg, plan3)
      let oracle = RefOracleDb::new([mod3]) catch {
        err => fail("topo3 oracle init: \{ref_oracle_err_str(err)}")
      }
      lin_seed_both(
        eng,
        oracle,
        "create_demand",
        @engine.DispatchInput::new(
          params=Map([
            ("demand_id", @driver.SqlValue::Text("d0")),
            ("cap", @driver.SqlValue::Int(2L)),
            ("tag", @driver.SqlValue::Text("alpha")),
          ]),
        ),
      )
      lin_seed_both(
        eng,
        oracle,
        "create_demand",
        @engine.DispatchInput::new(
          params=Map([
            ("demand_id", @driver.SqlValue::Text("d1")),
            ("cap", @driver.SqlValue::Int(3L)),
            ("tag", @driver.SqlValue::Text("beta")),
          ]),
        ),
      )
      lin_seed_both(
        eng,
        oracle,
        "create_wallet",
        @engine.DispatchInput::new(
          params=Map([
            ("wallet_id", @driver.SqlValue::Text("w0")),
            ("balance", @driver.SqlValue::Int(35L)),
          ]),
        ),
      )
      lin_seed_both(
        eng,
        oracle,
        "create_wallet",
        @engine.DispatchInput::new(
          params=Map([
            ("wallet_id", @driver.SqlValue::Text("w1")),
            ("balance", @driver.SqlValue::Int(50L)),
          ]),
        ),
      )
      let known_bids : Array[String] = []
      let rng = LinRng::new(seed)
      let mut seq_gen : Int64 = 1L
      for b = 0; b < 3; b = b + 1 {
        let k = 4 + rng.next_int(3) // 4..6
        let calls : Array[LinCall] = []
        let new_bids : Array[String] = []
        for j = 0; j < k; j = j + 1 {
          let op = rng.next_int(16)
          let did = if rng.next_int(2) == 0 { "d0" } else { "d1" }
          let wid = if rng.next_int(2) == 0 { "w0" } else { "w1" }
          seq_gen = seq_gen + 1L
          if op < 5 {
            let bid = "bd_s\{seed}_b\{b}_j\{j}"
            let amt : Int64 = (10 + rng.next_int(15)).to_int64()
            calls.push({
              interaction: "place_bid",
              input: @engine.DispatchInput::new(
                params=Map([
                  ("bid_id", @driver.SqlValue::Text(bid)),
                  ("demand_id", @driver.SqlValue::Text(did)),
                  ("wallet_id", @driver.SqlValue::Text(wid)),
                  ("amt", @driver.SqlValue::Int(amt)),
                  ("seq", @driver.SqlValue::Int(seq_gen)),
                ]),
              ),
              summary: "place_bid(\{did},\{wid},\{amt})",
            })
            new_bids.push(bid)
            shared_calls = shared_calls + 1
          } else if op < 9 {
            let bid = "bg_s\{seed}_b\{b}_j\{j}"
            let amt : Int64 = (10 + rng.next_int(20)).to_int64()
            calls.push({
              interaction: "place_bid_gated",
              input: @engine.DispatchInput::new(
                params=Map([
                  ("bid_id", @driver.SqlValue::Text(bid)),
                  ("demand_id", @driver.SqlValue::Text(did)),
                  ("wallet_id", @driver.SqlValue::Text(wid)),
                  ("amt", @driver.SqlValue::Int(amt)),
                  ("seq", @driver.SqlValue::Int(seq_gen)),
                ]),
              ),
              summary: "place_bid_gated(\{did},\{wid},\{amt})",
            })
            new_bids.push(bid)
            shared_calls = shared_calls + 1
          } else if op < 12 && known_bids.length() > 0 {
            let bid = known_bids[rng.next_int(known_bids.length())]
            calls.push({
              interaction: "cancel_bid",
              input: @engine.DispatchInput::new(
                params=Map([("bid_id", @driver.SqlValue::Text(bid))]),
              ),
              summary: "cancel_bid(\{bid})",
            })
            shared_calls = shared_calls + 1
          } else if op < 14 {
            let tag = "t_\{seed}_\{b}_\{j}"
            calls.push({
              interaction: "rename_demand_tag",
              input: @engine.DispatchInput::new(
                params=Map([
                  ("demand_id", @driver.SqlValue::Text(did)),
                  ("tag", @driver.SqlValue::Text(tag)),
                ]),
              ),
              summary: "rename_demand_tag(\{did},\{tag})",
            })
            shared_calls = shared_calls + 1
          } else if op == 14 {
            calls.push({
              interaction: "close_demand",
              input: @engine.DispatchInput::new(
                params=Map([("demand_id", @driver.SqlValue::Text(did))]),
              ),
              summary: "close_demand(\{did})",
            })
            exclusive_calls = exclusive_calls + 1
          } else {
            calls.push({
              interaction: "freeze_wallet",
              input: @engine.DispatchInput::new(
                params=Map([("wallet_id", @driver.SqlValue::Text(wid))]),
              ),
              summary: "freeze_wallet(\{wid})",
            })
            exclusive_calls = exclusive_calls + 1
          }
        }
        let pre_tables = ref_clone_tables(oracle.tables)
        let (obs, act_tbl, deadlocks, unexp) = lin_run_concurrent_batch_pg(
          eng, oracle, calls,
        )
        assert_eq(deadlocks, 0)
        assert_eq(unexp, "")
        for o in obs {
          match o.status {
            RefOutcomeStatus::Refused(_) => total_refused = total_refused + 1
            _ => ()
          }
        }
        match
          lin_find_linearization(
            seed, b, "topo3_diamond", oracle, pre_tables, calls, obs, act_tbl,
          ) {
          Ok(_) => lin_sync_versions_from_pg(oracle, act_tbl)
          Err(msg) => fail(msg)
        }
        for bid in new_bids {
          known_bids.push(bid)
        }
        total_batches = total_batches + 1
        total_calls = total_calls + k
      }
    }

    // =========================================================================
    // Topology 4: Mutable `Lookup` + `Branch` + `Delete` + `D-07.3` Missing-Anchor Escalation
    // (`ReadCommitted + Shared`) — 8 seeds x 3 batches
    // =========================================================================
    let mod4 = lin_build_topo4_mutable_lookup_branch_delete()
    let plan4 = @plan.compile_modules([mod4])
    for nm in ["create_acct", "add_card", "tune_card"] {
      let ip = plan4.interaction(nm).unwrap()
      assert_eq(ip.isolation, @plan.IsolationLevel::ReadCommitted)
      match ip.group_gate_mode {
        @plan.GroupGateMode::Shared(..) => ()
        _ => fail("topo4 \{nm} expected Shared group gate")
      }
    }
    let ip_dc4 = plan4.interaction("delete_card").unwrap()
    assert_eq(ip_dc4.isolation, @plan.IsolationLevel::ReadCommitted)
    match ip_dc4.group_gate_mode {
      @plan.GroupGateMode::Shared(..) | @plan.GroupGateMode::Exclusive(..) => ()
      _ => fail("topo4 delete_card expected Shared or Exclusive group gate")
    }
    for seed = 401; seed <= 408; seed = seed + 1 {
      let _ = pg.execute("DROP SCHEMA public CASCADE", [])
      let _ = pg.execute("CREATE SCHEMA public", [])
      let eng = @engine.Engine::open(pg, plan4)
      let oracle = RefOracleDb::new([mod4]) catch {
        err => fail("topo4 oracle init: \{ref_oracle_err_str(err)}")
      }
      lin_seed_both(
        eng,
        oracle,
        "create_tier",
        @engine.DispatchInput::new(
          params=Map([
            ("tier_id", @driver.SqlValue::Text("t100")),
            ("score", @driver.SqlValue::Int(100L)),
          ]),
        ),
      )
      lin_seed_both(
        eng,
        oracle,
        "create_tier",
        @engine.DispatchInput::new(
          params=Map([
            ("tier_id", @driver.SqlValue::Text("t200")),
            ("score", @driver.SqlValue::Int(200L)),
          ]),
        ),
      )
      lin_seed_both(
        eng,
        oracle,
        "create_tier",
        @engine.DispatchInput::new(
          params=Map([
            ("tier_id", @driver.SqlValue::Text("t300")),
            ("score", @driver.SqlValue::Int(300L)),
          ]),
        ),
      )
      lin_seed_both(
        eng,
        oracle,
        "create_acct",
        @engine.DispatchInput::new(
          params=Map([("acct_id", @driver.SqlValue::Text("a0"))]),
        ),
      )
      // Seed 2 initial cards on `a0` pointing to distinct tiers
      lin_seed_both(
        eng,
        oracle,
        "add_card",
        @engine.DispatchInput::new(
          params=Map([
            ("card_id", @driver.SqlValue::Text("c_init_0")),
            ("acct_id", @driver.SqlValue::Text("a0")),
            ("tier_id", @driver.SqlValue::Text("t100")),
            ("bonus", @driver.SqlValue::Int(10L)),
          ]),
        ),
      )
      lin_seed_both(
        eng,
        oracle,
        "add_card",
        @engine.DispatchInput::new(
          params=Map([
            ("card_id", @driver.SqlValue::Text("c_init_1")),
            ("acct_id", @driver.SqlValue::Text("a0")),
            ("tier_id", @driver.SqlValue::Text("t300")),
            ("bonus", @driver.SqlValue::Int(20L)),
          ]),
        ),
      )
      let known_cards : Array[(String, String)] = [
        ("c_init_0", "a0"),
        ("c_init_1", "a0"),
      ]
      let rng = LinRng::new(seed)
      for b = 0; b < 3; b = b + 1 {
        let k = 4 + rng.next_int(3) // 4..6
        let calls : Array[LinCall] = []
        let new_cards : Array[(String, String)] = []
        // In batch 0, race `create_acct("a_race")` against `add_card("c_race", "a_race")`
        // to exercise `D-07.3` missing-anchor deterministic rollback escalation!
        let mut start_j = 0
        if b == 0 {
          calls.push({
            interaction: "create_acct",
            input: @engine.DispatchInput::new(
              params=Map([("acct_id", @driver.SqlValue::Text("a_race"))]),
            ),
            summary: "create_acct(a_race)",
          })
          calls.push({
            interaction: "add_card",
            input: @engine.DispatchInput::new(
              params=Map([
                ("card_id", @driver.SqlValue::Text("c_race_0")),
                ("acct_id", @driver.SqlValue::Text("a_race")),
                ("tier_id", @driver.SqlValue::Text("t200")),
                ("bonus", @driver.SqlValue::Int(5L)),
              ]),
            ),
            summary: "add_card(c_race_0,a_race)",
          })
          new_cards.push(("c_race_0", "a_race"))
          shared_calls = shared_calls + 2
          start_j = 2
        }
        for j = start_j; j < k; j = j + 1 {
          let op = rng.next_int(10)
          if op < 3 {
            let cid = "c_s\{seed}_b\{b}_j\{j}"
            let aid = if b == 0 || rng.next_int(2) == 0 {
              "a0"
            } else {
              "a_race"
            }
            let tid_val = match rng.next_int(4) {
              0 => @driver.SqlValue::Text("t100")
              1 => @driver.SqlValue::Text("t200")
              2 => @driver.SqlValue::Text("t300")
              _ => @driver.SqlValue::Null
            }
            let bonus : Int64 = (5 + rng.next_int(20)).to_int64()
            calls.push({
              interaction: "add_card",
              input: @engine.DispatchInput::new(
                params=Map([
                  ("card_id", @driver.SqlValue::Text(cid)),
                  ("acct_id", @driver.SqlValue::Text(aid)),
                  ("tier_id", tid_val),
                  ("bonus", @driver.SqlValue::Int(bonus)),
                ]),
              ),
              summary: "add_card(\{cid},\{aid})",
            })
            new_cards.push((cid, aid))
            shared_calls = shared_calls + 1
          } else if op < 8 && known_cards.length() > 0 {
            let (cid, aid) = known_cards[rng.next_int(known_cards.length())]
            let do_repoint = rng.next_int(2) == 0
            let new_tid = match rng.next_int(4) {
              0 => @driver.SqlValue::Text("t100")
              1 => @driver.SqlValue::Text("t200")
              2 => @driver.SqlValue::Text("t300")
              _ => @driver.SqlValue::Null
            }
            let bdelta : Int64 = (1 + rng.next_int(10)).to_int64()
            calls.push({
              interaction: "tune_card",
              input: @engine.DispatchInput::new(
                params=Map([
                  ("card_id", @driver.SqlValue::Text(cid)),
                  ("acct_id", @driver.SqlValue::Text(aid)),
                  ("do_repoint", @driver.SqlValue::Bool(do_repoint)),
                  ("new_tier_id", new_tid),
                  ("bonus_delta", @driver.SqlValue::Int(bdelta)),
                ]),
              ),
              summary: "tune_card(\{cid},rep=\{do_repoint})",
            })
            shared_calls = shared_calls + 1
          } else if known_cards.length() > 0 {
            let (cid, aid) = known_cards[rng.next_int(known_cards.length())]
            calls.push({
              interaction: "delete_card",
              input: @engine.DispatchInput::new(
                params=Map([
                  ("card_id", @driver.SqlValue::Text(cid)),
                  ("acct_id", @driver.SqlValue::Text(aid)),
                ]),
              ),
              summary: "delete_card(\{cid})",
            })
            exclusive_calls = exclusive_calls + 1
          } else {
            let cid = "c_fb_s\{seed}_b\{b}_j\{j}"
            calls.push({
              interaction: "add_card",
              input: @engine.DispatchInput::new(
                params=Map([
                  ("card_id", @driver.SqlValue::Text(cid)),
                  ("acct_id", @driver.SqlValue::Text("a0")),
                  ("tier_id", @driver.SqlValue::Text("t100")),
                  ("bonus", @driver.SqlValue::Int(1L)),
                ]),
              ),
              summary: "add_card(\{cid},a0)",
            })
            new_cards.push((cid, "a0"))
            shared_calls = shared_calls + 1
          }
        }
        let pre_tables = ref_clone_tables(oracle.tables)
        let (obs, act_tbl, deadlocks, unexp) = lin_run_concurrent_batch_pg(
          eng, oracle, calls,
        )
        assert_eq(deadlocks, 0)
        assert_eq(unexp, "")
        for o in obs {
          match o.status {
            RefOutcomeStatus::Refused(_) => total_refused = total_refused + 1
            _ => ()
          }
        }
        match
          lin_find_linearization(
            seed, b, "topo4_lookup_branch_del", oracle, pre_tables, calls, obs, act_tbl,
          ) {
          Ok(_) => lin_sync_versions_from_pg(oracle, act_tbl)
          Err(msg) => fail(msg)
        }
        for nc in new_cards {
          known_cards.push(nc)
        }
        total_batches = total_batches + 1
        total_calls = total_calls + k
      }
    }

    // =========================================================================
    // Topology 5: Fail-Closed `Serializable` (Mode A WAR + KeyedProjection + Gate) — 8 seeds x 3 batches
    // =========================================================================
    let mod5 = lin_build_topo5_fail_closed_serializable()
    let plan5 = @plan.compile_modules([mod5])
    for ip in plan5.interactions() {
      assert_eq(ip.isolation, @plan.IsolationLevel::Serializable)
      assert_false(ip.requires_step2_runtime_protocol)
    }
    for seed = 501; seed <= 508; seed = seed + 1 {
      let _ = pg.execute("DROP SCHEMA public CASCADE", [])
      let _ = pg.execute("CREATE SCHEMA public", [])
      let eng = @engine.Engine::open(pg, plan5)
      let oracle = RefOracleDb::new([mod5]) catch {
        err => fail("topo5 oracle init: \{ref_oracle_err_str(err)}")
      }
      lin_seed_both(
        eng,
        oracle,
        "create_b",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("b1")),
            ("val", @driver.SqlValue::Int(12L)),
          ]),
        ),
      )
      lin_seed_both(
        eng,
        oracle,
        "create_a",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("a1")),
            ("grp", @driver.SqlValue::Text("g0")),
            ("val", @driver.SqlValue::Int(15L)),
          ]),
        ),
      )
      lin_seed_both(
        eng,
        oracle,
        "create_a",
        @engine.DispatchInput::new(
          params=Map([
            ("id", @driver.SqlValue::Text("a2")),
            ("grp", @driver.SqlValue::Text("g1")),
            ("val", @driver.SqlValue::Int(20L)),
          ]),
        ),
      )
      let extra_a : Array[String] = ["a2"]
      let rng = LinRng::new(seed)
      for b = 0; b < 3; b = b + 1 {
        let k = 4 + rng.next_int(3) // 4..6
        let calls : Array[LinCall] = []
        let new_a : Array[String] = []
        for j = 0; j < k; j = j + 1 {
          let op = rng.next_int(10)
          if op < 3 {
            calls.push({
              interaction: "swap_ab",
              input: @engine.DispatchInput::new(),
              summary: "swap_ab()",
            })
          } else if op < 6 {
            let aid = if rng.next_int(2) == 0 { "a1" } else { "a2" }
            let delta : Int64 = (5 + rng.next_int(20)).to_int64()
            calls.push({
              interaction: "bump_a",
              input: @engine.DispatchInput::new(
                params=Map([
                  ("id", @driver.SqlValue::Text(aid)),
                  ("delta", @driver.SqlValue::Int(delta)),
                ]),
              ),
              summary: "bump_a(\{aid},+\{delta})",
            })
          } else if op < 8 {
            let aid = "ax_s\{seed}_b\{b}_j\{j}"
            let grp = if rng.next_int(2) == 0 { "g0" } else { "g1" }
            let val : Int64 = (5 + rng.next_int(30)).to_int64()
            calls.push({
              interaction: "create_a",
              input: @engine.DispatchInput::new(
                params=Map([
                  ("id", @driver.SqlValue::Text(aid)),
                  ("grp", @driver.SqlValue::Text(grp)),
                  ("val", @driver.SqlValue::Int(val)),
                ]),
              ),
              summary: "create_a(\{aid},\{grp},\{val})",
            })
            new_a.push(aid)
          } else {
            let aid = extra_a[rng.next_int(extra_a.length())]
            calls.push({
              interaction: "delete_a",
              input: @engine.DispatchInput::new(
                params=Map([("id", @driver.SqlValue::Text(aid))]),
              ),
              summary: "delete_a(\{aid})",
            })
          }
          serializable_calls = serializable_calls + 1
        }
        let pre_tables = ref_clone_tables(oracle.tables)
        let (obs, act_tbl, deadlocks, unexp) = lin_run_concurrent_batch_pg(
          eng, oracle, calls,
        )
        assert_eq(deadlocks, 0)
        assert_eq(unexp, "")
        for o in obs {
          match o.status {
            RefOutcomeStatus::Refused(_) => total_refused = total_refused + 1
            _ => ()
          }
        }
        match
          lin_find_linearization(
            seed, b, "topo5_fail_closed_ser", oracle, pre_tables, calls, obs, act_tbl,
          ) {
          Ok(_) => lin_sync_versions_from_pg(oracle, act_tbl)
          Err(msg) => fail(msg)
        }
        for na in new_a {
          extra_a.push(na)
        }
        total_batches = total_batches + 1
        total_calls = total_calls + k
      }
    }
  })

  println(
    "[m03_s3_04] LINEARIZABILITY SUMMARY: batches=\{total_batches} total_calls=\{total_calls} refused=\{total_refused} nogate=\{nogate_calls} shared=\{shared_calls} exclusive=\{exclusive_calls} serializable=\{serializable_calls} violations=0 deadlocks=0",
  )
  assert_eq(total_batches, 126)
  assert_true(total_refused > 0)
  assert_true(nogate_calls > 0)
  assert_true(shared_calls > 0)
  assert_true(exclusive_calls > 0)
  assert_true(serializable_calls > 0)
}
