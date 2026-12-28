///|
/// Compiles the `O3` locked lookup in `"_Idempotency_"` executed STRICTLY AFTER caller policy
/// verification and BEFORE any private business-state inspection (`D-09.2` O3).
/// Bound params: `$1` = `interaction_name`, `$2` = `idempotency_key`, `$3` = `caller_id`.
pub fn compile_idempotency_lookup_op() -> SqlPlanOp {
  SqlPlanOp::IdempotencyLookup(
    sql="SELECT \"payload_sha256\", \"outcome_json\" FROM \"_Idempotency_\" WHERE \"interaction_name\" = $1::text AND \"idempotency_key\" = $2::text AND \"caller_id\" = $3::text FOR UPDATE",
  )
}

///|
/// Compiles the `O3` atomic in-transaction idempotency record insert into `"_Idempotency_"`.
/// Bound params: `$1` = `interaction_name`, `$2` = `idempotency_key`, `$3` = `caller_id`,
/// `$4` = `payload_sha256`, `$5` = `subject_id`, `$6` = `outcome_json`, `$7` = `created_at_ms`,
/// `$8` = `subject_refs` (`text[]`, canonical `"<subject_entity>:<subject_id>"` tags).
pub fn compile_idempotency_record_op() -> SqlPlanOp {
  SqlPlanOp::IdempotencyRecord(
    sql="INSERT INTO \"_Idempotency_\" (\"interaction_name\", \"idempotency_key\", \"caller_id\", \"payload_sha256\", \"subject_id\", \"outcome_json\", \"created_at_ms\", \"subject_refs\") VALUES ($1::text, $2::text, $3::text, $4::text, $5::text, $6::text, $7::bigint, $8::text[]) ON CONFLICT (\"interaction_name\", \"idempotency_key\", \"caller_id\") DO NOTHING",
  )
}

///|
/// Compiles the subject tombstone lock statement that acquires an exclusive row lock on the
/// subject row and sets `"_erased" = TRUE` in a single atomic statement (`D-09.3`).
/// Bound params: `$1` = `subject_id`.
pub fn compile_subject_tombstone_lock_op(entity : String) -> SqlPlanOp {
  let tbl = quote_pg_ident(entity)
  SqlPlanOp::SubjectTombstoneLock(
    entity~,
    sql="UPDATE \{tbl} SET \"_erased\" = TRUE, \"_version\" = \"_version\" + 1 WHERE \"id\" = $1::text RETURNING \"id\", \"_erased\", \"_version\"",
  )
}

///|
/// Compiles the ordered `FOR SHARE` subject-erasure guard check used during write dispatch
/// to deterministically serialize concurrent/late writes against `Engine::erase_subject` (`D-09.3`).
/// Bound params: `$1` = `subject_ids` (`text[]`).
pub fn compile_subject_erased_guard_check_op(entity : String) -> SqlPlanOp {
  let tbl = quote_pg_ident(entity)
  SqlPlanOp::SubjectErasedGuardCheck(
    entity~,
    sql="SELECT s.\"id\", s.\"_erased\" FROM \{tbl} AS s WHERE s.\"id\" = ANY($1::text[]) ORDER BY s.\"id\" COLLATE \"C\" ASC FOR SHARE",
  )
}

///|
/// Produces a type-safe anonymized SQL literal for a `Personal` column (`NULL` when nullable,
/// safe non-PII sentinel matching PostgreSQL column type when `NOT NULL`).
fn anonymized_value_sql(col : @ontology.ColumnDecl) -> String {
  if col.nullable {
    return "NULL"
  }
  match col.value_type {
    @ontology.ColumnValueType::Text => "'[ERASED]'::text"
    @ontology.ColumnValueType::Int64 | @ontology.ColumnValueType::TimestampMs =>
      "0::bigint"
    @ontology.ColumnValueType::Bool => "FALSE"
    @ontology.ColumnValueType::Decimal(precision~, scale~) =>
      "0::NUMERIC(\{precision}, \{scale})"
    @ontology.ColumnValueType::Bytes => "''::bytea"
    @ontology.ColumnValueType::Json => "'{}'::jsonb"
    @ontology.ColumnValueType::Vector(..) => "NULL"
  }
}

