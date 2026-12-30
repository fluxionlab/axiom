///|
/// Canonical sort key `(kind_rank, gate_id, table_name)` for zero-column gate lock tables:
/// `_Gate_Erasure_<id>` (`0`) < `_Gate_Scc_<id>` (`1`) < `_Gate_Group_<id>` (`2`) < other (`3`).
fn gate_table_sort_key(name : String) -> (Int32, Int64, String) {
  fn parse_pos_i64(s : String) -> Int64 {
    if s.length() == 0 {
      return -1L
    }
    let mut acc = 0L
    for ch in s {
      if ch < '0' || ch > '9' {
        return -1L
      }
      acc = acc * 10L + (ch.to_int() - '0'.to_int()).to_int64()
    }
    acc
  }

  if name.has_prefix("_Gate_Erasure_") {
    (0, parse_pos_i64(name[14:].to_owned()), name)
  } else if name.has_prefix("_Gate_Scc_") {
    (1, parse_pos_i64(name[10:].to_owned()), name)
  } else if name.has_prefix("_Gate_Group_") {
    (2, parse_pos_i64(name[12:].to_owned()), name)
  } else {
    (3, 0L, name)
  }
}

///|
/// Compiles a pre-snapshot PostgreSQL `LOCK TABLE ... IN SHARE|EXCLUSIVE MODE` gate lock op
/// over one or more zero-column gate tables, deduplicated and ordered strictly ascending by
/// `(kind_rank, gate_id, table_name)` so `ErasureGates < SCC Gates < Group Gates`.
pub fn compile_table_gate_lock_op(
  gate_tables : ReadOnlyArray[String],
  exclusive~ : Bool,
) -> SqlPlanOp {
  let seen : Map[String, Bool] = Map([])
  let dedup : Array[String] = []
  for t in gate_tables {
    if t.length() > 0 && !seen.contains(t) {
      seen[t] = true
      dedup.push(t)
    }
  }
  dedup.sort_by(fn(a, b) {
    let (ra, ia, na) = gate_table_sort_key(a)
    let (rb, ib, nb) = gate_table_sort_key(b)
    if ra != rb {
      ra.compare(rb)
    } else if ia != ib {
      ia.compare(ib)
    } else {
      na.lexical_compare(nb)
    }
  })
  let mode = if exclusive { "EXCLUSIVE" } else { "SHARE" }
  let buf = StringBuilder()
  buf.write_string("LOCK TABLE ")
  for i = 0; i < dedup.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(", ")
    }
    buf.write_string(quote_pg_ident(dedup[i]))
  }
  buf.write_string(" IN ")
  buf.write_string(mode)
  buf.write_string(" MODE")
  SqlPlanOp::TableGateLock(
    gate_tables=ReadOnlyArray::from_array(dedup),
    exclusive~,
    sql=buf.to_string(),
  )
}

///|
/// Compiles reader/writer fairness advisory lock gate SQL (D-06.1).
pub fn compile_advisory_fairness_gate_op(
  bucket_key : Int64,
  exclusive~ : Bool,
) -> SqlPlanOp {
  let fn_name = if exclusive {
    "pg_advisory_xact_lock"
  } else {
    "pg_advisory_xact_lock_shared"
  }
  SqlPlanOp::AdvisoryFairnessGate(
    bucket_key~,
    exclusive~,
    sql="SELECT \{fn_name}($1::bigint)",
  )
}

///|
/// Compiles deduplicated, ascending `CROSS JOIN LATERAL` locking SQL (D-06.1).
/// Supports locking by `"id"` or by any column `ref_col` of any declared `ColumnValueType`
/// (`Text` attaches `COLLATE "C"`; non-`Text` uses typed `UNNEST($1::<arr_ty>)`).
pub fn compile_ordered_lateral_lock_op(
  entity : String,
  ref_col~ : String = "id",
  for_share~ : Bool = false,
  for_update~ : Bool = false,
  ref_col_type~ : @ontology.ColumnValueType = @ontology.ColumnValueType::Text,
) -> SqlPlanOp {
  let tbl = quote_pg_ident(entity)
  let rcol = quote_pg_ident(ref_col)
  let lock_mode = if for_share {
    "FOR SHARE"
  } else if for_update {
    "FOR UPDATE"
  } else {
    "FOR NO KEY UPDATE"
  }
  let arr_ty = pg_array_type(ref_col_type)
  let coll = match ref_col_type {
    @ontology.ColumnValueType::Text => " COLLATE \"C\""
    _ => ""
  }
  let sql = "SELECT l.\"id\" FROM (SELECT u.k\{coll} AS k FROM UNNEST($1::\{arr_ty}) AS u(k) GROUP BY u.k\{coll} ORDER BY u.k\{coll} ASC) AS keys CROSS JOIN LATERAL (SELECT \"id\" FROM \{tbl} WHERE \{rcol} = keys.k ORDER BY \"id\" COLLATE \"C\" ASC \{lock_mode}) AS l"
  SqlPlanOp::OrderedLateralLock(entity~, ref_col~, for_share~, sql~)
}

///|
/// Compiles a lock-free `O(1)` primary-key index scan resolving one or more immutable non-null
/// parent anchor FK columns from a child table (`D-07.3` `ChildFkReverseLookup`).
/// Bound param: `$1` = deduplicated child PK array (`text[]`).
pub fn compile_child_fk_reverse_lookup_sql(
  child_entity : String,
  fk_cols : ReadOnlyArray[String],
) -> String {
  let tbl = quote_pg_ident(child_entity)
  let buf = StringBuilder()
  buf.write_string("SELECT \"id\"")
  for fk in fk_cols {
    buf.write_string(", ")
    buf.write_string(quote_pg_ident(fk))
  }
  buf.write_string(" FROM \{tbl} WHERE \"id\" = ANY($1::text[])")
  buf.to_string()
}

///|
/// Compiles ordered locked batch read SQL for a fold entity.
pub fn compile_fold_read_locked_op(
  spec : @ontology.EntitySpec,
  where_clause~ : String = "",
  for_update~ : Bool = false,
) -> SqlPlanOp {
  let tbl = quote_pg_ident(spec.name())
  let cols_buf = StringBuilder()
  cols_buf.write_string("\"id\", \"_version\"")
  for c in spec.columns() {
    cols_buf.write_string(", ")
    cols_buf.write_string(quote_pg_ident(c.name))
  }
  let where_sql = if where_clause.length() > 0 {
    " WHERE \{where_clause}"
  } else {
    ""
  }
  let lock_mode = if for_update { "FOR UPDATE" } else { "FOR NO KEY UPDATE" }
  let sql = "SELECT \{cols_buf.to_string()} FROM \{tbl}\{where_sql} ORDER BY \"id\" COLLATE \"C\" ASC \{lock_mode}"
  SqlPlanOp::FoldReadLocked(entity=spec.name(), sql~)
}

///|
/// Helper: builds `RETURNING OLD.*, NEW.*` (including `_version` as `_new_ver`)
/// and non-Secret non-derived column `_Change_` projection clauses (`D-09.2` O5:
/// Secret columns are NEVER written in plaintext to `"_Change_"`).
fn build_full_returning_and_change_values(
  cols : ReadOnlyArray[@ontology.ColumnDecl],
  alias_prefix : String,
) -> (String, String, String, String) {
  let ret_ins = StringBuilder()
  let vals_ins = StringBuilder()
  let ret_upd = StringBuilder()
  let vals_upd = StringBuilder()
  ret_ins.write_string("\"id\" AS _row_id, \"_version\" AS _new_ver")
  ret_upd.write_string("OLD.\"id\" AS _row_id, NEW.\"_version\" AS _new_ver")
  let mut chg_count = 0
  for i = 0; i < cols.length(); i = i + 1 {
    let c = cols[i]
    let q = quote_pg_ident(c.name)
    let lit = quote_pg_literal(c.name)
    let new_col = "_new_\{i}"
    let old_col = "_old_\{i}"
    ret_ins.write_string(", \{q} AS \{new_col}")
    ret_upd.write_string(", OLD.\{q} AS \{old_col}, NEW.\{q} AS \{new_col}")
    // O5: Never persist `FieldSensitivity::Secret` column values into `"_Change_"`
    let is_secret = match c.sensitivity {
      @ontology.FieldSensitivity::Secret
      | @ontology.FieldSensitivity::SecretPersonal(..) => true
      @ontology.FieldSensitivity::Public
      | @ontology.FieldSensitivity::Personal(..) => false
    }
    if !is_secret {
      if chg_count > 0 {
        vals_ins.write_string(", ")
        vals_upd.write_string(", ")
      }
      vals_ins.write_string("(\{lit}, \{alias_prefix}.\{new_col}::text)")
      vals_upd.write_string(
        "(\{lit}, \{alias_prefix}.\{old_col}::text, \{alias_prefix}.\{new_col}::text)",
      )
      chg_count = chg_count + 1
    }
  }
  (
    ret_ins.to_string(),
    vals_ins.to_string(),
    ret_upd.to_string(),
    vals_upd.to_string(),
  )
}

