///|
/// Installs all compiled PostgreSQL 18 DDL statements (entity tables, `_Change_`,
/// `_DispatchReached_`, `_FoldStage_<Entity>`, symmetric unique indexes, and synthesized
/// composite/vector indexes).
pub async fn Engine::install_schema(self : Engine) -> Unit raise EngineError {
  for stmt in self.compiled_sql.ddl_statements {
    let _ = self.driver.execute(stmt, []) catch {
      err => raise map_non_tx_driver_error(err)
    }
  }
}

///|
/// Capability-gated test/fixture helper to seed initial rows directly into PostgreSQL 18
/// and materialize their initial derived columns (`Count`/`Sum`/`SameRowScalar`/`Lookup`).
pub async fn Engine::seed_rows(
  self : Engine,
  _cap : @kernel.Cap,
  entity : String,
  rows : Array[Array[(String, @driver.SqlValue)]],
) -> Unit raise EngineError {
  let spec = match self.entity_map.get(entity) {
    Some(s) => s
    None => raise EngineError::UnknownEntity(entity~)
  }
  if rows.length() == 0 {
    return
  }
  let non_derived = @sql_compiler.non_derived_columns(spec)
  let tbl = @sql_compiler.quote_pg_ident(entity)
  let born_ids : Array[String] = []
  let col_vals : Array[Array[@driver.SqlValue]] = Array::makei(
    non_derived.length(),
    fn(_) { [] },
  )
  for r in rows {
    let rmap : Map[String, @driver.SqlValue] = Map([])
    for pair in r {
      rmap[pair.0] = pair.1
    }
    let pk = match rmap.get("id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ =>
        raise EngineError::InvalidParam(
          name="id",
          reason="seed_rows requires Text 'id' column on \{entity}",
        )
    }
    born_ids.push(pk)
    for i = 0; i < non_derived.length(); i = i + 1 {
      let c = non_derived[i]
      let v = rmap.get(c.name).unwrap_or(@driver.SqlValue::Null)
      col_vals[i].push(v)
    }
  }

  let buf = StringBuilder()
  buf.write_string("INSERT INTO \{tbl} (\"id\"")
  for c in non_derived {
    buf.write_string(", ")
    buf.write_string(@sql_compiler.quote_pg_ident(c.name))
  }
  buf.write_string(") SELECT b.row_id")
  for i = 0; i < non_derived.length(); i = i + 1 {
    buf.write_string(", ")
    buf.write_string(
      @sql_compiler.pg_cast_from_array_elem(
        "b.c\{i}",
        non_derived[i].value_type,
      ),
    )
  }
  buf.write_string(" FROM UNNEST($1::text[]")
  for i = 0; i < non_derived.length(); i = i + 1 {
    let slot = 2 + i
    let arr_ty = @sql_compiler.pg_array_type(non_derived[i].value_type)
    buf.write_string(", $\{slot}::\{arr_ty}")
  }
  buf.write_string(") AS b(row_id")
  for i = 0; i < non_derived.length(); i = i + 1 {
    buf.write_string(", c\{i}")
  }
  buf.write_string(")")

  let params : Array[@driver.SqlValue] = [
    @driver.SqlValue::Text(encode_pg_text_array(born_ids)),
  ]
  for i = 0; i < non_derived.length(); i = i + 1 {
    params.push(
      @driver.SqlValue::Text(
        encode_pg_sql_value_array(col_vals[i], non_derived[i].value_type),
      ),
    )
  }

  let _ = self.driver.execute(buf.to_string(), params) catch {
    err => raise map_non_tx_driver_error(err)
  }

  // Refresh derived columns in topological order so seeded DB state is 100% materialized.
  let tx = self.driver.begin_transaction(@driver.IsolationLevel::ReadCommitted) catch {
    err => raise map_non_tx_driver_error(err)
  }
  let refresh_res : Result[Unit, EngineError] = try {
    self.refresh_all_derived_in_tx(tx)
    Ok(())
  } catch {
    err => Err(err)
  }
  match refresh_res {
    Err(err) => {
      self.driver.rollback(tx) catch {
        _ => ()
      }
      raise err
    }
    Ok(_) =>
      self.driver.commit(tx) catch {
        err => raise map_non_tx_driver_error(err)
      }
  }
}

///|
/// Reads all rows of an entity table ordered by `"id" COLLATE "C" ASC`.
pub async fn Engine::read_table(
  self : Engine,
  entity : String,
) -> Array[@driver.SqlRow] raise EngineError {
  if !self.entity_map.contains(entity) {
    raise EngineError::UnknownEntity(entity~)
  }
  let tbl = @sql_compiler.quote_pg_ident(entity)
  self.driver.query("SELECT * FROM \{tbl} ORDER BY \"id\" COLLATE \"C\" ASC", []) catch {
    err => raise map_non_tx_driver_error(err)
  }
}

///|
/// Reads all `_Change_` audit rows for a committed transaction ordered by `"seq" ASC`.
pub async fn Engine::read_changes(
  self : Engine,
  tx_id : Int64,
) -> Array[@driver.SqlRow] raise EngineError {
  self.driver.query(
    "SELECT \"seq\", \"tx_id\", \"layer\", \"entity\", \"row_id\", \"col_name\", \"old_val\", \"new_val\", \"cause_name\", \"cause_ent\", \"cause_pk\", \"payload_index\" FROM \"_Change_\" WHERE \"tx_id\" = $1::bigint ORDER BY \"seq\" ASC",
    [@driver.SqlValue::Int(tx_id)],
  ) catch {
    err => raise map_non_tx_driver_error(err)
  }
}

///|
/// Internal typed `OrderedLateralLock` helper supporting any declared `ref_col` type
/// (`Text`, `Int64`, `Decimal`, `Bool`, `TimestampMs`) with typed PG array encoding (DEF-C25-03).
async fn Engine::execute_ordered_lateral_lock_typed(
  self : Engine,
  tx : &@driver.TransactionConn,
  entity : String,
  keys : Array[@driver.SqlValue],
  ref_col~ : String = "id",
  for_share~ : Bool = false,
  for_update~ : Bool = false,
) -> Array[String] raise EngineError {
  if !self.entity_map.contains(entity) {
    raise EngineError::UnknownEntity(entity~)
  }
  let ref_col_type = if ref_col == "id" {
    @ontology.ColumnValueType::Text
  } else {
    self.col_types
    .get(@ontology.ColRef::new(entity, ref_col))
    .unwrap_or(@ontology.ColumnValueType::Text)
  }
  let op = @sql_compiler.compile_ordered_lateral_lock_op(
    entity,
    ref_col~,
    for_share~,
    for_update~,
    ref_col_type~,
  )
  let sql = match op {
    @sql_compiler.SqlPlanOp::OrderedLateralLock(sql~, ..) => sql
    _ => ""
  }
  let arr_lit = encode_pg_sql_value_array(keys, ref_col_type)
  let rows = tx.query(sql, [@driver.SqlValue::Text(arr_lit)]) catch {
    err => raise map_tx_error(err, tx, during_commit=false)
  }
  self.record_executed_op_tag(op.op_tag())
  let locked_ids : Array[String] = []
  for r in rows {
    match r.get_at(0) {
      Some(@driver.SqlValue::Text(s)) => locked_ids.push(s)
      _ => ()
    }
  }
  locked_ids
}

///|
/// Acquires deduplicated, ascending `CROSS JOIN LATERAL` row locks on PG 18.
pub async fn Engine::execute_ordered_lateral_lock(
  self : Engine,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  entity : String,
  keys : Array[String],
  ref_col~ : String = "id",
  for_share~ : Bool = false,
) -> Array[String] raise EngineError {
  let typed_keys : Array[@driver.SqlValue] = []
  let ref_col_type = if ref_col == "id" {
    @ontology.ColumnValueType::Text
  } else {
    self.col_types
    .get(@ontology.ColRef::new(entity, ref_col))
    .unwrap_or(@ontology.ColumnValueType::Text)
  }
  for k in keys {
    match ref_col_type {
      @ontology.ColumnValueType::Int64
      | @ontology.ColumnValueType::TimestampMs =>
        typed_keys.push(@driver.SqlValue::Int(parse_int64_simple(k)))
      @ontology.ColumnValueType::Bool =>
        typed_keys.push(@driver.SqlValue::Bool(k == "true" || k == "t"))
      _ => typed_keys.push(@driver.SqlValue::Text(k))
    }
  }
  self.execute_ordered_lateral_lock_typed(
    tx,
    entity,
    typed_keys,
    ref_col~,
    for_share~,
  )
}

///|
/// Acquires a reader/writer fairness advisory lock gate inside an active PG 18 transaction (D-06.1).
pub async fn Engine::acquire_fairness_gate(
  self : Engine,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  bucket_key : Int64,
  exclusive~ : Bool,
) -> Unit raise EngineError {
  let op = @sql_compiler.compile_advisory_fairness_gate_op(
    bucket_key,
    exclusive~,
  )
  let sql = match op {
    @sql_compiler.SqlPlanOp::AdvisoryFairnessGate(sql~, ..) => sql
    _ => ""
  }
  let _ = tx.query(sql, [@driver.SqlValue::Int(bucket_key)]) catch {
    err => raise map_tx_error(err, tx, during_commit=false)
  }
  self.record_executed_op_tag(op.op_tag())
}

///|
fn map_tx_error(
  err : @driver.DriverError,
  tx : &@driver.TransactionConn,
  during_commit~ : Bool,
) -> EngineError {
  let hint = tx.last_constraint_name()
  let msg = driver_error_message(err)
  match err.classify(during_commit~, constraint_hint=hint) {
    @driver.DriverFailureKind::ConnectionLost =>
      EngineError::ConnectionLost(message=msg)
    @driver.DriverFailureKind::IndeterminateCommit =>
      EngineError::IndeterminateCommit(message=msg)
    @driver.DriverFailureKind::ConstraintRefused(sqlstate~, constraint~) => {
      // Map PostgreSQL primary key uniqueness conflict `<Entity>_pkey` directly to `DUPLICATE_PRIMARY_KEY:<Entity>`.
      if sqlstate == Some("23505") {
        match constraint {
          Some(cname) =>
            if cname.has_suffix("_pkey") && cname.length() > 5 {
              let ent = cname.clamped_view(end=cname.length() - 5).to_owned()
              return EngineError::Refused(code="DUPLICATE_PRIMARY_KEY:\{ent}")
            }
          None => ()
        }
      }
      EngineError::ConstraintRefused(sqlstate~, constraint~, message=msg)
    }
    @driver.DriverFailureKind::RetryableConflict => {
      let ss = extract_sqlstate_from_driver_error(err).unwrap_or("")
      EngineError::DriverFailure(message="RETRYABLE[\{ss}]:\{msg}")
    }
    @driver.DriverFailureKind::Other => EngineError::DriverFailure(message=msg)
  }
}

///|
fn parse_retryable_driver_failure(message : String) -> (Bool, String?, String) {
  if !message.has_prefix("RETRYABLE[") {
    return (false, None, message)
  }
  let rest = message.clamped_view(start=10).to_owned()
  let mut close_idx : Int32 = -1
  let chars : Array[Char] = rest.iter().collect()
  for i = 0; i < chars.length(); i = i + 1 {
    if chars[i] == ']' {
      close_idx = i
      break
    }
  }
  if close_idx < 0 {
    return (true, None, message)
  }
  let ss = rest.clamped_view(end=close_idx).to_owned()
  let after = if close_idx + 2 <= rest.length() {
    rest.clamped_view(start=close_idx + 2).to_owned()
  } else {
    rest
  }
  (true, if ss.length() > 0 { Some(ss) } else { None }, after)
}

///|
fn is_retryable_driver_error(
  err : @driver.DriverError,
  tx : &@driver.TransactionConn,
  during_commit~ : Bool,
) -> Bool {
  match
    err.classify(during_commit~, constraint_hint=tx.last_constraint_name()) {
    @driver.DriverFailureKind::RetryableConflict => true
    _ => false
  }
}

///|
fn extract_sqlstate_from_driver_error(err : @driver.DriverError) -> String? {
  match err {
    @driver.DriverError::RetryableConflict(sqlstate~, ..) => sqlstate
    @driver.DriverError::QueryFailed(sqlstate~, ..) => sqlstate
    _ => None
  }
}

///|
/// Unified natural-key grouping check delegating to `@sql_compiler.is_natural_key_grouping`
/// (covering BOTH `GroupAggregate` AND `Extremum`, multi-col AND 1-col non-FK including `"id"`).
fn is_natural_key_group_agg(
  engine : Engine,
  host_ent : String,
  source_ent : String,
  group_by_fks : ReadOnlyArray[@ontology.FkPair],
) -> Bool {
  @sql_compiler.is_natural_key_grouping(
    engine.plan,
    host_ent,
    source_ent,
    group_by_fks,
  )
}

///|
/// Executes the standalone deduplicated, `COLLATE "C"` ascending `"_GroupAnchor_"` pre-statement
/// UPSERT (D-05.1).
async fn Engine::execute_group_anchor_upsert_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  agg_ids : Array[String],
  key_hashes : Array[String],
) -> Unit raise EngineError {
  if agg_ids.length() == 0 {
    return
  }
  let op = @sql_compiler.compile_group_anchor_upsert_op()
  let sql = match op {
    @sql_compiler.SqlPlanOp::GroupAnchorUpsert(sql~) => sql
    _ => ""
  }
  let _ = tx.execute(sql, [
    @driver.SqlValue::Text(encode_pg_text_array(agg_ids)),
    @driver.SqlValue::Text(encode_pg_text_array(key_hashes)),
  ]) catch {
    err => raise map_tx_error(err, tx, during_commit=false)
  }
  self.record_executed_op_tag(op.op_tag())
}

///|
/// Encodes a list of multi-column key tuples as PostgreSQL typed array bind parameters
/// matching the declared `ColumnValueType` of each `parent_ref_col` on `host_ent`.
fn encode_key_tuple_params(
  tuples : Array[Array[@driver.SqlValue]],
  host_ent : String,
  group_by_fks : ReadOnlyArray[@ontology.FkPair],
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
) -> Array[@driver.SqlValue] {
  let k = group_by_fks.length()
  let params : Array[@driver.SqlValue] = []
  for i = 0; i < k; i = i + 1 {
    let pref = group_by_fks[i].parent_ref_col
    let ty = if pref == "id" {
      @ontology.ColumnValueType::Text
    } else {
      col_types
      .get(@ontology.ColRef::new(host_ent, pref))
      .unwrap_or(@ontology.ColumnValueType::Text)
    }
    let col_vals : Array[@driver.SqlValue] = []
    for t in tuples {
      col_vals.push(t[i])
    }
    params.push(@driver.SqlValue::Text(encode_pg_sql_value_array(col_vals, ty)))
  }
  params
}

///|
/// Parses a decoded escaped string tuple into typed `SqlValue`s for `encode_key_tuple_params`.
fn parse_decoded_tuple_to_sql_values(
  parts : Array[String],
  host_ent : String,
  group_by_fks : ReadOnlyArray[@ontology.FkPair],
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
) -> Array[@driver.SqlValue] {
  let out : Array[@driver.SqlValue] = []
  for i = 0; i < group_by_fks.length(); i = i + 1 {
    let s = if i < parts.length() { parts[i] } else { "" }
    let pref = group_by_fks[i].parent_ref_col
    let ty = if pref == "id" {
      @ontology.ColumnValueType::Text
    } else {
      col_types
      .get(@ontology.ColRef::new(host_ent, pref))
      .unwrap_or(@ontology.ColumnValueType::Text)
    }
    match ty {
      @ontology.ColumnValueType::Int64
      | @ontology.ColumnValueType::TimestampMs =>
        out.push(@driver.SqlValue::Int(parse_int64_simple(s)))
      @ontology.ColumnValueType::Bool =>
        out.push(@driver.SqlValue::Bool(s == "true" || s == "t" || s == "TRUE"))
      _ => out.push(@driver.SqlValue::Text(s))
    }
  }
  out
}

///|
/// Deterministic stable primary key for a `KeyedProjection` entity row matching PG SQL
/// (`id` directly when `key_cols == ["id"]`, else `"kp:" + sha256(escaped_tuple)`).
fn kp_deterministic_row_id(
  key_cols : ReadOnlyArray[String],
  parts : Array[String],
) -> String {
  if key_cols.length() == 1 && key_cols[0] == "id" {
    parts[0]
  } else {
    "kp:\{hash_group_key_tuple(parts)}"
  }
}

