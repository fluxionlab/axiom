///|
/// Helper: returns true if the given column on `entity` has PG `TEXT` type (needs `COLLATE "C"`).
fn col_is_pg_text(
  entity : String,
  col : String,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
) -> Bool {
  if col == "id" {
    return true
  }
  match col_types.get(@ontology.ColRef::new(entity, col)) {
    Some(@ontology.ColumnValueType::Text) => true
    _ => false
  }
}

///|
/// Helper: resolves PG scalar type & array type for `(entity, col)` (defaulting `"id"` to `TEXT`/`text[]`).
fn col_pg_types(
  entity : String,
  col : String,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
) -> (String, String, Bool) {
  if col == "id" {
    return ("TEXT", "text[]", true)
  }
  match col_types.get(@ontology.ColRef::new(entity, col)) {
    Some(ty) =>
      (
        pg_column_type(ty),
        pg_array_type(ty),
        ty == @ontology.ColumnValueType::Text,
      )
    None => ("TEXT", "text[]", true)
  }
}

///|
/// Builds an injective PostgreSQL escaped tuple text expression (`\` -> `\\`, `|` -> `\|`,
/// joined by `|`) matching MoonBit's `encode_escaped_tuple` 100% across all UTF-8 strings.
fn pg_escaped_tuple_expr(exprs : Array[String]) -> String {
  let buf = StringBuilder()
  buf.write_char('(')
  for i = 0; i < exprs.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(" || '|' || ")
    }
    buf.write_string(
      "replace(replace((\{exprs[i]})::text, E'\\\\', E'\\\\\\\\'), '|', E'\\\\|')",
    )
  }
  buf.write_char(')')
  buf.to_string()
}

///|
/// Unified natural-key grouping predicate (D-05.1, D-05.2): returns `true` for ANY
/// `GroupAggregate` or `Extremum` whose `group_by_fks` uses a multi-column key (`length > 1`)
/// OR a single-column key without a matching physical FK constraint `(child_fk_col, host_entity,
/// parent_ref_col)` on `source_entity` (covering both `parent_ref_col == "id"` and `!= "id"`).
pub fn is_natural_key_grouping(
  plan : @plan.CompiledPlan,
  host_entity : String,
  source_entity : String,
  group_by_fks : ReadOnlyArray[@ontology.FkPair],
) -> Bool {
  if group_by_fks.length() == 0 {
    return false
  }
  if group_by_fks.length() > 1 {
    return true
  }
  let fk0 = group_by_fks[0]
  match plan.entity(source_entity) {
    Some(spec) => {
      for fk in spec.foreign_keys() {
        if fk.child_fk_col == fk0.child_fk_col &&
          fk.target_entity == host_entity &&
          fk.parent_ref_col == fk0.parent_ref_col {
          return false
        }
      }
      true
    }
    None => true
  }
}

///|
/// Compiles the standalone deduplicated, `COLLATE "C"` ascending `_GroupAnchor_` pre-statement
/// UPSERT (D-05.1) preventing PG `21000` on duplicate batch keys and RC/SSI stale snapshots.
/// Bound params: `$1` = `agg_ids` (`text[]`), `$2` = `group_key_hashes` (`text[]`).
pub fn compile_group_anchor_upsert_op() -> SqlPlanOp {
  SqlPlanOp::GroupAnchorUpsert(
    sql="INSERT INTO \"_GroupAnchor_\" (\"agg_id\", \"group_key_hash\", \"_version\") SELECT u.agg_id COLLATE \"C\", u.group_key_hash COLLATE \"C\", 1 FROM UNNEST($1::text[], $2::text[]) AS u(agg_id, group_key_hash) GROUP BY u.agg_id COLLATE \"C\", u.group_key_hash COLLATE \"C\" ORDER BY u.agg_id COLLATE \"C\" ASC, u.group_key_hash COLLATE \"C\" ASC ON CONFLICT (\"agg_id\", \"group_key_hash\") DO UPDATE SET \"_version\" = \"_GroupAnchor_\".\"_version\" + 1",
  )
}

///|
/// Descriptor of one natural-key `GroupAggregate` requiring a standalone pre-statement
/// `"_GroupAnchor_"` UPSERT before a zero-row-pull `SetUpdateWithChange`.
#derive(Eq, Debug)
pub(all) struct NaturalKeyAnchorTarget {
  agg_id : String
  group_by_fks : ReadOnlyArray[@ontology.FkPair]
}

///|
/// Compiles a standalone deduplicated, `COLLATE "C"` ascending `"_GroupAnchor_"` pre-statement
/// UPSERT derived directly from a `SetUpdateWithChange`'s matched source rows (covering both
/// pre-update old key tuples and post-update new key tuples on key changes) with 0 row pulls.
pub fn compile_group_anchor_from_src_update_sql(
  source_entity : String,
  branches : ReadOnlyArray[SetBranchSpec],
  targets : ReadOnlyArray[NaturalKeyAnchorTarget],
  additive_branches~ : ReadOnlyArray[SetBranchSpec] = ReadOnlyArray::from_array([],
  ),
  pre_ctes~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  from_clause_sql~ : String = "",
) -> String {
  let src_tbl = quote_pg_ident(source_entity)
  let where_buf = StringBuilder()
  if branches.length() == 0 && additive_branches.length() == 0 {
    where_buf.write_string("FALSE")
  } else {
    let mut wrote_any = false
    for i = 0; i < branches.length(); i = i + 1 {
      if wrote_any {
        where_buf.write_string(" OR ")
      }
      where_buf.write_string("(\{branches[i].predicate_sql})")
      wrote_any = true
    }
    for i = 0; i < additive_branches.length(); i = i + 1 {
      if wrote_any {
        where_buf.write_string(" OR ")
      }
      where_buf.write_string("(\{additive_branches[i].predicate_sql})")
      wrote_any = true
    }
  }
  let where_sql = where_buf.to_string()

  fn new_col_sql(col_name : String) -> String {
    let q = quote_pg_ident(col_name)
    let mut has_set = false
    for br in branches {
      for a in br.col_assignments {
        if a.0 == col_name {
          has_set = true
          break
        }
      }
    }
    let add_pairs : Array[(String, String)] = []
    for abr in additive_branches {
      for a in abr.col_assignments {
        if a.0 == col_name {
          add_pairs.push((abr.predicate_sql, a.1))
        }
      }
    }
    if !has_set && add_pairs.length() == 0 {
      return "t.\{q}"
    }
    let sb = StringBuilder()
    sb.write_string("(CASE")
    for br in branches {
      for a in br.col_assignments {
        if a.0 == col_name {
          sb.write_string(" WHEN (\{br.predicate_sql}) THEN (\{a.1})")
        }
      }
    }
    append_additive_col_sum_sql(sb, q, add_pairs)
    sb.write_string(" ELSE t.\{q} END)")
    sb.to_string()
  }

  let from_extra = if from_clause_sql.length() > 0 {
    let stripped = if from_clause_sql.has_prefix("FROM ") {
      from_clause_sql
      .clamped_view(start=5, end=from_clause_sql.length())
      .to_owned()
    } else {
      from_clause_sql
    }
    ", \{stripped}"
  } else {
    ""
  }

  let union_parts : Array[String] = []
  for tgt in targets {
    let aid_lit = quote_pg_literal(tgt.agg_id)
    let old_exprs : Array[String] = []
    let new_exprs : Array[String] = []
    let old_nn = StringBuilder()
    let new_nn = StringBuilder()
    let mut any_key_changed = false
    for i = 0; i < tgt.group_by_fks.length(); i = i + 1 {
      let cfk = tgt.group_by_fks[i].child_fk_col
      let oe = "t.\{quote_pg_ident(cfk)}"
      let ne = new_col_sql(cfk)
      if ne != oe {
        any_key_changed = true
      }
      old_exprs.push(oe)
      new_exprs.push(ne)
      if i > 0 {
        old_nn.write_string(" AND ")
        new_nn.write_string(" AND ")
      }
      old_nn.write_string("(\{oe}) IS NOT NULL")
      new_nn.write_string("(\{ne}) IS NOT NULL")
    }
    let old_hash = "encode(sha256(convert_to(\{pg_escaped_tuple_expr(old_exprs)}, 'UTF8')), 'hex')"
    union_parts.push(
      "SELECT \{aid_lit}::text AS agg_id, \{old_hash} AS group_key_hash FROM \{src_tbl} AS t\{from_extra} WHERE (\{where_sql}) AND (\{old_nn.to_string()})",
    )
    if any_key_changed {
      let new_hash = "encode(sha256(convert_to(\{pg_escaped_tuple_expr(new_exprs)}, 'UTF8')), 'hex')"
      union_parts.push(
        "SELECT \{aid_lit}::text AS agg_id, \{new_hash} AS group_key_hash FROM \{src_tbl} AS t\{from_extra} WHERE (\{where_sql}) AND (\{new_nn.to_string()})",
      )
    }
  }

  let ubuf = StringBuilder()
  for i = 0; i < union_parts.length(); i = i + 1 {
    if i > 0 {
      ubuf.write_string(" UNION ALL ")
    }
    ubuf.write_string(union_parts[i])
  }
  let cte_prefix = if pre_ctes.length() > 0 {
    let cb = StringBuilder()
    cb.write_string("WITH ")
    for i = 0; i < pre_ctes.length(); i = i + 1 {
      if i > 0 {
        cb.write_string(", ")
      }
      cb.write_string(pre_ctes[i])
    }
    cb.write_string(" ")
    cb.to_string()
  } else {
    ""
  }
  "\{cte_prefix}INSERT INTO \"_GroupAnchor_\" (\"agg_id\", \"group_key_hash\", \"_version\") SELECT u.agg_id COLLATE \"C\", u.group_key_hash COLLATE \"C\", 1 FROM (\{ubuf.to_string()}) AS u GROUP BY u.agg_id COLLATE \"C\", u.group_key_hash COLLATE \"C\" ORDER BY u.agg_id COLLATE \"C\" ASC, u.group_key_hash COLLATE \"C\" ASC ON CONFLICT (\"agg_id\", \"group_key_hash\") DO UPDATE SET \"_version\" = \"_GroupAnchor_\".\"_version\" + 1"
}

