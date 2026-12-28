///|
/// Compiles single-FK `Count` / `Sum` incremental delta IVM SQL for existing host rows,
/// supporting both `"id"` and alternate immutable unique `parent_ref_col` (D-05.1).
/// Bound params: `$1` = `parent_ref_keys` (`text[]`), `$2` = `deltas` (`bigint[]` or `numeric[]`).
pub fn compile_count_sum_delta_op(
  host_entity : String,
  derived_col : String,
  source_entity : String,
  child_fk_col : String,
  parent_ref_col : String,
  is_decimal~ : Bool = false,
) -> SqlPlanOp {
  let host_tbl = quote_pg_ident(host_entity)
  let dcol = quote_pg_ident(derived_col)
  let pref = quote_pg_ident(parent_ref_col)
  let delta_arr_ty = if is_decimal { "numeric[]" } else { "bigint[]" }
  let sql = "UPDATE \{host_tbl} AS h SET \"_version\" = h.\"_version\" + 1, \{dcol} = COALESCE(h.\{dcol}, 0) + d.delta FROM UNNEST($1::text[], $2::\{delta_arr_ty}) AS d(ref_k, delta) WHERE h.\{pref} = d.ref_k AND h.\{pref} = ANY($1::text[]) RETURNING h.\"id\" AS _row_id, h.\"_version\" AS _new_ver"
  SqlPlanOp::IvmCountSumDelta(
    host_entity~,
    derived_col~,
    source_entity~,
    child_fk_col~,
    parent_ref_col~,
    sql~,
  )
}

///|
/// Compiles exact single-FK `Count` / `Sum` indexed recompute SQL for newly born host rows
/// or initial seeding, matching `s."<child_fk_col>" = h."<parent_ref_col>"` (D-05.1).
/// Bound param: `$1` = `host_ids` (`text[]`).
pub fn compile_count_sum_recompute_sql(
  host_entity : String,
  derived_col : String,
  source_entity : String,
  child_fk_col : String,
  parent_ref_col : String,
  agg : @ontology.AggOp,
  filter : @ontology.Expr?,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  src_scalar_subst : Map[String, String],
) -> String {
  let host_tbl = quote_pg_ident(host_entity)
  let src_tbl = quote_pg_ident(source_entity)
  let dcol = quote_pg_ident(derived_col)
  let cfk = quote_pg_ident(child_fk_col)
  let pref = quote_pg_ident(parent_ref_col)
  let agg_expr = match agg {
    @ontology.AggOp::Count => "COUNT(*)::bigint"
    @ontology.AggOp::Sum(expr) => {
      let inner = compile_expr_sql(
        expr,
        table_alias="s",
        col_types~,
        subst_map=src_scalar_subst,
      )
      "COALESCE(SUM(\{inner}), 0)"
    }
    _ => "0::bigint"
  }
  let filter_sql = match filter {
    Some(f) => {
      let fs = compile_expr_sql(
        f,
        table_alias="s",
        col_types~,
        subst_map=src_scalar_subst,
      )
      " AND (\{fs})"
    }
    None => ""
  }
  "UPDATE \{host_tbl} AS h SET \{dcol} = COALESCE((SELECT \{agg_expr} FROM \{src_tbl} AS s WHERE s.\{cfk} = h.\{pref}\{filter_sql}), 0) WHERE h.\"id\" = ANY($1::text[])"
}

///|
/// Compiles topological symbol-substituted `SameRowScalar` refresh `UPDATE` SQL for an entity (D-05.4).
/// Bound param: `$1` = `row_ids` (`text[]`).
pub fn compile_same_row_scalar_refresh_op(
  plan : @plan.CompiledPlan,
  entity : String,
) -> SqlPlanOp? {
  let subst_map = build_same_row_scalar_subst_map(plan, entity, table_alias="t")
  let cols : Array[String] = []
  for cr in plan.derived_graph().topo_order {
    if cr.entity == entity && subst_map.contains(cr.col) {
      cols.push(cr.col)
    }
  }
  if cols.length() == 0 {
    return None
  }
  let tbl = quote_pg_ident(entity)
  let buf = StringBuilder()
  buf.write_string("UPDATE \{tbl} AS t SET ")
  for i = 0; i < cols.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(", ")
    }
    let col = cols[i]
    buf.write_string(quote_pg_ident(col))
    buf.write_string(" = ")
    buf.write_string(subst_map[col])
  }
  buf.write_string(" WHERE t.\"id\" = ANY($1::text[])")
  Some(
    SqlPlanOp::IvmSameRowScalarRefresh(
      entity~,
      derived_cols=ReadOnlyArray::from_array(cols),
      sql=buf.to_string(),
    ),
  )
}