///|
fn kp_expr_only_reads_keys(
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
/// Computes merged layer-end net multiplicity & column deltas across ALL `KeyedProjection`
/// columns and ALL source streams (`source_entity` + `extra_sources`) of `host_spec`,
/// executes `IvmKeyedProjectionMerge` + (when needed) `IvmKeyedProjectionDeleteZero`,
/// and synchronizes `nxt`, `touched_ids_by_ent`, `updated_max_version_by_ent`,
/// `touched_ent_rows`, and `scalar_refreshed_rows`.
async fn Engine::execute_kp_layer_merge_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  host_spec : @ontology.EntitySpec,
  s0 : MemState,
  nxt : MemState,
  touched_ent_rows : Map[String, Map[String, Bool]],
  touched_ids_by_ent : Map[String, Map[String, Bool]],
  deleted_ids_by_ent : Map[String, Map[String, Bool]],
  updated_max_version_by_ent : Map[String, Int64],
  scalar_refreshed_rows : Map[String, Map[String, Bool]],
  kp_born_ids_by_ent : Map[String, Array[String]],
  kp_deleted_rows_by_ent : Map[
    String,
    Array[(String, Map[String, @driver.SqlValue])],
  ],
  created_ids_by_ent : Map[String, Array[String]],
  tx_initial_col_vals : Map[(String, String, String), @driver.SqlValue],
) -> Unit raise EngineError {
  let host_ent = host_spec.name()
  let (key_cols, kp_cols) = @sql_compiler.kp_entity_columns(host_spec)
  if key_cols.length() == 0 || kp_cols.length() == 0 {
    return
  }
  let is_pk_key = key_cols.length() == 1 && key_cols[0] == "id"
  let p = kp_cols.length()

  // Extract `(escaped_kstr, kp_id, kvals)` for a source row on `st`, normalizing `Decimal`
  // key values to the host column's declared `ColumnValueType::Decimal(scale~)` (`DEF-C29-05`).
  fn extract_src_kp_key(
    st : MemState,
    src_ent : String,
    srid : String,
  ) -> (String, String, Array[@driver.SqlValue])? raise EngineError {
    if st.get_row(src_ent, srid) is None {
      return None
    }
    let vals : Array[@driver.SqlValue] = []
    let parts : Array[String] = []
    for kc in key_cols {
      let v = if kc == "id" {
        @driver.SqlValue::Text(srid)
      } else {
        eval_cell_on_state(self, st, src_ent, srid, kc)
      }
      let kty = self.col_types.get(@ontology.ColRef::new(host_ent, kc))
      match sql_value_as_canonical_key_string(v, kty) {
        Some(ps) => {
          vals.push(v)
          parts.push(ps)
        }
        None => return None
      }
    }
    let kstr = encode_escaped_tuple(parts)
    let kp_id = kp_deterministic_row_id(key_cols, parts)
    Some((kstr, kp_id, vals))
  }

  let key_info : Map[String, (String, Array[@driver.SqlValue])] = Map([])
  let net_mult : Map[String, Int64] = Map([])
  let col_int_deltas : Array[Map[String, Int64]] = Array::makei(p, fn(_) {
    Map([])
  })
  let col_dec_deltas : Array[Map[String, (@bigint.BigInt, Int32)]] = Array::makei(
    p,
    fn(_) { Map([]) },
  )
  let col_has_val : Array[Map[String, Bool]] = Array::makei(p, fn(_) { Map([]) })
  let col_val_map : Array[Map[String, @driver.SqlValue]] = Array::makei(p, fn(
    _,
  ) {
    Map([])
  })
  let mut any_negative_mult = false

  // Map each `kp_cols[j]` to its full `DerivedDef::KeyedProjection`
  let kp_defs : Array[
    (
      String,
      @ontology.Expr,
      @ontology.ProjectionReducer?,
      @ontology.Expr?,
      ReadOnlyArray[@ontology.KeyedProjectionSource],
    ),
  ] = []
  for j = 0; j < p; j = j + 1 {
    let col_name = kp_cols[j].0
    for d in host_spec.derived() {
      if d.col() == col_name {
        match d.def() {
          @ontology.DerivedDef::KeyedProjection(
            source_entity~,
            value_expr~,
            reducer~,
            filter~,
            extra_sources~,
            ..
          ) =>
            kp_defs.push(
              (source_entity, value_expr, reducer, filter, extra_sources),
            )
          _ => ()
        }
      }
    }
  }
  if kp_defs.length() != p {
    return
  }

  for j = 0; j < p; j = j + 1 {
    let (primary_src, primary_val, primary_red, primary_flt, extra_srcs) = kp_defs[j]
    let (_, _, cty, _) = kp_cols[j]
    let is_dec = match cty {
      @ontology.ColumnValueType::Decimal(..) => true
      _ => false
    }
    let target_div_scale = match cty {
      @ontology.ColumnValueType::Decimal(scale~, ..) => Some(scale)
      _ => None
    }
    let streams : Array[
      (String, @ontology.Expr, @ontology.ProjectionReducer?, @ontology.Expr?),
    ] = [(primary_src, primary_val, primary_red, primary_flt)]
    for es in extra_srcs {
      streams.push((es.source_entity, es.value_expr, es.reducer, es.filter))
    }

    for stream in streams {
      let (src_ent, vexpr, red, flt) = stream
      let touched_src : Array[String] = []
      match touched_ent_rows.get(src_ent) {
        Some(rm) =>
          for srid, _ in rm {
            touched_src.push(srid)
          }
        None => ()
      }
      touched_src.sort_by(String::lexical_compare)
      if touched_src.length() == 0 {
        continue
      }
      let is_fd1 = match red {
        None => kp_expr_only_reads_keys(vexpr, src_ent, key_cols)
        _ => false
      }

      for srid in touched_src {
        let old_key = extract_src_kp_key(s0, src_ent, srid)
        let new_key = extract_src_kp_key(nxt, src_ent, srid)
        let old_active = match old_key {
          None => false
          Some(_) =>
            match flt {
              None => true
              Some(f) =>
                sql_value_as_bool(
                  eval_expr_on_single_state(self, s0, f, src_ent, srid),
                ) ==
                Some(true)
            }
        }
        let new_active = match new_key {
          None => false
          Some(_) =>
            match flt {
              None => true
              Some(f) =>
                sql_value_as_bool(
                  eval_expr_on_single_state(self, nxt, f, src_ent, srid),
                ) ==
                Some(true)
            }
        }
        if !old_active && !new_active {
          continue
        }
        let (kstr, kp_id, kvals) = match new_key {
          Some(t) => t
          None =>
            match old_key {
              Some(t) => t
              None => continue
            }
        }
        if !key_info.contains(kstr) {
          key_info[kstr] = (kp_id, kvals)
        }
        let row_md : Int64 = (if new_active { 1L } else { 0L }) -
          (if old_active { 1L } else { 0L })
        if row_md < 0L {
          any_negative_mult = true
        }
        net_mult[kstr] = net_mult.get(kstr).unwrap_or(0L) + row_md

        match red {
          Some(@ontology.ProjectionReducer::Count) =>
            col_int_deltas[j][kstr] = col_int_deltas[j].get(kstr).unwrap_or(0L) +
              row_md
          Some(@ontology.ProjectionReducer::Sum(se)) => {
            if old_active {
              let ov = eval_expr_on_single_state(
                self,
                s0,
                se,
                src_ent,
                srid,
                target_div_scale~,
              )
              if is_dec {
                match sql_value_as_decimal_pair(ov) {
                  Some((u, sc)) =>
                    match col_dec_deltas[j].get(kstr) {
                      None => col_dec_deltas[j][kstr] = (-u, sc)
                      Some((au, asc)) =>
                        col_dec_deltas[j][kstr] = decimal_sub(au, asc, u, sc)
                    }
                  None => ()
                }
              } else {
                let n = sql_value_as_int64(ov).unwrap_or(0L)
                col_int_deltas[j][kstr] = col_int_deltas[j]
                  .get(kstr)
                  .unwrap_or(0L) -
                  n
              }
            }
            if new_active {
              let nv = eval_expr_on_single_state(
                self,
                nxt,
                se,
                src_ent,
                srid,
                target_div_scale~,
              )
              if is_dec {
                match sql_value_as_decimal_pair(nv) {
                  Some((u, sc)) =>
                    match col_dec_deltas[j].get(kstr) {
                      None => col_dec_deltas[j][kstr] = (u, sc)
                      Some((au, asc)) =>
                        col_dec_deltas[j][kstr] = decimal_add(au, asc, u, sc)
                    }
                  None => ()
                }
              } else {
                let n = sql_value_as_int64(nv).unwrap_or(0L)
                col_int_deltas[j][kstr] = col_int_deltas[j]
                  .get(kstr)
                  .unwrap_or(0L) +
                  n
              }
            }
          }
          None =>
            if new_active {
              let nv = eval_expr_on_single_state(
                self,
                nxt,
                vexpr,
                src_ent,
                srid,
                target_div_scale~,
              )
              col_has_val[j][kstr] = true
              col_val_map[j][kstr] = nv
            } else if old_active && !is_fd1 {
              // FD-2 superkey row became inactive: clear value unless another stream set it active
              if !col_has_val[j].contains(kstr) {
                col_has_val[j][kstr] = true
                col_val_map[j][kstr] = @driver.SqlValue::Null
              }
            }
        }
      }
    }
  }

  // Filter to keys with non-zero net multiplicity or any column change, sorted by `kp_id COLLATE "C" ASC`
  let zero_bi = @bigint.BigInt::from_int(0)
  let active_kstrs : Array[(String, String)] = []
  for kstr, info in key_info {
    let nm = net_mult.get(kstr).unwrap_or(0L)
    let mut changed = nm != 0L
    if !changed {
      for j = 0; j < p; j = j + 1 {
        let (_, red, cty, _) = kp_cols[j]
        match red {
          Some(@ontology.ProjectionReducer::Count) =>
            if col_int_deltas[j].get(kstr).unwrap_or(0L) != 0L {
              changed = true
              break
            }
          Some(@ontology.ProjectionReducer::Sum(_)) =>
            match cty {
              @ontology.ColumnValueType::Decimal(..) =>
                match col_dec_deltas[j].get(kstr) {
                  Some((u, _)) =>
                    if u != zero_bi {
                      changed = true
                      break
                    }
                  None => ()
                }
              _ =>
                if col_int_deltas[j].get(kstr).unwrap_or(0L) != 0L {
                  changed = true
                  break
                }
            }
          None =>
            if col_has_val[j].get(kstr).unwrap_or(false) {
              changed = true
              break
            }
        }
      }
    }
    if changed {
      active_kstrs.push((info.0, kstr))
    }
  }
  if active_kstrs.length() == 0 {
    return
  }
  active_kstrs.sort_by(fn(a, b) { a.0.lexical_compare(b.0) })

  let kp_ids_arr : Array[String] = []
  let key_val_cols : Array[Array[@driver.SqlValue]] = Array::makei(
    key_cols.length(),
    fn(_) { [] },
  )
  let net_mult_arr : Array[Int64] = []
  let kstr_by_kp_id : Map[String, String] = Map([])
  for pair in active_kstrs {
    let kp_id = pair.0
    let kstr = pair.1
    let (_, kvals) = key_info[kstr]
    kp_ids_arr.push(kp_id)
    kstr_by_kp_id[kp_id] = kstr
    for ki = 0; ki < key_cols.length(); ki = ki + 1 {
      key_val_cols[ki].push(kvals[ki])
    }
    net_mult_arr.push(net_mult.get(kstr).unwrap_or(0L))
  }

  let params : Array[@driver.SqlValue] = [
    @driver.SqlValue::Text(encode_pg_text_array(kp_ids_arr)),
  ]
  if !is_pk_key {
    for ki = 0; ki < key_cols.length(); ki = ki + 1 {
      let ty = self.col_types
        .get(@ontology.ColRef::new(host_ent, key_cols[ki]))
        .unwrap_or(@ontology.ColumnValueType::Text)
      params.push(
        @driver.SqlValue::Text(encode_pg_sql_value_array(key_val_cols[ki], ty)),
      )
    }
  }
  params.push(@driver.SqlValue::Text(encode_pg_int64_array(net_mult_arr)))

  for j = 0; j < p; j = j + 1 {
    let (_, red, cty, _) = kp_cols[j]
    match red {
      Some(@ontology.ProjectionReducer::Count) => {
        let arr : Array[Int64] = []
        for pair in active_kstrs {
          arr.push(col_int_deltas[j].get(pair.1).unwrap_or(0L))
        }
        params.push(@driver.SqlValue::Text(encode_pg_int64_array(arr)))
      }
      Some(@ontology.ProjectionReducer::Sum(_)) =>
        match cty {
          @ontology.ColumnValueType::Decimal(..) => {
            let arr : Array[@driver.SqlValue] = []
            for pair in active_kstrs {
              let (u, sc) = col_dec_deltas[j]
                .get(pair.1)
                .unwrap_or((zero_bi, 0))
              arr.push(@driver.SqlValue::decimal_from_unscaled(u, scale=sc))
            }
            params.push(
              @driver.SqlValue::Text(
                encode_pg_sql_value_array(
                  arr,
                  @ontology.ColumnValueType::Decimal(precision=38, scale=0),
                ),
              ),
            )
          }
          _ => {
            let arr : Array[Int64] = []
            for pair in active_kstrs {
              arr.push(col_int_deltas[j].get(pair.1).unwrap_or(0L))
            }
            params.push(@driver.SqlValue::Text(encode_pg_int64_array(arr)))
          }
        }
      None => {
        let harr : Array[Bool] = []
        let varr : Array[@driver.SqlValue] = []
        for pair in active_kstrs {
          let h = col_has_val[j].get(pair.1).unwrap_or(false)
          harr.push(h)
          varr.push(
            col_val_map[j].get(pair.1).unwrap_or(@driver.SqlValue::Null),
          )
        }
        params.push(@driver.SqlValue::Text(encode_pg_bool_array(harr)))
        params.push(
          @driver.SqlValue::Text(encode_pg_sql_value_array(varr, cty)),
        )
      }
    }
  }

  let kp_watch_cols : Array[String] = []
  let host_watch_set : Map[String, Bool] = Map([])
  for wc in timer_watch_cols_for_entity(self, host_ent) {
    host_watch_set[wc] = true
  }
  for kc in kp_cols {
    if host_watch_set.contains(kc.0) {
      kp_watch_cols.push(kc.0)
    }
  }
  let merge_op = @sql_compiler.compile_keyed_projection_merge_op(
    host_spec,
    self.col_types,
    old_watch_cols=ReadOnlyArray::from_array(kp_watch_cols),
  )
  let merge_sql = match merge_op {
    @sql_compiler.SqlPlanOp::IvmKeyedProjectionMerge(sql~, ..) => sql
    _ => ""
  }
  let res_rows = tx.query(merge_sql, params) catch {
    err => raise map_tx_error(err, tx, during_commit=false)
  }
  self.record_executed_op_tag(merge_op.op_tag())

  let dead_ids : Array[String] = []
  let hr_map = match scalar_refreshed_rows.get(host_ent) {
    Some(m) => m
    None => {
      let m : Map[String, Bool] = Map([])
      scalar_refreshed_rows[host_ent] = m
      m
    }
  }
  let tr_map = match touched_ent_rows.get(host_ent) {
    Some(m) => m
    None => {
      let m : Map[String, Bool] = Map([])
      touched_ent_rows[host_ent] = m
      m
    }
  }

  for rr in res_rows {
    let rid = match rr.get_at(0) {
      Some(@driver.SqlValue::Text(s)) => s
      _ => continue
    }
    let ver = sql_value_as_int64(
      rr.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
    ).unwrap_or(0L)
    let mult = sql_value_as_int64(
      rr.get_at(2).unwrap_or(@driver.SqlValue::Int(0L)),
    ).unwrap_or(0L)
    let is_born = match rr.get_at(3) {
      Some(@driver.SqlValue::Bool(b)) => b
      _ => false
    }
    if mult <= 0L {
      dead_ids.push(rid)
    } else {
      if is_born {
        match kp_born_ids_by_ent.get(host_ent) {
          Some(arr) => arr.push(rid)
          None => kp_born_ids_by_ent[host_ent] = [rid]
        }
        match created_ids_by_ent.get(host_ent) {
          Some(arr) => arr.push(rid)
          None => created_ids_by_ent[host_ent] = [rid]
        }
      }
      record_touched_row_and_version(
        touched_ids_by_ent, updated_max_version_by_ent, host_ent, rid, ver,
      )
      if kp_watch_cols.length() > 0 {
        match rr.get_at(4) {
          Some(raw_j) =>
            record_tx_initial_vals_from_json(
              self, tx_initial_col_vals, host_ent, rid, raw_j,
            )
          None => ()
        }
      }
      hr_map[rid] = true
      tr_map[rid] = true
      // Keep `nxt` synchronized for downstream IVM/gates in the same tx
      let row_map = nxt.ensure_row(host_ent, rid)
      row_map["id"] = @driver.SqlValue::Text(rid)
      match kstr_by_kp_id.get(rid) {
        Some(kstr) =>
          match key_info.get(kstr) {
            Some((_, kvals)) =>
              for ki = 0; ki < key_cols.length(); ki = ki + 1 {
                if key_cols[ki] != "id" {
                  row_map[key_cols[ki]] = kvals[ki]
                }
              }
            None => ()
          }
        None => ()
      }
      row_map["_version"] = @driver.SqlValue::Int(ver)
      for j = 0; j < p; j = j + 1 {
        let cname = kp_cols[j].0
        row_map[cname] = eval_cell_on_state(self, nxt, host_ent, rid, cname)
      }
    }
  }

  if any_negative_mult || dead_ids.length() > 0 {
    // Capture key values of deleted rows BEFORE removing from PG / `nxt` so downstream
    // `Lookup` hosts can be ordered-locked and nullified (`DEF-C29-04`).
    if dead_ids.length() > 0 {
      let del_arr = match kp_deleted_rows_by_ent.get(host_ent) {
        Some(arr) => arr
        None => {
          let arr : Array[(String, Map[String, @driver.SqlValue])] = []
          kp_deleted_rows_by_ent[host_ent] = arr
          arr
        }
      }
      for did in dead_ids {
        let dcols : Map[String, @driver.SqlValue] = Map([])
        match s0.get_row(host_ent, did) {
          Some(old_r) =>
            for k, v in old_r {
              dcols[k] = v
            }
          None => ()
        }
        dcols["id"] = @driver.SqlValue::Text(did)
        match kstr_by_kp_id.get(did) {
          Some(kstr) =>
            match key_info.get(kstr) {
              Some((_, kvals)) =>
                for ki = 0; ki < key_cols.length(); ki = ki + 1 {
                  if key_cols[ki] != "id" {
                    dcols[key_cols[ki]] = kvals[ki]
                  }
                }
              None => ()
            }
          None => ()
        }
        del_arr.push((did, dcols))
      }
    }
    let del_op = @sql_compiler.compile_keyed_projection_delete_zero_op(host_ent)
    let del_sql = match del_op {
      @sql_compiler.SqlPlanOp::IvmKeyedProjectionDeleteZero(sql~, ..) => sql
      _ => ""
    }
    let del_rows = tx.query(del_sql, [
      @driver.SqlValue::Text(encode_pg_text_array(dead_ids)),
    ]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(del_op.op_tag())
    let pruned_set : Map[String, Bool] = Map([])
    for dr in del_rows {
      match dr.get_at(0) {
        Some(@driver.SqlValue::Text(did)) => {
          pruned_set[did] = true
          record_deleted_row_and_invalidate_version(
            touched_ids_by_ent, deleted_ids_by_ent, updated_max_version_by_ent, host_ent,
            did,
          )
        }
        _ => ()
      }
    }
    if pruned_set.length() > 0 {
      match created_ids_by_ent.get(host_ent) {
        Some(arr) => {
          let kept : Array[String] = []
          for x in arr {
            if !pruned_set.contains(x) {
              kept.push(x)
            }
          }
          created_ids_by_ent[host_ent] = kept
        }
        None => ()
      }
    }
    match nxt.tables.get(host_ent) {
      Some(tbl_map) =>
        for did in dead_ids {
          tbl_map.remove(did)
          tr_map[did] = true
        }
      None => ()
    }
  }
}

///|
/// Refreshes all materialized derived columns (`SameRowScalar`, all `GroupAggregate`s,
/// `Extremum`, `Lookup`, and `KeyedProjection`) in `DerivedGraphPlan::topo_order` on the live PostgreSQL 18 transaction.
async fn Engine::refresh_all_derived_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
) -> Unit raise EngineError {
  let kp_refreshed_hosts : Map[String, Bool] = Map([])
  for d_cr in self.plan.derived_graph().topo_order {
    match self.derived_defs.get(d_cr) {
      None => ()
      Some(@ontology.DerivedDef::SameRowScalar(..)) =>
        match
          @sql_compiler.compile_same_row_scalar_cols_refresh_sql(
            self.plan,
            d_cr.entity,
            ReadOnlyArray::from_array([d_cr.col]),
          ) {
          Some(sql) => {
            let tbl = @sql_compiler.quote_pg_ident(d_cr.entity)
            let id_rows = tx.query("SELECT \"id\" FROM \{tbl}", []) catch {
              err => raise map_tx_error(err, tx, during_commit=false)
            }
            let ids : Array[String] = []
            for r in id_rows {
              match r.get_at(0) {
                Some(@driver.SqlValue::Text(s)) => ids.push(s)
                _ => ()
              }
            }
            if ids.length() > 0 {
              let _ = tx.query(sql, [
                @driver.SqlValue::Text(encode_pg_text_array(ids)),
              ]) catch {
                err => raise map_tx_error(err, tx, during_commit=false)
              }
              self.record_executed_op_tag(
                @sql_compiler.PlanOpTag::IvmSameRowScalarRefreshTag,
              )
            }
          }
          None => ()
        }
      Some(
        @ontology.DerivedDef::GroupAggregate(
          source_entity~,
          group_by_fks~,
          agg~,
          filter~,
        ),
      ) =>
        if group_by_fks.length() >= 1 {
          let src_subst = @sql_compiler.build_same_row_scalar_subst_map(
            self.plan,
            source_entity,
            table_alias="s",
          )
          let sql = @sql_compiler.compile_group_agg_recompute_sql(
            d_cr.entity,
            d_cr.col,
            source_entity,
            group_by_fks,
            agg,
            filter,
            self.col_types,
            src_subst,
          )
          let host_tbl = @sql_compiler.quote_pg_ident(d_cr.entity)
          let id_rows = tx.query("SELECT \"id\" FROM \{host_tbl}", []) catch {
            err => raise map_tx_error(err, tx, during_commit=false)
          }
          let ids : Array[String] = []
          for r in id_rows {
            match r.get_at(0) {
              Some(@driver.SqlValue::Text(s)) => ids.push(s)
              _ => ()
            }
          }
          if ids.length() > 0 {
            let _ = tx.execute(sql, [
              @driver.SqlValue::Text(encode_pg_text_array(ids)),
            ]) catch {
              err => raise map_tx_error(err, tx, during_commit=false)
            }
          }
        }
      Some(
        @ontology.DerivedDef::Extremum(
          source_entity~,
          group_by_fks~,
          kind~,
          order_col~,
          value_col~,
          filter~,
        ),
      ) =>
        if group_by_fks.length() >= 1 {
          let src_subst = @sql_compiler.build_same_row_scalar_subst_map(
            self.plan,
            source_entity,
            table_alias="s",
          )
          let sql = @sql_compiler.compile_extremum_recompute_sql(
            d_cr.entity,
            d_cr.col,
            source_entity,
            group_by_fks,
            kind,
            order_col,
            value_col,
            filter,
            self.col_types,
            src_subst,
          )
          let host_tbl = @sql_compiler.quote_pg_ident(d_cr.entity)
          let id_rows = tx.query("SELECT \"id\" FROM \{host_tbl}", []) catch {
            err => raise map_tx_error(err, tx, during_commit=false)
          }
          let ids : Array[String] = []
          for r in id_rows {
            match r.get_at(0) {
              Some(@driver.SqlValue::Text(s)) => ids.push(s)
              _ => ()
            }
          }
          if ids.length() > 0 {
            let _ = tx.execute(sql, [
              @driver.SqlValue::Text(encode_pg_text_array(ids)),
            ]) catch {
              err => raise map_tx_error(err, tx, during_commit=false)
            }
          }
        }
      Some(
        @ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, target_col~),
      ) => {
        let op = @sql_compiler.compile_lookup_refresh_op(
          d_cr.entity,
          d_cr.col,
          target_entity,
          pointer_fk.child_fk_col,
          pointer_fk.parent_ref_col,
          target_col,
        )
        let sql = match op {
          @sql_compiler.SqlPlanOp::IvmLookupRefresh(sql~, ..) => sql
          _ => ""
        }
        let host_tbl = @sql_compiler.quote_pg_ident(d_cr.entity)
        let id_rows = tx.query("SELECT \"id\" FROM \{host_tbl}", []) catch {
          err => raise map_tx_error(err, tx, during_commit=false)
        }
        let ids : Array[String] = []
        for r in id_rows {
          match r.get_at(0) {
            Some(@driver.SqlValue::Text(s)) => ids.push(s)
            _ => ()
          }
        }
        if ids.length() > 0 {
          let _ = tx.execute(sql, [
            @driver.SqlValue::Text(encode_pg_text_array(ids)),
          ]) catch {
            err => raise map_tx_error(err, tx, during_commit=false)
          }
        }
      }
      Some(@ontology.DerivedDef::KeyedProjection(..)) =>
        if !kp_refreshed_hosts.contains(d_cr.entity) {
          kp_refreshed_hosts[d_cr.entity] = true
          match self.entity_map.get(d_cr.entity) {
            Some(host_spec) => {
              let src_ents : Array[String] = []
              let src_seen : Map[String, Bool] = Map([])
              for dd in host_spec.derived() {
                match dd.def() {
                  @ontology.DerivedDef::KeyedProjection(
                    source_entity~,
                    extra_sources~,
                    ..
                  ) => {
                    if !src_seen.contains(source_entity) {
                      src_seen[source_entity] = true
                      src_ents.push(source_entity)
                    }
                    for es in extra_sources {
                      if !src_seen.contains(es.source_entity) {
                        src_seen[es.source_entity] = true
                        src_ents.push(es.source_entity)
                      }
                    }
                  }
                  _ => ()
                }
              }
              let cur_st = self.load_s0_snapshot_in_tx(tx, src_ents)
              let host_tbl = @sql_compiler.quote_pg_ident(d_cr.entity)
              let _ = tx.execute("DELETE FROM \{host_tbl}", []) catch {
                err => raise map_tx_error(err, tx, during_commit=false)
              }
              let touched_src : Map[String, Map[String, Bool]] = Map([])
              for se in src_ents {
                let rm : Map[String, Bool] = Map([])
                for rid in cur_st.sorted_row_ids(se) {
                  rm[rid] = true
                }
                touched_src[se] = rm
              }
              self.execute_kp_layer_merge_in_tx(
                tx,
                host_spec,
                MemState::new(),
                cur_st,
                touched_src,
                Map([]),
                Map([]),
                Map([]),
                Map([]),
                Map([]),
                Map([]),
                Map([]),
                Map([]),
              )
            }
            None => ()
          }
        }
    }
  }
}