///|
/// Compiles a single-statement `WITH` constant-parameter `UNNEST + ANY` fold write-back
/// that atomically handles both newly born rows (`INSERT`) and existing row updates
/// (`UPDATE ... WHERE t."id" = v.row_id AND t."id" = ANY($upd_ids::text[]) RETURNING OLD.*, NEW.*`)
/// with complete non-derived column `OLD IS DISTINCT FROM NEW` `_Change_` auditing.
///
/// Bound parameter layout (strictly constant for any batch size `M >= 0`):
/// - `$1`: `tx_id` (`bigint`)
/// - `$2`: `layer` (`integer`)
/// - `$3`: `born_ids` (`text[]`)
/// - `$4 .. $(3 + K)`: `born_col_i` typed arrays (for each of `K` non-derived columns)
/// - `$(4 + K)`: `upd_ids` (`text[]`)
/// - For each `i in 0..K-1`: `$(5 + K + 2*i)` is `has_col_i` (`boolean[]`), `$(6 + K + 2*i)` is `val_col_i` (`T_i[]`)
pub fn compile_fold_writeback_op(spec : @ontology.EntitySpec) -> SqlPlanOp {
  let cols = non_derived_columns(spec)
  let k = cols.length()
  let tbl = quote_pg_ident(spec.name())
  let ent_lit = quote_pg_literal(spec.name())
  let (ret_ins, vals_ins, ret_upd, vals_upd) = build_full_returning_and_change_values(
    cols, "u",
  )

  let buf = StringBuilder()
  // Born CTE
  buf.write_string("WITH born_ins AS (INSERT INTO \{tbl} (\"id\"")
  for c in cols {
    buf.write_string(", ")
    buf.write_string(quote_pg_ident(c.name))
  }
  buf.write_string(") SELECT b.row_id")
  for i = 0; i < k; i = i + 1 {
    buf.write_string(", ")
    buf.write_string(pg_cast_from_array_elem("b.c\{i}", cols[i].value_type))
  }
  buf.write_string(" FROM UNNEST($3::text[]")
  for i = 0; i < k; i = i + 1 {
    let p_idx = 4 + i
    let arr_ty = pg_array_type(cols[i].value_type)
    buf.write_string(", $\{p_idx}::\{arr_ty}")
  }
  buf.write_string(") AS b(row_id")
  for i = 0; i < k; i = i + 1 {
    buf.write_string(", c\{i}")
  }
  buf.write_string(") RETURNING \{ret_ins})")

  // Update CTE with explicit `AND t."id" = ANY($upd_ids::text[])` index predicate
  let upd_ids_slot = 4 + k
  buf.write_string(
    ", upd AS (UPDATE \{tbl} AS t SET \"_version\" = t.\"_version\" + 1",
  )
  for i = 0; i < k; i = i + 1 {
    let q = quote_pg_ident(cols[i].name)
    let cast_val = pg_cast_from_array_elem("v.c\{i}", cols[i].value_type)
    buf.write_string(
      ", \{q} = CASE WHEN v.h\{i} THEN \{cast_val} ELSE t.\{q} END",
    )
  }
  buf.write_string(" FROM UNNEST($\{upd_ids_slot}::text[]")
  for i = 0; i < k; i = i + 1 {
    let h_slot = 5 + k + 2 * i
    let v_slot = 6 + k + 2 * i
    let arr_ty = pg_array_type(cols[i].value_type)
    buf.write_string(", $\{h_slot}::boolean[], $\{v_slot}::\{arr_ty}")
  }
  buf.write_string(") AS v(row_id")
  for i = 0; i < k; i = i + 1 {
    buf.write_string(", h\{i}, c\{i}")
  }
  buf.write_string(
    ") WHERE t.\"id\" = v.row_id AND t.\"id\" = ANY($\{upd_ids_slot}::text[]) RETURNING \{ret_upd})",
  )

  // `_Change_` audit CTEs (only emitted when `spec.record_changes()` is true and non-Secret columns exist;
  // otherwise anchor `$1::bigint, $2::integer` via zero-cost `_noop_chg` CTE to prevent PG `42P18`, `DEF-C41-03`)
  if spec.record_changes() && vals_ins.length() > 0 {
    buf.write_string(
      ", chg_born AS (INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"old_val\", \"new_val\") SELECT $1::bigint, $2::integer, \{ent_lit}, u._row_id, c.col_name, NULL::text, c.new_val FROM born_ins AS u CROSS JOIN LATERAL (VALUES \{vals_ins}) AS c(col_name, new_val) WHERE c.new_val IS NOT NULL)",
    )
    buf.write_string(
      ", chg_upd AS (INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"old_val\", \"new_val\") SELECT $1::bigint, $2::integer, \{ent_lit}, u._row_id, c.col_name, c.old_val, c.new_val FROM upd AS u CROSS JOIN LATERAL (VALUES \{vals_upd}) AS c(col_name, old_val, new_val) WHERE c.old_val IS DISTINCT FROM c.new_val)",
    )
  } else {
    buf.write_string(
      ", _noop_chg AS (SELECT $1::bigint AS _tx, $2::integer AS _ly WHERE FALSE)",
    )
  }

  buf.write_string(
    " SELECT _row_id, 'born' AS _kind, _new_ver FROM born_ins UNION ALL SELECT _row_id, 'upd' AS _kind, _new_ver FROM upd",
  )
  SqlPlanOp::FoldWriteBackWithChange(entity=spec.name(), sql=buf.to_string())
}

///|
/// Compiles Statement 1 of the mixed fold + set single-publish protocol (D-04.4):
/// Constant-parameter `UNNEST` upsert into `"_FoldStage_<Entity>"` with explicit `has_<col>`.
/// Executed unconditionally even when `M == 0` (empty typed arrays) so `sql_count`,
/// `bound_param_count`, and normalized SQL templates remain 100% invariant across `M in {0,1,20,1000}`.
///
/// Bound parameter layout:
/// - `$1`: `tx_id` (`bigint`)
/// - `$2`: `row_ids` (`text[]`)
/// - `$3`: `is_born` (`boolean[]`)
/// - For each `i in 0..K-1`: `$(4 + 2*i)` is `has_col_i` (`boolean[]`), `$(5 + 2*i)` is `val_col_i` (`T_i[]`)
pub fn compile_fold_stage_upsert_op(spec : @ontology.EntitySpec) -> SqlPlanOp {
  let cols = non_derived_columns(spec)
  let k = cols.length()
  let stage_tbl = quote_pg_ident(fold_stage_table_name(spec.name()))
  let buf = StringBuilder()
  buf.write_string(
    "INSERT INTO \{stage_tbl} (\"tx_id\", \"row_id\", \"is_born\"",
  )
  for c in cols {
    buf.write_string(", ")
    buf.write_string(quote_pg_ident("has_\{c.name}"))
    buf.write_string(", ")
    buf.write_string(quote_pg_ident("val_\{c.name}"))
  }
  buf.write_string(") SELECT $1::bigint, v.row_id, v.is_born")
  for i = 0; i < k; i = i + 1 {
    let cast_val = pg_cast_from_array_elem("v.c\{i}", cols[i].value_type)
    buf.write_string(", v.h\{i}, \{cast_val}")
  }
  buf.write_string(" FROM UNNEST($2::text[], $3::boolean[]")
  for i = 0; i < k; i = i + 1 {
    let h_slot = 4 + 2 * i
    let v_slot = 5 + 2 * i
    let arr_ty = pg_array_type(cols[i].value_type)
    buf.write_string(", $\{h_slot}::boolean[], $\{v_slot}::\{arr_ty}")
  }
  buf.write_string(") AS v(row_id, is_born")
  for i = 0; i < k; i = i + 1 {
    buf.write_string(", h\{i}, c\{i}")
  }
  buf.write_string(
    ") ON CONFLICT (\"tx_id\", \"row_id\") DO UPDATE SET \"is_born\" = EXCLUDED.\"is_born\"",
  )
  for c in cols {
    let hq = quote_pg_ident("has_\{c.name}")
    let vq = quote_pg_ident("val_\{c.name}")
    buf.write_string(", \{hq} = EXCLUDED.\{hq}, \{vq} = EXCLUDED.\{vq}")
  }
  SqlPlanOp::FoldStageUpsert(entity=spec.name(), sql=buf.to_string())
}

