///|
/// Computes a canonical SHA-256 hex digest of a `DispatchInput`'s payload (`params` +
/// `batch_items`) via `@text.json_with_sorted_keys` + `@text.json_text` + `@digest.sha256_hex`
/// for `O3` replay mismatch detection (`D-09.2` O3).
fn compute_dispatch_payload_sha256(
  interaction_name : String,
  input : DispatchInput,
) -> String {
  let root : Map[String, @json.Json] = Map([])
  root["interaction"] = @json.Json::string(interaction_name)
  let p_obj : Map[String, @json.Json] = Map([])
  for k, v in input.params {
    p_obj[k] = sql_value_to_cursor_json(v)
  }
  root["params"] = @json.Json::object(p_obj)
  // `L-05`: Include `array_params` in canonical SHA-256 payload digest so identical
  // `idempotency_key` with differing `array_params` deterministically raises `O3`
  // `IdempotencyPayloadMismatch`.
  let ap_obj : Map[String, @json.Json] = Map([])
  for k, ap in input.array_params {
    let entry : Map[String, @json.Json] = Map([])
    match ap {
      ArrayParam::TextArray(vals) => {
        entry["t"] = @json.Json::string("text_array")
        let jarr : Array[@json.Json] = []
        for s in vals {
          jarr.push(@json.Json::string(s))
        }
        entry["v"] = @json.Json::array(jarr)
      }
      ArrayParam::IntArray(vals) => {
        entry["t"] = @json.Json::string("int_array")
        let jarr : Array[@json.Json] = []
        for n in vals {
          jarr.push(@json.Json::string(n.to_string()))
        }
        entry["v"] = @json.Json::array(jarr)
      }
    }
    ap_obj[k] = @json.Json::object(entry)
  }
  root["array_params"] = @json.Json::object(ap_obj)
  let b_obj : Map[String, @json.Json] = Map([])
  for bname, items in input.batch_items {
    let arr : Array[@json.Json] = []
    for item in items {
      let i_obj : Map[String, @json.Json] = Map([])
      for k, v in item {
        i_obj[k] = sql_value_to_cursor_json(v)
      }
      arr.push(@json.Json::object(i_obj))
    }
    b_obj[bname] = @json.Json::array(arr)
  }
  root["batch_items"] = @json.Json::object(b_obj)
  let canon = @text.json_text(
    @text.json_with_sorted_keys(@json.Json::object(root)),
  )
  @digest.sha256_hex(canon)
}

///|
/// Serializes a `DispatchOutcome` (and optional `deleted_blob_refs`, `R3-A-01`/`L-03`) into
/// canonical JSON for `"_Idempotency_"` caching (`O3`).
fn encode_dispatch_outcome_json(
  outcome : DispatchOutcome,
  deleted_blob_refs~ : ReadOnlyArray[String] = ReadOnlyArray::from_array([]),
) -> String {
  let obj : Map[String, @json.Json] = Map([])
  match outcome {
    DispatchOutcome::Unit => obj["kind"] = @json.Json::string("unit")
    DispatchOutcome::CreatedIds(entity~, ids~) => {
      obj["kind"] = @json.Json::string("created_ids")
      obj["entity"] = @json.Json::string(entity)
      let arr : Array[@json.Json] = []
      for id in ids {
        arr.push(@json.Json::string(id))
      }
      obj["ids"] = @json.Json::array(arr)
    }
    DispatchOutcome::UpdatedVersion(entity~, version~) => {
      obj["kind"] = @json.Json::string("updated_version")
      obj["entity"] = @json.Json::string(entity)
      obj["version"] = @json.Json::string(version.to_string())
    }
    DispatchOutcome::Projected(entity~, rows~) => {
      obj["kind"] = @json.Json::string("projected")
      obj["entity"] = @json.Json::string(entity)
      let r_arr : Array[@json.Json] = []
      for row in rows {
        let pairs : Array[@json.Json] = []
        for pair in row {
          let p : Map[String, @json.Json] = Map([])
          p["c"] = @json.Json::string(pair.0)
          p["v"] = sql_value_to_cursor_json(pair.1)
          pairs.push(@json.Json::object(p))
        }
        r_arr.push(@json.Json::array(pairs))
      }
      obj["rows"] = @json.Json::array(r_arr)
    }
  }
  if deleted_blob_refs.length() > 0 {
    let b_arr : Array[@json.Json] = []
    for uri in deleted_blob_refs {
      b_arr.push(@json.Json::string(uri))
    }
    obj["deleted_blob_refs"] = @json.Json::array(b_arr)
  }
  @text.json_text(@text.json_with_sorted_keys(@json.Json::object(obj)))
}

///|
/// Deserializes a cached `"_Idempotency_"` `outcome_json` back to `(DispatchOutcome, deleted_blob_refs)`.
fn decode_dispatch_outcome_json(
  raw : String,
) -> (DispatchOutcome, ReadOnlyArray[String]) raise EngineError {
  let j = @text.parse_json_strict(raw) catch {
    err =>
      raise EngineError::SafetyViolation(
        kind="IDEMPOTENCY_OUTCOME_CORRUPT",
        detail=err.to_string(),
      )
  }
  match j {
    @json.Json::Object(obj) => {
      let blob_refs : Array[String] = []
      match obj.get("deleted_blob_refs") {
        Some(@json.Json::Array(arr)) =>
          for item in arr {
            match item {
              @json.Json::String(s) =>
                if s.length() > 0 && !s.has_prefix("[ERASED") {
                  blob_refs.push(s)
                }
              _ => ()
            }
          }
        _ => ()
      }
      let out_blobs = ReadOnlyArray::from_array(blob_refs)
      let out = match obj.get("kind") {
        Some(@json.Json::String("unit")) => DispatchOutcome::Unit
        Some(@json.Json::String("created_ids")) => {
          let entity = match obj.get("entity") {
            Some(@json.Json::String(s)) => s
            _ => ""
          }
          let ids : Array[String] = []
          match obj.get("ids") {
            Some(@json.Json::Array(arr)) =>
              for item in arr {
                match item {
                  @json.Json::String(s) => ids.push(s)
                  _ => ()
                }
              }
            _ => ()
          }
          DispatchOutcome::CreatedIds(
            entity~,
            ids=ReadOnlyArray::from_array(ids),
          )
        }
        Some(@json.Json::String("updated_version")) => {
          let entity = match obj.get("entity") {
            Some(@json.Json::String(s)) => s
            _ => ""
          }
          let version = match obj.get("version") {
            Some(@json.Json::String(s)) => parse_int64_simple(s)
            _ => 0L
          }
          DispatchOutcome::UpdatedVersion(entity~, version~)
        }
        Some(@json.Json::String("projected")) => {
          let entity = match obj.get("entity") {
            Some(@json.Json::String(s)) => s
            _ => ""
          }
          let rows : Array[ReadOnlyArray[(String, @driver.SqlValue)]] = []
          match obj.get("rows") {
            Some(@json.Json::Array(r_arr)) =>
              for r_item in r_arr {
                match r_item {
                  @json.Json::Array(p_arr) => {
                    let row_pairs : Array[(String, @driver.SqlValue)] = []
                    for p_item in p_arr {
                      match p_item {
                        @json.Json::Object(pobj) => {
                          let cname = match pobj.get("c") {
                            Some(@json.Json::String(s)) => s
                            _ => ""
                          }
                          let cval = match pobj.get("v") {
                            Some(vj) => cursor_json_to_sql_value(vj)
                            None => @driver.SqlValue::Null
                          }
                          row_pairs.push((cname, cval))
                        }
                        _ => ()
                      }
                    }
                    rows.push(ReadOnlyArray::from_array(row_pairs))
                  }
                  _ => ()
                }
              }
            _ => ()
          }
          DispatchOutcome::Projected(
            entity~,
            rows=ReadOnlyArray::from_array(rows),
          )
        }
        // Empty `{}` after subject erasure returns `Unit` safely
        _ => DispatchOutcome::Unit
      }
      (out, out_blobs)
    }
    _ => (DispatchOutcome::Unit, ReadOnlyArray::from_array([]))
  }
}