///|
/// Performs targeted PostgreSQL 18 IVM refresh after a layer's writes commit into the tx:
/// - Standalone deduplicated `_GroupAnchor_` pre-statement for natural-key `GroupAggregate`s
/// - `SameRowScalar`: topological symbol-substituted `UPDATE` on affected rows
/// - Single- or multi-column `GroupAggregate` (`Count`, `Sum`, `Average`, `WeightedSum`,
///   `Any`, `Every`): delta `UPDATE` for existing host rows (`RETURNING _new_ver`) +
///   exact-once indexed recompute for newly born host rows
/// - `Extremum` (`Latest`/`Earliest`): full-child-write host-locking `CROSS JOIN LATERAL
///   (... ORDER BY ... LIMIT 1)` (`RETURNING _new_ver`) + indexed recompute for newly born hosts
/// - `Lookup`: ordered-lock host refresh + reverse refresh for target changes
async fn Engine::refresh_layer_ivm_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  s0 : MemState,
  nxt : MemState,
  net_births : Map[String, Array[(String, Map[String, @driver.SqlValue])]],
  net_updates : Map[String, Array[(String, Map[String, @driver.SqlValue])]],
  net_deletes : Map[String, Array[(String, Map[String, @driver.SqlValue])]],
  created_ids_by_ent : Map[String, Array[String]],
  touched_ids_by_ent : Map[String, Map[String, Bool]],
  deleted_ids_by_ent : Map[String, Map[String, Bool]],
  updated_max_version_by_ent : Map[String, Int64],
  already_anchored_pairs : Map[(String, String), Bool],
  tx_initial_col_vals : Map[(String, String, String), @driver.SqlValue],
) -> Unit raise EngineError {
  // Collect touched columns and touched row IDs per entity
  let touched_ent_rows : Map[String, Map[String, Bool]] = Map([])
  let deleted_ent_rows : Map[String, Map[String, Bool]] = Map([])
  let touched_cols : Map[@ontology.ColRef, Bool] = Map([])

  for ent, births in net_births {
    let rm = match touched_ent_rows.get(ent) {
      Some(m) => m
      None => {
        let m : Map[String, Bool] = Map([])
        touched_ent_rows[ent] = m
        m
      }
    }
    for b in births {
      rm[b.0] = true
      touched_cols[@ontology.ColRef::new(ent, "id")] = true
      for col, _ in b.1 {
        touched_cols[@ontology.ColRef::new(ent, col)] = true
      }
    }
  }
  for ent, upds in net_updates {
    let rm = match touched_ent_rows.get(ent) {
      Some(m) => m
      None => {
        let m : Map[String, Bool] = Map([])
        touched_ent_rows[ent] = m
        m
      }
    }
    for u in upds {
      rm[u.0] = true
      for col, _ in u.1 {
        touched_cols[@ontology.ColRef::new(ent, col)] = true
      }
    }
  }
  for ent, dels in net_deletes {
    let rm = match touched_ent_rows.get(ent) {
      Some(m) => m
      None => {
        let m : Map[String, Bool] = Map([])
        touched_ent_rows[ent] = m
        m
      }
    }
    let dm = match deleted_ent_rows.get(ent) {
      Some(m) => m
      None => {
        let m : Map[String, Bool] = Map([])
        deleted_ent_rows[ent] = m
        m
      }
    }
    for d in dels {
      rm[d.0] = true
      if nxt.get_row(ent, d.0) is None {
        dm[d.0] = true
      }
      touched_cols[@ontology.ColRef::new(ent, "id")] = true
      match self.entity_map.get(ent) {
        Some(sp) =>
          for cdecl in sp.columns() {
            match cdecl.role {
              @ontology.ColumnRoleKind::Derived => ()
              _ => touched_cols[@ontology.ColRef::new(ent, cdecl.name)] = true
            }
          }
        None => ()
      }
    }
  }

  // Compute affected derived columns via transitive closure
  let affected_derived : Map[@ontology.ColRef, Bool] = Map([])
  for cr, _ in touched_cols {
    for dcr in self.plan.derived_graph().closure_of(cr) {
      affected_derived[dcr] = true
    }
  }
  // Also refresh derived columns on newly born host rows!
  for ent, births in net_births {
    if births.length() > 0 {
      match self.entity_map.get(ent) {
        Some(spec) =>
          for d in spec.derived() {
            affected_derived[@ontology.ColRef::new(d.entity(), d.col())] = true
          }
        None => ()
      }
    }
  }

  if affected_derived.length() == 0 {
    return
  }

  // Helper: extracts a non-null key tuple `(escaped_key_str, sql_values, string_parts)` from `st`,
  // normalizing `Decimal` columns to their declared `ColumnValueType::Decimal(scale~)` (`DEF-C29-05`).
  fn extract_row_key_tuple(
    st : MemState,
    ent : String,
    rid : String,
    cols : Array[String],
  ) -> (String, Array[@driver.SqlValue], Array[String])? raise EngineError {
    if st.get_row(ent, rid) is None {
      return None
    }
    let vals : Array[@driver.SqlValue] = []
    let parts : Array[String] = []
    for cname in cols {
      let v = if cname == "id" {
        @driver.SqlValue::Text(rid)
      } else {
        eval_cell_on_state(self, st, ent, rid, cname)
      }
      let kty = self.col_types.get(@ontology.ColRef::new(ent, cname))
      match sql_value_as_canonical_key_string(v, kty) {
        Some(s) => {
          vals.push(v)
          parts.push(s)
        }
        None => return None
      }
    }
    Some((encode_escaped_tuple(parts), vals, parts))
  }

  // 0. Standalone deduplicated `_GroupAnchor_` pre-statement for any unanchored natural-key groups
  let anchor_agg_ids : Array[String] = []
  let anchor_hashes : Array[String] = []
  for d_cr in self.plan.derived_graph().topo_order {
    if !affected_derived.contains(d_cr) {
      continue
    }
    match self.derived_defs.get(d_cr) {
      Some(
        @ontology.DerivedDef::GroupAggregate(source_entity~, group_by_fks~, ..),
      )
      | Some(@ontology.DerivedDef::Extremum(source_entity~, group_by_fks~, ..)) =>
        if is_natural_key_group_agg(
            self,
            d_cr.entity,
            source_entity,
            group_by_fks,
          ) {
          let agg_id = "\{d_cr.entity}.\{d_cr.col}"
          let src_fk_cols : Array[String] = []
          let host_pref_cols : Array[String] = []
          for fk in group_by_fks {
            src_fk_cols.push(fk.child_fk_col)
            host_pref_cols.push(fk.parent_ref_col)
          }
          match touched_ent_rows.get(source_entity) {
            Some(rm) =>
              for srid, _ in rm {
                for snap in [s0, nxt] {
                  match
                    extract_row_key_tuple(
                      snap, source_entity, srid, src_fk_cols,
                    ) {
                    Some((_, _, parts)) => {
                      let h = hash_group_key_tuple(parts)
                      if !already_anchored_pairs.contains((agg_id, h)) {
                        already_anchored_pairs[(agg_id, h)] = true
                        anchor_agg_ids.push(agg_id)
                        anchor_hashes.push(h)
                      }
                    }
                    None => ()
                  }
                }
              }
            None => ()
          }
          match net_births.get(d_cr.entity) {
            Some(bs) =>
              for b in bs {
                match
                  extract_row_key_tuple(nxt, d_cr.entity, b.0, host_pref_cols) {
                  Some((_, _, parts)) => {
                    let h = hash_group_key_tuple(parts)
                    if !already_anchored_pairs.contains((agg_id, h)) {
                      already_anchored_pairs[(agg_id, h)] = true
                      anchor_agg_ids.push(agg_id)
                      anchor_hashes.push(h)
                    }
                  }
                  None => ()
                }
              }
            None => ()
          }
        }
      _ => ()
    }
  }
  if anchor_agg_ids.length() > 0 {
    self.execute_group_anchor_upsert_in_tx(tx, anchor_agg_ids, anchor_hashes)
  }

  let scalar_refreshed_rows : Map[String, Map[String, Bool]] = Map([])
  let kp_refreshed_hosts : Map[String, Bool] = Map([])
  let kp_born_ids_by_ent : Map[String, Array[String]] = Map([])
  let kp_deleted_rows_by_ent : Map[
    String,
    Array[(String, Map[String, @driver.SqlValue])],
  ] = Map([])
  let lookup_anchored_keys : Map[(String, String, String, String), Bool] = Map([])
  let lookup_direct_col_done : Map[@ontology.ColRef, Bool] = Map([])
  let lookup_reverse_col_done : Map[@ontology.ColRef, Bool] = Map([])

  // Build `G_tbl`-ordered topological schedule over `affected_derived` (`DEF-C47-02`):
  // preserves 100% of derived DAG dependencies while breaking ties by `G_tbl.entity_lock_order`
  // so independent delta-scoped IVM hosts lock in strictly ascending `G_tbl` order!
  let ivm_lock_ord : Map[String, Int32] = Map([])
  for pair in self.plan.table_write_graph().entity_lock_order {
    ivm_lock_ord[pair.0] = pair.1
  }
  let raw_topo = self.plan.derived_graph().topo_order
  let aff_nodes : Array[@ontology.ColRef] = []
  let aff_pos : Map[@ontology.ColRef, Int32] = Map([])
  for cr in raw_topo {
    if affected_derived.contains(cr) {
      aff_pos[cr] = aff_nodes.length()
      aff_nodes.push(cr)
    }
  }
  let na = aff_nodes.length()
  let dep_adj : Array[Array[Int32]] = Array::makei(na, fn(_) { [] })
  let dep_indeg : Array[Int32] = Array::make(na, 0)
  for u = 0; u < na; u = u + 1 {
    for down in self.plan.derived_graph().closure_of(aff_nodes[u]) {
      match aff_pos.get(down) {
        Some(v) if v != u => {
          dep_adj[u].push(v)
          dep_indeg[v] = dep_indeg[v] + 1
        }
        _ => ()
      }
    }
  }
  let ready_aff : Array[Int32] = []
  for u = 0; u < na; u = u + 1 {
    if dep_indeg[u] == 0 {
      ready_aff.push(u)
    }
  }
  let topo_order : Array[@ontology.ColRef] = []
  while ready_aff.length() > 0 {
    let mut best = 0
    for i = 1; i < ready_aff.length(); i = i + 1 {
      let ca = aff_nodes[ready_aff[i]]
      let cb = aff_nodes[ready_aff[best]]
      let oa = ivm_lock_ord.get(ca.entity).unwrap_or(999999)
      let ob = ivm_lock_ord.get(cb.entity).unwrap_or(999999)
      let better = if oa != ob {
        oa < ob
      } else {
        let ec = ca.entity.lexical_compare(cb.entity)
        if ec != 0 {
          ec < 0
        } else {
          ready_aff[i] < ready_aff[best]
        }
      }
      if better {
        best = i
      }
    }
    let u = ready_aff.remove(best)
    topo_order.push(aff_nodes[u])
    for v in dep_adj[u] {
      dep_indeg[v] = dep_indeg[v] - 1
      if dep_indeg[v] == 0 {
        ready_aff.push(v)
      }
    }
  }
  for topo_idx = 0; topo_idx < topo_order.length(); topo_idx = topo_idx + 1 {
    let d_cr = topo_order[topo_idx]
    if !affected_derived.contains(d_cr) {
      continue
    }
    match self.derived_defs.get(d_cr) {
      None => ()
      Some(@ontology.DerivedDef::SameRowScalar(..)) => {
        let del_map = deleted_ent_rows.get(d_cr.entity)
        let row_set : Map[String, Bool] = Map([])
        match touched_ent_rows.get(d_cr.entity) {
          Some(rm) =>
            for rid, _ in rm {
              let is_del = match del_map {
                Some(dm) => dm.contains(rid)
                None => false
              }
              if !is_del {
                row_set[rid] = true
              }
            }
          None => ()
        }
        match scalar_refreshed_rows.get(d_cr.entity) {
          Some(rm) =>
            for rid, _ in rm {
              let is_del = match del_map {
                Some(dm) => dm.contains(rid)
                None => false
              }
              if !is_del {
                row_set[rid] = true
              }
            }
          None => ()
        }
        if row_set.length() > 0 {
          match
            @sql_compiler.compile_same_row_scalar_cols_refresh_sql(
              self.plan,
              d_cr.entity,
              ReadOnlyArray::from_array([d_cr.col]),
            ) {
            Some(sql) => {
              let ids : Array[String] = []
              for rid, _ in row_set {
                ids.push(rid)
              }
              ids.sort_by(String::lexical_compare)
              let sc_rows = tx.query(sql, [
                @driver.SqlValue::Text(encode_pg_text_array(ids)),
              ]) catch {
                err => raise map_tx_error(err, tx, during_commit=false)
              }
              self.record_executed_op_tag(
                @sql_compiler.PlanOpTag::IvmSameRowScalarRefreshTag,
              )
              let d_cty = self.col_types.get(d_cr)
              for sr in sc_rows {
                match sr.get_at(0) {
                  Some(@driver.SqlValue::Text(srid)) => {
                    let old_v = parse_old_text_sql_value(
                      sr.get_at(1).unwrap_or(@driver.SqlValue::Null),
                      d_cty,
                    )
                    record_tx_initial_col_val(
                      tx_initial_col_vals,
                      d_cr.entity,
                      srid,
                      d_cr.col,
                      old_v,
                    )
                  }
                  _ => ()
                }
              }
              // Keep in-memory `nxt` synchronized for any downstream same-tx readers
              for rid in ids {
                let v = eval_cell_on_state(
                  self,
                  nxt,
                  d_cr.entity,
                  rid,
                  d_cr.col,
                )
                match nxt.get_row(d_cr.entity, rid) {
                  Some(r) => r[d_cr.col] = v
                  None => ()
                }
              }
            }
            None => ()
          }
        }
      }
      Some(
        @ontology.DerivedDef::GroupAggregate(
          source_entity~,
          group_by_fks~,
          agg~,
          filter~,
        ),
      ) =>
        if group_by_fks.length() >= 1 {
          let src_fk_cols : Array[String] = []
          let host_pref_cols : Array[String] = []
          for fk in group_by_fks {
            src_fk_cols.push(fk.child_fk_col)
            host_pref_cols.push(fk.parent_ref_col)
          }
          let host_col_ty = self.col_types
            .get(d_cr)
            .unwrap_or(@ontology.ColumnValueType::Int64)
          let uses_dec_delta = match agg {
            @ontology.AggOp::Average(..) | @ontology.AggOp::WeightedSum(..) =>
              true
            @ontology.AggOp::Sum(_) =>
              match host_col_ty {
                @ontology.ColumnValueType::Decimal(..) => true
                _ => false
              }
            _ => false
          }
          let is_avg = match agg {
            @ontology.AggOp::Average(..) => true
            _ => false
          }

          // Track newly born hosts separately (they need exact-once indexed recompute, not delta)
          let born_host_ids : Array[String] = []
          match net_births.get(d_cr.entity) {
            Some(bs) =>
              for b in bs {
                born_host_ids.push(b.0)
              }
            None => ()
          }
          let born_ref_keys : Map[String, Bool] = Map([])
          for hid in born_host_ids {
            match extract_row_key_tuple(nxt, d_cr.entity, hid, host_pref_cols) {
              Some((kstr, _, _)) => born_ref_keys[kstr] = true
              None => ()
            }
          }

          // Compute exact per-key-tuple delta from touched source rows (`s0` vs `nxt`)
          let touched_src : Array[String] = []
          match touched_ent_rows.get(source_entity) {
            Some(rm) =>
              for rid, _ in rm {
                touched_src.push(rid)
              }
            None => ()
          }
          touched_src.sort_by(String::lexical_compare)

          let key_vals_by_str : Map[String, Array[@driver.SqlValue]] = Map([])
          let int_deltas : Map[String, Int64] = Map([])
          let dec_deltas : Map[String, (@bigint.BigInt, Int32)] = Map([])
          let cnt_deltas : Map[String, Int64] = Map([])

          fn eval_src_contrib(
            st : MemState,
            srid : String,
          ) -> (String, Array[@driver.SqlValue], @driver.SqlValue)? raise EngineError {
            let (kstr, kvals, _) = match
              extract_row_key_tuple(st, source_entity, srid, src_fk_cols) {
              Some(t) => t
              None => return None
            }
            match filter {
              Some(f) => {
                let fv = eval_expr_on_single_state(
                  self, st, f, source_entity, srid,
                )
                if sql_value_as_bool(fv) != Some(true) {
                  return None
                }
              }
              None => ()
            }
            match agg {
              @ontology.AggOp::Count =>
                Some((kstr, kvals, @driver.SqlValue::Int(1L)))
              @ontology.AggOp::Sum(expr)
              | @ontology.AggOp::Average(expr~, ..) => {
                let ev = eval_expr_on_single_state(
                  self, st, expr, source_entity, srid,
                )
                if ev.is_null() {
                  None
                } else {
                  Some((kstr, kvals, ev))
                }
              }
              @ontology.AggOp::WeightedSum(value~, weight~) => {
                let vv = eval_expr_on_single_state(
                  self, st, value, source_entity, srid,
                )
                let wv = eval_expr_on_single_state(
                  self, st, weight, source_entity, srid,
                )
                match
                  (sql_value_as_decimal_pair(vv), sql_value_as_decimal_pair(wv)) {
                  (Some((vu, vs)), Some((wu, ws))) =>
                    Some(
                      (
                        kstr,
                        kvals,
                        @driver.SqlValue::decimal_from_unscaled(
                          vu * wu,
                          scale=vs + ws,
                        ),
                      ),
                    )
                  _ => None
                }
              }
              @ontology.AggOp::Any(expr) => {
                let ev = eval_expr_on_single_state(
                  self, st, expr, source_entity, srid,
                )
                if sql_value_as_bool(ev) == Some(true) {
                  Some((kstr, kvals, @driver.SqlValue::Int(1L)))
                } else {
                  None
                }
              }
              @ontology.AggOp::Every(expr) => {
                let ev = eval_expr_on_single_state(
                  self, st, expr, source_entity, srid,
                )
                if sql_value_as_bool(ev) != Some(true) {
                  Some((kstr, kvals, @driver.SqlValue::Int(1L)))
                } else {
                  None
                }
              }
            }
          }

          fn add_delta_entry(
            kstr : String,
            kvals : Array[@driver.SqlValue],
            v : @driver.SqlValue,
            sign : Int64,
          ) -> Unit {
            if !key_vals_by_str.contains(kstr) {
              key_vals_by_str[kstr] = kvals
            }
            if is_avg {
              cnt_deltas[kstr] = cnt_deltas.get(kstr).unwrap_or(0L) + sign
            }
            if uses_dec_delta {
              match sql_value_as_decimal_pair(v) {
                Some((u, sc)) => {
                  let signed_u = if sign < 0L { -u } else { u }
                  match dec_deltas.get(kstr) {
                    None => dec_deltas[kstr] = (signed_u, sc)
                    Some((au, asc)) =>
                      dec_deltas[kstr] = decimal_add(au, asc, signed_u, sc)
                  }
                }
                None => ()
              }
            } else {
              let n = sql_value_as_int64(v).unwrap_or(0L) * sign
              int_deltas[kstr] = int_deltas.get(kstr).unwrap_or(0L) + n
            }
          }

          for srid in touched_src {
            match eval_src_contrib(s0, srid) {
              Some((kstr, kvals, v)) => add_delta_entry(kstr, kvals, v, -1L)
              None => ()
            }
            match eval_src_contrib(nxt, srid) {
              Some((kstr, kvals, v)) => add_delta_entry(kstr, kvals, v, 1L)
              None => ()
            }
          }

          // 1. Delta UPDATE on existing host rows (`IvmCountSumDelta`)
          let delta_key_strs : Array[String] = []
          let zero_bi = @bigint.BigInt::from_int(0)
          for kstr, _ in key_vals_by_str {
            if born_ref_keys.contains(kstr) {
              continue
            }
            let non_zero = if uses_dec_delta {
              let sum_nz = match dec_deltas.get(kstr) {
                Some((u, _)) => u != zero_bi
                None => false
              }
              let cnt_nz = is_avg && cnt_deltas.get(kstr).unwrap_or(0L) != 0L
              sum_nz || cnt_nz
            } else {
              int_deltas.get(kstr).unwrap_or(0L) != 0L
            }
            if non_zero {
              delta_key_strs.push(kstr)
            }
          }
          delta_key_strs.sort_by(String::lexical_compare)

          if delta_key_strs.length() > 0 {
            let delta_tuples : Array[Array[@driver.SqlValue]] = []
            let delta_int_vals : Array[Int64] = []
            let delta_dec_vals : Array[@driver.SqlValue] = []
            let delta_cnt_vals : Array[Int64] = []
            for kstr in delta_key_strs {
              delta_tuples.push(key_vals_by_str[kstr])
              if uses_dec_delta {
                let (u, sc) = dec_deltas.get(kstr).unwrap_or((zero_bi, 0))
                delta_dec_vals.push(
                  @driver.SqlValue::decimal_from_unscaled(u, scale=sc),
                )
                if is_avg {
                  delta_cnt_vals.push(cnt_deltas.get(kstr).unwrap_or(0L))
                }
              } else {
                delta_int_vals.push(int_deltas.get(kstr).unwrap_or(0L))
              }
            }
            let op = @sql_compiler.compile_group_agg_delta_op(
              d_cr.entity,
              d_cr.col,
              source_entity,
              group_by_fks,
              agg,
              self.col_types,
            )
            let sql = match op {
              @sql_compiler.SqlPlanOp::IvmCountSumDelta(sql~, ..) => sql
              _ => ""
            }
            let params = encode_key_tuple_params(
              delta_tuples,
              d_cr.entity,
              group_by_fks,
              self.col_types,
            )
            if uses_dec_delta {
              params.push(
                @driver.SqlValue::Text(
                  encode_pg_sql_value_array(
                    delta_dec_vals,
                    @ontology.ColumnValueType::Decimal(precision=38, scale=0),
                  ),
                ),
              )
              if is_avg {
                params.push(
                  @driver.SqlValue::Text(encode_pg_int64_array(delta_cnt_vals)),
                )
              }
            } else {
              params.push(
                @driver.SqlValue::Text(encode_pg_int64_array(delta_int_vals)),
              )
            }
            let ivm_rows = tx.query(sql, params) catch {
              err => raise map_tx_error(err, tx, during_commit=false)
            }
            self.record_executed_op_tag(op.op_tag())
            let hr_map = match scalar_refreshed_rows.get(d_cr.entity) {
              Some(m) => m
              None => {
                let m : Map[String, Bool] = Map([])
                scalar_refreshed_rows[d_cr.entity] = m
                m
              }
            }
            // Propagate incremented host `_version` & exact pre-UPDATE `OLD.<col>` directly from `RETURNING`
            let d_cty = self.col_types.get(d_cr)
            for ir in ivm_rows {
              match ir.get_at(0) {
                Some(@driver.SqlValue::Text(hrid)) => {
                  let hver = sql_value_as_int64(
                    ir.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
                  ).unwrap_or(0L)
                  record_touched_row_and_version(
                    touched_ids_by_ent,
                    updated_max_version_by_ent,
                    d_cr.entity,
                    hrid,
                    hver,
                  )
                  let old_v = parse_old_text_sql_value(
                    ir.get_at(2).unwrap_or(@driver.SqlValue::Null),
                    d_cty,
                  )
                  record_tx_initial_col_val(
                    tx_initial_col_vals,
                    d_cr.entity,
                    hrid,
                    d_cr.col,
                    old_v,
                  )
                  hr_map[hrid] = true
                  let new_val = eval_cell_on_state(
                    self,
                    nxt,
                    d_cr.entity,
                    hrid,
                    d_cr.col,
                  )
                  match nxt.get_row(d_cr.entity, hrid) {
                    Some(r) => r[d_cr.col] = new_val
                    None => ()
                  }
                }
                _ => ()
              }
            }
          }

          // 2. Exact-once indexed recompute for newly born host rows (D-05.1)
          if born_host_ids.length() > 0 {
            born_host_ids.sort_by(String::lexical_compare)
            let src_subst = @sql_compiler.build_same_row_scalar_subst_map(
              self.plan,
              source_entity,
              table_alias="s",
            )
            let sql = @sql_compiler.compile_group_agg_recompute_sql(
              d_cr.entity,
              d_cr.col,
              source_entity,
              group_by_fks,
              agg,
              filter,
              self.col_types,
              src_subst,
            )
            let _ = tx.execute(sql, [
              @driver.SqlValue::Text(encode_pg_text_array(born_host_ids)),
            ]) catch {
              err => raise map_tx_error(err, tx, during_commit=false)
            }
            self.record_executed_op_tag(
              @sql_compiler.PlanOpTag::IvmCountSumDeltaTag,
            )
            let hr_map = match scalar_refreshed_rows.get(d_cr.entity) {
              Some(m) => m
              None => {
                let m : Map[String, Bool] = Map([])
                scalar_refreshed_rows[d_cr.entity] = m
                m
              }
            }
            for hid in born_host_ids {
              hr_map[hid] = true
              let new_val = eval_cell_on_state(
                self,
                nxt,
                d_cr.entity,
                hid,
                d_cr.col,
              )
              match nxt.get_row(d_cr.entity, hid) {
                Some(r) => r[d_cr.col] = new_val
                None => ()
              }
            }
          }
        }
      Some(
        @ontology.DerivedDef::Extremum(
          source_entity~,
          group_by_fks~,
          kind~,
          order_col~,
          value_col~,
          filter~,
        ),
      ) =>
        if group_by_fks.length() >= 1 {
          let src_fk_cols : Array[String] = []
          let host_pref_cols : Array[String] = []
          for fk in group_by_fks {
            src_fk_cols.push(fk.child_fk_col)
            host_pref_cols.push(fk.parent_ref_col)
          }
          let born_host_ids : Array[String] = []
          match net_births.get(d_cr.entity) {
            Some(bs) =>
              for b in bs {
                born_host_ids.push(b.0)
              }
            None => ()
          }
          let born_ref_keys : Map[String, Bool] = Map([])
          for hid in born_host_ids {
            match extract_row_key_tuple(nxt, d_cr.entity, hid, host_pref_cols) {
              Some((kstr, _, _)) => born_ref_keys[kstr] = true
              None => ()
            }
          }

          // Collect ALL affected host key tuples from BOTH s0 and nxt (every child write locks host, D-05.2)
          let affected_key_vals : Map[String, Array[@driver.SqlValue]] = Map([])
          match touched_ent_rows.get(source_entity) {
            Some(rm) =>
              for srid, _ in rm {
                for snap in [s0, nxt] {
                  match
                    extract_row_key_tuple(
                      snap, source_entity, srid, src_fk_cols,
                    ) {
                    Some((kstr, kvals, _)) =>
                      if !born_ref_keys.contains(kstr) &&
                        !affected_key_vals.contains(kstr) {
                        affected_key_vals[kstr] = kvals
                      }
                    None => ()
                  }
                }
              }
            None => ()
          }

          let ext_key_strs : Array[String] = []
          for kstr, _ in affected_key_vals {
            ext_key_strs.push(kstr)
          }
          ext_key_strs.sort_by(String::lexical_compare)
          let src_subst = @sql_compiler.build_same_row_scalar_subst_map(
            self.plan,
            source_entity,
            table_alias="s",
          )

          if ext_key_strs.length() > 0 {
            let ext_tuples : Array[Array[@driver.SqlValue]] = []
            for kstr in ext_key_strs {
              ext_tuples.push(affected_key_vals[kstr])
            }
            let op = @sql_compiler.compile_extremum_refresh_op(
              d_cr.entity,
              d_cr.col,
              source_entity,
              group_by_fks,
              kind,
              order_col,
              value_col,
              filter,
              self.col_types,
              src_subst,
            )
            let sql = match op {
              @sql_compiler.SqlPlanOp::IvmExtremumRefresh(sql~, ..) => sql
              _ => ""
            }
            let params = encode_key_tuple_params(
              ext_tuples,
              d_cr.entity,
              group_by_fks,
              self.col_types,
            )
            let ext_rows = tx.query(sql, params) catch {
              err => raise map_tx_error(err, tx, during_commit=false)
            }
            self.record_executed_op_tag(op.op_tag())
            let hr_map = match scalar_refreshed_rows.get(d_cr.entity) {
              Some(m) => m
              None => {
                let m : Map[String, Bool] = Map([])
                scalar_refreshed_rows[d_cr.entity] = m
                m
              }
            }
            let d_cty = self.col_types.get(d_cr)
            for er in ext_rows {
              match er.get_at(0) {
                Some(@driver.SqlValue::Text(hrid)) => {
                  let hver = sql_value_as_int64(
                    er.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
                  ).unwrap_or(0L)
                  record_touched_row_and_version(
                    touched_ids_by_ent,
                    updated_max_version_by_ent,
                    d_cr.entity,
                    hrid,
                    hver,
                  )
                  let old_v = parse_old_text_sql_value(
                    er.get_at(2).unwrap_or(@driver.SqlValue::Null),
                    d_cty,
                  )
                  record_tx_initial_col_val(
                    tx_initial_col_vals,
                    d_cr.entity,
                    hrid,
                    d_cr.col,
                    old_v,
                  )
                  hr_map[hrid] = true
                  let new_val = eval_cell_on_state(
                    self,
                    nxt,
                    d_cr.entity,
                    hrid,
                    d_cr.col,
                  )
                  match nxt.get_row(d_cr.entity, hrid) {
                    Some(r) => r[d_cr.col] = new_val
                    None => ()
                  }
                }
                _ => ()
              }
            }
          }

          if born_host_ids.length() > 0 {
            born_host_ids.sort_by(String::lexical_compare)
            let sql = @sql_compiler.compile_extremum_recompute_sql(
              d_cr.entity,
              d_cr.col,
              source_entity,
              group_by_fks,
              kind,
              order_col,
              value_col,
              filter,
              self.col_types,
              src_subst,
            )
            let _ = tx.execute(sql, [
              @driver.SqlValue::Text(encode_pg_text_array(born_host_ids)),
            ]) catch {
              err => raise map_tx_error(err, tx, during_commit=false)
            }
            self.record_executed_op_tag(
              @sql_compiler.PlanOpTag::IvmExtremumRefreshTag,
            )
            let hr_map = match scalar_refreshed_rows.get(d_cr.entity) {
              Some(m) => m
              None => {
                let m : Map[String, Bool] = Map([])
                scalar_refreshed_rows[d_cr.entity] = m
                m
              }
            }
            for hid in born_host_ids {
              hr_map[hid] = true
              let new_val = eval_cell_on_state(
                self,
                nxt,
                d_cr.entity,
                hid,
                d_cr.col,
              )
              match nxt.get_row(d_cr.entity, hid) {
                Some(r) => r[d_cr.col] = new_val
                None => ()
              }
            }
          }
        }
      Some(@ontology.DerivedDef::Lookup(pointer_fk~, target_entity~, ..)) => {
        // Compute derived columns still pending later in `topo_order` so we only
        // batch Lookup columns whose target columns are already finalized.
        let pending_derived : Map[@ontology.ColRef, Bool] = Map([])
        for pi = topo_idx + 1; pi < topo_order.length(); pi = pi + 1 {
          let pcr = topo_order[pi]
          if affected_derived.contains(pcr) {
            pending_derived[pcr] = true
          }
        }
        let akey = (
          d_cr.entity,
          pointer_fk.child_fk_col,
          target_entity,
          pointer_fk.parent_ref_col,
        )

        // 1. Host birth or pointer switch: execute Target Write Version-Bump Anchor
        //    (`UPDATE "Target" SET "_version" = "_version" + 1 WHERE "<parent_ref_col>" = ... RETURNING _row_id, _new_ver`)
        //    then refresh ALL ready Lookup columns sharing this pointer in ONE atomic `UPDATE`.
        if !lookup_direct_col_done.contains(d_cr) {
          let host_born = net_births.get(d_cr.entity).unwrap_or([])
          let host_upds = net_updates.get(d_cr.entity).unwrap_or([])
          let direct_host_seen : Map[String, Bool] = Map([])
          let direct_host_ids : Array[String] = []
          for b in host_born {
            if !direct_host_seen.contains(b.0) {
              direct_host_seen[b.0] = true
              direct_host_ids.push(b.0)
            }
          }
          for u in host_upds {
            if u.1.contains(pointer_fk.child_fk_col) &&
              !direct_host_seen.contains(u.0) {
              direct_host_seen[u.0] = true
              direct_host_ids.push(u.0)
            }
          }
          if direct_host_ids.length() > 0 {
            let direct_pairs : Array[(String, String)] = []
            for ci = topo_idx; ci < topo_order.length(); ci = ci + 1 {
              let cr2 = topo_order[ci]
              if cr2.entity != d_cr.entity ||
                !affected_derived.contains(cr2) ||
                lookup_direct_col_done.contains(cr2) {
                continue
              }
              match self.derived_defs.get(cr2) {
                Some(
                  @ontology.DerivedDef::Lookup(
                    pointer_fk=pfk2,
                    target_entity=te2,
                    target_col=tc2,
                  ),
                ) if te2 == target_entity &&
                  pfk2.child_fk_col == pointer_fk.child_fk_col &&
                  pfk2.parent_ref_col == pointer_fk.parent_ref_col &&
                  !pending_derived.contains(@ontology.ColRef::new(te2, tc2)) => {
                  lookup_direct_col_done[cr2] = true
                  direct_pairs.push((cr2.col, tc2))
                }
                _ => ()
              }
            }
            if direct_pairs.length() > 0 {
              direct_host_ids.sort_by(String::lexical_compare)
              if !lookup_anchored_keys.contains(akey) {
                lookup_anchored_keys[akey] = true
                let anchor_op = @sql_compiler.compile_lookup_target_anchor_op(
                  d_cr.entity,
                  pointer_fk.child_fk_col,
                  target_entity,
                  pointer_fk.parent_ref_col,
                )
                let anchor_sql = match anchor_op {
                  @sql_compiler.SqlPlanOp::IvmLookupTargetAnchor(sql~, ..) =>
                    sql
                  _ => ""
                }
                let arows = tx.query(anchor_sql, [
                  @driver.SqlValue::Text(encode_pg_text_array(direct_host_ids)),
                ]) catch {
                  err => raise map_tx_error(err, tx, during_commit=false)
                }
                self.record_executed_op_tag(anchor_op.op_tag())
                for ar in arows {
                  match ar.get_at(0) {
                    Some(@driver.SqlValue::Text(trid)) => {
                      let tver = sql_value_as_int64(
                        ar.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
                      ).unwrap_or(0L)
                      record_touched_row_and_version(
                        touched_ids_by_ent, updated_max_version_by_ent, target_entity,
                        trid, tver,
                      )
                    }
                    _ => ()
                  }
                }
              }

              let sql = @sql_compiler.compile_lookup_multi_refresh_sql(
                d_cr.entity,
                pointer_fk.child_fk_col,
                target_entity,
                pointer_fk.parent_ref_col,
                ReadOnlyArray::from_array(direct_pairs),
              )
              let drows = tx.query(sql, [
                @driver.SqlValue::Text(encode_pg_text_array(direct_host_ids)),
              ]) catch {
                err => raise map_tx_error(err, tx, during_commit=false)
              }
              self.record_executed_op_tag(
                @sql_compiler.PlanOpTag::IvmLookupRefreshTag,
              )
              for dr in drows {
                match dr.get_at(0) {
                  Some(@driver.SqlValue::Text(hrid)) =>
                    for dpi = 0; dpi < direct_pairs.length(); dpi = dpi + 1 {
                      let dcol = direct_pairs[dpi].0
                      let d_cty = self.col_types.get(
                        @ontology.ColRef::new(d_cr.entity, dcol),
                      )
                      let old_v = parse_old_text_sql_value(
                        dr.get_at(1 + dpi).unwrap_or(@driver.SqlValue::Null),
                        d_cty,
                      )
                      record_tx_initial_col_val(
                        tx_initial_col_vals,
                        d_cr.entity,
                        hrid,
                        dcol,
                        old_v,
                      )
                    }
                  _ => ()
                }
              }
              let hr_map = match scalar_refreshed_rows.get(d_cr.entity) {
                Some(m) => m
                None => {
                  let m : Map[String, Bool] = Map([])
                  scalar_refreshed_rows[d_cr.entity] = m
                  m
                }
              }
              let tr_map = match touched_ent_rows.get(d_cr.entity) {
                Some(m) => m
                None => {
                  let m : Map[String, Bool] = Map([])
                  touched_ent_rows[d_cr.entity] = m
                  m
                }
              }
              for hid in direct_host_ids {
                hr_map[hid] = true
                tr_map[hid] = true
                for dp in direct_pairs {
                  let new_val = eval_cell_on_state(
                    self,
                    nxt,
                    d_cr.entity,
                    hid,
                    dp.0,
                  )
                  match nxt.get_row(d_cr.entity, hid) {
                    Some(r) => r[dp.0] = new_val
                    None => ()
                  }
                }
              }
            }
          }
        }

        // 2. Target birth (including deferred-FK target-born-after-host backfill and KeyedProjection
        //    births), target attribute update, or KeyedProjection net-zero row deletion (`DEF-C29-04`):
        //    independent post-write ordered reverse refresh (`ORDER BY h."id" COLLATE "C" ASC
        //    FOR NO KEY UPDATE OF h`, bumps host `_version` ONCE per pointer group & returns `(_row_id, _new_ver)`).
        if !lookup_reverse_col_done.contains(d_cr) {
          let target_born = net_births.get(target_entity).unwrap_or([])
          let target_upds = net_updates.get(target_entity).unwrap_or([])
          let target_kp_born = kp_born_ids_by_ent
            .get(target_entity)
            .unwrap_or([])
          let target_kp_deleted = kp_deleted_rows_by_ent
            .get(target_entity)
            .unwrap_or([])
          let target_phys_deleted = net_deletes.get(target_entity).unwrap_or([])
          let all_target_deleted : Array[
            (String, Map[String, @driver.SqlValue]),
          ] = []
          for drow in target_kp_deleted {
            all_target_deleted.push(drow)
          }
          for drow in target_phys_deleted {
            all_target_deleted.push(drow)
          }
          let rev_tgt_seen : Map[String, Bool] = Map([])
          let rev_target_ids : Array[String] = []
          let rev_pairs : Array[(String, String)] = []
          let del_cols : Array[String] = []
          for ci = topo_idx; ci < topo_order.length(); ci = ci + 1 {
            let cr2 = topo_order[ci]
            if cr2.entity != d_cr.entity ||
              !affected_derived.contains(cr2) ||
              lookup_reverse_col_done.contains(cr2) {
              continue
            }
            match self.derived_defs.get(cr2) {
              Some(
                @ontology.DerivedDef::Lookup(
                  pointer_fk=pfk2,
                  target_entity=te2,
                  target_col=tc2,
                ),
              ) if te2 == target_entity &&
                pfk2.child_fk_col == pointer_fk.child_fk_col &&
                pfk2.parent_ref_col == pointer_fk.parent_ref_col &&
                !pending_derived.contains(@ontology.ColRef::new(te2, tc2)) => {
                let mut col_triggered = false
                for tb in target_born {
                  col_triggered = true
                  if !rev_tgt_seen.contains(tb.0) {
                    rev_tgt_seen[tb.0] = true
                    rev_target_ids.push(tb.0)
                  }
                }
                for kbid in target_kp_born {
                  col_triggered = true
                  if !rev_tgt_seen.contains(kbid) {
                    rev_tgt_seen[kbid] = true
                    rev_target_ids.push(kbid)
                  }
                }
                for tu in target_upds {
                  if tu.1.contains(tc2) || tu.1.contains(pfk2.parent_ref_col) {
                    col_triggered = true
                    if !rev_tgt_seen.contains(tu.0) {
                      rev_tgt_seen[tu.0] = true
                      rev_target_ids.push(tu.0)
                    }
                  }
                }
                if self.derived_defs.contains(@ontology.ColRef::new(te2, tc2)) {
                  match scalar_refreshed_rows.get(te2) {
                    Some(rm) =>
                      for trid, _ in rm {
                        col_triggered = true
                        if !rev_tgt_seen.contains(trid) {
                          rev_tgt_seen[trid] = true
                          rev_target_ids.push(trid)
                        }
                      }
                    None => ()
                  }
                }
                lookup_reverse_col_done[cr2] = true
                if col_triggered {
                  rev_pairs.push((cr2.col, tc2))
                }
                if all_target_deleted.length() > 0 {
                  del_cols.push(cr2.col)
                }
              }
              _ => ()
            }
          }
          if rev_target_ids.length() > 0 && rev_pairs.length() > 0 {
            rev_target_ids.sort_by(String::lexical_compare)
            let rev_sql = @sql_compiler.compile_lookup_multi_reverse_refresh_sql(
              d_cr.entity,
              pointer_fk.child_fk_col,
              target_entity,
              pointer_fk.parent_ref_col,
              ReadOnlyArray::from_array(rev_pairs),
            )
            let rrows = tx.query(rev_sql, [
              @driver.SqlValue::Text(encode_pg_text_array(rev_target_ids)),
            ]) catch {
              err => raise map_tx_error(err, tx, during_commit=false)
            }
            self.record_executed_op_tag(
              @sql_compiler.PlanOpTag::IvmLookupReverseRefreshTag,
            )
            let hr_map = match scalar_refreshed_rows.get(d_cr.entity) {
              Some(m) => m
              None => {
                let m : Map[String, Bool] = Map([])
                scalar_refreshed_rows[d_cr.entity] = m
                m
              }
            }
            let tr_map = match touched_ent_rows.get(d_cr.entity) {
              Some(m) => m
              None => {
                let m : Map[String, Bool] = Map([])
                touched_ent_rows[d_cr.entity] = m
                m
              }
            }
            for rr in rrows {
              match rr.get_at(0) {
                Some(@driver.SqlValue::Text(hrid)) => {
                  let hver = sql_value_as_int64(
                    rr.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
                  ).unwrap_or(0L)
                  record_touched_row_and_version(
                    touched_ids_by_ent,
                    updated_max_version_by_ent,
                    d_cr.entity,
                    hrid,
                    hver,
                  )
                  hr_map[hrid] = true
                  tr_map[hrid] = true
                  for rpi = 0; rpi < rev_pairs.length(); rpi = rpi + 1 {
                    let rp = rev_pairs[rpi]
                    let d_cty = self.col_types.get(
                      @ontology.ColRef::new(d_cr.entity, rp.0),
                    )
                    let old_v = parse_old_text_sql_value(
                      rr.get_at(2 + rpi).unwrap_or(@driver.SqlValue::Null),
                      d_cty,
                    )
                    record_tx_initial_col_val(
                      tx_initial_col_vals,
                      d_cr.entity,
                      hrid,
                      rp.0,
                      old_v,
                    )
                    let new_val = eval_cell_on_state(
                      self,
                      nxt,
                      d_cr.entity,
                      hrid,
                      rp.0,
                    )
                    match nxt.get_row(d_cr.entity, hrid) {
                      Some(r) => r[rp.0] = new_val
                      None => ()
                    }
                  }
                }
                _ => ()
              }
            }
          }
          // Nullify hosts whose referenced `KeyedProjection` or physically deleted target row was deleted (`DEF-C29-04`, `F-06`)
          if all_target_deleted.length() > 0 && del_cols.length() > 0 {
            let pref_col = pointer_fk.parent_ref_col
            let pref_ty = self.col_types
              .get(@ontology.ColRef::new(target_entity, pref_col))
              .unwrap_or(@ontology.ColumnValueType::Text)
            let del_ref_seen : Map[String, Bool] = Map([])
            let del_ref_vals : Array[@driver.SqlValue] = []
            for drow in all_target_deleted {
              let rv = if pref_col == "id" {
                @driver.SqlValue::Text(drow.0)
              } else {
                drow.1.get(pref_col).unwrap_or(@driver.SqlValue::Null)
              }
              match sql_value_as_canonical_key_string(rv, Some(pref_ty)) {
                Some(rs) =>
                  if !del_ref_seen.contains(rs) {
                    del_ref_seen[rs] = true
                    del_ref_vals.push(rv)
                  }
                None => ()
              }
            }
            if del_ref_vals.length() > 0 {
              let null_sql = @sql_compiler.compile_lookup_multi_reverse_nullify_sql(
                d_cr.entity,
                pointer_fk.child_fk_col,
                target_entity,
                pref_col,
                ReadOnlyArray::from_array(del_cols),
                self.col_types,
              )
              let nrows = tx.query(null_sql, [
                @driver.SqlValue::Text(
                  encode_pg_sql_value_array(del_ref_vals, pref_ty),
                ),
              ]) catch {
                err => raise map_tx_error(err, tx, during_commit=false)
              }
              self.record_executed_op_tag(
                @sql_compiler.PlanOpTag::IvmLookupReverseRefreshTag,
              )
              let hr_map = match scalar_refreshed_rows.get(d_cr.entity) {
                Some(m) => m
                None => {
                  let m : Map[String, Bool] = Map([])
                  scalar_refreshed_rows[d_cr.entity] = m
                  m
                }
              }
              let tr_map = match touched_ent_rows.get(d_cr.entity) {
                Some(m) => m
                None => {
                  let m : Map[String, Bool] = Map([])
                  touched_ent_rows[d_cr.entity] = m
                  m
                }
              }
              for nr in nrows {
                match nr.get_at(0) {
                  Some(@driver.SqlValue::Text(hrid)) => {
                    let hver = sql_value_as_int64(
                      nr.get_at(1).unwrap_or(@driver.SqlValue::Int(0L)),
                    ).unwrap_or(0L)
                    record_touched_row_and_version(
                      touched_ids_by_ent,
                      updated_max_version_by_ent,
                      d_cr.entity,
                      hrid,
                      hver,
                    )
                    hr_map[hrid] = true
                    tr_map[hrid] = true
                    for dci = 0; dci < del_cols.length(); dci = dci + 1 {
                      let dc = del_cols[dci]
                      let d_cty = self.col_types.get(
                        @ontology.ColRef::new(d_cr.entity, dc),
                      )
                      let old_v = parse_old_text_sql_value(
                        nr.get_at(2 + dci).unwrap_or(@driver.SqlValue::Null),
                        d_cty,
                      )
                      record_tx_initial_col_val(
                        tx_initial_col_vals,
                        d_cr.entity,
                        hrid,
                        dc,
                        old_v,
                      )
                      match nxt.get_row(d_cr.entity, hrid) {
                        Some(r) => r[dc] = @driver.SqlValue::Null
                        None => ()
                      }
                    }
                  }
                  _ => ()
                }
              }
            }
          }
        }
      }
      Some(@ontology.DerivedDef::KeyedProjection(..)) =>
        if !kp_refreshed_hosts.contains(d_cr.entity) {
          kp_refreshed_hosts[d_cr.entity] = true
          match self.entity_map.get(d_cr.entity) {
            Some(host_spec) =>
              self.execute_kp_layer_merge_in_tx(
                tx, host_spec, s0, nxt, touched_ent_rows, touched_ids_by_ent, deleted_ids_by_ent,
                updated_max_version_by_ent, scalar_refreshed_rows, kp_born_ids_by_ent,
                kp_deleted_rows_by_ent, created_ids_by_ent, tx_initial_col_vals,
              )
            None => ()
          }
        }
    }
  }
}