///|
/// Compiles a targeted `SameRowScalar` refresh `UPDATE` SQL for a specific subset of derived
/// columns on `entity` (supporting entities that have both pre-aggregate and post-aggregate
/// `SameRowScalar` columns in `DerivedGraphPlan::topo_order`).
/// Bound param: `$1` = `row_ids` (`text[]`).
pub fn compile_same_row_scalar_cols_refresh_sql(
  plan : @plan.CompiledPlan,
  entity : String,
  cols : ReadOnlyArray[String],
) -> String? {
  let subst_map = build_same_row_scalar_subst_map(plan, entity, table_alias="t")
  let valid_cols : Array[String] = []
  for col in cols {
    if subst_map.contains(col) {
      valid_cols.push(col)
    }
  }
  if valid_cols.length() == 0 {
    return None
  }
  let tbl = quote_pg_ident(entity)
  let buf = StringBuilder()
  buf.write_string("UPDATE \{tbl} AS t SET ")
  for i = 0; i < valid_cols.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(", ")
    }
    let col = valid_cols[i]
    buf.write_string(quote_pg_ident(col))
    buf.write_string(" = ")
    buf.write_string(subst_map[col])
  }
  buf.write_string(" WHERE t.\"id\" = ANY($1::text[])")
  Some(buf.to_string())
}

///|
/// Descriptor for one cross-table single-FK `Count`/`Sum` `GroupAggregate` column on a shared host entity.
#derive(Eq, Debug)
pub(all) struct HostGroupAggSpec {
  derived_col : String
  child_fk_col : String
  parent_ref_col : String
  agg : @ontology.AggOp
  filter : @ontology.Expr?
  is_decimal : Bool
}