///|
/// Collects all unique first-hop FK column names of `SubjectErasurePlan` descendant paths
/// starting at `entity` so physical deletes retain `OLD.<fk_col>` for `O3` `_Idempotency_.subject_refs`.
fn erasure_first_hop_fk_cols_for_entity(
  plan : @plan.CompiledPlan,
  entity : String,
) -> Array[String] {
  let out : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  fn add_hop(h : @plan.SubjectPathHop) -> Unit {
    if h.from_entity == entity && h.fk_col != "id" && !seen.contains(h.fk_col) {
      seen[h.fk_col] = true
      out.push(h.fk_col)
    }
  }
  for ep in plan.erasure_plans() {
    for hops in ep.guarded_descendant_paths {
      if hops.length() > 0 {
        add_hop(hops[0])
      }
    }
    for tgt in ep.targets {
      if tgt.path_hops.length() > 0 {
        add_hop(tgt.path_hops[0])
      }
    }
    for gref in ep.guarded_child_refs {
      let (child_ent, fk_col, _) = gref
      if child_ent == entity && fk_col != "id" && !seen.contains(fk_col) {
        seen[fk_col] = true
        out.push(fk_col)
      }
    }
  }
  out.sort_by(String::lexical_compare)
  out
}

///|
/// Records a non-empty, non-erased `is_blob_ref` URI into a deduplicated transaction set (`R3-A-01`).
fn record_deleted_blob_ref(
  val_opt : @driver.SqlValue?,
  out_set : Map[String, Bool],
) -> Unit {
  match val_opt {
    Some(@driver.SqlValue::Text(s)) =>
      if s.length() > 0 && !s.has_prefix("[ERASED") {
        out_set[s] = true
      }
    _ => ()
  }
}

///|
/// Resolves ALL canonical `"<subject_entity>:<subject_id>"` tags touched or deleted by a write
/// dispatch inside the active transaction (`DEF-C41-03`, `R3-A-01` `L-03`, zero dependency on
/// optional `"_Change_"` table):
/// - Direct touched rows of every `subject_entity`;
/// - All owning subjects of touched single-hop and multi-hop child rows across every
///   `SubjectErasureTarget` and `guarded_child_refs` via constant-count indexed SQL (`ANY($1::text[])`);
/// - All owning subjects of physically deleted leaf rows from `deleted_subject_hop_vals` (`OLD.<fk_col>`).
async fn Engine::collect_touched_subject_refs_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  touched_ids_by_ent : Map[String, Map[String, Bool]],
  deleted_subject_hop_vals~ : Map[(String, String), Array[@driver.SqlValue]] = Map([],
  ),
) -> Array[String] raise EngineError {
  let eplans = self.plan.erasure_plans()
  if eplans.length() == 0 {
    return []
  }
  let refs : Array[String] = []
  let seen_refs : Map[String, Bool] = Map([])
  fn add_ref(subj_ent : String, sid : String) -> Unit {
    if sid.length() == 0 {
      return
    }
    let tag = "\{subj_ent}:\{sid}"
    if !seen_refs.contains(tag) {
      seen_refs[tag] = true
      refs.push(tag)
    }
  }

  for ep in eplans {
    let subj = ep.subject_entity
    // 1. Direct touched subject rows
    match touched_ids_by_ent.get(subj) {
      Some(rm) =>
        for rid, _ in rm {
          add_ref(subj, rid)
        }
      None => ()
    }

    // 2. Single-hop & multi-hop child/descendant rows across ALL `ep.targets`,
    //    `ep.guarded_descendant_paths`, and `ep.guarded_child_refs` (`DEF-C41-03`, `DEF-C45-01`)
    let seen_queries : Map[String, Bool] = Map([])
    let active_paths = collect_active_descendant_paths(ep, touched_ids_by_ent)
    for hops in active_paths {
      let start_ent = hops[0].from_entity
      match touched_ids_by_ent.get(start_ent) {
        Some(rm) => {
          let cids : Array[String] = []
          for rid, _ in rm {
            cids.push(rid)
          }
          if cids.length() > 0 {
            cids.sort_by(String::lexical_compare)
            let sql = "SELECT DISTINCT _sub.sid FROM (\{build_descendant_path_sid_select_sql(subj, hops, 1)}) AS _sub"
            if !seen_queries.contains(sql) {
              seen_queries[sql] = true
              let rows = tx.query(sql, [
                @driver.SqlValue::Text(encode_pg_text_array(cids)),
              ]) catch {
                err => raise map_tx_error(err, tx, during_commit=false)
              }
              for r in rows {
                match r.get_at(0) {
                  Some(@driver.SqlValue::Text(sid)) => add_ref(subj, sid)
                  _ => ()
                }
              }
            }
          }
        }
        None => ()
      }
    }

    // 3. Physically deleted leaf rows (`R3-A-01`, `L-03`): resolve owning subjects from
    //    captured `OLD.<hops[0].fk_col>` values via non-deleted parent/subject tables.
    if deleted_subject_hop_vals.length() > 0 {
      let del_ent_presence : Map[String, Map[String, Bool]] = Map([])
      for k, arr in deleted_subject_hop_vals {
        if arr.length() > 0 {
          del_ent_presence[k.0] = Map([("_", true)])
        }
      }
      let del_paths = collect_active_descendant_paths(ep, del_ent_presence)
      let stbl = @sql_compiler.quote_pg_ident(subj)
      for hops in del_paths {
        let h0 = hops[0]
        match deleted_subject_hop_vals.get((h0.from_entity, h0.fk_col)) {
          Some(raw_vals) if raw_vals.length() > 0 => {
            let n_hops = hops.length()
            if n_hops == 1 && h0.parent_ref_col == "id" {
              for v in raw_vals {
                match sql_value_as_string(v) {
                  Some(sid) => add_ref(subj, sid)
                  None => ()
                }
              }
            } else {
              let fk_ty = self.col_types
                .get(@ontology.ColRef::new(h0.from_entity, h0.fk_col))
                .unwrap_or(@ontology.ColumnValueType::Text)
              let arr_ty = @sql_compiler.pg_array_type(fk_ty)
              let qpref0 = @sql_compiler.quote_pg_ident(h0.parent_ref_col)
              let sql = if n_hops == 1 {
                "SELECT DISTINCT _hs.\"id\"::text AS sid FROM \{stbl} AS _hs WHERE _hs.\{qpref0} = ANY($1::\{arr_ty})"
              } else {
                let last_h = hops[n_hops - 1]
                let last_alias = "_h\{n_hops - 1}"
                let last_fk = @sql_compiler.quote_pg_ident(last_h.fk_col)
                let start_tbl = @sql_compiler.quote_pg_ident(h0.to_entity)
                let qbuf = StringBuilder()
                if last_h.parent_ref_col == "id" {
                  qbuf.write_string(
                    "SELECT DISTINCT \{last_alias}.\{last_fk}::text AS sid FROM \{start_tbl} AS _h1",
                  )
                } else {
                  qbuf.write_string(
                    "SELECT DISTINCT _hs.\"id\"::text AS sid FROM \{start_tbl} AS _h1",
                  )
                }
                for hi = 1; hi < n_hops - 1; hi = hi + 1 {
                  let h = hops[hi]
                  let cur_a = "_h\{hi}"
                  let next_a = "_h\{hi + 1}"
                  let next_tbl = @sql_compiler.quote_pg_ident(h.to_entity)
                  qbuf.write_string(
                    " JOIN \{next_tbl} AS \{next_a} ON \{next_a}.\{@sql_compiler.quote_pg_ident(h.parent_ref_col)} = \{cur_a}.\{@sql_compiler.quote_pg_ident(h.fk_col)}",
                  )
                }
                if last_h.parent_ref_col != "id" {
                  qbuf.write_string(
                    " JOIN \{stbl} AS _hs ON _hs.\{@sql_compiler.quote_pg_ident(last_h.parent_ref_col)} = \{last_alias}.\{last_fk}",
                  )
                }
                qbuf.write_string(
                  " WHERE _h1.\{qpref0} = ANY($1::\{arr_ty}) AND \{last_alias}.\{last_fk} IS NOT NULL",
                )
                qbuf.to_string()
              }
              let rows = tx.query(sql, [
                @driver.SqlValue::Text(
                  encode_pg_sql_value_array(raw_vals, fk_ty),
                ),
              ]) catch {
                err => raise map_tx_error(err, tx, during_commit=false)
              }
              for r in rows {
                match r.get_at(0) {
                  Some(@driver.SqlValue::Text(sid)) => add_ref(subj, sid)
                  _ => ()
                }
              }
            }
          }
          _ => ()
        }
      }
    }
  }

  refs.sort_by(String::lexical_compare)
  refs
}

