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
  let sql = "UPDATE \{host_tbl} AS h SET \{dcol} = COALESCE(h.\{dcol}, 0) + d.delta FROM UNNEST($1::text[], $2::\{delta_arr_ty}) AS d(ref_k, delta) WHERE h.\{pref} = d.ref_k AND h.\{pref} = ANY($1::text[])"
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
    for lp in ip.layers {
      if lp.has_cross_table_war_cycle {
        let members : Array[WarCycleTableUpdate] = []
        for e in lp.war_entity_order {
          match entity_specs.get(e) {
            Some(sp) =>
              members.push({
                spec: sp,
                branches: ReadOnlyArray::from_array([]),
              })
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
                ops.push(compile_fold_read_locked_op(sp))
                ops.push(compile_fold_stage_upsert_op(sp))
                ops.push(
                  compile_mixed_fold_set_single_publish_op(
                    sp,
                    ReadOnlyArray::from_array([]),
                  ),
                )
              } else if is_fold {
                ops.push(compile_fold_read_locked_op(sp))
                ops.push(compile_fold_writeback_op(sp))
              } else {
                ops.push(compile_ordered_lateral_lock_op(e))
                ops.push(
                  compile_set_update_with_change_op(
                    sp,
                    ReadOnlyArray::from_array([]),
                  ),
                )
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