///|
/// Compiles a merged cross-table single-FK `Count`/`Sum` delta IVM CTE pair (`ivm_d_<idx>`, `ivm_u_<idx>`)
/// that updates ALL affected `GroupAggregate` columns on `host_entity` in ONE SINGLE `UPDATE "<host>"` CTE,
/// preventing PostgreSQL 18 sibling same-table `UPDATE` CTE silent column drops (`DEF-C20-01`).
/// Supports same-FK multi-aggregate (`Count` + `Sum`), dual-FK (`buyer_id` / `seller_id`), and
/// mixed `parent_ref_col` (`id` + alternate unique column) targeting the same host entity.
pub fn compile_merged_host_ivm_delta_cte(
  cte_idx : Int32,
  is_birth : Bool,
  source_spec : @ontology.EntitySpec,
  host_entity : String,
  aggs : ReadOnlyArray[HostGroupAggSpec],
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
) -> String? {
  let n = aggs.length()
  if n == 0 {
    return None
  }
  let src_cols = non_derived_columns(source_spec)
  let col_idx_map : Map[String, Int32] = Map([])
  let old_subst : Map[String, String] = Map([])
  let new_subst : Map[String, String] = Map([])
  for i = 0; i < src_cols.length(); i = i + 1 {
    let cname = src_cols[i].name
    col_idx_map[cname] = i
    old_subst[cname] = "u._old_\{i}"
    new_subst[cname] = "u._new_\{i}"
  }

  // Check if all aggregates target the exact same `parent_ref_col` on `host_entity`
  let first_pref = aggs[0].parent_ref_col
  let mut all_same_pref = true
  for j = 1; j < n; j = j + 1 {
    if aggs[j].parent_ref_col != first_pref {
      all_same_pref = false
      break
    }
  }

  let src_cte = if is_birth { "ins" } else { "upd" }
  let host_tbl = quote_pg_ident(host_entity)
  let union_parts : Array[String] = []
  let casts : Array[String] = []
  for j = 0; j < n; j = j + 1 {
    casts.push(if aggs[j].is_decimal { "numeric" } else { "bigint" })
  }

  for j = 0; j < n; j = j + 1 {
    let ag = aggs[j]
    let fk_idx = match col_idx_map.get(ag.child_fk_col) {
      Some(i) => i
      None => return None
    }
    let new_val_sql = match ag.agg {
      @ontology.AggOp::Count => "1::bigint"
      @ontology.AggOp::Sum(expr) =>
        compile_expr_sql(expr, table_alias="u", col_types~, subst_map=new_subst)
      _ => return None
    }
    let old_val_sql = match ag.agg {
      @ontology.AggOp::Count => "(-1)::bigint"
      @ontology.AggOp::Sum(expr) => {
        let e = compile_expr_sql(
          expr,
          table_alias="u",
          col_types~,
          subst_map=old_subst,
        )
        "(-(\{e}))"
      }
      _ => return None
    }
    let new_filter_sql = match ag.filter {
      Some(f) => {
        let fs = compile_expr_sql(
          f,
          table_alias="u",
          col_types~,
          subst_map=new_subst,
        )
        " AND ((\{fs}) IS TRUE)"
      }
      None => ""
    }
    let old_filter_sql = match ag.filter {
      Some(f) => {
        let fs = compile_expr_sql(
          f,
          table_alias="u",
          col_types~,
          subst_map=old_subst,
        )
        " AND ((\{fs}) IS TRUE)"
      }
      None => ""
    }

    // Build delta column list where slot `j` carries the delta and all other slots are `0::<cast>`
    fn build_branch_sql(
      is_old : Bool,
      val_sql : String,
      flt_sql : String,
    ) -> String {
      let fk_expr = if is_old { "u._old_\{fk_idx}" } else { "u._new_\{fk_idx}" }
      let need_host_join = !all_same_pref && ag.parent_ref_col != "id"
      let key_expr = if need_host_join {
        "_h.\"id\"::text"
      } else {
        "\{fk_expr}::text"
      }
      let from_clause = if need_host_join {
        let pref_q = quote_pg_ident(ag.parent_ref_col)
        "FROM \{src_cte} AS u JOIN \{host_tbl} AS _h ON _h.\{pref_q} = \{fk_expr}::text"
      } else {
        "FROM \{src_cte} AS u"
      }
      let sb = StringBuilder()
      sb.write_string("SELECT \{key_expr} AS ref_k")
      for k = 0; k < n; k = k + 1 {
        if k == j {
          sb.write_string(", (\{val_sql})::\{casts[k]} AS d\{k}")
        } else {
          sb.write_string(", 0::\{casts[k]} AS d\{k}")
        }
      }
      sb.write_string(" \{from_clause} WHERE \{fk_expr} IS NOT NULL\{flt_sql}")
      sb.to_string()
    }

    if !is_birth {
      union_parts.push(build_branch_sql(true, old_val_sql, old_filter_sql))
    }
    union_parts.push(build_branch_sql(false, new_val_sql, new_filter_sql))
  }

  let union_buf = StringBuilder()
  for i = 0; i < union_parts.length(); i = i + 1 {
    if i > 0 {
      union_buf.write_string(" UNION ALL ")
    }
    union_buf.write_string(union_parts[i])
  }

  let sel_buf = StringBuilder()
  let having_buf = StringBuilder()
  let set_buf = StringBuilder()
  for j = 0; j < n; j = j + 1 {
    sel_buf.write_string(
      ", COALESCE(SUM(_raw.d\{j}), 0)::\{casts[j]} AS td\{j}",
    )
    if j > 0 {
      having_buf.write_string(" OR ")
      set_buf.write_string(", ")
    }
    having_buf.write_string("COALESCE(SUM(_raw.d\{j}), 0) <> 0")
    let dcol = quote_pg_ident(aggs[j].derived_col)
    set_buf.write_string("\{dcol} = COALESCE(h.\{dcol}, 0) + _d.td\{j}")
  }

  let join_col = if all_same_pref {
    quote_pg_ident(first_pref)
  } else {
    "\"id\""
  }
  Some(
    "ivm_d_\{cte_idx} AS (SELECT _raw.ref_k\{sel_buf.to_string()} FROM (\{union_buf.to_string()}) AS _raw GROUP BY _raw.ref_k HAVING \{having_buf.to_string()}), ivm_u_\{cte_idx} AS (UPDATE \{host_tbl} AS h SET \"_version\" = h.\"_version\" + 1, \{set_buf.to_string()} FROM ivm_d_\{cte_idx} AS _d WHERE h.\{join_col} = _d.ref_k AND h.\{join_col} = ANY(ARRAY(SELECT _ak.ref_k FROM ivm_d_\{cte_idx} AS _ak)) RETURNING h.\"id\" AS _row_id, h.\"_version\" AS _new_ver)",
  )
}