///|
/// Compiles a standalone deduplicated, `COLLATE "C"` ascending `"_GroupAnchor_"` pre-statement
/// UPSERT derived directly from a `SetDeleteWithChange`'s matched source rows with 0 row pulls (`F-06`).
pub fn compile_group_anchor_from_src_delete_sql(
  source_entity : String,
  where_sql : String,
  targets : ReadOnlyArray[NaturalKeyAnchorTarget],
  pre_ctes~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  using_clause_sql~ : String = "",
) -> String {
  let src_tbl = quote_pg_ident(source_entity)
  let from_extra = if using_clause_sql.length() > 0 {
    let stripped = if using_clause_sql.has_prefix("USING ") {
      using_clause_sql
      .clamped_view(start=6, end=using_clause_sql.length())
      .to_owned()
    } else if using_clause_sql.has_prefix("FROM ") {
      using_clause_sql
      .clamped_view(start=5, end=using_clause_sql.length())
      .to_owned()
    } else {
      using_clause_sql
    }
    ", \{stripped}"
  } else {
    ""
  }
  let union_parts : Array[String] = []
  for tgt in targets {
    let aid_lit = quote_pg_literal(tgt.agg_id)
    let old_exprs : Array[String] = []
    let old_nn = StringBuilder()
    for i = 0; i < tgt.group_by_fks.length(); i = i + 1 {
      let cfk = tgt.group_by_fks[i].child_fk_col
      let oe = "t.\{quote_pg_ident(cfk)}"
      old_exprs.push(oe)
      if i > 0 {
        old_nn.write_string(" AND ")
      }
      old_nn.write_string("(\{oe}) IS NOT NULL")
    }
    let old_hash = "encode(sha256(convert_to(\{pg_escaped_tuple_expr(old_exprs)}, 'UTF8')), 'hex')"
    union_parts.push(
      "SELECT \{aid_lit}::text AS agg_id, \{old_hash} AS group_key_hash FROM \{src_tbl} AS t\{from_extra} WHERE (\{where_sql}) AND (\{old_nn.to_string()})",
    )
  }
  let ubuf = StringBuilder()
  for i = 0; i < union_parts.length(); i = i + 1 {
    if i > 0 {
      ubuf.write_string(" UNION ALL ")
    }
    ubuf.write_string(union_parts[i])
  }
  let cte_prefix = if pre_ctes.length() > 0 {
    let cb = StringBuilder()
    cb.write_string("WITH ")
    for i = 0; i < pre_ctes.length(); i = i + 1 {
      if i > 0 {
        cb.write_string(", ")
      }
      cb.write_string(pre_ctes[i])
    }
    cb.write_string(" ")
    cb.to_string()
  } else {
    ""
  }
  "\{cte_prefix}INSERT INTO \"_GroupAnchor_\" (\"agg_id\", \"group_key_hash\", \"_version\") SELECT u.agg_id COLLATE \"C\", u.group_key_hash COLLATE \"C\", 1 FROM (\{ubuf.to_string()}) AS u GROUP BY u.agg_id COLLATE \"C\", u.group_key_hash COLLATE \"C\" ORDER BY u.agg_id COLLATE \"C\" ASC, u.group_key_hash COLLATE \"C\" ASC ON CONFLICT (\"agg_id\", \"group_key_hash\") DO UPDATE SET \"_version\" = \"_GroupAnchor_\".\"_version\" + 1"
}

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
/// Compiles generalized incremental delta IVM `UPDATE` SQL for ANY `GroupAggregate`
/// (`Count`, `Sum`, `Average`, `WeightedSum`, `Any`, `Every`) over single or multi-column
/// natural keys (`group_by_fks.length() >= 1`), maintaining persistent hidden wide accumulators
/// (`_acc_sum_*`, `_acc_cnt_*`, `_acc_true_*`, `_acc_false_*`) and `0-ULP` five-mode rounding (D-05.1, D-05.4).
/// Bound params: `$1..$K` = host key arrays, `$(K+1)` = primary delta array, `$(K+2)` = cnt_delta array (for `Average`).
pub fn compile_group_agg_delta_op(
  host_entity : String,
  derived_col : String,
  source_entity : String,
  group_by_fks : ReadOnlyArray[@ontology.FkPair],
  agg : @ontology.AggOp,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
) -> SqlPlanOp {
  let k = group_by_fks.length()
  let host_tbl = quote_pg_ident(host_entity)
  let dcol = quote_pg_ident(derived_col)
  let host_col_ty = col_types
    .get(@ontology.ColRef::new(host_entity, derived_col))
    .unwrap_or(@ontology.ColumnValueType::Int64)

  let unnest_args = StringBuilder()
  let unnest_cols = StringBuilder()
  let where_buf = StringBuilder()
  let fk_names = StringBuilder()
  let pref_names = StringBuilder()
  for i = 0; i < k; i = i + 1 {
    let fk = group_by_fks[i]
    let (_, arr_ty, _) = col_pg_types(host_entity, fk.parent_ref_col, col_types)
    let slot = i + 1
    let pref_q = quote_pg_ident(fk.parent_ref_col)
    if i > 0 {
      unnest_args.write_string(", ")
      unnest_cols.write_string(", ")
      where_buf.write_string(" AND ")
      fk_names.write_char(',')
      pref_names.write_char(',')
    }
    fk_names.write_string(fk.child_fk_col)
    pref_names.write_string(fk.parent_ref_col)
    let col_alias = if k == 1 { "ref_k" } else { "k\{i}" }
    unnest_args.write_string("$\{slot}::\{arr_ty}")
    unnest_cols.write_string(col_alias)
    where_buf.write_string(
      "h.\{pref_q} = d.\{col_alias} AND h.\{pref_q} = ANY($\{slot}::\{arr_ty})",
    )
  }

  let delta_slot = k + 1
  let set_sql = match agg {
    @ontology.AggOp::Count => {
      unnest_args.write_string(", $\{delta_slot}::bigint[]")
      unnest_cols.write_string(", delta")
      "\"_version\" = h.\"_version\" + 1, \{dcol} = COALESCE(h.\{dcol}, 0) + d.delta"
    }
    @ontology.AggOp::Sum(_) =>
      match host_col_ty {
        @ontology.ColumnValueType::Decimal(precision~, scale~) => {
          let acc_sum = quote_pg_ident(acc_sum_col_name(derived_col))
          unnest_args.write_string(", $\{delta_slot}::numeric[]")
          unnest_cols.write_string(", delta")
          "\"_version\" = h.\"_version\" + 1, \{acc_sum} = h.\{acc_sum} + d.delta, \{dcol} = CAST((h.\{acc_sum} + d.delta) AS NUMERIC(\{precision}, \{scale}))"
        }
        _ => {
          unnest_args.write_string(", $\{delta_slot}::bigint[]")
          unnest_cols.write_string(", delta")
          "\"_version\" = h.\"_version\" + 1, \{dcol} = COALESCE(h.\{dcol}, 0) + d.delta"
        }
      }
    @ontology.AggOp::WeightedSum(..) => {
      let acc_sum = quote_pg_ident(acc_sum_col_name(derived_col))
      let cast_ty = pg_column_type(host_col_ty)
      unnest_args.write_string(", $\{delta_slot}::numeric[]")
      unnest_cols.write_string(", delta")
      "\"_version\" = h.\"_version\" + 1, \{acc_sum} = h.\{acc_sum} + d.delta, \{dcol} = CAST((h.\{acc_sum} + d.delta) AS \{cast_ty})"
    }
    @ontology.AggOp::Average(rounding~, out_precision~, out_scale~, ..) => {
      let acc_sum = quote_pg_ident(acc_sum_col_name(derived_col))
      let acc_cnt = quote_pg_ident(acc_cnt_col_name(derived_col))
      let s_in = infer_agg_accumulator_scale(
        host_entity, derived_col, agg, col_types,
      )
      let cnt_slot = k + 2
      unnest_args.write_string(
        ", $\{delta_slot}::numeric[], $\{cnt_slot}::bigint[]",
      )
      unnest_cols.write_string(", delta, cnt_delta")
      let avg_expr = compile_decimal_round_div_sql(
        "h.\{acc_sum} + d.delta",
        "h.\{acc_cnt} + d.cnt_delta",
        s_in,
        out_precision,
        out_scale,
        rounding,
      )
      "\"_version\" = h.\"_version\" + 1, \{acc_sum} = h.\{acc_sum} + d.delta, \{acc_cnt} = h.\{acc_cnt} + d.cnt_delta, \{dcol} = \{avg_expr}"
    }
    @ontology.AggOp::Any(_) => {
      let acc_t = quote_pg_ident(acc_true_col_name(derived_col))
      unnest_args.write_string(", $\{delta_slot}::bigint[]")
      unnest_cols.write_string(", delta")
      "\"_version\" = h.\"_version\" + 1, \{acc_t} = h.\{acc_t} + d.delta, \{dcol} = ((h.\{acc_t} + d.delta) > 0)"
    }
    @ontology.AggOp::Every(_) => {
      let acc_f = quote_pg_ident(acc_false_col_name(derived_col))
      unnest_args.write_string(", $\{delta_slot}::bigint[]")
      unnest_cols.write_string(", delta")
      "\"_version\" = h.\"_version\" + 1, \{acc_f} = h.\{acc_f} + d.delta, \{dcol} = ((h.\{acc_f} + d.delta) = 0)"
    }
  }

  let sql = "UPDATE \{host_tbl} AS h SET \{set_sql} FROM UNNEST(\{unnest_args.to_string()}) AS d(\{unnest_cols.to_string()}) WHERE \{where_buf.to_string()} RETURNING h.\"id\" AS _row_id, h.\"_version\" AS _new_ver, OLD.\{dcol}::text AS _old_val"
  SqlPlanOp::IvmCountSumDelta(
    host_entity~,
    derived_col~,
    source_entity~,
    child_fk_col=fk_names.to_string(),
    parent_ref_col=pref_names.to_string(),
    sql~,
  )
}