///|
/// Flushes net births and net updates for one entity to PostgreSQL 18 using the compiled
/// single-statement constant-parameter `FoldWriteBackWithChange` (`UNNEST + ANY($upd_ids::text[])`)
/// with complete non-derived column `OLD IS DISTINCT FROM NEW` `_Change_` auditing.
/// Returns `(_row_id, _kind, _new_ver)` for every born/updated row.
async fn Engine::flush_entity_fold_writeback_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  entity : String,
  layer : Int32,
  births : Array[(String, Map[String, @driver.SqlValue])],
  updates : Array[(String, Map[String, @driver.SqlValue])],
  deletes~ : Array[(String, Map[String, @driver.SqlValue])] = [],
  retryable_key_or_born_pk~ : Bool = false,
  deleted_blob_refs_set~ : Map[String, Bool] = Map([]),
  deleted_subject_hop_vals~ : Map[(String, String), Array[@driver.SqlValue]] = Map([],
  ),
  collect_deleted_subject_hops~ : Bool = false,
) -> Array[(String, String, Int64)] raise EngineError {
  if births.length() == 0 && updates.length() == 0 && deletes.length() == 0 {
    return []
  }
  let spec = self.entity_map[entity]
  // Flush batch physical deletes first via `SetDeleteWithChange` (`F-06`, `R3-A-01`)
  if deletes.length() > 0 {
    let del_ids : Array[String] = []
    for d in deletes {
      del_ids.push(d.0)
    }
    del_ids.sort_by(String::lexical_compare)
    let del_op = @sql_compiler.compile_set_delete_with_change_op(
      spec, "t.\"id\" = ANY($3::text[])",
    )
    let del_sql = match del_op {
      @sql_compiler.SqlPlanOp::SetDeleteWithChange(sql~, ..) => sql
      _ => ""
    }
    let del_rows = tx.query(del_sql, [
      @driver.SqlValue::Int(tx.tx_id()),
      @driver.SqlValue::Int(layer.to_int64()),
      @driver.SqlValue::Text(encode_pg_text_array(del_ids)),
    ]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(del_op.op_tag())
    let mut blob_col_count : Int32 = 0
    for c in @sql_compiler.non_derived_columns(spec) {
      if c.is_blob_ref {
        blob_col_count = blob_col_count + 1
      }
    }
    if blob_col_count > 0 {
      for dr in del_rows {
        for bi = 0; bi < blob_col_count; bi = bi + 1 {
          record_deleted_blob_ref(dr.get_at(2 + bi), deleted_blob_refs_set)
        }
      }
    }
    if collect_deleted_subject_hops {
      let hop_cols = erasure_first_hop_fk_cols_for_entity(self.plan, entity)
      for fk_col in hop_cols {
        for d in deletes {
          match d.1.get(fk_col) {
            Some(v) if !v.is_null() =>
              match deleted_subject_hop_vals.get((entity, fk_col)) {
                Some(dst) => dst.push(v)
                None => deleted_subject_hop_vals[(entity, fk_col)] = [v]
              }
            _ => ()
          }
        }
      }
    }
  }
  if births.length() == 0 && updates.length() == 0 {
    return []
  }
  let cols = @sql_compiler.non_derived_columns(spec)
  let k = cols.length()
  let op = @sql_compiler.compile_fold_writeback_op(spec)
  let sql = match op {
    @sql_compiler.SqlPlanOp::FoldWriteBackWithChange(sql~, ..) => sql
    _ => ""
  }

  let born_ids : Array[String] = []
  let born_cols : Array[Array[@driver.SqlValue]] = Array::makei(k, fn(_) { [] })
  for b in births {
    born_ids.push(b.0)
    for i = 0; i < k; i = i + 1 {
      born_cols[i].push(b.1.get(cols[i].name).unwrap_or(@driver.SqlValue::Null))
    }
  }

  let upd_ids : Array[String] = []
  let upd_has : Array[Array[Bool]] = Array::makei(k, fn(_) { [] })
  let upd_vals : Array[Array[@driver.SqlValue]] = Array::makei(k, fn(_) { [] })
  for u in updates {
    upd_ids.push(u.0)
    for i = 0; i < k; i = i + 1 {
      let cname = cols[i].name
      match u.1.get(cname) {
        Some(v) => {
          upd_has[i].push(true)
          upd_vals[i].push(v)
        }
        None => {
          upd_has[i].push(false)
          upd_vals[i].push(@driver.SqlValue::Null)
        }
      }
    }
  }

  let params : Array[@driver.SqlValue] = [
    @driver.SqlValue::Int(tx.tx_id()),
    @driver.SqlValue::Int(layer.to_int64()),
    @driver.SqlValue::Text(encode_pg_text_array(born_ids)),
  ]
  for i = 0; i < k; i = i + 1 {
    params.push(
      @driver.SqlValue::Text(
        encode_pg_sql_value_array(born_cols[i], cols[i].value_type),
      ),
    )
  }
  params.push(@driver.SqlValue::Text(encode_pg_text_array(upd_ids)))
  for i = 0; i < k; i = i + 1 {
    params.push(@driver.SqlValue::Text(encode_pg_bool_array(upd_has[i])))
    params.push(
      @driver.SqlValue::Text(
        encode_pg_sql_value_array(upd_vals[i], cols[i].value_type),
      ),
    )
  }

  let rows = tx.query(sql, params) catch {
    err => {
      let mapped = map_tx_error(err, tx, during_commit=false)
      // `F-07`: Concurrent `MatchKeyOrBorn` primary key `23505` race retries and converges to `on_existing`,
      // while pure `MatchBorn` PK conflicts continue returning `DUPLICATE_PRIMARY_KEY:<Entity>` immediately.
      match mapped {
        EngineError::Refused(code~) if retryable_key_or_born_pk &&
          code == "DUPLICATE_PRIMARY_KEY:\{entity}" =>
          raise EngineError::DriverFailure(
            message="RETRYABLE[23505_KEY_OR_BORN]:concurrent MatchKeyOrBorn primary key insert race on \{entity}",
          )
        _ => raise mapped
      }
    }
  }
  self.record_executed_op_tag(op.op_tag())
  let out : Array[(String, String, Int64)] = []
  for r in rows {
    match (r.get_at(0), r.get_at(1)) {
      (Some(@driver.SqlValue::Text(rid)), Some(@driver.SqlValue::Text(kind))) => {
        let ver = sql_value_as_int64(
          r.get_at(2).unwrap_or(@driver.SqlValue::Int(0L)),
        ).unwrap_or(0L)
        out.push((rid, kind, ver))
      }
      _ => ()
    }
  }
  out
}

///|
/// Internal helper executing the 2-statement mixed fold + set single-publish protocol and
/// returning `(_row_id, _kind, _new_ver)` from PostgreSQL `RETURNING` so Mode B propagates
/// exact versions without any extra `SELECT COALESCE(MAX("_version"), 0)` (`DEF-C20-03`).
async fn Engine::execute_mixed_fold_set_publish_with_versions_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  entity : String,
  layer : Int32,
  fold_births : Array[(String, Map[String, @driver.SqlValue])],
  fold_updates : Array[(String, Map[String, @driver.SqlValue])],
  set_branches : ReadOnlyArray[@sql_compiler.SetBranchSpec],
  additive_set_branches~ : ReadOnlyArray[@sql_compiler.SetBranchSpec] = ReadOnlyArray::from_array([],
  ),
  extra_set_params~ : Array[@driver.SqlValue] = [],
  retryable_key_or_born_pk~ : Bool = false,
) -> Array[(String, String, Int64)] raise EngineError {
  let spec = match self.entity_map.get(entity) {
    Some(s) => s
    None => raise EngineError::UnknownEntity(entity~)
  }
  let cols = @sql_compiler.non_derived_columns(spec)
  let k = cols.length()

  // Statement 1: FoldStageUpsert (executed unconditionally even for M == 0)
  let stage_op = @sql_compiler.compile_fold_stage_upsert_op(spec)
  let stage_sql = match stage_op {
    @sql_compiler.SqlPlanOp::FoldStageUpsert(sql~, ..) => sql
    _ => ""
  }
  let row_ids : Array[String] = []
  let is_born_arr : Array[Bool] = []
  let has_cols : Array[Array[Bool]] = Array::makei(k, fn(_) { [] })
  let val_cols : Array[Array[@driver.SqlValue]] = Array::makei(k, fn(_) { [] })
  let fold_upd_ids : Array[String] = []

  for b in fold_births {
    row_ids.push(b.0)
    is_born_arr.push(true)
    for i = 0; i < k; i = i + 1 {
      let cname = cols[i].name
      match b.1.get(cname) {
        Some(v) => {
          has_cols[i].push(true)
          val_cols[i].push(v)
        }
        None => {
          has_cols[i].push(false)
          val_cols[i].push(@driver.SqlValue::Null)
        }
      }
    }
  }
  for u in fold_updates {
    row_ids.push(u.0)
    fold_upd_ids.push(u.0)
    is_born_arr.push(false)
    for i = 0; i < k; i = i + 1 {
      let cname = cols[i].name
      match u.1.get(cname) {
        Some(v) => {
          has_cols[i].push(true)
          val_cols[i].push(v)
        }
        None => {
          has_cols[i].push(false)
          val_cols[i].push(@driver.SqlValue::Null)
        }
      }
    }
  }

  let stage_params : Array[@driver.SqlValue] = [
    @driver.SqlValue::Int(tx.tx_id()),
    @driver.SqlValue::Text(encode_pg_text_array(row_ids)),
    @driver.SqlValue::Text(encode_pg_bool_array(is_born_arr)),
  ]
  for i = 0; i < k; i = i + 1 {
    stage_params.push(@driver.SqlValue::Text(encode_pg_bool_array(has_cols[i])))
    stage_params.push(
      @driver.SqlValue::Text(
        encode_pg_sql_value_array(val_cols[i], cols[i].value_type),
      ),
    )
  }
  let _ = tx.execute(stage_sql, stage_params) catch {
    err => raise map_tx_error(err, tx, during_commit=false)
  }
  self.record_executed_op_tag(stage_op.op_tag())

  // Statement 2: MixedFoldSetSinglePublish
  let pub_op = @sql_compiler.compile_mixed_fold_set_single_publish_op(
    spec,
    set_branches,
    additive_set_branches~,
  )
  let pub_sql = match pub_op {
    @sql_compiler.SqlPlanOp::MixedFoldSetSinglePublish(sql~, ..) => sql
    _ => ""
  }
  let pub_params : Array[@driver.SqlValue] = [
    @driver.SqlValue::Int(tx.tx_id()),
    @driver.SqlValue::Text(encode_pg_text_array(fold_upd_ids)),
    @driver.SqlValue::Int(layer.to_int64()),
  ]
  for p in extra_set_params {
    pub_params.push(p)
  }
  let rows = tx.query(pub_sql, pub_params) catch {
    err => {
      let mapped = map_tx_error(err, tx, during_commit=false)
      match mapped {
        EngineError::Refused(code~) if retryable_key_or_born_pk &&
          code == "DUPLICATE_PRIMARY_KEY:\{entity}" =>
          raise EngineError::DriverFailure(
            message="RETRYABLE[23505_KEY_OR_BORN]:concurrent MatchKeyOrBorn primary key insert race on \{entity}",
          )
        _ => raise mapped
      }
    }
  }
  self.record_executed_op_tag(pub_op.op_tag())
  let out : Array[(String, String, Int64)] = []
  for r in rows {
    match (r.get_at(0), r.get_at(1)) {
      (Some(@driver.SqlValue::Text(rid)), Some(@driver.SqlValue::Text(kind))) => {
        let ver = sql_value_as_int64(
          r.get_at(2).unwrap_or(@driver.SqlValue::Int(0L)),
        ).unwrap_or(0L)
        out.push((rid, kind, ver))
      }
      _ => ()
    }
  }
  out
}

///|
/// Executes the 2-statement mixed fold + set single-publish protocol (`FoldStageUpsert` +
/// `MixedFoldSetSinglePublish`) on PostgreSQL 18 (D-04.4):
/// - Unconditionally executes both statements even when `births` and `updates` are empty (`M == 0`)
///   so `sql_count`, `bound_param_count`, and normalized SQL templates remain 100% constant across
///   `M in {0, 1, 20, 1000}`.
/// - Projects EVERY non-derived column of `entity` into `_Change_` with `OLD IS DISTINCT FROM NEW`.
pub async fn Engine::execute_mixed_fold_set_publish_in_tx(
  self : Engine,
  _cap : @kernel.Cap,
  tx : &@driver.TransactionConn,
  entity : String,
  layer : Int32,
  fold_births : Array[(String, Map[String, @driver.SqlValue])],
  fold_updates : Array[(String, Map[String, @driver.SqlValue])],
  set_branches : ReadOnlyArray[@sql_compiler.SetBranchSpec],
  extra_set_params~ : Array[@driver.SqlValue] = [],
) -> Array[(String, String)] raise EngineError {
  let rows = self.execute_mixed_fold_set_publish_with_versions_in_tx(
    tx,
    entity,
    layer,
    fold_births,
    fold_updates,
    set_branches,
    extra_set_params~,
  )
  let out : Array[(String, String)] = []
  for r in rows {
    out.push((r.0, r.1))
  }
  out
}

///|
/// Loads a PostgreSQL snapshot of the required entities in `G_tbl` `entity_lock_order`
/// using `ORDER BY "id" COLLATE "C" ASC FOR NO KEY UPDATE`, applying per-entity indexed
/// candidate `WHERE` scopes whenever statically sound (`DEF-C19-01`).
async fn Engine::load_s0_snapshot_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  entities_needed : Array[String],
  scopes~ : Map[String, (String, Array[@driver.SqlValue])] = Map([]),
  for_update_ents~ : Map[String, Bool] = Map([]),
) -> MemState raise EngineError {
  let lock_ord : Map[String, Int32] = Map([])
  for pair in self.plan.table_write_graph().entity_lock_order {
    lock_ord[pair.0] = pair.1
  }
  entities_needed.sort_by(fn(a, b) {
    let oa = lock_ord.get(a).unwrap_or(999999)
    let ob = lock_ord.get(b).unwrap_or(999999)
    let c = oa.compare(ob)
    if c != 0 {
      c
    } else {
      a.lexical_compare(b)
    }
  })
  let st = MemState::new()
  for ent in entities_needed {
    let spec = match self.entity_map.get(ent) {
      Some(s) => s
      None => continue
    }
    let (where_clause, query_params) = match scopes.get(ent) {
      Some(sc) => {
        st.scoped_entities[ent] = true
        sc
      }
      None => ("", [])
    }
    // Skip empty PK-array queries (`WHERE "id" = ANY('{}'::text[])`) with zero SQL round-trip
    // and zero `FOR NO KEY UPDATE` statement on untouched/unprelocked entities (`DEF-M03-S2-01`).
    if where_clause == "\"id\" = ANY($1::text[])" &&
      query_params.length() == 1 &&
      query_params[0] == @driver.SqlValue::Text("{}") {
      st.tables[ent] = Map([])
      continue
    }
    let op = @sql_compiler.compile_fold_read_locked_op(
      spec,
      where_clause~,
      for_update=for_update_ents.contains(ent),
    )
    let sql = match op {
      @sql_compiler.SqlPlanOp::FoldReadLocked(sql~, ..) => sql
      _ => ""
    }
    let rows = tx.query(sql, query_params) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(op.op_tag())
    let ent_map : Map[String, Map[String, @driver.SqlValue]] = Map([])
    for row in rows {
      let pk = match row.get("id") {
        Some(@driver.SqlValue::Text(s)) => s
        _ => continue
      }
      let rmap : Map[String, @driver.SqlValue] = Map([])
      for i = 0; i < row.columns.length(); i = i + 1 {
        rmap[row.columns[i]] = row.values[i]
      }
      ent_map[pk] = rmap
    }
    st.tables[ent] = ent_map
  }
  st
}