///|
/// Compiles a cross-table single-FK `Count`/`Sum` delta IVM CTE pair (`ivm_d_<idx>`, `ivm_u_<idx>`)
/// directly consuming the `OLD`/`NEW` columns projected by `upd` (or `NEW` columns of `ins` for births)
/// inside `SetUpdateWithChange` / `SetBirthWithChange` so multi-row set DML + IVM runs in 1 SQL stmt.
pub fn compile_set_ivm_delta_cte(
  cte_idx : Int32,
  is_birth : Bool,
  source_spec : @ontology.EntitySpec,
  host_entity : String,
  derived_col : String,
  child_fk_col : String,
  parent_ref_col : String,
  agg : @ontology.AggOp,
  filter : @ontology.Expr?,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  is_decimal~ : Bool = false,
) -> String? {
  compile_merged_host_ivm_delta_cte(
    cte_idx,
    is_birth,
    source_spec,
    host_entity,
    ReadOnlyArray::from_array([
      { derived_col, child_fk_col, parent_ref_col, agg, filter, is_decimal, },
    ]),
    col_types,
  )
}

///|
/// Compiles ordered-lock `Lookup` refresh SQL updating materialized target attributes
/// on affected host rows `h."id" = ANY($1::text[])` (D-05.3).
pub fn compile_lookup_refresh_op(
  host_entity : String,
  derived_col : String,
  target_entity : String,
  child_fk_col : String,
  parent_ref_col : String,
  target_col : String,
) -> SqlPlanOp {
  let host_tbl = quote_pg_ident(host_entity)
  let tgt_tbl = quote_pg_ident(target_entity)
  let dcol = quote_pg_ident(derived_col)
  let cfk = quote_pg_ident(child_fk_col)
  let pref = quote_pg_ident(parent_ref_col)
  let tcol = quote_pg_ident(target_col)
  let sql = "WITH locked AS (SELECT h.\"id\" AS host_id, t.\{tcol} AS new_val FROM \{host_tbl} AS h LEFT JOIN \{tgt_tbl} AS t ON h.\{cfk} = t.\{pref} WHERE h.\"id\" = ANY($1::text[]) ORDER BY h.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE OF h) UPDATE \{host_tbl} AS host SET \{dcol} = locked.new_val FROM locked WHERE host.\"id\" = locked.host_id"
  SqlPlanOp::IvmLookupRefresh(
    host_entity~,
    derived_col~,
    target_entity~,
    child_fk_col~,
    parent_ref_col~,
    sql~,
  )
}

///|
/// Compiles reverse `Lookup` refresh SQL when target rows change: locks all matching hosts
/// ordered by `h."id" COLLATE "C" ASC FOR NO KEY UPDATE OF h` and updates `derived_col`.
/// Bound param: `$1` = `target_ids` (`text[]`).
pub fn compile_lookup_reverse_refresh_sql(
  host_entity : String,
  derived_col : String,
  target_entity : String,
  child_fk_col : String,
  parent_ref_col : String,
  target_col : String,
) -> String {
  let host_tbl = quote_pg_ident(host_entity)
  let tgt_tbl = quote_pg_ident(target_entity)
  let dcol = quote_pg_ident(derived_col)
  let cfk = quote_pg_ident(child_fk_col)
  let pref = quote_pg_ident(parent_ref_col)
  let tcol = quote_pg_ident(target_col)
  "WITH locked AS (SELECT h.\"id\" AS host_id, t.\{tcol} AS new_val FROM \{tgt_tbl} AS t JOIN \{host_tbl} AS h ON h.\{cfk} = t.\{pref} WHERE t.\"id\" = ANY($1::text[]) ORDER BY h.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE OF h) UPDATE \{host_tbl} AS host SET \{dcol} = locked.new_val FROM locked WHERE host.\"id\" = locked.host_id"
}