///|
/// Builds an indexed `SELECT ... AS sid` subquery resolving owning `subject_entity.id` values
/// for a 1-hop or multi-hop descendant path (`hops.length() >= 1`, covering both
/// `parent_ref_col == "id"` and non-PK unique `parent_ref_col != "id"`, `DEF-C45-01`).
/// Starts from `_h0."id" = ANY($<slot>::text[])` (PK index) and walks PK/unique-key JOINs up
/// to `subj` so PostgreSQL 18 always executes `0 Seq Scan` (default & `force_generic_plan`).
fn build_descendant_path_sid_select_sql(
  subj : String,
  hops : ReadOnlyArray[@plan.SubjectPathHop],
  slot : Int32,
) -> String {
  let n_hops = hops.length()
  let start_ent = hops[0].from_entity
  let last_h = hops[n_hops - 1]
  let stbl = @sql_compiler.quote_pg_ident(subj)
  let ctbl = @sql_compiler.quote_pg_ident(start_ent)
  if n_hops == 1 {
    let qfk = @sql_compiler.quote_pg_ident(last_h.fk_col)
    if last_h.parent_ref_col == "id" {
      return "SELECT c.\{qfk}::text AS sid FROM \{ctbl} AS c WHERE c.\"id\" = ANY($\{slot}::text[]) AND c.\{qfk} IS NOT NULL"
    } else {
      let qpref = @sql_compiler.quote_pg_ident(last_h.parent_ref_col)
      return "SELECT p.\"id\"::text AS sid FROM \{ctbl} AS c JOIN \{stbl} AS p ON p.\{qpref} = c.\{qfk} WHERE c.\"id\" = ANY($\{slot}::text[]) AND c.\{qfk} IS NOT NULL"
    }
  }
  let last_alias = "_h\{n_hops - 1}"
  let last_fk = @sql_compiler.quote_pg_ident(last_h.fk_col)
  let qbuf = StringBuilder()
  if last_h.parent_ref_col == "id" {
    qbuf.write_string(
      "SELECT \{last_alias}.\{last_fk}::text AS sid FROM \{ctbl} AS _h0",
    )
  } else {
    qbuf.write_string("SELECT _hs.\"id\"::text AS sid FROM \{ctbl} AS _h0")
  }
  for hi = 0; hi < n_hops - 1; hi = hi + 1 {
    let h = hops[hi]
    let cur_a = "_h\{hi}"
    let next_a = "_h\{hi + 1}"
    let next_tbl = @sql_compiler.quote_pg_ident(h.to_entity)
    qbuf.write_string(
      " JOIN \{next_tbl} AS \{next_a} ON \{next_a}.\{@sql_compiler.quote_pg_ident(h.parent_ref_col)} = \{cur_a}.\{@sql_compiler.quote_pg_ident(h.fk_col)}",
    )
  }
  if last_h.parent_ref_col != "id" {
    qbuf.write_string(
      " JOIN \{stbl} AS _hs ON _hs.\{@sql_compiler.quote_pg_ident(last_h.parent_ref_col)} = \{last_alias}.\{last_fk}",
    )
  }
  qbuf.write_string(
    " WHERE _h0.\"id\" = ANY($\{slot}::text[]) AND \{last_alias}.\{last_fk} IS NOT NULL",
  )
  qbuf.to_string()
}

///|
/// Collects all unique 1-hop & multi-hop descendant paths in `ep` whose starting entity is
/// present in `touched_ids_by_ent` (`DEF-C45-01`).
fn collect_active_descendant_paths(
  ep : @plan.SubjectErasurePlan,
  touched_ids_by_ent : Map[String, Map[String, Bool]],
) -> Array[ReadOnlyArray[@plan.SubjectPathHop]] {
  let subj = ep.subject_entity
  let active : Array[ReadOnlyArray[@plan.SubjectPathHop]] = []
  let seen_sig : Map[String, Bool] = Map([])
  fn add_path(hops : ReadOnlyArray[@plan.SubjectPathHop]) -> Unit {
    if hops.length() == 0 {
      return
    }
    let start_e = hops[0].from_entity
    match touched_ids_by_ent.get(start_e) {
      Some(rm) =>
        if rm.length() > 0 {
          let sb = StringBuilder()
          sb.write_string(start_e)
          for h in hops {
            sb.write_char('|')
            sb.write_string(h.from_entity)
            sb.write_char('.')
            sb.write_string(h.fk_col)
            sb.write_string("->")
            sb.write_string(h.to_entity)
            sb.write_char('.')
            sb.write_string(h.parent_ref_col)
          }
          let sig = sb.to_string()
          if !seen_sig.contains(sig) {
            seen_sig[sig] = true
            active.push(hops)
          }
        }
      None => ()
    }
  }
  for hops in ep.guarded_descendant_paths {
    add_path(hops)
  }
  for tgt in ep.targets {
    add_path(tgt.path_hops)
  }
  for gref in ep.guarded_child_refs {
    let (child_ent, fk_col, parent_ref_col) = gref
    add_path(
      ReadOnlyArray::from_array([
        { from_entity: child_ent, fk_col, to_entity: subj, parent_ref_col, },
      ]),
    )
  }
  active
}