///|
/// Builds an indexed predicate matching rows of `alias` belonging to subject `$1::text`
/// via `path_hops` (`O(1)` SQL, 1 parameter `$1`, `0 Seq Scan` across all hop counts,
/// supporting both `parent_ref_col == "id"` and non-PK unique `parent_ref_col != "id"`).
fn build_subject_match_where_sql(
  alias_name : String,
  path_hops : ReadOnlyArray[@plan.SubjectPathHop],
) -> String {
  if path_hops.length() == 0 {
    return "\{alias_name}.\"id\" = $1::text"
  }
  fn last_hop_match(cur_alias : String, h : @plan.SubjectPathHop) -> String {
    let fk = quote_pg_ident(h.fk_col)
    if h.parent_ref_col == "id" {
      "\{cur_alias}.\{fk} = $1::text"
    } else {
      let stbl = quote_pg_ident(h.to_entity)
      let pref = quote_pg_ident(h.parent_ref_col)
      "\{cur_alias}.\{fk} = (SELECT _hs.\{pref} FROM \{stbl} AS _hs WHERE _hs.\"id\" = $1::text)"
    }
  }
  if path_hops.length() == 1 {
    return last_hop_match(alias_name, path_hops[0])
  }
  // Multi-hop indexed chain: `alias."fk0" IN (SELECT _h1."pref0" FROM "to0" AS _h1 WHERE ...)`
  fn build_chain(idx : Int32, cur_alias : String) -> String {
    let h = path_hops[idx]
    if idx == path_hops.length() - 1 {
      last_hop_match(cur_alias, h)
    } else {
      let fk = quote_pg_ident(h.fk_col)
      let next_alias = "_eh\{idx + 1}"
      let next_tbl = quote_pg_ident(h.to_entity)
      let pref = quote_pg_ident(h.parent_ref_col)
      let inner = build_chain(idx + 1, next_alias)
      "\{cur_alias}.\{fk} IN (SELECT \{next_alias}.\{pref} FROM \{next_tbl} AS \{next_alias} WHERE \{inner})"
    }
  }
  build_chain(0, alias_name)
}

///|
/// Compiles a single set-level `UPDATE` anonymizing all `Personal` columns of one business
/// table owned by `subject_entity` (`O(1)` SQL, 1 parameter `$1::text`, `0 Seq Scan`, `D-09.3`).
pub fn compile_subject_erase_business_table_op(
  spec : @ontology.EntitySpec,
  target : @plan.SubjectErasureTarget,
) -> SqlPlanOp {
  let col_map : Map[String, @ontology.ColumnDecl] = Map([])
  for c in spec.columns() {
    col_map[c.name] = c
  }
  let tbl = quote_pg_ident(spec.name())
  let buf = StringBuilder()
  buf.write_string("UPDATE \{tbl} AS t SET \"_version\" = t.\"_version\" + 1")
  for cname in target.personal_cols {
    match col_map.get(cname) {
      Some(cdecl) => {
        let q = quote_pg_ident(cname)
        let anon = anonymized_value_sql(cdecl)
        buf.write_string(", \{q} = \{anon}")
      }
      None => ()
    }
  }
  let where_sql = build_subject_match_where_sql("t", target.path_hops)
  buf.write_string(" WHERE \{where_sql}")
  SqlPlanOp::SubjectEraseTable(entity=spec.name(), sql=buf.to_string())
}