///|
/// Compiles a Fail-Closed layer-end `GateDecl` check SQL using `IS NOT TRUE` so both
/// `FALSE` and `NULL / UNKNOWN` trigger atomic transaction rollback (D-04.1, Scenario 54).
/// Bound param: `$1` = `entered_row_ids` (`text[]`).
pub fn compile_layer_end_gate_op(
  gate : @ontology.GateDecl,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  subst_map : Map[String, String],
) -> SqlPlanOp {
  let tbl = quote_pg_ident(gate.entity())
  let pred_sql = compile_expr_sql(
    gate.predicate(),
    table_alias="t",
    col_types~,
    subst_map~,
  )
  let sql = "SELECT t.\"id\" FROM \{tbl} AS t WHERE t.\"id\" = ANY($1::text[]) AND (\{pred_sql}) IS NOT TRUE ORDER BY t.\"id\" COLLATE \"C\" ASC LIMIT 1"
  SqlPlanOp::LayerEndGateCheck(
    entity=gate.entity(),
    entered_state=gate.entered_state(),
    refusal_code=gate.refusal_code(),
    decl_ordinal=gate.decl_ordinal(),
    sql~,
  )
}

///|
/// Compiles a complete PostgreSQL 18 `CompiledSqlBundle` from a validated `@plan.CompiledPlan`.
pub fn compile_plan(plan : @plan.CompiledPlan) -> CompiledSqlBundle {
  let col_types : Map[@ontology.ColRef, @ontology.ColumnValueType] = Map([])
  let mut has_deferred = false

  for ent in plan.entities() {
    for c in ent.columns() {
      col_types[@ontology.ColRef::new(ent.name(), c.name)] = c.value_type
    }
    if ent.foreign_keys().length() > 0 {
      has_deferred = true
    }
  }
  for uq in plan.unique_constraints() {
    if uq.mode == @plan.UniqueMode::DeferredMutable {
      has_deferred = true
    }
  }

  let ddl_statements = compile_all_ddl(plan)
  let entity_fold_writeback_ops : Array[(String, SqlPlanOp)] = []
  let entity_fold_stage_ops : Array[(String, SqlPlanOp)] = []
  for ent in plan.entities() {
    entity_fold_writeback_ops.push((ent.name(), compile_fold_writeback_op(ent)))
    entity_fold_stage_ops.push((ent.name(), compile_fold_stage_upsert_op(ent)))
  }

  let ivm_ops : Array[SqlPlanOp] = []
  let gate_ops : Array[SqlPlanOp] = []
  let entity_scalar_emitted : Map[String, Bool] = Map([])
  let entity_specs : Map[String, @ontology.EntitySpec] = Map([])
  for ent in plan.entities() {
    entity_specs[ent.name()] = ent
  }

  for cr in plan.derived_graph().topo_order {
    match entity_specs.get(cr.entity) {
      Some(ent) =>
        for d in ent.derived() {
          if d.col() == cr.col {
            match d.def() {
              @ontology.DerivedDef::SameRowScalar(..) =>
                if !entity_scalar_emitted.contains(cr.entity) {
                  entity_scalar_emitted[cr.entity] = true
                  match compile_same_row_scalar_refresh_op(plan, cr.entity) {
                    Some(op) => ivm_ops.push(op)
                    None => ()
                  }
                }
              @ontology.DerivedDef::GroupAggregate(
                source_entity~,
                group_by_fks~,
                agg~,
                ..
              ) =>
                if group_by_fks.length() == 1 {
                  match agg {
                    @ontology.AggOp::Count | @ontology.AggOp::Sum(_) => {
                      let is_dec = match col_types.get(cr) {
                        Some(@ontology.ColumnValueType::Decimal(..)) => true
                        _ => false
                      }
                      ivm_ops.push(
                        compile_count_sum_delta_op(
                          cr.entity,
                          cr.col,
                          source_entity,
                          group_by_fks[0].child_fk_col,
                          group_by_fks[0].parent_ref_col,
                          is_decimal=is_dec,
                        ),
                      )
                    }
                    _ => ()
                  }
                }
              @ontology.DerivedDef::Lookup(
                pointer_fk~,
                target_entity~,
                target_col~,
              ) =>
                ivm_ops.push(
                  compile_lookup_refresh_op(
                    cr.entity,
                    cr.col,
                    target_entity,
                    pointer_fk.child_fk_col,
                    pointer_fk.parent_ref_col,
                    target_col,
                  ),
                )
              _ => ()
            }
          }
        }
      None => ()
    }
  }

  for ent in plan.entities() {
    let subst_map = build_same_row_scalar_subst_map(
      plan,
      ent.name(),
      table_alias="t",
    )
    for g in ent.gates() {
      gate_ops.push(compile_layer_end_gate_op(g, col_types, subst_map))
    }
  }

  let interaction_ops : Array[(String, ReadOnlyArray[SqlPlanOp])] = []
  for ip in plan.interactions() {
    let ops : Array[SqlPlanOp] = []
    if ip.required_scc_gates.length() > 0 {
      ops.push(compile_advisory_scc_gate_op(ip.required_scc_gates))
    }
    let inter_decl_opt = plan.interaction_decl(ip.name)
    for l_idx = 0; l_idx < ip.layers.length(); l_idx = l_idx + 1 {
      let lp = ip.layers[l_idx]
      if lp.has_cross_table_war_cycle {
        let members : Array[WarCycleTableUpdate] = []
        for e in lp.war_entity_order {
          match entity_specs.get(e) {
            Some(sp) => {
              let brs = if l_idx == 0 {
                compile_plan_time_branches_for_entity(
                  plan, inter_decl_opt, sp, col_types, 3,
                )
              } else {
                []
              }
              members.push({
                spec: sp,
                branches: ReadOnlyArray::from_array(brs),
              })
            }
            None => ()
          }
        }
        ops.push(compile_war_sibling_cte_op(ReadOnlyArray::from_array(members)))
      } else {
        for e in lp.war_entity_order {
          match entity_specs.get(e) {
            Some(sp) => {
              let mut is_mixed = false
              for me in lp.mixed_fold_set_entities {
                if me == e {
                  is_mixed = true
                }
              }
              let mut is_fold = false
              for fe in lp.fold_entities {
                if fe == e {
                  is_fold = true
                }
              }
              if is_mixed {
                let set_brs = if l_idx == 0 {
                  compile_plan_time_branches_for_entity(
                    plan, inter_decl_opt, sp, col_types, 4,
                  )
                } else {
                  []
                }
                ops.push(compile_fold_read_locked_op(sp))
                ops.push(compile_fold_stage_upsert_op(sp))
                ops.push(
                  compile_mixed_fold_set_single_publish_op(
                    sp,
                    ReadOnlyArray::from_array(set_brs),
                  ),
                )
              } else if is_fold {
                ops.push(compile_fold_read_locked_op(sp))
                ops.push(compile_fold_writeback_op(sp))
              } else {
                let has_pure_birth = has_plan_time_pure_birth_for_entity(
                  inter_decl_opt, e,
                )
                if l_idx == 0 && has_pure_birth {
                  ops.push(compile_set_birth_with_change_op(sp))
                } else {
                  let brs = if l_idx == 0 {
                    compile_plan_time_branches_for_entity(
                      plan, inter_decl_opt, sp, col_types, 3,
                    )
                  } else {
                    []
                  }
                  ops.push(compile_ordered_lateral_lock_op(e))
                  ops.push(
                    compile_set_update_with_change_op(
                      sp,
                      ReadOnlyArray::from_array(brs),
                    ),
                  )
                }
              }
            }
            None => ()
          }
        }
      }
    }
    if has_deferred {
      ops.push(compile_enforce_deferred_constraints_op())
    }
    ops.push(compile_cleanup_dispatch_reached_op())
    interaction_ops.push((ip.name, ReadOnlyArray::from_array(ops)))
  }

  let seal = @plan.compiled_plan_internal_seal(@kernel.Cap::mint(), plan)
  {
    ddl_statements,
    entity_fold_writeback_ops: ReadOnlyArray::from_array(
      entity_fold_writeback_ops,
    ),
    entity_fold_stage_ops: ReadOnlyArray::from_array(entity_fold_stage_ops),
    ivm_ops: ReadOnlyArray::from_array(ivm_ops),
    gate_ops: ReadOnlyArray::from_array(gate_ops),
    interaction_ops: ReadOnlyArray::from_array(interaction_ops),
    has_deferred_constraints: has_deferred,
    internal_seal: seal,
  }
}