///|
/// Compiles exact single- or multi-column natural-key indexed recompute SQL for newly born
/// host rows or initial seeding, covering ALL 6 `AggOp`s and atomically populating hidden
/// wide accumulator / boolean counter columns alongside the public derived column (D-05.1, D-05.4).
/// Bound param: `$1` = `host_ids` (`text[]`).
pub fn compile_group_agg_recompute_sql(
  host_entity : String,
  derived_col : String,
  source_entity : String,
  group_by_fks : ReadOnlyArray[@ontology.FkPair],
  agg : @ontology.AggOp,
  filter : @ontology.Expr?,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  src_scalar_subst : Map[String, String],
) -> String {
  let host_tbl = quote_pg_ident(host_entity)
  let src_tbl = quote_pg_ident(source_entity)
  let dcol = quote_pg_ident(derived_col)
  let host_col_ty = col_types
    .get(@ontology.ColRef::new(host_entity, derived_col))
    .unwrap_or(@ontology.ColumnValueType::Int64)

  let join_buf = StringBuilder()
  for i = 0; i < group_by_fks.length(); i = i + 1 {
    if i > 0 {
      join_buf.write_string(" AND ")
    }
    let cfk = quote_pg_ident(group_by_fks[i].child_fk_col)
    let pref = quote_pg_ident(group_by_fks[i].parent_ref_col)
    join_buf.write_string("s.\{cfk} = h.\{pref}")
  }
  let join_sql = join_buf.to_string()
  let filter_sql = match filter {
    Some(f) => {
      let fs = compile_expr_sql(
        f,
        table_alias="s",
        col_types~,
        subst_map=src_scalar_subst,
      )
      " AND ((\{fs}) IS TRUE)"
    }
    None => ""
  }

  match agg {
    @ontology.AggOp::Count =>
      "UPDATE \{host_tbl} AS h SET \{dcol} = COALESCE((SELECT COUNT(*)::bigint FROM \{src_tbl} AS s WHERE \{join_sql}\{filter_sql}), 0) WHERE h.\"id\" = ANY($1::text[])"
    @ontology.AggOp::Sum(expr) => {
      let inner = compile_expr_sql(
        expr,
        table_alias="s",
        col_types~,
        subst_map=src_scalar_subst,
      )
      match host_col_ty {
        @ontology.ColumnValueType::Decimal(precision~, scale~) => {
          let s_in = infer_agg_accumulator_scale(
            host_entity, derived_col, agg, col_types,
          )
          let acc_sum = quote_pg_ident(acc_sum_col_name(derived_col))
          "WITH _rec AS (SELECT h.\"id\" AS _hid, COALESCE(_agg._s, 0::numeric(38, \{s_in})) AS _s FROM \{host_tbl} AS h LEFT JOIN LATERAL (SELECT COALESCE(SUM((\{inner})::numeric)::numeric(38, \{s_in}), 0::numeric(38, \{s_in})) AS _s FROM \{src_tbl} AS s WHERE \{join_sql}\{filter_sql}) AS _agg ON TRUE WHERE h.\"id\" = ANY($1::text[])) UPDATE \{host_tbl} AS h SET \{acc_sum} = _rec._s, \{dcol} = CAST(_rec._s AS NUMERIC(\{precision}, \{scale})) FROM _rec WHERE h.\"id\" = _rec._hid AND h.\"id\" = ANY($1::text[])"
        }
        _ =>
          "UPDATE \{host_tbl} AS h SET \{dcol} = COALESCE((SELECT COALESCE(SUM(\{inner}), 0)::bigint FROM \{src_tbl} AS s WHERE \{join_sql}\{filter_sql}), 0) WHERE h.\"id\" = ANY($1::text[])"
      }
    }
    @ontology.AggOp::WeightedSum(value~, weight~) => {
      let val_sql = compile_expr_sql(
        value,
        table_alias="s",
        col_types~,
        subst_map=src_scalar_subst,
      )
      let wt_sql = compile_expr_sql(
        weight,
        table_alias="s",
        col_types~,
        subst_map=src_scalar_subst,
      )
      let s_in = infer_agg_accumulator_scale(
        host_entity, derived_col, agg, col_types,
      )
      let acc_sum = quote_pg_ident(acc_sum_col_name(derived_col))
      let cast_ty = pg_column_type(host_col_ty)
      "WITH _rec AS (SELECT h.\"id\" AS _hid, COALESCE(_agg._s, 0::numeric(38, \{s_in})) AS _s FROM \{host_tbl} AS h LEFT JOIN LATERAL (SELECT COALESCE(SUM(((\{val_sql})::numeric * (\{wt_sql})::numeric))::numeric(38, \{s_in}), 0::numeric(38, \{s_in})) AS _s FROM \{src_tbl} AS s WHERE \{join_sql}\{filter_sql} AND (\{val_sql}) IS NOT NULL AND (\{wt_sql}) IS NOT NULL) AS _agg ON TRUE WHERE h.\"id\" = ANY($1::text[])) UPDATE \{host_tbl} AS h SET \{acc_sum} = _rec._s, \{dcol} = CAST(_rec._s AS \{cast_ty}) FROM _rec WHERE h.\"id\" = _rec._hid AND h.\"id\" = ANY($1::text[])"
    }
    @ontology.AggOp::Average(expr~, rounding~, out_precision~, out_scale~) => {
      let inner = compile_expr_sql(
        expr,
        table_alias="s",
        col_types~,
        subst_map=src_scalar_subst,
      )
      let s_in = infer_agg_accumulator_scale(
        host_entity, derived_col, agg, col_types,
      )
      let acc_sum = quote_pg_ident(acc_sum_col_name(derived_col))
      let acc_cnt = quote_pg_ident(acc_cnt_col_name(derived_col))
      let avg_expr = compile_decimal_round_div_sql(
        "_rec._s", "_rec._c", s_in, out_precision, out_scale, rounding,
      )
      "WITH _rec AS (SELECT h.\"id\" AS _hid, COALESCE(_agg._s, 0::numeric(38, \{s_in})) AS _s, COALESCE(_agg._c, 0::bigint) AS _c FROM \{host_tbl} AS h LEFT JOIN LATERAL (SELECT COALESCE(SUM((\{inner})::numeric)::numeric(38, \{s_in}), 0::numeric(38, \{s_in})) AS _s, COUNT(\{inner})::bigint AS _c FROM \{src_tbl} AS s WHERE \{join_sql}\{filter_sql}) AS _agg ON TRUE WHERE h.\"id\" = ANY($1::text[])) UPDATE \{host_tbl} AS h SET \{acc_sum} = _rec._s, \{acc_cnt} = _rec._c, \{dcol} = \{avg_expr} FROM _rec WHERE h.\"id\" = _rec._hid AND h.\"id\" = ANY($1::text[])"
    }
    @ontology.AggOp::Any(expr) => {
      let inner = compile_expr_sql(
        expr,
        table_alias="s",
        col_types~,
        subst_map=src_scalar_subst,
      )
      let acc_t = quote_pg_ident(acc_true_col_name(derived_col))
      "WITH _rec AS (SELECT h.\"id\" AS _hid, COALESCE(_agg._t, 0::bigint) AS _t FROM \{host_tbl} AS h LEFT JOIN LATERAL (SELECT COUNT(*)::bigint AS _t FROM \{src_tbl} AS s WHERE \{join_sql}\{filter_sql} AND ((\{inner}) IS TRUE)) AS _agg ON TRUE WHERE h.\"id\" = ANY($1::text[])) UPDATE \{host_tbl} AS h SET \{acc_t} = _rec._t, \{dcol} = (_rec._t > 0) FROM _rec WHERE h.\"id\" = _rec._hid AND h.\"id\" = ANY($1::text[])"
    }
    @ontology.AggOp::Every(expr) => {
      let inner = compile_expr_sql(
        expr,
        table_alias="s",
        col_types~,
        subst_map=src_scalar_subst,
      )
      let acc_f = quote_pg_ident(acc_false_col_name(derived_col))
      "WITH _rec AS (SELECT h.\"id\" AS _hid, COALESCE(_agg._f, 0::bigint) AS _f FROM \{host_tbl} AS h LEFT JOIN LATERAL (SELECT COUNT(*)::bigint AS _f FROM \{src_tbl} AS s WHERE \{join_sql}\{filter_sql} AND ((\{inner}) IS NOT TRUE)) AS _agg ON TRUE WHERE h.\"id\" = ANY($1::text[])) UPDATE \{host_tbl} AS h SET \{acc_f} = _rec._f, \{dcol} = (_rec._f = 0) FROM _rec WHERE h.\"id\" = _rec._hid AND h.\"id\" = ANY($1::text[])"
    }
  }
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
  compile_group_agg_recompute_sql(
    host_entity,
    derived_col,
    source_entity,
    ReadOnlyArray::from_array([
      @ontology.FkPair::new(child_fk_col, parent_ref_col~),
    ]),
    agg,
    filter,
    col_types,
    src_scalar_subst,
  )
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
  buf.write_string(
    " WHERE t.\"id\" = ANY($1::text[]) RETURNING t.\"id\" AS _row_id",
  )
  for i = 0; i < valid_cols.length(); i = i + 1 {
    buf.write_string(", OLD.")
    buf.write_string(quote_pg_ident(valid_cols[i]))
    buf.write_string("::text AS _old_\{i}")
  }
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
/// Generalized descriptor for any cross-table `GroupAggregate` (single- or multi-column natural key,
/// covering `Count`, `Sum`, `Average`, `WeightedSum`, `Any`, `Every`) on a shared host entity.
#derive(Eq, Debug)
pub(all) struct HostMultiKeyAggSpec {
  derived_col : String
  group_by_fks : ReadOnlyArray[@ontology.FkPair]
  agg : @ontology.AggOp
  filter : @ontology.Expr?
  host_col_type : @ontology.ColumnValueType
}

///|
fn build_old_watch_json_sql_for_old_alias(
  cols : ReadOnlyArray[String],
) -> String {
  if cols.length() == 0 {
    return "NULL::text"
  }
  let sb = StringBuilder()
  sb.write_string("json_build_object(")
  for i = 0; i < cols.length(); i = i + 1 {
    if i > 0 {
      sb.write_string(", ")
    }
    sb.write_string(quote_pg_literal(cols[i]))
    sb.write_string(", OLD.")
    sb.write_string(quote_pg_ident(cols[i]))
    sb.write_string("::text")
  }
  sb.write_string(")::text")
  sb.to_string()
}

///|
/// Compiles a merged cross-table `GroupAggregate` delta IVM CTE pair (`ivm_d_<idx>`, `ivm_u_<idx>`)
/// updating ALL affected `GroupAggregate` columns (`Count`, `Sum`, `Average`, `WeightedSum`,
/// `Any`, `Every`; single-FK or multi-column natural keys) on `host_entity` in ONE SINGLE
/// `UPDATE "<host>"` CTE (`DEF-C20-01`, `D-05.1`, `D-05.4`).
pub fn compile_merged_host_multi_ivm_delta_cte(
  cte_idx : Int32,
  is_birth : Bool,
  source_spec : @ontology.EntitySpec,
  host_entity : String,
  aggs : ReadOnlyArray[HostMultiKeyAggSpec],
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  plan_opt~ : @plan.CompiledPlan? = None,
  old_watch_cols~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  emit_old_watch_json~ : Bool = false,
  is_delete~ : Bool = false,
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
    if !is_birth {
      old_subst[cname] = "u._old_\{i}"
    }
    if !is_delete {
      new_subst[cname] = "u._new_\{i}"
    }
  }
  // Expand source entity `SameRowScalar` derived columns in topological order over old/new projections
  match plan_opt {
    Some(plan) => {
      let src_derived : Map[String, @ontology.DerivedDef] = Map([])
      for d in source_spec.derived() {
        src_derived[d.col()] = d.def()
      }
      for cr in plan.derived_graph().topo_order {
        if cr.entity != source_spec.name() {
          continue
        }
        match src_derived.get(cr.col) {
          Some(@ontology.DerivedDef::SameRowScalar(expr~)) =>
            match col_types.get(cr) {
              Some(@ontology.ColumnValueType::Decimal(precision~, scale~)) => {
                if !is_birth {
                  let oe = compile_expr_sql(
                    expr,
                    table_alias="u",
                    col_types~,
                    subst_map=old_subst,
                    target_div_scale=Some(scale),
                  )
                  old_subst[cr.col] = "CAST((\{oe}) AS NUMERIC(\{precision}, \{scale}))"
                }
                if !is_delete {
                  let ne = compile_expr_sql(
                    expr,
                    table_alias="u",
                    col_types~,
                    subst_map=new_subst,
                    target_div_scale=Some(scale),
                  )
                  new_subst[cr.col] = "CAST((\{ne}) AS NUMERIC(\{precision}, \{scale}))"
                }
              }
              _ => {
                if !is_birth {
                  let oe = compile_expr_sql(
                    expr,
                    table_alias="u",
                    col_types~,
                    subst_map=old_subst,
                  )
                  old_subst[cr.col] = "(\{oe})"
                }
                if !is_delete {
                  let ne = compile_expr_sql(
                    expr,
                    table_alias="u",
                    col_types~,
                    subst_map=new_subst,
                  )
                  new_subst[cr.col] = "(\{ne})"
                }
              }
            }
          _ => ()
        }
      }
    }
    None => ()
  }

  // Check if all aggregates share the exact same single `parent_ref_col` (and single FK)
  let mut all_same_single_pref = aggs[0].group_by_fks.length() == 1
  let first_pref = if all_same_single_pref {
    aggs[0].group_by_fks[0].parent_ref_col
  } else {
    ""
  }
  if all_same_single_pref {
    for j = 1; j < n; j = j + 1 {
      if aggs[j].group_by_fks.length() != 1 ||
        aggs[j].group_by_fks[0].parent_ref_col != first_pref {
        all_same_single_pref = false
        break
      }
    }
  }

  let src_cte = if is_birth { "ins" } else if is_delete { "del" } else { "upd" }
  let host_tbl = quote_pg_ident(host_entity)
  let union_parts : Array[String] = []
  let casts : Array[String] = []
  let has_cnt_slot : Array[Bool] = []
  for j = 0; j < n; j = j + 1 {
    match aggs[j].agg {
      @ontology.AggOp::Count
      | @ontology.AggOp::Any(_)
      | @ontology.AggOp::Every(_) => {
        casts.push("bigint")
        has_cnt_slot.push(false)
      }
      @ontology.AggOp::Sum(_) =>
        match aggs[j].host_col_type {
          @ontology.ColumnValueType::Decimal(..) => {
            casts.push("numeric")
            has_cnt_slot.push(false)
          }
          _ => {
            casts.push("bigint")
            has_cnt_slot.push(false)
          }
        }
      @ontology.AggOp::WeightedSum(..) => {
        casts.push("numeric")
        has_cnt_slot.push(false)
      }
      @ontology.AggOp::Average(..) => {
        casts.push("numeric")
        has_cnt_slot.push(true)
      }
    }
  }

  for j = 0; j < n; j = j + 1 {
    let ag = aggs[j]
    let fk_idxs : Array[Int32] = []
    for fk in ag.group_by_fks {
      match col_idx_map.get(fk.child_fk_col) {
        Some(i) => fk_idxs.push(i)
        None => return None
      }
    }
    if fk_idxs.length() == 0 {
      return None
    }

    fn build_branch_sql(is_old : Bool) -> String {
      let subst = if is_old { old_subst } else { new_subst }
      let sign_neg = is_old
      let (val_sql, extra_cond_sql) = match ag.agg {
        @ontology.AggOp::Count =>
          (if sign_neg { "(-1)::bigint" } else { "1::bigint" }, "")
        @ontology.AggOp::Sum(expr) => {
          let e = compile_expr_sql(
            expr,
            table_alias="u",
            col_types~,
            subst_map=subst,
          )
          let vs = if sign_neg { "(-(\{e}))" } else { e }
          (vs, " AND (\{e}) IS NOT NULL")
        }
        @ontology.AggOp::WeightedSum(value~, weight~) => {
          let ve = compile_expr_sql(
            value,
            table_alias="u",
            col_types~,
            subst_map=subst,
          )
          let we = compile_expr_sql(
            weight,
            table_alias="u",
            col_types~,
            subst_map=subst,
          )
          let prod = "((\{ve})::numeric * (\{we})::numeric)"
          let vs = if sign_neg { "(-(\{prod}))" } else { prod }
          (vs, " AND (\{ve}) IS NOT NULL AND (\{we}) IS NOT NULL")
        }
        @ontology.AggOp::Average(expr~, ..) => {
          let e = compile_expr_sql(
            expr,
            table_alias="u",
            col_types~,
            subst_map=subst,
          )
          let vs = if sign_neg {
            "(-(\{e})::numeric)"
          } else {
            "(\{e})::numeric"
          }
          (vs, " AND (\{e}) IS NOT NULL")
        }
        @ontology.AggOp::Any(expr) => {
          let e = compile_expr_sql(
            expr,
            table_alias="u",
            col_types~,
            subst_map=subst,
          )
          (
            if sign_neg {
              "(-1)::bigint"
            } else {
              "1::bigint"
            },
            " AND ((\{e}) IS TRUE)",
          )
        }
        @ontology.AggOp::Every(expr) => {
          let e = compile_expr_sql(
            expr,
            table_alias="u",
            col_types~,
            subst_map=subst,
          )
          (
            if sign_neg {
              "(-1)::bigint"
            } else {
              "1::bigint"
            },
            " AND ((\{e}) IS NOT TRUE)",
          )
        }
      }
      let cnt_val_sql = if sign_neg { "(-1)::bigint" } else { "1::bigint" }
      let flt_sql = match ag.filter {
        Some(f) => {
          let fs = compile_expr_sql(
            f,
            table_alias="u",
            col_types~,
            subst_map=subst,
          )
          " AND ((\{fs}) IS TRUE)"
        }
        None => ""
      }

      let fk_nn = StringBuilder()
      for fi = 0; fi < fk_idxs.length(); fi = fi + 1 {
        if fi > 0 {
          fk_nn.write_string(" AND ")
        }
        let fe = if is_old {
          "u._old_\{fk_idxs[fi]}"
        } else {
          "u._new_\{fk_idxs[fi]}"
        }
        fk_nn.write_string("\{fe} IS NOT NULL")
      }

      let (key_expr, from_clause) = if all_same_single_pref {
        let fe = if is_old {
          "u._old_\{fk_idxs[0]}"
        } else {
          "u._new_\{fk_idxs[0]}"
        }
        (fe, "FROM \{src_cte} AS u")
      } else {
        let on_buf = StringBuilder()
        for fi = 0; fi < fk_idxs.length(); fi = fi + 1 {
          if fi > 0 {
            on_buf.write_string(" AND ")
          }
          let fe = if is_old {
            "u._old_\{fk_idxs[fi]}"
          } else {
            "u._new_\{fk_idxs[fi]}"
          }
          let pref_q = quote_pg_ident(ag.group_by_fks[fi].parent_ref_col)
          on_buf.write_string("_h.\{pref_q} = \{fe}")
        }
        (
          "_h.\"id\"::text",
          "FROM \{src_cte} AS u JOIN \{host_tbl} AS _h ON \{on_buf.to_string()}",
        )
      }

      let sb = StringBuilder()
      sb.write_string("SELECT \{key_expr} AS ref_k")
      for k_i = 0; k_i < n; k_i = k_i + 1 {
        if k_i == j {
          sb.write_string(", (\{val_sql})::\{casts[k_i]} AS d\{k_i}")
          if has_cnt_slot[k_i] {
            sb.write_string(", \{cnt_val_sql} AS c\{k_i}")
          }
        } else {
          sb.write_string(", 0::\{casts[k_i]} AS d\{k_i}")
          if has_cnt_slot[k_i] {
            sb.write_string(", 0::bigint AS c\{k_i}")
          }
        }
      }
      sb.write_string(
        " \{from_clause} WHERE \{fk_nn.to_string()}\{flt_sql}\{extra_cond_sql}",
      )
      sb.to_string()
    }

    if !is_birth {
      union_parts.push(build_branch_sql(true))
    }
    if !is_delete {
      union_parts.push(build_branch_sql(false))
    }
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
    let ag = aggs[j]
    let dcol = quote_pg_ident(ag.derived_col)
    sel_buf.write_string(
      ", COALESCE(SUM(_raw.d\{j}), 0)::\{casts[j]} AS td\{j}",
    )
    if has_cnt_slot[j] {
      sel_buf.write_string(", COALESCE(SUM(_raw.c\{j}), 0)::bigint AS tc\{j}")
    }
    if j > 0 {
      having_buf.write_string(" OR ")
      set_buf.write_string(", ")
    }
    having_buf.write_string("COALESCE(SUM(_raw.d\{j}), 0) <> 0")
    if has_cnt_slot[j] {
      having_buf.write_string(" OR COALESCE(SUM(_raw.c\{j}), 0) <> 0")
    }
    match ag.agg {
      @ontology.AggOp::Count =>
        set_buf.write_string("\{dcol} = COALESCE(h.\{dcol}, 0) + _d.td\{j}")
      @ontology.AggOp::Sum(_) =>
        match ag.host_col_type {
          @ontology.ColumnValueType::Decimal(precision~, scale~) => {
            let acc_sum = quote_pg_ident(acc_sum_col_name(ag.derived_col))
            set_buf.write_string(
              "\{acc_sum} = h.\{acc_sum} + _d.td\{j}, \{dcol} = CAST((h.\{acc_sum} + _d.td\{j}) AS NUMERIC(\{precision}, \{scale}))",
            )
          }
          _ =>
            set_buf.write_string("\{dcol} = COALESCE(h.\{dcol}, 0) + _d.td\{j}")
        }
      @ontology.AggOp::WeightedSum(..) => {
        let acc_sum = quote_pg_ident(acc_sum_col_name(ag.derived_col))
        let cast_ty = pg_column_type(ag.host_col_type)
        set_buf.write_string(
          "\{acc_sum} = h.\{acc_sum} + _d.td\{j}, \{dcol} = CAST((h.\{acc_sum} + _d.td\{j}) AS \{cast_ty})",
        )
      }
      @ontology.AggOp::Average(rounding~, out_precision~, out_scale~, ..) => {
        let acc_sum = quote_pg_ident(acc_sum_col_name(ag.derived_col))
        let acc_cnt = quote_pg_ident(acc_cnt_col_name(ag.derived_col))
        let s_in = infer_agg_accumulator_scale(
          host_entity,
          ag.derived_col,
          ag.agg,
          col_types,
        )
        let avg_expr = compile_decimal_round_div_sql(
          "h.\{acc_sum} + _d.td\{j}",
          "h.\{acc_cnt} + _d.tc\{j}",
          s_in,
          out_precision,
          out_scale,
          rounding,
        )
        set_buf.write_string(
          "\{acc_sum} = h.\{acc_sum} + _d.td\{j}, \{acc_cnt} = h.\{acc_cnt} + _d.tc\{j}, \{dcol} = \{avg_expr}",
        )
      }
      @ontology.AggOp::Any(_) => {
        let acc_t = quote_pg_ident(acc_true_col_name(ag.derived_col))
        set_buf.write_string(
          "\{acc_t} = h.\{acc_t} + _d.td\{j}, \{dcol} = ((h.\{acc_t} + _d.td\{j}) > 0)",
        )
      }
      @ontology.AggOp::Every(_) => {
        let acc_f = quote_pg_ident(acc_false_col_name(ag.derived_col))
        set_buf.write_string(
          "\{acc_f} = h.\{acc_f} + _d.td\{j}, \{dcol} = ((h.\{acc_f} + _d.td\{j}) = 0)",
        )
      }
    }
  }

  let join_col = if all_same_single_pref {
    quote_pg_ident(first_pref)
  } else {
    "\"id\""
  }
  let old_json_ret = if emit_old_watch_json {
    if old_watch_cols.length() > 0 {
      ", CASE WHEN OLD.\"id\" IS NULL THEN NULL::text ELSE \{build_old_watch_json_sql_for_old_alias(old_watch_cols)} END AS _old_watch_json"
    } else {
      ", NULL::text AS _old_watch_json"
    }
  } else {
    ""
  }
  Some(
    "ivm_d_\{cte_idx} AS (SELECT _raw.ref_k\{sel_buf.to_string()} FROM (\{union_buf.to_string()}) AS _raw GROUP BY _raw.ref_k HAVING \{having_buf.to_string()}), ivm_u_\{cte_idx} AS (UPDATE \{host_tbl} AS h SET \"_version\" = h.\"_version\" + 1, \{set_buf.to_string()} FROM ivm_d_\{cte_idx} AS _d WHERE h.\{join_col} = _d.ref_k AND h.\{join_col} = ANY(ARRAY(SELECT _ak.ref_k FROM ivm_d_\{cte_idx} AS _ak)) RETURNING h.\"id\" AS _row_id, h.\"_version\" AS _new_ver\{old_json_ret})",
  )
}