///|
/// Enforces post-layer in-transaction subject-erasure tombstone checks (`FOR SHARE`)
/// so concurrent or late writes referencing an erased subject (`_erased = TRUE`) are
/// deterministically rejected and rolled back before commit without polluting aggregates (`D-09.3`).
/// Merges direct subject rows AND all touched 1-hop & multi-hop descendant foreign-key paths
/// referencing the same `subject_entity` (including dual-FK tables like `buyer_id`/`seller_id`,
/// 2-hop/3-hop grandchildren, descendants without own `Personal` columns, and `parent_ref_col != "id"`)
/// into ONE single deduplicated `ORDER BY id COLLATE "C" ASC` `CROSS JOIN LATERAL ... FOR SHARE`
/// query to guarantee lock-order consistency (zero deadlock inversion) and `0 Seq Scan` (`DEF-C45-01`).
async fn Engine::enforce_subject_not_erased_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  touched_ids_by_ent : Map[String, Map[String, Bool]],
) -> Unit raise EngineError {
  let eplans = self.plan.erasure_plans()
  if eplans.length() == 0 {
    return
  }
  // Order multi-subject `FOR SHARE` erasure checks strictly by `G_tbl.entity_lock_order` (`N-17`)
  let lock_ord : Map[String, Int32] = Map([])
  for pair in self.plan.table_write_graph().entity_lock_order {
    lock_ord[pair.0] = pair.1
  }
  let sorted_eplans : Array[@plan.SubjectErasurePlan] = []
  for ep in eplans {
    sorted_eplans.push(ep)
  }
  sorted_eplans.sort_by(fn(a, b) {
    let oa = lock_ord.get(a.subject_entity).unwrap_or(999999)
    let ob = lock_ord.get(b.subject_entity).unwrap_or(999999)
    let c = oa.compare(ob)
    if c != 0 {
      c
    } else {
      a.subject_entity.lexical_compare(b.subject_entity)
    }
  })
  for ep in sorted_eplans {
    let subj = ep.subject_entity
    let direct_ids : Array[String] = []
    match touched_ids_by_ent.get(subj) {
      Some(rm) =>
        for rid, _ in rm {
          direct_ids.push(rid)
        }
      None => ()
    }
    direct_ids.sort_by(String::lexical_compare)

    // Collect ALL touched 1-hop & multi-hop descendant paths pointing to `subj`
    let active_paths = collect_active_descendant_paths(ep, touched_ids_by_ent)

    if direct_ids.length() == 0 && active_paths.length() == 0 {
      continue
    }

    // Fast path: only direct touched `subj` rows (reuses `SubjectErasedGuardCheck` op directly)
    if active_paths.length() == 0 {
      let guard_op = @sql_compiler.compile_subject_erased_guard_check_op(subj)
      let sql = match guard_op {
        @sql_compiler.SqlPlanOp::SubjectErasedGuardCheck(sql~, ..) => sql
        _ => ""
      }
      let rows = tx.query(sql, [
        @driver.SqlValue::Text(encode_pg_text_array(direct_ids)),
      ]) catch {
        err => raise map_tx_error(err, tx, during_commit=false)
      }
      self.record_executed_op_tag(guard_op.op_tag())
      for r in rows {
        if r.get_at(1) == Some(@driver.SqlValue::Bool(true)) {
          raise EngineError::Refused(code="SUBJECT_ERASED")
        }
      }
      continue
    }

    // Merged path: single deduplicated ascending `LATERAL ... FOR SHARE` across direct `subj` rows
    // and ALL touched 1-hop & multi-hop descendant paths — `O(1)` SQL, strict ASC lock order!
    let stbl = @sql_compiler.quote_pg_ident(subj)
    let params : Array[@driver.SqlValue] = []
    let union_branches : Array[String] = []
    if direct_ids.length() > 0 {
      params.push(@driver.SqlValue::Text(encode_pg_text_array(direct_ids)))
      let slot = params.length()
      union_branches.push(
        "SELECT _d.sid::text AS sid FROM UNNEST($\{slot}::text[]) AS _d(sid)",
      )
    }

    let child_slot_by_ent : Map[String, Int32] = Map([])
    for hops in active_paths {
      let start_ent = hops[0].from_entity
      let slot = match child_slot_by_ent.get(start_ent) {
        Some(s) => s
        None => {
          let cids : Array[String] = []
          match touched_ids_by_ent.get(start_ent) {
            Some(rm) =>
              for rid, _ in rm {
                cids.push(rid)
              }
            None => ()
          }
          cids.sort_by(String::lexical_compare)
          params.push(@driver.SqlValue::Text(encode_pg_text_array(cids)))
          let s = params.length()
          child_slot_by_ent[start_ent] = s
          s
        }
      }
      union_branches.push(
        build_descendant_path_sid_select_sql(subj, hops, slot),
      )
    }

    let ubuf = StringBuilder()
    for i = 0; i < union_branches.length(); i = i + 1 {
      if i > 0 {
        ubuf.write_string(" UNION ALL ")
      }
      ubuf.write_string(union_branches[i])
    }
    let sql = "SELECT s.\"id\", s.\"_erased\" FROM (SELECT u.sid COLLATE \"C\" AS sid FROM (\{ubuf.to_string()}) AS u(sid) GROUP BY u.sid COLLATE \"C\" ORDER BY u.sid COLLATE \"C\" ASC) AS k CROSS JOIN LATERAL (SELECT \"id\", \"_erased\" FROM \{stbl} WHERE \"id\" = k.sid FOR SHARE) AS s"
    let rows = tx.query(sql, params) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(
      @sql_compiler.PlanOpTag::SubjectErasedGuardCheckTag,
    )
    for r in rows {
      if r.get_at(1) == Some(@driver.SqlValue::Bool(true)) {
        raise EngineError::Refused(code="SUBJECT_ERASED")
      }
    }
  }
}

///|
fn encode_erasure_path_hops_key(
  hops : ReadOnlyArray[@plan.SubjectPathHop],
) -> String {
  if hops.length() == 0 {
    return ""
  }
  let buf = StringBuilder()
  for i = 0; i < hops.length(); i = i + 1 {
    if i > 0 {
      buf.write_char('/')
    }
    let h = hops[i]
    buf.write_string(
      "\{h.from_entity}.\{h.fk_col}->\{h.to_entity}.\{h.parent_ref_col}",
    )
  }
  buf.to_string()
}

///|
/// Deterministically orders `SubjectErasurePlan.targets` by
/// `(G_tbl.entity_lock_order, entity, path_hops.length(), path_hops_key)` (`D-05.3`, `N-03`).
/// Shared by both `Engine::erase_subject` and `Engine::compile_erase_subject_sql`.
fn Engine::sort_erasure_targets(
  self : Engine,
  targets : ReadOnlyArray[@plan.SubjectErasureTarget],
) -> Array[@plan.SubjectErasureTarget] {
  let erase_lock_ord : Map[String, Int32] = Map([])
  for pair in self.plan.table_write_graph().entity_lock_order {
    erase_lock_ord[pair.0] = pair.1
  }
  let sorted : Array[@plan.SubjectErasureTarget] = []
  for tgt in targets {
    sorted.push(tgt)
  }
  sorted.sort_by(fn(a, b) {
    let oa = erase_lock_ord.get(a.entity).unwrap_or(999999)
    let ob = erase_lock_ord.get(b.entity).unwrap_or(999999)
    let c1 = oa.compare(ob)
    if c1 != 0 {
      c1
    } else {
      let c2 = a.entity.lexical_compare(b.entity)
      if c2 != 0 {
        c2
      } else {
        let c3 = a.path_hops.length().compare(b.path_hops.length())
        if c3 != 0 {
          c3
        } else {
          encode_erasure_path_hops_key(a.path_hops).lexical_compare(
            encode_erasure_path_hops_key(b.path_hops),
          )
        }
      }
    }
  })
  sorted
}