///|
/// Collects ALL unique child/descendant entity ownership predicates (`(entity, where_sql_on_alias_e)`)
/// reachable from `erasure_plan.targets`, `erasure_plan.guarded_child_refs`, AND multi-hop
/// `erasure_plan.guarded_descendant_paths` (`DEF-C40-01`, `DEF-C45-01`).
/// Deduplicates by `(entity, where_sql)` (NOT by `entity` alone) so entities declaring multiple
/// distinct `subject_path`s (e.g., `buyer_id` and `seller_id`) keep every path intact.
fn collect_all_child_match_preds(
  erasure_plan : @plan.SubjectErasurePlan,
) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  let seen : Map[(String, String), Bool] = Map([])
  for tgt in erasure_plan.targets {
    if tgt.entity != erasure_plan.subject_entity {
      let pred = build_subject_match_where_sql("e", tgt.path_hops)
      let key = (tgt.entity, pred)
      if !seen.contains(key) {
        seen[key] = true
        out.push(key)
      }
    }
  }
  for hops in erasure_plan.guarded_descendant_paths {
    if hops.length() > 0 {
      let cent = hops[0].from_entity
      if cent != erasure_plan.subject_entity {
        let pred = build_subject_match_where_sql("e", hops)
        let key = (cent, pred)
        if !seen.contains(key) {
          seen[key] = true
          out.push(key)
        }
      }
    }
  }
  for gref in erasure_plan.guarded_child_refs {
    let (child_ent, fk_col, parent_ref_col) = gref
    if child_ent != erasure_plan.subject_entity {
      let pred = if parent_ref_col == "id" {
        "e.\{quote_pg_ident(fk_col)} = $1::text"
      } else {
        let stbl = quote_pg_ident(erasure_plan.subject_entity)
        let qpref = quote_pg_ident(parent_ref_col)
        "e.\{quote_pg_ident(fk_col)} = (SELECT _hs.\{qpref} FROM \{stbl} AS _hs WHERE _hs.\"id\" = $1::text)"
      }
      let key = (child_ent, pred)
      if !seen.contains(key) {
        seen[key] = true
        out.push(key)
      }
    }
  }
  out
}

///|
/// Compiles set-level indexed erasure of `"_Change_"` (`1` SQL, `1` param `$1::text`, `0 Seq Scan`).
pub fn compile_subject_erase_change_table_op(
  erasure_plan : @plan.SubjectErasurePlan,
) -> SqlPlanOp {
  let subj_lit = quote_pg_literal(erasure_plan.subject_entity)
  let buf = StringBuilder()
  buf.write_string(
    "WITH \"_chg_ids\" AS (SELECT c.\"seq\" FROM \"_Change_\" AS c WHERE c.\"subject_id\" = $1::text UNION SELECT c.\"seq\" FROM \"_Change_\" AS c WHERE c.\"entity\" = \{subj_lit} AND c.\"row_id\" = $1::text",
  )
  for pair in collect_all_child_match_preds(erasure_plan) {
    let (cent, where_e) = pair
    let ctbl = quote_pg_ident(cent)
    let clit = quote_pg_literal(cent)
    buf.write_string(
      " UNION SELECT c.\"seq\" FROM \{ctbl} AS e JOIN \"_Change_\" AS c ON c.\"entity\" = \{clit} AND c.\"row_id\" = e.\"id\" WHERE \{where_e}",
    )
  }
  buf.write_string(
    ") UPDATE \"_Change_\" AS c SET \"old_val\" = NULL, \"new_val\" = NULL, \"subject_id\" = NULL FROM \"_chg_ids\" AS t WHERE c.\"seq\" = t.\"seq\"",
  )
  SqlPlanOp::SubjectEraseTable(entity="_Change_", sql=buf.to_string())
}

///|
/// Compiles set-level indexed erasure of `"_Outbox_"` (`1` SQL, `1` param `$1::text`, `0 Seq Scan`).
pub fn compile_subject_erase_outbox_table_op(
  erasure_plan : @plan.SubjectErasurePlan,
) -> SqlPlanOp {
  let subj_lit = quote_pg_literal(erasure_plan.subject_entity)
  let buf = StringBuilder()
  buf.write_string(
    "WITH \"_ob_ids\" AS (SELECT o.\"id\" FROM \"_Outbox_\" AS o WHERE o.\"subject_id\" = $1::text UNION SELECT o.\"id\" FROM \"_Outbox_\" AS o WHERE o.\"source_entity\" = \{subj_lit} AND o.\"source_row_id\" = $1::text",
  )
  for pair in collect_all_child_match_preds(erasure_plan) {
    let (cent, where_e) = pair
    let ctbl = quote_pg_ident(cent)
    let clit = quote_pg_literal(cent)
    buf.write_string(
      " UNION SELECT o.\"id\" FROM \{ctbl} AS e JOIN \"_Outbox_\" AS o ON o.\"source_entity\" = \{clit} AND o.\"source_row_id\" = e.\"id\" WHERE \{where_e}",
    )
  }
  buf.write_string(
    ") UPDATE \"_Outbox_\" AS o SET \"payload_json\" = '{}', \"last_error\" = NULL, \"dedup_key\" = NULL, \"subject_id\" = NULL FROM \"_ob_ids\" AS t WHERE o.\"id\" = t.\"id\"",
  )
  SqlPlanOp::SubjectEraseTable(entity="_Outbox_", sql=buf.to_string())
}