///|
fn has_plan_time_pure_birth_for_entity(
  inter_decl_opt : @ontology.InteractionDecl?,
  entity : String,
) -> Bool {
  match inter_decl_opt {
    None => false
    Some(idecl) => {
      for a in idecl.actions {
        if a.target_ent() == entity {
          match a.match_spec() {
            @ontology.MatchSpec::MatchBorn(..) => return true
            _ => ()
          }
        }
      }
      false
    }
  }
}

///|
fn compile_plan_time_branches_for_entity(
  plan : @plan.CompiledPlan,
  inter_decl_opt : @ontology.InteractionDecl?,
  spec : @ontology.EntitySpec,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  start_slot : Int32,
) -> Array[SetBranchSpec] {
  let out : Array[SetBranchSpec] = []
  let idecl = match inter_decl_opt {
    Some(d) => d
    None => return out
  }
  let param_slots : Map[String, String] = Map([])
  let mut slot = start_slot
  for p in idecl.params {
    let ty = pg_column_type(p.value_type)
    param_slots[p.name] = "($\{slot}::\{ty})"
    slot = slot + 1
  }
  let subst_map = build_same_row_scalar_subst_map(
    plan,
    spec.name(),
    table_alias="t",
  )
  let mut state_col = "state"
  for c in spec.columns() {
    if c.role is @ontology.ColumnRoleKind::State(..) {
      state_col = c.name
      break
    }
  }
  for a in idecl.actions {
    if a.target_ent() != spec.name() {
      continue
    }
    let base_pred = match a.match_spec() {
      @ontology.MatchSpec::MatchConst(const_pk~) =>
        "t.\"id\" = \{quote_pg_literal(const_pk)}"
      @ontology.MatchSpec::MatchByColEq(target_col~, scalar~, extra_filter~) => {
        let sc_sql = match scalar {
          @ontology.ScalarRef::ConstScalar(c) => quote_pg_literal(c)
          @ontology.ScalarRef::ParamScalar(pname) =>
            match param_slots.get(pname) {
              Some(s) => s
              None => {
                let s = "($\{slot}::text)"
                param_slots[pname] = s
                slot = slot + 1
                s
              }
            }
          @ontology.ScalarRef::CausePkScalar => continue
        }
        let p0 = "t.\{quote_pg_ident(target_col)} = \{sc_sql}"
        match extra_filter {
          Some(ef) => {
            let ef_sql = compile_expr_sql(
              ef,
              table_alias="t",
              col_types~,
              subst_map~,
              param_slots~,
            )
            "(\{p0} AND (\{ef_sql}))"
          }
          None => p0
        }
      }
      _ => continue
    }
    let pred = match a.from_states() {
      Some(fs) => {
        let in_buf = StringBuilder()
        for i = 0; i < fs.length(); i = i + 1 {
          if i > 0 {
            in_buf.write_string(", ")
          }
          in_buf.write_string(quote_pg_literal(fs[i]))
        }
        "(\{base_pred} AND t.\{quote_pg_ident(state_col)} IN (\{in_buf.to_string()}))"
      }
      None => base_pred
    }
    match a.body() {
      @ontology.TransitionStmt::Patch(patches) => {
        let assigns : Array[(String, String)] = []
        for p in patches {
          let rhs = match p.kind() {
            @ontology.FieldPatchKind::Set(expr~, ..) =>
              compile_expr_sql(
                expr,
                table_alias="t",
                col_types~,
                subst_map~,
                param_slots~,
              )
            @ontology.FieldPatchKind::AddDelta(delta~) => {
              let d = compile_expr_sql(
                delta,
                table_alias="t",
                col_types~,
                subst_map~,
                param_slots~,
              )
              "(t.\{quote_pg_ident(p.col())} + (\{d}))"
            }
            @ontology.FieldPatchKind::SetState(state~) =>
              quote_pg_literal(state)
          }
          assigns.push((p.col(), rhs))
        }
        out.push({
          predicate_sql: pred,
          col_assignments: ReadOnlyArray::from_array(assigns),
        })
      }
      _ => ()
    }
  }
  out
}