///|
/// Compiles a merged cross-table single-FK `Count`/`Sum` delta IVM CTE pair (`ivm_d_<idx>`, `ivm_u_<idx>`)
/// that updates ALL affected `GroupAggregate` columns on `host_entity` in ONE SINGLE `UPDATE "<host>"` CTE,
/// preventing PostgreSQL 18 sibling same-table `UPDATE` CTE silent column drops (`DEF-C20-01`).
pub fn compile_merged_host_ivm_delta_cte(
  cte_idx : Int32,
  is_birth : Bool,
  source_spec : @ontology.EntitySpec,
  host_entity : String,
  aggs : ReadOnlyArray[HostGroupAggSpec],
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
) -> String? {
  let multi : Array[HostMultiKeyAggSpec] = []
  for ag in aggs {
    let hty = match
      col_types.get(@ontology.ColRef::new(host_entity, ag.derived_col)) {
      Some(t) => t
      None =>
        if ag.is_decimal {
          @ontology.ColumnValueType::Decimal(precision=18, scale=2)
        } else {
          @ontology.ColumnValueType::Int64
        }
    }
    multi.push({
      derived_col: ag.derived_col,
      group_by_fks: ReadOnlyArray::from_array([
        @ontology.FkPair::new(ag.child_fk_col, parent_ref_col=ag.parent_ref_col),
      ]),
      agg: ag.agg,
      filter: ag.filter,
      host_col_type: hty,
    })
  }
  compile_merged_host_multi_ivm_delta_cte(
    cte_idx,
    is_birth,
    source_spec,
    host_entity,
    ReadOnlyArray::from_array(multi),
    col_types,
  )
}

///|
/// Compiles multi-host `Latest / Earliest` indexed `CROSS JOIN LATERAL (... ORDER BY ... LIMIT 1)`
/// refresh SQL (D-05.2): locks ALL affected hosts in ascending order by `<parent_ref_col>`,
/// increments `"_version"`, refreshes `<derived_col>` via synthesized composite index `LIMIT 1`,
/// and returns `h."id" AS _row_id, h."_version" AS _new_ver` (`DEF-C23-01`).
/// Bound params: `$1..$K` = host key arrays matching `group_by_fks`.
pub fn compile_extremum_refresh_op(
  host_entity : String,
  derived_col : String,
  source_entity : String,
  group_by_fks : ReadOnlyArray[@ontology.FkPair],
  kind : @ontology.ExtremumKind,
  order_col : String,
  value_col : String,
  filter : @ontology.Expr?,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  src_scalar_subst : Map[String, String],
) -> SqlPlanOp {
  let k = group_by_fks.length()
  let host_tbl = quote_pg_ident(host_entity)
  let src_tbl = quote_pg_ident(source_entity)
  let dcol = quote_pg_ident(derived_col)

  let sel_keys = StringBuilder()
  let unnest_args = StringBuilder()
  let unnest_cols = StringBuilder()
  let grp_cols = StringBuilder()
  let ord_cols = StringBuilder()
  let lat_sel = StringBuilder()
  let lat_sel_seen : Map[String, Bool] = Map([("id", true)])
  let lat_where = StringBuilder()
  let lh_sel = StringBuilder()
  let src_where = StringBuilder()

  for i = 0; i < k; i = i + 1 {
    let fk = group_by_fks[i]
    let (_, arr_ty, is_txt) = col_pg_types(
      host_entity,
      fk.parent_ref_col,
      col_types,
    )
    let pref_q = quote_pg_ident(fk.parent_ref_col)
    let cfk_q = quote_pg_ident(fk.child_fk_col)
    let col_coll = if is_txt { " COLLATE \"C\"" } else { "" }
    let slot = i + 1
    if i > 0 {
      sel_keys.write_string(", ")
      unnest_args.write_string(", ")
      unnest_cols.write_string(", ")
      grp_cols.write_string(", ")
      ord_cols.write_string(", ")
      lat_where.write_string(" AND ")
      src_where.write_string(" AND ")
    }
    sel_keys.write_string("u.k\{i}\{col_coll} AS k\{i}")
    unnest_args.write_string("$\{slot}::\{arr_ty}")
    unnest_cols.write_string("k\{i}")
    grp_cols.write_string("u.k\{i}\{col_coll}")
    ord_cols.write_string("u.k\{i}\{col_coll} ASC")
    if !lat_sel_seen.contains(fk.parent_ref_col) {
      lat_sel_seen[fk.parent_ref_col] = true
      lat_sel.write_string(", \{pref_q}")
    }
    lat_where.write_string("\{pref_q} = keys.k\{i}")
    lh_sel.write_string(", h.\{pref_q} AS _k\{i}")
    src_where.write_string("s.\{cfk_q} = lh._k\{i}")
  }

  let filter_sql = match filter {
    Some(f) => {
      let fs = compile_expr_sql(
        f,
        table_alias="s",
        col_types~,
        subst_map=src_scalar_subst,
      )
      " AND ((\{fs}) IS TRUE)"
    }
    None => ""
  }
  let ord_col_sql = match src_scalar_subst.get(order_col) {
    Some(expanded) => expanded
    None => {
      let oc_q = quote_pg_ident(order_col)
      if col_is_pg_text(source_entity, order_col, col_types) {
        "s.\{oc_q} COLLATE \"C\""
      } else {
        "s.\{oc_q}"
      }
    }
  }
  let val_col_sql = match src_scalar_subst.get(value_col) {
    Some(expanded) => expanded
    None => "s.\{quote_pg_ident(value_col)}"
  }
  let dir_sql = match kind {
    @ontology.ExtremumKind::Latest => "DESC NULLS LAST"
    @ontology.ExtremumKind::Earliest => "ASC NULLS FIRST"
  }

  let sql = "WITH locked_hosts AS (SELECT h.\"id\" AS _hid\{lh_sel.to_string()} FROM (SELECT \{sel_keys.to_string()} FROM UNNEST(\{unnest_args.to_string()}) AS u(\{unnest_cols.to_string()}) GROUP BY \{grp_cols.to_string()} ORDER BY \{ord_cols.to_string()}) AS keys CROSS JOIN LATERAL (SELECT \"id\"\{lat_sel.to_string()} FROM \{host_tbl} WHERE \{lat_where.to_string()} ORDER BY \"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE) AS h), recomputed AS (SELECT lh._hid, top_row._val FROM locked_hosts AS lh LEFT JOIN LATERAL (SELECT \{val_col_sql} AS _val FROM \{src_tbl} AS s WHERE \{src_where.to_string()}\{filter_sql} ORDER BY \{ord_col_sql} \{dir_sql}, s.\"id\" COLLATE \"C\" ASC LIMIT 1) AS top_row ON TRUE) UPDATE \{host_tbl} AS h SET \"_version\" = h.\"_version\" + 1, \{dcol} = rec._val FROM recomputed AS rec WHERE h.\"id\" = rec._hid AND h.\"id\" = ANY(ARRAY(SELECT _hid FROM locked_hosts)) RETURNING h.\"id\" AS _row_id, h.\"_version\" AS _new_ver, OLD.\{dcol}::text AS _old_val"
  SqlPlanOp::IvmExtremumRefresh(
    host_entity~,
    derived_col~,
    source_entity~,
    kind~,
    sql~,
  )
}

///|
/// Compiles indexed `LIMIT 1` `Extremum` recompute SQL for newly born host rows
/// or initial seeding (`WHERE h."id" = ANY($1::text[])`, without extra `_version` bump).
pub fn compile_extremum_recompute_sql(
  host_entity : String,
  derived_col : String,
  source_entity : String,
  group_by_fks : ReadOnlyArray[@ontology.FkPair],
  kind : @ontology.ExtremumKind,
  order_col : String,
  value_col : String,
  filter : @ontology.Expr?,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  src_scalar_subst : Map[String, String],
) -> String {
  let host_tbl = quote_pg_ident(host_entity)
  let src_tbl = quote_pg_ident(source_entity)
  let dcol = quote_pg_ident(derived_col)
  let src_where = StringBuilder()
  for i = 0; i < group_by_fks.length(); i = i + 1 {
    if i > 0 {
      src_where.write_string(" AND ")
    }
    let cfk_q = quote_pg_ident(group_by_fks[i].child_fk_col)
    let pref_q = quote_pg_ident(group_by_fks[i].parent_ref_col)
    src_where.write_string("s.\{cfk_q} = h.\{pref_q}")
  }
  let filter_sql = match filter {
    Some(f) => {
      let fs = compile_expr_sql(
        f,
        table_alias="s",
        col_types~,
        subst_map=src_scalar_subst,
      )
      " AND ((\{fs}) IS TRUE)"
    }
    None => ""
  }
  let ord_col_sql = match src_scalar_subst.get(order_col) {
    Some(expanded) => expanded
    None => {
      let oc_q = quote_pg_ident(order_col)
      if col_is_pg_text(source_entity, order_col, col_types) {
        "s.\{oc_q} COLLATE \"C\""
      } else {
        "s.\{oc_q}"
      }
    }
  }
  let val_col_sql = match src_scalar_subst.get(value_col) {
    Some(expanded) => expanded
    None => "s.\{quote_pg_ident(value_col)}"
  }
  let dir_sql = match kind {
    @ontology.ExtremumKind::Latest => "DESC NULLS LAST"
    @ontology.ExtremumKind::Earliest => "ASC NULLS FIRST"
  }
  "WITH _rec AS (SELECT h.\"id\" AS _hid, top_row._val FROM \{host_tbl} AS h LEFT JOIN LATERAL (SELECT \{val_col_sql} AS _val FROM \{src_tbl} AS s WHERE \{src_where.to_string()}\{filter_sql} ORDER BY \{ord_col_sql} \{dir_sql}, s.\"id\" COLLATE \"C\" ASC LIMIT 1) AS top_row ON TRUE WHERE h.\"id\" = ANY($1::text[])) UPDATE \{host_tbl} AS h SET \{dcol} = _rec._val FROM _rec WHERE h.\"id\" = _rec._hid AND h.\"id\" = ANY($1::text[])"
}