///|
/// Compiles set-level indexed erasure of `"_Idempotency_"` (`1` SQL, `1` param `$1::text`, `0 Seq Scan`,
/// `DEF-C41-03`). 100% decoupled from optional `"_Change_"` table by matching:
/// 1. Direct `subject_id = $1::text` (`idx__Idempotency__subject_id`);
/// 2. Direct `caller_id = $1::text` (`idx__Idempotency__caller_id`);
/// 3. Multi-subject / admin / system / `record_changes=false` child dispatches via GIN-indexed
///    `subject_refs @> ARRAY['<subject_entity>:' || $1::text]::text[]` (`idx__Idempotency__subject_refs`).
pub fn compile_subject_erase_idempotency_table_op(
  erasure_plan : @plan.SubjectErasurePlan,
) -> SqlPlanOp {
  let subj_pfx = quote_pg_literal("\{erasure_plan.subject_entity}:")
  let tag_expr = "(\{subj_pfx} || $1::text)"
  let sql = "WITH \"_idem_keys\" AS (SELECT i.\"interaction_name\", i.\"idempotency_key\", i.\"caller_id\" FROM \"_Idempotency_\" AS i WHERE i.\"subject_id\" = $1::text UNION SELECT i.\"interaction_name\", i.\"idempotency_key\", i.\"caller_id\" FROM \"_Idempotency_\" AS i WHERE i.\"caller_id\" = $1::text UNION SELECT i.\"interaction_name\", i.\"idempotency_key\", i.\"caller_id\" FROM \"_Idempotency_\" AS i WHERE cardinality(i.\"subject_refs\") > 0 AND i.\"subject_refs\" @> ARRAY[\{tag_expr}]::text[]) UPDATE \"_Idempotency_\" AS i SET \"outcome_json\" = '{}', \"subject_id\" = NULL, \"subject_refs\" = array_remove(i.\"subject_refs\", \{tag_expr}) FROM \"_idem_keys\" AS k WHERE i.\"interaction_name\" = k.\"interaction_name\" AND i.\"idempotency_key\" = k.\"idempotency_key\" AND i.\"caller_id\" = k.\"caller_id\""
  SqlPlanOp::SubjectEraseTable(entity="_Idempotency_", sql~)
}