///|
/// Acquires a single deduplicated, canonical-order `LOCK TABLE ... IN SHARE|EXCLUSIVE MODE`
/// over one or more zero-column PostgreSQL gate tables (`TableGateLock`, `D-01`).
/// Executes zero SQL when `gate_tables` is empty, and does not establish a `SERIALIZABLE` snapshot.
async fn Engine::acquire_table_gates_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  gate_tables : Array[String],
  exclusive~ : Bool,
) -> Array[@sql_compiler.PlanOpTag] raise EngineError {
  if gate_tables.length() == 0 {
    return []
  }
  let op = @sql_compiler.compile_table_gate_lock_op(
    ReadOnlyArray::from_array(gate_tables),
    exclusive~,
  )
  let sql = match op {
    @sql_compiler.SqlPlanOp::TableGateLock(sql~, ..) => sql
    _ => ""
  }
  let _ = tx.execute(sql, []) catch {
    err => raise map_tx_error(err, tx, during_commit=false)
  }
  let tag = op.op_tag()
  self.record_executed_op_tag(tag)
  [tag]
}

///|
/// Acquires deduplicated, ascending `TableGateLock` erasure locks (`1..9999`) inside
/// the active transaction (`exclusive=false` for write paths, `exclusive=true` for `erase_subject`).
/// Executes zero SQL when `gate_ids` is empty (`D-01`, `D-05.3`, `N-03`).
async fn Engine::acquire_erasure_gates_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  gate_ids : Array[Int64],
  exclusive~ : Bool,
) -> Array[@sql_compiler.PlanOpTag] raise EngineError {
  if gate_ids.length() == 0 {
    return []
  }
  let tables : Array[String] = []
  for gid in gate_ids {
    if gid > 0L {
      tables.push(@sql_compiler.erasure_gate_table_name(gid))
    }
  }
  self.acquire_table_gates_in_tx(tx, tables, exclusive~)
}

///|
/// Acquires deduplicated, ascending `TableGateLock` SCC locks (`10001+`, `EXCLUSIVE MODE`) inside
/// the active transaction. Executes zero SQL when `gate_ids` is empty (`D-01`, `D-06.1`).
async fn Engine::acquire_scc_gates_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  gate_ids : ReadOnlyArray[Int64],
) -> Array[@sql_compiler.PlanOpTag] raise EngineError {
  if gate_ids.length() == 0 {
    return []
  }
  let tables : Array[String] = []
  for gid in gate_ids {
    if gid > 0L {
      tables.push(@sql_compiler.scc_gate_table_name(gid))
    }
  }
  self.acquire_table_gates_in_tx(tx, tables, exclusive=true)
}

///|
/// Returns sorted, deduplicated `erasure_gate_id`s (`1..9999`) for all `SubjectErasurePlan`s
/// whose `covered_entities` intersects `entities` (`N-03`, `N-06`).
fn Engine::collect_erasure_gates_for_entities(
  self : Engine,
  entities : Array[String],
) -> Array[Int64] {
  let eplans = self.plan.erasure_plans()
  if eplans.length() == 0 || entities.length() == 0 {
    return []
  }
  let ent_set : Map[String, Bool] = Map([])
  for e in entities {
    ent_set[e] = true
  }
  let seen : Map[Int64, Bool] = Map([])
  let out : Array[Int64] = []
  for ep in eplans {
    for cov in ep.covered_entities {
      if ent_set.contains(cov) {
        if ep.erasure_gate_id > 0L && !seen.contains(ep.erasure_gate_id) {
          seen[ep.erasure_gate_id] = true
          out.push(ep.erasure_gate_id)
        }
        break
      }
    }
  }
  out.sort_by(Int64::compare)
  out
}

///|
/// Returns sorted, deduplicated `erasure_gate_id`s covering a `_CausalRoot_` key and optional
/// extra entities (`N-03`). When `causal_root_key`'s entity prefix is an opaque non-entity key
/// and the schema declares erasure plans, conservatively acquires all erasure gates to forbid
/// `_CausalRoot_` vs `erase_subject` lock inversion.
fn Engine::collect_erasure_gates_for_causal_root(
  self : Engine,
  causal_root_key : String,
  extra_entities : Array[String],
) -> Array[Int64] {
  let eplans = self.plan.erasure_plans()
  if eplans.length() == 0 {
    return []
  }
  let (root_ent, _) = split_causal_root_key(causal_root_key)
  if root_ent.length() > 0 && self.entity_map.contains(root_ent) {
    let ents = extra_entities.copy()
    ents.push(root_ent)
    self.collect_erasure_gates_for_entities(ents)
  } else {
    let out : Array[Int64] = []
    for ep in eplans {
      if ep.erasure_gate_id > 0L {
        out.push(ep.erasure_gate_id)
      }
    }
    out.sort_by(Int64::compare)
    out
  }
}

///|
/// Collects all `erasure_gate_id`s required by an `ExternalProcessDecl` settlement (`N-03`, `N-06`),
/// combining its `host_entity`, `causal_root_entity`, optional compensation process `host_entity`,
/// and all bound settlement interactions' `required_erasure_gates`.
fn Engine::collect_erasure_gates_for_external_process(
  self : Engine,
  ep : @ontology.ExternalProcessDecl,
) -> Array[Int64] {
  if self.plan.erasure_plans().length() == 0 {
    return []
  }
  let ents : Array[String] = [ep.host_entity]
  match ep.causal_root_entity {
    Some(re) => ents.push(re)
    None => ()
  }
  match ep.compensation_process_name {
    Some(cpn) =>
      match self.external_process_by_name.get(cpn) {
        Some(cep) => ents.push(cep.host_entity)
        None => ()
      }
    None => ()
  }
  let gates = self.collect_erasure_gates_for_entities(ents)
  let seen : Map[Int64, Bool] = Map([])
  for g in gates {
    seen[g] = true
  }
  for
    opt_iname in [
      ep.on_success_interaction,
      ep.on_failure_interaction,
      ep.on_late_success_interaction,
    ] {
    match opt_iname {
      Some(iname) =>
        match self.plan.interaction(iname) {
          Some(cip) =>
            for gid in cip.required_erasure_gates {
              if !seen.contains(gid) {
                seen[gid] = true
                gates.push(gid)
              }
            }
          None => ()
        }
      None => ()
    }
  }
  gates.sort_by(Int64::compare)
  gates
}