///|
/// A non-colliding set update branch targeting a single entity table in a layer.
#derive(Eq, Debug)
pub(all) struct SetBranchSpec {
  predicate_sql : String
  col_assignments : ReadOnlyArray[(String, String)]
}

///|
/// Appends SQL `WHEN (...) THEN (COALESCE(t."col", 0) + ...)` clause for one or more
/// additive (`AddDelta`) branches targeting `col_q`, preserving `NULL` via `ELSE t."col"`
/// when no additive branch matches the row (`B-01`).
fn append_additive_col_sum_sql(
  buf : StringBuilder,
  col_q : String,
  add_pairs : Array[(String, String)],
) -> Unit {
  if add_pairs.length() == 0 {
    return
  }
  if add_pairs.length() == 1 {
    buf.write_string(
      " WHEN (\{add_pairs[0].0}) THEN (COALESCE(t.\{col_q}, 0) + (\{add_pairs[0].1}))",
    )
    return
  }
  buf.write_string(" WHEN (")
  for i = 0; i < add_pairs.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(" OR ")
    }
    buf.write_string("(\{add_pairs[i].0})")
  }
  buf.write_string(") THEN (COALESCE(t.\{col_q}, 0)")
  for i = 0; i < add_pairs.length(); i = i + 1 {
    buf.write_string(
      " + (CASE WHEN (\{add_pairs[i].0}) THEN (\{add_pairs[i].1}) ELSE 0 END)",
    )
  }
  buf.write_string(")")
}

///|
/// Compiles Statement 2 of the mixed fold + set single-publish protocol (D-04.4):
/// Single zero-self-join `WITH` performing born `INSERT` + row-merged `UPDATE` (using
/// correlated `_FoldStage_<Entity>_pkey` `Index Scan` on `has_<col>` plus `s0`-evaluated
/// `WHEN <set_pred(t)>` branches and summed `additive_set_branches`) + complete non-derived
/// column `OLD IS DISTINCT FROM NEW` `_Change_` audit projection + `_FoldStage_<Entity>` cleanup.
///
/// Bound parameter layout:
/// - `$1`: `tx_id` (`bigint`)
/// - `$2`: `fold_upd_ids` (`text[]`)
/// - `$3`: `layer` (`integer`)
/// - Extra parameters (`$4+`) referenced by `set_branches` / `additive_set_branches`, if any.
pub fn compile_mixed_fold_set_single_publish_op(
  spec : @ontology.EntitySpec,
  set_branches : ReadOnlyArray[SetBranchSpec],
  additive_set_branches~ : ReadOnlyArray[SetBranchSpec] = ReadOnlyArray::from_array([],
  ),
) -> SqlPlanOp {
  let cols = non_derived_columns(spec)
  let tbl = quote_pg_ident(spec.name())
  let stage_tbl = quote_pg_ident(fold_stage_table_name(spec.name()))
  let ent_lit = quote_pg_literal(spec.name())
  let (ret_ins, vals_ins, ret_upd, vals_upd) = build_full_returning_and_change_values(
    cols, "u",
  )

  let buf = StringBuilder()
  // 1. Born rows from stage
  buf.write_string("WITH born_ins AS (INSERT INTO \{tbl} (\"id\"")
  for c in cols {
    buf.write_string(", ")
    buf.write_string(quote_pg_ident(c.name))
  }
  buf.write_string(") SELECT fs.\"row_id\"")
  for c in cols {
    buf.write_string(", fs.")
    buf.write_string(quote_pg_ident("val_\{c.name}"))
  }
  buf.write_string(
    " FROM \{stage_tbl} AS fs WHERE fs.\"tx_id\" = $1::bigint AND fs.\"is_born\" = TRUE RETURNING \{ret_ins})",
  )

  // 2. Unique zero-self-join UPDATE merging fold stage `has_<col>` and `s0`-evaluated set branches
  buf.write_string(
    ", upd AS (UPDATE \{tbl} AS t SET \"_version\" = t.\"_version\" + 1",
  )
  for c in cols {
    let q = quote_pg_ident(c.name)
    let hq = quote_pg_ident("has_\{c.name}")
    let vq = quote_pg_ident("val_\{c.name}")
    buf.write_string(
      ", \{q} = CASE WHEN COALESCE((SELECT fs.\{hq} FROM \{stage_tbl} AS fs WHERE fs.\"tx_id\" = $1::bigint AND fs.\"row_id\" = t.\"id\" AND fs.\"is_born\" = FALSE), FALSE) THEN (SELECT fs.\{vq} FROM \{stage_tbl} AS fs WHERE fs.\"tx_id\" = $1::bigint AND fs.\"row_id\" = t.\"id\" AND fs.\"is_born\" = FALSE)",
    )
    for br in set_branches {
      for assign in br.col_assignments {
        if assign.0 == c.name {
          buf.write_string(" WHEN (\{br.predicate_sql}) THEN (\{assign.1})")
        }
      }
    }
    let add_pairs : Array[(String, String)] = []
    for abr in additive_set_branches {
      for assign in abr.col_assignments {
        if assign.0 == c.name {
          add_pairs.push((abr.predicate_sql, assign.1))
        }
      }
    }
    append_additive_col_sum_sql(buf, q, add_pairs)
    buf.write_string(" ELSE t.\{q} END")
  }
  buf.write_string(" WHERE t.\"id\" = ANY($2::text[])")
  for br in set_branches {
    buf.write_string(" OR (\{br.predicate_sql})")
  }
  for abr in additive_set_branches {
    buf.write_string(" OR (\{abr.predicate_sql})")
  }
  buf.write_string(" RETURNING \{ret_upd})")

  // 3. Complete non-Secret non-derived column `_Change_` projection (born + OLD IS DISTINCT FROM NEW upd;
  // anchor `$3::integer` via `_noop_chg` when omitted to prevent PG `42P18`, `DEF-C41-03`)
  if spec.record_changes() && vals_ins.length() > 0 {
    buf.write_string(
      ", chg_born AS (INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"old_val\", \"new_val\") SELECT $1::bigint, $3::integer, \{ent_lit}, u._row_id, c.col_name, NULL::text, c.new_val FROM born_ins AS u CROSS JOIN LATERAL (VALUES \{vals_ins}) AS c(col_name, new_val) WHERE c.new_val IS NOT NULL)",
    )
    buf.write_string(
      ", chg_upd AS (INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"old_val\", \"new_val\") SELECT $1::bigint, $3::integer, \{ent_lit}, u._row_id, c.col_name, c.old_val, c.new_val FROM upd AS u CROSS JOIN LATERAL (VALUES \{vals_upd}) AS c(col_name, old_val, new_val) WHERE c.old_val IS DISTINCT FROM c.new_val)",
    )
  } else {
    buf.write_string(
      ", _noop_chg AS (SELECT $1::bigint AS _tx, $3::integer AS _ly WHERE FALSE)",
    )
  }

  // 4. Clean staging table rows for this transaction
  buf.write_string(
    ", clean_stage AS (DELETE FROM \{stage_tbl} WHERE \"tx_id\" = $1::bigint)",
  )
  buf.write_string(
    " SELECT _row_id, 'born' AS _kind, _new_ver FROM born_ins UNION ALL SELECT _row_id, 'upd' AS _kind, _new_ver FROM upd",
  )
  SqlPlanOp::MixedFoldSetSinglePublish(entity=spec.name(), sql=buf.to_string())
}