///|
/// Checks whether a layer's active declarations can execute via the zero-row-pull
/// PostgreSQL 18 cross-table `WAR` cycle sibling CTE fast path (D-04.2, Scenario 17),
/// binding all runtime parameters via positional `$k::type` placeholders (`DEF-C19-03`).
fn try_compile_war_sibling_cte_layer(
  engine : Engine,
  active_decls : Array[RuntimeDecl],
  input : DispatchInput,
  param_types : Map[String, @ontology.ColumnValueType],
) -> (@sql_compiler.SqlPlanOp, Array[@driver.SqlValue])? {
  // Require all active decls to be simple non-born, non-batch, non-refusing, non-reached
  // `MatchConst` updates without `KeyOrBornBranch` so sibling CTEs share PG 18 `s0`.
  if active_decls.length() < 2 {
    return None
  }
  let by_ent : Map[String, Array[RuntimeDecl]] = Map([])
  let ent_list : Array[String] = []
  for d in active_decls {
    if d.pure_born ||
      d.key_or_born ||
      d.is_batch ||
      d.transition_tag is Some(_) ||
      d.reached_state is Some(_) ||
      d.on_zero_match_refuse is Some(_) {
      return None
    }
    match d.match_spec {
      @ontology.MatchSpec::MatchConst(..) => ()
      _ => return None
    }
    if stmt_has_refuse_or_key_or_born(d.body) ||
      stmt_uses_cause_col_or_arg(d.body) {
      return None
    }
    match by_ent.get(d.target_ent) {
      Some(arr) => arr.push(d)
      None => {
        by_ent[d.target_ent] = [d]
        ent_list.push(d.target_ent)
      }
    }
  }
  if ent_list.length() < 2 {
    return None
  }
  let war_lock_ord : Map[String, Int32] = Map([])
  for pair in engine.plan.table_write_graph().entity_lock_order {
    war_lock_ord[pair.0] = pair.1
  }
  ent_list.sort_by(fn(a, b) {
    let oa = war_lock_ord.get(a).unwrap_or(999999)
    let ob = war_lock_ord.get(b).unwrap_or(999999)
    let c = oa.compare(ob)
    if c != 0 {
      c
    } else {
      a.lexical_compare(b)
    }
  })
  let members : Array[@sql_compiler.WarCycleTableUpdate] = []
  let member_add_branches : Array[ReadOnlyArray[@sql_compiler.SetBranchSpec]] = []
  let valid_from_checks : Array[(Int32, Int32, ReadOnlyArray[String])] = []
  let valid_from_check_guards : Array[String] = []
  let binder = ParamBinder::new(3)

  for ent_idx = 0; ent_idx < ent_list.length(); ent_idx = ent_idx + 1 {
    let ent = ent_list[ent_idx]
    let spec = match engine.entity_map.get(ent) {
      Some(s) => s
      None => return None
    }
    let ent_decls = by_ent[ent]
    let mut has_vf = false
    for d in ent_decls {
      if d.valid_from_states is Some(_) {
        has_vf = true
      }
    }
    if has_vf && ent_decls.length() > 1 {
      return None
    }
    let subst_map = @sql_compiler.build_same_row_scalar_subst_map(
      engine.plan,
      ent,
      table_alias="t",
    )
    let branches : Array[@sql_compiler.SetBranchSpec] = []
    let add_branches : Array[@sql_compiler.SetBranchSpec] = []
    let target_state_cols = engine.entity_state_cols.get(ent).unwrap_or([])
    for d in ent_decls {
      binder.bind_stmt_params(
        d.body,
        input,
        param_types,
        col_types=engine.col_types,
      )
      if stmt_uses_cause_pk(d.body) {
        let _ = binder.bind_value(
          "__cause_pk",
          @driver.SqlValue::Text(""),
          hint_ty=Some(@ontology.ColumnValueType::Text),
        )
      }
      let pk = match d.match_spec {
        @ontology.MatchSpec::MatchConst(const_pk~) => const_pk
        _ => return None
      }
      let base_pred = "t.\"id\" = \{@sql_compiler.quote_pg_literal(pk)}"
      let pred_with_from = match d.from_states {
        Some(fs) => {
          let sc = @sql_compiler.quote_pg_ident(d.from_state_col)
          let in_buf = StringBuilder()
          for i = 0; i < fs.length(); i = i + 1 {
            if i > 0 {
              in_buf.write_string(", ")
            }
            in_buf.write_string(@sql_compiler.quote_pg_literal(fs[i]))
          }
          "(\{base_pred} AND t.\{sc} IN (\{in_buf.to_string()}))"
        }
        None => base_pred
      }
      match d.valid_from_states {
        Some(vfs) => {
          let mut found_idx : Int32? = None
          let nd_cols = @sql_compiler.non_derived_columns(spec)
          for ci = 0; ci < nd_cols.length(); ci = ci + 1 {
            if nd_cols[ci].name == d.valid_from_state_col {
              found_idx = Some(ci)
              break
            }
          }
          match found_idx {
            Some(ci) => {
              let old_subst_map = @sql_compiler.build_same_row_scalar_subst_map(
                engine.plan,
                ent,
                table_alias="OLD",
              )
              let old_base_pred = "OLD.\"id\" = \{@sql_compiler.quote_pg_literal(pk)}"
              let old_pred_with_from = match d.from_states {
                Some(fs) => {
                  let sc = @sql_compiler.quote_pg_ident(d.from_state_col)
                  let in_buf = StringBuilder()
                  for i = 0; i < fs.length(); i = i + 1 {
                    if i > 0 {
                      in_buf.write_string(", ")
                    }
                    in_buf.write_string(@sql_compiler.quote_pg_literal(fs[i]))
                  }
                  "(\{old_base_pred} AND OLD.\{sc} IN (\{in_buf.to_string()}))"
                }
                None => old_base_pred
              }
              let state_write_preds : Array[String] = []
              if !collect_stmt_state_write_preds(
                  d.body,
                  old_pred_with_from,
                  target_state_cols,
                  engine.col_types,
                  old_subst_map,
                  binder.slots,
                  state_write_preds,
                ) {
                return None
              }
              if state_write_preds.length() > 0 {
                let gbuf = StringBuilder()
                for gi = 0; gi < state_write_preds.length(); gi = gi + 1 {
                  if gi > 0 {
                    gbuf.write_string(" OR ")
                  }
                  gbuf.write_string("(\{state_write_preds[gi]})")
                }
                valid_from_checks.push((ent_idx, ci, vfs))
                valid_from_check_guards.push(gbuf.to_string())
              }
            }
            None => return None
          }
        }
        None => ()
      }
      let compiled_brs = compile_simple_stmt_to_split_branches(
        d.body,
        pred_with_from,
        engine.col_types,
        subst_map,
        binder.slots,
      )
      match compiled_brs {
        None => return None
        Some((set_brs, add_brs)) => {
          for br in set_brs {
            branches.push(br)
          }
          for abr in add_brs {
            add_branches.push(abr)
          }
        }
      }
    }
    members.push({ spec, branches: ReadOnlyArray::from_array(branches), })
    member_add_branches.push(ReadOnlyArray::from_array(add_branches))
  }
  Some(
    (
      @sql_compiler.compile_war_sibling_cte_op(
        ReadOnlyArray::from_array(members),
        member_additive_branches=ReadOnlyArray::from_array(member_add_branches),
        valid_from_checks=ReadOnlyArray::from_array(valid_from_checks),
        valid_from_check_guards=ReadOnlyArray::from_array(
          valid_from_check_guards,
        ),
      ),
      binder.params,
    ),
  )
}

///|
/// Collects the exact `OLD`-row path predicates (evaluated on `s0` via `table_alias="OLD"`)
/// for every leaf `Patch` arm of `stmt` that writes at least one `StateRole` column of the
/// target entity (matching Mode D `fold.mbt` `writes_state` semantics for `valid_from_states`).
fn collect_stmt_state_write_preds(
  stmt : @ontology.TransitionStmt,
  guard_sql : String,
  state_cols : Array[String],
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  subst_map : Map[String, String],
  param_slots : Map[String, String],
  out : Array[String],
  table_alias~ : String = "OLD",
) -> Bool {
  match stmt {
    @ontology.TransitionStmt::Skip => true
    @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::KeyOrBornBranch(..)
    | @ontology.TransitionStmt::Delete(_) => false
    @ontology.TransitionStmt::Patch(patches) => {
      let mut writes_state = false
      for p in patches {
        for sc in state_cols {
          if p.col() == sc {
            writes_state = true
            break
          }
        }
        if writes_state {
          break
        }
      }
      if writes_state {
        out.push(guard_sql)
      }
      true
    }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
      let c_sql = @sql_compiler.compile_expr_sql(
        cond,
        table_alias~,
        col_types~,
        subst_map~,
        param_slots~,
      )
      collect_stmt_state_write_preds(
        then_branch,
        "((\{guard_sql}) AND ((\{c_sql}) IS TRUE))",
        state_cols,
        col_types,
        subst_map,
        param_slots,
        out,
        table_alias~,
      ) &&
      collect_stmt_state_write_preds(
        else_branch,
        "((\{guard_sql}) AND ((\{c_sql}) IS NOT TRUE))",
        state_cols,
        col_types,
        subst_map,
        param_slots,
        out,
        table_alias~,
      )
    }
  }
}

///|
fn stmt_has_refuse_or_key_or_born(stmt : @ontology.TransitionStmt) -> Bool {
  match stmt {
    @ontology.TransitionStmt::Skip | @ontology.TransitionStmt::Patch(_) => false
    @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::KeyOrBornBranch(..)
    | @ontology.TransitionStmt::Delete(_) => true
    @ontology.TransitionStmt::Branch(then_branch~, else_branch~, ..) =>
      stmt_has_refuse_or_key_or_born(then_branch) ||
      stmt_has_refuse_or_key_or_born(else_branch)
  }
}

///|
/// Splits a simple `TransitionStmt` into `(set_branches, additive_branches)` where
/// `additive_branches` store raw delta expressions (optionally multiplied by `mult_sql`)
/// so Mode A / Mode B / Mode C sum ALL matching `AddDelta` branches rather than stopping
/// at the first `CASE WHEN` (`B-01`).
fn compile_simple_stmt_to_split_branches(
  stmt : @ontology.TransitionStmt,
  guard_sql : String,
  col_types : Map[@ontology.ColRef, @ontology.ColumnValueType],
  subst_map : Map[String, String],
  param_slots : Map[String, String],
  mult_sql~ : String? = None,
) -> (Array[@sql_compiler.SetBranchSpec], Array[@sql_compiler.SetBranchSpec])? {
  match stmt {
    @ontology.TransitionStmt::Skip => Some(([], []))
    @ontology.TransitionStmt::Refuse(..)
    | @ontology.TransitionStmt::KeyOrBornBranch(..)
    | @ontology.TransitionStmt::Delete(_) => None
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
            let rhs = @sql_compiler.compile_expr_sql(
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
            let d = @sql_compiler.compile_expr_sql(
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
            set_base[col] = @sql_compiler.quote_pg_literal(state)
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
            let scaled = match mult_sql {
              Some(ms) => "((\{sum_sql}) * (\{ms}))"
              None => sum_sql
            }
            add_assigns.push((col, scaled))
          }
          (None, None) => ()
        }
      }
      let set_out : Array[@sql_compiler.SetBranchSpec] = []
      let add_out : Array[@sql_compiler.SetBranchSpec] = []
      if set_assigns.length() > 0 || add_assigns.length() == 0 {
        set_out.push({
          predicate_sql: guard_sql,
          col_assignments: ReadOnlyArray::from_array(set_assigns),
        })
      }
      if add_assigns.length() > 0 {
        add_out.push({
          predicate_sql: guard_sql,
          col_assignments: ReadOnlyArray::from_array(add_assigns),
        })
      }
      Some((set_out, add_out))
    }
    @ontology.TransitionStmt::Branch(cond~, then_branch~, else_branch~) => {
      let c_sql = @sql_compiler.compile_expr_sql(
        cond,
        table_alias="t",
        col_types~,
        subst_map~,
        param_slots~,
      )
      let (then_set, then_add) = match
        compile_simple_stmt_to_split_branches(
          then_branch,
          "((\{guard_sql}) AND ((\{c_sql}) IS TRUE))",
          col_types,
          subst_map,
          param_slots,
          mult_sql~,
        ) {
        Some(xs) => xs
        None => return None
      }
      let (else_set, else_add) = match
        compile_simple_stmt_to_split_branches(
          else_branch,
          "((\{guard_sql}) AND ((\{c_sql}) IS NOT TRUE))",
          col_types,
          subst_map,
          param_slots,
          mult_sql~,
        ) {
        Some(xs) => xs
        None => return None
      }
      let out_set : Array[@sql_compiler.SetBranchSpec] = []
      let out_add : Array[@sql_compiler.SetBranchSpec] = []
      for b in then_set {
        out_set.push(b)
      }
      for b in else_set {
        out_set.push(b)
      }
      for b in then_add {
        out_add.push(b)
      }
      for b in else_add {
        out_add.push(b)
      }
      Some((out_set, out_add))
    }
  }
}

///|
/// Attempts to execute a Layer-0 mixed fold+set single-entity interaction via the
/// constant-SQL `_FoldStage_<Entity>` single-publish protocol (D-04.4), using `$k::type`
/// bound parameters everywhere (`DEF-C19-03`) and unaffected by unrelated schema entities
/// having cascades, derived columns, or gates (`DEF-C19-01`).
async fn Engine::try_execute_mixed_fold_set_layer0_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  lp : @plan.CompiledLayerPlan,
  root_decls : Array[RuntimeDecl],
  input : DispatchInput,
  param_types : Map[String, @ontology.ColumnValueType],
  created_ids_by_ent : Map[String, Array[String]],
  touched_ids_by_ent : Map[String, Map[String, Bool]],
  updated_max_version_by_ent : Map[String, Int64],
  prelocked_pks_by_ent~ : Map[String, Array[String]]? = None,
) -> Bool raise EngineError {
  if lp.mixed_fold_set_entities.length() != 1 {
    return false
  }
  let mixed_ent = lp.mixed_fold_set_entities[0]
  if !self.entity_map.contains(mixed_ent) {
    return false
  }
  for d in root_decls {
    if d.target_ent != mixed_ent || d.on_zero_match_refuse is Some(_) {
      return false
    }
  }
  let fold_names : Map[String, Bool] = Map([])
  for cg in lp.collision_groups {
    if cg.requires_fold {
      for nm in cg.decl_names {
        fold_names[nm] = true
      }
    }
  }
  let fold_decls : Array[RuntimeDecl] = []
  let set_decls : Array[RuntimeDecl] = []
  for d in root_decls {
    if fold_names.contains(d.name) {
      fold_decls.push(d)
    } else {
      set_decls.push(d)
    }
  }
  if fold_decls.length() == 0 || set_decls.length() == 0 {
    return false
  }

  // `B-02`: Check `id_expr` DB/row dependency & cross-entity `G_tbl` lock-order safety
  // before entering Mode B (fall back to Mode D if any cross-entity read has higher rank
  // than `mixed_ent` so `MixedFoldSetSinglePublish` never inverts `G_tbl` lock order).
  let mut mode_b_has_pure_born = false
  let mut mode_b_has_kob = false
  for fd in fold_decls {
    if fd.deletes_row {
      return false
    }
    if fd.pure_born {
      mode_b_has_pure_born = true
    } else if fd.key_or_born {
      mode_b_has_kob = true
    }
    match fd.match_spec {
      @ontology.MatchSpec::MatchBorn(id_expr~)
      | @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) =>
        if expr_has_row_or_db_dep(id_expr) {
          return false
        }
      @ontology.MatchSpec::MatchConst(..)
      | @ontology.MatchSpec::MatchByColEq(..) => ()
      _ => return false
    }
  }
  if mode_b_has_pure_born && mode_b_has_kob {
    return false
  }
  // `R2-B-03`: Pre-lock scope MUST union `fold_decls` AND `set_decls` so Statement 1
  // locks ALL rows touched by Mode B in ONE ascending `"id" COLLATE "C" ASC FOR NO KEY UPDATE`
  // query (zero extra SQL), and any higher-rank `EntityCol` in `set_decls` falls back to Mode D.
  let all_active_decls : Array[ActiveLayerDecl] = []
  for fd in fold_decls {
    all_active_decls.push({ decl: fd, cause_pks: [], })
  }
  for sd in set_decls {
    all_active_decls.push({ decl: sd, cause_pks: [], })
  }
  let needed_ents = compute_needed_fold_entities(self, all_active_decls)
  let lock_ord : Map[String, Int32] = Map([])
  for pair in self.plan.table_write_graph().entity_lock_order {
    lock_ord[pair.0] = pair.1
  }
  let mixed_rank = lock_ord.get(mixed_ent).unwrap_or(999999)
  for ent in needed_ents {
    if ent != mixed_ent {
      let erank = lock_ord.get(ent).unwrap_or(999999)
      if erank > mixed_rank ||
        (erank == mixed_rank && ent.lexical_compare(mixed_ent) > 0) {
        return false
      }
    }
  }

  // Compile all set_decls to pure SQL `(set_branches, additive_set_branches)` with `$4+` bound params
  let set_binder = ParamBinder::new(4)
  let subst_map = @sql_compiler.build_same_row_scalar_subst_map(
    self.plan,
    mixed_ent,
    table_alias="t",
  )
  let set_branches : Array[@sql_compiler.SetBranchSpec] = []
  let additive_set_branches : Array[@sql_compiler.SetBranchSpec] = []
  for sd in set_decls {
    if sd.pure_born ||
      sd.key_or_born ||
      sd.is_batch ||
      sd.transition_tag is Some(_) ||
      sd.reached_state is Some(_) ||
      sd.valid_from_states is Some(_) ||
      stmt_has_refuse_or_key_or_born(sd.body) ||
      stmt_uses_cause_col_or_arg(sd.body) {
      return false
    }
    set_binder.bind_stmt_params(
      sd.body,
      input,
      param_types,
      col_types=self.col_types,
    )
    if stmt_uses_cause_pk(sd.body) {
      let _ = set_binder.bind_value(
        "__cause_pk",
        @driver.SqlValue::Text(""),
        hint_ty=Some(@ontology.ColumnValueType::Text),
      )
    }
    let base_pred = match sd.match_spec {
      @ontology.MatchSpec::MatchConst(const_pk~) =>
        "t.\"id\" = \{@sql_compiler.quote_pg_literal(const_pk)}"
      @ontology.MatchSpec::MatchByColEq(target_col~, scalar~, extra_filter~) => {
        let sc_sql = match scalar {
          @ontology.ScalarRef::ConstScalar(c) =>
            @sql_compiler.quote_pg_literal(c)
          @ontology.ScalarRef::ParamScalar(p) => {
            let pval = input.params.get(p).unwrap_or(@driver.SqlValue::Null)
            set_binder.bind_value(p, pval, hint_ty=param_types.get(p))
          }
          @ontology.ScalarRef::CausePkScalar => return false
        }
        let col_q = @sql_compiler.quote_pg_ident(target_col)
        let p0 = "t.\{col_q} = \{sc_sql}"
        match extra_filter {
          Some(ef) => {
            if expr_uses_cause_col_or_arg(ef) {
              return false
            }
            set_binder.bind_expr_params(
              ef,
              input,
              param_types,
              col_types=self.col_types,
              inferred_ty=Some(@ontology.ColumnValueType::Bool),
            )
            if expr_uses_cause_pk(ef) {
              let _ = set_binder.bind_value(
                "__cause_pk",
                @driver.SqlValue::Text(""),
                hint_ty=Some(@ontology.ColumnValueType::Text),
              )
            }
            let ef_sql = @sql_compiler.compile_expr_sql(
              ef,
              table_alias="t",
              col_types=self.col_types,
              subst_map~,
              param_slots=set_binder.slots,
            )
            "(\{p0} AND ((\{ef_sql}) IS TRUE))"
          }
          None => p0
        }
      }
      _ => return false
    }
    let pred_with_from = match sd.from_states {
      Some(fs) => {
        let sc = @sql_compiler.quote_pg_ident(sd.from_state_col)
        let in_buf = StringBuilder()
        for i = 0; i < fs.length(); i = i + 1 {
          if i > 0 {
            in_buf.write_string(", ")
          }
          in_buf.write_string(@sql_compiler.quote_pg_literal(fs[i]))
        }
        "(\{base_pred} AND t.\{sc} IN (\{in_buf.to_string()}))"
      }
      None => base_pred
    }
    match
      compile_simple_stmt_to_split_branches(
        sd.body,
        pred_with_from,
        self.col_types,
        subst_map,
        set_binder.slots,
      ) {
      None => return false
      Some((sbrs, abrs)) => {
        for br in sbrs {
          set_branches.push(br)
        }
        for abr in abrs {
          additive_set_branches.push(abr)
        }
      }
    }
  }

  // Statement 1: Indexed locked `s0` snapshot via Mode D's unified scope/snapshot loader
  // covering BOTH `fold_decls` AND `set_decls` (`R2-B-03`) in ONE ascending
  // `"id" COLLATE "C" ASC FOR NO KEY UPDATE` statement, enforcing mechanical static-vs-runtime
  // `F_0` lock-footprint inclusion (`D-03.4`), while keeping single-entity Mode B at `O(1)` SQL.
  let scopes = compute_fold_entity_scopes(
    self,
    all_active_decls,
    needed_ents,
    input,
    param_types,
    prelocked_pks_by_ent~,
  )
  verify_runtime_layer_lock_footprint(
    0,
    Some(lp),
    all_active_decls,
    needed_ents,
    scopes,
  )
  let s0 = self.load_s0_snapshot_in_tx(tx, needed_ents, scopes~)

  // Run non-speculative `FoldOp` for fold_decls
  let reached : Map[ReachedKey, Array[ReachedCauseRecord]] = Map([])
  let invs : Array[Invocation] = []
  for fd in fold_decls {
    if fd.is_batch {
      let items = input.batch_items.get(fd.name).unwrap_or([])
      for p_idx = 0; p_idx < items.length(); p_idx = p_idx + 1 {
        let insts = instantiate_decl_against_s0(
          self,
          s0,
          reached,
          fd,
          "root",
          "",
          p_idx,
          items[p_idx],
          input,
          param_types~,
        )
        for inv in insts {
          invs.push(inv)
        }
      }
    } else {
      let single_args = match input.batch_items.get(fd.name) {
        Some(arr) => if arr.length() > 0 { arr[0] } else { Map([]) }
        None => Map([])
      }
      let insts = instantiate_decl_against_s0(
        self,
        s0,
        reached,
        fd,
        "root",
        "",
        0,
        single_args,
        input,
        param_types~,
      )
      for inv in insts {
        invs.push(inv)
      }
    }
  }
  let fold_res = execute_layer_fold(
    self,
    s0,
    reached,
    invs,
    input,
    0,
    param_types~,
  )
  let births = fold_res.net_births.get(mixed_ent).unwrap_or([])
  let upds = fold_res.net_updates.get(mixed_ent).unwrap_or([])
  for b in births {
    match created_ids_by_ent.get(mixed_ent) {
      Some(arr) => arr.push(b.0)
      None => created_ids_by_ent[mixed_ent] = [b.0]
    }
  }

  let retryable_kob_pk = fold_res.key_or_born_birth_ents.contains(mixed_ent) &&
    !fold_res.pure_born_birth_ents.contains(mixed_ent)

  // Statements 2 & 3: FoldStageUpsert + MixedFoldSetSinglePublish (with `$4+` bound set params
  // and full `_new_ver` propagation so `UpdatedVersion` issues 0 extra SELECTs, `DEF-C20-03`)
  let pub_rows = self.execute_mixed_fold_set_publish_with_versions_in_tx(
    tx,
    mixed_ent,
    0,
    births,
    upds,
    ReadOnlyArray::from_array(set_branches),
    additive_set_branches=ReadOnlyArray::from_array(additive_set_branches),
    extra_set_params=set_binder.params,
    retryable_key_or_born_pk=retryable_kob_pk,
  )
  for pr in pub_rows {
    record_touched_row_and_version(
      touched_ids_by_ent,
      updated_max_version_by_ent,
      mixed_ent,
      pr.0,
      pr.2,
    )
  }
  true
}

///|
fn Engine::build_runtime_decls_for_interaction(
  self : Engine,
  inter_decl : @ontology.InteractionDecl,
) -> (Array[RuntimeDecl], Array[RuntimeDecl]) {
  let root_decls : Array[RuntimeDecl] = []
  for a_idx = 0; a_idx < inter_decl.actions.length(); a_idx = a_idx + 1 {
    let a = inter_decl.actions[a_idx]
    root_decls.push(
      build_runtime_decl(
        self,
        "act:\{a_idx}:\{a.name()}",
        a.name(),
        true,
        "",
        "",
        false,
        a.owner_id(),
        a.target_ent(),
        a.match_spec(),
        a.from_states(),
        a.valid_from_states(),
        a.transition_tag(),
        a.reached_state(),
        a.shared_transition(),
        a.order(),
        a.binding_ordinal(),
        a.decl_ordinal(),
        a.is_batch(),
        a.param_expr(),
        a.body(),
        on_zero_match_refuse=a.on_zero_match_refuse(),
      ),
    )
  }
  let rule_decls : Array[RuntimeDecl] = []
  let all_rules = self.plan.cascade_rules()
  for r_idx = 0; r_idx < all_rules.length(); r_idx = r_idx + 1 {
    let r = all_rules[r_idx]
    rule_decls.push(
      build_runtime_decl(
        self,
        "rule:\{r_idx}:\{r.name()}",
        r.name(),
        false,
        r.cause_ent(),
        r.cause_state(),
        r.cause_on_born(),
        r.owner_id(),
        r.target_ent(),
        r.match_spec(),
        r.from_states(),
        r.valid_from_states(),
        r.transition_tag(),
        r.reached_state(),
        r.shared_transition(),
        r.order(),
        r.binding_ordinal(),
        r.decl_ordinal(),
        false,
        r.param_expr(),
        r.body(),
      ),
    )
  }
  (root_decls, rule_decls)
}