///|
/// Compiles a CTE `ext_k_<idx>` extracting all distinct OLD and NEW non-null `group_by_fks`
/// key tuples (serialized via injective escaped-tuple text) from `upd` inside `SetUpdateWithChange`.
pub fn compile_extremum_key_extract_cte(
  cte_idx : Int32,
  source_spec : @ontology.EntitySpec,
  group_by_fks : ReadOnlyArray[@ontology.FkPair],
  is_delete~ : Bool = false,
) -> String? {
  let src_cols = non_derived_columns(source_spec)
  let col_idx_map : Map[String, Int32] = Map([])
  for i = 0; i < src_cols.length(); i = i + 1 {
    col_idx_map[src_cols[i].name] = i
  }
  let old_exprs : Array[String] = []
  let new_exprs : Array[String] = []
  let old_nn = StringBuilder()
  let new_nn = StringBuilder()
  for i = 0; i < group_by_fks.length(); i = i + 1 {
    let idx = match col_idx_map.get(group_by_fks[i].child_fk_col) {
      Some(v) => v
      None => return None
    }
    let oe = "u._old_\{idx}"
    let ne = "u._new_\{idx}"
    old_exprs.push(oe)
    new_exprs.push(ne)
    if i > 0 {
      old_nn.write_string(" AND ")
      new_nn.write_string(" AND ")
    }
    old_nn.write_string("\{oe} IS NOT NULL")
    new_nn.write_string("\{ne} IS NOT NULL")
  }
  let old_tup = pg_escaped_tuple_expr(old_exprs)
  if is_delete {
    return Some(
      "ext_k_\{cte_idx} AS (SELECT DISTINCT \{old_tup} AS _row_id FROM del AS u WHERE \{old_nn.to_string()})",
    )
  }
  let new_tup = pg_escaped_tuple_expr(new_exprs)
  Some(
    "ext_k_\{cte_idx} AS (SELECT DISTINCT _ek AS _row_id FROM (SELECT \{old_tup} AS _ek FROM upd AS u WHERE \{old_nn.to_string()} UNION ALL SELECT \{new_tup} AS _ek FROM upd AS u WHERE \{new_nn.to_string()}) AS _eks)",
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
/// Compiles target write version-bump anchor SQL for `Lookup` host birth / pointer switch (D-05.3):
/// locks all referenced target rows matching `t."<parent_ref_col>" = ANY(ARRAY(SELECT _ref FROM ptr_vals))`
/// ordered by `t."id" COLLATE "C" ASC FOR NO KEY UPDATE OF t`, increments `t."_version"`, and returns
/// `(t."id" AS _row_id, t."_version" AS _new_ver)` (immune to decoy PKs & non-`Text` keys;
/// skips `NULL` pointers; guaranteed `0 Seq Scan`).
/// Bound param: `$1` = `host_ids` (`text[]`).
pub fn compile_lookup_target_anchor_op(
  host_entity : String,
  child_fk_col : String,
  target_entity : String,
  parent_ref_col : String,
) -> SqlPlanOp {
  let host_tbl = quote_pg_ident(host_entity)
  let tgt_tbl = quote_pg_ident(target_entity)
  let cfk = quote_pg_ident(child_fk_col)
  let pref = quote_pg_ident(parent_ref_col)
  let sql = "WITH ptr_vals AS (SELECT DISTINCT h.\{cfk} AS _ref FROM \{host_tbl} AS h WHERE h.\"id\" = ANY($1::text[]) AND h.\{cfk} IS NOT NULL), locked_t AS (SELECT t.\"id\" FROM \{tgt_tbl} AS t WHERE t.\{pref} = ANY(ARRAY(SELECT _ref FROM ptr_vals)) ORDER BY t.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE OF t) UPDATE \{tgt_tbl} AS t SET \"_version\" = t.\"_version\" + 1 FROM locked_t WHERE t.\"id\" = locked_t.\"id\" AND t.\"id\" = ANY(ARRAY(SELECT \"id\" FROM locked_t)) RETURNING t.\"id\" AS _row_id, t.\"_version\" AS _new_ver"
  SqlPlanOp::IvmLookupTargetAnchor(
    host_entity~,
    child_fk_col~,
    target_entity~,
    parent_ref_col~,
    sql~,
  )
}

///|
/// Compiles ordered-lock `Lookup` refresh SQL updating materialized target attributes
/// on affected host rows `h."id" = ANY($1::text[])` using `LEFT JOIN LATERAL (... LIMIT 1)`
/// for guaranteed index scans (`0 Seq Scan`, D-05.3).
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
  let sql = "WITH h_rows AS (SELECT h.\"id\" AS host_id, h.\{cfk} AS _ref FROM \{host_tbl} AS h WHERE h.\"id\" = ANY($1::text[]) ORDER BY h.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE OF h), locked AS (SELECT hr.host_id, t_match.new_val FROM h_rows AS hr LEFT JOIN LATERAL (SELECT t.\{tcol} AS new_val FROM \{tgt_tbl} AS t WHERE t.\{pref} = hr._ref LIMIT 1) AS t_match ON TRUE) UPDATE \{host_tbl} AS host SET \{dcol} = locked.new_val FROM locked WHERE host.\"id\" = locked.host_id AND host.\"id\" = ANY(ARRAY(SELECT host_id FROM locked))"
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
/// Compiles independent post-write reverse `Lookup` refresh op when target rows are born
/// (including deferred-FK target-born-after-host backfill) or updated: locks matching hosts
/// in `h."id" COLLATE "C" ASC FOR NO KEY UPDATE OF h` order, increments `host."_version"`,
/// updates `<derived_col>`, and returns `(host."id" AS _row_id, host."_version" AS _new_ver)` (D-05.1/3).
/// Bound param: `$1` = `target_ids` (`text[]`).
pub fn compile_lookup_reverse_refresh_op(
  host_entity : String,
  derived_col : String,
  target_entity : String,
  child_fk_col : String,
  parent_ref_col : String,
  target_col : String,
) -> SqlPlanOp {
  let sql = compile_lookup_reverse_refresh_sql(
    host_entity, derived_col, target_entity, child_fk_col, parent_ref_col, target_col,
  )
  SqlPlanOp::IvmLookupReverseRefresh(
    host_entity~,
    derived_col~,
    target_entity~,
    child_fk_col~,
    parent_ref_col~,
    sql~,
  )
}

///|
/// Compiles reverse `Lookup` refresh SQL when target rows change or are born after host:
/// locks matching hosts ordered by `h."id" COLLATE "C" ASC FOR NO KEY UPDATE OF h`,
/// bumps `host."_version"`, refreshes `derived_col`, and returns `(_row_id, _new_ver)` (`0 Seq Scan`).
/// Bound param: `$1` = `target_ids` (`text[]`).
pub fn compile_lookup_reverse_refresh_sql(
  host_entity : String,
  derived_col : String,
  target_entity : String,
  child_fk_col : String,
  parent_ref_col : String,
  target_col : String,
) -> String {
  compile_lookup_multi_reverse_refresh_sql(
    host_entity,
    child_fk_col,
    target_entity,
    parent_ref_col,
    ReadOnlyArray::from_array([(derived_col, target_col)]),
  )
}

///|
/// Compiles multi-column direct host `Lookup` refresh SQL for all `(derived_col, target_col)` pairs
/// sharing `(host_entity, child_fk_col, target_entity, parent_ref_col)` in ONE atomic `UPDATE` (`0 Seq Scan`).
/// Bound param: `$1` = `host_ids` (`text[]`).
pub fn compile_lookup_multi_refresh_sql(
  host_entity : String,
  child_fk_col : String,
  target_entity : String,
  parent_ref_col : String,
  col_pairs : ReadOnlyArray[(String, String)],
) -> String {
  let host_tbl = quote_pg_ident(host_entity)
  let tgt_tbl = quote_pg_ident(target_entity)
  let cfk = quote_pg_ident(child_fk_col)
  let pref = quote_pg_ident(parent_ref_col)
  let lat_sel = StringBuilder()
  let lkd_sel = StringBuilder()
  let set_buf = StringBuilder()
  for i = 0; i < col_pairs.length(); i = i + 1 {
    let (dcol_name, tcol_name) = col_pairs[i]
    let dcol = quote_pg_ident(dcol_name)
    let tcol = quote_pg_ident(tcol_name)
    if i > 0 {
      lat_sel.write_string(", ")
      lkd_sel.write_string(", ")
      set_buf.write_string(", ")
    }
    lat_sel.write_string("t.\{tcol} AS new_val_\{i}")
    lkd_sel.write_string("t_match.new_val_\{i}")
    set_buf.write_string("\{dcol} = locked.new_val_\{i}")
  }
  let ret_old_buf = StringBuilder()
  for i = 0; i < col_pairs.length(); i = i + 1 {
    let (dcol_name, _) = col_pairs[i]
    ret_old_buf.write_string(", OLD.")
    ret_old_buf.write_string(quote_pg_ident(dcol_name))
    ret_old_buf.write_string("::text AS _old_\{i}")
  }
  "WITH h_rows AS (SELECT h.\"id\" AS host_id, h.\{cfk} AS _ref FROM \{host_tbl} AS h WHERE h.\"id\" = ANY($1::text[]) ORDER BY h.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE OF h), locked AS (SELECT hr.host_id, \{lkd_sel.to_string()} FROM h_rows AS hr LEFT JOIN LATERAL (SELECT \{lat_sel.to_string()} FROM \{tgt_tbl} AS t WHERE t.\{pref} = hr._ref LIMIT 1) AS t_match ON TRUE) UPDATE \{host_tbl} AS host SET \{set_buf.to_string()} FROM locked WHERE host.\"id\" = locked.host_id AND host.\"id\" = ANY(ARRAY(SELECT host_id FROM locked)) RETURNING host.\"id\" AS _row_id\{ret_old_buf.to_string()}"
}

///|
/// Compiles multi-column reverse `Lookup` refresh SQL for all `(derived_col, target_col)` pairs
/// sharing `(host_entity, child_fk_col, target_entity, parent_ref_col)` in ONE atomic `UPDATE`
/// with exactly ONE `host."_version"` increment (`0 Seq Scan`).
/// Bound param: `$1` = `target_ids` (`text[]`).
pub fn compile_lookup_multi_reverse_refresh_sql(
  host_entity : String,
  child_fk_col : String,
  target_entity : String,
  parent_ref_col : String,
  col_pairs : ReadOnlyArray[(String, String)],
) -> String {
  let host_tbl = quote_pg_ident(host_entity)
  let tgt_tbl = quote_pg_ident(target_entity)
  let cfk = quote_pg_ident(child_fk_col)
  let pref = quote_pg_ident(parent_ref_col)
  let t_sel = StringBuilder()
  let lkd_sel = StringBuilder()
  let set_buf = StringBuilder()
  for i = 0; i < col_pairs.length(); i = i + 1 {
    let (dcol_name, tcol_name) = col_pairs[i]
    let dcol = quote_pg_ident(dcol_name)
    let tcol = quote_pg_ident(tcol_name)
    if i > 0 {
      t_sel.write_string(", ")
      lkd_sel.write_string(", ")
      set_buf.write_string(", ")
    }
    t_sel.write_string("t.\{tcol} AS _val_\{i}")
    lkd_sel.write_string("tr._val_\{i} AS new_val_\{i}")
    set_buf.write_string("\{dcol} = locked.new_val_\{i}")
  }
  let ret_old_buf = StringBuilder()
  for i = 0; i < col_pairs.length(); i = i + 1 {
    let (dcol_name, _) = col_pairs[i]
    ret_old_buf.write_string(", OLD.")
    ret_old_buf.write_string(quote_pg_ident(dcol_name))
    ret_old_buf.write_string("::text AS _old_\{i}")
  }
  "WITH t_rows AS (SELECT t.\{pref} AS _ref, \{t_sel.to_string()} FROM \{tgt_tbl} AS t WHERE t.\"id\" = ANY($1::text[])), locked AS (SELECT h.\"id\" AS host_id, \{lkd_sel.to_string()} FROM t_rows AS tr JOIN \{host_tbl} AS h ON h.\{cfk} = tr._ref WHERE h.\{cfk} = ANY(ARRAY(SELECT _ref FROM t_rows)) ORDER BY h.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE OF h) UPDATE \{host_tbl} AS host SET \"_version\" = host.\"_version\" + 1, \{set_buf.to_string()} FROM locked WHERE host.\"id\" = locked.host_id AND host.\"id\" = ANY(ARRAY(SELECT host_id FROM locked)) RETURNING host.\"id\" AS _row_id, host.\"_version\" AS _new_ver\{ret_old_buf.to_string()}"
}

///|
/// Compiles multi-column reverse `Lookup` nullification SQL when `KeyedProjection` target rows
/// are physically deleted (net Z-Set multiplicity <= 0): locks matching hosts in
/// `h."id" COLLATE "C" ASC FOR NO KEY UPDATE OF h` order, increments `host."_version"` ONCE,
/// sets all materialized `derived_cols` to `NULL`, and returns `(_row_id, _new_ver)` (`0 Seq Scan`).
/// Bound param: `$1` = typed array of deleted `parent_ref_col` values (`<pref_arr_ty>`).
pub fn compile_lookup_multi_reverse_nullify_sql(
  host_entity : String,
  child_fk_col : String,
  target_entity : String,
  parent_ref_col : String,
  derived_cols : ReadOnlyArray[String],
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
) -> String {
  let host_tbl = quote_pg_ident(host_entity)
  let cfk = quote_pg_ident(child_fk_col)
  let (_, pref_arr_ty, _) = col_pg_types(
    target_entity, parent_ref_col, col_types,
  )
  let set_buf = StringBuilder()
  for i = 0; i < derived_cols.length(); i = i + 1 {
    if i > 0 {
      set_buf.write_string(", ")
    }
    let dcol = quote_pg_ident(derived_cols[i])
    set_buf.write_string("\{dcol} = NULL")
  }
  let ret_old_buf = StringBuilder()
  for i = 0; i < derived_cols.length(); i = i + 1 {
    ret_old_buf.write_string(", OLD.")
    ret_old_buf.write_string(quote_pg_ident(derived_cols[i]))
    ret_old_buf.write_string("::text AS _old_\{i}")
  }
  "WITH del_refs AS (SELECT DISTINCT u._ref FROM UNNEST($1::\{pref_arr_ty}) AS u(_ref)), locked AS (SELECT h.\"id\" AS host_id FROM \{host_tbl} AS h WHERE h.\{cfk} = ANY(ARRAY(SELECT _ref FROM del_refs)) ORDER BY h.\"id\" COLLATE \"C\" ASC FOR NO KEY UPDATE OF h) UPDATE \{host_tbl} AS host SET \"_version\" = host.\"_version\" + 1, \{set_buf.to_string()} FROM locked WHERE host.\"id\" = locked.host_id AND host.\"id\" = ANY(ARRAY(SELECT host_id FROM locked)) RETURNING host.\"id\" AS _row_id, host.\"_version\" AS _new_ver\{ret_old_buf.to_string()}"
}

///|
/// Returns all `KeyedProjection` derived column descriptors on `host_spec` along with its
/// aligned natural key columns.
pub fn kp_entity_columns(
  host_spec : @ontology.EntitySpec,
) -> (
  ReadOnlyArray[String],
  Array[
    (
      String,
      @ontology.ProjectionReducer?,
      @ontology.ColumnValueType,
      ReadOnlyArray[@ontology.KeyedProjectionSource],
    ),
  ],
) {
  let col_type_map : Map[String, @ontology.ColumnValueType] = Map([])
  for c in host_spec.columns() {
    col_type_map[c.name] = c.value_type
  }
  let mut keys : ReadOnlyArray[String] = ReadOnlyArray::from_array([])
  let out : Array[
    (
      String,
      @ontology.ProjectionReducer?,
      @ontology.ColumnValueType,
      ReadOnlyArray[@ontology.KeyedProjectionSource],
    ),
  ] = []
  for d in host_spec.derived() {
    match d.def() {
      @ontology.DerivedDef::KeyedProjection(
        key_cols~,
        reducer~,
        extra_sources~,
        ..
      ) => {
        if keys.length() == 0 {
          keys = key_cols
        }
        let ty = col_type_map
          .get(d.col())
          .unwrap_or(@ontology.ColumnValueType::Int64)
        out.push((d.col(), reducer, ty, extra_sources))
      }
      _ => ()
    }
  }
  (keys, out)
}

///|
/// Compiles `IvmKeyedProjectionDeleteZero` removing projection rows whose net Z-Set
/// multiplicity dropped to `<= 0` at layer-end (index-only PK lookup, `0 Seq Scan`).
/// Bound param: `$1` = `candidate_dead_ids` (`text[]`).
pub fn compile_keyed_projection_delete_zero_op(
  host_entity : String,
) -> SqlPlanOp {
  let tbl = quote_pg_ident(host_entity)
  let mcol = quote_pg_ident(kp_multiplicity_col_name())
  SqlPlanOp::IvmKeyedProjectionDeleteZero(
    host_entity~,
    sql="DELETE FROM \{tbl} WHERE \"id\" = ANY($1::text[]) AND \{mcol} <= 0 RETURNING \"id\"",
  )
}

///|
/// Compiles `IvmKeyedProjectionMerge` for layer-end merged net-delta natural-key upsert/update
/// on a `KeyedProjection` entity (D-05.3): preserves stable `"id"` across repeated projections,
/// partial updates, and multi-source confluence, and returns `(_row_id, _new_ver, _kp_mult)`.
///
/// Bound parameter layout (strictly `O(1)` in `M`):
/// - `$1`: `kp_ids` (`text[]`)
/// - If `key_cols != ["id"]`: `$2..$(1+K)`: typed arrays for `key_cols[0..K-1]`
/// - Next slot: `net_mults` (`bigint[]`)
/// - For each `KeyedProjection` column `j`:
///   - `Count`: `delta_j` (`bigint[]`)
///   - `Sum`: `delta_j` (`bigint[]` or `numeric[]` for `Decimal`)
///   - `None`: `has_j` (`boolean[]`), `val_j` (`<col_arr_ty>`)
pub fn compile_keyed_projection_merge_op(
  host_spec : @ontology.EntitySpec,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  old_watch_cols~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
) -> SqlPlanOp {
  let host_entity = host_spec.name()
  let host_tbl = quote_pg_ident(host_entity)
  let mcol = quote_pg_ident(kp_multiplicity_col_name())
  let (key_cols, kp_cols) = kp_entity_columns(host_spec)
  let is_pk_key = key_cols.length() == 1 && key_cols[0] == "id"

  let sel_buf = StringBuilder()
  let unnest_args = StringBuilder()
  let unnest_cols = StringBuilder()
  sel_buf.write_string("u.kp_id COLLATE \"C\" AS kp_id")
  unnest_args.write_string("$1::text[]")
  unnest_cols.write_string("kp_id")

  let mut next_slot = 2
  let key_match_buf = StringBuilder()
  let conflict_buf = StringBuilder()
  let ins_cols_buf = StringBuilder()
  let ins_vals_buf = StringBuilder()
  ins_cols_buf.write_string("\"id\"")
  ins_vals_buf.write_string("d.kp_id")

  if is_pk_key {
    key_match_buf.write_string("_p.\"id\" = d.kp_id")
    conflict_buf.write_string("\"id\"")
  } else {
    for ki = 0; ki < key_cols.length(); ki = ki + 1 {
      let kc = key_cols[ki]
      let kq = quote_pg_ident(kc)
      let (_, arr_ty, is_txt) = col_pg_types(host_entity, kc, col_types)
      let coll = if is_txt { " COLLATE \"C\"" } else { "" }
      sel_buf.write_string(", u.k\{ki}\{coll} AS k\{ki}")
      unnest_args.write_string(", $\{next_slot}::\{arr_ty}")
      unnest_cols.write_string(", k\{ki}")
      next_slot = next_slot + 1
      if ki > 0 {
        key_match_buf.write_string(" AND ")
        conflict_buf.write_string(", ")
      }
      key_match_buf.write_string("_p.\{kq} = d.k\{ki}")
      conflict_buf.write_string(kq)
      ins_cols_buf.write_string(", \{kq}")
      ins_vals_buf.write_string(", d.k\{ki}")
    }
  }

  sel_buf.write_string(", u.net_mult")
  unnest_args.write_string(", $\{next_slot}::bigint[]")
  unnest_cols.write_string(", net_mult")
  next_slot = next_slot + 1
  ins_cols_buf.write_string(", \{mcol}")
  ins_vals_buf.write_string(", d.net_mult")

  let upd_set_buf = StringBuilder()
  upd_set_buf.write_string(
    "\"_version\" = \{host_tbl}.\"_version\" + 1, \{mcol} = \{host_tbl}.\{mcol} + EXCLUDED.\{mcol}",
  )

  let chk_sel_buf = StringBuilder()
  chk_sel_buf.write_string("_p.\"id\" AS _ex_id")
  let key_match_sql = key_match_buf.to_string()
  for j = 0; j < kp_cols.length(); j = j + 1 {
    let (cname, reducer, cty, _) = kp_cols[j]
    let cq = quote_pg_ident(cname)
    match reducer {
      Some(@ontology.ProjectionReducer::Count) => {
        sel_buf.write_string(", u.d\{j}")
        unnest_args.write_string(", $\{next_slot}::bigint[]")
        unnest_cols.write_string(", d\{j}")
        next_slot = next_slot + 1
        ins_cols_buf.write_string(", \{cq}")
        ins_vals_buf.write_string(", d.d\{j}")
        upd_set_buf.write_string(
          ", \{cq} = COALESCE(\{host_tbl}.\{cq}, 0) + EXCLUDED.\{cq}",
        )
      }
      Some(@ontology.ProjectionReducer::Sum(_)) =>
        match cty {
          @ontology.ColumnValueType::Decimal(precision~, scale~) => {
            let acc_q = quote_pg_ident(acc_sum_col_name(cname))
            sel_buf.write_string(", u.d\{j}")
            unnest_args.write_string(", $\{next_slot}::numeric[]")
            unnest_cols.write_string(", d\{j}")
            next_slot = next_slot + 1
            ins_cols_buf.write_string(", \{acc_q}, \{cq}")
            ins_vals_buf.write_string(
              ", d.d\{j}, CAST(d.d\{j} AS NUMERIC(\{precision}, \{scale}))",
            )
            upd_set_buf.write_string(
              ", \{acc_q} = \{host_tbl}.\{acc_q} + EXCLUDED.\{acc_q}, \{cq} = CAST((\{host_tbl}.\{acc_q} + EXCLUDED.\{acc_q}) AS NUMERIC(\{precision}, \{scale}))",
            )
          }
          _ => {
            sel_buf.write_string(", u.d\{j}")
            unnest_args.write_string(", $\{next_slot}::bigint[]")
            unnest_cols.write_string(", d\{j}")
            next_slot = next_slot + 1
            ins_cols_buf.write_string(", \{cq}")
            ins_vals_buf.write_string(", d.d\{j}")
            upd_set_buf.write_string(
              ", \{cq} = COALESCE(\{host_tbl}.\{cq}, 0) + EXCLUDED.\{cq}",
            )
          }
        }
      None => {
        let (_, arr_ty, is_txt) = col_pg_types(host_entity, cname, col_types)
        let coll = if is_txt { " COLLATE \"C\"" } else { "" }
        sel_buf.write_string(", u.h\{j}, u.v\{j}\{coll} AS v\{j}")
        unnest_args.write_string(
          ", $\{next_slot}::boolean[], $\{next_slot + 1}::\{arr_ty}",
        )
        unnest_cols.write_string(", h\{j}, v\{j}")
        next_slot = next_slot + 2
        chk_sel_buf.write_string(", _p.\{cq} AS _ex_\{j}")
        ins_cols_buf.write_string(", \{cq}")
        ins_vals_buf.write_string(
          ", CASE WHEN d.h\{j} THEN d.v\{j} ELSE _chk._ex_\{j} END",
        )
        upd_set_buf.write_string(", \{cq} = EXCLUDED.\{cq}")
      }
    }
  }

  let (kp_old_ret, kp_old_sel) = if old_watch_cols.length() > 0 {
    (
      ", CASE WHEN OLD.\"id\" IS NULL THEN NULL::text ELSE \{build_old_watch_json_sql_for_old_alias(old_watch_cols)} END AS _old_watch_json",
      ", _old_watch_json",
    )
  } else {
    ("", "")
  }
  let sql = "WITH delta_rows AS (SELECT \{sel_buf.to_string()} FROM UNNEST(\{unnest_args.to_string()}) AS u(\{unnest_cols.to_string()}) ORDER BY u.kp_id COLLATE \"C\" ASC), upserted AS (INSERT INTO \{host_tbl} (\{ins_cols_buf.to_string()}) SELECT \{ins_vals_buf.to_string()} FROM delta_rows AS d LEFT JOIN LATERAL (SELECT \{chk_sel_buf.to_string()} FROM \{host_tbl} AS _p WHERE \{key_match_sql} LIMIT 1) AS _chk ON TRUE WHERE d.net_mult > 0 OR _chk._ex_id IS NOT NULL ON CONFLICT (\{conflict_buf.to_string()}) DO UPDATE SET \{upd_set_buf.to_string()} RETURNING \"id\" AS _row_id, \"_version\" AS _new_ver, \{mcol} AS _kp_mult, (OLD.\"id\" IS NULL) AS _is_born\{kp_old_ret}) SELECT _row_id, _new_ver, _kp_mult, _is_born\{kp_old_sel} FROM upserted ORDER BY _row_id COLLATE \"C\" ASC"
  SqlPlanOp::IvmKeyedProjectionMerge(host_entity~, sql~)
}

///|
/// Helper: returns true iff `expr` only reads columns inside `key_cols` (trivial FD-1).
fn expr_only_reads_kp_keys(
  expr : @ontology.Expr,
  source_entity : String,
  key_cols : ReadOnlyArray[String],
) -> Bool {
  let kset : Map[String, Bool] = Map([])
  for k in key_cols {
    kset[k] = true
  }
  for cr in @ontology.extract_expr_reads(expr) {
    if cr.entity != source_entity || !kset.contains(cr.col) {
      return false
    }
  }
  true
}

///|
/// Compiles a Mode C embedded CTE pair (`kp_d_<cte_idx>`, `kp_u_<cte_idx>`) updating ALL
/// `KeyedProjection` columns on `host_spec` fed by `source_spec` inside `SetBirthWithChange`
/// or `SetUpdateWithChange` (zero row pulls, strictly `O(1)` SQL & params, `0 Seq Scan`,
/// at most 1 upsert CTE per target table obeying `N-13`).
pub fn compile_set_kp_delta_cte(
  cte_idx : Int32,
  is_birth : Bool,
  source_spec : @ontology.EntitySpec,
  host_spec : @ontology.EntitySpec,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  plan : @plan.CompiledPlan,
  old_watch_cols~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  emit_old_watch_json~ : Bool = false,
  is_delete~ : Bool = false,
) -> String? {
  let src_entity = source_spec.name()
  let host_entity = host_spec.name()
  let host_tbl = quote_pg_ident(host_entity)
  let mcol = quote_pg_ident(kp_multiplicity_col_name())
  let (key_cols, kp_cols) = kp_entity_columns(host_spec)
  if key_cols.length() == 0 || kp_cols.length() == 0 {
    return None
  }
  let is_pk_key = key_cols.length() == 1 && key_cols[0] == "id"

  // Build `old_subst` / `new_subst` mapping source columns (including SameRowScalar) to `u._old_<i>` / `u._new_<i>`
  let src_cols = non_derived_columns(source_spec)
  let col_idx_map : Map[String, Int32] = Map([])
  let old_subst : Map[String, String] = Map([])
  let new_subst : Map[String, String] = Map([])
  old_subst["id"] = "u._row_id"
  new_subst["id"] = "u._row_id"
  for i = 0; i < src_cols.length(); i = i + 1 {
    let cn = src_cols[i].name
    col_idx_map[cn] = i
    if !is_birth {
      old_subst[cn] = "u._old_\{i}"
    }
    if !is_delete {
      new_subst[cn] = "u._new_\{i}"
    }
  }
  for cr in plan.derived_graph().topo_order {
    if cr.entity != src_entity {
      continue
    }
    for d in source_spec.derived() {
      if d.col() == cr.col {
        match d.def() {
          @ontology.DerivedDef::SameRowScalar(expr~) =>
            match col_types.get(cr) {
              Some(@ontology.ColumnValueType::Decimal(precision~, scale~)) => {
                if !is_birth {
                  let oe = compile_expr_sql(
                    expr,
                    table_alias="u",
                    col_types~,
                    subst_map=old_subst,
                    target_div_scale=Some(scale),
                  )
                  old_subst[cr.col] = "CAST((\{oe}) AS NUMERIC(\{precision}, \{scale}))"
                }
                if !is_delete {
                  let ne = compile_expr_sql(
                    expr,
                    table_alias="u",
                    col_types~,
                    subst_map=new_subst,
                    target_div_scale=Some(scale),
                  )
                  new_subst[cr.col] = "CAST((\{ne}) AS NUMERIC(\{precision}, \{scale}))"
                }
              }
              _ => {
                if !is_birth {
                  let oe = compile_expr_sql(
                    expr,
                    table_alias="u",
                    col_types~,
                    subst_map=old_subst,
                  )
                  old_subst[cr.col] = "(\{oe})"
                }
                if !is_delete {
                  let ne = compile_expr_sql(
                    expr,
                    table_alias="u",
                    col_types~,
                    subst_map=new_subst,
                  )
                  new_subst[cr.col] = "(\{ne})"
                }
              }
            }
          _ => ()
        }
      }
    }
  }

  // Resolve key column expressions in `ins` / `upd` / `del`
  let key_exprs : Array[String] = []
  for kc in key_cols {
    if kc == "id" {
      key_exprs.push("u._row_id")
    } else {
      match col_idx_map.get(kc) {
        Some(idx) =>
          if is_delete {
            key_exprs.push("u._old_\{idx}")
          } else {
            key_exprs.push("u._new_\{idx}")
          }
        None => return None
      }
    }
  }

  // Group all matching `(value_expr, reducer, filter)` streams from `src_entity` by target column `d.col()`
  // so multiple filtered streams from the SAME source entity merge into ONE target column assignment (`DEF-C29-03`).
  let col_order : Array[String] = []
  let col_type_for_col : Map[String, @ontology.ColumnValueType] = Map([])
  let col_streams_map : Map[
    String,
    Array[(@ontology.Expr, @ontology.ProjectionReducer?, @ontology.Expr?)],
  ] = Map([])
  let host_col_types : Map[String, @ontology.ColumnValueType] = Map([])
  for c in host_spec.columns() {
    host_col_types[c.name] = c.value_type
  }
  fn push_col_stream(
    cname : String,
    cty : @ontology.ColumnValueType,
    vexpr : @ontology.Expr,
    red : @ontology.ProjectionReducer?,
    flt : @ontology.Expr?,
  ) -> Unit {
    match col_streams_map.get(cname) {
      Some(arr) => arr.push((vexpr, red, flt))
      None => {
        col_order.push(cname)
        col_type_for_col[cname] = cty
        col_streams_map[cname] = [(vexpr, red, flt)]
      }
    }
  }
  for d in host_spec.derived() {
    match d.def() {
      @ontology.DerivedDef::KeyedProjection(
        source_entity~,
        value_expr~,
        reducer~,
        filter~,
        extra_sources~,
        ..
      ) => {
        let cty = host_col_types
          .get(d.col())
          .unwrap_or(@ontology.ColumnValueType::Int64)
        if source_entity == src_entity {
          push_col_stream(d.col(), cty, value_expr, reducer, filter)
        }
        for es in extra_sources {
          if es.source_entity == src_entity {
            push_col_stream(d.col(), cty, es.value_expr, es.reducer, es.filter)
          }
        }
      }
      _ => ()
    }
  }
  if col_order.length() == 0 {
    return None
  }

  let src_cte = if is_birth { "ins" } else if is_delete { "del" } else { "upd" }
  let grp_buf = StringBuilder()
  let sel_keys_buf = StringBuilder()
  let key_match_buf = StringBuilder()
  let conflict_buf = StringBuilder()
  let ins_cols_buf = StringBuilder()
  let ins_vals_buf = StringBuilder()
  let kp_id_sql = if is_pk_key {
    "u._row_id"
  } else {
    "'kp:' || encode(sha256(convert_to(\{pg_escaped_tuple_expr(key_exprs)}, 'UTF8')), 'hex')"
  }
  ins_cols_buf.write_string("\"id\"")
  ins_vals_buf.write_string("d._kp_id")

  if is_pk_key {
    grp_buf.write_string("u._row_id")
    sel_keys_buf.write_string("u._row_id AS _kp_id")
    key_match_buf.write_string("_p.\"id\" = d._kp_id")
    conflict_buf.write_string("\"id\"")
  } else {
    sel_keys_buf.write_string("\{kp_id_sql} AS _kp_id")
    for ki = 0; ki < key_cols.length(); ki = ki + 1 {
      let kc = key_cols[ki]
      let kq = quote_pg_ident(kc)
      let ke = key_exprs[ki]
      if ki > 0 {
        grp_buf.write_string(", ")
        key_match_buf.write_string(" AND ")
        conflict_buf.write_string(", ")
      }
      grp_buf.write_string(ke)
      sel_keys_buf.write_string(", \{ke} AS _k\{ki}")
      key_match_buf.write_string("_p.\{kq} = d._k\{ki}")
      conflict_buf.write_string(kq)
      ins_cols_buf.write_string(", \{kq}")
      ins_vals_buf.write_string(", d._k\{ki}")
    }
  }

  let key_match_sql = key_match_buf.to_string()
  let chk_sel_buf = StringBuilder()
  chk_sel_buf.write_string("_p.\"id\" AS _ex_id")
  let mut needs_chk_join = !is_birth
  let mult_terms : Array[String] = []
  let agg_sels : Array[String] = []
  let having_terms : Array[String] = []
  let upd_set_buf = StringBuilder()
  ins_cols_buf.write_string(", \{mcol}")
  ins_vals_buf.write_string(", d._net_mult")
  upd_set_buf.write_string(
    "\"_version\" = \{host_tbl}.\"_version\" + 1, \{mcol} = \{host_tbl}.\{mcol} + EXCLUDED.\{mcol}",
  )

  for ci = 0; ci < col_order.length(); ci = ci + 1 {
    let cname = col_order[ci]
    let cty = col_type_for_col[cname]
    let cstreams = col_streams_map[cname]
    let cq = quote_pg_ident(cname)

    let col_new_acts : Array[String] = []
    let col_old_acts : Array[String] = []
    let col_row_mults : Array[String] = []
    for st in cstreams {
      let filter = st.2
      let new_act = if is_delete {
        "FALSE"
      } else {
        match filter {
          Some(f) =>
            "((\{compile_expr_sql(f, table_alias="u", col_types~, subst_map=new_subst)}) IS TRUE)"
          None => "TRUE"
        }
      }
      let old_act = if is_birth {
        "FALSE"
      } else {
        match filter {
          Some(f) =>
            "((\{compile_expr_sql(f, table_alias="u", col_types~, subst_map=old_subst)}) IS TRUE)"
          None => "TRUE"
        }
      }
      let row_mult = if is_birth {
        "(CASE WHEN \{new_act} THEN 1::bigint ELSE 0::bigint END)"
      } else if is_delete {
        "(-(CASE WHEN \{old_act} THEN 1::bigint ELSE 0::bigint END))"
      } else {
        "((CASE WHEN \{new_act} THEN 1::bigint ELSE 0::bigint END) - (CASE WHEN \{old_act} THEN 1::bigint ELSE 0::bigint END))"
      }
      col_new_acts.push(new_act)
      col_old_acts.push(old_act)
      col_row_mults.push(row_mult)
      mult_terms.push(row_mult)
    }

    match cstreams[0].1 {
      Some(@ontology.ProjectionReducer::Count) => {
        let sum_buf = StringBuilder()
        for m = 0; m < col_row_mults.length(); m = m + 1 {
          if m > 0 {
            sum_buf.write_string(" + ")
          }
          sum_buf.write_string(col_row_mults[m])
        }
        let col_mult_expr = sum_buf.to_string()
        agg_sels.push("SUM(\{col_mult_expr})::bigint AS _d\{ci}")
        having_terms.push("SUM(\{col_mult_expr}) <> 0")
        ins_cols_buf.write_string(", \{cq}")
        ins_vals_buf.write_string(", d._d\{ci}")
        upd_set_buf.write_string(
          ", \{cq} = COALESCE(\{host_tbl}.\{cq}, 0) + EXCLUDED.\{cq}",
        )
      }
      Some(@ontology.ProjectionReducer::Sum(_)) => {
        let is_dec = match cty {
          @ontology.ColumnValueType::Decimal(..) => true
          _ => false
        }
        let target_div_scale = match cty {
          @ontology.ColumnValueType::Decimal(scale~, ..) => Some(scale)
          _ => None
        }
        let cast_ty = if is_dec { "numeric" } else { "bigint" }
        let sum_buf = StringBuilder()
        for m = 0; m < cstreams.length(); m = m + 1 {
          let se = match cstreams[m].1 {
            Some(@ontology.ProjectionReducer::Sum(e)) => e
            _ => cstreams[m].0
          }
          let new_act = col_new_acts[m]
          let old_act = col_old_acts[m]
          let sum_term = if is_birth {
            let ne = compile_expr_sql(
              se,
              table_alias="u",
              col_types~,
              subst_map=new_subst,
              target_div_scale~,
            )
            "(CASE WHEN \{new_act} THEN COALESCE((\{ne})::\{cast_ty}, 0) ELSE 0::\{cast_ty} END)"
          } else if is_delete {
            let oe = compile_expr_sql(
              se,
              table_alias="u",
              col_types~,
              subst_map=old_subst,
              target_div_scale~,
            )
            "(-(CASE WHEN \{old_act} THEN COALESCE((\{oe})::\{cast_ty}, 0) ELSE 0::\{cast_ty} END))"
          } else {
            let ne = compile_expr_sql(
              se,
              table_alias="u",
              col_types~,
              subst_map=new_subst,
              target_div_scale~,
            )
            let oe = compile_expr_sql(
              se,
              table_alias="u",
              col_types~,
              subst_map=old_subst,
              target_div_scale~,
            )
            "((CASE WHEN \{new_act} THEN COALESCE((\{ne})::\{cast_ty}, 0) ELSE 0::\{cast_ty} END) - (CASE WHEN \{old_act} THEN COALESCE((\{oe})::\{cast_ty}, 0) ELSE 0::\{cast_ty} END))"
          }
          if m > 0 {
            sum_buf.write_string(" + ")
          }
          sum_buf.write_string(sum_term)
        }
        let col_sum_expr = sum_buf.to_string()
        agg_sels.push("SUM(\{col_sum_expr})::\{cast_ty} AS _d\{ci}")
        having_terms.push("SUM(\{col_sum_expr}) <> 0")
        match cty {
          @ontology.ColumnValueType::Decimal(precision~, scale~) => {
            let acc_q = quote_pg_ident(acc_sum_col_name(cname))
            ins_cols_buf.write_string(", \{acc_q}, \{cq}")
            ins_vals_buf.write_string(
              ", d._d\{ci}, CAST(d._d\{ci} AS NUMERIC(\{precision}, \{scale}))",
            )
            upd_set_buf.write_string(
              ", \{acc_q} = \{host_tbl}.\{acc_q} + EXCLUDED.\{acc_q}, \{cq} = CAST((\{host_tbl}.\{acc_q} + EXCLUDED.\{acc_q}) AS NUMERIC(\{precision}, \{scale}))",
            )
          }
          _ => {
            ins_cols_buf.write_string(", \{cq}")
            ins_vals_buf.write_string(", d._d\{ci}")
            upd_set_buf.write_string(
              ", \{cq} = COALESCE(\{host_tbl}.\{cq}, 0) + EXCLUDED.\{cq}",
            )
          }
        }
      }
      None => {
        let target_div_scale = match cty {
          @ontology.ColumnValueType::Decimal(scale~, ..) => Some(scale)
          _ => None
        }
        let mut all_fd1 = true
        for st in cstreams {
          if !expr_only_reads_kp_keys(st.0, src_entity, key_cols) {
            all_fd1 = false
            break
          }
        }
        if all_fd1 {
          let ne0 = compile_expr_sql(
            cstreams[0].0,
            table_alias="u",
            col_types~,
            subst_map=if is_delete { old_subst } else { new_subst },
            target_div_scale~,
          )
          agg_sels.push("(ARRAY_AGG(\{ne0}))[1] AS _v\{ci}")
          ins_cols_buf.write_string(", \{cq}")
          ins_vals_buf.write_string(", d._v\{ci}")
          // Under FD-1, key_cols are immutable so value never changes on DO UPDATE
        } else {
          let has_cond_buf = StringBuilder()
          let val_parts : Array[String] = []
          for m = 0; m < cstreams.length(); m = m + 1 {
            let ne = compile_expr_sql(
              cstreams[m].0,
              table_alias="u",
              col_types~,
              subst_map=if is_delete { old_subst } else { new_subst },
              target_div_scale~,
            )
            let new_act = col_new_acts[m]
            let old_act = col_old_acts[m]
            if m > 0 {
              has_cond_buf.write_string(" OR ")
            }
            if is_birth {
              has_cond_buf.write_string(new_act)
            } else if is_delete {
              has_cond_buf.write_string(old_act)
            } else {
              has_cond_buf.write_string("(\{new_act} OR \{old_act})")
            }
            val_parts.push("(ARRAY_AGG(\{ne}) FILTER (WHERE \{new_act}))[1]")
          }
          let has_expr = "BOOL_OR(\{has_cond_buf.to_string()})"
          let val_agg_expr = if val_parts.length() == 1 {
            val_parts[0]
          } else {
            let cb = StringBuilder()
            cb.write_string("COALESCE(")
            for m = 0; m < val_parts.length(); m = m + 1 {
              if m > 0 {
                cb.write_string(", ")
              }
              cb.write_string(val_parts[m])
            }
            cb.write_string(")")
            cb.to_string()
          }
          agg_sels.push("\{has_expr} AS _h\{ci}")
          agg_sels.push("\{val_agg_expr} AS _v\{ci}")
          having_terms.push(has_expr)
          needs_chk_join = true
          chk_sel_buf.write_string(", _p.\{cq} AS _ex_\{ci}")
          ins_cols_buf.write_string(", \{cq}")
          ins_vals_buf.write_string(
            ", CASE WHEN d._h\{ci} THEN d._v\{ci} ELSE _chk._ex_\{ci} END",
          )
          upd_set_buf.write_string(", \{cq} = EXCLUDED.\{cq}")
        }
      }
    }
  }

  let mult_sum_buf = StringBuilder()
  for i = 0; i < mult_terms.length(); i = i + 1 {
    if i > 0 {
      mult_sum_buf.write_string(" + ")
    }
    mult_sum_buf.write_string(mult_terms[i])
  }
  let net_mult_expr = "SUM(\{mult_sum_buf.to_string()})::bigint"
  having_terms.push("SUM(\{mult_sum_buf.to_string()}) <> 0")

  let agg_sel_buf = StringBuilder()
  agg_sel_buf.write_string("\{net_mult_expr} AS _net_mult")
  for s in agg_sels {
    agg_sel_buf.write_string(", \{s}")
  }
  let having_buf = StringBuilder()
  for i = 0; i < having_terms.length(); i = i + 1 {
    if i > 0 {
      having_buf.write_string(" OR ")
    }
    having_buf.write_string("(\{having_terms[i]})")
  }

  let from_and_where = if needs_chk_join {
    "FROM kp_d_\{cte_idx} AS d LEFT JOIN LATERAL (SELECT \{chk_sel_buf.to_string()} FROM \{host_tbl} AS _p WHERE \{key_match_sql} LIMIT 1) AS _chk ON TRUE WHERE d._net_mult > 0 OR _chk._ex_id IS NOT NULL"
  } else {
    "FROM kp_d_\{cte_idx} AS d WHERE d._net_mult > 0"
  }

  let old_json_ret = if emit_old_watch_json {
    if old_watch_cols.length() > 0 {
      ", CASE WHEN OLD.\"id\" IS NULL THEN NULL::text ELSE \{build_old_watch_json_sql_for_old_alias(old_watch_cols)} END AS _old_watch_json"
    } else {
      ", NULL::text AS _old_watch_json"
    }
  } else {
    ""
  }
  Some(
    "kp_d_\{cte_idx} AS (SELECT \{sel_keys_buf.to_string()}, \{agg_sel_buf.to_string()} FROM \{src_cte} AS u GROUP BY \{grp_buf.to_string()} HAVING \{having_buf.to_string()}), kp_u_\{cte_idx} AS (INSERT INTO \{host_tbl} (\{ins_cols_buf.to_string()}) SELECT \{ins_vals_buf.to_string()} \{from_and_where} ORDER BY d._kp_id COLLATE \"C\" ASC ON CONFLICT (\{conflict_buf.to_string()}) DO UPDATE SET \{upd_set_buf.to_string()} RETURNING \"id\" AS _row_id, \"_version\" AS _new_ver, \{mcol} AS _kp_mult, (OLD.\"id\" IS NULL) AS _is_born\{old_json_ret})",
  )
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
    col_types[@ontology.ColRef::new(ent.name(), "_version")] = @ontology.ColumnValueType::Int64
    for c in ent.columns() {
      col_types[@ontology.ColRef::new(ent.name(), c.name)] = c.value_type
    }
    if ent.foreign_keys().length() > 0 {
      has_deferred = true
    }
  }
  for uq in plan.unique_constraints() {
    if uq.mode == @plan.UniqueMode::DeferredMutable && uq.partial_where is None {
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

  let mut group_anchor_emitted = false
  let kp_host_emitted : Map[String, Bool] = Map([])
  let lookup_anchor_emitted : Map[(String, String, String, String), Bool] = Map([],
  )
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
              ) => {
                if !group_anchor_emitted &&
                  is_natural_key_grouping(
                    plan,
                    cr.entity,
                    source_entity,
                    group_by_fks,
                  ) {
                  group_anchor_emitted = true
                  ivm_ops.push(compile_group_anchor_upsert_op())
                }
                if group_by_fks.length() >= 1 {
                  ivm_ops.push(
                    compile_group_agg_delta_op(
                      cr.entity,
                      cr.col,
                      source_entity,
                      group_by_fks,
                      agg,
                      col_types,
                    ),
                  )
                }
              }
              @ontology.DerivedDef::Extremum(
                source_entity~,
                group_by_fks~,
                kind~,
                order_col~,
                value_col~,
                filter~,
              ) => {
                if !group_anchor_emitted &&
                  is_natural_key_grouping(
                    plan,
                    cr.entity,
                    source_entity,
                    group_by_fks,
                  ) {
                  group_anchor_emitted = true
                  ivm_ops.push(compile_group_anchor_upsert_op())
                }
                if group_by_fks.length() >= 1 {
                  let src_subst = build_same_row_scalar_subst_map(
                    plan,
                    source_entity,
                    table_alias="s",
                  )
                  ivm_ops.push(
                    compile_extremum_refresh_op(
                      cr.entity,
                      cr.col,
                      source_entity,
                      group_by_fks,
                      kind,
                      order_col,
                      value_col,
                      filter,
                      col_types,
                      src_subst,
                    ),
                  )
                }
              }
              @ontology.DerivedDef::Lookup(
                pointer_fk~,
                target_entity~,
                target_col~,
              ) => {
                let akey = (
                  cr.entity,
                  pointer_fk.child_fk_col,
                  target_entity,
                  pointer_fk.parent_ref_col,
                )
                if !lookup_anchor_emitted.contains(akey) {
                  lookup_anchor_emitted[akey] = true
                  ivm_ops.push(
                    compile_lookup_target_anchor_op(
                      cr.entity,
                      pointer_fk.child_fk_col,
                      target_entity,
                      pointer_fk.parent_ref_col,
                    ),
                  )
                }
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
                ivm_ops.push(
                  compile_lookup_reverse_refresh_op(
                    cr.entity,
                    cr.col,
                    target_entity,
                    pointer_fk.child_fk_col,
                    pointer_fk.parent_ref_col,
                    target_col,
                  ),
                )
              }
              @ontology.DerivedDef::KeyedProjection(..) =>
                if !kp_host_emitted.contains(cr.entity) {
                  kp_host_emitted[cr.entity] = true
                  ivm_ops.push(
                    compile_keyed_projection_merge_op(ent, col_types),
                  )
                  ivm_ops.push(
                    compile_keyed_projection_delete_zero_op(cr.entity),
                  )
                }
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
    if ip.required_erasure_gates.length() > 0 {
      let eg_tables : Array[String] = []
      for gid in ip.required_erasure_gates {
        eg_tables.push(erasure_gate_table_name(gid))
      }
      ops.push(
        compile_table_gate_lock_op(
          ReadOnlyArray::from_array(eg_tables),
          exclusive=false,
        ),
      )
    }
    match ip.isolation {
      @plan.IsolationLevel::ReadCommitted =>
        match ip.group_gate_mode {
          @plan.GroupGateMode::NoGate => ()
          @plan.GroupGateMode::Shared(gate_id~) =>
            ops.push(
              compile_table_gate_lock_op(
                ReadOnlyArray::from_array([group_gate_table_name(gate_id)]),
                exclusive=false,
              ),
            )
          @plan.GroupGateMode::Exclusive(gate_id~) =>
            ops.push(
              compile_table_gate_lock_op(
                ReadOnlyArray::from_array([group_gate_table_name(gate_id)]),
                exclusive=true,
              ),
            )
        }
      @plan.IsolationLevel::Serializable =>
        if ip.required_scc_gates.length() > 0 {
          let scc_tables : Array[String] = []
          for gid in ip.required_scc_gates {
            scc_tables.push(scc_gate_table_name(gid))
          }
          ops.push(
            compile_table_gate_lock_op(
              ReadOnlyArray::from_array(scc_tables),
              exclusive=true,
            ),
          )
        }
    }
    let inter_decl_opt = plan.interaction_decl(ip.name)
    for l_idx = 0; l_idx < ip.layers.length(); l_idx = l_idx + 1 {
      let lp = ip.layers[l_idx]
      let is_layer0 = lp.layer_index == 0
      if lp.has_cross_table_war_cycle {
        let members : Array[WarCycleTableUpdate] = []
        let member_add_branches : Array[ReadOnlyArray[SetBranchSpec]] = []
        for e in lp.war_entity_order {
          match entity_specs.get(e) {
            Some(sp) => {
              let (brs, add_brs) = if is_layer0 {
                compile_plan_time_branches_for_entity(
                  plan, inter_decl_opt, sp, col_types, 3,
                )
              } else {
                ([], [])
              }
              members.push({
                spec: sp,
                branches: ReadOnlyArray::from_array(brs),
              })
              member_add_branches.push(ReadOnlyArray::from_array(add_brs))
            }
            None => ()
          }
        }
        ops.push(
          compile_war_sibling_cte_op(
            ReadOnlyArray::from_array(members),
            member_additive_branches=ReadOnlyArray::from_array(
              member_add_branches,
            ),
          ),
        )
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
                let fold_names : Map[String, Bool] = Map([])
                for cg in lp.collision_groups {
                  if cg.requires_fold {
                    for nm in cg.decl_names {
                      fold_names[nm] = true
                    }
                  }
                }
                let (set_brs, add_brs) = if is_layer0 {
                  compile_plan_time_branches_for_entity(
                    plan,
                    inter_decl_opt,
                    sp,
                    col_types,
                    4,
                    skip_action_names=fold_names,
                  )
                } else {
                  ([], [])
                }
                ops.push(compile_fold_read_locked_op(sp))
                ops.push(compile_fold_stage_upsert_op(sp))
                ops.push(
                  compile_mixed_fold_set_single_publish_op(
                    sp,
                    ReadOnlyArray::from_array(set_brs),
                    additive_set_branches=ReadOnlyArray::from_array(add_brs),
                  ),
                )
              } else if is_fold {
                ops.push(compile_fold_read_locked_op(sp))
                ops.push(compile_fold_writeback_op(sp))
              } else {
                let has_pure_birth = has_plan_time_pure_birth_for_entity(
                  inter_decl_opt, e,
                )
                let has_pure_delete = has_plan_time_pure_delete_for_entity(
                  inter_decl_opt, e,
                )
                if is_layer0 && has_pure_birth {
                  ops.push(compile_set_birth_with_change_op(sp))
                } else if is_layer0 && has_pure_delete {
                  ops.push(compile_ordered_lateral_lock_op(e, for_update=true))
                  ops.push(compile_set_delete_with_change_op(sp, "TRUE"))
                } else {
                  let (brs, add_brs) = if is_layer0 {
                    compile_plan_time_branches_for_entity(
                      plan, inter_decl_opt, sp, col_types, 3,
                    )
                  } else {
                    ([], [])
                  }
                  ops.push(compile_ordered_lateral_lock_op(e))
                  ops.push(
                    compile_set_update_with_change_op(
                      sp,
                      ReadOnlyArray::from_array(brs),
                      additive_branches=ReadOnlyArray::from_array(add_brs),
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

  let query_ops : Array[(String, SqlPlanOp)] = []
  for q in plan.queries() {
    match plan.compiled_query(q.name) {
      Some(cqp) => {
        let compiled = compile_read_query(plan, q, cqp)
        query_ops.push((q.name, compiled.op))
      }
      None => ()
    }
  }

  let outbox_ops : Array[SqlPlanOp] = []
  if plan.outboxes().length() > 0 {
    outbox_ops.push(compile_outbox_enqueue_batch_op())
    outbox_ops.push(compile_outbox_claim_batch_op())
    outbox_ops.push(compile_outbox_ack_batch_op())
    outbox_ops.push(compile_outbox_fail_batch_op())
    outbox_ops.push(compile_outbox_reclaim_expired_leases_op())
  }

  let timer_ops : Array[SqlPlanOp] = []
  let causal_receipt_ops : Array[SqlPlanOp] = []
  let causal_roots_emitted : Map[String, Bool] = Map([])
  for tm in plan.timers() {
    timer_ops.push(compile_timer_rearm_batch_op(tm))
    timer_ops.push(compile_timer_scan_due_op(tm))
    timer_ops.push(compile_timer_fence_lock_check_op(tm))
    let root_ent = tm.causal_root_entity.unwrap_or(tm.host_entity)
    if !causal_roots_emitted.contains(root_ent) {
      causal_roots_emitted[root_ent] = true
      causal_receipt_ops.push(
        compile_causal_root_earliest_due_timer_op(root_ent, plan.timers()),
      )
    }
  }
  causal_receipt_ops.push(compile_causal_root_anchor_upsert_op())
  causal_receipt_ops.push(compile_external_receipt_ingest_op())
  causal_receipt_ops.push(compile_external_receipt_arbitrate_head_op())
  causal_receipt_ops.push(compile_external_receipt_mark_status_op())
  causal_receipt_ops.push(compile_causal_root_blocking_receipt_check_op())

  let external_process_ops : Array[SqlPlanOp] = []
  if plan.external_processes().length() > 0 {
    for ep in plan.external_processes() {
      let bound_state_col = plan
        .compiled_external_process(ep.name)
        .bind(fn(p) { p.state_col })
      external_process_ops.push(
        compile_external_process_bump_fence_batch_op(ep),
      )
      external_process_ops.push(
        compile_external_process_settle_lock_check_op(
          ep,
          state_col=bound_state_col,
        ),
      )
    }
    external_process_ops.push(compile_external_process_enqueue_batch_op())
    external_process_ops.push(compile_external_process_claim_batch_op())
    external_process_ops.push(compile_external_process_reconcile_claim_op())
    external_process_ops.push(compile_external_process_mark_dispatched_op())
    external_process_ops.push(
      compile_external_process_reclaim_expired_leases_op(),
    )
    external_process_ops.push(compile_external_process_fail_batch_op())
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
    query_ops: ReadOnlyArray::from_array(query_ops),
    outbox_ops: ReadOnlyArray::from_array(outbox_ops),
    timer_ops: ReadOnlyArray::from_array(timer_ops),
    causal_receipt_ops: ReadOnlyArray::from_array(causal_receipt_ops),
    external_process_ops: ReadOnlyArray::from_array(external_process_ops),
    has_deferred_constraints: has_deferred,
    internal_seal: seal,
  }
}

///|
fn plan_time_stmt_is_pure_delete(stmt : @ontology.TransitionStmt) -> Bool {
  match stmt {
    @ontology.TransitionStmt::Delete(_) => true
    @ontology.TransitionStmt::Skip => false
    @ontology.TransitionStmt::Branch(then_branch~, else_branch~, ..) =>
      (
        plan_time_stmt_is_pure_delete(then_branch) ||
        then_branch is @ontology.TransitionStmt::Skip
      ) &&
      (
        plan_time_stmt_is_pure_delete(else_branch) ||
        else_branch is @ontology.TransitionStmt::Skip
      ) &&
      (
        plan_time_stmt_is_pure_delete(then_branch) ||
        plan_time_stmt_is_pure_delete(else_branch)
      )
    _ => false
  }
}

///|
fn has_plan_time_pure_delete_for_entity(
  inter_decl_opt : @ontology.InteractionDecl?,
  entity : String,
) -> Bool {
  match inter_decl_opt {
    None => false
    Some(idecl) => {
      let mut saw_any = false
      for a in idecl.actions {
        if a.target_ent() == entity {
          saw_any = true
          if !plan_time_stmt_is_pure_delete(a.body()) {
            return false
          }
        }
      }
      saw_any
    }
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
fn compile_plan_time_stmt_to_split_branches(
  stmt : @ontology.TransitionStmt,
  guard_sql : String,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  subst_map : Map[String, String],
  param_slots : Map[String, String],
  out_set : Array[SetBranchSpec],
  out_add : Array[SetBranchSpec],
) -> Unit {
  match stmt {
    @ontology.TransitionStmt::Patch(patches) => {
      let col_order : Array[String] = []
      let col_seen : Map[String, Bool] = Map([])
      let set_base : Map[String, String] = Map([])
      let add_deltas : Map[String, Array[String]] = Map([])
      for p in patches {
        let col = p.col()
        if !col_seen.contains(col) {
          col_seen[col] = true
          col_order.push(col)
        }
        let target_div_scale = match
          col_types.get(@ontology.ColRef::new(p.entity(), col)) {
          Some(@ontology.ColumnValueType::Decimal(scale~, ..)) => Some(scale)
          _ => None
        }
        match p.kind() {
          @ontology.FieldPatchKind::Set(expr~, ..) => {
            let rhs = compile_expr_sql(
              expr,
              table_alias="t",
              col_types~,
              subst_map~,
              param_slots~,
              target_div_scale~,
            )
            set_base[col] = rhs
            add_deltas.remove(col)
          }
          @ontology.FieldPatchKind::AddDelta(delta~) => {
            let d = compile_expr_sql(
              delta,
              table_alias="t",
              col_types~,
              subst_map~,
              param_slots~,
              target_div_scale~,
            )
            match add_deltas.get(col) {
              Some(ds) => ds.push(d)
              None => add_deltas[col] = [d]
            }
          }
          @ontology.FieldPatchKind::SetState(state~) => {
            set_base[col] = quote_pg_literal(state)
            add_deltas.remove(col)
          }
        }
      }
      let set_assigns : Array[(String, String)] = []
      let add_assigns : Array[(String, String)] = []
      for col in col_order {
        match (set_base.get(col), add_deltas.get(col)) {
          (Some(base), None) => set_assigns.push((col, base))
          (Some(base), Some(ds)) => {
            let expr_buf = StringBuilder()
            expr_buf.write_string("(COALESCE((\{base}), 0)")
            for d in ds {
              expr_buf.write_string(" + (\{d})")
            }
            expr_buf.write_string(")")
            set_assigns.push((col, expr_buf.to_string()))
          }
          (None, Some(ds)) => {
            let sum_sql = if ds.length() == 1 {
              ds[0]
            } else {
              let sbuf = StringBuilder()
              sbuf.write_string("(")
              for i = 0; i < ds.length(); i = i + 1 {
                if i > 0 {
                  sbuf.write_string(" + ")
                }
                sbuf.write_string("(\{ds[i]})")
              }
              sbuf.write_string(")")
              sbuf.to_string()
            }
            add_assigns.push((col, sum_sql))
          }
          (None, None) => ()
        }
      }
      if set_assigns.length() > 0 || add_assigns.length() == 0 {
        out_set.push({
          predicate_sql: guard_sql,
          col_assignments: ReadOnlyArray::from_array(set_assigns),
        })
      }
      if add_assigns.length() > 0 {
        out_add.push({
          predicate_sql: guard_sql,
          col_assignments: ReadOnlyArray::from_array(add_assigns),
        })
      }
    }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
      let c_sql = compile_expr_sql(
        cond,
        table_alias="t",
        col_types~,
        subst_map~,
        param_slots~,
      )
      compile_plan_time_stmt_to_split_branches(
        then_branch,
        "((\{guard_sql}) AND ((\{c_sql}) IS TRUE))",
        col_types,
        subst_map,
        param_slots,
        out_set,
        out_add,
      )
      compile_plan_time_stmt_to_split_branches(
        else_branch,
        "((\{guard_sql}) AND ((\{c_sql}) IS NOT TRUE))",
        col_types,
        subst_map,
        param_slots,
        out_set,
        out_add,
      )
    }
    _ => ()
  }
}

///|
fn compile_plan_time_branches_for_entity(
  plan : @plan.CompiledPlan,
  inter_decl_opt : @ontology.InteractionDecl?,
  spec : @ontology.EntitySpec,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  start_slot : Int32,
  skip_action_names~ : Map[String, Bool] = Map([]),
) -> (Array[SetBranchSpec], Array[SetBranchSpec]) {
  let out_set : Array[SetBranchSpec] = []
  let out_add : Array[SetBranchSpec] = []
  let idecl = match inter_decl_opt {
    Some(d) => d
    None => return (out_set, out_add)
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
  let state_col_by_state : Map[String, String] = Map([])
  let mut fallback_state_col = "state"
  let mut found_first_state_col = false
  for c in spec.columns() {
    match c.role {
      @ontology.ColumnRoleKind::State(states~, ..) => {
        if !found_first_state_col {
          fallback_state_col = c.name
          found_first_state_col = true
        }
        for st in states {
          state_col_by_state[st] = c.name
        }
      }
      _ => ()
    }
  }
  for a in idecl.actions {
    if a.target_ent() != spec.name() || skip_action_names.contains(a.name()) {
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
        let sc = if fs.length() > 0 {
          state_col_by_state.get(fs[0]).unwrap_or(fallback_state_col)
        } else {
          fallback_state_col
        }
        let in_buf = StringBuilder()
        for i = 0; i < fs.length(); i = i + 1 {
          if i > 0 {
            in_buf.write_string(", ")
          }
          in_buf.write_string(quote_pg_literal(fs[i]))
        }
        "(\{base_pred} AND t.\{quote_pg_ident(sc)} IN (\{in_buf.to_string()}))"
      }
      None => base_pred
    }
    compile_plan_time_stmt_to_split_branches(
      a.body(),
      pred,
      col_types,
      subst_map,
      param_slots,
      out_set,
      out_add,
    )
  }
  (out_set, out_add)
}