///|
/// Rule-6 `_DispatchReached_` + `_reached_cause` metadata embedded into `SetUpdateWithChange`
/// so multi-row set transitions execute in strictly `O(1)` SQL statements for any `M`.
#derive(Eq, Debug)
pub(all) struct SetReachedSpec {
  transition_tag : String
  target_state : String
  cause_name : String
  cause_ent : String
  cause_pk_sql : String
  payload_index : Int32
  state_col_idx : Int32
}

///|
fn build_old_watch_json_sql_for_upd(
  watch_cols : ReadOnlyArray[(String, Int32)],
) -> String {
  if watch_cols.length() == 0 {
    return "NULL::text"
  }
  let sb = StringBuilder()
  sb.write_string("json_build_object(")
  for i = 0; i < watch_cols.length(); i = i + 1 {
    if i > 0 {
      sb.write_string(", ")
    }
    sb.write_string(quote_pg_literal(watch_cols[i].0))
    sb.write_string(", u._old_\{watch_cols[i].1}::text")
  }
  sb.write_string(")::text")
  sb.to_string()
}

///|
/// Compiles a merged single-table pure set `UPDATE ... RETURNING OLD.*, NEW.*` + `_Change_` op (D-04.2),
/// optionally embedding Rule-6 `_DispatchReached_`/`_reached_cause` CTEs and cross-table IVM delta CTEs
/// so the entire layer executes in 1 constant SQL statement regardless of affected row count `M`.
/// Bound params: `$1` = `tx_id`, `$2` = `layer`, plus any `$3+` referenced by `branches`.
pub fn compile_set_update_with_change_op(
  spec : @ontology.EntitySpec,
  branches : ReadOnlyArray[SetBranchSpec],
  additive_branches~ : ReadOnlyArray[SetBranchSpec] = ReadOnlyArray::from_array([],
  ),
  pre_ctes~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  from_clause_sql~ : String = "",
  reached_specs~ : ReadOnlyArray[SetReachedSpec] = ReadOnlyArray::from_array([]),
  ivm_ctes~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  ivm_host_entities~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  ext_key_ctes~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  ext_key_tags~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  kp_ctes~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  kp_host_entities~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  host_lock_order~ : Map[String, Int32] = Map([]),
  return_state_col_idx~ : Int32? = None,
  return_cause_pk_sql~ : String? = None,
  return_old_watch_cols~ : ReadOnlyArray[(String, Int32)] = ReadOnlyArray::from_array([],
  ),
  ivm_has_old_watch_json~ : Bool = false,
  extra_old_match_col~ : String? = None,
) -> SqlPlanOp {
  let cols = non_derived_columns(spec)
  let tbl = quote_pg_ident(spec.name())
  let ent_lit = quote_pg_literal(spec.name())
  let (_, _, ret_upd, vals_upd) = build_full_returning_and_change_values(
    cols, "u",
  )

  let buf = StringBuilder()
  buf.write_string("WITH ")
  for i = 0; i < pre_ctes.length(); i = i + 1 {
    buf.write_string(pre_ctes[i])
    buf.write_string(", ")
  }
  buf.write_string(
    "upd AS (UPDATE \{tbl} AS t SET \"_version\" = t.\"_version\" + 1",
  )
  for c in cols {
    let mut has_set = false
    for br in branches {
      for assign in br.col_assignments {
        if assign.0 == c.name {
          has_set = true
        }
      }
    }
    let add_pairs : Array[(String, String)] = []
    for abr in additive_branches {
      for assign in abr.col_assignments {
        if assign.0 == c.name {
          add_pairs.push((abr.predicate_sql, assign.1))
        }
      }
    }
    if has_set || add_pairs.length() > 0 {
      let q = quote_pg_ident(c.name)
      buf.write_string(", \{q} = CASE")
      for br in branches {
        for assign in br.col_assignments {
          if assign.0 == c.name {
            buf.write_string(" WHEN (\{br.predicate_sql}) THEN (\{assign.1})")
          }
        }
      }
      append_additive_col_sum_sql(buf, q, add_pairs)
      buf.write_string(" ELSE t.\{q} END")
    }
  }
  if from_clause_sql.length() > 0 {
    buf.write_string(" ")
    buf.write_string(from_clause_sql)
  }
  buf.write_string(" WHERE ")
  if branches.length() == 0 && additive_branches.length() == 0 {
    buf.write_string("FALSE")
  } else {
    let mut wrote_any = false
    for i = 0; i < branches.length(); i = i + 1 {
      if wrote_any {
        buf.write_string(" OR ")
      }
      buf.write_string("(\{branches[i].predicate_sql})")
      wrote_any = true
    }
    for i = 0; i < additive_branches.length(); i = i + 1 {
      if wrote_any {
        buf.write_string(" OR ")
      }
      buf.write_string("(\{additive_branches[i].predicate_sql})")
      wrote_any = true
    }
  }
  let extra_ret = match extra_old_match_col {
    Some(mcol) => ", OLD.\{quote_pg_ident(mcol)}::text AS _old_match_col"
    None => ""
  }
  buf.write_string(" RETURNING \{ret_upd}\{extra_ret})")
  if spec.record_changes() && vals_upd.length() > 0 {
    buf.write_string(
      ", chg AS (INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"old_val\", \"new_val\") SELECT $1::bigint, $2::integer, \{ent_lit}, u._row_id, c.col_name, c.old_val, c.new_val FROM upd AS u CROSS JOIN LATERAL (VALUES \{vals_upd}) AS c(col_name, old_val, new_val) WHERE c.old_val IS DISTINCT FROM c.new_val)",
    )
  } else {
    buf.write_string(
      ", _noop_chg AS (SELECT $1::bigint AS _tx, $2::integer AS _ly WHERE FALSE)",
    )
  }
  for r_i = 0; r_i < reached_specs.length(); r_i = r_i + 1 {
    let rs = reached_specs[r_i]
    let tag_lit = quote_pg_literal(rs.transition_tag)
    let st_lit = quote_pg_literal(rs.target_state)
    let cname_lit = quote_pg_literal(rs.cause_name)
    let cent_lit = quote_pg_literal(rs.cause_ent)
    let old_st = "u._old_\{rs.state_col_idx}"
    let new_st = "u._new_\{rs.state_col_idx}"
    buf.write_string(
      ", reach_ins_\{r_i} AS (INSERT INTO \"_DispatchReached_\" (\"tx_id\", \"transition_name\", \"entity\", \"row_id\", \"target_state\") SELECT $1::bigint, \{tag_lit}, \{ent_lit}, u._row_id, \{st_lit} FROM upd AS u WHERE \{old_st} IS DISTINCT FROM \{new_st} AND \{new_st} = \{st_lit} ON CONFLICT DO NOTHING)",
    )
    buf.write_string(
      ", reach_chg_\{r_i} AS (INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"old_val\", \"new_val\", \"cause_name\", \"cause_ent\", \"cause_pk\", \"payload_index\") SELECT $1::bigint, $2::integer, \{ent_lit}, u._row_id, '_reached_cause', NULL::text, \{st_lit}, \{cname_lit}, \{cent_lit}, \{rs.cause_pk_sql}, \{rs.payload_index}::integer FROM upd AS u WHERE \{old_st} IS DISTINCT FROM \{new_st} AND \{new_st} = \{st_lit})",
    )
  }
  // Interleave inline `ivm_ctes` and `kp_ctes` strictly in `G_tbl` `host_lock_order` (`DEF-C47-02`)
  let merged_inline : Array[(String, Bool, Int32)] = []
  for i = 0; i < ivm_ctes.length(); i = i + 1 {
    let hent = if i < ivm_host_entities.length() {
      ivm_host_entities[i]
    } else {
      ""
    }
    merged_inline.push((hent, false, i))
  }
  for k = 0; k < kp_ctes.length(); k = k + 1 {
    let kent = if k < kp_host_entities.length() {
      kp_host_entities[k]
    } else {
      ""
    }
    merged_inline.push((kent, true, k))
  }
  merged_inline.sort_by(fn(a, b) {
    let oa = host_lock_order.get(a.0).unwrap_or(999999)
    let ob = host_lock_order.get(b.0).unwrap_or(999999)
    let c = oa.compare(ob)
    if c != 0 {
      c
    } else {
      let c2 = a.0.lexical_compare(b.0)
      if c2 != 0 {
        c2
      } else if a.1 == b.1 {
        a.2.compare(b.2)
      } else if a.1 {
        1
      } else {
        -1
      }
    }
  })
  for ek_cte in ext_key_ctes {
    buf.write_string(", ")
    buf.write_string(ek_cte)
  }
  for item in merged_inline {
    buf.write_string(", ")
    if item.1 {
      buf.write_string(kp_ctes[item.2])
    } else {
      buf.write_string(ivm_ctes[item.2])
    }
  }
  let has_old_watch = return_old_watch_cols.length() > 0 ||
    ivm_has_old_watch_json
  let upd_old_watch_expr = build_old_watch_json_sql_for_upd(
    return_old_watch_cols,
  )
  buf.write_string(" SELECT u._row_id, u._new_ver")
  match return_state_col_idx {
    Some(si) =>
      buf.write_string(
        ", u._old_\{si}::text AS _old_st, u._new_\{si}::text AS _new_st",
      )
    None => ()
  }
  match return_cause_pk_sql {
    Some(csql) => buf.write_string(", (\{csql})::text AS _cause_pk")
    None => ()
  }
  if ivm_host_entities.length() == 0 &&
    ext_key_tags.length() == 0 &&
    kp_host_entities.length() == 0 {
    if has_old_watch {
      buf.write_string(", \{upd_old_watch_expr} AS _old_watch_json")
    }
    buf.write_string(" FROM upd AS u ORDER BY u._row_id COLLATE \"C\" ASC")
  } else {
    buf.write_string(", NULL::text AS _ivm_host_ent")
    if has_old_watch {
      buf.write_string(", \{upd_old_watch_expr} AS _old_watch_json")
    }
    buf.write_string(" FROM upd AS u")
    for e_idx = 0; e_idx < ext_key_tags.length(); e_idx = e_idx + 1 {
      let tag_lit = quote_pg_literal(ext_key_tags[e_idx])
      buf.write_string(" UNION ALL SELECT _ek._row_id, 0::bigint")
      match return_state_col_idx {
        Some(_) => buf.write_string(", NULL::text, NULL::text")
        None => ()
      }
      match return_cause_pk_sql {
        Some(_) => buf.write_string(", NULL::text")
        None => ()
      }
      buf.write_string(", \{tag_lit}::text AS _ivm_host_ent")
      if has_old_watch {
        buf.write_string(", NULL::text AS _old_watch_json")
      }
      buf.write_string(" FROM ext_k_\{e_idx} AS _ek")
    }
    for item in merged_inline {
      if !item.1 {
        let h_idx = item.2
        let host_lit = quote_pg_literal(ivm_host_entities[h_idx])
        buf.write_string(" UNION ALL SELECT _h._row_id, _h._new_ver")
        match return_state_col_idx {
          Some(_) => buf.write_string(", NULL::text, NULL::text")
          None => ()
        }
        match return_cause_pk_sql {
          Some(_) => buf.write_string(", NULL::text")
          None => ()
        }
        buf.write_string(", \{host_lit}::text AS _ivm_host_ent")
        if has_old_watch {
          if ivm_has_old_watch_json {
            buf.write_string(", _h._old_watch_json AS _old_watch_json")
          } else {
            buf.write_string(", NULL::text AS _old_watch_json")
          }
        }
        buf.write_string(" FROM ivm_u_\{h_idx} AS _h")
      } else {
        let k_idx = item.2
        let live_lit = quote_pg_literal("_kp:\{kp_host_entities[k_idx]}")
        let born_lit = quote_pg_literal("_kp_born:\{kp_host_entities[k_idx]}")
        let dead_lit = quote_pg_literal("_kp_dead:\{kp_host_entities[k_idx]}")
        buf.write_string(" UNION ALL SELECT _kp._row_id, _kp._new_ver")
        match return_state_col_idx {
          Some(_) => buf.write_string(", NULL::text, NULL::text")
          None => ()
        }
        match return_cause_pk_sql {
          Some(_) => buf.write_string(", NULL::text")
          None => ()
        }
        buf.write_string(
          ", (CASE WHEN _kp._kp_mult <= 0 THEN \{dead_lit}::text WHEN _kp._is_born THEN \{born_lit}::text ELSE \{live_lit}::text END) AS _ivm_host_ent",
        )
        if has_old_watch {
          if ivm_has_old_watch_json {
            buf.write_string(", _kp._old_watch_json AS _old_watch_json")
          } else {
            buf.write_string(", NULL::text AS _old_watch_json")
          }
        }
        buf.write_string(" FROM kp_u_\{k_idx} AS _kp")
      }
    }
    buf.write_string(" ORDER BY _ivm_host_ent NULLS FIRST, _row_id ASC")
  }
  SqlPlanOp::SetUpdateWithChange(entity=spec.name(), sql=buf.to_string())
}