///|
/// Runtime outcome of a single dispatch transaction attempt (`D-07.3`):
/// either `Completed(res)` or `EscalateToExclusiveGroupGate` requesting an immediate
/// `ROLLBACK` + single-shot `LOCK TABLE "_Gate_Group_<gid>" IN EXCLUSIVE MODE` re-run
/// without consuming retry quota.
priv enum DispatchTxOutcome {
  Completed(DispatchResult)
  EscalateToExclusiveGroupGate
}

///|
/// Defense-in-depth Mode A (`CrossTableWarSiblingCte`) isolation guard (`D-08.6`, `D-12`):
/// Mode A MUST NEVER execute under `IsolationLevel::ReadCommitted`.
fn allow_mode_a_for_isolation(iso : @plan.IsolationLevel) -> Bool {
  match iso {
    @plan.IsolationLevel::ReadCommitted => false
    @plan.IsolationLevel::Serializable => true
  }
}

///|
/// Collects all `ArgField(name)` identifiers referenced inside an expression.
fn collect_expr_arg_field_names(
  expr : @ontology.Expr,
  out : Array[String],
) -> Unit {
  match expr {
    @ontology.Expr::ArgField(name) => if !out.contains(name) { out.push(name) }
    @ontology.Expr::Unary(_, inner) => collect_expr_arg_field_names(inner, out)
    @ontology.Expr::Binary(_, l, r) => {
      collect_expr_arg_field_names(l, out)
      collect_expr_arg_field_names(r, out)
    }
    @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
      collect_expr_arg_field_names(cond, out)
      collect_expr_arg_field_names(then_expr, out)
      collect_expr_arg_field_names(else_expr, out)
    }
    @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
      collect_expr_arg_field_names(col_expr, out)
      collect_expr_arg_field_names(fallback, out)
    }
    @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
      collect_expr_arg_field_names(lhs, out)
      collect_expr_arg_field_names(rhs, out)
    }
    @ontology.Expr::JsonObject(fields~) =>
      for kv in fields {
        collect_expr_arg_field_names(kv.1, out)
      }
    @ontology.Expr::InParam(expr~, ..)
    | @ontology.Expr::NotInParam(expr~, ..) =>
      collect_expr_arg_field_names(expr, out)
    @ontology.Expr::StartsWith(expr~, prefix~) => {
      collect_expr_arg_field_names(expr, out)
      collect_expr_arg_field_names(prefix, out)
    }
    @ontology.Expr::EntityCol(row_id_expr~, ..) =>
      collect_expr_arg_field_names(row_id_expr, out)
    _ => ()
  }
}

///|
/// Evaluates a pure `UnifiedPrelockSpec` expression (`ExprSource` or `ChildFkReverseLookup.child_id_expr`)
/// across scalar or batch arguments, appending deduplicated non-null string PKs into `out`.
fn eval_prelock_row_id_expr(
  engine : Engine,
  inter_decl : @ontology.InteractionDecl,
  expr : @ontology.Expr,
  is_batch_arg : Bool,
  input : DispatchInput,
  param_types : Map[String, @ontology.ColumnValueType],
  out : Array[String],
  seen : Map[String, Bool],
) -> Unit raise EngineError {
  let empty_state = MemState::new()
  let empty_view : CheckedView = {
    engine,
    s0: empty_state,
    base_cur: empty_state,
    derived_cur: empty_state,
    live_base_cells: Map([]),
    live_derived_cells: Map([]),
    allowed_reads: None,
    obs_derived_reads: Map([]),
    obs_base_reads: Map([]),
  }
  fn eval_one(
    arg_fields : Map[String, @driver.SqlValue],
  ) -> Unit raise EngineError {
    let ectx : EvalCtx = {
      own_ent: "",
      own_pk: "",
      cause_pk: "",
      params: input.params,
      array_params: input.array_params,
      param_types,
      arg_fields,
      caller_id: input.caller_id,
      now_ms: input.now_ms,
    }
    let v = eval_expr_checked(empty_view, expr, ectx)
    match sql_value_as_string(v) {
      Some(pk) =>
        if !seen.contains(pk) {
          seen[pk] = true
          out.push(pk)
        }
      None => ()
    }
  }
  if !is_batch_arg {
    eval_one(Map([]))
    return
  }
  let batch_acts : Array[String] = []
  for act in inter_decl.actions {
    if act.is_batch() {
      batch_acts.push(act.name())
    }
  }
  if batch_acts.length() == 1 {
    let items = input.batch_items.get(batch_acts[0]).unwrap_or([])
    for item in items {
      eval_one(item)
    }
    return
  }
  let req_fields : Array[String] = []
  collect_expr_arg_field_names(expr, req_fields)
  let mut matched_any_act = false
  for aname in batch_acts {
    let items = input.batch_items.get(aname).unwrap_or([])
    if items.length() == 0 {
      continue
    }
    let mut act_has_field = req_fields.length() == 0
    if !act_has_field {
      for item in items {
        for rf in req_fields {
          if item.contains(rf) {
            act_has_field = true
            break
          }
        }
        if act_has_field {
          break
        }
      }
    }
    if act_has_field {
      matched_any_act = true
      for item in items {
        eval_one(item)
      }
    }
  }
  if !matched_any_act {
    for aname in batch_acts {
      let items = input.batch_items.get(aname).unwrap_or([])
      for item in items {
        eval_one(item)
      }
    }
  }
}

///|
/// Executes the `Unified Ordered Pre-Lock Phase` (`D-07.3`, `D-07.4`) strictly BEFORE Step 1c
/// and Layer 0 in global `(G_tbl.entity_lock_order ASC, id COLLATE "C" ASC)` order using
/// exclusive row locks (`FOR NO KEY UPDATE` / `FOR UPDATE`, NEVER `FOR SHARE`).
/// Returns `true` when all prelocks succeeded, or `false` to trigger immediate `ROLLBACK` +
/// single-shot `LOCK TABLE "_Gate_Group_<gid>" IN EXCLUSIVE MODE` escalation (`D-07.3`).
async fn Engine::execute_unified_prelocks_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  compiled_inter : @plan.CompiledInteractionPlan,
  inter_decl : @ontology.InteractionDecl,
  input : DispatchInput,
  param_types : Map[String, @ontology.ColumnValueType],
  can_escalate : Bool,
  prelocked_entities : Map[String, Bool],
  prelocked_pks_by_ent : Map[String, Array[String]],
  tx_locked_entities : Map[String, Bool],
) -> Bool raise EngineError {
  for spec in compiled_inter.unified_prelocks {
    let expected_pks : Array[String] = []
    let expected_seen : Map[String, Bool] = Map([])

    // Group `ChildFkReverseLookup` sources by `(child_entity, encoded_child_pks)` so multi-FK
    // reverse lookups on the same child row (e.g. `deact_deal.{buyer_id, seller_id}`) issue
    // ONE O(1) primary-key index scan SQL instead of redundant round-trips!
    let rev_group_order : Array[String] = []
    let rev_groups : Map[String, (String, Array[String], Array[String])] = Map([])

    for src in spec.row_id_sources {
      match src {
        @plan.PrelockRowIdSource::ExprSource(expr~, is_batch_arg~) =>
          eval_prelock_row_id_expr(
            self, inter_decl, expr, is_batch_arg, input, param_types, expected_pks,
            expected_seen,
          )
        @plan.PrelockRowIdSource::ChildFkReverseLookup(
          child_entity~,
          child_id_expr~,
          fk_hops~,
          is_batch_arg~,
        ) => {
          if fk_hops.length() != 1 ||
            fk_hops[0].from_entity != child_entity ||
            fk_hops[0].to_entity != spec.entity ||
            fk_hops[0].parent_ref_col != "id" {
            if can_escalate {
              return false
            }
            continue
          }
          let child_pks : Array[String] = []
          let child_seen : Map[String, Bool] = Map([])
          eval_prelock_row_id_expr(
            self, inter_decl, child_id_expr, is_batch_arg, input, param_types, child_pks,
            child_seen,
          )
          if child_pks.length() == 0 {
            continue
          }
          child_pks.sort_by(String::lexical_compare)
          let gkey = "\{child_entity}\u0000\{encode_pg_text_array(child_pks)}"
          let fk_col = fk_hops[0].fk_col
          match rev_groups.get(gkey) {
            Some((_, _, fks)) => if !fks.contains(fk_col) { fks.push(fk_col) }
            None => {
              rev_group_order.push(gkey)
              rev_groups[gkey] = (child_entity, child_pks, [fk_col])
            }
          }
        }
      }
    }

    // Resolve all grouped single-hop `ChildFkReverseLookup` queries (`D-07.3`)
    for gkey in rev_group_order {
      match rev_groups.get(gkey) {
        Some((child_entity, child_pks, fk_cols)) => {
          let rev_sql = @sql_compiler.compile_child_fk_reverse_lookup_sql(
            child_entity,
            ReadOnlyArray::from_array(fk_cols),
          )
          let rows = tx.query(rev_sql, [
            @driver.SqlValue::Text(encode_pg_text_array(child_pks)),
          ]) catch {
            err => raise map_tx_error(err, tx, during_commit=false)
          }
          // `D-07.3`: Missing child row (0 rows or fewer than requested unique PKs) may race
          // with a concurrent `MatchBorn`; immediately rollback & escalate to `EXCLUSIVE`.
          if rows.length() < child_pks.length() {
            if can_escalate {
              return false
            }
          }
          for r in rows {
            for fi = 0; fi < fk_cols.length(); fi = fi + 1 {
              match
                sql_value_as_string(
                  r.get_at(1 + fi).unwrap_or(@driver.SqlValue::Null),
                ) {
                Some(parent_pk) =>
                  if !expected_seen.contains(parent_pk) {
                    expected_seen[parent_pk] = true
                    expected_pks.push(parent_pk)
                  }
                None => if can_escalate { return false }
              }
            }
          }
        }
        None => ()
      }
    }

    expected_pks.sort_by(String::lexical_compare)
    if expected_pks.length() > 0 {
      let typed_keys : Array[@driver.SqlValue] = []
      for pk in expected_pks {
        typed_keys.push(@driver.SqlValue::Text(pk))
      }
      let for_update = match spec.strength {
        @plan.PrelockStrength::ForUpdate => true
        @plan.PrelockStrength::ForNoKeyUpdate => false
      }
      let locked = self.execute_ordered_lateral_lock_typed(
        tx,
        spec.entity,
        typed_keys,
        ref_col="id",
        for_share=false,
        for_update~,
      )
      // `D-07.3`: If any expected anchor row did not exist (`locked.length() < expected_pks.length()`),
      // immediately rollback & escalate to `"_Gate_Group_<gid>" EXCLUSIVE MODE`.
      if spec.escalate_on_missing && locked.length() < expected_pks.length() {
        if can_escalate {
          return false
        }
      }
      prelocked_entities[spec.entity] = true
      tx_locked_entities[spec.entity] = true
      prelocked_pks_by_ent[spec.entity] = expected_pks
    } else {
      // Record empty prelock entry (e.g., nullable `pointer_fk := NULL`) so Mode D
      // `compute_fold_entity_scopes` knows `spec.entity` was covered with 0 rows and
      // never falls back to full-table `FOR NO KEY UPDATE` (`DEF-M03-S2-01`).
      prelocked_pks_by_ent[spec.entity] = []
    }
  }
  true
}