///|
/// Compiles set-level indexed erasure of `"_ExternalReceipt_"` (`1` SQL, `1` param `$1::text`, `0 Seq Scan`).
pub fn compile_subject_erase_receipt_table_op(
  erasure_plan : @plan.SubjectErasurePlan,
) -> SqlPlanOp {
  let subj_lit = quote_pg_literal(erasure_plan.subject_entity)
  let subj_pfx = quote_pg_literal("\{erasure_plan.subject_entity}:")
  let buf = StringBuilder()
  buf.write_string(
    "WITH \"_rcpt_ids\" AS (SELECT r.\"id\" FROM \"_ExternalReceipt_\" AS r WHERE r.\"subject_entity\" = \{subj_lit} AND r.\"subject_id\" = $1::text UNION SELECT r.\"id\" FROM \"_ExternalReceipt_\" AS r WHERE r.\"causal_root_key\" = (\{subj_pfx} || $1::text)",
  )
  for pair in collect_all_child_match_preds(erasure_plan) {
    let (cent, where_e) = pair
    let ctbl = quote_pg_ident(cent)
    let cpfx = quote_pg_literal("\{cent}:")
    buf.write_string(
      " UNION SELECT r.\"id\" FROM \{ctbl} AS e JOIN \"_ExternalReceipt_\" AS r ON r.\"causal_root_key\" = (\{cpfx} || e.\"id\") WHERE \{where_e}",
    )
  }
  buf.write_string(
    ") UPDATE \"_ExternalReceipt_\" AS r SET \"payload_json\" = '{}', \"last_error\" = NULL, \"unattributed_personal_fields\" = NULL, \"subject_id\" = NULL, \"status\" = CASE WHEN r.\"status\" = 'failed_manual_review' THEN 'dismissed' ELSE r.\"status\" END FROM \"_rcpt_ids\" AS t WHERE r.\"id\" = t.\"id\"",
  )
  SqlPlanOp::SubjectEraseTable(entity="_ExternalReceipt_", sql=buf.to_string())
}

///|
/// Compiles set-level indexed erasure of `"_CausalRoot_"` (`1` SQL, `1` param `$1::text`, `0 Seq Scan`).
pub fn compile_subject_erase_causal_root_table_op(
  erasure_plan : @plan.SubjectErasurePlan,
) -> SqlPlanOp {
  let subj_pfx = quote_pg_literal("\{erasure_plan.subject_entity}:")
  let buf = StringBuilder()
  buf.write_string(
    "WITH \"_cr_keys\" AS (SELECT (\{subj_pfx} || $1::text) AS k",
  )
  for pair in collect_all_child_match_preds(erasure_plan) {
    let (cent, where_e) = pair
    let ctbl = quote_pg_ident(cent)
    let cpfx = quote_pg_literal("\{cent}:")
    buf.write_string(
      " UNION SELECT (\{cpfx} || e.\"id\") AS k FROM \{ctbl} AS e WHERE \{where_e}",
    )
  }
  buf.write_string(
    ") DELETE FROM \"_CausalRoot_\" AS cr USING \"_cr_keys\" AS t WHERE cr.\"causal_root_key\" = t.k",
  )
  SqlPlanOp::SubjectEraseTable(entity="_CausalRoot_", sql=buf.to_string())
}

///|
/// Compiles set-level indexed erasure of `"_ExternalProcessAttempt_"` (`1` SQL, `1` param `$1::text`, `0 Seq Scan`).
pub fn compile_subject_erase_ep_attempt_table_op(
  erasure_plan : @plan.SubjectErasurePlan,
) -> SqlPlanOp {
  let subj_lit = quote_pg_literal(erasure_plan.subject_entity)
  let buf = StringBuilder()
  buf.write_string(
    "WITH \"_ep_ids\" AS (SELECT a.\"id\" FROM \"_ExternalProcessAttempt_\" AS a WHERE a.\"subject_id\" = $1::text UNION SELECT a.\"id\" FROM \"_ExternalProcessAttempt_\" AS a WHERE a.\"host_entity\" = \{subj_lit} AND a.\"host_id\" = $1::text",
  )
  for pair in collect_all_child_match_preds(erasure_plan) {
    let (cent, where_e) = pair
    let ctbl = quote_pg_ident(cent)
    let clit = quote_pg_literal(cent)
    buf.write_string(
      " UNION SELECT a.\"id\" FROM \{ctbl} AS e JOIN \"_ExternalProcessAttempt_\" AS a ON a.\"host_entity\" = \{clit} AND a.\"host_id\" = e.\"id\" WHERE \{where_e}",
    )
  }
  buf.write_string(
    ") UPDATE \"_ExternalProcessAttempt_\" AS a SET \"payload_json\" = '{}', \"last_error\" = NULL, \"subject_id\" = NULL FROM \"_ep_ids\" AS t WHERE a.\"id\" = t.\"id\"",
  )
  SqlPlanOp::SubjectEraseTable(
    entity="_ExternalProcessAttempt_",
    sql=buf.to_string(),
  )
}