///|
/// Helper: builds `RETURNING OLD.*` and non-Secret / non-Personal non-derived column `_Change_`
/// projection values for physical row deletion (`old_val = OLD.<col>::text, new_val = NULL`,
/// skipping `Personal`, `Secret`, and `SecretPersonal`, `F-06` + `R3-A-01`).
fn build_full_delete_returning_and_change_values(
  cols : ReadOnlyArray[@ontology.ColumnDecl],
  alias_prefix : String,
) -> (String, String) {
  let ret_del = StringBuilder()
  let vals_del = StringBuilder()
  ret_del.write_string("OLD.\"id\" AS _row_id, OLD.\"_version\" AS _new_ver")
  let mut chg_count = 0
  for i = 0; i < cols.length(); i = i + 1 {
    let c = cols[i]
    let q = quote_pg_ident(c.name)
    let lit = quote_pg_literal(c.name)
    let old_col = "_old_\{i}"
    ret_del.write_string(", OLD.\{q} AS \{old_col}")
    let skip_change = match c.sensitivity {
      @ontology.FieldSensitivity::Secret
      | @ontology.FieldSensitivity::Personal(..)
      | @ontology.FieldSensitivity::SecretPersonal(..) => true
      @ontology.FieldSensitivity::Public => false
    }
    if !skip_change {
      if chg_count > 0 {
        vals_del.write_string(", ")
      }
      vals_del.write_string("(\{lit}, \{alias_prefix}.\{old_col}::text)")
      chg_count = chg_count + 1
    }
  }
  (ret_del.to_string(), vals_del.to_string())
}