///|
/// Dispatches an interaction against PostgreSQL 18 inside a single transaction (with
/// bounded randomized exponential-backoff retries on `40001` / `40P01` / `55P03`
/// `RetryableConflict`), enforcing:
/// - Pre-snapshot two-level `TableGateLock` (`_Gate_Erasure_`, `_Gate_Group_`, `_Gate_Scc_`)
/// - Unified `G_tbl`-ordered exclusive prelocking with `D-07.3` single-shot `EXCLUSIVE` escalation
/// - Non-speculative canonical-order `FoldOp` + PG 18 `UNNEST + ANY` writeback with `_Change_`
/// - Cross-table `WAR` cycle sibling CTEs sharing PG 18 `s0` snapshot (Serializable only, `D-08.6`)
/// - PostgreSQL 18 IVM refresh (`Count`/`Sum` with `parent_ref_col`, `SameRowScalar`, `Lookup`)
/// - Rule-6 `_DispatchReached_` & occurrence-level `_reached_cause` provenance
/// - Fail-Closed `IS NOT TRUE` layer-end `GateDecl` checks
/// - Pre-commit `SET CONSTRAINTS ALL IMMEDIATE` deferred FK/UNIQUE enforcement
pub async fn Engine::dispatch(
  self : Engine,
  interaction_name : String,
  input~ : DispatchInput = DispatchInput::new(),
) -> DispatchResult raise EngineError {
  let compiled_inter = match self.plan.interaction(interaction_name) {
    Some(ip) => ip
    None => raise EngineError::UnknownInteraction(name=interaction_name)
  }
  let inter_decl = match self.plan.interaction_decl(interaction_name) {
    Some(d) => d
    None => raise EngineError::UnknownInteraction(name=interaction_name)
  }

  // Validate required scalar & array interaction parameters (`F-03`)
  validate_declared_params_and_arrays(
    inter_decl.params,
    input.params,
    input.array_params,
    interaction_name,
  )

  let (root_decls, rule_decls) = self.build_runtime_decls_for_interaction(
    inter_decl,
  )

  let drv_iso = match compiled_inter.isolation {
    @plan.IsolationLevel::ReadCommitted => @driver.IsolationLevel::ReadCommitted
    @plan.IsolationLevel::Serializable => @driver.IsolationLevel::Serializable
  }

  let mut last_retry_sqlstate : String? = None
  let mut last_retry_msg : String = ""
  let retry_rng = self.new_retry_rng()
  let mut escalated_exclusive_group_gate = false
  let mut attempt : Int32 = 1

  while attempt <= self.max_retries {
    let tx = self.driver.begin_transaction(drv_iso) catch {
      err =>
        match err.classify(during_commit=false) {
          @driver.DriverFailureKind::RetryableConflict => {
            last_retry_sqlstate = extract_sqlstate_from_driver_error(err)
            last_retry_msg = driver_error_message(err)
            if attempt < self.max_retries {
              self.sleep_retry_backoff(retry_rng, attempt)
              attempt = attempt + 1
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
      DispatchTxOutcome,
      (EngineError, Bool, String?, String),
    ] = try {
      let res = self.execute_dispatch_attempt_in_tx(
        tx,
        compiled_inter,
        inter_decl,
        root_decls,
        rule_decls,
        input,
        attempt,
        escalated_exclusive_group_gate~,
        allow_group_escalation=true,
      )
      Ok(res)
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
            attempt = attempt + 1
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
      Ok(DispatchTxOutcome::EscalateToExclusiveGroupGate) => {
        // `D-07.3`: Immediately release `SHARE` gate & any partial locks, then re-run ONCE under
        // `"_Gate_Group_<gid>" IN EXCLUSIVE MODE` without consuming normal retry quota!
        self.driver.rollback(tx) catch {
          _ => ()
        }
        escalated_exclusive_group_gate = true
        continue
      }
      Ok(DispatchTxOutcome::Completed(res)) => {
        // Commit transaction; classify commit failures with `during_commit=true`!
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
                attempt = attempt + 1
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
async fn Engine::execute_dispatch_body_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  compiled_inter : @plan.CompiledInteractionPlan,
  inter_decl : @ontology.InteractionDecl,
  root_decls : Array[RuntimeDecl],
  rule_decls : Array[RuntimeDecl],
  input : DispatchInput,
  attempt : Int32,
  skip_scc_gates~ : Bool = false,
  preacquired_exclusive_group_gate~ : Bool = false,
  skip_erasure_gates~ : Bool = false,
  acquired_erasure_gates~ : Map[Int64, Bool]? = None,
  fired_timer_disarmed~ : (String, String, String)? = None,
  skip_ep_arm~ : (String, String)? = None,
) -> DispatchResult raise EngineError {
  match
    self.execute_dispatch_attempt_in_tx(
      tx,
      compiled_inter,
      inter_decl,
      root_decls,
      rule_decls,
      input,
      attempt,
      skip_scc_gates~,
      preacquired_exclusive_group_gate~,
      skip_erasure_gates~,
      acquired_erasure_gates~,
      fired_timer_disarmed~,
      skip_ep_arm~,
      escalated_exclusive_group_gate=true,
      allow_group_escalation=false,
    ) {
    DispatchTxOutcome::Completed(res) => res
    DispatchTxOutcome::EscalateToExclusiveGroupGate =>
      raise EngineError::SafetyViolation(
        kind="UNEXPECTED_GROUP_ESCALATION",
        detail="execute_dispatch_body_in_tx must not request group escalation",
      )
  }
}

///|
async fn Engine::execute_dispatch_attempt_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  compiled_inter : @plan.CompiledInteractionPlan,
  inter_decl : @ontology.InteractionDecl,
  root_decls : Array[RuntimeDecl],
  rule_decls : Array[RuntimeDecl],
  input : DispatchInput,
  attempt : Int32,
  skip_scc_gates~ : Bool = false,
  preacquired_exclusive_group_gate~ : Bool = false,
  skip_erasure_gates~ : Bool = false,
  acquired_erasure_gates~ : Map[Int64, Bool]? = None,
  fired_timer_disarmed~ : (String, String, String)? = None,
  skip_ep_arm~ : (String, String)? = None,
  escalated_exclusive_group_gate~ : Bool = false,
  allow_group_escalation~ : Bool = false,
) -> DispatchTxOutcome raise EngineError {
  // 0. Acquire shared `TableGateLock` subject-erasure locks (`1..9999` ASC) BEFORE
  //    `ConflictGroup` / `G_tbl` SCC gates and any row locks (`D-01`, `D-06.2`). Zero SQL when empty!
  let held_erasure_gates : Map[Int64, Bool] = match acquired_erasure_gates {
    Some(m) => m
    None => Map([])
  }
  if !skip_erasure_gates && compiled_inter.required_erasure_gates.length() > 0 {
    let eg_arr : Array[Int64] = []
    for gid in compiled_inter.required_erasure_gates {
      eg_arr.push(gid)
      held_erasure_gates[gid] = true
    }
    let _ = self.acquire_erasure_gates_in_tx(tx, eg_arr, exclusive=false)
  }

  // 1. Acquire pre-snapshot ConflictGroup (`_Gate_Group_<gid>` SHARE/EXCLUSIVE) for `ReadCommitted`
  //    OR `G_tbl` SCC (`_Gate_Scc_<gid>` EXCLUSIVE) for `Serializable` (`D-01`, `D-07`, `D-08`).
  let mut effective_exclusive_group_gate = preacquired_exclusive_group_gate
  let mut can_escalate_group_gate = false
  if !skip_scc_gates {
    match compiled_inter.isolation {
      @plan.IsolationLevel::ReadCommitted =>
        if !preacquired_exclusive_group_gate {
          match compiled_inter.group_gate_mode {
            @plan.GroupGateMode::NoGate => ()
            @plan.GroupGateMode::Shared(gate_id~) => {
              let is_excl = escalated_exclusive_group_gate
              if is_excl {
                effective_exclusive_group_gate = true
              } else if allow_group_escalation {
                can_escalate_group_gate = true
              }
              let _ = self.acquire_table_gates_in_tx(
                tx,
                [@sql_compiler.group_gate_table_name(gate_id)],
                exclusive=is_excl,
              )
            }
            @plan.GroupGateMode::Exclusive(gate_id~) => {
              effective_exclusive_group_gate = true
              let _ = self.acquire_table_gates_in_tx(
                tx,
                [@sql_compiler.group_gate_table_name(gate_id)],
                exclusive=true,
              )
            }
          }
        }
      @plan.IsolationLevel::Serializable =>
        if compiled_inter.required_scc_gates.length() > 0 {
          let _ = self.acquire_scc_gates_in_tx(
            tx,
            compiled_inter.required_scc_gates,
          )
        }
    }
  }

  // 1b. Map declared interaction parameter types for exact `$k::type` binding on `Null` / `Decimal`
  let param_types : Map[String, @ontology.ColumnValueType] = Map([])
  for p in inter_decl.params {
    param_types[p.name] = p.value_type
  }

  let tx_locked_entities : Map[String, Bool] = Map([])
  let prelocked_entities : Map[String, Bool] = Map([])
  let prelocked_pks_by_ent : Map[String, Array[String]] = Map([])
  let is_rc_tx = compiled_inter.isolation == @plan.IsolationLevel::ReadCommitted

  // 1b+. Unified Ordered Pre-Lock Phase (`D-07.3`, `D-07.4`):
  //      For `ReadCommitted` interactions with non-empty `unified_prelocks` (not holding `Exclusive`
  //      group gate), acquire all anchor, Step 1c caller, Lookup target, and deletable FK parent
  //      locks in ONE strictly ordered `G_tbl` pass BEFORE Step 1c and Layer 0.
  if is_rc_tx &&
    !effective_exclusive_group_gate &&
    compiled_inter.unified_prelocks.length() > 0 {
    if inter_decl.reverify_caller_in_tx && input.caller_id is None {
      raise EngineError::Refused(code="CALLER_UNAUTHENTICATED")
    }
    let prelock_ok = self.execute_unified_prelocks_in_tx(
      tx, compiled_inter, inter_decl, input, param_types, can_escalate_group_gate,
      prelocked_entities, prelocked_pks_by_ent, tx_locked_entities,
    )
    if !prelock_ok {
      return DispatchTxOutcome::EscalateToExclusiveGroupGate
    }
  }

  // `D-05` (`REQ-06`): Under `ReadCommitted` without an `Exclusive` group gate, ALWAYS pass
  // `Some(prelocked_pks_by_ent)` (even when empty, e.g. pure root-anchor `MatchBorn` with 0
  // `unified_prelocks`) so `compute_fold_entity_scopes` merges statically evaluable `MatchBorn`/
  // `MatchKeyOrBorn` PKs instead of falling back to unscoped child full-table locks.
  let active_prelocked_pks : Map[String, Array[String]]? = if is_rc_tx &&
    !effective_exclusive_group_gate {
    Some(prelocked_pks_by_ent)
  } else {
    None
  }

  // 1c. Enforce in-transaction caller qualification re-verification & `caller_policy` (D-06.3, D-07.4)
  self.enforce_caller_policy_in_tx(
    tx,
    compiled_inter,
    inter_decl,
    root_decls,
    rule_decls,
    input,
    param_types,
    tx_locked_entities,
    prelocked_entities~,
    is_read_committed=is_rc_tx,
  )

  // 1d. O3: Idempotency key replay check STRICTLY AFTER caller policy & BEFORE private business state
  let mut idemp_payload_sha256 : String? = None
  let idemp_caller_key = input.caller_id.unwrap_or("")
  match input.idempotency_key {
    Some(ikey) => {
      if ikey.length() == 0 {
        raise EngineError::InvalidParam(
          name="idempotency_key",
          reason="idempotency_key must not be empty",
        )
      }
      let sha = compute_dispatch_payload_sha256(inter_decl.name, input)
      idemp_payload_sha256 = Some(sha)
      let lk_op = @sql_compiler.compile_idempotency_lookup_op()
      let lk_sql = match lk_op {
        @sql_compiler.SqlPlanOp::IdempotencyLookup(sql~) => sql
        _ => ""
      }
      let existing = tx.query(lk_sql, [
        @driver.SqlValue::Text(inter_decl.name),
        @driver.SqlValue::Text(ikey),
        @driver.SqlValue::Text(idemp_caller_key),
      ]) catch {
        err => raise map_tx_error(err, tx, during_commit=false)
      }
      self.record_executed_op_tag(lk_op.op_tag())
      if existing.length() > 0 {
        let stored_sha = match existing[0].get_at(0) {
          Some(@driver.SqlValue::Text(s)) => s
          _ => ""
        }
        if stored_sha != sha {
          raise EngineError::IdempotencyPayloadMismatch(key=ikey)
        }
        let stored_json = match existing[0].get_at(1) {
          Some(@driver.SqlValue::Text(s)) => s
          _ => "{}"
        }
        let (cached_outcome, cached_deleted_blobs) = decode_dispatch_outcome_json(
          stored_json,
        )
        return DispatchTxOutcome::Completed({
          tx_id: tx.tx_id(),
          attempts: attempt,
          layers_executed: 0,
          outcome: cached_outcome,
          reached_causes: ReadOnlyArray::from_array([]),
          deleted_blob_refs: cached_deleted_blobs,
        })
      }
    }
    None => ()
  }

  let reached : Map[ReachedKey, Array[ReachedCauseRecord]] = Map([])
  let all_reached_causes : Array[ReachedCauseRecord] = []
  let created_ids_by_ent : Map[String, Array[String]] = Map([])
  let touched_ids_by_ent : Map[String, Map[String, Bool]] = Map([])
  let deleted_ids_by_ent : Map[String, Map[String, Bool]] = Map([])
  let deleted_blob_refs_set : Map[String, Bool] = Map([])
  let deleted_subject_hop_vals : Map[(String, String), Array[@driver.SqlValue]] = Map([],
  )
  let updated_max_version_by_ent : Map[String, Int64] = Map([])
  let tx_initial_state : Map[(String, String, String), String?] = Map([])
  let tx_entered_states : Map[(String, String, String), Bool] = Map([])
  let tx_visited_states_by_row : Map[(String, String, String), Array[String?]] = Map([],
  )
  let tx_initial_col_vals : Map[(String, String, String), @driver.SqlValue] = Map([],
  )
  let mut used_dispatch_reached = false
  let mut pending_triggers : Array[EmittedTrigger]? = None
  let mut layer : Int32 = 0
  let mut layers_executed : Int32 = 0

  // Collect all entity gates in deterministic `decl_ordinal` order
  let all_gates : Array[@ontology.GateDecl] = []
  for ent in self.plan.entities() {
    for g in ent.gates() {
      all_gates.push(g)
    }
  }
  all_gates.sort_by(fn(a, b) {
    let c = a.decl_ordinal().compare(b.decl_ordinal())
    if c != 0 {
      c
    } else {
      a.name().lexical_compare(b.name())
    }
  })

  // Helper: checks if an entity has any outgoing cascade rule, derived column/dependent, gate, outbox, timer, or external process
  fn entity_has_post_layer_hooks(ent : String) -> Bool {
    if self.outboxes_by_ent.contains(ent) ||
      self.timers_by_ent.contains(ent) ||
      self.external_processes_by_ent.contains(ent) {
      return true
    }
    for r in rule_decls {
      if r.cause_ent == ent {
        return true
      }
    }
    for g in all_gates {
      if g.entity() == ent {
        return true
      }
    }
    match self.entity_map.get(ent) {
      Some(sp) => {
        if sp.derived().length() > 0 {
          return true
        }
        for c in sp.columns() {
          if self.plan
            .derived_graph()
            .closure_of(@ontology.ColRef::new(ent, c.name))
            .length() >
            0 {
            return true
          }
        }
      }
      None => ()
    }
    false
  }

  while true {
    // 1. Build active declarations for this layer BEFORE touching PostgreSQL!
    //    If pending_triggers matches 0 cascade rules, exit immediately with 0 SQL!
    let active_layer_decls : Array[ActiveLayerDecl] = []
    match pending_triggers {
      None =>
        for act in root_decls {
          active_layer_decls.push({ decl: act, cause_pks: [], })
        }
      Some(trigs) => {
        if trigs.length() == 0 {
          break
        }
        for r in rule_decls {
          let matched_cpks : Array[String] = []
          let seen_cpk : Map[String, Bool] = Map([])
          for trig in trigs {
            let matches_trig = if r.cause_on_born {
              trig.is_born && trig.entity == r.cause_ent
            } else {
              !trig.is_born &&
              trig.entity == r.cause_ent &&
              trig.state == r.cause_state
            }
            if matches_trig && !seen_cpk.contains(trig.row_id) {
              seen_cpk[trig.row_id] = true
              matched_cpks.push(trig.row_id)
            }
          }
          if matched_cpks.length() > 0 {
            matched_cpks.sort_by(String::lexical_compare)
            active_layer_decls.push({ decl: r, cause_pks: matched_cpks, })
          }
        }
      }
    }
    if active_layer_decls.length() == 0 {
      break
    }

    let mut lp_opt : @plan.CompiledLayerPlan? = None
    for lp in compiled_inter.layers {
      if lp.layer_index == layer {
        lp_opt = Some(lp)
        break
      }
    }

    // Mode A: Layer 0 cross-table `WAR` cycle (Scenario 17): single PG 18 sibling CTE statement
    // with `$k::type` bound parameters (`DEF-C19-03`), unrestricted by unrelated schema extras!
    // `D-08.6` / `D-12`: strictly forbidden under `IsolationLevel::ReadCommitted` (fall back to Mode C/D).
    if pending_triggers is None &&
      allow_mode_a_for_isolation(compiled_inter.isolation) {
      match lp_opt {
        Some(lp0) =>
          if lp0.has_cross_table_war_cycle && lp0.fold_entities.length() == 0 {
            let mut war_ent_has_hooks = false
            for d in root_decls {
              if entity_has_post_layer_hooks(d.target_ent) {
                war_ent_has_hooks = true
                break
              }
            }
            if !war_ent_has_hooks {
              match
                try_compile_war_sibling_cte_layer(
                  self, root_decls, input, param_types,
                ) {
                Some(
                  (
                    @sql_compiler.SqlPlanOp::CrossTableWarSiblingCte(sql~, ..),
                    war_params,
                  ),
                ) => {
                  let params : Array[@driver.SqlValue] = [
                    @driver.SqlValue::Int(tx.tx_id()),
                    @driver.SqlValue::Int(0L),
                  ]
                  for wp in war_params {
                    params.push(wp)
                  }
                  let wrows = tx.query(sql, params) catch {
                    err => raise map_tx_error(err, tx, during_commit=false)
                  }
                  self.record_executed_op_tag(
                    @sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag,
                  )
                  for wr in wrows {
                    match (wr.get_at(0), wr.get_at(1)) {
                      (
                        Some(@driver.SqlValue::Text("_vf_viol")),
                        Some(@driver.SqlValue::Text(rid)),
                      ) =>
                        raise EngineError::SafetyViolation(
                          kind="VALID_FROM_STATES_VIOLATION",
                          detail="Mode A cross-table WAR transition violated valid_from_states on row \{rid}",
                        )
                      _ => ()
                    }
                  }
                  for wr in wrows {
                    match (wr.get_at(0), wr.get_at(1)) {
                      (
                        Some(@driver.SqlValue::Text(ent)),
                        Some(@driver.SqlValue::Text(rid)),
                      ) => {
                        let ver = sql_value_as_int64(
                          wr.get_at(2).unwrap_or(@driver.SqlValue::Int(0L)),
                        ).unwrap_or(0L)
                        record_touched_row_and_version(
                          touched_ids_by_ent, updated_max_version_by_ent, ent, rid,
                          ver,
                        )
                      }
                      _ => ()
                    }
                  }
                  layers_executed = 1
                  break
                }
                _ => ()
              }
            }
          }
        None => ()
      }
    }

    // Mode B: Layer 0 mixed fold+set single-entity publish via `"_FoldStage_<Entity>"` (D-04.4),
    // allowed even when unrelated schema entities have cascades, derived columns, or gates (`DEF-C19-01`)!
    if pending_triggers is None {
      match lp_opt {
        Some(lp0) =>
          if lp0.mixed_fold_set_entities.length() == 1 &&
            !entity_has_post_layer_hooks(lp0.mixed_fold_set_entities[0]) {
            if self.try_execute_mixed_fold_set_layer0_in_tx(
                tx,
                lp0,
                root_decls,
                input,
                param_types,
                created_ids_by_ent,
                touched_ids_by_ent,
                updated_max_version_by_ent,
                prelocked_pks_by_ent=active_prelocked_pks,
              ) {
              layers_executed = 1
              break
            }
          }
        None => ()
      }
    }

    // Mode C / Hybrid Mode C + Mode D segmented execution (`DEF-C19-01..03`, `DEF-C45-02`, `DEF-C46-01`):
    // Partitions the layer into strictly ordered contiguous Mode C (zero-row-pull) and Mode D
    // segments along `(war_ord, G_tbl entity_lock_order)` with zero lock-order inversions and
    // cross-segment deterministic declaration-order `RefusalKey` arbitration!
    let layer_segments = self.partition_layer_mode_c_and_mode_d(
      lp_opt, active_layer_decls, input, param_types, all_gates, used_dispatch_reached,
      tx_locked_entities,
    )
    let layer_triggers : Array[EmittedTrigger] = []
    let layer_entered_states : Array[(String, String, String)] = []
    let layer_fold_refusals : Array[(RefusalKey, String)] = []
    let mut layer_did_work = false

    for seg in layer_segments {
      match seg {
        LayerExecSegment::ModeC(c_plans) => {
          if layer_fold_refusals.length() > 0 || c_plans.length() == 0 {
            continue
          }
          let mc_lock_ord : Map[String, Int32] = Map([])
          for pair in self.plan.table_write_graph().entity_lock_order {
            mc_lock_ord[pair.0] = pair.1
          }
          verify_runtime_mode_c_lock_footprint(
            layer, lp_opt, c_plans, mc_lock_ord,
          )
          for ep in c_plans {
            match ep {
              FlatEntityExecPlan::Birth(entity~, ..)
              | FlatEntityExecPlan::Update(entity~, ..)
              | FlatEntityExecPlan::Delete(entity~, ..) =>
                tx_locked_entities[entity] = true
            }
          }
          let (c_used_r, c_trigs, c_entered, c_refusals) = self.execute_flat_entity_plans_in_tx(
            tx, layer, c_plans, reached, created_ids_by_ent, touched_ids_by_ent,
            deleted_ids_by_ent, deleted_blob_refs_set, deleted_subject_hop_vals,
            updated_max_version_by_ent, all_reached_causes, tx_initial_state, tx_entered_states,
            tx_visited_states_by_row, tx_initial_col_vals,
          )
          for rf in c_refusals {
            layer_fold_refusals.push(rf)
          }
          if c_refusals.length() == 0 {
            layer_did_work = true
            if c_used_r {
              used_dispatch_reached = true
            }
            for t in c_trigs {
              layer_triggers.push(t)
            }
            for est in c_entered {
              layer_entered_states.push(est)
            }
          }
        }
        LayerExecSegment::ModeD(mode_d_decls) => {
          if mode_d_decls.length() == 0 {
            continue
          }
          let already_anchored_pairs : Map[(String, String), Bool] = Map([])
          // Pre-snapshot standalone `_GroupAnchor_` UPSERT for static birth inputs (ensuring SERIALIZABLE
          // late host births / detail births hit `_GroupAnchor_` before loading `s0`, D-05.1).
          let pre_anchor_aids : Array[String] = []
          let pre_anchor_hashes : Array[String] = []
          let pre_empty_st = MemState::new()
          let pre_empty_view : CheckedView = {
            engine: self,
            s0: pre_empty_st,
            base_cur: pre_empty_st,
            derived_cur: pre_empty_st,
            live_base_cells: Map([]),
            live_derived_cells: Map([]),
            allowed_reads: None,
            obs_derived_reads: Map([]),
            obs_base_reads: Map([]),
          }
          if layer_fold_refusals.length() == 0 {
            for ad in mode_d_decls {
              let d = ad.decl
              if !d.pure_born && !d.key_or_born {
                continue
              }
              let nat_defs : Array[(String, Array[String])] = []
              for d_cr, ddef in self.derived_defs {
                match ddef {
                  @ontology.DerivedDef::GroupAggregate(
                    source_entity~,
                    group_by_fks~,
                    ..
                  )
                  | @ontology.DerivedDef::Extremum(
                    source_entity~,
                    group_by_fks~,
                    ..
                  ) =>
                    if is_natural_key_group_agg(
                        self,
                        d_cr.entity,
                        source_entity,
                        group_by_fks,
                      ) {
                      let aid = "\{d_cr.entity}.\{d_cr.col}"
                      if d_cr.entity == d.target_ent {
                        let cols : Array[String] = []
                        for fk in group_by_fks {
                          cols.push(fk.parent_ref_col)
                        }
                        nat_defs.push((aid, cols))
                      }
                      if source_entity == d.target_ent {
                        let cols : Array[String] = []
                        for fk in group_by_fks {
                          cols.push(fk.child_fk_col)
                        }
                        nat_defs.push((aid, cols))
                      }
                    }
                  _ => ()
                }
              }
              if nat_defs.length() == 0 {
                continue
              }
              let birth_patches_opt : ReadOnlyArray[@ontology.FieldPatch]? = match
                d.body {
                @ontology.TransitionStmt::Patch(ps) => Some(ps)
                @ontology.TransitionStmt::KeyOrBornBranch(
                  on_born=@ontology.TransitionStmt::Patch(ps),
                  ..
                ) => Some(ps)
                _ => None
              }
              match birth_patches_opt {
                None => ()
                Some(ps) => {
                  let mut all_pure = true
                  for p in ps {
                    match p.kind() {
                      @ontology.FieldPatchKind::Set(expr~, ..) =>
                        if expr_has_db_read(expr) {
                          all_pure = false
                          break
                        }
                      @ontology.FieldPatchKind::AddDelta(delta~) =>
                        if expr_has_db_read(delta) {
                          all_pure = false
                          break
                        }
                      @ontology.FieldPatchKind::SetState(..) => ()
                    }
                  }
                  if all_pure {
                    let id_expr_opt = match d.match_spec {
                      @ontology.MatchSpec::MatchBorn(id_expr~)
                      | @ontology.MatchSpec::MatchKeyOrBorn(id_expr~) =>
                        Some(id_expr)
                      _ => None
                    }
                    let mut missing_cause_pk = false
                    if ad.cause_pks.length() == 0 {
                      match id_expr_opt {
                        Some(ie) =>
                          if expr_uses_cause_pk(ie) {
                            missing_cause_pk = true
                          }
                        None => ()
                      }
                      for p in ps {
                        match p.kind() {
                          @ontology.FieldPatchKind::Set(expr~, ..) =>
                            if expr_uses_cause_pk(expr) {
                              missing_cause_pk = true
                            }
                          @ontology.FieldPatchKind::AddDelta(delta~) =>
                            if expr_uses_cause_pk(delta) {
                              missing_cause_pk = true
                            }
                          @ontology.FieldPatchKind::SetState(..) => ()
                        }
                      }
                    }
                    if !missing_cause_pk {
                      let items : Array[Map[String, @driver.SqlValue]] = if d.is_batch {
                        input.batch_items.get(d.name).unwrap_or([])
                      } else {
                        match input.batch_items.get(d.name) {
                          Some(arr) =>
                            if arr.length() > 0 {
                              [arr[0]]
                            } else {
                              [Map([])]
                            }
                          None => [Map([])]
                        }
                      }
                      let cause_list : Array[String] = if ad.cause_pks.length() >
                        0 {
                        ad.cause_pks
                      } else {
                        [""]
                      }
                      for cpk in cause_list {
                        for item in items {
                          let base_ectx : EvalCtx = {
                            own_ent: d.target_ent,
                            own_pk: "",
                            cause_pk: cpk,
                            params: input.params,
                            array_params: input.array_params,
                            param_types,
                            arg_fields: item,
                            caller_id: input.caller_id,
                            now_ms: input.now_ms,
                          }
                          let vals : Map[String, @driver.SqlValue] = Map([])
                          let mut born_pk_opt : String? = None
                          match id_expr_opt {
                            Some(ie) =>
                              if !expr_has_row_or_db_dep(ie) {
                                let iv = eval_expr_checked(
                                  pre_empty_view, ie, base_ectx,
                                )
                                vals["id"] = iv
                                born_pk_opt = sql_value_as_string(iv)
                              }
                            None => ()
                          }
                          let row_ectx : EvalCtx = match born_pk_opt {
                            Some(pk) => { ..base_ectx, own_pk: pk, }
                            None => base_ectx
                          }
                          let poisoned_add : Map[String, Bool] = Map([])
                          for p in ps {
                            let target_div_scale = match
                              self.col_types.get(
                                @ontology.ColRef::new(p.entity(), p.col()),
                              ) {
                              Some(
                                @ontology.ColumnValueType::Decimal(scale~, ..),
                              ) => Some(scale)
                              _ => None
                            }
                            match p.kind() {
                              @ontology.FieldPatchKind::Set(expr~, ..) =>
                                if born_pk_opt is Some(_) ||
                                  !expr_uses_target_pk(expr) {
                                  vals[p.col()] = eval_expr_checked(
                                    pre_empty_view,
                                    expr,
                                    row_ectx,
                                    target_div_scale~,
                                  )
                                  poisoned_add.remove(p.col())
                                }
                              @ontology.FieldPatchKind::AddDelta(delta~) =>
                                if born_pk_opt is Some(_) ||
                                  !expr_uses_target_pk(delta) {
                                  let dv = eval_expr_checked(
                                    pre_empty_view,
                                    delta,
                                    row_ectx,
                                    target_div_scale~,
                                  )
                                  let cur_v = vals
                                    .get(p.col())
                                    .unwrap_or(@driver.SqlValue::Null)
                                  let (nv, np) = apply_add_delta_value(
                                    cur_v,
                                    dv,
                                    poisoned_add.contains(p.col()),
                                  )
                                  vals[p.col()] = nv
                                  if np {
                                    poisoned_add[p.col()] = true
                                  } else {
                                    poisoned_add.remove(p.col())
                                  }
                                }
                              @ontology.FieldPatchKind::SetState(state~) => {
                                vals[p.col()] = @driver.SqlValue::Text(state)
                                poisoned_add.remove(p.col())
                              }
                            }
                          }
                          for nd in nat_defs {
                            let parts : Array[String] = []
                            let mut ok = true
                            for c in nd.1 {
                              let kty = self.col_types.get(
                                @ontology.ColRef::new(d.target_ent, c),
                              )
                              match vals.get(c) {
                                Some(v) =>
                                  match
                                    sql_value_as_canonical_key_string(v, kty) {
                                    Some(s) => parts.push(s)
                                    None => {
                                      ok = false
                                      break
                                    }
                                  }
                                None => {
                                  ok = false
                                  break
                                }
                              }
                            }
                            if ok {
                              let h = hash_group_key_tuple(parts)
                              pre_anchor_aids.push(nd.0)
                              pre_anchor_hashes.push(h)
                              already_anchored_pairs[(nd.0, h)] = true
                            }
                          }
                        }
                      }
                    }
                  }
                }
              }
            }
            if pre_anchor_aids.length() > 0 {
              self.execute_group_anchor_upsert_in_tx(
                tx, pre_anchor_aids, pre_anchor_hashes,
              )
            }
          }

          let needed_ents = compute_needed_fold_entities(self, mode_d_decls)
          for ne in needed_ents {
            tx_locked_entities[ne] = true
          }
          let fold_scopes = compute_fold_entity_scopes(
            self,
            mode_d_decls,
            needed_ents,
            input,
            param_types,
            prelocked_pks_by_ent=active_prelocked_pks,
          )
          verify_runtime_layer_lock_footprint(
            layer, lp_opt, mode_d_decls, needed_ents, fold_scopes,
          )
          let for_update_ents : Map[String, Bool] = Map([])
          for ad in mode_d_decls {
            if ad.decl.deletes_row {
              for_update_ents[ad.decl.target_ent] = true
            }
          }
          let s0 = self.load_s0_snapshot_in_tx(
            tx,
            needed_ents,
            scopes=fold_scopes,
            for_update_ents~,
          )

          let mode_d_ent_set : Map[String, Bool] = Map([])
          for ad in mode_d_decls {
            mode_d_ent_set[ad.decl.target_ent] = true
          }

          let invs : Array[Invocation] = []
          match pending_triggers {
            None =>
              for ad in mode_d_decls {
                let act = ad.decl
                let mut matched_for_act : Int32 = 0
                if act.is_batch {
                  let items = input.batch_items.get(act.name).unwrap_or([])
                  for p_idx = 0; p_idx < items.length(); p_idx = p_idx + 1 {
                    let insts = instantiate_decl_against_s0(
                      self,
                      s0,
                      reached,
                      act,
                      "root",
                      "",
                      p_idx,
                      items[p_idx],
                      input,
                      param_types~,
                    )
                    matched_for_act = matched_for_act + insts.length()
                    for inv in insts {
                      invs.push(inv)
                    }
                  }
                } else {
                  let single_args = match input.batch_items.get(act.name) {
                    Some(arr) => if arr.length() > 0 { arr[0] } else { Map([]) }
                    None => Map([])
                  }
                  let insts = instantiate_decl_against_s0(
                    self,
                    s0,
                    reached,
                    act,
                    "root",
                    "",
                    0,
                    single_args,
                    input,
                    param_types~,
                  )
                  matched_for_act = insts.length()
                  for inv in insts {
                    invs.push(inv)
                  }
                }
                if matched_for_act == 0 {
                  match act.on_zero_match_refuse {
                    Some(refuse_code) =>
                      layer_fold_refusals.push(
                        (
                          {
                            decl_ordinal: act.decl_ordinal,
                            decl_name: act.name,
                            branch_ordinal: 0,
                            payload_index: 0,
                            code: refuse_code,
                          },
                          refuse_code,
                        ),
                      )
                    None => ()
                  }
                }
              }
            Some(trigs) =>
              for trig in trigs {
                for r in rule_decls {
                  if !mode_d_ent_set.contains(r.target_ent) {
                    continue
                  }
                  let matches_trig = if r.cause_on_born {
                    trig.is_born && trig.entity == r.cause_ent
                  } else {
                    !trig.is_born &&
                    trig.entity == r.cause_ent &&
                    trig.state == r.cause_state
                  }
                  if matches_trig {
                    let insts = instantiate_decl_against_s0(
                      self,
                      s0,
                      reached,
                      r,
                      trig.entity,
                      trig.row_id,
                      0,
                      Map([]),
                      input,
                      param_types~,
                    )
                    for inv in insts {
                      invs.push(inv)
                    }
                  }
                }
              }
          }

          if invs.length() > 0 {
            let fold_res = execute_layer_fold(
              self,
              s0,
              reached,
              invs,
              input,
              layer,
              defer_refusals=true,
              param_types~,
            )
            if fold_res.refusals.length() > 0 {
              for rf in fold_res.refusals {
                layer_fold_refusals.push(rf)
              }
              continue
            }
            if layer_fold_refusals.length() > 0 {
              continue
            }
            layer_did_work = true
            for est in fold_res.entered_states {
              match self.state_col_by_state.get((est.0, est.1)) {
                Some(sc) =>
                  record_tx_state_entry(
                    tx_entered_states,
                    tx_visited_states_by_row,
                    est.0,
                    sc,
                    est.2,
                    Some(est.1),
                  )
                None => ()
              }
              layer_entered_states.push(est)
            }

            // Flush net births and net updates to PostgreSQL 18 with full `_Change_` audit projection
            // strictly in `G_tbl.entity_lock_order` (`DEF-C47-02`).
            let flush_lock_ord : Map[String, Int32] = Map([])
            for pair in self.plan.table_write_graph().entity_lock_order {
              flush_lock_ord[pair.0] = pair.1
            }
            let sorted_touched : Array[String] = []
            for ent in fold_res.touched_entities {
              sorted_touched.push(ent)
            }
            sorted_touched.sort_by(fn(a, b) {
              let oa = flush_lock_ord.get(a).unwrap_or(999999)
              let ob = flush_lock_ord.get(b).unwrap_or(999999)
              let c = oa.compare(ob)
              if c != 0 {
                c
              } else {
                a.lexical_compare(b)
              }
            })
            for ent in sorted_touched {
              let births = fold_res.net_births.get(ent).unwrap_or([])
              let upds = fold_res.net_updates.get(ent).unwrap_or([])
              let dels = fold_res.net_deletes.get(ent).unwrap_or([])
              let pure_births : Array[(String, Map[String, @driver.SqlValue])] = []
              let kob_births : Array[(String, Map[String, @driver.SqlValue])] = []
              for b in births {
                if fold_res.birth_is_kob_by_row.get((ent, b.0)).unwrap_or(false) {
                  kob_births.push(b)
                } else {
                  pure_births.push(b)
                }
              }
              let ent_st_cols = self.entity_state_cols.get(ent).unwrap_or([])
              let watch_cols = timer_watch_cols_for_entity(self, ent)
              for u in upds {
                match s0.get_row(ent, u.0) {
                  Some(old_row) => {
                    for sc in ent_st_cols {
                      let old_s_opt : String? = match old_row.get(sc) {
                        Some(@driver.SqlValue::Text(old_s)) =>
                          if old_s.length() > 0 {
                            Some(old_s)
                          } else {
                            None
                          }
                        _ => None
                      }
                      record_tx_initial_state(
                        tx_initial_state,
                        ent,
                        sc,
                        u.0,
                        old_s_opt,
                      )
                      match u.1.get(sc) {
                        Some(new_v) => {
                          let new_s_opt : String? = match new_v {
                            @driver.SqlValue::Text(ns) =>
                              if ns.length() > 0 {
                                Some(ns)
                              } else {
                                None
                              }
                            _ => None
                          }
                          if old_s_opt != new_s_opt && new_s_opt is None {
                            record_tx_state_entry(
                              tx_entered_states,
                              tx_visited_states_by_row,
                              ent,
                              sc,
                              u.0,
                              None,
                            )
                          }
                        }
                        None => ()
                      }
                    }
                    for wc in watch_cols {
                      if u.1.contains(wc) {
                        record_tx_initial_col_val(
                          tx_initial_col_vals,
                          ent,
                          u.0,
                          wc,
                          old_row.get(wc).unwrap_or(@driver.SqlValue::Null),
                        )
                      }
                    }
                  }
                  None => ()
                }
              }
              for b in births {
                match created_ids_by_ent.get(ent) {
                  Some(arr) => arr.push(b.0)
                  None => created_ids_by_ent[ent] = [b.0]
                }
              }
              for d in dels {
                record_deleted_row_and_invalidate_version(
                  touched_ids_by_ent,
                  deleted_ids_by_ent,
                  updated_max_version_by_ent,
                  ent,
                  d.0,
                )
              }
              let collect_del_hops = input.idempotency_key is Some(_)
              let wb_rows = if pure_births.length() > 0 &&
                kob_births.length() > 0 {
                // R3-B-04: Split same-layer mixed `MatchBorn` + `MatchKeyOrBorn` births on the
                // same entity into 2 batches so `MatchBorn` PK collisions still refuse immediately
                // (`DUPLICATE_PRIMARY_KEY`) while `MatchKeyOrBorn` PK races retry cleanly.
                let r1 = self.flush_entity_fold_writeback_in_tx(
                  tx,
                  ent,
                  layer,
                  pure_births,
                  upds,
                  deletes=dels,
                  retryable_key_or_born_pk=false,
                  deleted_blob_refs_set~,
                  deleted_subject_hop_vals~,
                  collect_deleted_subject_hops=collect_del_hops,
                )
                let r2 = self.flush_entity_fold_writeback_in_tx(
                  tx,
                  ent,
                  layer,
                  kob_births,
                  [],
                  deletes=[],
                  retryable_key_or_born_pk=true,
                )
                for row2 in r2 {
                  r1.push(row2)
                }
                r1
              } else {
                let retryable_kob_pk = kob_births.length() > 0 &&
                  pure_births.length() == 0
                self.flush_entity_fold_writeback_in_tx(
                  tx,
                  ent,
                  layer,
                  births,
                  upds,
                  deletes=dels,
                  retryable_key_or_born_pk=retryable_kob_pk,
                  deleted_blob_refs_set~,
                  deleted_subject_hop_vals~,
                  collect_deleted_subject_hops=collect_del_hops,
                )
              }
              for wbr in wb_rows {
                record_touched_row_and_version(
                  touched_ids_by_ent,
                  updated_max_version_by_ent,
                  ent,
                  wbr.0,
                  wbr.2,
                )
              }
            }

            if self.persist_reached_batched_in_tx(
                tx,
                layer,
                fold_res.new_reached_keys,
                fold_res.new_reached_causes,
                all_reached_causes,
              ) {
              used_dispatch_reached = true
            }

            self.refresh_layer_ivm_in_tx(
              tx,
              s0,
              fold_res.nxt,
              fold_res.net_births,
              fold_res.net_updates,
              fold_res.net_deletes,
              created_ids_by_ent,
              touched_ids_by_ent,
              deleted_ids_by_ent,
              updated_max_version_by_ent,
              already_anchored_pairs,
              tx_initial_col_vals,
            )
            for t in fold_res.emitted_triggers {
              layer_triggers.push(t)
            }
          }
        }
      }
    }

    if layer_fold_refusals.length() > 0 {
      layer_fold_refusals.sort_by(fn(a, b) { Compare::compare(a.0, b.0) })
      raise EngineError::Refused(code=layer_fold_refusals[0].1)
    }

    if !layer_did_work {
      break
    }
    layers_executed = layers_executed + 1

    // Evaluate layer-end Fail-Closed `IS NOT TRUE` `GateDecl` checks across ALL entered states
    // from Mode C (Phase A & C) AND Mode D (Phase B)
    for g in all_gates {
      let entered_ids : Array[String] = []
      for est in layer_entered_states {
        if est.0 == g.entity() && est.1 == g.entered_state() {
          entered_ids.push(est.2)
        }
      }
      if entered_ids.length() > 0 {
        let subst_map = @sql_compiler.build_same_row_scalar_subst_map(
          self.plan,
          g.entity(),
          table_alias="t",
        )
        let gate_op = @sql_compiler.compile_layer_end_gate_op(
          g,
          self.col_types,
          subst_map,
        )
        let sql = match gate_op {
          @sql_compiler.SqlPlanOp::LayerEndGateCheck(sql~, ..) => sql
          _ => ""
        }
        let failed_rows = tx.query(sql, [
          @driver.SqlValue::Text(encode_pg_text_array(entered_ids)),
        ]) catch {
          err => raise map_tx_error(err, tx, during_commit=false)
        }
        self.record_executed_op_tag(gate_op.op_tag())
        if failed_rows.length() > 0 {
          raise EngineError::Refused(code=g.refusal_code())
        }
      }
    }

    if pending_triggers is None {
      layer = 1
    } else if layer_triggers.length() > 0 {
      layer = layer + 1
    }
    if layer > compiled_inter.max_layers {
      raise EngineError::SafetyViolation(
        kind="CASCADE_BOUND_EXCEEDED",
        detail="layer \{layer} > max_layers \{compiled_inter.max_layers}",
      )
    }
    pending_triggers = Some(layer_triggers)
    if layer_triggers.length() == 0 {
      break
    }
  }

  // Atomically arm/re-arm/disarm column-fenced timers, arm fenced external processes,
  // & enqueue transactional `"_Outbox_"` messages inside the SAME transaction (D-08.1..3)
  self.apply_outboxes_and_timers_in_tx(
    tx,
    inter_decl.name,
    input.now_ms,
    created_ids_by_ent,
    touched_ids_by_ent,
    deleted_ids_by_ent,
    tx_initial_state,
    tx_entered_states,
    tx_visited_states_by_row,
    tx_initial_col_vals,
    fired_timer_disarmed,
    skip_ep_arm~,
  )

  // Enforce deferred FK / UNIQUE constraints before commit ONLY if a touched entity participates in one
  if self.compiled_sql.has_deferred_constraints {
    let mut need_deferred_check = false
    for ent, _ in touched_ids_by_ent {
      if entity_participates_in_deferred_constraints(self, ent) {
        need_deferred_check = true
        break
      }
    }
    if !need_deferred_check {
      for ent, _ in deleted_ids_by_ent {
        if entity_participates_in_deferred_constraints(self, ent) {
          need_deferred_check = true
          break
        }
      }
    }
    if need_deferred_check {
      let op = @sql_compiler.compile_enforce_deferred_constraints_op()
      let sql = match op {
        @sql_compiler.SqlPlanOp::EnforceDeferredConstraints(sql~) => sql
        _ => "SET CONSTRAINTS ALL IMMEDIATE"
      }
      let _ = tx.execute(sql, []) catch {
        err => raise map_tx_error(err, tx, during_commit=false)
      }
      self.record_executed_op_tag(op.op_tag())
    }
  }

  // Enforce in-transaction subject-erasure tombstone guard (`FOR SHARE`) before commit (`D-09.3`)
  // N-06: Mechanical fail-closed inclusion check verifying every touched/locked entity covered
  // by any SubjectErasurePlan had its shared AdvisoryFairnessGate acquired before row locks.
  self.verify_erasure_gate_footprint(
    compiled_inter.name,
    touched_ids_by_ent,
    tx_locked_entities,
    held_erasure_gates,
  )
  self.enforce_subject_not_erased_in_tx(tx, touched_ids_by_ent)

  // Cleanup `_DispatchReached_` for this transaction (fixed 1 statement when used)
  if used_dispatch_reached {
    let op = @sql_compiler.compile_cleanup_dispatch_reached_op()
    let sql = match op {
      @sql_compiler.SqlPlanOp::CleanupDispatchReached(sql~) => sql
      _ => ""
    }
    let _ = tx.execute(sql, [@driver.SqlValue::Int(tx.tx_id())]) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    self.record_executed_op_tag(op.op_tag())
  }

  // Materialize declared `OutcomeSpec` strictly scoped to actually touched rows (`DEF-C19-04`)
  let outcome : DispatchOutcome = match inter_decl.outcome {
    @ontology.OutcomeSpec::Unit => DispatchOutcome::Unit
    @ontology.OutcomeSpec::CreatedIds(entity~) => {
      let raw_ids = created_ids_by_ent.get(entity).unwrap_or([])
      let seen_ids : Map[String, Bool] = Map([])
      let ids : Array[String] = []
      for rid in raw_ids {
        if !seen_ids.contains(rid) {
          seen_ids[rid] = true
          ids.push(rid)
        }
      }
      ids.sort_by(String::lexical_compare)
      DispatchOutcome::CreatedIds(entity~, ids=ReadOnlyArray::from_array(ids))
    }
    @ontology.OutcomeSpec::UpdatedVersion(entity~) => {
      let cached_ver = updated_max_version_by_ent.get(entity).unwrap_or(0L)
      let ver = if cached_ver > 0L {
        cached_ver
      } else {
        let ids : Array[String] = []
        match touched_ids_by_ent.get(entity) {
          Some(rm) =>
            for rid, _ in rm {
              ids.push(rid)
            }
          None => ()
        }
        if ids.length() == 0 {
          0L
        } else {
          ids.sort_by(String::lexical_compare)
          let tbl = @sql_compiler.quote_pg_ident(entity)
          let rows = tx.query(
            "SELECT COALESCE(MAX(\"_version\"), 0) FROM \{tbl} WHERE \"id\" = ANY($1::text[])",
            [@driver.SqlValue::Text(encode_pg_text_array(ids))],
          ) catch {
            err => raise map_tx_error(err, tx, during_commit=false)
          }
          if rows.length() > 0 {
            sql_value_as_int64(
              rows[0].get_at(0).unwrap_or(@driver.SqlValue::Int(0L)),
            ).unwrap_or(0L)
          } else {
            0L
          }
        }
      }
      DispatchOutcome::UpdatedVersion(entity~, version=ver)
    }
    @ontology.OutcomeSpec::Projected(entity~, cols~) => {
      let ids : Array[String] = []
      match touched_ids_by_ent.get(entity) {
        Some(rm) =>
          for rid, _ in rm {
            ids.push(rid)
          }
        None => ()
      }
      if ids.length() == 0 {
        DispatchOutcome::Projected(entity~, rows=ReadOnlyArray::from_array([]))
      } else {
        ids.sort_by(String::lexical_compare)
        let tbl = @sql_compiler.quote_pg_ident(entity)
        let col_buf = StringBuilder()
        col_buf.write_string("t.\"id\"")
        let seen_cols : Map[String, Bool] = Map([("id", true)])
        for c in cols {
          if !seen_cols.contains(c.col()) {
            seen_cols[c.col()] = true
            col_buf.write_string(", t.")
            col_buf.write_string(@sql_compiler.quote_pg_ident(c.col()))
          }
        }
        // Push entity row-level visibility policies into Outcome::Projected (D-07.3)
        let ent_policies : Array[@ontology.PolicySpec] = []
        for pol in self.plan.policies() {
          if pol.entity == entity {
            ent_policies.push(pol)
          }
        }
        let ent_policies_ro = ReadOnlyArray::from_array(ent_policies)
        let eff_policies = @sql_compiler.effective_where_policies(
          ent_policies_ro,
          is_count_query=false,
        )
        let binder = ParamBinder::new(2)
        for pol in eff_policies {
          binder.bind_policy_expr_params(
            pol.predicate,
            input,
            param_types,
            col_types=self.col_types,
            current_entity=Some(entity),
          )
          match pol.mode {
            @ontology.PolicyMode::OnlyBy(col~) =>
              binder.bind_policy_expr_params(
                @ontology.PolicyExpr::OnlyBy(col~),
                input,
                param_types,
                col_types=self.col_types,
                current_entity=Some(entity),
              )
            _ => ()
          }
        }
        let pol_where = match
          @sql_compiler.compile_entity_policies_sql(
            ent_policies_ro,
            table_alias="t",
            col_types=self.col_types,
            param_slots=binder.slots,
            fk_targets=self.fk_targets,
            subject_entities=self.plan.subject_entities(),
            is_count_query=false,
          ) {
          Some(ps) => " AND (\{ps})"
          None => ""
        }
        let qparams : Array[@driver.SqlValue] = [
          @driver.SqlValue::Text(encode_pg_text_array(ids)),
        ]
        for bp in binder.params {
          qparams.push(bp)
        }
        let rows = tx.query(
          "SELECT \{col_buf.to_string()} FROM \{tbl} AS t WHERE t.\"id\" = ANY($1::text[])\{pol_where} ORDER BY t.\"id\" COLLATE \"C\" ASC",
          qparams,
        ) catch {
          err => raise map_tx_error(err, tx, during_commit=false)
        }
        let out_rows : Array[ReadOnlyArray[(String, @driver.SqlValue)]] = []
        for r in rows {
          let pairs : Array[(String, @driver.SqlValue)] = []
          for i = 0; i < r.columns.length(); i = i + 1 {
            pairs.push((r.columns[i], r.values[i]))
          }
          out_rows.push(ReadOnlyArray::from_array(pairs))
        }
        DispatchOutcome::Projected(
          entity~,
          rows=ReadOnlyArray::from_array(out_rows),
        )
      }
    }
  }

  let deleted_blob_refs_arr : Array[String] = []
  for uri, _ in deleted_blob_refs_set {
    deleted_blob_refs_arr.push(uri)
  }
  deleted_blob_refs_arr.sort_by(String::lexical_compare)
  let deleted_blob_refs = ReadOnlyArray::from_array(deleted_blob_refs_arr)

  // O3: Persist idempotency replay record atomically in the same transaction (`DEF-C41-03`, `R3-A-01`/`L-03`:
  // resolve ALL touched & deleted `<subject_entity>:<subject_id>` tags directly into `"subject_refs"` so
  // admin/system/child/multi-subject erasure is 100% decoupled from optional `"_Change_"`).
  match (input.idempotency_key, idemp_payload_sha256) {
    (Some(ikey), Some(sha)) => {
      let subject_refs = self.collect_touched_subject_refs_in_tx(
        tx,
        touched_ids_by_ent,
        deleted_subject_hop_vals~,
      )
      let mut attr_subject : @driver.SqlValue = @driver.SqlValue::Null
      for subj in self.plan.subject_entities() {
        match touched_ids_by_ent.get(subj) {
          Some(rm) =>
            for rid, _ in rm {
              attr_subject = @driver.SqlValue::Text(rid)
              break
            }
          None => ()
        }
        if attr_subject != @driver.SqlValue::Null {
          break
        }
      }
      if attr_subject == @driver.SqlValue::Null {
        match input.caller_id {
          Some(cid) => attr_subject = @driver.SqlValue::Text(cid)
          None => ()
        }
      }
      let outcome_json = encode_dispatch_outcome_json(
        outcome,
        deleted_blob_refs~,
      )
      let rec_op = @sql_compiler.compile_idempotency_record_op()
      let rec_sql = match rec_op {
        @sql_compiler.SqlPlanOp::IdempotencyRecord(sql~) => sql
        _ => ""
      }
      let _ = tx.execute(rec_sql, [
        @driver.SqlValue::Text(inter_decl.name),
        @driver.SqlValue::Text(ikey),
        @driver.SqlValue::Text(idemp_caller_key),
        @driver.SqlValue::Text(sha),
        attr_subject,
        @driver.SqlValue::Text(outcome_json),
        @driver.SqlValue::Int(input.now_ms),
        @driver.SqlValue::Text(encode_pg_text_array(subject_refs)),
      ]) catch {
        err => {
          let mapped = map_tx_error(err, tx, during_commit=false)
          match mapped {
            EngineError::Refused(code="DUPLICATE_PRIMARY_KEY:_Idempotency_")
            | EngineError::ConstraintRefused(sqlstate=Some("23505"), ..) =>
              raise EngineError::DriverFailure(
                message="RETRYABLE[23505]:concurrent idempotency_key insert race",
              )
            _ => raise mapped
          }
        }
      }
      self.record_executed_op_tag(rec_op.op_tag())
    }
    _ => ()
  }

  all_reached_causes.sort()
  DispatchTxOutcome::Completed({
    tx_id: tx.tx_id(),
    attempts: attempt,
    layers_executed,
    outcome,
    reached_causes: ReadOnlyArray::from_array(all_reached_causes),
    deleted_blob_refs,
  })
}

///|
/// Enforces `reverify_caller_in_tx` and `caller_policy` inside the active PostgreSQL 18
/// transaction using ordered `OrderedLateralLock` row locking (preventing TOCTOU against
/// concurrent caller suspension or ownership transfer) and parameterized Fail-Closed
/// `IS TRUE` policy evaluation (D-06.3, D-07.4).
async fn Engine::enforce_caller_policy_in_tx(
  self : Engine,
  tx : &@driver.TransactionConn,
  compiled_inter : @plan.CompiledInteractionPlan,
  inter_decl : @ontology.InteractionDecl,
  root_decls : Array[RuntimeDecl],
  rule_decls : Array[RuntimeDecl],
  input : DispatchInput,
  param_types : Map[String, @ontology.ColumnValueType],
  tx_locked_entities : Map[String, Bool],
  prelocked_entities~ : Map[String, Bool] = Map([]),
  is_read_committed~ : Bool = false,
) -> Unit raise EngineError {
  let ordered_checks : Array[(String, @ontology.PolicyExpr)] = []
  match inter_decl.caller_policy {
    Some(p) => ordered_checks.push(("CALLER_POLICY_DENIED", p))
    None => ()
  }
  for cg in inter_decl.caller_guards {
    ordered_checks.push(cg)
  }
  if !inter_decl.reverify_caller_in_tx && ordered_checks.length() == 0 {
    return
  }
  if inter_decl.reverify_caller_in_tx && input.caller_id is None {
    raise EngineError::Refused(code="CALLER_UNAUTHENTICATED")
  }
  if ordered_checks.length() == 0 {
    return
  }

  // When `reverify_caller_in_tx` is enabled, collect ALL static `EntityCol(entity, row_id_expr, col)`
  // lock targets across `caller_policy` AND every `caller_guards` entry, then pre-lock them in
  // global `(entity_lock_order, id COLLATE "C" ASC)` order before sequential evaluation (`F-02`, `L-03`).
  if inter_decl.reverify_caller_in_tx {
    let lock_pks_by_ent : Map[String, Array[String]] = Map([])
    let seen_by_ent : Map[String, Map[String, Bool]] = Map([])
    let empty_state = MemState::new()
    let empty_view : CheckedView = {
      engine: self,
      s0: empty_state,
      base_cur: empty_state,
      derived_cur: empty_state,
      live_base_cells: Map([]),
      live_derived_cells: Map([]),
      allowed_reads: None,
      obs_derived_reads: Map([]),
      obs_base_reads: Map([]),
    }
    let ectx : EvalCtx = {
      own_ent: "",
      own_pk: "",
      cause_pk: "",
      params: input.params,
      array_params: input.array_params,
      param_types,
      arg_fields: Map([]),
      caller_id: input.caller_id,
      now_ms: input.now_ms,
    }
    fn record_lock_pk(ent : String, pk : String) -> Unit {
      let seen = match seen_by_ent.get(ent) {
        Some(m) => m
        None => {
          let m : Map[String, Bool] = Map([])
          seen_by_ent[ent] = m
          m
        }
      }
      if !seen.contains(pk) {
        seen[pk] = true
        match lock_pks_by_ent.get(ent) {
          Some(arr) => arr.push(pk)
          None => lock_pks_by_ent[ent] = [pk]
        }
      }
    }
    fn collect_expr_lock_targets(
      expr : @ontology.Expr,
    ) -> Unit raise EngineError {
      match expr {
        @ontology.Expr::EntityCol(entity~, row_id_expr~, ..) => {
          collect_expr_lock_targets(row_id_expr)
          if !expr_has_row_or_db_dep(row_id_expr) &&
            !expr_uses_cause_pk(row_id_expr) {
            let v = eval_expr_checked(empty_view, row_id_expr, ectx)
            match sql_value_as_string(v) {
              Some(pk) => record_lock_pk(entity, pk)
              None => ()
            }
          }
        }
        @ontology.Expr::Unary(_, inner) => collect_expr_lock_targets(inner)
        @ontology.Expr::Binary(_, l, r) => {
          collect_expr_lock_targets(l)
          collect_expr_lock_targets(r)
        }
        @ontology.Expr::IfElse(cond~, then_expr~, else_expr~) => {
          collect_expr_lock_targets(cond)
          collect_expr_lock_targets(then_expr)
          collect_expr_lock_targets(else_expr)
        }
        @ontology.Expr::VisibleOr(col_expr~, fallback~) => {
          collect_expr_lock_targets(col_expr)
          collect_expr_lock_targets(fallback)
        }
        @ontology.Expr::RoundDiv(lhs~, rhs~, ..) => {
          collect_expr_lock_targets(lhs)
          collect_expr_lock_targets(rhs)
        }
        @ontology.Expr::JsonObject(fields~) =>
          for kv in fields {
            collect_expr_lock_targets(kv.1)
          }
        @ontology.Expr::InParam(expr~, ..)
        | @ontology.Expr::NotInParam(expr~, ..) =>
          collect_expr_lock_targets(expr)
        @ontology.Expr::StartsWith(expr~, prefix~) => {
          collect_expr_lock_targets(expr)
          collect_expr_lock_targets(prefix)
        }
        _ => ()
      }
    }
    fn collect_policy_lock_targets(
      p : @ontology.PolicyExpr,
    ) -> Unit raise EngineError {
      match p {
        @ontology.PolicyExpr::AllowAll
        | @ontology.PolicyExpr::DenyAll
        | @ontology.PolicyExpr::OnlyBy(..)
        | @ontology.PolicyExpr::OnlyToExclude => ()
        @ontology.PolicyExpr::Predicate(expr)
        | @ontology.PolicyExpr::IsLive(subject_expr=expr, ..)
        | @ontology.PolicyExpr::IsLiveEntity(subject_expr=expr, ..) =>
          collect_expr_lock_targets(expr)
        @ontology.PolicyExpr::And(a, b) | @ontology.PolicyExpr::Or(a, b) => {
          collect_policy_lock_targets(a)
          collect_policy_lock_targets(b)
        }
        @ontology.PolicyExpr::Not(a) => collect_policy_lock_targets(a)
        @ontology.PolicyExpr::Has(predicate~, ..) =>
          collect_policy_lock_targets(predicate)
      }
    }
    for chk in ordered_checks {
      collect_policy_lock_targets(chk.1)
    }

    // Expand `write_targets` across ALL layers (`compiled_inter.touched_entities`), their full
    // transitive IVM & Lookup host/target closure, AND any `EntityCol` read entities of
    // reachable actions/rules (which Mode B/D `load_s0_snapshot_in_tx` locks with
    // `FOR NO KEY UPDATE`), preventing `FOR SHARE -> FOR NO KEY UPDATE` lock-upgrade deadlocks (`D-03.3`).
    let write_targets : Map[String, Bool] = Map([])
    let closure_queue : Array[String] = []
    fn seed_write_target(ent : String) -> Unit {
      if !write_targets.contains(ent) {
        write_targets[ent] = true
        closure_queue.push(ent)
      }
    }
    for ent in compiled_inter.touched_entities {
      seed_write_target(ent)
    }
    for lp in compiled_inter.layers {
      for ent in lp.lock_footprint {
        seed_write_target(ent)
      }
    }
    for rd in root_decls {
      seed_write_target(rd.target_ent)
    }
    while closure_queue.length() > 0 {
      let cur = closure_queue.pop().unwrap()
      for d_cr, def in self.derived_defs {
        let host_ent = d_cr.entity
        match def {
          @ontology.DerivedDef::GroupAggregate(source_entity~, ..)
          | @ontology.DerivedDef::Extremum(source_entity~, ..) =>
            if source_entity == cur {
              seed_write_target(host_ent)
            }
          @ontology.DerivedDef::KeyedProjection(
            source_entity~,
            extra_sources~,
            ..
          ) => {
            if source_entity == cur {
              seed_write_target(host_ent)
            }
            for es in extra_sources {
              if es.source_entity == cur {
                seed_write_target(host_ent)
              }
            }
          }
          @ontology.DerivedDef::Lookup(target_entity~, ..) => {
            if host_ent == cur {
              seed_write_target(target_entity)
            }
            if target_entity == cur {
              seed_write_target(host_ent)
            }
          }
          @ontology.DerivedDef::SameRowScalar(..) => ()
        }
      }
    }
    // Also invoke the exact runtime `compute_needed_fold_entities` over all reachable actions
    // and cascade rules (single source of truth with Mode B/D `load_s0_snapshot_in_tx`,
    // covering backward derived source closures for `Extremum`, `KeyedProjection` +
    // `extra_sources`, `GroupAggregate`, `Lookup`, `SameRowScalar`, and `EntityCol` reads)
    // so Step 1c never acquires `FOR SHARE` on an entity later locked `FOR NO KEY UPDATE` (`DEF-C4-01`).
    let active_decl_names : Map[String, Bool] = Map([])
    for lp in compiled_inter.layers {
      for nm in lp.active_decl_names {
        active_decl_names[nm] = true
      }
    }
    let reachable_ads : Array[ActiveLayerDecl] = []
    for rd in root_decls {
      reachable_ads.push({ decl: rd, cause_pks: [], })
    }
    for r in rule_decls {
      if active_decl_names.contains(r.name) {
        reachable_ads.push({ decl: r, cause_pks: [], })
      }
    }
    for ne in compute_needed_fold_entities(self, reachable_ads) {
      write_targets[ne] = true
    }
    for act in inter_decl.actions {
      match act.param_expr() {
        Some(pe) => expr_collect_entities(pe, write_targets)
        None => ()
      }
    }
    for cr in self.plan.cascade_rules() {
      if active_decl_names.contains(cr.name()) {
        match cr.param_expr() {
          Some(pe) => expr_collect_entities(pe, write_targets)
          None => ()
        }
      }
    }
    let lock_ord : Map[String, Int32] = Map([])
    for pair in self.plan.table_write_graph().entity_lock_order {
      lock_ord[pair.0] = pair.1
    }
    let ents : Array[String] = []
    for ent, _ in lock_pks_by_ent {
      ents.push(ent)
    }
    ents.sort_by(fn(a, b) {
      let oa = lock_ord.get(a).unwrap_or(999999)
      let ob = lock_ord.get(b).unwrap_or(999999)
      let c = oa.compare(ob)
      if c != 0 {
        c
      } else {
        a.lexical_compare(b)
      }
    })
    for ent in ents {
      if prelocked_entities.contains(ent) {
        // `D-07.4`: Already locked in `Unified Ordered Pre-Lock Phase` at its exact `G_tbl` position!
        continue
      }
      let pks = lock_pks_by_ent[ent]
      pks.sort_by(String::lexical_compare)
      if pks.length() > 0 {
        tx_locked_entities[ent] = true
        // `D-07.4`: NEVER emit `FOR SHARE` in `ReadCommitted` transactions!
        let for_share = if is_read_committed {
          false
        } else {
          !write_targets.contains(ent)
        }
        let _ = self.execute_ordered_lateral_lock(
          @kernel.Cap::mint(),
          tx,
          ent,
          pks,
          for_share~,
        )
      }
    }
  }

  let binder = ParamBinder::new(1)
  for chk in ordered_checks {
    binder.bind_policy_expr_params(
      chk.1,
      input,
      param_types,
      col_types=self.col_types,
    )
  }
  let subject_entities = self.plan.subject_entities()
  if ordered_checks.length() == 1 {
    let (code, pe) = ordered_checks[0]
    let policy_sql = @sql_compiler.compile_policy_expr_sql(
      pe,
      table_alias="",
      col_types=self.col_types,
      param_slots=binder.slots,
      fk_targets=self.fk_targets,
      subject_entities~,
    )
    let rows = tx.query(
      "SELECT ((\{policy_sql}) IS TRUE) AS _allowed",
      binder.params,
    ) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    let allowed = if rows.length() > 0 {
      rows[0].get_at(0) == Some(@driver.SqlValue::Bool(true))
    } else {
      false
    }
    if !allowed {
      raise EngineError::Refused(code~)
    }
  } else {
    // Evaluate all ordered guards in a single short-circuiting PostgreSQL `CASE` statement
    // (preserving `O(1)` SQL round-trip and exact declaration-order failure reporting, `F-02`).
    let case_buf = StringBuilder()
    case_buf.write_string("SELECT (CASE")
    for ci = 0; ci < ordered_checks.length(); ci = ci + 1 {
      let g_sql = @sql_compiler.compile_policy_expr_sql(
        ordered_checks[ci].1,
        table_alias="",
        col_types=self.col_types,
        param_slots=binder.slots,
        fk_targets=self.fk_targets,
        subject_entities~,
      )
      case_buf.write_string(" WHEN NOT ((\{g_sql}) IS TRUE) THEN \{ci}::bigint")
    }
    case_buf.write_string(" ELSE -1::bigint END) AS _failed_idx")
    let rows = tx.query(case_buf.to_string(), binder.params) catch {
      err => raise map_tx_error(err, tx, during_commit=false)
    }
    let failed_idx : Int64 = if rows.length() > 0 {
      sql_value_as_int64(rows[0].get_at(0).unwrap_or(@driver.SqlValue::Null)).unwrap_or(
        0L,
      )
    } else {
      0L
    }
    if failed_idx != -1L {
      let idx = failed_idx.to_int()
      let code = if idx >= 0 && idx < ordered_checks.length() {
        ordered_checks[idx].0
      } else {
        ordered_checks[0].0
      }
      raise EngineError::Refused(code~)
    }
  }
}