///|
/// Mechanical fail-closed inclusion assertion (`N-06`): verifies that every entity touched or
/// locked during a write transaction that is covered by any `SubjectErasurePlan` had its
/// corresponding shared `AdvisoryFairnessGate` acquired prior to row locks.
fn Engine::verify_erasure_gate_footprint(
  self : Engine,
  interaction_name : String,
  touched_ids_by_ent : Map[String, Map[String, Bool]],
  tx_locked_entities : Map[String, Bool],
  acquired_gates : Map[Int64, Bool],
) -> Unit raise EngineError {
  let eplans = self.plan.erasure_plans()
  if eplans.length() == 0 {
    return
  }
  let active_ents : Map[String, Bool] = Map([])
  for ent, rm in touched_ids_by_ent {
    if rm.length() > 0 {
      active_ents[ent] = true
    }
  }
  for ent, _ in tx_locked_entities {
    active_ents[ent] = true
  }
  for ep in eplans {
    for cov in ep.covered_entities {
      if active_ents.contains(cov) &&
        !acquired_gates.contains(ep.erasure_gate_id) {
        raise EngineError::SafetyViolation(
          kind="ERASURE_GATE_FOOTPRINT_MISSING",
          detail="interaction='\{interaction_name}' touched/locked entity='\{cov}' covered by subject='\{ep.subject_entity}' (erasure_gate_id=\{ep.erasure_gate_id}) without acquiring shared AdvisoryFairnessGate",
        )
      }
    }
  }
}

///|
/// Groups `sorted_targets` (already ordered by `(G_tbl.entity_lock_order, entity, path_hops)`)
/// by `entity` so multi-path targets on the same business table compile into ONE atomic
/// `SubjectEraseTable` `UPDATE` (`R3-C-05`).
fn group_erasure_targets_by_entity(
  sorted_targets : Array[@plan.SubjectErasureTarget],
) -> Array[(String, Array[@plan.SubjectErasureTarget])] {
  let out : Array[(String, Array[@plan.SubjectErasureTarget])] = []
  let idx_by_ent : Map[String, Int32] = Map([])
  for tgt in sorted_targets {
    match idx_by_ent.get(tgt.entity) {
      Some(idx) => out[idx].1.push(tgt)
      None => {
        idx_by_ent[tgt.entity] = out.length()
        out.push((tgt.entity, [tgt]))
      }
    }
  }
  out
}