///|
/// Compiles a single-table set `DELETE ... RETURNING OLD.*` + `_Change_` op (`F-06`, `D-06.1`),
/// optionally embedding cross-table negative IVM delta CTEs (`GroupAggregate`, `KeyedProjection`)
/// and `Extremum` old-key extraction CTEs so the entire delete + IVM layer runs in `O(1)` SQL.
/// When `spec.record_changes()` is true and the entity declares any non-derived `Personal` or
/// `SecretPersonal` column, embeds an in-statement `scrub_chg_ids` + `scrub_chg` CTE pair using
/// `idx__Change__entity_row` (`ORDER BY _c."seq" ASC FOR UPDATE`, `0 Seq Scan`) to clear prior
/// personal `_Change_` history for the deleted rows (`R3-A-01`, `L-03`).
/// When the entity declares `is_blob_ref == true` columns, projects their `OLD.<col>::text` values
/// as trailing columns on the `del` rows (`NULL::text` on `UNION ALL` branches, `0` new `SqlPlanOp`).
/// Bound params: `$1` = `tx_id`, `$2` = `layer`, plus any `$3+` referenced by `where_sql` / `pre_ctes`.
pub fn compile_set_delete_with_change_op(
  spec : @ontology.EntitySpec,
  where_sql : String,
  pre_ctes~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  using_clause_sql~ : String = "",
  ivm_ctes~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  ivm_host_entities~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  ext_key_ctes~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  ext_key_tags~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  kp_ctes~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  kp_host_entities~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  host_lock_order~ : Map[String, Int32] = Map([]),
  return_old_cols~ : ReadOnlyArray[(String, Int32)] = ReadOnlyArray::from_array([],
  ),
  ivm_has_old_watch_json~ : Bool = false,
) -> SqlPlanOp {
  let cols = non_derived_columns(spec)
  let tbl = quote_pg_ident(spec.name())
  let ent_lit = quote_pg_literal(spec.name())
  let (ret_del, vals_del) = build_full_delete_returning_and_change_values(
    cols, "u",
  )
  let personal_col_lits : Array[String] = []
  let blob_ref_col_indices : Array[Int32] = []
  for i = 0; i < cols.length(); i = i + 1 {
    let c = cols[i]
    match c.sensitivity {
      @ontology.FieldSensitivity::Personal(..) =>
        personal_col_lits.push(quote_pg_literal(c.name))
      @ontology.FieldSensitivity::Public
      | @ontology.FieldSensitivity::Secret
      | @ontology.FieldSensitivity::SecretPersonal(..) => ()
    }
    if c.is_blob_ref {
      blob_ref_col_indices.push(i)
    }
  }

  let buf = StringBuilder()
  buf.write_string("WITH ")
  for i = 0; i < pre_ctes.length(); i = i + 1 {
    buf.write_string(pre_ctes[i])
    buf.write_string(", ")
  }
  buf.write_string("del AS (DELETE FROM \{tbl} AS t")
  if using_clause_sql.length() > 0 {
    buf.write_string(" ")
    buf.write_string(using_clause_sql)
  }
  buf.write_string(" WHERE (\{where_sql}) RETURNING \{ret_del})")
  if spec.record_changes() && vals_del.length() > 0 {
    buf.write_string(
      ", chg AS (INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"old_val\", \"new_val\") SELECT $1::bigint, $2::integer, \{ent_lit}, u._row_id, c.col_name, c.old_val, NULL::text FROM del AS u CROSS JOIN LATERAL (VALUES \{vals_del}) AS c(col_name, old_val) WHERE c.old_val IS NOT NULL)",
    )
  } else {
    buf.write_string(
      ", _noop_chg AS (SELECT $1::bigint AS _tx, $2::integer AS _ly WHERE FALSE)",
    )
  }
  if spec.record_changes() && personal_col_lits.length() > 0 {
    let pcol_arr = StringBuilder()
    for pi = 0; pi < personal_col_lits.length(); pi = pi + 1 {
      if pi > 0 {
        pcol_arr.write_string(", ")
      }
      pcol_arr.write_string(personal_col_lits[pi])
    }
    buf.write_string(
      ", scrub_chg_ids AS MATERIALIZED (SELECT _c.\"seq\" FROM \"_Change_\" AS _c WHERE _c.\"entity\" = \{ent_lit} AND _c.\"row_id\" = ANY(ARRAY(SELECT _d._row_id FROM del AS _d)) AND _c.\"col_name\" = ANY(ARRAY[\{pcol_arr.to_string()}]::text[]) ORDER BY _c.\"seq\" ASC FOR UPDATE), scrub_chg AS (UPDATE \"_Change_\" AS _sc SET \"old_val\" = NULL, \"new_val\" = NULL, \"subject_id\" = NULL FROM scrub_chg_ids AS _sk WHERE _sc.\"seq\" = _sk.\"seq\")",
    )
  }

  let merged_inline : Array[(String, Bool, Int32)] = []
  for i = 0; i < ivm_ctes.length(); i = i + 1 {
    let hent = if i < ivm_host_entities.length() {
      ivm_host_entities[i]
    } else {
      ""
    }
    merged_inline.push((hent, false, i))
  }
  for k = 0; k < kp_ctes.length(); k = k + 1 {
    let kent = if k < kp_host_entities.length() {
      kp_host_entities[k]
    } else {
      ""
    }
    merged_inline.push((kent, true, k))
  }
  merged_inline.sort_by(fn(a, b) {
    let oa = host_lock_order.get(a.0).unwrap_or(999999)
    let ob = host_lock_order.get(b.0).unwrap_or(999999)
    let c = oa.compare(ob)
    if c != 0 {
      c
    } else {
      let c2 = a.0.lexical_compare(b.0)
      if c2 != 0 {
        c2
      } else if a.1 == b.1 {
        a.2.compare(b.2)
      } else if a.1 {
        1
      } else {
        -1
      }
    }
  })
  for ek_cte in ext_key_ctes {
    buf.write_string(", ")
    buf.write_string(ek_cte)
  }
  for item in merged_inline {
    buf.write_string(", ")
    if item.1 {
      buf.write_string(kp_ctes[item.2])
    } else {
      buf.write_string(ivm_ctes[item.2])
    }
  }

  let has_old_watch = return_old_cols.length() > 0 || ivm_has_old_watch_json
  let del_old_json_expr = build_old_watch_json_sql_for_upd(return_old_cols)
  buf.write_string(" SELECT u._row_id, u._new_ver")
  if ivm_host_entities.length() == 0 &&
    ext_key_tags.length() == 0 &&
    kp_host_entities.length() == 0 {
    if has_old_watch {
      buf.write_string(", \{del_old_json_expr} AS _old_watch_json")
    }
    for bi in blob_ref_col_indices {
      buf.write_string(", u._old_\{bi}::text")
    }
    buf.write_string(" FROM del AS u ORDER BY u._row_id COLLATE \"C\" ASC")
  } else {
    buf.write_string(", NULL::text AS _ivm_host_ent")
    if has_old_watch {
      buf.write_string(", \{del_old_json_expr} AS _old_watch_json")
    }
    for bi in blob_ref_col_indices {
      buf.write_string(", u._old_\{bi}::text")
    }
    buf.write_string(" FROM del AS u")
    for e_idx = 0; e_idx < ext_key_tags.length(); e_idx = e_idx + 1 {
      let tag_lit = quote_pg_literal(ext_key_tags[e_idx])
      buf.write_string(
        " UNION ALL SELECT _ek._row_id, 0::bigint, \{tag_lit}::text AS _ivm_host_ent",
      )
      if has_old_watch {
        buf.write_string(", NULL::text AS _old_watch_json")
      }
      for _bi in blob_ref_col_indices {
        buf.write_string(", NULL::text")
      }
      buf.write_string(" FROM ext_k_\{e_idx} AS _ek")
    }
    for item in merged_inline {
      if !item.1 {
        let h_idx = item.2
        let host_lit = quote_pg_literal(ivm_host_entities[h_idx])
        buf.write_string(
          " UNION ALL SELECT _h._row_id, _h._new_ver, \{host_lit}::text AS _ivm_host_ent",
        )
        if has_old_watch {
          if ivm_has_old_watch_json {
            buf.write_string(", _h._old_watch_json AS _old_watch_json")
          } else {
            buf.write_string(", NULL::text AS _old_watch_json")
          }
        }
        for _bi in blob_ref_col_indices {
          buf.write_string(", NULL::text")
        }
        buf.write_string(" FROM ivm_u_\{h_idx} AS _h")
      } else {
        let k_idx = item.2
        let live_lit = quote_pg_literal("_kp:\{kp_host_entities[k_idx]}")
        let born_lit = quote_pg_literal("_kp_born:\{kp_host_entities[k_idx]}")
        let dead_lit = quote_pg_literal("_kp_dead:\{kp_host_entities[k_idx]}")
        buf.write_string(
          " UNION ALL SELECT _kp._row_id, _kp._new_ver, (CASE WHEN _kp._kp_mult <= 0 THEN \{dead_lit}::text WHEN _kp._is_born THEN \{born_lit}::text ELSE \{live_lit}::text END) AS _ivm_host_ent",
        )
        if has_old_watch {
          if ivm_has_old_watch_json {
            buf.write_string(", _kp._old_watch_json AS _old_watch_json")
          } else {
            buf.write_string(", NULL::text AS _old_watch_json")
          }
        }
        for _bi in blob_ref_col_indices {
          buf.write_string(", NULL::text")
        }
        buf.write_string(" FROM kp_u_\{k_idx} AS _kp")
      }
    }
    buf.write_string(" ORDER BY _ivm_host_ent NULLS FIRST, _row_id ASC")
  }
  SqlPlanOp::SetDeleteWithChange(entity=spec.name(), sql=buf.to_string())
}

///|
/// Compiles a pure set-birth `WITH ins AS (INSERT ... RETURNING ...) INSERT INTO "_Change_"` op (D-04.2),
/// optionally embedding cross-table single-FK `Count`/`Sum` delta IVM CTEs directly in the `WITH`.
/// Bound params: `$1` = `tx_id`, `$2` = `layer`, `$3` = `row_ids` (`text[]`), `$4..$(3+K)` = typed column arrays.
pub fn compile_set_birth_with_change_op(
  spec : @ontology.EntitySpec,
  ivm_ctes~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  ivm_host_entities~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  kp_ctes~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  kp_host_entities~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
  host_lock_order~ : Map[String, Int32] = Map([]),
  return_state_col_idx~ : Int32? = None,
  ivm_has_old_watch_json~ : Bool = false,
) -> SqlPlanOp {
  let cols = non_derived_columns(spec)
  let k = cols.length()
  let tbl = quote_pg_ident(spec.name())
  let ent_lit = quote_pg_literal(spec.name())
  let (ret_ins, vals_ins, _, _) = build_full_returning_and_change_values(
    cols, "u",
  )

  let buf = StringBuilder()
  buf.write_string("WITH ins AS (INSERT INTO \{tbl} (\"id\"")
  for c in cols {
    buf.write_string(", ")
    buf.write_string(quote_pg_ident(c.name))
  }
  buf.write_string(") SELECT b.row_id")
  for i = 0; i < k; i = i + 1 {
    buf.write_string(", ")
    buf.write_string(pg_cast_from_array_elem("b.c\{i}", cols[i].value_type))
  }
  buf.write_string(" FROM UNNEST($3::text[]")
  for i = 0; i < k; i = i + 1 {
    let p_idx = 4 + i
    let arr_ty = pg_array_type(cols[i].value_type)
    buf.write_string(", $\{p_idx}::\{arr_ty}")
  }
  buf.write_string(") AS b(row_id")
  for i = 0; i < k; i = i + 1 {
    buf.write_string(", c\{i}")
  }
  buf.write_string(") RETURNING \{ret_ins})")
  if spec.record_changes() && vals_ins.length() > 0 {
    buf.write_string(
      ", chg AS (INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"old_val\", \"new_val\") SELECT $1::bigint, $2::integer, \{ent_lit}, u._row_id, c.col_name, NULL::text, c.new_val FROM ins AS u CROSS JOIN LATERAL (VALUES \{vals_ins}) AS c(col_name, new_val) WHERE c.new_val IS NOT NULL)",
    )
  } else {
    buf.write_string(
      ", _noop_chg AS (SELECT $1::bigint AS _tx, $2::integer AS _ly WHERE FALSE)",
    )
  }
  let merged_inline : Array[(String, Bool, Int32)] = []
  for i = 0; i < ivm_ctes.length(); i = i + 1 {
    let hent = if i < ivm_host_entities.length() {
      ivm_host_entities[i]
    } else {
      ""
    }
    merged_inline.push((hent, false, i))
  }
  for k = 0; k < kp_ctes.length(); k = k + 1 {
    let kent = if k < kp_host_entities.length() {
      kp_host_entities[k]
    } else {
      ""
    }
    merged_inline.push((kent, true, k))
  }
  merged_inline.sort_by(fn(a, b) {
    let oa = host_lock_order.get(a.0).unwrap_or(999999)
    let ob = host_lock_order.get(b.0).unwrap_or(999999)
    let c = oa.compare(ob)
    if c != 0 {
      c
    } else {
      let c2 = a.0.lexical_compare(b.0)
      if c2 != 0 {
        c2
      } else if a.1 == b.1 {
        a.2.compare(b.2)
      } else if a.1 {
        1
      } else {
        -1
      }
    }
  })
  for item in merged_inline {
    buf.write_string(", ")
    if item.1 {
      buf.write_string(kp_ctes[item.2])
    } else {
      buf.write_string(ivm_ctes[item.2])
    }
  }
  buf.write_string(" SELECT u._row_id, u._new_ver")
  match return_state_col_idx {
    Some(si) => buf.write_string(", u._new_\{si}::text AS _new_st")
    None => ()
  }
  if ivm_host_entities.length() == 0 && kp_host_entities.length() == 0 {
    buf.write_string(" FROM ins AS u ORDER BY u._row_id COLLATE \"C\" ASC")
  } else {
    buf.write_string(", NULL::text AS _ivm_host_ent")
    if ivm_has_old_watch_json {
      buf.write_string(", NULL::text AS _old_watch_json")
    }
    buf.write_string(" FROM ins AS u")
    for item in merged_inline {
      if !item.1 {
        let h_idx = item.2
        let host_lit = quote_pg_literal(ivm_host_entities[h_idx])
        buf.write_string(" UNION ALL SELECT _h._row_id, _h._new_ver")
        match return_state_col_idx {
          Some(_) => buf.write_string(", NULL::text")
          None => ()
        }
        buf.write_string(", \{host_lit}::text AS _ivm_host_ent")
        if ivm_has_old_watch_json {
          buf.write_string(", _h._old_watch_json AS _old_watch_json")
        }
        buf.write_string(" FROM ivm_u_\{h_idx} AS _h")
      } else {
        let k_idx = item.2
        let live_lit = quote_pg_literal("_kp:\{kp_host_entities[k_idx]}")
        let born_lit = quote_pg_literal("_kp_born:\{kp_host_entities[k_idx]}")
        let dead_lit = quote_pg_literal("_kp_dead:\{kp_host_entities[k_idx]}")
        buf.write_string(" UNION ALL SELECT _kp._row_id, _kp._new_ver")
        match return_state_col_idx {
          Some(_) => buf.write_string(", NULL::text")
          None => ()
        }
        buf.write_string(
          ", (CASE WHEN _kp._kp_mult <= 0 THEN \{dead_lit}::text WHEN _kp._is_born THEN \{born_lit}::text ELSE \{live_lit}::text END) AS _ivm_host_ent",
        )
        if ivm_has_old_watch_json {
          buf.write_string(", _kp._old_watch_json AS _old_watch_json")
        }
        buf.write_string(" FROM kp_u_\{k_idx} AS _kp")
      }
    }
    buf.write_string(" ORDER BY _ivm_host_ent NULLS FIRST, _row_id ASC")
  }
  SqlPlanOp::SetBirthWithChange(entity=spec.name(), sql=buf.to_string())
}

///|
/// A member of a cross-table `WAR` cycle compiled into sibling CTEs inside ONE `WITH` statement (D-04.2).
#derive(Eq, Debug)
pub(all) struct WarCycleTableUpdate {
  spec : @ontology.EntitySpec
  branches : ReadOnlyArray[SetBranchSpec]
}