///|
/// Single-transaction cross-database subject erasure (`D-09.3`, `D-05.3`, `N-03`, `REQ-09 C5`):
/// 0. Acquires exclusive `AdvisoryFairnessGate(erasure_gate_id, exclusive=true)` in ascending
///    order across `{subject_entity}` and any overlapping cross-subject nested erasure plans,
///    followed by ascending `G_tbl` SCC `AdvisorySccGate`s (`10001+`);
/// 1. Acquires an exclusive row lock on `subject_entity(subject_id)` and sets `_erased = TRUE`
///    (subject tombstone lock serializing all concurrent/late writes);
/// 2. Anonymizes all `Personal` columns (and derived `Personal` hidden accumulators) across
///    every business table owned by `subject_entity` in `(G_tbl.entity_lock_order, entity, path_hops)`
///    order with ascending `"id" COLLATE "C" ASC` locking (`O(1)` SQL, `0 Seq Scan`);
/// 3. Anonymizes / cleans ALL 6 persistent internal framework tables (`"_Change_"`, `"_Outbox_"`,
///    `"_Idempotency_"`, `"_ExternalReceipt_"`, `"_CausalRoot_"`, `"_ExternalProcessAttempt_"`)
///    in ascending PK order within the same atomic `SERIALIZABLE` transaction.
pub async fn Engine::erase_subject(
  self : Engine,
  subject_entity~ : String,
  subject_id~ : String,
  now_ms~ : Int64 = 0L,
) -> SubjectErasureResult raise EngineError {
  let _ = now_ms
  if subject_id.length() == 0 {
    raise EngineError::InvalidParam(
      name="subject_id",
      reason="subject_id must not be empty",
    )
  }
  if !self.entity_map.contains(subject_entity) {
    raise EngineError::UnknownEntity(entity=subject_entity)
  }
  let erasure_plan : @plan.SubjectErasurePlan = match
    self.plan.erasure_plan(subject_entity) {
    Some(ep) => ep
    None =>
      {
        subject_entity,
        erasure_gate_id: 0L,
        targets: ReadOnlyArray::from_array([]),
        guarded_child_refs: ReadOnlyArray::from_array([]),
        guarded_descendant_paths: ReadOnlyArray::from_array([]),
        covered_entities: ReadOnlyArray::from_array([subject_entity]),
      }
  }

  // Pre-compile all constant-shape set SQL ops before starting the transaction
  let tombstone_op = @sql_compiler.compile_subject_tombstone_lock_op(
    subject_entity,
  )
  let sorted_targets = self.sort_erasure_targets(erasure_plan.targets)
  let biz_ops : Array[(@sql_compiler.SqlPlanOp, Int32)] = []
  let involved_seen : Map[String, Bool] = Map([(subject_entity, true)])
  let involved_ents : Array[String] = [subject_entity]
  fn record_involved(e : String) -> Unit {
    if !involved_seen.contains(e) {
      involved_seen[e] = true
      involved_ents.push(e)
    }
  }
  for group in group_erasure_targets_by_entity(sorted_targets) {
    let (ent_name, ent_targets) = group
    let mut total_blob_ncols : Int32 = 0
    for tgt in ent_targets {
      record_involved(tgt.entity)
      for h in tgt.path_hops {
        record_involved(h.from_entity)
        record_involved(h.to_entity)
      }
      total_blob_ncols = total_blob_ncols + tgt.blob_ref_cols.length()
    }
    match self.entity_map.get(ent_name) {
      Some(spec) =>
        biz_ops.push(
          (
            @sql_compiler.compile_subject_erase_business_table_merged_op(
              spec,
              ReadOnlyArray::from_array(ent_targets),
            ),
            total_blob_ncols,
          ),
        )
      None => ()
    }
  }
  // Collect exclusive erasure fairness gates (`1..9999` ASC) covering `{subject_entity}`
  // and any cross-subject nested `S2` sharing business tables (`N-03`), plus `G_tbl` SCC gates (`10001+` ASC).
  let erasure_gates = self.collect_erasure_gates_for_entities(involved_ents)
  if erasure_plan.erasure_gate_id > 0L &&
    !erasure_gates.contains(erasure_plan.erasure_gate_id) {
    erasure_gates.push(erasure_plan.erasure_gate_id)
    erasure_gates.sort_by(Int64::compare)
  }
  let scc_gates : Array[Int64] = []
  let scc_seen : Map[Int64, Bool] = Map([])
  for scc in self.plan.table_write_graph().sccs {
    match scc.advisory_gate_id {
      Some(gid) =>
        for e in scc.entities {
          if involved_seen.contains(e) {
            if !scc_seen.contains(gid) {
              scc_seen[gid] = true
              scc_gates.push(gid)
            }
            break
          }
        }
      None => ()
    }
  }
  scc_gates.sort_by(Int64::compare)

  let internal_ops : Array[@sql_compiler.SqlPlanOp] = []
  internal_ops.push(
    @sql_compiler.compile_subject_erase_change_table_op(erasure_plan),
  )
  if self.plan.outboxes().length() > 0 {
    internal_ops.push(
      @sql_compiler.compile_subject_erase_outbox_table_op(erasure_plan),
    )
  }
  internal_ops.push(
    @sql_compiler.compile_subject_erase_idempotency_table_op(erasure_plan),
  )
  internal_ops.push(
    @sql_compiler.compile_subject_erase_receipt_table_op(erasure_plan),
  )
  let has_eps = self.plan.external_processes().length() > 0
  internal_ops.push(
    @sql_compiler.compile_subject_erase_causal_root_table_op(
      erasure_plan,
      has_external_processes=has_eps,
    ),
  )
  if has_eps {
    internal_ops.push(
      @sql_compiler.compile_subject_erase_ep_attempt_table_op(erasure_plan),
    )
  }

  let mut last_retry_sqlstate : String? = None
  let mut last_retry_msg : String = ""
  let retry_rng = self.new_retry_rng()

  let all_exclusive_gate_tables : Array[String] = []
  for gid in erasure_gates {
    if gid > 0L {
      all_exclusive_gate_tables.push(@sql_compiler.erasure_gate_table_name(gid))
    }
  }
  for gid in scc_gates {
    if gid > 0L {
      all_exclusive_gate_tables.push(@sql_compiler.scc_gate_table_name(gid))
    }
  }

  for attempt = 1; attempt <= self.max_retries; attempt = attempt + 1 {
    let tx = self.driver.begin_transaction(@driver.IsolationLevel::Serializable) catch {
      err =>
        match err.classify(during_commit=false) {
          @driver.DriverFailureKind::RetryableConflict => {
            last_retry_sqlstate = extract_sqlstate_from_driver_error(err)
            last_retry_msg = driver_error_message(err)
            if attempt < self.max_retries {
              self.sleep_retry_backoff(retry_rng, attempt)
              continue
            }
            raise EngineError::RetryExhausted(
              attempts=attempt,
              last_sqlstate=last_retry_sqlstate,
              message=last_retry_msg,
            )
          }
          _ => raise map_non_tx_driver_error(err)
        }
    }

    let attempt_res : Result[
      SubjectErasureResult,
      (EngineError, Bool, String?, String),
    ] = try {
      let executed_tags : Array[@sql_compiler.PlanOpTag] = []
      let subj_param = [@driver.SqlValue::Text(subject_id)]

      // 0. Acquire exclusive erasure gates (`1..9999` ASC) + involved `G_tbl` SCC gates (`10001+` ASC)
      //    in a single pre-snapshot `LOCK TABLE ... IN EXCLUSIVE MODE` statement (`D-01`).
      let gate_tags = self.acquire_table_gates_in_tx(
        tx,
        all_exclusive_gate_tables,
        exclusive=true,
      )
      for t in gate_tags {
        executed_tags.push(t)
      }

      // 1. Lock subject row and mark `_erased = TRUE`
      let tomb_sql = match tombstone_op {
        @sql_compiler.SqlPlanOp::SubjectTombstoneLock(sql~, ..) => sql
        _ => ""
      }
      let tomb_rows = tx.query(tomb_sql, subj_param) catch {
        err => raise map_tx_error(err, tx, during_commit=false)
      }
      self.record_executed_op_tag(tombstone_op.op_tag())
      executed_tags.push(tombstone_op.op_tag())
      let subject_found = tomb_rows.length() > 0

      // 2. Erase all business tables holding `Personal` / `SecretPersonal` columns for `subject_entity`
      //    and atomically collect pre-erasure `is_blob_ref` values via PG 18 `RETURNING OLD` (`F-04`).
      let blob_ref_seen : Map[String, Bool] = Map([])
      let blob_refs : Array[String] = []
      for entry in biz_ops {
        let (bop, blob_ref_ncols) = entry
        let bsql = match bop {
          @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
          _ => ""
        }
        if blob_ref_ncols > 0 {
          let rows = tx.query(bsql, subj_param) catch {
            err => raise map_tx_error(err, tx, during_commit=false)
          }
          for row in rows {
            for ci = 0; ci < blob_ref_ncols; ci = ci + 1 {
              match row.get_at(ci) {
                Some(@driver.SqlValue::Text(s)) =>
                  if s.length() > 0 &&
                    s != "[ERASED]" &&
                    !s.has_prefix("[ERASED:") {
                    if !blob_ref_seen.contains(s) {
                      blob_ref_seen[s] = true
                      blob_refs.push(s)
                    }
                  }
                _ => ()
              }
            }
          }
        } else {
          let _ = tx.execute(bsql, subj_param) catch {
            err => raise map_tx_error(err, tx, during_commit=false)
          }
        }
        self.record_executed_op_tag(bop.op_tag())
        executed_tags.push(bop.op_tag())
      }
      blob_refs.sort_by(String::lexical_compare)

      // 3. Erase all persistent internal framework tables (up to all 6 tables)
      for iop in internal_ops {
        let isql = match iop {
          @sql_compiler.SqlPlanOp::SubjectEraseTable(sql~, ..) => sql
          _ => ""
        }
        let _ = tx.execute(isql, subj_param) catch {
          err => raise map_tx_error(err, tx, during_commit=false)
        }
        self.record_executed_op_tag(iop.op_tag())
        executed_tags.push(iop.op_tag())
      }

      Ok({
        subject_entity,
        subject_id,
        subject_found,
        business_tables_erased: biz_ops.length(),
        internal_tables_erased: internal_ops.length(),
        executed_ops: ReadOnlyArray::from_array(executed_tags),
        erased_blob_refs: ReadOnlyArray::from_array(blob_refs),
      })
    } catch {
      EngineError::DriverFailure(message~) => {
        let (is_ret, ss_opt, clean_msg) = parse_retryable_driver_failure(
          message,
        )
        if is_ret {
          Err(
            (
              EngineError::DriverFailure(message=clean_msg),
              true,
              ss_opt,
              clean_msg,
            ),
          )
        } else {
          Err((EngineError::DriverFailure(message~), false, None, message))
        }
      }
      err => Err((err, false, None, ""))
    }

    match attempt_res {
      Err((err, should_retry, sqlstate_opt, msg)) => {
        self.driver.rollback(tx) catch {
          _ => ()
        }
        if should_retry {
          last_retry_sqlstate = sqlstate_opt
          last_retry_msg = msg
          if attempt < self.max_retries {
            self.sleep_retry_backoff(retry_rng, attempt)
            continue
          }
          raise EngineError::RetryExhausted(
            attempts=attempt,
            last_sqlstate=last_retry_sqlstate,
            message=last_retry_msg,
          )
        }
        raise err
      }
      Ok(res) => {
        let commit_res : Result[Unit, @driver.DriverError] = try {
          self.driver.commit(tx)
          Ok(())
        } catch {
          err => Err(err)
        }
        match commit_res {
          Ok(_) => return res
          Err(cerr) => {
            if is_retryable_driver_error(cerr, tx, during_commit=true) {
              last_retry_sqlstate = extract_sqlstate_from_driver_error(cerr)
              last_retry_msg = driver_error_message(cerr)
              if attempt < self.max_retries {
                self.sleep_retry_backoff(retry_rng, attempt)
                continue
              }
              raise EngineError::RetryExhausted(
                attempts=attempt,
                last_sqlstate=last_retry_sqlstate,
                message=last_retry_msg,
              )
            }
            raise map_tx_error(cerr, tx, during_commit=true)
          }
        }
      }
    }
  }

  raise EngineError::RetryExhausted(
    attempts=self.max_retries,
    last_sqlstate=last_retry_sqlstate,
    message=last_retry_msg,
  )
}