///|
/// Compiles a cross-table `WAR` mutual read-write cycle into sibling data-modifying CTEs
/// within a SINGLE top-level PostgreSQL 18 `WITH` statement so every table update reads
/// the exact same statement-start MVCC snapshot `s0` (Scenario 17).
/// Bound params: `$1` = `tx_id`, `$2` = `layer`.
pub fn compile_war_sibling_cte_op(
  members : ReadOnlyArray[WarCycleTableUpdate],
  member_additive_branches~ : ReadOnlyArray[ReadOnlyArray[SetBranchSpec]] = ReadOnlyArray::from_array([],
  ),
  valid_from_checks~ : ReadOnlyArray[(Int32, Int32, ReadOnlyArray[String])] = ReadOnlyArray::from_array([],
  ),
  valid_from_check_guards~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
) -> SqlPlanOp {
  let entities : Array[String] = []
  let buf = StringBuilder()
  buf.write_string("WITH ")
  let chg_selects : Array[String] = []
  let ret_selects : Array[String] = []

  for idx = 0; idx < members.length(); idx = idx + 1 {
    let m = members[idx]
    let m_add_brs : ReadOnlyArray[SetBranchSpec] = if idx <
      member_additive_branches.length() {
      member_additive_branches[idx]
    } else {
      ReadOnlyArray::from_array([])
    }
    entities.push(m.spec.name())
    let cols = non_derived_columns(m.spec)
    let tbl = quote_pg_ident(m.spec.name())
    let ent_lit = quote_pg_literal(m.spec.name())
    let cte_name = "upd_\{idx}"
    let (_, _, ret_upd, vals_upd) = build_full_returning_and_change_values(
      cols, "u",
    )
    if idx > 0 {
      buf.write_string(", ")
    }
    buf.write_string(
      "\{cte_name} AS (UPDATE \{tbl} AS t SET \"_version\" = t.\"_version\" + 1",
    )
    for c in cols {
      let mut has_set = false
      for br in m.branches {
        for assign in br.col_assignments {
          if assign.0 == c.name {
            has_set = true
          }
        }
      }
      let add_pairs : Array[(String, String)] = []
      for abr in m_add_brs {
        for assign in abr.col_assignments {
          if assign.0 == c.name {
            add_pairs.push((abr.predicate_sql, assign.1))
          }
        }
      }
      if has_set || add_pairs.length() > 0 {
        let q = quote_pg_ident(c.name)
        buf.write_string(", \{q} = CASE")
        for br in m.branches {
          for assign in br.col_assignments {
            if assign.0 == c.name {
              buf.write_string(" WHEN (\{br.predicate_sql}) THEN (\{assign.1})")
            }
          }
        }
        append_additive_col_sum_sql(buf, q, add_pairs)
        buf.write_string(" ELSE t.\{q} END")
      }
    }
    buf.write_string(" WHERE ")
    if m.branches.length() == 0 && m_add_brs.length() == 0 {
      buf.write_string("FALSE")
    } else {
      let mut wrote_any = false
      for b_i = 0; b_i < m.branches.length(); b_i = b_i + 1 {
        if wrote_any {
          buf.write_string(" OR ")
        }
        buf.write_string("(\{m.branches[b_i].predicate_sql})")
        wrote_any = true
      }
      for a_i = 0; a_i < m_add_brs.length(); a_i = a_i + 1 {
        if wrote_any {
          buf.write_string(" OR ")
        }
        buf.write_string("(\{m_add_brs[a_i].predicate_sql})")
        wrote_any = true
      }
    }
    buf.write_string(" RETURNING \{ret_upd}")
    for vfc_i = 0; vfc_i < valid_from_checks.length(); vfc_i = vfc_i + 1 {
      let (m_idx, _, vfs) = valid_from_checks[vfc_i]
      if m_idx == idx &&
        vfs.length() > 0 &&
        vfc_i < valid_from_check_guards.length() &&
        valid_from_check_guards[vfc_i].length() > 0 {
        buf.write_string(
          ", ((\{valid_from_check_guards[vfc_i]}) IS TRUE) AS _vf_req_\{vfc_i}",
        )
      }
    }
    buf.write_string(")")
    if m.spec.record_changes() && vals_upd.length() > 0 {
      chg_selects.push(
        "SELECT $1::bigint, $2::integer, \{ent_lit}, u._row_id, c.col_name, c.old_val, c.new_val FROM \{cte_name} AS u CROSS JOIN LATERAL (VALUES \{vals_upd}) AS c(col_name, old_val, new_val) WHERE c.old_val IS DISTINCT FROM c.new_val",
      )
    }
    ret_selects.push(
      "SELECT \{ent_lit} AS _entity, _row_id, _new_ver FROM \{cte_name}",
    )
  }

  if chg_selects.length() > 0 {
    buf.write_string(
      ", chg AS (INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"old_val\", \"new_val\") ",
    )
    for i = 0; i < chg_selects.length(); i = i + 1 {
      if i > 0 {
        buf.write_string(" UNION ALL ")
      }
      buf.write_string(chg_selects[i])
    }
    buf.write_string(")")
  } else {
    buf.write_string(
      ", _noop_chg AS (SELECT $1::bigint AS _tx, $2::integer AS _ly WHERE FALSE)",
    )
  }

  for vfc_i = 0; vfc_i < valid_from_checks.length(); vfc_i = vfc_i + 1 {
    let (m_idx, col_idx, vfs) = valid_from_checks[vfc_i]
    if vfs.length() > 0 {
      let in_buf = StringBuilder()
      for vi = 0; vi < vfs.length(); vi = vi + 1 {
        if vi > 0 {
          in_buf.write_string(", ")
        }
        in_buf.write_string(quote_pg_literal(vfs[vi]))
      }
      let guard_prefix = if vfc_i < valid_from_check_guards.length() &&
        valid_from_check_guards[vfc_i].length() > 0 {
        "u._vf_req_\{vfc_i} AND "
      } else {
        ""
      }
      ret_selects.push(
        "SELECT '_vf_viol' AS _entity, u._row_id, 0::bigint AS _new_ver FROM upd_\{m_idx} AS u WHERE \{guard_prefix}(u._old_\{col_idx} IS NULL OR u._old_\{col_idx} NOT IN (\{in_buf.to_string()}))",
      )
    }
  }

  buf.write_string(" ")
  for i = 0; i < ret_selects.length(); i = i + 1 {
    if i > 0 {
      buf.write_string(" UNION ALL ")
    }
    buf.write_string(ret_selects[i])
  }
  SqlPlanOp::CrossTableWarSiblingCte(
    entities=ReadOnlyArray::from_array(entities),
    sql=buf.to_string(),
  )
}

///|
/// Compiles `O(1)` batched `UNNEST` Rule-6 `_DispatchReached_` insertion SQL (primary genuine state entry).
/// Bound params: `$1` = `tx_id` (`bigint`), `$2` = `transition_names` (`text[]`),
/// `$3` = `entities` (`text[]`), `$4` = `row_ids` (`text[]`), `$5` = `target_states` (`text[]`).
pub fn compile_record_reached_op() -> SqlPlanOp {
  SqlPlanOp::RecordReachedCause(
    sql="INSERT INTO \"_DispatchReached_\" (\"tx_id\", \"transition_name\", \"entity\", \"row_id\", \"target_state\") SELECT $1::bigint, v.tname, v.ent, v.rid, v.tst FROM UNNEST($2::text[], $3::text[], $4::text[], $5::text[]) AS v(tname, ent, rid, tst) ON CONFLICT DO NOTHING",
  )
}

///|
/// Compiles `O(1)` batched `UNNEST` Rule-6 occurrence-level cause `_Change_` recording SQL (`col_name = '_reached_cause'`).
/// Bound params: `$1` = `tx_id` (`bigint`), `$2` = `layer` (`integer`),
/// `$3` = `entities` (`text[]`), `$4` = `row_ids` (`text[]`), `$5` = `target_states` (`text[]`),
/// `$6` = `cause_names` (`text[]`), `$7` = `cause_ents` (`text[]`), `$8` = `cause_pks` (`text[]`),
/// `$9` = `payload_indices` (`integer[]`).
pub fn compile_record_reached_cause_change_sql() -> String {
  "INSERT INTO \"_Change_\" (\"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"old_val\", \"new_val\", \"cause_name\", \"cause_ent\", \"cause_pk\", \"payload_index\") SELECT $1::bigint, $2::integer, v.ent, v.rid, '_reached_cause', NULL::text, v.tst, v.cname, v.cent, v.cpk, v.pidx FROM UNNEST($3::text[], $4::text[], $5::text[], $6::text[], $7::text[], $8::text[], $9::integer[]) AS v(ent, rid, tst, cname, cent, cpk, pidx)"
}

///|
/// Compiles transaction-end `_DispatchReached_` cleanup SQL (fixed 1 statement per tx).
pub fn compile_cleanup_dispatch_reached_op() -> SqlPlanOp {
  SqlPlanOp::CleanupDispatchReached(
    sql="DELETE FROM \"_DispatchReached_\" WHERE \"tx_id\" = $1::bigint",
  )
}

///|
/// Compiles pre-commit deferred constraint check SQL (`SET CONSTRAINTS ALL IMMEDIATE`).
pub fn compile_enforce_deferred_constraints_op() -> SqlPlanOp {
  SqlPlanOp::EnforceDeferredConstraints(sql="SET CONSTRAINTS ALL IMMEDIATE")
}