///|
/// Compiles the set of SQL statements that `Engine::erase_subject` executes, exposed for
/// `EXPLAIN (COSTS OFF)` 0-Seq-Scan verification (`D-09.3`).
pub fn Engine::compile_erase_subject_sql(
  self : Engine,
  subject_entity : String,
) -> ReadOnlyArray[@sql_compiler.SqlPlanOp] raise EngineError {
  if !self.entity_map.contains(subject_entity) {
    raise EngineError::UnknownEntity(entity=subject_entity)
  }
  let erasure_plan : @plan.SubjectErasurePlan = match
    self.plan.erasure_plan(subject_entity) {
    Some(ep) => ep
    None =>
      {
        subject_entity,
        erasure_gate_id: 0L,
        targets: ReadOnlyArray::from_array([]),
        guarded_child_refs: ReadOnlyArray::from_array([]),
        guarded_descendant_paths: ReadOnlyArray::from_array([]),
        covered_entities: ReadOnlyArray::from_array([subject_entity]),
      }
  }
  let ops : Array[@sql_compiler.SqlPlanOp] = []
  ops.push(@sql_compiler.compile_subject_tombstone_lock_op(subject_entity))
  for
    group in group_erasure_targets_by_entity(
      self.sort_erasure_targets(erasure_plan.targets),
    ) {
    let (ent_name, ent_targets) = group
    match self.entity_map.get(ent_name) {
      Some(spec) =>
        ops.push(
          @sql_compiler.compile_subject_erase_business_table_merged_op(
            spec,
            ReadOnlyArray::from_array(ent_targets),
          ),
        )
      None => ()
    }
  }
  ops.push(@sql_compiler.compile_subject_erase_change_table_op(erasure_plan))
  if self.plan.outboxes().length() > 0 {
    ops.push(@sql_compiler.compile_subject_erase_outbox_table_op(erasure_plan))
  }
  ops.push(
    @sql_compiler.compile_subject_erase_idempotency_table_op(erasure_plan),
  )
  ops.push(@sql_compiler.compile_subject_erase_receipt_table_op(erasure_plan))
  let has_eps = self.plan.external_processes().length() > 0
  ops.push(
    @sql_compiler.compile_subject_erase_causal_root_table_op(
      erasure_plan,
      has_external_processes=has_eps,
    ),
  )
  if has_eps {
    ops.push(
      @sql_compiler.compile_subject_erase_ep_attempt_table_op(erasure_plan),
    )
  }
  ReadOnlyArray::from_array(ops)
}

///|
/// Classifies a PostgreSQL `format_type(atttypid, atttypmod)` string into a concrete
/// canary-match predicate expression, or `None` for any unknown / unsupported type
/// (Fail-Closed: never silently skips an unknown column type, `D-09.3`).
fn canary_match_predicate_for_pg_type(
  quoted_col : String,
  pg_type : String,
) -> String? {
  let t = pg_type.trim().to_owned()
  if t == "text" ||
    t == "character varying" ||
    t.has_prefix("character varying(") ||
    t == "character" ||
    t.has_prefix("character(") ||
    t == "name" ||
    t == "json" ||
    t == "jsonb" ||
    t == "bigint" ||
    t == "integer" ||
    t == "smallint" ||
    t == "boolean" ||
    t == "double precision" ||
    t == "real" ||
    t == "uuid" ||
    t == "date" ||
    t == "numeric" ||
    t.has_prefix("numeric(") ||
    t.has_prefix("timestamp") ||
    t.has_prefix("vector") ||
    t.has_suffix("[]") {
    return Some("strpos(\{quoted_col}::text, $1::text) > 0")
  }
  if t == "bytea" {
    return Some(
      "(strpos(encode(\{quoted_col}, 'escape'), $1::text) > 0 OR strpos(encode(\{quoted_col}, 'hex'), encode(convert_to($1::text, 'UTF8'), 'hex')) > 0)",
    )
  }
  None
}

///|
/// Dynamic zero-hardcoded-allowlist system-catalog canary scanner (`D-09.3`, `REQ-09 C5`):
/// Enumerates EVERY physical table in `pg_catalog.pg_tables WHERE schemaname = 'public'`
/// and EVERY non-system, non-dropped column via `pg_catalog.pg_attribute` + `format_type`.
/// Fails closed with `EngineError::SafetyViolation("UNSUPPORTED_CANARY_COLUMN_TYPE", ...)`
/// if any table contains an unrecognized column type.
pub async fn Engine::scan_canary_across_public_schema(
  self : Engine,
  canary : String,
) -> CanaryScanReport raise EngineError {
  if canary.length() == 0 {
    raise EngineError::InvalidParam(
      name="canary",
      reason="canary string must not be empty",
    )
  }
  let tbl_rows = self.driver.query(
    "SELECT tablename FROM pg_catalog.pg_tables WHERE schemaname = 'public' ORDER BY tablename COLLATE \"C\" ASC",
    [],
  ) catch {
    err => raise map_non_tx_driver_error(err)
  }
  let scanned_tables : Array[String] = []
  let hits : Array[CanaryHit] = []
  let mut columns_scanned : Int32 = 0
  let mut total_hits : Int32 = 0

  for trow in tbl_rows {
    let tbl_name = match trow.get_at(0) {
      Some(@driver.SqlValue::Text(s)) => s
      _ => continue
    }
    scanned_tables.push(tbl_name)

    let col_rows = self.driver.query(
      "SELECT a.attname::text, pg_catalog.format_type(a.atttypid, a.atttypmod)::text FROM pg_catalog.pg_attribute AS a JOIN pg_catalog.pg_class AS c ON c.oid = a.attrelid JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND c.relname = $1::text AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum ASC",
      [@driver.SqlValue::Text(tbl_name)],
    ) catch {
      err => raise map_non_tx_driver_error(err)
    }

    let qtbl = @sql_compiler.quote_pg_ident(tbl_name)
    for crow in col_rows {
      let col_name = match crow.get_at(0) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => continue
      }
      let pg_type = match crow.get_at(1) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
      let qcol = @sql_compiler.quote_pg_ident(col_name)
      let pred = match canary_match_predicate_for_pg_type(qcol, pg_type) {
        Some(p) => p
        None =>
          raise EngineError::SafetyViolation(
            kind="UNSUPPORTED_CANARY_COLUMN_TYPE",
            detail="table=\{tbl_name}, col=\{col_name}, type=\{pg_type}",
          )
      }
      columns_scanned = columns_scanned + 1
      let cnt_rows = self.driver.query(
        "SELECT COUNT(*) FROM \{qtbl} WHERE \{qcol} IS NOT NULL AND (\{pred})",
        [@driver.SqlValue::Text(canary)],
      ) catch {
        err => raise map_non_tx_driver_error(err)
      }
      let cnt : Int32 = if cnt_rows.length() > 0 {
        sql_value_as_int64(
          cnt_rows[0].get_at(0).unwrap_or(@driver.SqlValue::Int(0L)),
        )
        .unwrap_or(0L)
        .to_int()
      } else {
        0
      }
      if cnt > 0 {
        total_hits = total_hits + cnt
        hits.push({ table_name: tbl_name, col_name, hit_count: cnt, })
      }
    }
  }

  {
    tables_scanned: scanned_tables.length(),
    columns_scanned,
    total_hits,
    hits: ReadOnlyArray::from_array(hits),
    scanned_tables: ReadOnlyArray::from_array(scanned_tables),
  }
}
